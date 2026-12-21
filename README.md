# Bridgegram iOS 用户客户端

原生 SwiftUI 工程，目标 iOS 15 或更高，Bundle ID 为 `app.bridgechat.ios`，候选版本 `0.11.0`，Build `30`。iOS 26 及以上采用原生 Liquid Glass，旧版 iOS 使用兼容外观。用户接口固定为 `https://203.91.74.14:9979`，不提供地址填写或切换入口。提供用户注册、登录、卡密绑定、好友列表、会话和文字聊天；没有后台管理界面，也不要求手机端输入 Telegram 手机号、验证码或两步验证密码。**服务器完成可信 HTTPS 证书签发前，此候选客户端无法连接；不能关闭证书校验或退回 HTTP。**

0.11.0 增加论坛话题、机器人命令与按钮、测验投票、联系人名片与静态位置、消息翻译、文章纯文本预览、GIF 文件发送、贴纸包与可用回应、群成员分页与受限管理、专属账号文件夹，以及按范围分页浏览共享媒体。圆形视频留言目前支持接收与播放，录制和发送仍待实现。以上功能依赖对应的 0.11.0 服务端接口；未签名 IPA 和静态测试不等于真机与真实 Telegram 账号验收。

0.10.9 增加独立归档及左滑归档、当前聊天打开时其他会话同步、好友移除和专属卡黑名单管理、投票参与与创建，以及部分自定义表情展示。投票和表情的实际效果仍需真实 Telegram 账号及签名设备验收；TGS 自定义表情尝试显示静态帧，无法解码时保留 Unicode。服务端须先升级至 0.10.9，并按 [公网 IP HTTPS 迁移说明](../TLS_DEPLOYMENT.md) 一次性更新稳定启动器，取得可信证书，再安装新 IPA。客户端与服务器之间使用系统信任链验证的 TLS 1.3；服务器会处理消息明文，不能称为端到端加密。

0.10.7 将卡密激活后的设置页与弹窗简化为“设置用户名”。输入有效格式后等待 400 毫秒，通过服务端当前已分配的 Telegram 账号检测公开用户名可用性；输入变化会取消旧查询，只有明确可用才可保存。上次保存结果未确认时只能用原用户名继续确认。实时检查不会设置用户名或再次消耗卡密；点击保存仍需 Telegram 最终确认。须先升级服务端至 0.10.7；当前为候选源码，构建及签名真机效果以本版实际验证结果为准。

0.10.6 的会话列表增加私聊、群组、频道筛选。本轮增加独立归档入口和左滑移入／移出归档；专属账号由服务端同步 Telegram 归档，共享账号按本期范围隔离。聊天页可按页加载 200 条以外的更早消息，并从菜单手动刷新已加载历史；打开聊天时定期复核较早消息，避免对方编辑或删除后旧页长期留在屏幕。独占账号可在服务端明确允许时查看已安装、最近及收藏贴纸；共享时长卡只使用公开贴纸。频道可对本账号发出的帖子尝试编辑或双向删除，并可向当前具有发帖权的频道转发，最终由 Telegram 权限决定。真实账号及签名设备上的效果仍需验收。

设置页顶部保留大号首字头像与登录用户名，去掉名称下方的小头像和账号标签。提交卡密时服务器先检查可用的已授权账号；成功后立即分配账号、核销卡密并开始计时，再显示用户名输入框。用户名设置成功前不会加载聊天和好友；关闭输入框或重启 App 后可从设置继续。激活后在设置显示 `@username` 和有效期。工程和签名标识保留原值。

本版支持发送照片、视频、文件和语音，浏览当前会话最近载入的媒体。图片边框按实际预览比例收紧，说明文字跟随图片宽度。删除消息的确认弹窗仅提供双向删除和取消；无法双向删除时服务端拒绝请求，客户端保留原消息。编辑原消息时在聊天输入栏修改。长按消息还可转发、回应、收藏或多选。专属卡收藏转发到 Telegram 收藏夹，时长卡只记录本期会话内消息位置。支持 TGS 动画贴纸，使用 [Lottie 4.5.2](https://github.com/airbnb/lottie-ios/tree/4.5.2) 渲染，首次构建须联网解析 Swift Package。

聊天输入栏内置 24 个 [Twemoji](https://github.com/jdecked/twemoji) 小表情图案供选择，选择后插入对应 Unicode 表情文字。图案原样取自 v17.0.3，按 [CC BY 4.0](THIRD_PARTY_ASSETS.md) 署名。图案未能从资源目录载入时使用系统表情字体，Telegram 贴纸加载中也会先显示其表情符号。Telegram 贴纸仍由已授权账号的服务端列表提供。

专属卡和新激活的时长卡可从简介和消息里的 Telegram 链接打开当前范围可访问的群聊与只读频道。加入群组和频道前需要确认。长按消息可选引用回复，在群聊输入 @ 选择可见成员。好友页定期刷新上线状态，使用 Telegram 允许的精度。图片及文件按需加载，单个文件上限 20 MiB，受保护内容无法下载。普通投票可参与、改选或撤销，具有发帖权的会话可创建投票；测验投票仍遵守 Telegram 一次作答规则。

绑定失败仅由发起绑定的设置页面弹窗说明。私聊标题和好友行可打开资料页，展示 Telegram 对该账号可见的头像、昵称、用户名及简介。头像不可用时显示首字。图片只在当前内容范围内短暂缓存。聊天中可选择并发送静态贴纸，文字草稿仍会保留。Telegram 有明确回执时，外发消息显示已读或未读，回执未知时保留发送状态。

登录后进入“聊天 / 好友 / 设置”主界面，卡密绑定入口位于设置，绑定后显示卡类型、数据范围与有效期。好友页支持名称/用户名搜索、下拉刷新和点开个人资料，右侧气泡可直接私聊；需要支持本版卡类型与内容范围协议的服务端，不读取手机通讯录，也不自动发送消息。

聊天页提供统一搜索入口，按好友、会话、历史消息分组显示服务端实际结果，支持 350 毫秒输入防抖、查看更多分页及部分来源不可用提示。查询限 1–100 个字符；空白不发请求。消息结果可查看带高亮目标的上下文，再进入正常会话；预览本身不自动标记消息已读。搜索同样受当前卡类型与内容范围限制。

输入完整的 `@用户名` 可查找公开个人账号，也可显示服务端返回的公开群组或频道；普通关键词同时搜索公开个人账号，多个匹配项直接显示在公开用户分组。搜索不会自动添加好友。确认添加时提交 `expected_user_id`，由服务器复核用户名仍对应同一账号；不共享手机号，也不自动发送消息。取消、离页、后台、到期或账号/范围变化会清除查询、结果和上下文，旧响应不得恢复这些内容。

专属卡显示 Telegram 原有好友和会话。新激活的时长卡显示本期收到和发出的新消息，包括原有联系人、陌生来信、群组与频道的新消息；激活前的旧消息不展示。打开 App 后会话列表约每 3 秒刷新；停留在某个聊天页时优先刷新当前消息，并约每 5 秒另行刷新其他会话列表。此版本未接入 iOS 后台和锁屏通知。旧的有效时长卡继续使用原先仅限本期新好友私聊的隔离策略，直到本期结束。客户端接受服务端明确返回的 `since_activation_all_v1` 或 `explicit_contacts_v1`，其他策略保持拒绝。服务器负责每个读写接口的内容范围核验。

好友页右上角可按 Telegram 用户名添加好友。只有用户明确点击“添加好友”才提交 `POST /v1/contacts`；允许可选的 `@` 前缀，用户名为 1–32 位 ASCII 字母、数字或下划线且以字母开头。添加到当前 Telegram 账号，不上传手机通讯录、不提供手机号字段，也不自动发送消息。时长卡的旧消息仍受当前范围限制；失败保留输入供重试，取消、离页、后台或范围变更会忽略迟到结果并清除输入。

只有真实服务就绪且卡类型、内容策略与范围匹配时才能加载内容。字段缺失、未知策略、旧模拟响应或范围不完整时拒绝开放聊天，不默认读取原 Telegram 列表。切换用户、分配账号或内容范围时失效旧请求并清除聊天、好友、草稿、已读集合和恢复会话标识；离开好友页会取消迟到的会话跳转。专属账号的保留归属不等于当前使用权，到期仍退出；重新登录后可按服务端允许的规则绑定卡密续期。普通到期保留归属，管理员显式转换账号成功后可解除归属。


会话列表支持左滑置顶、取消置顶和删除聊天记录，全滑不会直接删除。删除弹窗仅提供「删除双方对话」和「取消」；请求仅处理能确认归属本人的消息，双向删除不被允许时服务器拒绝请求，不移除好友。专属账号仅可处理当前服务会话中有可靠依据的个人私聊消息；无依据或不支持的会话由服务器拒绝。置顶和删除使用 `POST /v1/chats/{id}/pin` 与 `/delete`，按用户及内容范围由服务器核验；界面操作成功后重新读取服务端列表。

有效时长卡可在设置中输入一张未使用的时长卡续期，调用 `POST /v1/licenses/renew`；新增时长从原到期时间累加，沿用当前账号、内容范围和登录令牌，不清空已有好友与消息。已到期、其他卡种或已使用卡由服务器拒绝。客户端显示服务器校准的倒计时，轮询及返回前台会同步其他设备续期；旧响应不能回退期限，旧令牌响应不能影响新登录。离页或后台会清除输入并忽略迟到的续期确认，已经提交的服务器操作仍需刷新状态核实。

时长卡到期将退出并清除本机数据。服务器对该 Telegram 账号当前可见的云端聊天和联系人发起全量清理，包括早期用户留下的可见记录；可双向删除时尝试删除双方副本，权限不足时至少清理本账号可见数据。无法完成或核实清理时账号保持停用，不重新分配。该规则不影响专属卡的保留归属。客户端的静态截图和隔离测试不代表真实 Telegram 删除已经联调。

此工程提供两种构建入口：GitHub Actions / Mac 上生成**未签名真机 IPA**，以及自行配置证书后导出已签名 IPA。未签名产物需要你使用自己的证书及匹配的描述文件签名后才能安装。构建成功与否以 Actions 的实际运行和产物校验结果为准；真机功能仍需安装后验收。

0.11.0 的验证结果以对应 Actions 运行的 `build-environment.json`、`ipa-validation.json`、`preview-validation.json` 和截图为准。源码检查不代表已经完成云端编译、证书签名或真机安装；旧版本的构建结果不能用于证明本版通过。

## GitHub Actions 生成未签名 IPA

仓库根目录的 `.github/workflows/ios-unsigned.yml` 使用 GitHub 正式的 `xcode-27` Apple Silicon 运行器，显式选择 `/Applications/Xcode_27.2.app/Contents/Developer`。CI 检查实际 Xcode、真机和模拟器 SDK 均不低于 27，无需配置苹果证书、密码或 Secrets。Apple [Xcode 支持表](https://developer.apple.com/xcode/system-requirements)列出 iOS 15 部署下限；GitHub 的[正式发布公告](https://github.blog/changelog/2026-10-15-xcode-27-runner-image-generally-available/)和[镜像软件清单](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)列出该运行器及 Xcode 27.2。实际构建记录优先于滚动更新的镜像清单。

1. 推送工程到 `main`，或在 Actions → **Build unsigned iOS IPA** 中选择 **Run workflow**。
2. 等待任务成功，在运行页面下载 `BridgeChat-iOS-unsigned-运行序号-尝试次数` artifact（首次构建的名称没有尝试次数后缀）。
3. 解压 artifact，获得 `BridgeChat-0.11.0-unsigned.ipa`、SHA-256、IPA 校验报告、实际 Xcode/SDK/运行器记录，以及可用时生成的中文登录页截图和 OCR 结果。
4. 使用自己的签名工具对 IPA 签名，并配置匹配 Bundle ID 的描述文件，然后安装。

`build-unsigned.sh` 使用 Release、iPhoneOS SDK、`arm64` 架构 Archive，在关闭代码签名后将真实 `.app` 打包到 `Payload/BridgeChat.app`。`verify-unsigned-ipa.py` 检查平台、Mach-O 可执行文件、权限和版本，避免误交付模拟器包或源码压缩包。未签名 IPA 不可直接上传到要求签名的服务器安装发布入口，签名完成后再发布。

Mac 本地执行同一流程：

```sh
bash build-unsigned.sh
```

输出位于 `build/unsigned.随机字符/artifacts/`，每次使用独立目录。本地 Mac 至少需要 Xcode/iOS SDK 26；CI 要求 27 并保留实际版本记录。Windows 可运行 `python verify-unsigned-ipa.py 文件.ipa` 复核下载产物，不能执行 Xcode 构建。

上传源码必须保持 UTF-8；Windows 管道使用 ASCII 转义 JSON，避免本机 GBK 代码页损坏中文。`source-utf8-sha256.json` 记录文本文件的 UTF-8 摘要，CI 在编译前运行 `verify-encoding.py --require-manifest`，构建后启动模拟器检查实际中文显示。修改源码后应同步重新生成摘要清单，不能沿用旧摘要。

构建脚本编译执行 `tests/service-state/main.swift`，以 JSON 解码验证服务状态、卡类型、策略组合、范围缺失与旧响应拒绝；另用独立测试程序 `tests/session/SessionChecks.swift` 与 `tests/session/SearchChecks.swift` 验证实际 `SessionStore` 的加载、退出、后台、账号及内容范围切换，并保留延迟消息和好友请求的竞态检查。测试替身仅编入独立测试程序，不进入 App，也不连接网络或钥匙串；执行结果以本次 CI 记录为准。

原生模拟器检查覆盖浅色、深色、紧凑屏幕和 XXXL 大字登录页，均使用新的模拟设备和真实未登录入口。紧凑设备优先选择可启动的 iPhone SE 第三代或 mini，不支持时记录实际替代型号，不能将其当作 SE 验证。`simulator-selection.json` 和 `preview-validation.json` 记录设备、系统、实际显示设置、图片尺寸及 OCR 文字坐标。截图人工复核与 OCR 只证明相应登录页的显示结果，不证明已登录聊天的滚动、键盘、VoiceOver 或真机行为。

CI 另用 `capture-authenticated-preview.sh` 在临时工程、独立 Bundle ID 和模拟器中显示真实会话、聊天、设置视图，使用合成数据检查已绑定与未绑定布局，以及搜索结果、空状态、公开账号和消息上下文。其产物统一标为 `ios-fixture-*`，另有 `fixture-preview-validation.json`，不能视为真实账号登录或 Telegram 联调结果。测试宿主不进入交付 IPA；脚本核对生产 UI 源码在截图前后保持一致。

## 打开并运行

1. 在安装了 Xcode 的 Mac 上打开 `BridgeChat.xcodeproj`，选择共享 Scheme `BridgeChat`。
2. 配置你自己的 Apple Developer Team、签名证书及匹配 `app.bridgechat.ios` 的描述文件。仓库不包含任何证书私钥或描述文件。
3. 如先用模拟器编译检查，可执行：

```sh
xcodebuild -project BridgeChat.xcodeproj -scheme BridgeChat \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

4. 运行后直接注册本系统账号并登录，在设置中绑定管理员生成的卡密。客户端连接内置地址。成功激活后开始计算有效期；没有符合卡类型要求的可用账号时不消耗卡密。保留专属归属的账号按服务端规则恢复使用权。

本版没有 HTTP 访问例外，API 层只接受固定 HTTPS 协议、主机和端口并拒绝重定向。使用系统信任的证书及 IP 地址身份校验；证书缺失、过期或不受信任时请求失败。服务端必须先完成 HTTPS 迁移。

## 证书签名分发

此项目按证书签名分发准备，没有 App Store 跳转入口。

- **Ad Hoc / Release Testing**：使用你所属团队的有效发行证书和对应描述文件；目标设备须登记并包含在描述文件中。
- **企业内部分发**：仅在你确有适用的 Apple Developer Enterprise Program 权限时，使用对应企业发行证书及描述文件，面向其允许的组织内部使用范围。
- iOS 安装时仍会验证签名、设备资格及描述文件有效期。证书或描述文件失效后需要重新合法签名和发布；此工程没有绕过签名验证的逻辑。

可在 Xcode 中 Archive，再从 Organizer 导出；也可使用已提供的脚本：

```sh
export BRIDGECHAT_TEAM_ID='YOUR_TEAM_ID'
export BRIDGECHAT_PROFILE_NAME='YOUR_PROFILE_NAME'
export BRIDGECHAT_SIGNING_IDENTITY='Apple Distribution'
export BRIDGECHAT_EXPORT_METHOD='release-testing'
bash macbuild.sh
```

脚本首先检查本机 `xcodebuild -help` 是否支持所选导出方式，然后使用手动签名 Archive 并导出到 `build/export`。旧版 Xcode 若只支持旧名称，可明确设置 `BRIDGECHAT_EXPORT_METHOD=ad-hoc`；具有合法企业分发资格时可设为 `enterprise`。以当前安装的 Xcode 和实际描述文件支持的方式为准。`ExportOptions.plist.example` 是不含私密资料的配置示例。

不要把 `.p12`、私钥密码或 `.mobileprovision` 提交到工程。构建时需要证书及其私钥已在 Mac 钥匙串中、对应描述文件已安装。要使后续更新覆盖原 App，应保持匹配的 Bundle ID、签名身份与描述文件，并递增 Build。

## 更新入口

新 IPA 需自行签名安装。HTTPS 部署完成后，安装清单仍须由 iOS 验证证书、签名和设备资格；App 不会静默替换自身。

IPA 打包和后台发布由整个项目的升级工具处理。本 iOS 工程不会把管理员密钥或服务器控制密钥放入 App。

## 会话与有效期

- 访问令牌保存在 `WhenUnlockedThisDeviceOnly` 钥匙串项；用户名、密码、激活码、聊天正文不会持久写入 UserDefaults 或磁盘聊天数据库。不再读取或保存 UserDefaults 的服务器地址，旧令牌只在保存的服务地址与内置地址一致时恢复，否则清理并重新登录。
- API 请求使用临时 URLSession、无磁盘缓存，拒绝重定向，不会把 Bearer 令牌跟随跳转发送到其他来源。
- 激活有效期使用服务器返回的 `server_time` 与 `expires_at` 计算单调时钟截止时间。缓存期限到达时先隐藏内容并核对服务器是否已由其他设备续期；确认已到期或无法核实则退出并清除钥匙串令牌、好友、消息和当前会话。后台已隐藏并清除私密列表，返回前台先核对授权，验证前不恢复聊天。当前令牌的有效 401 同样退出，迟到的旧令牌或续期前响应不能撤销较新的有效状态。
- `account_id` 表示当前使用权；`reserved_account_id` 仅表示专属账号保留归属，不能单独开启聊天。客户端将 `license_kind`、`content_policy` 与 `content_scope` 一并核对；服务端仍负责隔离内容与保存必要的授权会话。
- 授权响应顶层始终包含上述三个范围字段；无当前授权时显式为 `null`。有效组合为 `exclusive / telegram_full`、`timed / explicit_contacts_v1` 或 `timed / since_activation_all_v1`，且范围标识非空。`policy_pending` 表示服务端准备内容范围中，此时不加载联系人或消息；旧版本缺字段的响应也不能开启内容或激活入口。
- 进入后台时清空展示数据并显示遮罩；重新进入前台需重新验证服务端状态。进程重启后不恢复历史聊天正文，须在线确认授权后才重新加载。
- 前台约每 3 秒轮询，历史窗口 50–200 条，每次替换完整窗口，反映编辑及删除。仅将实际落在消息视口中的收到消息提交已读。未知媒体和定时消息沿用服务器占位显示。
- 同一发送尝试的重试复用 UUID，避免超时重试直接导致重复消息。`pending` 表示尚在发送，`sent` 不代表对方已读。

## Mac / 真机验收清单

Release 真机架构 Archive、未签名 IPA 结构和四种登录页显示检查须在对应 CI 运行中全部通过；以下真机验收仍需完成：

1. 配置实际证书与描述文件完成签名，在适用的真机安装启动；模拟器检查只覆盖报告中列出的启动和登录页显示状态。
2. 验证注册、错误密码、无空闲账号、激活成功及同一个激活码重复兑换；验证有效时长卡续期累加、重复卡拒绝、原会话保留以及另一设备续期同步。
3. 管理员停用用户或撤销激活后，确认 App 收到 401 并清空私密界面。
4. 使用短时长测试激活码，验证前台、后台后返回、断网及重启后的到期行为。
5. 发送、接收、重试、加载更多、删除消息及滚动已读；检查前后台切换不泄露聊天截图。
6. 对合法登记设备安装签名 IPA，再发布更高 Build，验证同源 HTTPS 安装页与系统安装提示。

官方资料：[Xcode 分发流程](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)、[Archive 导出文件](https://help.apple.com/xcode/mac/current/en.lproj/deva1f2ab5a2.html)、[命令行构建与导出](https://developer.apple.com/library/archive/technotes/tn2339/_index.html)、[Keychain Services](https://developer.apple.com/documentation/security/keychain-services)。
