#if DEBUG
import AppKit
import PDFKit
import SwiftUI
import CoreServices
import FoxletCore
import AVFoundation
import UniformTypeIdentifiers
import CoreGraphics
import Carbon.HIToolbox

@MainActor
enum IntegrationChecks {
    static var count = 0
    static func check(_ condition: @autoclosure () throws -> Bool,_ name:String) throws {
        if try !condition() { throw ToolError("Check failed: "+name) }
        count += 1
        print("PASS  " + name)
    }
    static func run(_ app:Workspace,host:PanelController) async throws {
        guard app.isolated else { throw ToolError("Tests require an isolated library.") }
        app.prefs.animate = false; app.prefs.chime = false
        let paths = app.paths
        let guide = try GuideChapter.read()
        try check(guide.count == 9 && guide.allSatisfy{ !$0.blocks.isEmpty },"nine native guide chapters")
        try check(guide.first(where:{ $0.title == "Agents" })?.blocks.flatMap{ $0.runs }.filter{ $0.link != nil }.count == 5,"clickable agent documentation")
        try check(app.board.name != NSPasteboard.general.name,"isolated pasteboard")
        try check(!app.prefs.clipEnabled && !app.prefs.persistClips && !app.agents.connected,"clean privacy defaults")
        try check(Tool.allCases.count == 30 && Set(Tool.allCases.map(\.rawValue)).count == 30,"30 distinct tools")
        try check(Page.tabs.count == 10 && Pack.allCases.allSatisfy{ Set($0.tabs) == Set(Page.tabs) },"every preset retains all ten tabs")
        for t in Tool.allCases { app.openTool(t); try check(app.tool == t || app.page == t.page,"route \(t.rawValue)") }
        for pack in Pack.allCases {
            app.prefs.select(pack)
            try check(app.prefs.quick.count == 4 && Set(app.prefs.quick).count == 4 && app.matchingTools.count == 30,"preset \(pack.rawValue)")
        }
        app.prefs.select(.everyday)
        for (q,t) in [("json",Tool.transform),("qr",.qr),("coffee",.awake),("cpu",.stats),("script",.prompter),("compress",.video)] {
            app.toolQuery = q; try check(app.matchingTools.contains(t),"search for \(q)")
        }
        app.toolQuery = ""
        app.navigate(.home)
        print("INFO  Panel \(host.panel.frame), screen \(host.display?.frame ?? .zero), visible \(host.display?.visibleFrame ?? .zero)")
        try check(host.panel.frame.maxY == host.display?.frame.maxY && abs(host.panel.frame.midX-(host.display?.frame.midX ?? 0)) <= 1,"aligned to top center")
        var m = PanelMetrics()
        m.notch = 190; m.top = 38; m.centerWidth = m.notch+124; m.compactHeight = 38
        m.left = .music; m.right = .review
        let otherScreen = CGRect(x:-1512,y:156,width:1512,height:982)
        let wings = m.frame(in:otherScreen,expanded:false)
        try check(wings.minX + m.leftSpace + m.centerWidth/2 == otherScreen.midX && wings.maxY == otherScreen.maxY,"camera clearance with two unequal activity pills")
        m.left = nil
        let single = m.frame(in:otherScreen,expanded:false)
        try check(single.minX+m.centerWidth/2 == otherScreen.midX && single.width == m.centerWidth+m.rightSpace,"one activity stays beside the notch")
        try check(m.barHeight >= m.top + 17 && m.frame(in:otherScreen,expanded:true).midX == otherScreen.midX,"expanded layout clears a simulated camera")
        for (binding,key) in Hotkeys.map {
            if binding == "Chat" {
                try check(app.prefs.binding(binding).isEmpty,"no new global chat shortcut without user selection")
                app.editShortcut("Chat"); app.readShortcut(key,[.control,.shift])
                try check(app.shownShortcut("Chat") == "⌃⇧J","optional chat shortcut can be enabled")
                continue
            }
            let shortcut = ShortcutChord(app.prefs.binding(binding))
            try check(shortcut?.code == UInt32(key) && shortcut?.mask == UInt32(controlKey | shiftKey),"default global shortcut for "+binding)
        }
        try check(ShortcutChord.command("ن",code:kVK_ANSI_K) == "k","Command K with Arabic input source")
        try check(ShortcutChord.command("л",code:kVK_ANSI_K) == "k","Command K with Cyrillic input source")
        try check(ShortcutChord.command("٠",code:kVK_ANSI_0) == "0","Arabic numeral tab selection")
        try check(ShortcutChord.command("k",code:kVK_ANSI_T) == "k","Latin layout character mapping")
        try check(ShortcutChord.command("،",code:kVK_ANSI_Comma) == ",","settings shortcut on alternate layout")
        app.editShortcut("N"); app.readShortcut(kVK_ANSI_C,[.control,.shift])
        try check(app.shortcutWarning != nil && app.shortcutRecording == "N","shortcut duplicate rejected")
        app.readShortcut(kVK_ANSI_Q,[.command])
        try check(app.shortcutWarning != nil && app.shortcutRecording == "N","plain app shortcut rejected")
        app.readShortcut(kVK_ANSI_B,[.control,.option])
        try check(app.shownShortcut("N") == "⌃⌥B" && app.shortcutRecording == nil,"remapped shortcut legend")
        app.editShortcut("N"); app.readShortcut(kVK_Delete,[])
        try check(app.shownShortcut("N") == nil,"individual shortcut disabled")
        app.editShortcut("Space"); app.readShortcut(kVK_Escape,[])
        try check(app.shownShortcut("Space") == "⌃⇧Space" && app.shortcutRecording == nil,"shortcut cancellation")
        app.prefs.bindings = [:]
        app.preset(2); app.toggleTimer()
        host.hide(immediate:true)
        try check(!app.expanded && host.panel.frame.height <= 50 && host.panel.frame.width < 450,"compact window while timing")
        try await Task.sleep(for:.milliseconds(2200))
        app.tick()
        try check(app.seconds == 0 && !app.data.timer.isRunning && app.focusCount == 1,"timer completes while closed")
        app.tick()
        try check(app.focusCount == 1,"single timer completion")
        host.show()
        try check(app.expanded && host.panel.frame.width > 600,"reopen expanded panel")
        app.setAwake(true,minutes:1)
        try check(app.awake && app.awakeUntil != nil,"temporary sleep assertion")
        try check(app.compactBadges.right == .awake,"awake activity button")
        app.setAwake(false)
        try check(!app.awake && app.awakeUntil == nil,"sleep assertion released")
        app.sound.startBeat()
        try await Task.sleep(for:.milliseconds(740))
        try check(app.sound.beating && app.sound.beat == 1,"silent metronome timing")
        app.calendar.enabled = true
        app.calendar.entries = [.init(id:"fixture",title:"Test",date:app.time.addingTimeInterval(660),end:app.time.addingTimeInterval(1200),calendar:"Test",color:.blue,link:nil)]
        try check(app.compactBadges.left == .beat && app.compactBadges.right == .event && app.eventMinutes == 11,"calendar countdown beside metronome")
        app.openBadge(.beat)
        try check(app.tool == .metronome,"activity opens the related tool")
        app.calendar.disconnect()
        app.sound.stopBeat()

        app.board.clearContents()
        app.board.setString("Before opt-in",forType:.string)
        app.setMonitoring(true); app.checkClipboard()
        try check(app.history.items.isEmpty,"no retroactive capture")
        app.board.clearContents(); app.board.setString("https://example.org",forType:.string)
        app.checkClipboard(); app.checkClipboard()
        try check(app.history.items.count == 1 && app.history.items.first?.type == .link,"change detection and link capture")
        let hidden = NSPasteboardItem()
        hidden.setString("Excluded",forType:.string)
        hidden.setData(Data(),forType:.init("org.nspasteboard.ConcealedType"))
        app.board.clearContents(); app.board.writeObjects([hidden]); app.checkClipboard()
        try check(app.history.items.count == 1,"concealed pasteboard skip")
        let attributed = NSPasteboardItem()
        attributed.setString("Filtered",forType:.string)
        attributed.setString("com.example.TestRelay",forType:.init("org.nspasteboard.source"))
        app.prefs.exclusions = "TestRelay, Foxlet"
        app.board.clearContents(); app.board.writeObjects([attributed]); app.checkClipboard()
        app.copy("Skip this internal copy")
        try check(app.history.items.count == 1,"relay source and internal app exclusions")
        app.prefs.exclusions = ""
        app.copy("Synthetic secret",sensitive:true); app.checkClipboard()
        try check(app.history.items.count == 1 && app.board.types?.contains(.init("org.nspasteboard.ConcealedType")) == true,"concealed generated value")
        app.setMonitoring(false);app.board.clearContents();app.board.setString("Paused",forType:.string);app.checkClipboard()
        app.setMonitoring(true);app.checkClipboard()
        try check(app.history.items.count == 1,"clipboard pause and resume")
        app.copy("#ACE"); app.copy("second")
        app.navigate(.clipboard)
        app.clipQuery = "ace"; app.recallSelected()
        try check(app.board.string(forType:.string) == "#ACE" && !app.expanded,"query and copy close")
        app.togglePin(app.history.items[0]); app.clearRecent()
        try check(app.history.items.count == 1 && app.history.items[0].pinned,"pinned copy survives clear")
        app.setPersistence(true)
        try check(try ClipArchive(paths: paths).recent().first?.text == "#ACE","opt-in history persisted")
        app.clipQuery = ""
        for i in 1...165 { app.copy("Synthetic copy \(i)") }
        try check(app.savedCount == 166 && app.visibleClips.count < 166,"browsing history in pages without discarding copies")
        app.selectedClip = app.visibleClips.last?.id
        let boundary = app.visibleClips.count
        app.moveClip(1)
        try check(app.visibleClips.count > boundary && app.visibleClips[boundary].id == app.selectedClip,"keyboard loads older copies")
        app.loadEarlierClips()
        try check(app.visibleClips.last?.text == "Synthetic copy 1","oldest unpinned item survives")
        app.clipQuery = "not in history"
        app.clipQuery = "synthetic copy"
        await app.clipSearchTask?.value
        try check(app.savedCount == 165 && !app.clipSearching,"only the latest search can update the results")
        app.selectedClip = app.visibleClips.last?.id
        app.moveClip(1)
        await app.clipSearchTask?.value
        try check(app.visibleClips.count > boundary && app.visibleClips[boundary].id == app.selectedClip,
                  "keyboard browsing continues across search pages")
        app.clipQuery = ""
        let longText = String(repeating:"A fox 🦊 ",count:160) + "Find this ending"
        app.copy(longText)
        app.clipQuery = "this ending"
        await app.clipSearchTask?.value
        try check(app.visibleClips.count == 1 && app.visibleClips[0].text != longText,"search includes text beyond the preview")
        app.recallSelected()
        try check(app.board.string(forType:.string) == longText,"recall restores the entire original")
        app.removeClip(app.visibleClips[0].id)
        await app.clipSearchTask?.value
        try check(app.visibleClips.isEmpty && (try ClipArchive(paths:paths).page(query:"this ending").total) == 0,
                  "deleted copies do not come back")
        app.clipQuery = ""
        app.clearRecent()
        try check(app.savedCount == 1 && app.visibleClips[0].pinned,"only explicitly cleared copies disappear")
        app.setPersistence(false)
        try check(!FileManager.default.fileExists(atPath:paths.clips.path),"stored history removed on opt-out")
        app.addNote("Mountain path\n\nReview launch.")
        app.data.tasks = [Todo("Task A"),Todo("Task B")]
        app.data.cards = [Card(front:"A",back:"B")]
        app.data.prompter = "A plain script"
        app.data.addColor("#abc")
        app.preset(1500)
        try await Task.sleep(for:.milliseconds(440))
        let reload = try paths.load()
        try check(reload.notes.first?.title == "Mountain path" && reload.tasks.count == 2 && reload.cards.count == 1
                  && reload.prompter == app.data.prompter && reload.palette.first == "#AABBCC","save and reopen full library")
        let test = try SpeedResult(Data(#"{"dl_throughput":250000000,"ul_throughput":20000000,"base_rtt":18.4}"#.utf8))
        try check(test.down == 250 && test.up == 20 && test.latency == 18.4,"speed result parser")
        app.stats.refresh()
        try check(app.stats.memory > 0 && app.stats.ram > 0 && app.stats.diskFree > 0 && app.stats.cpu != nil,"live CPU memory and disk")
        let word = "water"
        if let def = DCSCopyTextDefinition(nil,word as CFString,CFRange(location:0,length:word.count))?.takeRetainedValue() as String? {
            try check(!def.isEmpty,"system dictionary")
        } else { print("SKIP  No compatible dictionary installed") }
        try await media(app)
        try await bridge(app)
        try await chat(app,host:host)
        try await usage(app)
        print("PASS  \(count) checks in the isolated native app")
    }

    static func usage(_ app:Workspace) async throws {
        let fake = app.paths.base.appendingPathComponent("fixture-cli")
        let bytes = #"""
        #!/bin/sh
        [ "$1" = "app-server" ] && [ "$2" = "--listen" ] && [ "$3" = "stdio://" ] || exit 1
        IFS= read -r line
        case "$line" in *'"method":"initialize"'*) ;; *) exit 2 ;; esac
        echo '{"id":1,"result":{"userAgent":"Test"}}'
        IFS= read -r line
        case "$line" in *'"method":"initialized"'*) ;; *) exit 3 ;; esac
        IFS= read -r line
        case "$line" in *'"method":"hooks/list"'*)
          echo '{"id":2,"result":{"data":[{"hooks":[{"sourcePath":"/tmp/test.json","source":"user","eventName":"userPromptSubmit","enabled":true,"trustStatus":"trusted"},{"sourcePath":"/tmp/test.json","source":"user","eventName":"stop","enabled":true,"trustStatus":"trusted"},{"sourcePath":"/tmp/test.json","source":"user","eventName":"interrupt","enabled":true,"trustStatus":"untrusted"}]}]}}'
          exit 0 ;;
        esac
        case "$line" in *'"method":"account/rateLimits/read"'*) ;; *) exit 4 ;; esac
        echo '{"method":"event","params":{}}'
        echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":32,"windowDurationMins":300},"secondary":{"usedPercent":4,"windowDurationMins":10080}}}}'
        """#
        try StorePaths.write(Data(bytes.utf8),to:fake)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:fake.path)
        let limits = try await Task.detached { try CodexUsageClient.read(from:fake,timeout:3) }.value
        try check(limits.summary == "5h 32% · 7d 4%","one-shot limits using an offline CLI fixture")
        let report = try await Task.detached {
            try CodexUsageClient.checkHooks(from:fake,config:URL(fileURLWithPath:"/tmp/test.json"),timeout:3)
        }.value
        try check(report.enabled && !report.trusted,"one-shot hook trust check detects an untrusted event without changing it")
        app.usage.value = limits; app.usage.clear()
        try check(app.usage.value == nil,"usage cleared from memory")
    }

    static func media(_ app:Workspace) async throws {
        let paths = app.paths
        let message = "https://example.org/foxlet?check=1"
        let image = try Files.qr(message)
        let png = try Files.encode(image,format:.png,quality:1)
        let first = paths.output("QR",ext:"png")
        try StorePaths.write(png,to:first)
        try check(try Files.readQR(Files.thumbnail(first,maxPixels:1400)) == message,"QR image round trip")
        app.board.clearContents(); app.board.setData(png,forType:.png); app.checkClipboard()
        try check(app.history.items.first?.type == .image && app.history.items.first?.image == png,"PNG pasteboard capture")
        app.copyURLs([first]); app.board.clearContents(); app.board.writeObjects([first as NSURL]); app.checkClipboard()
        try check(app.history.items.first?.urls.first == first,"file URL pasteboard capture")
        app.setPersistence(true)
        app.activeClipType = .image
        try check(app.visibleClips.count == 1 && app.visibleClips[0].image == nil,"saved images use lightweight previews")
        app.recallSelected()
        try check(app.board.data(forType:.png) == png,"saved image restores original PNG bytes")
        app.activeClipType = .files
        app.recallSelected()
        let files = app.board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL]
        try check(files?.first?.standardizedFileURL == first.standardizedFileURL,"saved file references survive recall")
        app.activeClipType = nil
        app.copy("Skip this",sensitive:true)
        app.checkClipboard()
        try check(app.savedCount == 2 && (try ClipArchive(paths:paths).page().total) == 2,
                  "concealed copies stay out of disk history")
        app.setPersistence(false)
        let provider = NSItemProvider(object:first as NSURL)
        let transferable:URL? = await withCheckedContinuation { c in
            provider.loadItem(forTypeIdentifier:UTType.fileURL.identifier,options:nil) { item,_ in
                if let data = item as? Data { c.resume(returning:URL(dataRepresentation:data,relativeTo:nil)) }
                else { c.resume(returning:item as? URL) }
            }
        }
        try check(transferable?.standardizedFileURL == first.standardizedFileURL,"shelf drag payload round trip")
        app.addFiles([first])
        try check(app.page == .shelf && app.data.shelf.first?.url == first,"shelf navigation")
        var pictures = [first]
        for format in ImageFormat.allCases {
            let data = try Files.convert(first,format:format,width:512,quality:0.87,removeBackground:false)
            let url = paths.output("Copy",ext:format.ext)
            try StorePaths.write(data,to:url)
            let result = try Files.thumbnail(url,maxPixels:2048)
            try check(result.width == 512 && result.height == 512 && !data.isEmpty,"resize and reopen \(format.rawValue)")
            if format == .jpeg { pictures.append(url) }
        }
        try check(try Data(contentsOf:first) == png,"image source preserved")
        let pdf = try Files.merge(pictures)
        let pdfURL = paths.output("Combined",ext:"pdf")
        try StorePaths.write(pdf,to:pdfURL)
        try check(PDFDocument(data:pdf)?.pageCount == 2,"two-page PDF export")
        try check(try PDFDocument(data:Files.merge([pdfURL,first]))?.pageCount == 3,"mixed PDF and image merge")
        let textPDF = paths.output("Print",ext:"pdf")
        let line = NSAttributedString(string:"Foxlet Alpine Trail",attributes:[.font:NSFont.systemFont(ofSize:50),.foregroundColor:NSColor.black])
        let bounds = CGRect(x:0,y:0,width:900,height:200)
        var pdfBox = bounds
        guard let context = CGContext(textPDF as CFURL,mediaBox:&pdfBox,nil) else { throw ToolError("PDF text fixture") }
        context.beginPDFPage(nil)
        context.setFillColor(NSColor.white.cgColor); context.fill(bounds)
        context.textPosition = .init(x:55,y:80)
        CTLineDraw(CTLineCreateWithAttributedString(line),context)
        context.endPDFPage(); context.closePDF()
        try check(try Files.pdfText(textPDF).contains("Foxlet Alpine Trail"),"PDF embedded text extraction")
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:900,pixelsHigh:200,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let cg = NSGraphicsContext(bitmapImageRep:bitmap)!.cgContext
        cg.setFillColor(NSColor.white.cgColor); cg.fill(bounds)
        cg.textPosition = .init(x:50,y:80)
        CTLineDraw(CTLineCreateWithAttributedString(line),cg)
        let ocrData = bitmap.representation(using:.png,properties:[:])!
        let recognized = try await Task.detached { try Files.recognize(ocrData) }.value
        try check(recognized.localizedCaseInsensitiveContains("Alpine Trail"),"Vision OCR reads a generated image")

        let film = paths.output("Synthetic",ext:"mov")
        try await testMovie(film)
        for type in [VideoFormat.mp4,.mov,.gif] {
            let dest = paths.output("Movie export",ext:type.rawValue.lowercased())
            try await Files.video(film,to:dest,format:type,preset:AVAssetExportPresetHighestQuality,gifSeconds:1)
            if type == .gif {
                guard let src = CGImageSourceCreateWithURL(dest as CFURL,nil) else { throw ToolError("GIF readback failed") }
                try check(CGImageSourceGetCount(src) >= 8,"animated GIF frame readback")
            } else {
                let output = AVURLAsset(url:dest)
                let duration = try await output.load(.duration).seconds
                let tracks = try await output.loadTracks(withMediaType:.video)
                try check(duration >= 0.9 && !tracks.isEmpty,"\(type.rawValue) playback metadata")
            }
        }
        await app.capture.storeRecording(film,includeGIF:true)
        let captureList = app.data.captures.map(\.url)
        try check(captureList.first?.pathExtension == "gif" && captureList.contains(film) && !app.capture.renderingGIF,"recording saves a separate GIF and keeps the full video")
        app.media.reference(pictures,interval:1)
        try check(app.media.referenceCount == 1,"floating reference panel")
        app.media.closeAll()
        try check(app.media.referenceCount == 0,"close floating reference")
    }

    nonisolated static func testMovie(_ url:URL) async throws {
        let movie = try AVAssetWriter(outputURL:url,fileType:.mov)
        let settings:[String:Any] = [AVVideoWidthKey:320,AVVideoHeightKey:180,AVVideoCodecKey:AVVideoCodecType.h264]
        let input = AVAssetWriterInput(mediaType:.video,outputSettings:settings)
        let attrs:[String:Any] = [kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,kCVPixelBufferWidthKey as String:320,kCVPixelBufferHeightKey as String:180]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:input,sourcePixelBufferAttributes:attrs)
        guard movie.canAdd(input) else { throw ToolError("Movie input failed") }
        movie.add(input)
        guard movie.startWriting() else { throw movie.error ?? ToolError("Video start failed") }
        movie.startSession(atSourceTime:.zero)
        for i in 0..<12 {
            var attempts = 0
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for:.milliseconds(10)); attempts += 1
                if attempts > 500 { throw ToolError("Test video timed out") }
            }
            var buffer:CVPixelBuffer?
            guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil,pool,&buffer) == kCVReturnSuccess, let b = buffer else { throw ToolError("Video buffer") }
            CVPixelBufferLockBaseAddress(b,[])
            if let bytes = CVPixelBufferGetBaseAddress(b) {
                let row = CVPixelBufferGetBytesPerRow(b)
                for y in 0..<180 {
                    let p = bytes.advanced(by:row*y).assumingMemoryBound(to:UInt32.self)
                    for x in 0..<320 { p[x] = abs(x-i*24)<23 ? 0xFFFF9944 : 0xFF202833 }
                }
            }
            CVPixelBufferUnlockBaseAddress(b,[])
            guard adaptor.append(b,withPresentationTime:CMTime(value:Int64(i),timescale:12)) else { throw ToolError("Video frame") }
        }
        movie.endSession(atSourceTime:CMTime(value:1,timescale:1))
        input.markAsFinished()
        await movie.finishWriting()
        guard movie.status == .completed else { throw movie.error ?? ToolError("Movie encoding failed") }
    }

    static func bridge(_ app:Workspace) async throws {
        let hub = app.agents
        hub.connect()
        guard let path = hub.socketPath,hub.connected else { throw ToolError("Bridge startup \(hub.issue ?? "")") }
        defer { hub.disconnect(disable:true) }
        let helper = hub.binary
        func process(_ args:[String],input:String = "") throws -> (Process,Pipe,Pipe) {
            let proc = Process(), data = Pipe(), errors = Pipe(), feed = Pipe()
            proc.executableURL = URL(fileURLWithPath:helper)
            proc.arguments = args
            proc.environment = ["FOXLET_TEST_SOCKET":path]
            proc.standardOutput = data
            proc.standardError = errors
            proc.standardInput = feed
            try proc.run()
            if !input.isEmpty { feed.fileHandleForWriting.write(Data(input.utf8)) }
            try feed.fileHandleForWriting.close()
            return (proc,data,errors)
        }
        func end(_ run:(Process,Pipe,Pipe)) async throws -> String {
            for _ in 0..<150 {
                if !run.0.isRunning { break }
                try await Task.sleep(for:.milliseconds(20))
            }
            if run.0.isRunning { run.0.terminate(); throw ToolError("Helper timeout") }
            guard run.0.terminationStatus == 0 else {
                throw ToolError(String(decoding:run.2.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self))
            }
            return String(decoding:run.1.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self).trimmed
        }
        func answer(_ reply:BridgeReply) async throws {
            for _ in 0..<120 {
                if let event = hub.pending.first { hub.resolve(event.id,reply); return }
                try await Task.sleep(for:.milliseconds(20))
            }
            throw ToolError("Missing test request")
        }
        _ = try await end(process(["status","Synthetic","Running tests"]))
        try check(hub.events.first?.summary == "Running tests","bundled CLI to panel socket")
        let question = try process(["ask","Synthetic","Test question"])
        try await answer(BridgeReply(.reply,text:"Blue"))
        let response = try await end(question)
        try check(response == "Blue","question and inline reply")
        let raw = #"{"hook_event_name":"PermissionRequest","session_id":"fixture","tool_name":"Bash","cwd":"/tmp/test","tool_input":{"command":"echo simulated"}}"#
        for provider in ["codex","claude"] {
            let noFlags = try await end(process(["hook",provider],input:raw))
            try check(noFlags.isEmpty && hub.pending.isEmpty,"status-only helper ignores approvals for \(provider)")
            for decision in [BridgeReply.Decision.deferToHost,.deny,.allow] {
                let job = try process(["hook",provider,"--approval"],input:raw)
                try await answer(BridgeReply(decision))
                let decisionText = try await end(job)
                try check(decision == .deferToHost ? decisionText.isEmpty : decisionText.contains("\"\(decision.rawValue)\""),"synthetic \(provider) \(decision.rawValue) JSON")
            }
        }
        let expired = try process(["ask","Synthetic","Expire me"])
        for _ in 0..<100 {
            if !hub.pending.isEmpty { break }
            try await Task.sleep(for:.milliseconds(20))
        }
        try check(hub.pending.count == 1,"pending request registered")
        hub.tick(Date().addingTimeInterval(48))
        do { _ = try await end(expired); throw ToolError("Unexpected response from expired question") }
        catch {
            try check(error.localizedDescription.contains("expired") && hub.pending.isEmpty,"expiry returns control to host")
        }
        for client in ["codex","claude","cursor","antigravity"] {
            let json = hub.configuration(client,permissions:false)
            try check(try JSONSerialization.jsonObject(with:Data(json.utf8)) is [String:Any] && !json.contains("PermissionRequest") && !json.contains("--follow-up"),"status-only defaults for \(client)")
            let provider = AgentProvider(rawValue:client)!
            let location = hub.store.configurationURL(provider)
            try StorePaths.privateDirectory(location.deletingLastPathComponent())
            let roster = try hub.store.set(provider,enabled:true)
            try check(hub.store.installed(roster.clients.last!),"verified generated \(client) configuration")
            var payload = ["hook_event_name":provider.events[0],"session_id":"fixture","cwd":"/tmp/Example","prompt":"sensitive"]
            if provider == .antigravity {
                payload = ["hookEventName":"PreInvocation","conversationId":"fixture","cwd":"/tmp/Example","lastUserInput":"sensitive"]
            } else if provider == .cursor {
                payload = ["hook_event_name":"beforeSubmitPrompt","conversation_id":"fixture","cwd":"/tmp/Example","prompt":"sensitive"]
            }
            let start = String(decoding:try JSONSerialization.data(withJSONObject:payload),as:UTF8.self)
            let output1 = try await end(process(["hook",client],input:start))
            let first = hub.events.first
            try check(output1.isEmpty && first?.client == provider.name && first?.phase == .running && first?.project == "Example" &&
                      first?.details == "" && first?.summary == "Working" && !hub.pending.contains(where:{ $0.client == provider.name }),
                      "status reaches the panel without prompt text for \(client)")
            let stop = start.replacingOccurrences(of:provider.events[0],with:provider.events[1])
            let output2 = try await end(process(["hook",client],input:stop))
            try check(output2.isEmpty && hub.events.first?.key == first?.key && hub.events.first?.phase == .completed,
                      "finish replaces the active \(client) event")
            _ = try hub.store.set(provider,enabled:false)
            try check(!FileManager.default.fileExists(atPath:location.path),"reversible \(client) setup")
            let extra = hub.configuration(client,permissions:false,toolUpdates:true)
            try check(extra.contains("ToolUse") && !json.contains("ToolUse"),"optional tool updates for \(client)")
            let optIn = hub.configuration(client,permissions:true,followUp:true)
            if client == "antigravity" {
                try check(optIn.contains("foxlet-status") && optIn == json,"Antigravity uses a named status hook")
                continue
            }
            try check(optIn.contains("--follow-up") && optIn.contains("--approval") == (client != "cursor"),"opt-in configuration for \(client)")
            let raw = #"{"hook_event_name":"Stop","session_id":"fixture","stop_hook_active":false,"last_assistant_message":"All done.","status":"completed","loop_count":0}"#
            let job = try process(["hook",client,"--follow-up"],input:raw)
            try await answer(BridgeReply(.reply,text:"Check the format."))
            let output = try await end(job)
            try check(output.contains("Check the format.") && output.contains(client == "cursor" ? "followup_message" : "reason"),"one explicit follow-up for \(client)")
            try check(hub.events.allSatisfy{ $0.details.isEmpty },"no retained reply or assistant message for \(client)")
        }
        hub.events.removeAll()
        hub.roster.hermes = [HermesProfile(id:"default"),HermesProfile(id:"other")]
        hub.updateHermes(["default":HermesActivity(count:0),"other":HermesActivity(count:0)])
        try check(hub.live.count == 2 && hub.events.isEmpty && hub.runningCount == 0,"idle Hermes profiles do not create sessions")
        hub.updateHermes(["default":HermesActivity(count:2),"other":HermesActivity(count:1,waiting:1)])
        try check(hub.runningCount == 2 && hub.waitingCount == 1 && hub.pending.isEmpty && hub.activeHermes?.id == "other",
                  "Hermes activity and waiting counts are separate from approval requests")
        try check(app.compactBadges.left == .review || app.compactBadges.right == .review,"Hermes raises the compact review badge")
        for i in 0..<45 {
            hub.receive(AgentEvent(client:"Terminal",session:"fixture-\(i)",project:"Fixture",phase:.stopped,summary:"Ended"),reply:{ _ in })
        }
        try check(hub.events.count == 42,"active profiles survive a burst of completed sessions")
        hub.clearActivity()
        try check(hub.events.count == 2 && hub.runningCount == 2 && hub.waitingCount == 1,"clearing history preserves active profiles")
        hub.updateHermes(["default":HermesActivity(count:0)])
        try check(hub.events.count == 1 && hub.events.first?.summary == "Idle" && hub.live.count == 1,"Hermes handles idle and offline separately")
        hub.disconnect(disable:true)
        try check(hub.live.isEmpty && hub.roster.count == 0 && hub.events.isEmpty,"disconnect forgets activity")
    }
}
#endif
