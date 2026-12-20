import SwiftUI
import ScreenCaptureKit
@preconcurrency import AVFoundation
import FoxletCore

enum CaptureMode:String,CaseIterable { case selection = "Area", window = "Window", display = "Display" }

@MainActor @Observable
final class CaptureService:NSObject {
    @ObservationIgnored weak var owner:Workspace?
    @ObservationIgnored private var panels:[FoxPanel] = []
    @ObservationIgnored private var sampling:NSColorSampler?
    @ObservationIgnored private var screenshotTask: Process?
    @ObservationIgnored private var stream:SCStream?
    @ObservationIgnored private var output:SCRecordingOutput?
    @ObservationIgnored private var destination:URL?
    @ObservationIgnored private let cameraQueue = DispatchQueue(label:"local.fox.Foxlet.camera")
    @ObservationIgnored private var cameraGeneration = UUID()
    var mirror:AVCaptureSession?
    var mirrorStarting = false
    var cameraError:String?
    var recordStart:Date?
    var preparing = false
    var stopping = false
    var includeSound = false
    var showPointer = true
    var saveGIF = false
    var renderingGIF = false
    @ObservationIgnored private var wantsGIF = false
    var screenshotCopy = false
    var screenshotDelay = 0
    var screenIssue:String?
    var picking = false

    func hideForTool() {
        owner?.concealed = true
        owner?.host?.hide(immediate:true)
        owner?.host?.relayout()
    }
    func restore() {
        owner?.concealed = false
        owner?.host?.relayout()
    }
    func screenshot(_ mode:CaptureMode) {
        guard let app = owner, !app.concealed, screenshotTask == nil else { return }
        screenIssue = nil
        let url = app.paths.output("Screenshot",ext:"png",capture:true)
        let display = app.host?.display
        let number = NSScreen.screens.firstIndex(where:{ $0 == display }).map { $0+1 } ?? 1
        var flags = ["-x","-t","png"]
        switch mode {
        case .selection: flags += ["-i"]
        case .window: flags += ["-i","-W","-o"]
        case .display: flags += ["-D\(number)"]
        }
        if screenshotDelay > 0 { flags += ["-T\(screenshotDelay)"] }
        flags.append(url.path)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath:"/usr/sbin/screencapture")
        proc.arguments = flags
        let pipe = Pipe()
        proc.standardError = pipe
        proc.standardOutput = FileHandle.nullDevice
        screenshotTask = proc
        hideForTool()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for:.milliseconds(200))
            proc.terminationHandler = { [weak self] p in
                let err = String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self).trimmed
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.screenshotTask === p, let app = self.owner else { return }
                    self.screenshotTask = nil
                    self.restore()
                    if FileManager.default.fileExists(atPath:url.path) {
                        app.data.addFiles([url],toCaptures:true)
                        if self.screenshotCopy, let data = try? Data(contentsOf:url) { app.copyImage(data) }
                        else { app.notify("Screenshot saved","camera.fill") }
                        if app.pinned { app.navigate(.captures) }
                    } else if mode == .display || !err.isEmpty && !err.lowercased().contains("cancel") {
                        self.screenIssue = "Screen capture unavailable. Check Screen & System Audio Recording in System Settings."
                        app.notify("Screenshot unavailable","exclamationmark.triangle",error:true,duration:4)
                        app.openTool(.screenshot)
                    } else { app.notify("Capture canceled","xmark.circle") }
                }
            }
            do { try proc.run() } catch { self?.screenshotTask = nil; self?.restore(); app.fail(error) }
        }
    }
    func pickColor() {
        guard let app = owner, !app.concealed else { return }
        hideForTool()
        Task { @MainActor in
            try? await Task.sleep(for:.milliseconds(120))
            let sampler = NSColorSampler()
            sampling = sampler
            let color: NSColor? = await withCheckedContinuation { continuation in
                sampler.show { choice in continuation.resume(returning:choice) }
            }
            sampling = nil; restore()
            guard let color = color?.usingColorSpace(.sRGB) else { return }
                let hex = String(format:"#%02X%02X%02X",Int(round(color.redComponent*255)),Int(round(color.greenComponent*255)),Int(round(color.blueComponent*255)))
                app.data.addColor(hex)
                let value = formatted(hex)
                app.copy(value,message:"Copied \(value)")
            if app.pinned { app.openTool(.palette) }
        }
    }
    func formatted(_ hex:String) -> String {
        guard let rgb = RGB(hex:hex) else { return hex }
        switch owner?.prefs.colorFormat { case "RGB": return rgb.css; case "HSL": return rgb.hsl; default: return rgb.hex }
    }
    func measure() {
        selectArea(prompt:"Drag to measure · Esc to cancel") { [weak self] screen,rect in
            guard let self else { return }
            let scale = screen.backingScaleFactor
            let result = "\(Int(rect.width*scale)) × \(Int(rect.height*scale)) px"
            self.owner?.copy(result,message:result)
        }
    }
    private func selectArea(prompt:String, then:@escaping (NSScreen,CGRect)->Void) {
        guard let app = owner, !app.concealed else { return }
        hideForTool()
        for screen in NSScreen.screens {
            let win = FoxPanel(contentRect:screen.frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            win.isOpaque = false; win.backgroundColor = .clear
            win.level = .screenSaver; win.isReleasedWhenClosed = false
            win.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.stationary]
            win.hasShadow = false; win.hidesOnDeactivate = false; win.animationBehavior = .none
            let ruler = RulerView(frame:CGRect(origin:.zero,size:screen.frame.size))
            ruler.prompt = prompt
            ruler.done = { [weak self] rect in
                guard let self else { return }
                self.closeSelection()
                if let rect, rect.width >= 2 && rect.height >= 2 { then(screen,rect) }
                else { self.preparing = false }
            }
            win.goBack = { [weak ruler] in ruler?.done?(nil) }
            win.contentView = ruler
            panels.append(win)
            win.makeKeyAndOrderFront(nil)
            win.makeFirstResponder(ruler)
        }
    }
    func closeSelection() {
        panels.forEach { $0.orderOut(nil); $0.close() }
        panels = []; restore()
    }
    func record(_ mode:CaptureMode) {
        guard let app = owner, !preparing, !renderingGIF, stream == nil, !app.concealed else { return }
        wantsGIF = saveGIF
        preparing = true; screenIssue = nil
        switch mode {
        case .window:
            hideForTool()
            let picker = SCContentSharingPicker.shared
            var config = SCContentSharingPickerConfiguration()
            config.allowedPickerModes = [.singleWindow]
            config.excludedBundleIDs = [Bundle.main.bundleIdentifier ?? ""]
            config.allowsChangingSelectedContent = false
            picker.defaultConfiguration = config
            picker.add(self); picker.isActive = true; picking = true
            picker.present()
        case .selection:
            selectArea(prompt:"Drag to select a recording area · Esc to cancel") { [weak self] screen, rect in
                self?.recordDisplay(screen,rect:rect)
            }
        case .display:
            guard let screen = app.host?.display else { preparing = false; return }
            app.host?.hide(immediate:true)
            recordDisplay(screen,rect:nil)
        }
    }
    private func recordDisplay(_ screen:NSScreen,rect:CGRect?) {
        Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
                guard let screen = content.displays.first(where: { $0.displayID == screen.number }) else {
                    throw ToolError("Display unavailable.")
                }
                let excluded = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                let filter = SCContentFilter(display:screen,excludingApplications:excluded,exceptingWindows:[])
                beginStream(filter,rect:rect)
            } catch { recordFailure(error) }
        }
    }
    private func beginStream(_ filter:SCContentFilter,rect:CGRect?) {
        guard let app = owner, preparing, stream == nil else { return }
        restore()
        let url = app.paths.output("Screen recording",ext:"mp4",capture:true)
        destination = url
        let config = SCStreamConfiguration()
        let size = rect?.size ?? filter.contentRect.size
        guard size.width >= 8 && size.height >= 8 else { recordFailure(ToolError("Select an area at least 8 points wide and high.")); return }
        let scale = min(CGFloat(filter.pointPixelScale),4096/size.width,2304/size.height)
        config.width = max(2,Int(size.width*scale)/2*2)
        config.height = max(2,Int(size.height*scale)/2*2)
        if let rect { config.sourceRect = rect }
        config.showsCursor = showPointer
        config.capturesAudio = includeSound; config.excludesCurrentProcessAudio = true
        config.minimumFrameInterval = CMTime(value:1,timescale:30)
        config.queueDepth = 5
        let recording = SCRecordingOutputConfiguration()
        recording.outputURL = url
        recording.videoCodecType = .h264; recording.outputFileType = .mp4
        let out = SCRecordingOutput(configuration:recording,delegate:self)
        let flow = SCStream(filter:filter,configuration:config,delegate:self)
        stream = flow; output = out
        Task { @MainActor in
            do {
                try flow.addRecordingOutput(out)
                try await flow.startCapture()
                if self.stream === flow { preparing = false; recordStart = Date(); app.host?.relayout() }
            } catch { recordFailure(error) }
        }
    }
    func stopRecording() {
        guard let flow = stream, !stopping else { return }
        stopping = true
        Task { @MainActor in
            do { try await flow.stopCapture() }
            catch { if stream === flow { recordFailure(error) } }
        }
    }
    private func finishPicker() {
        guard picking else { return }
        SCContentSharingPicker.shared.remove(self); SCContentSharingPicker.shared.isActive = false
        picking = false
    }
    private func clearRecorder() {
        stream = nil; output = nil; recordStart = nil; preparing = false; stopping = false
        finishPicker(); restore()
    }
    private func recordFailure(_ error:Error) {
        clearRecorder()
        screenIssue = error.localizedDescription
        owner?.openTool(.record)
    }
    func storeRecording(_ url:URL,includeGIF:Bool) async {
        guard let app = owner else { return }
        app.data.addFiles([url],toCaptures:true)
        guard includeGIF else { app.notify("Recording saved","film"); return }
        renderingGIF = true
        defer { renderingGIF = false }
        let gif = app.paths.output("Screen clip",ext:"gif",capture:true)
        app.notify("MP4 saved · Making GIF","film")
        do {
            try await Files.video(url,to:gif,format:.gif,preset:AVAssetExportPresetHighestQuality,gifSeconds:10)
            app.data.addFiles([gif],toCaptures:true)
            app.notify("MP4 and GIF saved","photo.on.rectangle")
        } catch {
            try? FileManager.default.removeItem(at:gif)
            screenIssue = "Your video was saved, but the GIF could not be made. Try Video tools."
            app.notify("MP4 saved · GIF failed","exclamationmark.triangle",error:true,duration:5)
        }
    }
    func startMirror() {
        guard mirror == nil, !mirrorStarting, let app = owner else { return }
        cameraError = nil; mirrorStarting = true
        let generation = UUID()
        cameraGeneration = generation
        Task { @MainActor in
            defer { if generation == cameraGeneration { mirrorStarting = false } }
            guard let device = AVCaptureDevice.default(for:.video) else { cameraError = "No camera connected."; return }
            app.dialogOpen = true
            let grant = await AVCaptureDevice.requestAccess(for:.video)
            app.dialogOpen = false
            guard grant else { cameraError = "Allow Camera in System Settings to use the mirror."; return }
            guard generation == cameraGeneration, app.tool == .mirror && app.expanded else { return }
            do {
                let input = try AVCaptureDeviceInput(device:device)
                let session = AVCaptureSession()
                session.sessionPreset = .medium
                guard session.canAddInput(input) else { throw ToolError("Camera unavailable.") }
                session.addInput(input)
                mirror = session
                cameraQueue.async { session.startRunning() }
            } catch { cameraError = error.localizedDescription }
        }
    }
    func stopMirror() {
        cameraGeneration = UUID(); mirrorStarting = false
        if let session = mirror { mirror = nil; cameraQueue.async { session.stopRunning() } }
    }
    func shutdown() {
        stopMirror(); finishPicker(); stopRecording()
        if screenshotTask?.isRunning == true { screenshotTask?.terminate() }
        panels.forEach { $0.close() }
        panels = []
    }
}

extension CaptureService: SCContentSharingPickerObserver,SCStreamDelegate,SCRecordingOutputDelegate {
    nonisolated func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?) {
        Task { @MainActor in if self.picking { self.clearRecorder() } }
    }
    nonisolated func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,for stream:SCStream?) {
        Task { @MainActor in if self.picking && self.preparing { self.beginStream(filter,rect:nil) } }
    }
    nonisolated func contentSharingPickerStartDidFailWithError(_ error:Error) {
        Task { @MainActor in self.recordFailure(error) }
    }
    nonisolated func stream(_ stream:SCStream,didStopWithError error:Error) {
        Task { @MainActor in
            if stream === self.stream && !self.stopping { self.recordFailure(error) }
        }
    }
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput:SCRecordingOutput) {
        Task { @MainActor in
            guard self.output === recordingOutput, let url = self.destination else { return }
            let gif = self.wantsGIF
            self.clearRecorder()
            await self.storeRecording(url,includeGIF:gif)
        }
    }
    nonisolated func recordingOutput(_ recordingOutput:SCRecordingOutput,didFailWithError error:Error) {
        Task { @MainActor in
            if self.output === recordingOutput { self.recordFailure(error) }
        }
    }
}

final class RulerView:NSView {
    var start:CGPoint?
    var current:CGPoint?
    var prompt = ""
    var done:((CGRect?)->Void)?
    override var isFlipped:Bool { true }
    override var acceptsFirstResponder:Bool { true }
    override func resetCursorRects() { addCursorRect(bounds,cursor:.crosshair) }
    override func mouseDown(with event:NSEvent) {
        start = convert(event.locationInWindow,from:nil)
        current = start; needsDisplay = true
    }
    override func mouseDragged(with event:NSEvent) {
        current = convert(event.locationInWindow,from:nil); needsDisplay = true
    }
    override func mouseUp(with event:NSEvent) {
        current = convert(event.locationInWindow,from:nil); done?(selection)
    }
    override func rightMouseDown(with event:NSEvent) { done?(nil) }
    override func keyDown(with event:NSEvent) { if event.keyCode == 53 { done?(nil) } }
    var selection:CGRect? {
        guard let a = start,let b = current else { return nil }
        return CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(b.x-a.x),height:abs(b.y-a.y)).intersection(bounds).integral
    }
    override func draw(_ dirtyRect:NSRect) {
        NSColor.black.withAlphaComponent(0.26).setFill(); bounds.fill()
        var title = prompt
        var origin = CGPoint(x:bounds.midX,y:bounds.minY+64)
        if let rect = selection, !rect.isNull {
            NSColor.clear.setFill(); rect.fill(using:.copy)
            NSColor.white.setStroke(); NSBezierPath(rect:rect).stroke()
            let factor = window?.backingScaleFactor ?? 1
            title = "\(Int(rect.width*factor)) × \(Int(rect.height*factor)) px   ·   \(Int(rect.width)) × \(Int(rect.height)) pt"
            origin = CGPoint(x:rect.midX,y:rect.maxY+12)
        }
        let label = NSAttributedString(string:title,attributes:[.foregroundColor:NSColor.white,.font:NSFont.monospacedSystemFont(ofSize:13,weight:.medium)])
        let size = label.size()
        let area = CGRect(x:max(10,min(bounds.width-size.width-38,origin.x-size.width/2-14)),y:min(bounds.height-45,origin.y),width:size.width+28,height:size.height+16)
        NSColor.black.withAlphaComponent(0.92).setFill()
        NSBezierPath(roundedRect:area,xRadius:10,yRadius:10).fill()
        label.draw(at:CGPoint(x:area.minX+14,y:area.minY+8))
    }
}
