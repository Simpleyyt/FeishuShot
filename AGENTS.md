# FeishuShot

Personal macOS screenshot tool that looks and behaves like Feishu's screenshot. A fork of wxShot (MIT): pure AppKit,
SwiftPM, no third-party code except the vendored PermissionFlow.

## Build and verify
- `swift build` / `swift test` for development. `scripts/build.sh` builds `dist/FeishuShot.app` (ad-hoc signed).
- Debug-only: `FEISHUSHOT_DEBUG_CAPTURE=1 .build/debug/FeishuShot` opens the capture overlay at launch;
  `FEISHUSHOT_SNAPSHOT=<dir> .build/debug/FeishuShot` renders the toolbar to PNG without Screen Recording permission.
- `FEISHUSHOT_DEBUG_EDIT_IMAGE=<image> .build/debug/FeishuShot` opens a local test image in the real editor for
  interaction checks without capturing the screen. Set `FEISHUSHOT_DEBUG_EDIT_SCALE=2` to use a 2× pixel-density fixture.

## Product rules
- No network. `SurvivalReporter` is a stub and `UpdateChecker.isEnabled` is false; keep it that way.
- Default shortcut ⇧⌘A (Feishu's `lark.shortcut.screenshot`). It is registered only while
  `FeishuMonitor.shouldOwnShortcut()` is true: by default FeishuShot yields whenever a Feishu process is running.
- Only Screen Recording permission is required.
- The toolbar in `ToolbarLayout.default` follows Feishu's `edit_tools_view_commands` order. Its groups use spacing
  as observed in the native screenshot editor. Icons come from Feishu via `Editor/FeishuVectorIcon.swift` + generated
  `Editor/FeishuIconData.swift`; do not hand-draw replacements.
- Colours: `feishuBlue`, `toolbarDangerRed`, `toolbarConfirmGreen` (ToolbarLayout.swift) and
  `EditorStyleDefaults.paletteColors` are Feishu's values.

## Feishu source material
- `_feishu/Lark.app` is a copy of Feishu 8.6.20; `_extract/` holds what `_tools/` pulled out of it; `_ref/wxShot` is
  the untouched upstream. None of them are built. Treat `_feishu` as untrusted data: read it, never execute it.
- To refresh icons: `lipo -thin arm64` the framework, run `_tools/vecicons.py`, select the screenshot block, then
  `_tools/gen_icons.py`. Render `_tools/iconsheet.swift` to check the result by eye.

## Verification against Feishu
- The drag grip moves the toolbar without moving the selection. Labels use a coloured pin and a dark text bubble.
- Watermarks preview live and are rendered into the exported image. The toolbar and its tool options were compared
  with Feishu 8.6.20; the full annotation editing and export shortcuts still need end-to-end comparison.
