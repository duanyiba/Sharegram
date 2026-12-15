# Swiftgram 聊天交互核对

本版参考了 [Swiftgram 的 Telegram-iOS 源码](https://github.com/Swiftgram/Telegram-iOS)。只借鉴交互和布局方式，Bridgegram 的实现使用当前 SwiftUI 与既有服务器接口。

| 行为 | 上游实现 | Bridgegram 0.9.0 |
| --- | --- | --- |
| 图片消息 | [媒体气泡](https://github.com/Swiftgram/Telegram-iOS/blob/master/submodules/TelegramUI/Components/Chat/ChatMessageMediaBubbleContentNode/Sources/ChatMessageMediaBubbleContentNode.swift)按图片比例计算实际显示大小，再安排气泡尺寸。 | 图片视图在可用屏宽和最大高度内按预览图比例缩放。纯图片没有额外的宽文字气泡。带说明文字时，文字跟随图片宽度。 |
| 编辑消息 | [编辑菜单](https://github.com/Swiftgram/Telegram-iOS/blob/master/submodules/TelegramUI/Sources/Chat/ChatInterfaceStateContextMenus.swift)触发编辑状态，[聊天输入区](https://github.com/Swiftgram/Telegram-iOS/blob/master/submodules/TelegramUI/Sources/Chat/ChatControllerLoadDisplayNode.swift)加载原消息文本。 | 在原聊天输入框修改。取消时恢复进入编辑前的草稿、引用和提及。保存后重新读取会话。 |
| 删除与撤回 | [删除选项](https://github.com/Swiftgram/Telegram-iOS/blob/master/submodules/TelegramUI/Sources/ChatControllerAdminBanUsers.swift)根据可用权限展示本地删除或双方删除，并优先使用靠近消息的小菜单。 | 使用系统小型确认弹窗列出仅为自己删除、为所有人撤回和取消。提交时仍由服务器校验消息归属、内容范围和 Telegram 权限。 |
| 贴纸和表情 | [Telegram 贴纸网格](https://github.com/Swiftgram/Telegram-iOS/blob/master/submodules/TelegramUI/Components/Chat/ChatMediaInputStickerGridItem/Sources/ChatMediaInputStickerGridItem.swift)显示账号可用贴纸，[贴纸消息](https://github.com/Swiftgram/Telegram-iOS/blob/master/submodules/TelegramUI/Components/Chat/ChatMessageStickerItemNode/Sources/ChatMessageStickerItemNode.swift)独立渲染贴纸文件。 | Telegram 贴纸仍从已授权账号可用列表获取。新增的 [Twemoji 小表情](THIRD_PARTY_ASSETS.md)是本地选择图案，点击后在输入框插入 Unicode 表情。 |

当前服务器协议没有提供可提前判断每条消息是否允许双向删除的能力字段。0.9.0 为当前时长卡的私聊来信提供单方删除入口，只有全部选择本人发出的消息才显示双方撤回。服务器仍会核验本期归属和 Telegram 权限；如果 Telegram 拒绝，客户端显示失败原因，消息不会被当成已删除。详细验证以 0.9.0 的构建记录和真机测试为准。
