import AppKit
import CoreGraphics
import XCTest
@testable import FeishuShot

final class LogicTests: XCTestCase {
    func testScreenshotExportConvertsDisplayColorsAtOriginalResolution() throws {
        let sourceSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let bitmap = try XCTUnwrap(CGContext(
            data: nil, width: 8, height: 6, bitsPerComponent: 8, bytesPerRow: 0,
            space: sourceSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let fill = try XCTUnwrap(CGColor(colorSpace: sourceSpace, components: [0.4, 0.6, 0.7, 0.75]))
        bitmap.setFillColor(fill)
        bitmap.fill(CGRect(x: 0, y: 0, width: 8, height: 6))
        let pointSize = NSSize(width: 4, height: 3)
        let source = NSImage(cgImage: try XCTUnwrap(bitmap.makeImage()), size: pointSize)

        let converted = source.convertedToSRGB()
        let output = try XCTUnwrap(converted.cgImagePreservingBacking())
        XCTAssertEqual(output.colorSpace?.name, CGColorSpace.sRGB)
        XCTAssertEqual(output.width, 8)
        XCTAssertEqual(output.height, 6)
        XCTAssertEqual(converted.size, pointSize)
        let pixel = try XCTUnwrap(NSBitmapImageRep(cgImage: output).colorAt(x: 3, y: 3))
        let targetSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let expected = try XCTUnwrap(fill.converted(to: targetSpace, intent: .defaultIntent, options: nil))
        XCTAssertEqual(pixel.redComponent, try XCTUnwrap(expected.components?.first), accuracy: 2.0 / 255)
        XCTAssertEqual(pixel.alphaComponent, 0.75, accuracy: 1.0 / 255)
    }

    func testScreenshotFilenameUsesLocalTimestampAndRequestedExtension() throws {
        let date = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(
            year: 2026, month: 11, day: 22, hour: 15, minute: 3, second: 13
        )))
        XCTAssertEqual(FilenameTemplate.imageFileName(fileExtension: "png", date: date), "screenshot-20261122-150313.png")
        XCTAssertEqual(
            FilenameTemplate.imageFileName(fileExtension: "compressed.png", date: date),
            "screenshot-20261122-150313.compressed.png"
        )
    }

    func testSpotlightUsesOneMaskAndCutsOutEachShape() throws {
        let bitmap = try XCTUnwrap(CGContext(
            data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let rectangle = SpotlightAnnotation(rect: CGRect(x: 4, y: 4, width: 18, height: 18), shape: .rectangle)
        let ellipse = SpotlightAnnotation(rect: CGRect(x: 18, y: 13, width: 24, height: 24), shape: .ellipse)
        let rounded = SpotlightAnnotation(rect: CGRect(x: 42, y: 41, width: 18, height: 18), opacity: 0.3)
        SpotlightAnnotation.drawDimmingOverlay(
            highlights: [rectangle, ellipse, rounded], in: bitmap,
            bounds: CGRect(x: 0, y: 0, width: 64, height: 64)
        )
        let pixels = try XCTUnwrap(bitmap.data).bindMemory(to: UInt8.self, capacity: 64 * 256)
        func alpha(_ x: Int, _ y: Int) -> Int {
            Int(pixels[(63 - y) * 256 + x * 4 + 3])
        }
        XCTAssertEqual(alpha(2, 2), 77, accuracy: 1)
        XCTAssertEqual(alpha(5, 5), 0)
        XCTAssertEqual(alpha(20, 19), 0)
        XCTAssertEqual(alpha(40, 14), 77, accuracy: 1)
        XCTAssertEqual(alpha(50, 50), 0)
        XCTAssertEqual(alpha(42, 41), 77, accuracy: 1)
    }

    func testSpotlightRoundsTheDimmedPixelAtHalfOpacity() throws {
        let bitmap = try XCTUnwrap(CGContext(
            data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
        bitmap.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        bitmap.fill(bounds)
        let highlight = SpotlightAnnotation(rect: CGRect(x: 8, y: 8, width: 16, height: 16))
        highlight.draw(in: bitmap, bounds: bounds)

        let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        XCTAssertEqual(pixels[0], 128)
        XCTAssertEqual(pixels[16 * bitmap.bytesPerRow + 16 * 4], 255)
    }

    func testMosaicBrushSweepsAScreenAlignedSquareAcrossDiagonalAndReturnStrokes() throws {
        let start = CGPoint(x: 20, y: 20)
        let end = CGPoint(x: 60, y: 60)
        let dot = try XCTUnwrap(MosaicTool.brushOutline(through: [start], width: 20))
        XCTAssertTrue(dot.contains(CGPoint(x: 11, y: 11)))

        let stroke = try XCTUnwrap(MosaicTool.brushOutline(through: [start, end, start], width: 20))
        XCTAssertEqual(stroke.boundingBoxOfPath, CGRect(x: 10, y: 10, width: 60, height: 60))
        XCTAssertTrue(stroke.contains(CGPoint(x: 23, y: 12)))
        XCTAssertTrue(stroke.contains(CGPoint(x: 40, y: 40)))
        XCTAssertFalse(stroke.contains(CGPoint(x: 68, y: 35)))
    }

    func testMosaicBrushMovesItsMaskWithTheImage() {
        let image = NSImage(size: NSSize(width: 100, height: 100))
        let mask = CGPath(ellipseIn: CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3), transform: nil)
        let annotation = MosaicAnnotation(
            rect: CGRect(x: 10, y: 20, width: 100, height: 100),
            pixelatedImage: image, blockSize: 12, brushMask: mask
        )
        XCTAssertTrue(annotation.containsPoint(NSPoint(x: 35, y: 45)))
        XCTAssertFalse(annotation.containsPoint(NSPoint(x: 95, y: 60)))
        let moved = annotation.translated(by: NSPoint(x: 100, y: 0))
        XCTAssertFalse(moved.containsPoint(NSPoint(x: 35, y: 45)))
        XCTAssertTrue(moved.containsPoint(NSPoint(x: 135, y: 45)))
    }

    func testMosaicMasksUseTheSameGridInTheirOverlap() throws {
        let size = CGSize(width: 96, height: 72)
        let bitmap = try XCTUnwrap(CGContext(
            data: nil, width: 96, height: 72, bitsPerComponent: 8, bytesPerRow: 384,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for x in 0..<96 {
            let brightness = CGFloat(x) / 95
            bitmap.setFillColor(red: brightness, green: brightness, blue: brightness, alpha: 1)
            bitmap.fill(CGRect(x: x, y: 0, width: 1, height: 72))
        }
        let source = NSImage(cgImage: try XCTUnwrap(bitmap.makeImage()), size: size)
        let first = try XCTUnwrap(MosaicTool.createMosaicRegion(
            rect: CGRect(x: 3, y: 0, width: 31, height: 24), imageSize: size, baseImage: source
        ))
        let second = try XCTUnwrap(MosaicTool.createMosaicRegion(
            rect: CGRect(x: 9, y: 0, width: 28, height: 24), imageSize: size, baseImage: source
        ))
        let firstPixels = NSBitmapImageRep(cgImage: try XCTUnwrap(first.pixelatedImage.cgImagePreservingBacking()))
        let secondPixels = NSBitmapImageRep(cgImage: try XCTUnwrap(second.pixelatedImage.cgImagePreservingBacking()))
        for x in 10..<33 {
            let firstRed = try XCTUnwrap(firstPixels.colorAt(x: x - 3, y: 12)?.redComponent)
            let secondRed = try XCTUnwrap(secondPixels.colorAt(x: x - 9, y: 12)?.redComponent)
            XCTAssertEqual(firstRed, secondRed, accuracy: 1.0 / 255)
        }
    }

    func testToolbarPlacementAtTheScreenEdgesMatchesMeasuredSelections() {
        let screen = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let toolbarSize = CGSize(width: 625, height: 40)
        let cases: [(selection: CGRect, toolbar: CGPoint)] = [
            (CGRect(x: 20, y: 650, width: 80, height: 70), CGPoint(x: 10, y: 593)),
            (CGRect(x: 620, y: 22, width: 360, height: 188), CGPoint(x: 353, y: 229)),
            (CGRect(x: 540, y: 22, width: 520, height: 818), CGPoint(x: 433, y: 39)),
            (CGRect(x: 300, y: 118, width: 500, height: 132), CGPoint(x: 173, y: 61)),
            (CGRect(x: 300, y: 117, width: 500, height: 133), CGPoint(x: 173, y: 269)),
            (CGRect(x: 300, y: 30, width: 500, height: 805), CGPoint(x: 173, y: 854)),
            (CGRect(x: 300, y: 30, width: 500, height: 806), CGPoint(x: 173, y: 47))
        ]
        for item in cases {
            let toolbar = EditorToolbarPlacement.primaryToolbarRect(
                referenceRect: item.selection, in: screen, size: toolbarSize, topSafeInset: 0
            )
            XCTAssertEqual(toolbar.origin, item.toolbar)
        }
    }

    func testClipboardSuccessToastIsCenteredNearTheTopOfItsDisplay() {
        let display = NSRect(x: -1440, y: 180, width: 1440, height: 900)
        let toastHeight: CGFloat = 56
        let center = ToastWindow.clipboardSuccessCenter(in: display, toastHeight: toastHeight)

        XCTAssertEqual(center.x, display.midX)
        XCTAssertEqual(display.maxY - (center.y + toastHeight / 2), 95)
    }

    func testDraggedToolbarStaysPutWhenTheSelectionMoves() throws {
        _ = NSApplication.shared
        let bounds = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let host = NSView(frame: bounds)
        let toolbar = ToolbarView(items: ToolbarLayout.default.primary, orientation: .horizontal)
        host.addSubview(toolbar)
        let start = CGRect(origin: CGPoint(x: 240, y: 300), size: toolbar.preferredSize)
        toolbar.place(at: start, in: bounds)
        let handle = try XCTUnwrap(toolbar.subviews.compactMap { $0 as? ToolbarDragHandle }.first)

        func mouse(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: CGPoint(x: x, y: y), modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1
            ))
        }

        handle.mouseDown(with: try mouse(.leftMouseDown, x: 260, y: 320))
        handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 261, y: 320))
        XCTAssertEqual(toolbar.frame, start)
        handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 269, y: 320))
        XCTAssertEqual(toolbar.frame, start.offsetBy(dx: 8, dy: 0))
        handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 379, y: 290))
        let moved = start.offsetBy(dx: 118, dy: -30)
        XCTAssertEqual(toolbar.frame, moved)
        handle.mouseDragged(with: try mouse(.leftMouseDragged, x: 2200, y: -800))
        let clamped = CGRect(
            x: bounds.maxX - toolbar.preferredSize.width - 8, y: 8,
            width: toolbar.preferredSize.width, height: toolbar.preferredSize.height
        )
        XCTAssertEqual(toolbar.frame, clamped)
        handle.mouseUp(with: try mouse(.leftMouseUp, x: 2200, y: -800))
        toolbar.place(at: start.offsetBy(dx: -20, dy: -20), in: bounds)
        XCTAssertEqual(toolbar.frame, clamped)
    }

    func testOutsideClickFinishesTextOrLabelBeforeAnotherClickCreatesOne() throws {
        _ = NSApplication.shared

        let cases: [(EditTool, String)] = [(.text, ""), (.text, "文字"), (.label, ""), (.label, "标签")]
        for (tool, text) in cases {
            let canvas = EditCanvasView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
            canvas.activeTool = tool

            func click(at point: NSPoint) throws {
                guard !canvas.finishTextEditingOnCanvasClick(at: point, beginsConfirmDoubleClick: true) else { return }
                func event(_ type: NSEvent.EventType) throws -> NSEvent {
                    try XCTUnwrap(NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: 0,
                        windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                    ))
                }
                canvas.mouseDown(with: try event(.leftMouseDown))
                canvas.mouseUp(with: try event(.leftMouseUp))
            }

            try click(at: NSPoint(x: 45, y: 75))
            let field = try XCTUnwrap(canvas.subviews.compactMap { $0 as? EditableTextField }.first)
            field.stringValue = text
            XCTAssertFalse(canvas.finishTextEditingOnCanvasClick(
                at: NSPoint(x: field.frame.midX, y: field.frame.midY), beginsConfirmDoubleClick: true
            ))
            XCTAssertTrue(canvas.isTextEditing)

            let nextPoint = NSPoint(x: 280, y: 190)
            try click(at: nextPoint)
            XCTAssertFalse(canvas.isTextEditing)
            XCTAssertEqual(canvas.canUndo, !text.isEmpty)

            try click(at: nextPoint)
            XCTAssertTrue(canvas.isTextEditing)

            let nextField = try XCTUnwrap(canvas.subviews.compactMap { $0 as? EditableTextField }.first)
            nextField.stringValue = "双击后也要保留"
            let confirmPoint = NSPoint(x: 140, y: 240)
            XCTAssertTrue(canvas.finishTextEditingOnCanvasClick(at: confirmPoint, beginsConfirmDoubleClick: true))
            XCTAssertTrue(canvas.handlePotentialConfirmDoubleClick(clickCount: 2, at: confirmPoint))
            XCTAssertFalse(canvas.isTextEditing)
            XCTAssertTrue(canvas.undo())
            XCTAssertEqual(canvas.hasCommittedAnnotations, !text.isEmpty)
        }
    }

    func testDoubleClickOnBlankCanvasAfterTextEditingConfirmsScreenshot() throws {
        _ = NSApplication.shared

        for tool in [EditTool.text, .label] {
            let canvas = EditCanvasView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
            canvas.activeTool = tool

            func click(at point: NSPoint) throws {
                XCTAssertFalse(canvas.handlePotentialConfirmDoubleClick(clickCount: 1, at: point))
                func event(_ type: NSEvent.EventType) throws -> NSEvent {
                    try XCTUnwrap(NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: 0,
                        windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                    ))
                }
                canvas.mouseDown(with: try event(.leftMouseDown))
                canvas.mouseUp(with: try event(.leftMouseUp))
            }

            try click(at: NSPoint(x: 45, y: 75))
            let field = try XCTUnwrap(canvas.subviews.compactMap { $0 as? EditableTextField }.first)
            field.stringValue = "保留这一段"
            XCTAssertTrue(canvas.finishTextEditingOnCanvasClick(
                at: NSPoint(x: 290, y: 155), beginsConfirmDoubleClick: true
            ))
            XCTAssertFalse(canvas.isTextEditing)

            let blank = NSPoint(x: 220, y: 210)
            try click(at: blank)
            XCTAssertTrue(canvas.isTextEditing)
            XCTAssertTrue(canvas.handlePotentialConfirmDoubleClick(clickCount: 2, at: blank))
            XCTAssertFalse(canvas.isTextEditing)
            XCTAssertTrue(canvas.hasCommittedAnnotations)

            try click(at: blank)
            let anotherField = try XCTUnwrap(canvas.subviews.compactMap { $0 as? EditableTextField }.first)
            anotherField.stringValue = "正在输入"
            XCTAssertFalse(canvas.handlePotentialConfirmDoubleClick(clickCount: 2, at: blank))
            XCTAssertTrue(canvas.isTextEditing)
            XCTAssertEqual(anotherField.liveEditorText, "正在输入")
        }
    }

    func testSelectionDoubleClickCompletesCaptureAndClosesOverlay() throws {
        let app = NSApplication.shared
        for snapshotReady in [true, false] {
            let snapshots = DeferredScreenshotSnapshot()
            var output: [NSImage?] = []
            let completed = expectation(description: "Screenshot completed (snapshot ready: \(snapshotReady))")
            let controller = OverlayWindowController(
                snapshotProvider: snapshots,
                windowSnapshotLoader: { _ in .success([]) },
                eventTrackingStateProvider: { false },
                onComplete: { image in
                    output.append(image)
                    if image != nil { completed.fulfill() }
                }
            )
            defer { controller.cancel() }
            controller.activate()
            let selection = try XCTUnwrap(controller.activeSelectionViews.first)
            let window = try XCTUnwrap(selection.window)
            let display = try XCTUnwrap(window.screen)
            let displayID = try XCTUnwrap(
                display.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            )
            let bitmap = try XCTUnwrap(CGContext(
                data: nil, width: Int(display.frame.width), height: Int(display.frame.height),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            bitmap.setFillColor(NSColor.systemBlue.cgColor)
            bitmap.fill(CGRect(origin: .zero, size: display.frame.size))
            let snapshot = try XCTUnwrap(bitmap.makeImage())
            func deliverSnapshot() { snapshots.deliver(.image(displayID: displayID, image: snapshot)) }
            func mouse(_ type: NSEvent.EventType, at point: NSPoint, clicks: Int = 1) throws -> NSEvent {
                try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: selection.convert(point, to: nil), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: clicks, pressure: 1
                ))
            }

            if snapshotReady {
                let applied = expectation(description: "Snapshot delivered on the main run loop")
                deliverSnapshot()
                MainRunLoopScheduler.perform { applied.fulfill() }
                wait(for: [applied], timeout: 1)
                XCTAssertEqual(controller.appliedSnapshotCount, 1)
            }
            selection.mouseDown(with: try mouse(.leftMouseDown, at: NSPoint(x: 50, y: 60)))
            selection.mouseDragged(with: try mouse(.leftMouseDragged, at: NSPoint(x: 350, y: 280)))
            selection.mouseUp(with: try mouse(.leftMouseUp, at: NSPoint(x: 350, y: 280)))
            XCTAssertEqual(controller.isWaitingForSnapshot, !snapshotReady)

            let center = NSPoint(x: 200, y: 170)
            app.sendEvent(try mouse(.leftMouseDown, at: center))
            app.sendEvent(try mouse(.leftMouseUp, at: center))
            app.sendEvent(try mouse(.leftMouseDown, at: center, clicks: 2))
            if !snapshotReady { deliverSnapshot() }

            wait(for: [completed], timeout: 1)
            XCTAssertEqual(output.count, 1)
            XCTAssertEqual((output.first ?? nil)?.size, NSSize(width: 300, height: 220))
            XCTAssertTrue(controller.isCaptureSessionEnded)
            XCTAssertNil(selection.window)
        }
    }

    func testDoubleClickOnCommittedTextConfirmsScreenshot() throws {
        _ = NSApplication.shared

        for tool in [EditTool.text, .label] {
            let canvas = EditCanvasView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
            canvas.activeTool = tool

            func click(at point: NSPoint) throws {
                func event(_ type: NSEvent.EventType) throws -> NSEvent {
                    try XCTUnwrap(NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: 0,
                        windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                    ))
                }
                canvas.mouseDown(with: try event(.leftMouseDown))
                canvas.mouseUp(with: try event(.leftMouseUp))
            }

            try click(at: NSPoint(x: 45, y: 75))
            let field = try XCTUnwrap(canvas.subviews.compactMap { $0 as? EditableTextField }.first)
            let annotationPoint = NSPoint(x: field.frame.minX + 6, y: field.frame.midY)
            field.stringValue = "双击复制"
            XCTAssertFalse(canvas.handlePotentialConfirmDoubleClick(clickCount: 1, at: annotationPoint))
            XCTAssertFalse(canvas.handlePotentialConfirmDoubleClick(clickCount: 2, at: annotationPoint))
            XCTAssertTrue(canvas.isTextEditing)

            XCTAssertTrue(canvas.finishTextEditingOnCanvasClick(
                at: NSPoint(x: 290, y: 200), beginsConfirmDoubleClick: true
            ))
            try click(at: annotationPoint)
            let selection = try XCTUnwrap(canvas.selectedAnnotation as? TextAnnotation)
            XCTAssertEqual(selection.text, "双击复制")

            XCTAssertFalse(canvas.handlePotentialConfirmDoubleClick(clickCount: 1, at: annotationPoint))
            try click(at: annotationPoint)
            XCTAssertTrue(canvas.handlePotentialConfirmDoubleClick(clickCount: 2, at: annotationPoint))
            XCTAssertFalse(canvas.isTextEditing)
            XCTAssertEqual((canvas.selectedAnnotation as? TextAnnotation)?.text, "双击复制")
        }
    }

    func testDesktopClickSelectsTheDisplayAndDraggingSelectsARegion() throws {
        _ = NSApplication.shared
        let displayBounds = NSRect(x: 0, y: 0, width: 600, height: 500)
        let start = NSPoint(x: 80, y: 100)
        let end = NSPoint(x: 280, y: 240)

        func mouse(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1
            ))
        }

        let clicked = SelectionView(frame: displayBounds)
        let clickDelegate = SelectionCompletionRecorder()
        clicked.delegate = clickDelegate
        clicked.selectsDisplayOnDesktopClick = true
        clicked.mouseDown(with: try mouse(.leftMouseDown, at: start))
        XCTAssertTrue(clickDelegate.completions.isEmpty)
        let slightMovement = NSPoint(x: start.x + 1, y: start.y - 2)
        clicked.mouseDragged(with: try mouse(.leftMouseDragged, at: slightMovement))
        clicked.mouseUp(with: try mouse(.leftMouseUp, at: slightMovement))
        XCTAssertEqual(clickDelegate.completions.map(\.rect), [displayBounds])
        XCTAssertEqual(clicked.currentSelectionRect, displayBounds)
        XCTAssertEqual(clickDelegate.completions.first?.isWindowSelection, false)
        XCTAssertNil(clickDelegate.completions.first?.windowID)

        let dragged = SelectionView(frame: displayBounds)
        let dragDelegate = SelectionCompletionRecorder()
        dragged.delegate = dragDelegate
        dragged.selectsDisplayOnDesktopClick = true
        dragged.mouseDown(with: try mouse(.leftMouseDown, at: start))
        dragged.mouseDragged(with: try mouse(.leftMouseDragged, at: end))
        dragged.mouseUp(with: try mouse(.leftMouseUp, at: end))
        let region = NSRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
        XCTAssertEqual(dragDelegate.completions.map(\.rect), [region])
        XCTAssertEqual(dragged.currentSelectionRect, region)

        let disabled = SelectionView(frame: displayBounds)
        let disabledDelegate = SelectionCompletionRecorder()
        disabled.delegate = disabledDelegate
        disabled.mouseDown(with: try mouse(.leftMouseDown, at: start))
        disabled.mouseUp(with: try mouse(.leftMouseUp, at: start))
        XCTAssertTrue(disabledDelegate.completions.isEmpty)
        XCTAssertNil(disabled.currentSelectionRect)
    }

    func testAnnotatedSelectionStaysInPlaceAndCanOnlyBeReplacedWithoutDrawingTool() throws {
        _ = NSApplication.shared
        let view = SelectionView(frame: NSRect(x: 0, y: 0, width: 600, height: 500))
        let initial = NSRect(x: 50, y: 50, width: 220, height: 180)
        view.updateSelectionRect(initial)
        view.selectionLocked = true
        view.allowsSelectionReplacement = true
        view.annotationToolActive = true

        let canvas = EditCanvasView(frame: initial)
        canvas.hostSelectionView = view
        view.annotationCanvas = canvas
        view.addSubview(canvas)
        canvas.activeTool = .arrow

        func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: y), modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                clickCount: 1, pressure: 1
            ))
        }

        canvas.mouseDown(with: try mouse(.leftMouseDown, 85, 95))
        canvas.mouseDragged(with: try mouse(.leftMouseDragged, 180, 95))
        canvas.mouseUp(with: try mouse(.leftMouseUp, 180, 95))
        canvas.mouseDown(with: try mouse(.leftMouseDown, 125, 95))
        canvas.mouseUp(with: try mouse(.leftMouseUp, 125, 95))
        XCTAssertNotNil(canvas.selectedAnnotation)

        view.mouseDown(with: try mouse(.leftMouseDown, 340, 125))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 470, 230))
        view.mouseUp(with: try mouse(.leftMouseUp, 470, 230))
        XCTAssertEqual(view.currentSelectionRect, initial)

        canvas.activeTool = .none
        view.annotationToolActive = false
        XCTAssertTrue(view.hitTest(NSPoint(x: 125, y: 95)) === canvas)
        XCTAssertFalse(view.canMoveSelection)
        view.mouseDown(with: try mouse(.leftMouseDown, 145, 154))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 165, 180))
        view.mouseUp(with: try mouse(.leftMouseUp, 165, 180))
        XCTAssertEqual(view.currentSelectionRect, initial)

        let chrome = SelectionChromeOverlay(frame: view.bounds)
        chrome.selectionView = view
        chrome.update(rect: initial, active: true, showsResizeHandles: true)
        view.addSubview(chrome)
        let corner = NSPoint(x: initial.maxX, y: initial.maxY)
        let extended = NSPoint(x: corner.x + 40, y: corner.y + 20)

        XCTAssertFalse(view.canResizeSelection)
        XCTAssertNil(chrome.hitTest(corner))
        view.mouseDown(with: try mouse(.leftMouseDown, corner.x, corner.y))
        view.mouseDragged(with: try mouse(.leftMouseDragged, extended.x, extended.y))
        view.mouseUp(with: try mouse(.leftMouseUp, extended.x, extended.y))
        view.resizeByExternalDrag(handle: .topRight, originalRect: initial, currentPoint: extended)
        XCTAssertEqual(view.currentSelectionRect, initial)

        XCTAssertTrue(canvas.undo())
        XCTAssertTrue(view.canMoveSelection)
        XCTAssertTrue(view.canResizeSelection)
        XCTAssertTrue(chrome.hitTest(corner) === chrome)
        XCTAssertTrue(canvas.redo())
        XCTAssertFalse(view.canMoveSelection)
        XCTAssertFalse(view.canResizeSelection)

        view.mouseDown(with: try mouse(.leftMouseDown, 340, 125))
        view.mouseUp(with: try mouse(.leftMouseUp, 340, 125))
        XCTAssertEqual(view.currentSelectionRect, initial)

        view.mouseDown(with: try mouse(.leftMouseDown, 340, 125))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 470, 230))
        XCTAssertTrue(canvas.isHidden)
        view.mouseUp(with: try mouse(.leftMouseUp, 342, 128))
        XCTAssertEqual(view.currentSelectionRect, initial)
        XCTAssertFalse(canvas.isHidden)

        view.mouseDown(with: try mouse(.leftMouseDown, 340, 125))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 470, 230))
        view.mouseUp(with: try mouse(.leftMouseUp, 470, 230))
        XCTAssertEqual(view.currentSelectionRect, NSRect(x: 340, y: 125, width: 130, height: 105))
    }

    func testSelectionChromeOnlyResizesOutsideAnnotationMode() {
        let bounds = NSRect(x: 0, y: 0, width: 300, height: 250)
        let host = NSView(frame: bounds)
        let chrome = SelectionChromeOverlay(frame: bounds)
        host.addSubview(chrome)
        let selection = NSRect(x: 40, y: 50, width: 180, height: 120)
        let bottomHandle = NSPoint(x: selection.midX, y: selection.minY)

        chrome.update(rect: selection, active: true, showsResizeHandles: true)
        XCTAssertTrue(chrome.hitTest(bottomHandle) === chrome)
        chrome.update(rect: selection, active: true, showsResizeHandles: false)
        XCTAssertNil(chrome.hitTest(bottomHandle))
    }

    func testDefaultToolbarUsesTheMeasuredGripGapAndRightInset() throws {
        _ = NSApplication.shared
        let toolbar = ToolbarView(items: ToolbarLayout.default.primary, orientation: .horizontal)
        let selection = CGRect(x: 400, y: 238, width: 540, height: 245)
        let frame = EditorToolbarPlacement.primaryToolbarRect(
            referenceRect: selection, in: CGRect(x: 0, y: 0, width: 1600, height: 900),
            size: toolbar.preferredSize, topSafeInset: 0
        )
        XCTAssertEqual(frame.width, 845)
        XCTAssertEqual(frame.maxX, selection.maxX - 2)
        XCTAssertEqual(try XCTUnwrap(toolbar.frame(for: .rectangle)).midX, 55)
    }

    func testStrokeOptionsPointerFollowsToolWhenPanelIsClamped() {
        let toolbar = CGRect(x: 100, y: 0, width: 625, height: 40)
        let placement = EditorToolbarPlacement.optionsHorizontalPlacement(
            for: .line, buttonMidX: 230, toolbarFrame: toolbar, width: 285
        )
        XCTAssertEqual(placement.centerX - 285 / 2, toolbar.minX)
        XCTAssertEqual(placement.pointerX, 233)
    }

    func testUndoUsesItsDisabledTintWithoutExtraDimming() throws {
        _ = NSApplication.shared
        let toolbar = ToolbarView(items: [.undo], orientation: .horizontal)
        let undo = try XCTUnwrap(toolbar.subviews.compactMap { $0 as? ToolButton }.first)

        toolbar.setUndoEnabled(false)
        XCTAssertFalse(undo.isEnabled)
        XCTAssertEqual(undo.alphaValue, 1)
        XCTAssertNotNil(undo.disabledIconColor)

        toolbar.setUndoEnabled(true)
        XCTAssertTrue(undo.isEnabled)
        XCTAssertEqual(undo.alphaValue, 1)
    }

    func testShiftSnapsLinearAnnotationsAtTwentyTwoAndAHalfDegrees() {
        let start = NSPoint(x: 100, y: 100)
        let samples: [(input: CGPoint, output: CGPoint)] = [
            (CGPoint(x: 48, y: 19), CGPoint(x: 48, y: 0)),
            (CGPoint(x: 48, y: 20), CGPoint(x: 20, y: 20)),
            (CGPoint(x: 20, y: 48), CGPoint(x: 20, y: 20)),
            (CGPoint(x: 19, y: 48), CGPoint(x: 0, y: 48)),
            (CGPoint(x: -48, y: 30), CGPoint(x: -30, y: 30)),
            (CGPoint(x: -48, y: -30), CGPoint(x: -30, y: -30)),
            (CGPoint(x: 30, y: -48), CGPoint(x: 30, y: -30))
        ]
        for sample in samples {
            let end = NSPoint(x: start.x + sample.input.x, y: start.y + sample.input.y)
            let expected = NSPoint(x: start.x + sample.output.x, y: start.y + sample.output.y)
            XCTAssertEqual(EditCanvasView.snappedLineEndpoint(from: start, to: end), expected)
        }
    }

    func testStraightArrowMatchesMeasuredShaftAndHeadAtEachWidth() throws {
        let samples: [(width: CGFloat, shaft: Double, headColumn: Int, head: Double)] = [
            (4, 24.5, 330, 56.14),
            (10, 38, 306, 80.38),
            (16, 53.25, 282, 104.38)
        ]
        let canvas = CGRect(x: 0, y: 0, width: 210, height: 150)
        for sample in samples {
            let bitmap = try XCTUnwrap(CGContext(
                data: nil, width: 420, height: 300, bitsPerComponent: 8, bytesPerRow: 1680,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            bitmap.scaleBy(x: 2, y: 2)
            ArrowAnnotation(
                startPoint: NSPoint(x: 34, y: 108), endPoint: NSPoint(x: 194, y: 108),
                color: .black, lineWidth: sample.width
            ).draw(in: bitmap, bounds: canvas)
            let data = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
            func coverage(at x: Int) -> Double {
                (0..<bitmap.height).reduce(0) { sum, y in
                    sum + Double(data[y * bitmap.bytesPerRow + x * 4 + 3]) / 255
                }
            }
            XCTAssertEqual(coverage(at: 250), sample.shaft, accuracy: 0.75)
            XCTAssertEqual(coverage(at: sample.headColumn), sample.head, accuracy: 0.75)
        }
    }

    func testShortArrowScalesItsHeadOutlineAndTail() throws {
        let bounds = CGRect(x: 0, y: 0, width: 140, height: 80)
        let bitmap = try XCTUnwrap(CGContext(
            data: nil, width: 280, height: 160, bitsPerComponent: 8, bytesPerRow: 1120,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        bitmap.scaleBy(x: 2, y: 2)
        ArrowAnnotation(
            startPoint: NSPoint(x: 30, y: 40), endPoint: NSPoint(x: 70, y: 40),
            color: .black, lineWidth: 4
        ).draw(in: bitmap, bounds: bounds)

        let data = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        func coverage(at x: Int) -> Double {
            (0..<bitmap.height).reduce(0) { sum, y in
                sum + Double(data[y * bitmap.bytesPerRow + x * 4 + 3]) / 255
            }
        }
        XCTAssertEqual(coverage(at: 60), 1.59, accuracy: 0.5)
        XCTAssertEqual((116...122).map { coverage(at: $0) }.max() ?? 0, 24.8, accuracy: 0.5)
        XCTAssertEqual(coverage(at: 140), 4, accuracy: 0.7)
    }

    func testScreenshotTranslationCompositesAndUndoesOnlyChangedLines() throws {
        let size = NSSize(width: 120, height: 100)
        let bitmap = try XCTUnwrap(CGContext(
            data: nil, width: 120, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let bounds = NSRect(origin: .zero, size: size)
        let sourceInk = NSRect(x: 24, y: 40, width: 65, height: 20)
        let unchangedInk = NSRect(x: 28, y: 72, width: 12, height: 10)
        bitmap.setFillColor(NSColor.white.cgColor)
        bitmap.fill(bounds)
        bitmap.setFillColor(NSColor.black.cgColor)
        bitmap.fill([sourceInk, unchangedInk])
        let original = NSImage(cgImage: try XCTUnwrap(bitmap.makeImage()), size: size)
        let lines = [
            RecognizedTextLine(text: "Source text", boundingBox: CGRect(x: 0.2, y: 0.4, width: 0.54, height: 0.2)),
            RecognizedTextLine(text: "42", boundingBox: CGRect(x: 0.23, y: 0.72, width: 0.1, height: 0.1)),
        ]
        let translation = ScreenshotTranslationAnnotation(
            image: original, canvasSize: size, source: lines, translations: ["译文", "42"]
        )
        XCTAssertEqual(translation.patches.count, 1)
        let canvas = EditCanvasView(frame: bounds)
        canvas.setScreenshotTranslation(translation)
        let exported = try XCTUnwrap(canvas.compositeImage(fallbackBaseImage: original)?.cgImagePreservingBacking())
        let pixels = NSBitmapImageRep(cgImage: exported)
        XCTAssertGreaterThan(try XCTUnwrap(pixels.colorAt(x: 80, y: 50)).redComponent, 0.95)
        XCTAssertLessThan(try XCTUnwrap(pixels.colorAt(x: 34, y: 24)).redComponent, 0.05)
        let translatedInk = (26..<68).contains { x in
            (39..<62).contains { y in (pixels.colorAt(x: x, y: y)?.redComponent ?? 1) < 0.25 }
        }
        XCTAssertTrue(translatedInk)
        XCTAssertTrue(canvas.undo())
        let restored = try XCTUnwrap(canvas.compositeImage(fallbackBaseImage: original)?.cgImagePreservingBacking())
        XCTAssertLessThan(try XCTUnwrap(NSBitmapImageRep(cgImage: restored).colorAt(x: 80, y: 50)).redComponent, 0.05)
    }

    func testWatermarkAppearsInTheCompositedImage() throws {
        let size = CGSize(width: 310, height: 250)
        let bitmap = try XCTUnwrap(CGContext(
            data: nil, width: 620, height: 500, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        bitmap.setFillColor(NSColor.white.cgColor)
        bitmap.fill(CGRect(x: 0, y: 0, width: 620, height: 500))
        let base = NSImage(cgImage: try XCTUnwrap(bitmap.makeImage()), size: size)
        let canvas = EditCanvasView(frame: CGRect(origin: .zero, size: size))
        canvas.setWatermark(WatermarkAnnotation(text: "QA TEST", color: .black, opacity: 0.5))
        let output = try XCTUnwrap(canvas.compositeImage(fallbackBaseImage: base))
        let rep = try XCTUnwrap(output.representations.first as? NSBitmapImageRep)
        XCTAssertEqual(rep.pixelsWide, 620)
        XCTAssertEqual(rep.pixelsHigh, 500)
        XCTAssertTrue((24..<84).contains { y in
            (25..<155).contains { x in
                (rep.colorAt(x: x, y: y)?.redComponent ?? 1) < 0.95
            }
        })
        XCTAssertEqual(rep.colorAt(x: 2, y: 2)?.redComponent, 1)
    }

    func testWatermarkStartsAtTheTopLeftAndClipsToTheSelection() throws {
        let bitmap = try XCTUnwrap(CGContext(
            data: nil, width: 400, height: 320, bitsPerComponent: 8, bytesPerRow: 1600,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let context = NSGraphicsContext(cgContext: bitmap, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let imageBounds = CGRect(x: 32, y: 30, width: 310, height: 250)
        WatermarkAnnotation(text: "QA TEST").draw(in: bitmap, bounds: imageBounds)
        let pixels = try XCTUnwrap(bitmap.data).bindMemory(to: UInt8.self, capacity: 320 * 1600)
        func ink(in xRange: Range<Int>, _ yRange: Range<Int>) -> Bool {
            yRange.contains { y in xRange.contains { x in pixels[(319 - y) * 1600 + 4 * x + 3] > 0 } }
        }
        XCTAssertTrue(ink(in: 45..<115, 235..<270))
        XCTAssertTrue(ink(in: 45..<115, 110..<155))
        XCTAssertFalse(ink(in: 0..<32, 0..<320))
        XCTAssertFalse(ink(in: 32..<342, 280..<320))
    }

    func testReportCheckpoints() {
        XCTAssertEqual(SurvivalReporter.dueCheckpoint(ageDays: 0, lastSent: -1), 0)
        XCTAssertNil(SurvivalReporter.dueCheckpoint(ageDays: 0, lastSent: 0))
        XCTAssertNil(SurvivalReporter.dueCheckpoint(ageDays: 5, lastSent: 3))
        XCTAssertEqual(SurvivalReporter.dueCheckpoint(ageDays: 8, lastSent: 3), 7)
        XCTAssertEqual(SurvivalReporter.dueCheckpoint(ageDays: 95, lastSent: 30), 90)
        XCTAssertNil(SurvivalReporter.dueCheckpoint(ageDays: 40, lastSent: 30))
    }

    func testCaptureModeBarAvoidsNotchHorizontally() {
        let bounds = NSRect(x: 120, y: 40, width: 1000, height: 800)
        let size = NSSize(width: 360, height: 49)
        let notch = NSRect(x: 540, y: 805, width: 160, height: 35)
        let centered = CaptureModeBar.initialFrame(size: size, in: bounds, notch: nil)
        let besideNotch = CaptureModeBar.initialFrame(size: size, in: bounds, notch: notch)

        XCTAssertEqual(centered.maxY, bounds.maxY - 4)
        XCTAssertEqual(centered.midX, bounds.midX)
        XCTAssertEqual(besideNotch.maxY, centered.maxY)
        XCTAssertFalse(besideNotch.intersects(notch))
        XCTAssertTrue(bounds.contains(besideNotch))

        let wideSize = NSSize(width: 500, height: 49)
        let compactBar = CaptureModeBar.initialFrame(size: wideSize, in: bounds, notch: notch)
        XCTAssertLessThan(compactBar.width, wideSize.width)
        XCTAssertEqual(compactBar.maxY, centered.maxY)
        XCTAssertFalse(compactBar.intersects(notch))
        XCTAssertTrue(bounds.contains(compactBar))
    }

    func testScrollControlsStayTogetherNearDisplayEdges() throws {
        _ = NSApplication.shared
        let controls = CaptureScrollControls {}
        let buttons = controls.subviews.compactMap { $0 as? NSButton }
        XCTAssertEqual(buttons.count, 2)
        let start = try XCTUnwrap(buttons.first)
        let help = try XCTUnwrap(buttons.last)
        let wideWidth = start.frame.width + 2 * help.frame.width + 80
        let available = NSRect(x: 6, y: 6, width: wideWidth + 160, height: 440)

        for x in [available.minX, available.maxX - 30] {
            let narrow = NSRect(x: x, y: 12, width: 30, height: 120)
            controls.place(near: narrow, in: available)
            XCTAssertTrue(available.contains(controls.frame))
            XCTAssertTrue(controls.bounds.contains(start.frame))
            XCTAssertTrue(controls.bounds.contains(help.frame))
            XCTAssertGreaterThan(help.frame.minX, start.frame.maxX)
            XCTAssertGreaterThan(controls.frame.minY, narrow.maxY)
        }

        let wide = NSRect(x: available.minX + 80, y: 160, width: wideWidth, height: 160)
        controls.place(near: wide, in: available)
        XCTAssertEqual(controls.frame.minX + start.frame.midX, wide.midX, accuracy: 0.5)
        XCTAssertEqual(controls.frame.maxX, wide.maxX, accuracy: 0.5)
        XCTAssertLessThan(controls.frame.maxY, wide.minY)
    }

    func testScrollHelpCentersOnCaptureWindowAndReturnsToTheSameSelection() throws {
        _ = NSApplication.shared
        let overlayFrame = NSRect(x: 10, y: 24, width: 1000, height: 700)
        let window = NSWindow(contentRect: overlayFrame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let selection = SelectionView(frame: NSRect(origin: .zero, size: overlayFrame.size))
        let rect = NSRect(x: 50, y: 130, width: 400, height: 210)
        selection.updateSelectionRect(rect)
        window.contentView = selection
        let controls = CaptureScrollControls { XCTFail("Returning from help must not start scrolling.") }
        controls.place(near: rect, in: selection.bounds)
        selection.addSubview(controls)
        defer {
            controls.dismissHelp(restoreFocus: false)
            window.close()
        }

        let startButton = try XCTUnwrap(controls.subviews.first as? NSButton)
        let helpButton = try XCTUnwrap(controls.subviews.last as? NSButton)
        XCTAssertTrue(startButton.isEnabled)
        helpButton.performClick(nil)
        let panel = try XCTUnwrap(window.childWindows?.first as? ScrollCaptureHelpPanel)
        XCTAssertTrue(controls.isShowingHelp)
        XCTAssertFalse(startButton.isEnabled)
        XCTAssertFalse(startButton.isHidden)
        XCTAssertEqual(panel.frame.size, NSSize(width: 640, height: 480))
        XCTAssertEqual(panel.frame.midX, window.frame.midX)
        XCTAssertEqual(panel.frame.midY, window.frame.midY)
        XCTAssertEqual(selection.currentSelectionRect, rect)

        let content = try XCTUnwrap(panel.contentView)
        let scroll = try XCTUnwrap(content.subviews.compactMap { $0 as? NSScrollView }.first)
        let document = try XCTUnwrap(scroll.documentView)
        let bottom = document.bounds.height - scroll.contentSize.height
        scroll.contentView.scroll(to: NSPoint(x: 0, y: bottom))
        XCTAssertGreaterThan(scroll.documentVisibleRect.minY, 0)
        let stack = try XCTUnwrap(document.subviews.first as? NSStackView)
        let back = try XCTUnwrap(stack.arrangedSubviews.last as? NSButton)
        back.performClick(nil)
        XCTAssertFalse(controls.isShowingHelp)
        XCTAssertTrue(startButton.isEnabled)
        XCTAssertTrue(window.childWindows?.isEmpty ?? true)
        XCTAssertEqual(selection.currentSelectionRect, rect)

        helpButton.performClick(nil)
        let reopenedPanel = try XCTUnwrap(window.childWindows?.first as? ScrollCaptureHelpPanel)
        XCTAssertNotNil(reopenedPanel.standardWindowButton(.closeButton))
        reopenedPanel.performClose(nil)
        XCTAssertFalse(controls.isShowingHelp)
        XCTAssertTrue(startButton.isEnabled)
        XCTAssertEqual(selection.currentSelectionRect, rect)
    }

    func testScrollHelpShowsAllIllustrationsAndReturnButtonInOneDocument() throws {
        _ = NSApplication.shared

        for width: CGFloat in [320, 640] {
            var didGoBack = false
            let size = NSSize(width: width, height: 480)
            let controller = ScrollCaptureHelpController(size: size) { didGoBack = true }
            let view = controller.view
            view.layoutSubtreeIfNeeded()
            XCTAssertEqual(view.bounds.size, size)
            let scroll = try XCTUnwrap(view.subviews.compactMap { $0 as? NSScrollView }.first)
            let stack = try XCTUnwrap(scroll.documentView?.subviews.first as? NSStackView)
            let sections = stack.arrangedSubviews.compactMap { $0 as? NSStackView }
            let images = sections.compactMap { $0.arrangedSubviews.last as? NSImageView }
            XCTAssertEqual(images.compactMap(\.image).count, 3)
            XCTAssertEqual(scroll.frame, view.bounds)
            XCTAssertEqual(stack.edgeInsets.top, 60)
            XCTAssertGreaterThan(stack.bounds.height, scroll.contentSize.height)
            let back = try XCTUnwrap(stack.arrangedSubviews.last as? NSButton)
            let document = try XCTUnwrap(scroll.documentView)
            let buttonRect = document.convert(back.bounds, from: back)
            XCTAssertFalse(scroll.documentVisibleRect.intersects(buttonRect))
            scroll.contentView.scroll(to: NSPoint(x: 0, y: document.bounds.height - scroll.contentSize.height))
            XCTAssertTrue(scroll.documentVisibleRect.contains(buttonRect))
            back.performClick(nil)
            XCTAssertTrue(didGoBack)
        }
    }

    func testCaptureModeBarDragCanCrossNotch() throws {
        _ = NSApplication.shared
        let bounds = NSRect(x: 0, y: 0, width: 1800, height: 1000)
        let notch = NSRect(x: 820, y: 965, width: 160, height: 35)
        let host = NSView(frame: bounds)
        let bar = CaptureModeBar(in: bounds, notch: notch)
        host.addSubview(bar)
        let grip = try XCTUnwrap(bar.subviews.compactMap { $0 as? ToolbarDragHandle }.first)
        XCTAssertTrue(grip.moveCursor === SelectionView.moveSelectionCursor)
        XCTAssertFalse(bar.frame.intersects(notch))

        func mouse(_ type: NSEvent.EventType, x: CGFloat) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: x, y: 980), modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }

        let start = bar.frame.minX + grip.frame.midX
        let dragOrigin = start + 1
        let delta = notch.midX - bar.frame.midX
        grip.mouseDown(with: try mouse(.leftMouseDown, x: start))
        grip.mouseDragged(with: try mouse(.leftMouseDragged, x: dragOrigin))
        grip.mouseDragged(with: try mouse(.leftMouseDragged, x: dragOrigin + delta))
        grip.mouseUp(with: try mouse(.leftMouseUp, x: dragOrigin + delta))

        XCTAssertEqual(bar.frame.midX, notch.midX)
        XCTAssertTrue(bar.frame.intersects(notch))
    }

    func testRecordingShortcutUsesShiftCommandR() {
        let shortcut = HotkeyManager.defaultScreenRecordingHotkey
        XCTAssertEqual(HotkeyManager.keyString(shortcut.keyCode), "R")
        XCTAssertEqual(shortcut.modifiers, HotkeyManager.defaultHotkey.modifiers)
        XCTAssertEqual(
            HotkeyManager.shared.hotkeyConflictMessage(
                forKeyCode: shortcut.keyCode, modifiers: shortcut.modifiers, assigningTo: .screenshot
            ),
            L10n.shortcutConflictRecord
        )
    }

    func testFeishuOwnership() {
        for policy in FeishuPolicy.allCases {
            XCTAssertTrue(policy.allowsCapture(whileFeishuRunning: false))
            XCTAssertEqual(policy.allowsCapture(whileFeishuRunning: true), policy == .alwaysUs)
            XCTAssertEqual(policy.pausesWhenFeishuRuns, policy != .alwaysUs)
        }
    }

    func testLensSamplesTheFirstBackingPixelInEachLogicalPoint() {
        let frame = CGRect(x: -1600, y: 40, width: 1600, height: 900)
        let backingSize = CGSize(width: 3200, height: 1800)
        for offset in [0.0, 0.5] {
            let cursor = CGPoint(x: frame.minX + 12 + offset, y: frame.maxY - 34 - offset)
            XCTAssertEqual(
                MagnifierLensPanelSampler.pixelCoordinate(
                    globalPoint: cursor, screenFrame: frame, snapshotSize: backingSize
                ),
                CGPoint(x: 24, y: 68)
            )
        }
    }

    func testLensClipboardTextMatchesTheDisplayedColorFormat() {
        let sample = MagnifierLensPanelWindow.Sample(r: 12, g: 34, b: 56)
        XCTAssertEqual(MagnifierLensPanelWindow.Format.hex.string(for: sample), "#0C2238")
        XCTAssertEqual(MagnifierLensPanelWindow.Format.rgb.string(for: sample), "12,34,56")
    }

    func testDefaultShortcutIsShiftCommandA() {
        let hk = HotkeyManager.defaultHotkey
        XCTAssertEqual(HotkeyManager.modifierString(hk.modifiers) + HotkeyManager.keyString(hk.keyCode), "⇧⌘A")
    }

    /// 2026-11-21 user bug: an update found during a capture froze the overlay (modal alert hidden under it).
    /// The prompt must wait until the capture ends. Do not remove.
    func testUpdatePromptWaitsForCaptureToEnd() {
        StatusBarController.isCaptureActive = { true }
        StatusBarController.presentBackgroundUpdatePrompt(version: "9.9.9", required: false)
        XCTAssertTrue(StatusBarController.hasPendingUpdatePrompt, "update prompt must be held while capturing")
        StatusBarController.isCaptureActive = { false }
    }
}

private final class SelectionCompletionRecorder: SelectionViewDelegate {
    var completions: [(rect: NSRect, isWindowSelection: Bool, windowID: CGWindowID?)] = []

    func selectionDidStart(reason: SelectionStartReason) {}

    func selectionDidComplete(rect: NSRect, inView view: NSView, isWindowSelection: Bool, windowID: CGWindowID?) {
        completions.append((rect, isWindowSelection, windowID))
    }
}

private final class DeferredScreenshotSnapshot: ScreenSnapshotProviding {
    private var eventHandler: ((ScreenSnapshotEvent) -> Void)?

    func prewarm() {}

    func capture(
        targets: [ScreenSnapshotTarget],
        eventHandler: @escaping (ScreenSnapshotEvent) -> Void
    ) -> ScreenSnapshotCancellation {
        self.eventHandler = eventHandler
        return { [weak self] in self?.eventHandler = nil }
    }

    func deliver(_ event: ScreenSnapshotEvent) {
        eventHandler?(event)
    }
}
