# BridgeChat iOS 用户客户端

原生 SwiftUI 工程，目标 iOS 15 或更高，Bundle ID 为 `app.bridgechat.ios`，版本 `0.4.0`，Build `9`。iOS 26 及以上采用原生 Liquid Glass，旧版 iOS 使用兼容外观。用户接口固定为 `http://203.91.74.14:9979`，不提供地址填写或切换入口。只提供用户注册、登录、激活码兑换、会话和文字聊天；没有后台管理界面，也不要求手机端输入 Telegram 手机号、验证码或两步验证密码。

登录后可进入会话和设置主界面，激活入口位于设置。只有明确的真实 Telegram 服务就绪状态才能加载及发送聊天；服务未配置、旧服务器模拟状态或缺少模式不会获得聊天权限。真实服务的未分配用户才可提交激活码。离开就绪状态清空聊天及待发送内容；每次消息请求前后检查状态，防止过期响应重新填回消息。

此工程提供两种构建入口：GitHub Actions / Mac 上生成**未签名真机 IPA**，以及自行配置证书后导出已签名 IPA。未签名产物需要你使用自己的证书及匹配的描述文件签名后才能安装。构建成功与否以 Actions 的实际运行和产物校验结果为准；真机功能仍需安装后验收。

0.4.0 的验证结果以对应 Actions 运行的 `build-environment.json`、`ipa-validation.json`、`preview-validation.json` 和截图为准。配置升级不代表已经完成云端编译、证书签名或真机安装；旧版本的构建结果不能用于证明本版通过。

## GitHub Actions 生成未签名 IPA

仓库根目录的 `.github/workflows/ios-unsigned.yml` 使用 GitHub 正式的 `xcode-27` Apple Silicon 运行器，显式选择 `/Applications/Xcode_27.2.app/Contents/Developer`。CI 检查实际 Xcode、真机和模拟器 SDK 均不低于 27，无需配置苹果证书、密码或 Secrets。Apple [Xcode 支持表](https://developer.apple.com/xcode/system-requirements)列出 iOS 15 部署下限；GitHub 的[正式发布公告](https://github.blog/changelog/2026-10-15-xcode-27-runner-image-generally-available/)和[镜像软件清单](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)列出该运行器及 Xcode 27.2。实际构建记录优先于滚动更新的镜像清单。

1. 推送工程到 `main`，或在 Actions → **Build unsigned iOS IPA** 中选择 **Run workflow**。
2. 等待任务成功，在运行页面下载 `BridgeChat-iOS-unsigned-运行序号-尝试次数` artifact（首次构建的名称没有尝试次数后缀）。
3. 解压 artifact，获得 `BridgeChat-0.4.0-unsigned.ipa`、SHA-256、IPA 校验报告、实际 Xcode/SDK/运行器记录，以及四种中文登录页截图和 OCR 结果。
4. 使用自己的签名工具对 IPA 签名，并配置匹配 Bundle ID 的描述文件，然后安装。

`build-unsigned.sh` 使用 Release、iPhoneOS SDK、`arm64` 架构 Archive，在关闭代码签名后将真实 `.app` 打包到 `Payload/BridgeChat.app`。`verify-unsigned-ipa.py` 检查平台、Mach-O 可执行文件、权限和版本，避免误交付模拟器包或源码压缩包。未签名 IPA 不可直接上传到要求签名的服务器安装发布入口，签名完成后再发布。

Mac 本地执行同一流程：

```sh
bash build-unsigned.sh
```

输出位于 `build/unsigned.随机字符/artifacts/`，每次使用独立目录。本地 Mac 至少需要 Xcode/iOS SDK 26；CI 要求 27 并保留实际版本记录。Windows 可运行 `python verify-unsigned-ipa.py 文件.ipa` 复核下载产物，不能执行 Xcode 构建。

上传源码必须保持 UTF-8；Windows 管道使用 ASCII 转义 JSON，避免本机 GBK 代码页损坏中文。`source-utf8-sha256.json` 记录文本文件的 UTF-8 摘要，CI 在编译前运行 `verify-encoding.py --require-manifest`，构建后启动模拟器检查实际中文显示。修改源码后应同步重新生成摘要清单，不能沿用旧摘要。

构建脚本编译执行 `tests/service-state/main.swift`，以真实 JSON 解码响应验证服务状态；另用独立测试程序 `tests/session/SessionChecks.swift` 验证实际 `SessionStore` 的加载、退出、后台及账号切换。测试替身仅编入独立测试程序，不进入 App，也不连接网络或钥匙串。

原生模拟器检查覆盖浅色、深色、紧凑屏幕和 XXXL 大字登录页，均使用新的模拟设备和真实未登录入口。紧凑设备优先选择可启动的 iPhone SE 第三代或 mini，不支持时记录实际替代型号，不能将其当作 SE 验证。`simulator-selection.json` 和 `preview-validation.json` 记录设备、系统、实际显示设置、图片尺寸及 OCR 文字坐标。截图人工复核与 OCR 只证明相应登录页的显示结果，不证明已登录聊天的滚动、键盘、VoiceOver 或真机行为。

CI 另用 `capture-authenticated-preview.sh` 在临时工程、独立 Bundle ID 和模拟器中显示真实会话、聊天、设置视图，使用合成数据检查已绑定与未绑定布局。其产物统一标为 `ios-fixture-*`，另有 `fixture-preview-validation.json`，不能视为真实账号登录或 Telegram 联调结果。测试宿主不进入交付 IPA；脚本核对生产 UI 源码在截图前后保持一致。

## 打开并运行

1. 在安装了 Xcode 的 Mac 上打开 `BridgeChat.xcodeproj`，选择共享 Scheme `BridgeChat`。
2. 配置你自己的 Apple Developer Team、签名证书及匹配 `app.bridgechat.ios` 的描述文件。仓库不包含任何证书私钥或描述文件。
3. 如先用模拟器编译检查，可执行：

```sh
xcodebuild -project BridgeChat.xcodeproj -scheme BridgeChat \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

4. 运行后直接注册本系统账号并登录，再兑换管理员生成的激活码。客户端连接内置地址。仅成功分配空闲 Telegram 账号后开始计算时长；没有可用账号时应保留激活码等待管理员处理。

本版根据指定部署地址对 `203.91.74.14` 设置 HTTP 访问例外，API 层只接受固定协议、主机和端口并拒绝重定向。HTTP 不加密登录凭据和消息；后续切换 HTTPS 时需修改统一地址配置并重新构建，不能仅在客户端外部更改地址。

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

当前 HTTP 部署不支持 iOS 的 HTTPS 安装清单流程，账号页面说明暂不支持应用内安装更新；新 IPA 需自行签名安装。未来切换 HTTPS 后才使用同源 HTTPS 安装入口，由 Safari/iOS 验证证书并确认安装。App 不会静默替换自身。

IPA 打包和后台发布由整个项目的升级工具处理。本 iOS 工程不会把管理员密钥或服务器控制密钥放入 App。

## 会话与有效期

- 访问令牌保存在 `WhenUnlockedThisDeviceOnly` 钥匙串项；用户名、密码、激活码、聊天正文不会持久写入 UserDefaults 或磁盘聊天数据库。不再读取或保存 UserDefaults 的服务器地址，旧令牌只在保存的服务地址与内置地址一致时恢复，否则清理并重新登录。
- API 请求使用临时 URLSession、无磁盘缓存，拒绝重定向，不会把 Bearer 令牌跟随跳转发送到其他来源。
- 激活有效期使用服务器返回的 `server_time` 与 `expires_at` 计算单调时钟截止时间，前台定时退出，返回前台也会再次检查。到期及服务器返回 401 时清除钥匙串令牌、消息列表和当前会话。
- 进入后台时清空展示数据并显示遮罩；重新进入前台需重新验证服务端状态。进程重启后不恢复历史聊天正文，须在线确认授权后才重新加载。
- 前台约每 3 秒轮询，历史窗口 50–200 条，每次替换完整窗口，反映编辑及删除。仅将实际落在消息视口中的收到消息提交已读。未知媒体和定时消息沿用服务器占位显示。
- 同一发送尝试的重试复用 UUID，避免超时重试直接导致重复消息。`pending` 表示尚在发送，`sent` 不代表对方已读。

## Mac / 真机验收清单

Release 真机架构 Archive、未签名 IPA 结构和四种登录页显示检查须在对应 CI 运行中全部通过；以下真机验收仍需完成：

1. 配置实际证书与描述文件完成签名，在适用的真机安装启动；模拟器检查只覆盖报告中列出的启动和登录页显示状态。
2. 验证注册、错误密码、无空闲账号、激活成功及同一个激活码重复兑换。
3. 管理员停用用户或撤销激活后，确认 App 收到 401 并清空私密界面。
4. 使用短时长测试激活码，验证前台、后台后返回、断网及重启后的到期行为。
5. 发送、接收、重试、加载更多、删除消息及滚动已读；检查前后台切换不泄露聊天截图。
6. 对合法登记设备安装签名 IPA，再发布更高 Build，验证同源 HTTPS 安装页与系统安装提示。

官方资料：[Xcode 分发流程](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)、[Archive 导出文件](https://help.apple.com/xcode/mac/current/en.lproj/deva1f2ab5a2.html)、[命令行构建与导出](https://developer.apple.com/library/archive/technotes/tn2339/_index.html)、[Keychain Services](https://developer.apple.com/documentation/security/keychain-services)。
