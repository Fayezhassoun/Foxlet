import AppKit
import SwiftUI
import FoxletCore
import PDFKit
import Vision
import CoreImage.CIFilterBuiltins
@preconcurrency import AVFoundation
import UniformTypeIdentifiers
import QuickLookThumbnailing

enum ImageFormat:String,CaseIterable,Sendable {
    case png = "PNG", jpeg = "JPEG", heic = "HEIC", tiff = "TIFF"
    var type:UTType {
        switch self { case .png:.png; case .jpeg:.jpeg; case .heic:.heic; case .tiff:.tiff }
    }
    var ext:String { self == .jpeg ? "jpg" : rawValue.lowercased() }
}
enum VideoFormat:String,CaseIterable,Sendable { case mp4 = "MP4", mov = "MOV", gif = "GIF" }

enum Files {
    static func type(_ url:URL) -> UTType? {
        UTType(filenameExtension:url.pathExtension)
    }
    static func matches(_ url:URL,types:[UTType]) -> Bool {
        guard let t = type(url) else { return false }
        return types.contains(where:{ t.conforms(to:$0) })
    }
    static func size(_ url:URL) -> String {
        if let n = try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize {
            return ByteCountFormatter.string(fromByteCount:Int64(n),countStyle:.file)
        }
        return ""
    }
    static func thumbnail(_ url:URL, maxPixels:Int = 1024) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL,nil) else { throw ToolError("Image unavailable. Check that the original file still exists.") }
        let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                    kCGImageSourceCreateThumbnailWithTransform:true,
                                    kCGImageSourceShouldCacheImmediately:true,
                                    kCGImageSourceThumbnailMaxPixelSize:maxPixels]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary) else { throw ToolError("This image could not be decoded.") }
        return image
    }
    static func encode(_ image:CGImage,format:ImageFormat,quality:Double) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data,format.type.identifier as CFString,1,nil) else {
            throw ToolError("This format is unavailable.")
        }
        CGImageDestinationAddImage(destination,image,[kCGImageDestinationLossyCompressionQuality:quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw ToolError("The image could not be encoded.") }
        return data as Data
    }
    static func convert(_ url:URL,format:ImageFormat,width:Int,quality:Double,removeBackground:Bool) throws -> Data {
        let image = try thumbnail(url,maxPixels:width > 0 ? width : 16384)
        if removeBackground {
            let handler = VNImageRequestHandler(cgImage:image)
            let request = VNGenerateForegroundInstanceMaskRequest()
            try handler.perform([request])
            guard let observation = request.results?.first, !observation.allInstances.isEmpty else { throw ToolError("No foreground subject detected.") }
            let pixels = try observation.generateMaskedImage(ofInstances:observation.allInstances,from:handler,croppedToInstancesExtent:false)
            let result = CIImage(cvPixelBuffer:pixels)
            guard let cut = CIContext().createCGImage(result,from:result.extent) else { throw ToolError("Could not separate the foreground.") }
            return try encode(cut,format:.png,quality:1)
        }
        return try encode(image,format:format,quality:quality)
    }
    static func merge(_ files:[URL]) throws -> Data {
        let output = PDFDocument()
        for url in files {
            if matches(url,types:[.pdf]) {
                guard let file = PDFDocument(url:url), !file.isLocked else { throw ToolError("Cannot read \(url.lastPathComponent). Check for a password.") }
                guard file.allowsCopying else { throw ToolError("This PDF does not allow copying.") }
                for n in 0..<file.pageCount {
                    guard let page = file.page(at:n) else { throw ToolError("A page could not be read.") }
                    output.insert(page,at:output.pageCount)
                }
            } else {
                let image = try thumbnail(url,maxPixels:6144)
                let ns = NSImage(cgImage:image,size:CGSize(width:image.width,height:image.height))
                guard let page = PDFPage(image:ns) else { throw ToolError("Cannot convert \(url.lastPathComponent).") }
                output.insert(page,at:output.pageCount)
            }
        }
        guard output.pageCount > 0, let data = output.dataRepresentation() else { throw ToolError("Add at least one PDF or image.") }
        return data
    }
    static func pdfText(_ file:URL) throws -> String {
        guard let doc = PDFDocument(url:file), !doc.isLocked, doc.allowsCopying, let text = doc.string, !text.trimmed.isEmpty else {
            throw ToolError("No copyable text found in this PDF.")
        }
        return text
    }
    static func qr(_ text:String) throws -> CGImage {
        guard !text.trimmed.isEmpty, text.utf8.count <= 2000 else { throw ToolError("Use 1 to 2,000 bytes of text.") }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8); filter.correctionLevel = "M"
        guard let output = filter.outputImage else { throw ToolError("QR code could not be generated.") }
        let extent = output.extent.insetBy(dx:-4,dy:-4)
        let white = CIImage(color:.white).cropped(to:extent)
        let scale = max(4,(1024/extent.width).rounded(.down))
        let image = output.composited(over:white).transformed(by:CGAffineTransform(scaleX:scale,y:scale))
        guard let cg = CIContext().createCGImage(image,from:image.extent) else { throw ToolError("Unable to render a QR code.") }
        return cg
    }
    static func readQR(_ image:CGImage) throws -> String {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage:image).perform([request])
        guard let payload = request.results?.compactMap(\.payloadStringValue).first else { throw ToolError("No readable QR code found.") }
        return payload
    }
    static func recognize(_ data:Data) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(data:data).perform([request])
        let lines = request.results?.compactMap { $0.topCandidates(1).first?.string } ?? []
        guard !lines.isEmpty else { throw ToolError("No text detected.") }
        return lines.joined(separator:"\n")
    }
    static func video(_ from:URL, to:URL, format:VideoFormat, preset:String, gifSeconds:Double = 8) async throws {
        let asset = AVURLAsset(url:from)
        guard try await !asset.loadTracks(withMediaType:.video).isEmpty else { throw ToolError("No video track found.") }
        if format == .gif {
            let duration = min(max(1,gifSeconds),try await asset.load(.duration).seconds)
            guard duration.isFinite, duration > 0 else { throw ToolError("Invalid movie duration.") }
            let generator = AVAssetImageGenerator(asset:asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = .init(width:640,height:640)
            generator.requestedTimeToleranceBefore = CMTime(seconds:0.04,preferredTimescale:600)
            generator.requestedTimeToleranceAfter = CMTime(seconds:0.04,preferredTimescale:600)
            let frames = max(1,Int(duration*10))
            guard let dest = CGImageDestinationCreateWithURL(to as CFURL,UTType.gif.identifier as CFString,frames,nil) else { throw ToolError("Could not create GIF.") }
            CGImageDestinationSetProperties(dest,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
            for i in 0..<frames {
                try Task.checkCancellation()
                let frame = try await generator.image(at:CMTime(seconds:Double(i)/10,preferredTimescale:600)).image
                CGImageDestinationAddImage(dest,frame,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:0.1]] as CFDictionary)
            }
            guard CGImageDestinationFinalize(dest) else { throw ToolError("GIF export failed.") }
        } else {
            guard let session = AVAssetExportSession(asset:asset,presetName:preset) else { throw ToolError("Video format unsupported. Try another export size.") }
            let type:AVFileType = format == .mov ? .mov : .mp4
            guard session.supportedFileTypes.contains(type) else { throw ToolError("Try another file type or size.") }
            session.shouldOptimizeForNetworkUse = true
            try await session.export(to:to,as:type)
        }
    }
}

@MainActor @Observable
final class MediaDeck {
    @ObservationIgnored weak var owner:Workspace?
    @ObservationIgnored private var panels:[NSPanel] = []
    @ObservationIgnored private var conversion:Task<Void,Never>?
    @ObservationIgnored private var jobID:UUID?
    var issue:String?
    var lastExport:URL?
    var lastOperation:String?
    var results:String?
    var referenceCount = 0

    func candidates(_ types:[UTType]) -> [URL] {
        let urls = owner?.data.shelf.map(\.url) ?? []
        return urls.filter { Files.matches($0,types:types) }
    }
    func convert(_ title:String,ext:String,work:@escaping @Sendable (URL) async throws -> Void) {
        guard let app = owner, app.busy == nil else { return }
        let url = app.paths.output(title,ext:ext)
        issue = nil; app.busy = title; lastExport = nil; lastOperation = title
        let identifier = UUID()
        jobID = identifier
        conversion = Task { @MainActor in
            defer { if jobID == identifier { app.busy = nil; conversion = nil; jobID = nil } }
            do {
                let worker = Task.detached(priority:.userInitiated) { try await work(url) }
                try await withTaskCancellationHandler(operation:{ try await worker.value },onCancel:{ worker.cancel() })
                try Task.checkCancellation()
                guard jobID == identifier else { return }
                lastExport = url
                app.addFiles([url],show:false)
                app.notify("Exported to shelf","tray.and.arrow.down.fill")
            } catch {
                if FileManager.default.fileExists(atPath:url.path) { try? FileManager.default.removeItem(at:url) }
                if !Task.isCancelled { issue = error.localizedDescription; app.fail(error) }
            }
        }
    }
    func cancel() { conversion?.cancel() }
    func extract(_ title:String,work:@escaping @Sendable () throws -> String, onSuccess:((String)->Void)? = nil) {
        guard let app = owner, app.busy == nil else { return }
        issue = nil; app.busy = title; results = nil; lastOperation = title
        Task { @MainActor in
            defer { app.busy = nil }
            do {
                let text = try await Task.detached(priority:.userInitiated) { try work() }.value
                results = text
                if let onSuccess { onSuccess(text) }
                else { app.copy(text,message:"Text copied") }
            } catch { issue = error.localizedDescription; app.fail(error) }
        }
    }
    func ocr(_ data:Data) { extract("Read text") { try Files.recognize(data) } }
    func reference(_ urls:[URL],interval:Double = 0) {
        guard let first = urls.first, let screen = owner?.host?.display else { return }
        let frame = screen.visibleFrame
        let region = CGRect(x:frame.maxX-385-CGFloat(panels.count%4)*28,y:frame.midY-170-CGFloat(panels.count%4)*28,width:350,height:370)
        let p = NSPanel(contentRect:region,styleMask:[.titled,.resizable,.closable,.nonactivatingPanel],backing:.buffered,defer:false)
        p.title = first.lastPathComponent
        p.isReleasedWhenClosed = false; p.isFloatingPanel = true; p.level = .floating; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        p.minSize = .init(width:200,height:200)
        p.backgroundColor = .black
        let reference = ReferenceWindow(files:urls,seconds:interval)
        let host = NSHostingView(rootView:reference)
        host.sizingOptions = []
        p.contentView = host
        panels.append(p); referenceCount = panels.count
        NotificationCenter.default.addObserver(self,selector:#selector(closing(_:)),name:NSWindow.willCloseNotification,object:p)
        p.orderFrontRegardless()
    }
    @objc private func closing(_ n:Notification) {
        guard let p = n.object as? NSPanel else { return }
        NotificationCenter.default.removeObserver(self,name:NSWindow.willCloseNotification,object:p)
        panels.removeAll { $0 === p }; referenceCount = panels.count
    }
    func closeAll() { for panel in panels { panel.close() } }
}

struct ReferenceWindow:View {
    let files:[URL]
    let seconds:Double
    @State private var index = 0
    @State private var running = true
    @State private var until = Date()
    @State private var image:NSImage?
    @State private var fit = true
    @State private var remaining = 0
    var body:some View {
        VStack(spacing:5) {
            GeometryReader { geo in
                if let image {
                    Image(nsImage:image).resizable().aspectRatio(contentMode:fit ? .fit : .fill)
                        .frame(width:geo.size.width,height:geo.size.height).clipped()
                } else { Text("Image unavailable").frame(maxWidth:.infinity,maxHeight:.infinity) }
            }
            HStack(spacing:5) {
                if files.count > 1 {
                    IconButton("chevron.left","Previous",size:23) { move(-1) }
                    Text("\(index+1) / \(files.count)").font(.ui(12))
                    IconButton("chevron.right","Next",size:23) { move(1) }
                }
                if seconds > 0 {
                    Text(Countdown.clock(remaining)).font(.code(12))
                    IconButton(running ? "pause.fill" : "play.fill","Pause or resume",size:22) {
                        if !running { until = Date().addingTimeInterval(Double(remaining)) }
                        running.toggle()
                    }
                }
                Spacer()
                IconButton(fit ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left","Fit or fill",size:23) { fit.toggle() }
            }.padding(.horizontal,7).padding(.bottom,5)
        }.preferredColorScheme(.dark)
            .task(id:index) {
                let url = files[index]
                let cg = await Task.detached { try? Files.thumbnail(url,maxPixels:3000) }.value
                if !Task.isCancelled { image = cg.map { NSImage(cgImage:$0,size:.zero) } }
            }.task {
                guard seconds > 0 else { return }
                until = Date().addingTimeInterval(seconds)
                while !Task.isCancelled {
                    if running {
                        remaining = max(0,Int(ceil(until.timeIntervalSinceNow)))
                        if remaining == 0 { move(1) }
                    }
                    try? await Task.sleep(for:.milliseconds(200))
                }
            }
    }
    func move(_ step:Int) { index = (index+step+files.count)%files.count; until = Date().addingTimeInterval(seconds) }
}
