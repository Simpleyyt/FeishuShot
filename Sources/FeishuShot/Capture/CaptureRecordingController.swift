import AppKit
import AVFoundation
import CoreImage
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

final class CaptureRecordingController: NSObject {
    private static var active: CaptureRecordingController?

    private let rect: CGRect
    private let screen: NSScreen
    private let options: CaptureRecordingOptions
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    private var stream: SCStream?
    private var file: CaptureRecordingWriter?
    private var controls: NSPanel?
    private var outline: NSPanel?
    private var cameraPanel: NSPanel?
    private var camera: RecordingCamera?
    private var cursorEffects: RecordingCursorEffects?
    private var cursorHighlight: RecordingCursorHighlight?
    private var timer: Timer?
    private weak var pauseButton: NSButton?
    private var startedAt: TimeInterval = 0
    private var pausedAt: TimeInterval?
    private var pausedDuration: TimeInterval = 0
    private var finishing = false
    private var setupFailed = false
    private var maximumDuration: TimeInterval { options.format == .gif ? 300 : 3600 }

    private var movieURL: URL { directory.appendingPathComponent("recording.mp4") }

    private init(rect: CGRect, screen: NSScreen, options: CaptureRecordingOptions) {
        self.rect = rect
        self.screen = screen
        self.options = options
    }

    static func start(rect: CGRect, screen: NSScreen, options: CaptureRecordingOptions) {
        guard active == nil else { return }
        let controller = CaptureRecordingController(rect: rect, screen: screen, options: options)
        active = controller
        Task { @MainActor in
            do {
                try await controller.begin()
            } catch {
                await controller.file?.discard()
                controller.report(error)
                controller.cleanUp()
            }
        }
    }

    static var isActive: Bool { active != nil }

    @MainActor private func begin() async throws {
        if options.capturesMicrophone {
            guard await AVCaptureDevice.requestAccess(for: .audio) else { throw RecordingError.microphoneUnavailable }
        }
        if options.showsCamera {
            guard await AVCaptureDevice.requestAccess(for: .video) else { throw RecordingError.cameraUnavailable }
            camera = try await RecordingCamera.start()
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let content = try await SCShareableContent.current
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let display = content.displays.first(where: { $0.displayID == id }) else {
            throw RecordingError.displayUnavailable
        }
        let bounds = CGDisplayBounds(id)
        let selection = rect.intersection(bounds)
        guard !selection.isEmpty else { throw RecordingError.displayUnavailable }
        // Leave the recording outline outside the exported region. The top
        // edge has one point of padding and the other edges have two.
        let source = selection.width > 4 && selection.height > 3
            ? CGRect(x: selection.minX + 2, y: selection.minY + 1,
                     width: selection.width - 4, height: selection.height - 3)
            : selection
        let pixelScale = min(screen.backingScaleFactor, (options.format == .gif ? 1280 : 4096) / max(source.width, source.height))
        let width = max(2, Int(source.width * pixelScale) / 2 * 2)
        let height = max(2, Int(source.height * pixelScale) / 2 * 2)
        let config = SCStreamConfiguration()
        config.sourceRect = source.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
        config.width = width
        config.height = height
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.minimumFrameInterval = CMTime(value: 1, timescale: options.format == .gif ? 12 : 30)
        config.showsCursor = options.highlightsCursor || options.showsClickEffects
        if config.showsCursor {
            cursorEffects = RecordingCursorEffects(region: source, highlight: options.highlightsCursor, clicks: options.showsClickEffects)
        }
        config.capturesAudio = options.capturesAudio
        config.excludesCurrentProcessAudio = true
        let filter = SCContentFilter(display: display, excludingApplications: content.applications.filter {
            $0.processID == ProcessInfo.processInfo.processIdentifier
        }, exceptingWindows: [])
        if #available(macOS 15.0, *) {
            config.captureMicrophone = options.capturesMicrophone
        } else if options.capturesMicrophone {
            throw RecordingError.microphoneUnavailable
        }
        let writer = try CaptureRecordingWriter(url: movieURL, width: width, height: height,
                                                audio: options.capturesAudio, microphone: options.capturesMicrophone,
                                                camera: camera, cursorEffects: cursorEffects)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        self.stream = stream
        file = writer
        try stream.addStreamOutput(writer, type: .screen, sampleHandlerQueue: writer.queue)
        if options.capturesAudio {
            try stream.addStreamOutput(writer, type: .audio, sampleHandlerQueue: writer.queue)
        }
        if #available(macOS 15.0, *), options.capturesMicrophone {
            try stream.addStreamOutput(writer, type: .microphone, sampleHandlerQueue: writer.queue)
        }
        showRecordingOutline()
        try await showCountdown()
        cursorEffects?.start()
        try await stream.startCapture()
        guard !setupFailed else { throw RecordingError.displayUnavailable }
        startedAt = ProcessInfo.processInfo.systemUptime
        showControls()
        if options.highlightsCursor {
            let highlight = RecordingCursorHighlight(region: selectionFrame)
            cursorHighlight = highlight
            highlight.start()
        }
    }

    private var selectionFrame: NSRect {
        let cgBounds = CGDisplayBounds(
            screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? CGMainDisplayID()
        )
        let source = rect.intersection(cgBounds)
        return NSRect(x: screen.frame.minX + source.minX - cgBounds.minX,
                      y: screen.frame.maxY - (source.maxY - cgBounds.minY),
                      width: source.width, height: source.height)
    }

    @MainActor private func showCountdown() async throws {
        let selection = selectionFrame
        let panel = NSPanel(
            contentRect: NSRect(x: selection.midX - 80, y: selection.midY - 80, width: 160, height: 160),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = .screenSaver
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 80
        container.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        let label = NSTextField(labelWithString: "")
        label.font = .monospacedDigitSystemFont(ofSize: 90, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.frame = NSRect(x: 0, y: 23, width: 160, height: 114)
        container.addSubview(label)
        panel.contentView = container
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        for number in [3, 2, 1] {
            label.stringValue = String(number)
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    private func showRecordingOutline() {
        let frame = screen.frame
        let selection = selectionFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = RecordingOutlineView(selection: selection)
        panel.orderFrontRegardless()
        outline = panel
    }

    private func showControls() {
        let selection = selectionFrame
        if let camera {
            let preview = NSPanel(contentRect: RecordingCamera.insetRect(in: selection),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            preview.level = .floating
            preview.hidesOnDeactivate = false
            preview.hasShadow = false
            preview.ignoresMouseEvents = true
            preview.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            if let content = preview.contentView {
                content.wantsLayer = true
                let layer = camera.makePreviewLayer()
                layer.frame = content.bounds
                content.layer?.addSublayer(layer)
            }
            preview.orderFrontRegardless()
            cameraPanel = preview
        }

        let bounds = screen.visibleFrame.insetBy(dx: 5, dy: 5)
        let isGIF = options.format == .gif
        let size = NSSize(width: isGIF ? 282 : 334, height: 41)
        let below = selection.minY - size.height - 10
        let frame = NSRect(
            x: min(max(selection.maxX - size.width - 2, bounds.minX), bounds.maxX - size.width),
            y: min(max(below >= bounds.minY ? below : selection.maxY + 10, bounds.minY), bounds.maxY - size.height),
            width: size.width, height: size.height
        )
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let row = NSView(frame: NSRect(origin: .zero, size: size))
        row.appearance = NSAppearance(named: .aqua)
        row.wantsLayer = true
        row.layer?.cornerRadius = 8
        row.layer?.backgroundColor = NSColor.white.cgColor
        panel.contentView = row

        let grip = ToolbarDragHandle(frame: NSRect(x: 11, y: 11, width: 18, height: 18))
        var dragOrigin = panel.frame.origin
        grip.onDragStart = { [weak panel] in
            if let panel { dragOrigin = panel.frame.origin }
        }
        grip.onDrag = { [weak panel] offset in
            let proposed = NSRect(origin: dragOrigin, size: size).offsetBy(dx: offset.width, dy: offset.height)
            panel?.setFrameOrigin(EditorToolbarPlacement.draggedToolbarRect(proposed, in: bounds).origin)
        }
        row.addSubview(grip)

        let pause = CaptureModeButton(title: "", target: self, action: #selector(togglePause))
        pause.frame = NSRect(x: 35, y: 7, width: 30, height: 28)
        pause.isBordered = false
        pauseButton = pause
        updatePauseButton()
        row.addSubview(pause)

        let elapsed = NSTextField(labelWithString: timerLabel(elapsed: 0))
        elapsed.frame = NSRect(x: isGIF ? 74 : 76, y: 9, width: size.width - 174, height: 21)
        elapsed.font = .monospacedDigitSystemFont(ofSize: 14, weight: .regular)
        elapsed.textColor = captureSecondaryText
        row.addSubview(elapsed)

        let stop = CaptureModeButton(title: Localizer.string("captureRecordingEnd"), target: self, action: #selector(stopRecording))
        stop.frame = NSRect(x: size.width - 89, y: 7, width: 72, height: 28)
        stop.isBordered = false
        stop.wantsLayer = true
        stop.layer?.backgroundColor = toolbarDangerRed.cgColor
        stop.layer?.cornerRadius = 6
        stop.attributedTitle = NSAttributedString(string: stop.title, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white,
        ])
        row.addSubview(stop)
        controls = panel
        panel.orderFrontRegardless()

        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self, weak elapsed] _ in
            guard let self, let elapsed else { return }
            let now = self.pausedAt ?? ProcessInfo.processInfo.systemUptime
            let seconds = max(0, now - self.startedAt - self.pausedDuration)
            elapsed.stringValue = self.timerLabel(elapsed: seconds)
            if seconds >= self.maximumDuration { self.stopRecording() }
        }
    }

    private func timerLabel(elapsed: TimeInterval) -> String {
        let current = recordingClock(min(elapsed, maximumDuration))
        let limit = recordingClock(maximumDuration)
        if options.format == .gif {
            return "\(current.dropFirst(3)) \u{200A}/ \u{2009}\(limit.dropFirst(3))"
        }
        return "\(current)  /  \(limit)"
    }

    private func updatePauseButton() {
        let paused = pausedAt != nil
        pauseButton?.image = FeishuVectorIcon.retinaImage(
            paused ? "recordPlay" : "recordPause", size: 20, color: toolbarIconGray
        )
        pauseButton?.setAccessibilityLabel(Localizer.string(paused ? "recordingResume" : "recordingPause"))
    }

    @objc private func togglePause() {
        guard !finishing, let file else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let pausedAt {
            pausedDuration += now - pausedAt
            self.pausedAt = nil
            cursorHighlight?.start()
        } else {
            pausedAt = now
            cursorHighlight?.stop()
        }
        file.setPaused(pausedAt != nil, uptime: now)
        updatePauseButton()
    }

    @objc private func stopRecording() { finish() }

    private func finish() {
        guard !finishing, let stream, let file else { return }
        finishing = true
        let stoppedAt = ProcessInfo.processInfo.systemUptime
        dismissControls()
        stopCamera()
        cursorEffects?.stop()
        Task { @MainActor in
            defer { cleanUp() }
            do {
                try await stream.stopCapture()
                try await file.finish(stoppedAt: stoppedAt)
                try await previewAndExport()
            } catch {
                await file.discard()
                report(error)
            }
        }
    }

    private func dismissControls() {
        cursorHighlight?.stop()
        cursorHighlight = nil
        timer?.invalidate()
        timer = nil
        controls?.orderOut(nil)
        controls = nil
        outline?.orderOut(nil)
        outline = nil
        cameraPanel?.orderOut(nil)
        cameraPanel = nil
    }

    private func stopCamera() {
        camera?.stop()
        camera = nil
    }

    private func cleanUp() {
        dismissControls()
        stopCamera()
        cursorEffects?.stop()
        cursorEffects = nil
        stream = nil
        file = nil
        try? FileManager.default.removeItem(at: directory)
        Self.active = nil
    }

    private func report(_ error: Error) {
        let message = String(format: Localizer.string("recordingFailed"), error.localizedDescription)
        ToastWindow.show(message: message, on: screen, duration: 4)
    }

    @MainActor private func saveRecording(_ file: URL) async throws -> Bool {
        let panel = NSSavePanel()
        let type: UTType = options.format == .gif ? .gif : .mpeg4Movie
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        panel.directoryURL = Defaults.screenshotSaveDirectory
        panel.title = L10n.saveRecording
        panel.prompt = L10n.saveRecordingPrompt
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "recording-\(formatter.string(from: Date())).\(file.pathExtension)"
        NSApp.activate(ignoringOtherApps: true)
        let response = await panel.begin()
        guard response == .OK, let destination = panel.url else { return false }
        let manager = FileManager.default
        if manager.fileExists(atPath: destination.path) {
            let staging = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true)
            defer { try? manager.removeItem(at: staging) }
            let item = staging.appendingPathComponent(file.lastPathComponent)
            try manager.copyItem(at: file, to: item)
            _ = try manager.replaceItemAt(destination, withItemAt: item)
        } else {
            try manager.copyItem(at: file, to: destination)
        }
        return true
    }

    @MainActor private func previewAndExport() async throws {
        let asset = AVURLAsset(url: movieURL)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0,
              try await !asset.loadTracks(withMediaType: .video).isEmpty else { throw RecordingError.noFrames }
        var range: RecordingRange?
        while let output = await RecordingPreviewWindow.present(movie: movieURL, duration: duration,
                                                                 screen: screen, range: range) {
            range = output.range
            let file = try await prepareExport(range: output.range)
            switch output.destination {
            case .download:
                if try await saveRecording(file) { return }
            case .clipboard:
                try copyRecordingFile(file)
                return
            }
        }
    }

    @MainActor private func copyRecordingFile(_ file: URL) throws {
        let manager = FileManager.default
        // The normal recording workspace is removed when the preview closes.
        // A file on the pasteboard needs to remain available after that cleanup.
        let folder = manager.temporaryDirectory
            .appendingPathComponent("FeishuShotClipboard", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMddHHmmss"
        let name = "\(formatter.string(from: Date()))_rec_-convert"
        let destination = folder.appendingPathComponent(name).appendingPathExtension(file.pathExtension)
        do {
            try manager.moveItem(at: file, to: destination)
            let clipboard = NSPasteboard.general
            let filenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
            clipboard.declareTypes([filenamesType, .fileURL], owner: nil)
            guard clipboard.setString(destination.absoluteString, forType: .fileURL),
                  clipboard.setPropertyList([destination.path], forType: filenamesType) else {
                throw RecordingError.exportFailed
            }
        } catch {
            try? manager.removeItem(at: folder)
            throw error
        }
    }

    @MainActor private func prepareExport(range: RecordingRange) async throws -> URL {
        if options.format == .gif {
            ToastWindow.show(message: Localizer.string("recordingExportingGIF"), on: screen, duration: 600)
            defer { ToastWindow.dismiss() }
            let file = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("gif")
            try await Self.exportGIF(from: movieURL, range: range, to: file)
            return file
        }
        let mix = options.capturesAudio && options.capturesMicrophone
        let file = directory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        try await Self.exportMovie(from: movieURL, timeRange: range.timeRange, mixAudio: mix, to: file)
        return file
    }

    private static func exportMovie(from source: URL, timeRange: CMTimeRange, mixAudio: Bool, to destination: URL) async throws {
        let asset = AVURLAsset(url: source)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw RecordingError.exportFailed
        }
        exporter.timeRange = timeRange
        // The screen stream may omit frames on a still desktop. Use a fixed
        // export clock so the MP4 plays at 30 fps even across those gaps.
        let composition = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
        composition.frameDuration = CMTime(value: 1, timescale: 30)
        composition.sourceTrackIDForFrameTiming = kCMPersistentTrackID_Invalid
        exporter.videoComposition = composition
        if mixAudio {
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            if tracks.count > 1 {
                let mix = AVMutableAudioMix()
                mix.inputParameters = tracks.map { track in
                    let parameter = AVMutableAudioMixInputParameters(track: track)
                    parameter.setVolume(0.75, at: .zero)
                    return parameter
                }
                exporter.audioMix = mix
            }
        }
        if #available(macOS 15.0, *) {
            try await exporter.export(to: destination, as: .mp4)
        } else {
            exporter.outputURL = destination
            exporter.outputFileType = .mp4
            await exporter.export()
            guard exporter.status == .completed else { throw exporter.error ?? RecordingError.exportFailed }
        }
    }

    private static func exportGIF(from movie: URL, range: RecordingRange, to destination: URL) async throws {
        let asset = AVURLAsset(url: movie)
        let duration = range.end - range.start
        guard duration > 0, duration.isFinite else { throw RecordingError.noFrames }
        let rate = 12.0
        let frameCount = max(1, Int(ceil(duration * rate)))
        // GIF stores delays as centiseconds. Round cumulative times so 12 fps
        // alternates between 8 and 9 centiseconds and preserves the trim length.
        let boundaries = (0...frameCount).map { index in
            Int((min(Double(index) / rate, duration) * 100).rounded())
        }
        let frames = zip(boundaries, boundaries.dropFirst()).enumerated().compactMap { index, interval in
            let centiseconds = interval.1 - interval.0
            return centiseconds > 0 ? (index, Double(centiseconds) / 100) : nil
        }
        guard !frames.isEmpty,
              let writer = CGImageDestinationCreateWithURL(destination as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
            throw RecordingError.exportFailed
        }
        CGImageDestinationSetProperties(writer, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 12)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 12)
        for (index, delay) in frames {
            let time = CMTime(seconds: range.start + Double(index) / rate, preferredTimescale: 600)
            let frame = try await generator.image(at: time)
            let properties = [kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay,
                kCGImagePropertyGIFUnclampedDelayTime: delay
            ]] as CFDictionary
            CGImageDestinationAddImage(writer, frame.image, properties)
        }
        guard CGImageDestinationFinalize(writer) else { throw RecordingError.exportFailed }
    }
}

extension CaptureRecordingController: SCStreamDelegate {
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.stream === stream, !self.finishing else { return }
            if self.controls == nil {
                self.setupFailed = true
            } else {
                self.report(error)
                self.cleanUp()
            }
        }
    }
}

enum RecordingError: LocalizedError {
    case displayUnavailable, noFrames, exportFailed, microphoneUnavailable, cameraUnavailable

    var errorDescription: String? {
        switch self {
        case .displayUnavailable: return L10n.fullScreenScreenshotFailed
        case .noFrames, .exportFailed: return Localizer.string("captureRecordingNoOutput")
        case .microphoneUnavailable: return Localizer.string("captureRecordingMicUnavailable")
        case .cameraUnavailable: return Localizer.string("captureRecordingCameraUnavailable")
        }
    }
}

// The stream and finalization use the same serial queue.
private final class CaptureRecordingWriter: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "feishushot.recording.writer")
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let pixels: AVAssetWriterInputPixelBufferAdaptor
    private let audio: AVAssetWriterInput?
    private let microphone: AVAssetWriterInput?
    private let camera: RecordingCamera?
    private let cursorEffects: RecordingCursorEffects?
    private lazy var compositionContext = CIContext()
    private var firstTime: CMTime?
    private var lastTime: CMTime?
    private var firstFrameUptime: TimeInterval?
    private var pausedAt: TimeInterval?
    private var pausedDuration: TimeInterval = 0

    init(url: URL, width: Int, height: Int, audio capturesAudio: Bool,
         microphone capturesMicrophone: Bool, camera: RecordingCamera?, cursorEffects: RecordingCursorEffects?) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:],
        ])
        audio = capturesAudio ? Self.audioInput(channels: 2) : nil
        microphone = capturesMicrophone ? Self.audioInput(channels: 1) : nil
        self.camera = camera
        self.cursorEffects = cursorEffects
        super.init()
        for input in [video, audio, microphone].compactMap({ $0 }) {
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw RecordingError.exportFailed }
            writer.add(input)
        }
    }

    private static func audioInput(channels: Int) -> AVAssetWriterInput {
        AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000,
            AVNumberOfChannelsKey: channels, AVEncoderBitRateKey: channels * 64000,
        ])
    }

    func setPaused(_ paused: Bool, uptime: TimeInterval) {
        queue.async {
            if paused {
                self.pausedAt = uptime
            } else if let start = self.pausedAt {
                if self.firstTime != nil { self.pausedDuration += max(0, uptime - start) }
                self.pausedAt = nil
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard pausedAt == nil, sample.isValid, CMSampleBufferDataIsReady(sample) else { return }
        let sourceTime = sample.presentationTimeStamp
        guard sourceTime.isNumeric else { return }
        let offset = CMTime(seconds: pausedDuration, preferredTimescale: 1_000_000)
        let time = sourceTime - offset
        if type == .screen {
            guard let buffer = sample.imageBuffer else { return }
            if firstTime == nil && writer.status == .unknown {
                guard writer.startWriting() else { return }
                writer.startSession(atSourceTime: time)
                firstTime = time
                firstFrameUptime = ProcessInfo.processInfo.systemUptime
            }
            guard writer.status == .writing, video.isReadyForMoreMediaData,
                  lastTime.map({ time > $0 }) ?? true else { return }
            var frame = buffer
            if camera != nil || cursorEffects != nil, let pool = pixels.pixelBufferPool {
                var composed: CVPixelBuffer?
                if CVPixelBufferPoolCreatePixelBuffer(nil, pool, &composed) == kCVReturnSuccess, let composed {
                    var image = CIImage(cvPixelBuffer: buffer)
                    if let camera { image = camera.composite(over: image) }
                    if let cursorEffects { image = cursorEffects.composite(over: image) }
                    compositionContext.render(image, to: composed)
                    frame = composed
                }
            }
            if pixels.append(frame, withPresentationTime: time) { lastTime = time }
            return
        }

        let input: AVAssetWriterInput?
        if type == .audio {
            input = audio
        } else if #available(macOS 15.0, *), type == .microphone {
            input = microphone
        } else {
            return
        }
        guard let firstTime, time >= firstTime, writer.status == .writing, let input,
              input.isReadyForMoreMediaData, let adjusted = Self.retime(sample, by: offset) else { return }
        input.append(adjusted)
    }

    private static func retime(_ sample: CMSampleBuffer, by offset: CMTime) -> CMSampleBuffer? {
        guard offset > .zero else { return sample }
        var count = 0
        guard CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: 0, arrayToFill: nil,
                                                     entriesNeededOut: &count) == noErr, count > 0 else { return nil }
        var times = Array(repeating: CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .invalid,
                                                       decodeTimeStamp: .invalid), count: count)
        guard CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: count, arrayToFill: &times,
                                                     entriesNeededOut: nil) == noErr else { return nil }
        for index in times.indices {
            if times[index].presentationTimeStamp.isNumeric { times[index].presentationTimeStamp = times[index].presentationTimeStamp - offset }
            if times[index].decodeTimeStamp.isNumeric { times[index].decodeTimeStamp = times[index].decodeTimeStamp - offset }
        }
        var adjusted: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample,
                                                           sampleTimingEntryCount: count, sampleTimingArray: &times,
                                                           sampleBufferOut: &adjusted)
        return status == noErr ? adjusted : nil
    }

    func discard() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async {
                if self.writer.status == .writing { self.writer.cancelWriting() }
                continuation.resume()
            }
        }
    }

    func finish(stoppedAt: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                guard self.writer.status == .writing, let firstTime = self.firstTime,
                      let lastTime = self.lastTime, let uptime = self.firstFrameUptime else {
                    continuation.resume(throwing: self.writer.error ?? RecordingError.noFrames)
                    return
                }
                self.video.markAsFinished()
                self.audio?.markAsFinished()
                self.microphone?.markAsFinished()
                let duration = max(1 / 30.0, (self.pausedAt ?? stoppedAt) - uptime - self.pausedDuration)
                self.writer.endSession(atSourceTime: max(lastTime + CMTime(value: 1, timescale: 30),
                                                          firstTime + CMTime(seconds: duration, preferredTimescale: 600)))
                self.writer.finishWriting {
                    if self.writer.status == .completed {
                        continuation.resume()
                    } else {
                        continuation.resume(throwing: self.writer.error ?? RecordingError.exportFailed)
                    }
                }
            }
        }
    }
}

private final class RecordingOutlineView: NSView {
    private let selection: NSRect

    init(selection: NSRect) {
        self.selection = selection
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let dimming = NSBezierPath(rect: bounds)
        dimming.appendRect(selection)
        dimming.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.5).setFill()
        dimming.fill()

        let border = NSBezierPath(rect: selection.insetBy(dx: -0.25, dy: -0.25))
        border.lineWidth = 0.5
        NSColor(srgbRed: 0.89, green: 0.16, blue: 0.56, alpha: 1).setStroke()
        border.stroke()
    }
}
