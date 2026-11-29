<p align="center">
  <img src="docs/screenshots/app-icon.png" alt="" width="96" height="96">
</p>

<h1 align="center">飞书截图助手</h1>

<p align="center">
  FeishuShot · macOS 菜单栏截图与录屏工具
</p>

<p align="center">
  <strong><a href="https://github.com/Simpleyyt/FeishuShot/releases/latest/download/FeishuShot.dmg">下载 FeishuShot.dmg</a></strong><br>
  Apple Silicon · macOS 14 或更新版本
</p>

<p align="center">
  <a href="#安装">安装</a> · <a href="#功能与用法">功能与用法</a> · <a href="#开发与构建">开发与构建</a>
</p>

<p align="center">
  <img src="docs/screenshots/editor.png" alt="FeishuShot 截图编辑器，示例文档上有红色矩形、箭头和文字标注，下方是编辑工具栏" width="920">
</p>

按 `⇧⌘A` 截图，按 `⇧⌘R` 录屏。截图标注、文字识别和录屏都在本机处理。

## 安装

GitHub Release 提供 **Apple Silicon 版安装包**，需要 **macOS 14 或更新版本**。安装包已通过 Developer ID 签名和 Apple 公证。当前仓库为私有，下载时请登录有访问权限的 GitHub 账号。[查看 Release 与版本说明](https://github.com/Simpleyyt/FeishuShot/releases/latest)

1. 下载并打开 [FeishuShot.dmg](https://github.com/Simpleyyt/FeishuShot/releases/latest/download/FeishuShot.dmg)，把「飞书截图助手」拖到「应用程序」，再从「应用程序」启动。
2. 在首次运行指引中点「打开系统设置」，进入「隐私与安全性」下的「屏幕与系统音频录制」。将小窗里的应用图标拖入授权列表，或点「+」从「应用程序」中添加，然后打开开关。
3. 如果系统要求重新启动，可以回到引导页点「重新打开应用」。普通截图只需屏幕录制权限，麦克风和摄像头在启用相应录屏选项时才需要授权。

Intel Mac 或需要自行编译时，见 [开发与构建](#开发与构建)。

<details>
<summary>从本地测试版升级后需要重新授权？</summary>

本地构建默认使用临时签名。从临时签名版换成正式签名的 Release 时，macOS 可能要求重新授权一次。遇到旧条目无法识别新版时，先移除旧条目，再从「应用程序」添加当前版本。后续 Release 使用同一开发者团队的 Developer ID 签名时，可以延续原有的签名身份。

</details>

## 功能与用法

### 截图、标注与保存

1. **选取画面。** 按 `⇧⌘A`，拖出选区或点击高亮窗口。也可以从菜单栏截取全屏。
2. **添加标注。** 用矩形、圆形、直线、箭头、画笔、文字或标签标出重点。也可用马赛克遮挡敏感信息，或添加局部高亮和水印。选框有标注时，位置和大小会锁定。取消绘制工具后，可以从框外重新圈选。
3. **复制、保存或贴图。** 点绿色「完成」复制截图。点「下载」打开 PNG 保存窗口，默认定位到桌面。点「固定到屏幕」可把截图留在桌面上参考。

### 滚动截图

1. 打开截图界面，在模式栏切到「滚动截图」并圈选需要拼接的内容。
2. 点「开始滚动截图」后匀速滚动页面。也可以点「自动滚动」，这个选项需要额外授予辅助功能权限。
3. 用绿色按钮结束拼接，再按需裁剪、复制或保存长图。

### 提取文字与翻译

- **提取文字。** 在模式栏或编辑工具栏中点「提取文字」。识别后可以选中并复制需要的文字。
- **识别二维码。** 在编辑工具栏中点「识别二维码」，读取选区中的二维码。
- **翻译截图。** 在编辑工具栏的「翻译」菜单里选择目标语言，译文会替换选区中的原文。需要 macOS 15 或更新版本，以及系统中已安装的对应语言包。

### 录屏

1. 按 `⇧⌘R`，或在截图模式栏选择「录屏」，然后拖拽圈选录制区域。
2. 选择 MP4 或 GIF，再点「开始录制」。MP4 支持系统声音和麦克风，麦克风需要 macOS 15 或更新版本。录制时也可以按需打开摄像头叠加、鼠标高亮或点击效果。
3. 点「结束录制」。在预览窗口拖动时间轴两端裁剪片段，然后下载或复制到剪贴板。

<p align="center">
  <img src="docs/screenshots/recording.png" alt="录屏面板，显示 MP4、GIF 和录制选项" width="360">
</p>

### 快捷键与飞书共存

从菜单栏打开「设置」，或重新打开应用进入设置。截图和录屏快捷键都可更改，也能设置开机启动、菜单栏图标和语言。

「飞书运行时暂停本应用截图」默认开启。飞书运行期间，飞书截图助手会让出快捷键，退出飞书后自动恢复。如果要同时使用两个应用，可以在设置中关闭这个开关，并给它们设置不同的快捷键。

<p align="center">
  <img src="docs/screenshots/settings.png" alt="设置页中的快捷键、飞书共存选项和屏幕录制权限" width="586">
</p>

## 开发与构建

需要 macOS 14 或更新版本，以及带 macOS SDK 的 Xcode 或 Command Line Tools。在仓库根目录运行下面的命令。

```bash
swift build
swift test
scripts/build.sh --dmg
```

应用和安装包分别输出到 `dist/飞书截图助手.app` 和 `dist/FeishuShot.dmg`。只构建 App 时可省略 `--dmg`。更多本地验证方式见 [AGENTS.md](AGENTS.md)。

<details>
<summary>GitHub Actions 签名与公证</summary>

推送到 `main` 或创建、更新面向 `main` 的拉取请求时，[macOS Tests](.github/workflows/macos-build.yml) 运行 Swift 测试。

发布 GitHub Release 时，[macOS Signed Build](.github/workflows/macos-sign.yml) 从该标签对应的提交构建 Apple Silicon 版 DMG，并自动签名、公证和校验。在仓库 **Settings → Secrets and variables → Actions** 的 **Repository secrets** 下添加以下五项。

- `MACOS_CERTIFICATE_BASE64` 为含私钥的 Developer ID Application `.p12` 文件，使用 Base64 编码。
- `MACOS_CERTIFICATE_PASSWORD` 为导出 `.p12` 时设置的密码。
- `APPLE_API_KEY_BASE64` 为 App Store Connect 团队 API 密钥 `.p8` 文件，使用 Base64 编码。
- `APPLE_API_KEY_ID` 和 `APPLE_API_ISSUER_ID` 分别为团队 API 密钥的 Key ID 和团队的 Issuer ID。

两个文件可以在仓库根目录中通过终端直接编码并上传。将示例路径换成自己的本地文件路径。

```bash
base64 -i "/path/to/DeveloperID.p12" | gh secret set MACOS_CERTIFICATE_BASE64
base64 -i "/path/to/AuthKey_KEYID.p8" | gh secret set APPLE_API_KEY_BASE64
gh secret set MACOS_CERTIFICATE_PASSWORD
gh secret set APPLE_API_KEY_ID
gh secret set APPLE_API_ISSUER_ID
```

配置完成后，在 **Releases** 中发布一个 Release，选择包含该工作流的版本标签。发布后会自动构建。签名、公证和校验通过后，`FeishuShot.dmg` 会出现在该 Release 的 **Assets** 中。Actions 运行页也保留安装包 14 天。

</details>

<details>
<summary>截图组件参考资源</summary>

编辑工具栏的图标、顺序、配色和文案参考飞书 8.6.20 的截图组件。飞书的截图界面为原生实现，图标以 Chromium 矢量图标的形式编译在 `Lark Framework` 中，文案位于 `.pak` 资源包中。

- `_tools/unpak.py` 和 `_tools/pakstrings.py` 解包 `.pak`，导出图片和文案。
- `_tools/vecicons.py` 在 Mach-O 中按名称查找并导出 `gfx::VectorIcon` 命令流。
- `_tools/gen_icons.py` 生成图标数据源文件。[FeishuIconData.swift](Sources/FeishuShot/Editor/FeishuIconData.swift)
- `_tools/iconsheet.swift` 渲染图标总览以核对效果。

本地的 `_feishu/`、`_extract/` 和 `_ref/` 用于参考，构建无需这些目录。截图与标注效果仍在对照验证，部分边缘渲染和录屏界面存在差异。

</details>

## 许可证

项目基于 [wxShot](https://github.com/ntfstool/wxShot)，代码使用 [MIT 许可证](LICENSE)，并保留了 [PermissionFlow 的 MIT 许可证](ThirdParty/PermissionFlow/LICENSE)。飞书名称、图标和文案适用各自的授权条款。
