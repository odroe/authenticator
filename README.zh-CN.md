# Open Authenticator

**优先为 Apple 生态设计的个人凭据管理器，统一管理登录密码、验证码、通行密钥和恢复码。** 可以先存一个登录账号，也可以从一枚验证码开始，随后把其他登录方式补到同一个账号里。

[English](README.md) · [iPhone](docs/images/iphone.png) · [Android](docs/images/android.png) · [安全与恢复](docs/SECURITY.md) · [Apple 工程配置](docs/APPLE.md)

![Mac 版的资料库、账号列表与凭据详情](docs/images/mac-dark.png)

*截图来自实际运行的应用，使用虚构账号和公开测试向量。*

## 日常使用

- **查找账号**　按服务名称、用户名或网站搜索，或从收藏、密码、验证码、通行密钥和恢复码分类进入。Mac 宽窗口同时展示列表与详情，手机和 iPad 分屏会按可用空间调整。
- **管理密码**　在编辑器中生成密码。本机安全检查会找出重复使用、过短或仅重复单个字符的密码。
- **添加验证码**　可扫码、选图、粘贴设置链接或手动输入密钥。保存前核对 TOTP、HOTP 或 Steam Guard 参数。支持 Google Authenticator 迁移码及 Microsoft 账号的逐项设置指引。
- **使用恢复码**　复制后仍会保留原码，等服务端接受后再标记为已使用。
- **使用通行密钥**　在已配置 Apple 服务的版本里，先从系统「自动填充」启用 Open Authenticator，再从网站或应用发起创建。可按提示选择 iCloud 或加密文件。使用文件时，请存到另一台设备能访问的位置并单独保管文件密码。也可随后从详情页另存 iCloud 副本。换机时选择「通行密钥 → 恢复通行密钥」。网站和用户名相同的登录账号会显示关联的通行密钥。

## 平台支持

| 功能 | iPhone / iPad | Mac | Android |
| --- | --- | --- | --- |
| 本地加密、密码、验证码、恢复码、可选应用锁 | iOS 15+ | macOS 12+ | Android 7+ |
| 密码自动填充与可选 iCloud 同步¹ | iOS 15+ | macOS 12+ | — |
| 通行密钥注册和登录¹ | iOS 17+ | macOS 14+ | — |
| 数字 TOTP 自动填充¹ | iOS 18+ | macOS 15+ | — |
| 从系统自动填充保存或更新密码¹ | iOS 26.2+ | — | — |

¹ 需要 [Connected 构建与相应的 Apple 权限](docs/APPLE.md)。默认构建使用本地模式。系统凭据提供程序与 iCloud 仍需完成签名真机和多设备联测。

Android 发行版无需联网权限，二维码识别使用内置模型。

本地密码库始终使用 SQLCipher 加密。「设置 → 应用锁」可额外要求系统身份验证。同步会传播更改和删除，请在换机前保留独立的恢复方式。通行密钥、包含 HOTP 的整条账号、本地排序和应用锁不参与同步。[了解迁移、冲突和密钥丢失时的处理方式](docs/SECURITY.md)。

Mac 快捷键包括 **⌘F** 搜索、**⌘N** 添加、**⌘G** 生成密码、**⌘,** 打开设置、**⌘L** 锁定或设置应用锁。分栏时可用 **↑** 和 **↓** 在筛选出的账号和通行密钥之间切换。

## 开发

使用 Flutter 3.50+ 和 Dart 3.14+。构建 iOS 版需要带有 iOS 26.2+ SDK 的 Xcode 和 CocoaPods。根目录是 Dart workspace，应用直接使用本地 [hotp](pub/hotp/) 和 [totp](pub/totp/) 包。请保留应用标识 `odroe.ootp.authenticator` 以支持原地升级。详见[构建和测试命令](README.md#build-and-test)。

请勿在公开议题、测试样例或截图中附上真实凭据、二维码、设置链接或密码库文件。

[MIT 许可](LICENSE) · [原生依赖许可](assets/licenses/)
