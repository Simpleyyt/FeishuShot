# 飞书截图助手（FeishuShot）

飞书截图助手是一款独立的 macOS 菜单栏工具，支持截图、标注、OCR、离线翻译、滚动截图和录屏。项目基于 [wxShot](https://github.com/ntfstool/wxShot)。

- 默认按 `⇧⌘A` 截图，按 `⇧⌘R` 进入录屏选区。
- 工具栏的图标、顺序、配色和提示语取自飞书 8.6.20 的截图组件。
- 「飞书运行时暂停本应用截图」开关默认开启。飞书运行时暂停本应用的截图和快捷键，退出后自动恢复。可在设置里关闭。
- 不联网：上游的匿名统计和更新检查都已关闭。

## 构建

需要 macOS 14 或更新版本，以及带 macOS SDK 的 Xcode 或 Command Line Tools。

```bash
swift build && swift test
scripts/build.sh            # 生成 dist/飞书截图助手.app（ad-hoc 签名）
```

首次打开会显示使用指引。点击「打开系统设置」，把小窗里的飞书截图助手拖入「隐私与安全性 › 屏幕与系统音频录制」列表。也可以点「+」添加。完成指引后，再次打开 App 即可进入应用设置。

## GitHub Actions

推送到 `main`、创建或更新面向 `main` 的拉取请求时，**macOS Tests** 运行 Swift 测试。

发布 GitHub Release 时，**macOS Signed Build** 会从该 Release 的标签对应提交构建。发布前，将工作流推送到 GitHub，确保发布标签包含工作流，并在 **Settings → Environments** 创建 `macos-release` 环境，添加以下 Secrets。

| Secret | 内容 |
| --- | --- |
| `MACOS_CERTIFICATE_BASE64` | 包含私钥的 Developer ID Application `.p12` 文件，Base64 编码 |
| `MACOS_CERTIFICATE_PASSWORD` | 导出该 `.p12` 时设置的密码 |
| `APPLE_API_KEY_BASE64` | App Store Connect 团队 API 密钥 `.p8` 文件，Base64 编码 |
| `APPLE_API_KEY_ID` | 团队 API 密钥的 Key ID |
| `APPLE_API_ISSUER_ID` | App Store Connect 团队的 Issuer ID |

发布流程会自动签名、公证并校验 Apple Silicon 版 DMG。可在该次运行的 **Artifacts** 下载 `FeishuShot.dmg`，保留期为 14 天。

## 飞书资源从哪来

飞书的截图界面是原生实现，图标以 Chromium 矢量图标的形式编译在 `Lark Framework` 里，文案在 `.pak` 资源包里。`_tools/` 下的脚本负责提取：

| 脚本 | 作用 |
| --- | --- |
| `unpak.py` / `pakstrings.py` | 解包 `.pak`，导出图片和中英文文案 |
| `vecicons.py` | 从 Mach-O 里按图标名找到 `gfx::VectorIcon`，导出命令流 |
| `gen_icons.py` | 生成 `Sources/FeishuShot/Editor/FeishuIconData.swift` |
| `iconsheet.swift` | 把全部图标渲染成一张图，用于核对 |

`_feishu/`（飞书副本）、`_extract/`（提取结果）和 `_ref/`（wxShot 原始代码）只是素材，不参与构建。

## 已知限制

- 默认在飞书运行时让出截图快捷键。手动选择始终使用本工具时，可以给两个应用设置不同的快捷键。
- 离线翻译需要 macOS 15 或更新版本，以及系统已安装的对应翻译语言包。录屏的麦克风和摄像头仅在开启相应选项时需要权限。
- 截图和标注效果仍在对照验证。部分边缘渲染和录屏界面存在差异。

## 许可证

项目代码使用 [MIT 许可证](LICENSE)，并保留 [PermissionFlow 的 MIT 许可证](ThirdParty/PermissionFlow/LICENSE)。飞书名称、图标和文案适用各自的授权条款。
