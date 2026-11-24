# 飞书截图助手（FeishuShot）

飞书截图助手是一款独立的 macOS 菜单栏工具，支持截图、标注、OCR、离线翻译、滚动截图和录屏。项目基于 [wxShot](https://github.com/ntfstool/wxShot)。

- 默认快捷键 `⇧⌘A`，与飞书截图一致。
- 工具栏的图标、顺序、配色和提示语取自飞书 8.6.20 的截图组件。
- 飞书运行时自动停用快捷键，把截图交还给飞书；飞书退出后恢复。可在设置里改成始终使用飞书截图助手。
- 不联网：上游的匿名统计和更新检查都已关闭。

## 构建

需要 macOS 14 或更新版本，以及带 macOS SDK 的 Xcode 或 Command Line Tools。

```bash
swift build && swift test
scripts/build.sh            # 生成 dist/FeishuShot.app（ad-hoc 签名）
```

首次打开需要在「系统设置 › 隐私与安全性 › 屏幕录制」里允许飞书截图助手。再次打开 App 即可进入设置。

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
