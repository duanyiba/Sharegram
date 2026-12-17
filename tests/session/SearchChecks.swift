// Search transport races run against the real SessionStore, without a network.
import Foundation

extension SessionChecks {
    @MainActor static func searchChecks(_ store: SessionStore) async {
        APIClient.shortExpiry = false; APIClient.fixedExpiry = Date().timeIntervalSince1970 + 600
        APIClient.account = "search-account"; APIClient.state = "ready"; APIClient.mode = "telegram"
        APIClient.licenseKind = "timed"; APIClient.contentPolicy = "explicit_contacts_v1"; APIClient.contentScope = "search-scope"
        await store.login(username: "tester", password: "isolated-password", register: false)
        let originalCount = APIClient.searchRequests.count
        store.updateSearchQuery(" \n "); await store.retrySearch()
        store.updateSearchQuery(String(repeating: "中", count: 101)); await store.retrySearch()
        check(APIClient.searchRequests.count == originalCount && store.searchErrorMessage != nil, "empty and oversized search never reaches transport")
        store.updateSearchQuery("first"); store.updateSearchQuery("second"); store.updateSearchQuery(" 中文 多词 ")
        await eventually("debounced search") { !store.loadingSearch && store.searchContacts.count == 1 }
        check(APIClient.searchRequests.count == originalCount + 1 && APIClient.searchRequests.last?["query"] == "中文 多词", "debounce sends only final trimmed multiword query")
        check(store.searchMessages.count == 1 && store.searchChats.count == 1 && store.searchHasMore, "search exposes three real result groups and next page")
        await store.loadMoreSearch()
        check(store.searchContacts.count == 2 && store.searchChats.count == 1 && store.searchMessages.count == 2 && !store.searchHasMore,
              "cursor pagination deduplicates repeated contacts and chats without losing messages")
        check(APIClient.searchRequests.last?["query"] == "中文 多词" && APIClient.searchRequests.last?["cursor"] == "page-2", "pagination preserves query and opaque cursor")

        APIClient.holdNextSearch = true; store.updateSearchQuery("old query")
        let oldSearch = Task { await store.retrySearch() }
        await eventually("held old query") { APIClient.heldSearch != nil }
        store.updateSearchQuery("new query"); await store.retrySearch()
        APIClient.heldSearch?.resume(returning: APIClient.heldSearchData!); APIClient.heldSearch = nil
        await oldSearch.value
        check(store.searchQuery == "new query" && store.searchMessages.first?.message.text == "new query", "late old query cannot replace newer results")

        APIClient.holdNextSearch = true
        let cancelledSearch = Task { await store.retrySearch() }
        await eventually("search cancellation") { APIClient.heldSearch != nil }
        store.clearSearch()
        APIClient.heldSearch?.resume(throwing: URLError(.notConnectedToInternet)); APIClient.heldSearch = nil
        await cancelledSearch.value
        check(store.searchQuery.isEmpty && store.searchMessages.isEmpty && store.searchErrorMessage == nil && !store.loadingSearch,
              "leaving search discards pending errors and all private search content")

        var malformed = try! JSONSerialization.jsonObject(with: APIClient.searchData("partial")) as! [String: Any]
        malformed["next_cursor"] = NSNull(); APIClient.searchOverride = APIClient.json(malformed)
        store.updateSearchQuery("partial"); await store.retrySearch()
        check(store.searchPartial && !store.searchHasMore && store.searchMessages.count == 1, "missing continuation is shown as incomplete without an infinite more button")
        APIClient.searchOverride = nil

        store.updateSearchQuery("context"); await store.retrySearch()
        let hit = store.searchMessages[0]
        let beforeContext = APIClient.paths.filter { $0.hasSuffix("/read") }.count
        await store.loadSearchContext(hit)
        check(store.searchContext?.message_id == "101" && store.searchContext?.messages.count == 2 && store.selectedSearchMessage?.id == hit.id,
              "message result loads authoritative context containing the highlighted target")
        check(beforeContext == APIClient.paths.filter { $0.hasSuffix("/read") }.count && store.chat == nil,
              "context preview does not enter a chat or mark unseen messages read")
        check(store.openSearchContextChat() && store.chat?.id == "10" && store.searchContext == nil && store.searchQuery.isEmpty,
              "entering context conversation clears search and opens normal chat")
        store.back(); await eventually("search back") { !store.loadingChats }

        store.updateSearchQuery("context again"); await store.retrySearch()
        let secondHit = store.searchMessages[0]
        var badContext = try! JSONSerialization.jsonObject(with: APIClient.context) as! [String: Any]
        badContext["messages"] = [["id":"101","chat_id":"99","text":"Wrong scope","outgoing":false,"date":1]]
        APIClient.contextOverride = APIClient.json(badContext)
        await store.loadSearchContext(secondHit)
        check(store.searchContext == nil && store.searchContextError != nil, "context from a different chat fails closed")
        badContext["messages"] = [["id":"100","chat_id":"10","text":"Missing target","outgoing":false,"date":1]]
        APIClient.contextOverride = APIClient.json(badContext)
        await store.loadSearchContext(secondHit)
        check(store.searchContext == nil && store.searchContextError != nil, "context without target message fails closed")
        APIClient.contextOverride = nil; APIClient.holdNextContext = true
        let oldContext = Task { await store.loadSearchContext(secondHit) }
        await eventually("held search context") { APIClient.heldContext != nil }
        store.clearSearchContext()
        APIClient.heldContext?.resume(returning: APIClient.context); APIClient.heldContext = nil
        await oldContext.value
        check(store.searchContext == nil && store.selectedSearchMessage == nil && !store.loadingSearchContext, "back from context rejects delayed response")

        store.contacts = []
        let openedFriend = await store.openSearchContact(store.searchContacts[0])
        check(openedFriend && store.chat?.id == "10" && store.contacts.isEmpty, "search friend opens through server even when regular contacts are not loaded")
        store.back(); await eventually("friend back") { !store.loadingChats }
        store.updateSearchQuery("chat"); await store.retrySearch()
        check(store.openSearchChat(store.searchChats[0]) && store.chat?.id == "10" && store.searchChats.isEmpty,
              "search chat opens normal conversation and clears results")
        store.back(); await eventually("chat result back") { !store.loadingChats }

        APIClient.searchOverride = APIClient.json(["contacts":[],"chats":[],"messages":[],"has_more":false,"partial":false,
            "public_users":[["id":"9","display_name":"New friend","username":"new_friend"],
                            ["id":"8","display_name":"Another friend","username":"another_friend"]]])
        store.updateSearchQuery("friend"); await store.retrySearch()
        check(store.searchPublicUsers.count == 2 && store.searchContacts.isEmpty && store.searchErrorMessage == nil, "plain keywords show public-only results without a second search")
        let publicAdded = await store.addSearchPublicContact(store.searchPublicUsers[0])
        check(publicAdded && store.searchPublicUsers.count == 1 && store.searchPublicUsers.first?.id == "8", "adding a public match keeps unrelated matches visible")
        APIClient.searchOverride = nil
        let beforeAdds = APIClient.addedUsernames.count
        let beforeSends = APIClient.sendRequestIDs.count
        store.updateSearchQuery("@new_friend"); await store.retrySearch()
        let publicPerson = store.searchPublicUser!
        check(APIClient.addedUsernames.count == beforeAdds && store.searchPublicUser?.id == "9", "public username lookup does not automatically add a friend")
        let added = await store.addSearchPublicContact(publicPerson)
        check(added && APIClient.expectedAddedIDs.last == "9" && APIClient.addedUsernames.last == "@new_friend",
              "confirmed public add pins the expected account ID")
        check(store.searchPublicUser == nil && store.searchContacts.contains(where: { $0.id == "9" }) && store.searchNotice != nil && APIClient.sendRequestIDs.count == beforeSends,
              "confirmed public add moves into friends without sending a message")
        let repeatedAdd = await store.addSearchPublicContact(publicPerson)
        check(!repeatedAdd && APIClient.addedUsernames.count == beforeAdds + 1, "public result cannot be submitted twice after success")

        APIClient.searchOverride = APIClient.json(["contacts":[], "chats":[], "messages":[],
            "has_more":false, "partial":false, "public_chats":[
                ["id":"-10020", "title":"Public channel", "username":"public_channel",
                 "is_channel":true, "is_group":false]]])
        store.updateSearchQuery("@public_channel"); await store.retrySearch()
        check(store.searchPublicChats.count == 1 && store.searchPublicChats[0].username == "public_channel"
              && store.searchChats.isEmpty && store.searchErrorMessage == nil,
              "exact public channel lookup keeps public metadata separate from scoped chats")
        store.clearSearch()
        check(store.searchPublicChats.isEmpty, "leaving search clears public channel results")
        APIClient.searchOverride = APIClient.json(["contacts":[], "chats":[], "messages":[],
            "has_more":false, "partial":false, "public_chats":[
                ["id":"-10021", "title":"Short public group", "username":"go",
                 "is_channel":false, "is_group":true]]])
        store.updateSearchQuery("@go"); await store.retrySearch()
        check(store.searchPublicChats.first?.username == "go" && store.searchErrorMessage == nil,
              "short collectible public username remains a valid group result")
        store.clearSearch()
        APIClient.searchOverride = APIClient.json(["contacts":[], "chats":[], "messages":[],
            "has_more":false, "partial":false, "public_chats":[
                ["id":"-10020", "title":"Wrong channel", "username":"different_channel",
                 "is_channel":true, "is_group":false]]])
        store.updateSearchQuery("@public_channel"); await store.retrySearch()
        check(store.searchPublicChats.isEmpty && store.searchErrorMessage != nil,
              "mismatched exact public username is rejected before display")
        APIClient.searchOverride = nil

        store.updateSearchQuery("@new_friend"); await store.retrySearch()
        APIClient.holdNextContactAdd = true
        let lateAdd = Task { await store.addSearchPublicContact(publicPerson) }
        await eventually("held public addition") { APIClient.heldContactAdd != nil }
        store.updateSearchQuery("different"); await store.retrySearch()
        APIClient.heldContactAdd?.resume(returning: APIClient.json(["contact":["id":"9","display_name":"New friend","username":"new_friend"]])); APIClient.heldContactAdd = nil
        let lateAdded = await lateAdd.value
        check(!lateAdded && store.searchQuery == "different" && store.searchNotice == nil && store.searchActionID == nil,
              "query change rejects delayed public-add UI result")

        APIClient.holdNextContactOpen = true
        let lateOpen = Task { await store.openSearchContact(store.searchContacts[0]) }
        await eventually("held search friend open") { APIClient.heldContactOpen != nil }
        store.clearSearch()
        APIClient.heldContactOpen?.resume(returning: APIClient.contactChat); APIClient.heldContactOpen = nil
        let openedLate = await lateOpen.value
        check(!openedLate && store.chat == nil, "leaving search prevents a late friend response from navigating")

        store.updateSearchQuery("scope"); APIClient.holdNextSearch = true
        let scopeSearch = Task { await store.retrySearch() }
        await eventually("held scoped search") { APIClient.heldSearch != nil }
        APIClient.contentScope = "search-scope-new"; await store.refreshStatus()
        APIClient.heldSearch?.resume(returning: APIClient.heldSearchData!); APIClient.heldSearch = nil
        await scopeSearch.value
        check(store.searchQuery.isEmpty && store.searchContacts.isEmpty && store.searchMessages.isEmpty && !store.loadingSearch,
              "scope changes clear search and reject its old response")

        store.updateSearchQuery("background"); APIClient.holdNextSearch = true
        let backgroundSearch = Task { await store.retrySearch() }
        await eventually("held background search") { APIClient.heldSearch != nil }
        store.foregroundChanged(false)
        APIClient.heldSearch?.resume(returning: APIClient.heldSearchData!); APIClient.heldSearch = nil
        await backgroundSearch.value
        check(store.searchMessages.isEmpty && store.searchQuery.isEmpty && store.searchPublicUser == nil,
              "background clears search before app-switcher snapshot and ignores delayed result")
        store.foregroundChanged(true); await eventually("search foreground") { store.phase == .ready }

        store.updateSearchQuery("old token"); APIClient.holdNextSearch = true
        let oldTokenSearch = Task { await store.retrySearch() }
        await eventually("held token search") { APIClient.heldSearch != nil }
        await store.logout(); APIClient.sessionToken = "after-search-session"
        await store.login(username: "tester", password: "isolated-password", register: false)
        APIClient.heldSearch?.resume(throwing: APIError(status: 401, message: "old token")); APIClient.heldSearch = nil
        await oldTokenSearch.value
        check(store.phase == .ready && TokenVault.value == "after-search-session" && store.searchQuery.isEmpty,
              "old search token rejection cannot log out replacement login")

        APIClient.state = "policy_pending"; await store.refreshStatus()
        let denied = APIClient.searchRequests.count
        store.updateSearchQuery("denied"); await store.retrySearch(); await store.loadMoreSearch()
        check(APIClient.searchRequests.count == denied && store.searchMessages.isEmpty, "unprepared content policy cannot issue any search")
        APIClient.state = "ready"; await store.logout()
        APIClient.fixedExpiry = Date().timeIntervalSince1970 + 0.2
        await store.login(username: "tester", password: "isolated-password", register: false)
        store.updateSearchQuery("expires"); await store.retrySearch()
        await eventually("search expiry") { store.phase == .signedOut }
        check(store.searchQuery.isEmpty && store.searchMessages.isEmpty && store.searchContext == nil && TokenVault.value == nil,
              "expiry clears query, results, context and credentials")
        APIClient.fixedExpiry = nil; APIClient.shortExpiryDeadline = nil
        APIClient.licenseKind = "exclusive"; APIClient.contentPolicy = "telegram_full"
        print("Search lifecycle checks passed; isolated transport only.")
    }
}
