import AppKit

/// Stable identifier for every button that can appear in the editor's
/// toolbars. Raw values are persisted in `UserDefaults`, so existing cases
/// must never be renamed — only added or deprecated.
enum ToolbarItemID: String, Codable, CaseIterable {
    // Annotation tools (toggle an `EditTool`)
    case rectangle
    case ellipse
    case arrow
    case line
    case pen
    case marker
    case spotlight
    case watermark
    case mosaic
    case eraser
    case magnifier
    case numbered
    case label
    case text
    case qrCode
    case emoji
    case insertImage
    // Stateful actions
    case colorPicker
    case undo
    case redo
    case moveToolbar = "moveSelection"
    case scrollCapture
    case rotate
    case beautify
    case ocr
    case screenshotTranslate
    // Output actions
    case save
    case upload
    case pin
    case record
    case close
    case confirm
    case settings
    case share
    case more
}

extension ToolbarItemID {
    /// How the button behaves — drives which `on*` callback it fires and
    /// whether it carries a persistent selected/active state.
    enum Kind {
        /// Annotation tool — selecting it toggles an `EditTool`.
        case toggleTool
        /// Has an on/off state but is not an `EditTool` (scroll capture, beautify).
        case toggleAction
        /// Fires once on click, no persistent state.
        case momentary
        /// Press-and-drag handle (move toolbar) — not a tappable button.
        case dragHandle
    }

    var kind: Kind {
        switch self {
        case .rectangle, .ellipse, .arrow, .line, .pen, .marker, .spotlight, .watermark, .mosaic, .eraser, .magnifier, .numbered, .label, .text, .emoji:
            return .toggleTool
        case .scrollCapture, .rotate, .beautify, .qrCode:
            return .toggleAction
        case .moveToolbar:
            return .dragHandle
        case .insertImage, .colorPicker, .undo, .redo, .ocr, .screenshotTranslate, .save, .upload, .pin, .record, .close, .confirm, .settings, .share, .more:
            return .momentary
        }
    }

    /// The annotation tool a `toggleTool` item maps to; `nil` for all others.
    var editTool: EditTool? {
        switch self {
        case .rectangle: return .rectangle
        case .ellipse:   return .ellipse
        case .arrow:     return .arrow
        case .line:      return .line
        case .pen:       return .pen
        case .marker:    return .marker
        case .spotlight: return .spotlight
        case .watermark: return .watermark
        case .mosaic:    return .mosaic
        case .eraser:    return .eraser
        case .magnifier: return .magnifier
        case .numbered:  return .numbered
        case .label:     return .label
        case .text:      return .text
        case .emoji:     return .emoji
        default:         return nil
        }
    }

    var symbolName: String {
        switch self {
        case .rectangle:     return "rectangle"
        case .ellipse:       return "circle"
        case .arrow:         return "arrow.up.right"
        case .line:          return "line.diagonal"
        case .pen:           return "pencil"
        case .marker:        return "highlighter"
        case .spotlight:     return "rectangle.inset.filled"
        case .watermark:     return "textformat"
        case .mosaic:        return "square.grid.3x3"
        case .eraser:        return "eraser"
        case .magnifier:     return "plus.magnifyingglass"
        case .numbered:      return "1.circle"
        case .label:         return "tag"
        case .text:          return "textformat"
        case .qrCode:        return "qrcode.viewfinder"
        case .emoji:         return "face.smiling"
        case .insertImage:   return "photo"
        case .colorPicker:   return "eyedropper"
        case .undo:          return "arrow.uturn.backward"
        case .redo:          return "arrow.uturn.forward"
        case .moveToolbar: return "arrow.up.and.down.and.arrow.left.and.right"
        case .scrollCapture: return "arrow.up.and.down.text.horizontal"
        case .rotate:        return "rotate.left"
        case .beautify:      return "sparkles"
        case .ocr:           return "text.viewfinder"
        case .screenshotTranslate: return "translate"
        case .save:          return "square.and.arrow.down"
        case .upload:        return "icloud.and.arrow.up"
        case .pin:           return "pin"
        case .record:        return "record.circle"
        case .close:         return "xmark"
        case .confirm:       return "checkmark"
        case .settings:      return "gearshape"
        case .share:         return "arrowshape.turn.up.right"
        case .more:          return "ellipsis"
        }
    }

    /// Name of the icon in Feishu's screenshot component (`FeishuIconData.swift`), when Feishu has one for this item.
    var feishuIconName: String? {
        switch self {
        case .rectangle:     return "rectangle"
        case .ellipse:       return "ellipse"
        case .line:          return "line"
        case .arrow:         return "arrow"
        case .pen:           return "pencil"
        case .text:          return "text"
        case .label:         return "label"
        case .numbered:      return nil
        case .mosaic:        return "mosaic"
        case .spotlight:     return "highlight"
        case .watermark:     return "watermark"
        case .pin:           return "pin"
        case .screenshotTranslate: return "translate"
        case .ocr:           return "ocr"
        case .qrCode:        return "qrcode"
        case .scrollCapture: return "longScreenshot"
        case .undo:          return "revoke"
        case .redo:          return "redo"
        case .save:          return "download"
        case .close:         return "closeWithColor"
        case .confirm:       return "doneWithColor"
        case .moveToolbar: return "screenshotOptionBarDrag"
        case .share:         return "titleShare"
        case .marker:        return "edit"
        case .record:        return "record"
        default:             return nil
        }
    }

    /// Feishu's own vector icon at its natural 20pt size; SF Symbols only for the tools Feishu does not have.
    func iconImage(pointSize: CGFloat) -> NSImage? {
        if let name = feishuIconName {
            return FeishuVectorIcon.toolbarImage(name, size: ToolbarView.iconSize)
        }
        if let drawn = ToolbarIcons.image(for: self) { return drawn }
        guard let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil) else {
            return nil
        }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
        return base.withSymbolConfiguration(config)
    }

    var localizedTitle: String {
        switch self {
        case .rectangle:     return L10n.tipRectangle
        case .ellipse:       return L10n.tipEllipse
        case .arrow:         return L10n.tipArrow
        case .line:          return L10n.tipLine
        case .pen:           return L10n.tipPen
        case .marker:        return L10n.tipMarker
        case .spotlight:     return L10n.tipSpotlight
        case .watermark:     return L10n.tipWatermark
        case .mosaic:        return L10n.tipMosaic
        case .eraser:        return L10n.tipEraser
        case .magnifier:     return L10n.tipMagnifier
        case .numbered:      return L10n.tipNumbered
        case .label:         return L10n.tipLabel
        case .text:          return L10n.tipText
        case .qrCode:        return L10n.tipQRCode
        case .emoji:         return L10n.tipEmoji
        case .insertImage:   return L10n.tipInsertImage
        case .colorPicker:   return L10n.tipColorPicker
        case .undo:          return L10n.tipUndo
        case .redo:          return L10n.tipRedo
        case .moveToolbar: return L10n.tipMoveToolbar
        case .scrollCapture: return L10n.tipScrollCapture
        case .rotate:        return L10n.tipRotate
        case .beautify:      return L10n.tipBeautify
        case .ocr:           return L10n.tipOCR
        case .screenshotTranslate: return L10n.tipScreenshotTranslate
        case .save:          return L10n.tipSave
        case .upload:        return L10n.tipUpload
        case .pin:           return L10n.tipPin
        case .record:        return L10n.tipRecord
        case .close:         return L10n.tipCancel
        case .confirm:       return L10n.tipConfirm
        case .settings:      return L10n.wxTipSettings
        case .share:         return L10n.wxTipShare
        case .more:          return L10n.wxTipMore
        }
    }

    /// Localized hover-tooltip text with the current configured shortcut.
    var tooltip: String {
        guard let shortcut = editorShortcutDisplay else { return localizedTitle }
        return "\(localizedTitle) (\(shortcut))"
    }

    var editorShortcutDisplay: String? {
        guard supportsEditorShortcut else { return nil }
        return EditorShortcutRegistry.displayString(for: .toolbar(self))
    }

    /// Icon tint in the resting state.
    var normalColor: NSColor {
        switch self {
        case .close:   return toolbarDangerRed
        case .confirm: return toolbarConfirmGreen
        default:       return toolbarIconGray
        }
    }

    /// Icon tint while selected/active. For `momentary` items this equals
    /// `normalColor` — they never enter a selected state.
    var selectedColor: NSColor {
        switch kind {
        case .toggleTool, .toggleAction:
            return NSColor(srgbRed: 20 / 255, green: 85 / 255, blue: 240 / 255, alpha: 1)
        case .momentary, .dragHandle:
            return normalColor
        }
    }
}

/// Feishu's palette. The red and green are the literal colours inside its `kCloseWithColorIcon` and
/// `kDoneWithColorIcon`; blue is the Universe Design primary used for editor controls.
let toolbarDangerRed = NSColor(srgbRed: 245 / 255, green: 74 / 255, blue: 69 / 255, alpha: 1)
let toolbarConfirmGreen = NSColor(srgbRed: 50 / 255, green: 166 / 255, blue: 69 / 255, alpha: 1)
let toolbarIconGray = NSColor(srgbRed: 42 / 255, green: 47 / 255, blue: 54 / 255, alpha: 1)
let feishuBlue = NSColor(srgbRed: 51 / 255, green: 112 / 255, blue: 255 / 255, alpha: 1)
let selectionOutlineBlue = NSColor(srgbRed: 36 / 255, green: 150 / 255, blue: 1, alpha: 1)
let selectionHandleBlue = NSColor(srgbRed: 51 / 255, green: 109 / 255, blue: 244 / 255, alpha: 1)

/// User-customizable assignment of every toolbar item to the primary
/// (horizontal) toolbar, the side (vertical) toolbar, or hidden.
struct ToolbarLayout: Equatable {
    var primary: [ToolbarItemID]
    var side: [ToolbarItemID]
    var hidden: [ToolbarItemID]

    /// Canonical left-to-right order. Used for the default layout and to
    /// place any newly-introduced tool that an older persisted layout never
    /// recorded.
    static let canonicalOrder: [ToolbarItemID] = [
        .rectangle, .ellipse, .line, .arrow, .pen, .marker, .spotlight, .watermark, .mosaic, .eraser, .numbered, .text, .label, .emoji, .insertImage,
        .colorPicker, .magnifier, .undo, .redo, .moveToolbar, .scrollCapture, .rotate, .beautify, .qrCode, .ocr,
        .screenshotTranslate,
        .save, .upload, .pin, .record, .close, .confirm, .settings, .share, .more,
    ]

    /// The fixed layout, in the order of Feishu's `edit_tools_view_commands` list: dragger, rectangle, ellipse, line,
    /// arrow, pencil, text, label | mosaic, highlight, watermark, pin, translate, OCR, QR code, long screenshot | revoke, save,
    /// cancel, save-to-clipboard.
    static var `default`: ToolbarLayout {
        ToolbarLayout(
            primary: [
                .moveToolbar, .rectangle, .ellipse, .line, .arrow, .pen, .text, .label,
                .mosaic, .spotlight, .watermark, .pin, .screenshotTranslate, .ocr, .qrCode, .scrollCapture,
                .undo, .save, .close, .confirm,
            ],
            side: [],
            hidden: [
                .emoji, .marker, .eraser, .insertImage, .colorPicker, .magnifier, .redo, .numbered,
                .rotate, .beautify, .upload, .record, .settings, .share, .more,
            ]
        )
    }

    /// Commands available from the toolbar's contextual menu.
    static let moreMenuItems: [ToolbarItemID] = [
        .scrollCapture, .pin, .screenshotTranslate, .ocr, .qrCode,
        .redo, .numbered, .marker, .eraser, .magnifier, .rotate, .insertImage, .emoji,
    ]

    /// Drops duplicate / unknown ids and slots any tool missing from all
    /// three buckets next to its canonical neighbour, so the result always
    /// covers every `ToolbarItemID` exactly once regardless of app-version
    /// drift. A newly-introduced tool lands beside its siblings (e.g. `line`
    /// after `ellipse`) instead of being dumped at the end of the bar.
    func normalized() -> ToolbarLayout {
        var seen = Set<ToolbarItemID>()
        func dedup(_ ids: [ToolbarItemID]) -> [ToolbarItemID] {
            ids.filter { seen.insert($0).inserted }
        }
        var p = dedup(primary)
        var s = dedup(side)
        var h = dedup(hidden)

        let missing = Self.canonicalOrder.filter { !seen.contains($0) }
        for item in missing {
            // Existing layouts put scroll capture on the side bar. Anchor the
            // new rotation action to Beautify so upgrading preserves its place.
            if item == .rotate {
                if let index = p.firstIndex(of: .beautify) {
                    p.insert(item, at: index)
                } else if let index = s.firstIndex(of: .beautify) {
                    s.insert(item, at: index)
                } else if let index = h.firstIndex(of: .beautify) {
                    h.insert(item, at: index)
                } else {
                    p.append(item)
                }
                seen.insert(item)
                continue
            }
            guard let canonicalIdx = Self.canonicalOrder.firstIndex(of: item) else { continue }
            // Walk back through the canonical order to the nearest sibling
            // that's already placed, then drop the new tool right after it
            // in whichever bucket that sibling lives in.
            var placed = false
            for prevIdx in stride(from: canonicalIdx - 1, through: 0, by: -1) {
                let prev = Self.canonicalOrder[prevIdx]
                if let i = p.firstIndex(of: prev) { p.insert(item, at: i + 1); placed = true; break }
                if let i = s.firstIndex(of: prev) { s.insert(item, at: i + 1); placed = true; break }
                if let i = h.firstIndex(of: prev) { h.insert(item, at: i + 1); placed = true; break }
            }
            if !placed { p.insert(item, at: 0) }
            seen.insert(item)
        }
        return ToolbarLayout(primary: p, side: s, hidden: h)
    }
}

extension ToolbarLayout {
    /// Builds a layout from a persisted `[bucket: [rawValue]]` dictionary,
    /// silently skipping any raw value no longer backed by a `ToolbarItemID`.
    init(dictionary: [String: [String]]) {
        func parse(_ key: String) -> [ToolbarItemID] {
            (dictionary[key] ?? []).compactMap(ToolbarItemID.init(rawValue:))
        }
        self.init(
            primary: parse("primary"),
            side: parse("side"),
            hidden: parse("hidden")
        )
    }

    /// Plain `[String: [String]]` form suitable for `UserDefaults`.
    var dictionary: [String: [String]] {
        [
            "primary": primary.map(\.rawValue),
            "side": side.map(\.rawValue),
            "hidden": hidden.map(\.rawValue),
        ]
    }
}

extension Defaults {
    /// One fixed toolbar that mirrors Feishu's, so there is nothing to persist.
    static var toolbarLayout: ToolbarLayout { .default }
}
