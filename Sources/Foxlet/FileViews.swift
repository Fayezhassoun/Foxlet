import SwiftUI
import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers
import AVFoundation
import FoxletCore

struct FileThumbnail:View {
    let url:URL
    var dimension:CGFloat = 96
    @State private var thumbnail:NSImage?
    var body:some View {
        Group {
            if let thumbnail { Image(nsImage:thumbnail).resizable().scaledToFit() }
            else { Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().scaledToFit() }
        }
        .task(id:url) {
            let req = QLThumbnailGenerator.Request(fileAt:url,size:.init(width:dimension,height:dimension),scale:2,representationTypes:.all)
            let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for:req)
            if !Task.isCancelled { thumbnail = result?.nsImage }
        }
    }
}

struct FilesPage:View {
    @Environment(Workspace.self) var app
    let captures:Bool
    @State private var query = ""
    @State private var removed:[FileRef] = []
    @State private var confirm = false
    var source:[FileRef] { captures ? app.data.captures : app.data.shelf }
    var files:[FileRef] { source.filter { query.isEmpty || $0.url.lastPathComponent.localizedCaseInsensitiveContains(query) } }
    var body:some View {
        VStack(spacing:10) {
            HStack(spacing:7) {
                SearchBox(prompt:captures ? "Find a capture" : "Find a file or folder",query:$query)
                if captures {
                    ActionButton("Screenshot","camera.viewfinder",tint:app.accent) { app.openTool(.screenshot,immediate:true) }
                    ActionButton("Record","record.circle") { app.openTool(.record) }
                    ActionButton("Memo","waveform") { app.openTool(.memo) }
                    IconButton("folder","Open Captures folder") { app.open(app.paths.captures) }
                } else {
                    ChipMenu(title:"Use files",icon:"wand.and.stars") {
                        ForEach([Tool.image,.video,.pdf,.qr,.reference],id:\.self) { t in
                            Button(t.rawValue,systemImage:t.symbol) { app.openTool(t) }
                        }
                    }
                    ActionButton("Add files","plus",tint:app.accent) { app.chooseFiles() }
                    IconButton("doc.on.doc","Copy all files") { app.copyURLs(files.map(\.url)) }.disabled(files.isEmpty)
                }
                IconButton("trash","Clear list only") { confirm = true }.disabled(source.isEmpty)
            }
            if confirm {
                Surface {
                    VStack(spacing:5) {
                        PromptView("tray","Clear this list?","All files stay in their original locations.",tint:app.accent)
                        HStack {
                            ActionButton("Cancel") { confirm = false }
                            ActionButton("Clear list",tint:app.accent) { removed = source; set([]); confirm = false }
                        }
                    }
                }
            } else if files.isEmpty {
                Surface(6,tint:captures ? .sky : .lilac) {
                    if !query.isEmpty {
                        PromptView("magnifyingglass","No matches","Try searching by filename or extension.")
                    } else if captures {
                        PromptView("photo.on.rectangle","Your captures","Screenshots, recordings and voice memos made with Foxlet appear here.",tint:.sky,button:"Capture options") {
                            app.openTool(.screenshot)
                        }
                    } else {
                        PromptView("tray.and.arrow.down","Drop files or folders here","You can also drop them on the closed fox. Drag items out whenever you need them.",tint:app.accent,button:"Choose files") { app.chooseFiles() }
                    }
                }.overlay(RoundedRectangle(cornerRadius:17).strokeBorder(.white.opacity(0.10),style:StrokeStyle(lineWidth:1,dash:[5,5])))
            } else {
                ScrollView {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:5),spacing:8) {
                        ForEach(files) { file in
                            FileTile(file:file,capture:captures,remove:{ removed = [file]; set(source.filter { $0.id != file.id }) },
                                     move:{ direction in
                                guard let i = source.firstIndex(of:file),source.indices.contains(i+direction) else { return }
                                var list = source; list.swapAt(i,i+direction); set(list)
                            })
                        }
                    }
                }
            }
            HStack {
                Text("\(source.count) \(source.count == 1 ? "item" : "items")  ·  Drag out to share. Removing an item keeps the original.")
                    .font(.ui(11.5)).foregroundStyle(Color.subtle).lineLimit(1)
                Spacer()
                if !removed.isEmpty {
                    ActionButton("Undo removal","arrow.uturn.backward",small:true) {
                        let existing = Set(source.map(\.url))
                        set(source+removed.filter { !existing.contains($0.url) }); removed = []
                    }
                } else {
                    Text("Right-click for actions").font(.ui(11.5)).foregroundStyle(Color.faint)
                }
            }.frame(height:25).padding(.horizontal,5)
        }
    }
    func set(_ list:[FileRef]) {
        if captures { app.data.captures = list } else { app.data.shelf = list }
    }
}

struct FileTile:View {
    @Environment(Workspace.self) var app
    var file:FileRef
    var capture:Bool
    var remove:()->Void
    var move:(Int)->Void
    @State private var hover = false
    var url:URL { file.url }
    var body:some View {
        let exists = FileManager.default.fileExists(atPath:url.path)
        VStack(spacing:5) {
            if exists { FileThumbnail(url:url).frame(width:80,height:55) }
            else { Image(systemName:"exclamationmark.triangle").font(.ui(22)).foregroundStyle(Color.honey).frame(height:55) }
            Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).font(.ui(11.5,.medium)).frame(maxWidth:.infinity)
                .foregroundStyle(exists ? Color.white : .honey)
        }.padding(9).frame(height:100)
            .background(.white.opacity(hover ? 0.12 : 0.067),in:RoundedRectangle(cornerRadius:13))
            .lineBorder(radius:13).contentShape(Rectangle())
            .onTapGesture(count:2) { if exists { app.open(url) } }
            .onDrag { NSItemProvider(object:url as NSURL) }
            .overlay(alignment:.topTrailing) {
                if hover { IconButton("xmark","Remove from list",color:.white,size:21,fill:.black.opacity(0.65),action:remove).padding(5) }
            }
            .overlay(alignment:.topLeading) {
                if hover && exists { IconButton("doc.on.doc","Copy file",color:.white,size:21,fill:.black.opacity(0.65)) { app.copyURLs([url]) }.padding(5) }
            }
            .onHover { hover = $0 }
            .help(exists ? url.path : "Original missing · \(url.path)")
            .contextMenu {
                Group {
                    Button("Open",systemImage:"arrow.up.forward.app") { app.open(url) }
                    Button("Show in Finder",systemImage:"folder") { app.reveal(url) }
                    Button("Copy file",systemImage:"doc.on.doc") { app.copyURLs([url]) }
                    Button("Copy path",systemImage:"link") { app.copy(url.path) }
                    if capture { Button("Add to shelf",systemImage:"tray") { app.addFiles([url]) } }
                    if Files.matches(url,types:[.image]) {
                        Button("Copy image") {
                            do { app.copyImage(try Files.encode(Files.thumbnail(url,maxPixels:16384),format:.png,quality:1)) }
                            catch { app.fail(error) }
                        }
                        Button("Copy text from image") {
                            app.media.extract("Image text") { [url] in try Files.recognize(Data(contentsOf:url)) }
                        }
                        Button("Pin as reference") { app.media.reference([url]) }
                        Button("Edit a copy") { app.addFiles([url],show:false); app.openTool(.image) }
                    }
                    if Files.matches(url,types:[.movie]) { Button("Convert video") { app.addFiles([url],show:false); app.openTool(.video) } }
                    if Files.matches(url,types:[.pdf]) { Button("Copy PDF text") { app.media.extract("PDF text") { [url] in try Files.pdfText(url) } } }
                }.disabled(!exists)
                if !capture {
                    Divider()
                    Button("Move earlier") { move(-1) }
                    Button("Move later") { move(1) }
                }
                Divider()
                Button("Remove from list",role:.destructive,action:remove)
            }
    }
}

struct MediaToolView: View {
    @Environment(Workspace.self) var app
    var tool:Tool
    @State private var selected:URL?
    @State private var format = ImageFormat.jpeg
    @State private var quality = 0.82
    @State private var limit = 1920
    @State private var cut = false
    @State private var video = VideoFormat.mp4
    @State private var resolution = 720
    @State private var seconds = 5.0
    @State private var interval = 0
    @State private var combine:[URL] = []
    var types:[UTType] {
        switch tool { case .video:[.movie]; case .pdf:[.pdf,.image]; default:[.image] }
    }
    var list:[URL] { app.media.candidates(types) }
    var active:URL? { if let selected,list.contains(selected) { return selected }; return list.first }
    var placeholder:String {
        switch tool {
        case .image: "Resize images, change format or isolate a subject."
        case .video: "Export MP4, MOV or a short looping GIF."
        case .pdf: "Merge documents and images or copy text from a PDF."
        default: "Keep images above other windows or run a timed slideshow."
        }
    }
    func choose() {
        app.chooseFiles(types,directories:false) { files in
            app.addFiles(files,show:false); selected = files.first
            if tool == .pdf { combine.append(contentsOf:files.filter { !combine.contains($0) }) }
        }
    }
    var body: some View {
        HStack(spacing:10) {
            Surface(11) {
                VStack(spacing:8) {
                    HStack {
                        SectionLabel("From shelf","tray",color:.lilac)
                        Spacer()
                        IconButton("plus","Add files",color:.white,size:24,fill:.white.opacity(0.08),action:choose)
                    }
                    if list.isEmpty {
                        VStack(spacing:8) {
                            Image(systemName:tool.symbol).font(.ui(25)).foregroundStyle(Color.lilac)
                            Text("No matching files").foregroundStyle(Color.subtle)
                            ActionButton("Browse…",small:true,action:choose)
                        }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing:4) {
                                ForEach(list,id:\.self) { url in
                                    Button { selected = url } label: {
                                        HStack(spacing:8) {
                                            FileThumbnail(url:url).frame(width:35,height:33)
                                            VStack(alignment:.leading,spacing:4) {
                                                Text(url.lastPathComponent).font(.ui(12)).lineLimit(1).truncationMode(.middle)
                                                Text(Files.size(url)).font(.ui(10.5)).foregroundStyle(Color.subtle)
                                            }
                                            Spacer()
                                        }.padding(6).rowWash(url == active,app.accent)
                                    }.buttonStyle(HoverButton())
                                }
                            }
                        }
                    }
                }
            }.frame(width:224)
            Surface(14,tint:tool.color) {
                if let url = active {
                    VStack(alignment:.leading,spacing:11) {
                        HStack {
                            SectionLabel(tool == .pdf ? "Merge order" : url.lastPathComponent,tool.symbol,color:tool.color)
                            Spacer()
                            if tool == .pdf { ActionButton("Add selected","plus",small:true) { combine.append(url) }.disabled(combine.contains(url)) }
                        }
                        if tool == .image { imageControls(url) }
                        if tool == .video { videoControls(url) }
                        if tool == .pdf { pdfControls(url) }
                        if tool == .reference { referenceControls(url) }
                        if let busy = app.busy {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text(busy + "…").lineLimit(1)
                                Spacer()
                                if tool == .video || tool == .image { ActionButton("Cancel",small:true) { app.media.cancel() } }
                            }
                        } else if let problem = app.media.issue {
                            Text(problem).foregroundStyle(Color.rose).lineLimit(2).font(.ui(11.5)).help(problem)
                        } else if let output = app.media.lastExport, tool != .reference {
                            HStack {
                                Text("Saved to shelf  ·  \(Files.size(output))").font(.ui(12)).foregroundStyle(Color.minty)
                                Spacer()
                                ActionButton("Show in Finder","folder",small:true) { app.reveal(output) }
                            }
                        }
                    }
                } else {
                    PromptView(tool.symbol,tool.rawValue,placeholder,tint:tool.color,button:"Choose files",action:choose)
                }
            }
        }
        .onAppear { app.media.issue = nil; app.media.lastExport = nil; combine = list; selected = list.first }
    }
    @ViewBuilder func imageControls(_ url:URL) -> some View {
        HStack(spacing:6) {
            ForEach(ImageFormat.allCases,id:\.self) { f in
                FilterChip(f.rawValue,selected:(cut ? .png : format) == f,tint:.lilac) { format = f; cut = false }
            }
        }
        HStack {
            Text("Longest side").foregroundStyle(Color.subtle)
            Spacer()
            ChipMenu(title:limit == 0 ? "Original size" : "\(limit) px") {
                ForEach([0,512,1024,1280,1920,2560,4096],id:\.self) { n in Button(n == 0 ? "Original size" : "\(n) px") { limit = n } }
            }
        }
        if !cut && (format == .heic || format == .jpeg) {
            HStack { Text("Quality"); Slider(value:$quality,in:0.1...1); Text("\(Int(quality*100))%").monospacedDigit() }
        }
        Toggle("Remove background and export PNG",isOn:$cut).toggleStyle(.switch).controlSize(.small)
        Spacer(minLength:0)
        ActionButton("Export a copy","arrow.down.doc",tint:app.accent) {
            let type = cut ? ImageFormat.png : format, width = limit, q = quality, remove = cut
            app.media.convert("Image",ext:type.ext) { dest in
                try StorePaths.write(Files.convert(url,format:type,width:width,quality:q,removeBackground:remove),to:dest)
            }
        }.disabled(app.busy != nil)
    }
    @ViewBuilder func videoControls(_ url:URL) -> some View {
        HStack {
            ForEach(VideoFormat.allCases,id:\.self) { f in
                FilterChip(f.rawValue,selected:video == f,tint:.lilac) { video = f }
            }
        }
        if video == .gif {
            HStack { Text("First \(Int(seconds)) seconds"); Slider(value:$seconds,in:1...15,step:1) }
            Text("Loops at 10 fps, up to 640 px. GIFs have no audio.").font(.ui(12)).foregroundStyle(Color.subtle)
        } else {
            HStack {
                ForEach([480,720,1080,0],id:\.self) { n in
                    FilterChip(n == 0 ? "Highest" : "\(n)p",selected:resolution == n,tint:app.accent) { resolution = n }
                }
            }
            Text("Choose a smaller resolution to reduce file size.").font(.ui(12)).foregroundStyle(Color.subtle)
        }
        Spacer(minLength:0)
        ActionButton("Export \(video.rawValue)","film",tint:app.accent) {
            let preset = [480:AVAssetExportPreset640x480,720:AVAssetExportPreset1280x720,1080:AVAssetExportPreset1920x1080][resolution] ?? AVAssetExportPresetHighestQuality
            let type = video, duration = seconds
            app.media.convert("Video",ext:type.rawValue.lowercased()) { dest in
                try await Files.video(url,to:dest,format:type,preset:preset,gifSeconds:duration)
            }
        }.disabled(app.busy != nil)
    }
    @ViewBuilder func pdfControls(_ url:URL) -> some View {
        ScrollView {
            VStack(spacing:4) {
                ForEach(Array(combine.enumerated()),id:\.element) { index,item in
                    HStack(spacing:5) {
                        Text("\(index+1)").foregroundStyle(Color.subtle).frame(width:22)
                        Text(item.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        IconButton("arrow.up","Move earlier",size:23) { if index > 0 { combine.swapAt(index,index-1) } }.disabled(index == 0)
                        IconButton("arrow.down","Move later",size:23) { if index+1<combine.count { combine.swapAt(index,index+1) } }.disabled(index+1 == combine.count)
                        IconButton("xmark","Exclude from PDF",size:21) { combine.removeAll { $0 == item } }
                    }.frame(height:31).padding(.horizontal,4).background(.white.opacity(0.05),in:RoundedRectangle(cornerRadius:7))
                }
            }
        }
        HStack {
            ActionButton("Make PDF","doc.richtext",tint:app.accent) {
                let input = combine
                app.media.convert("Combined",ext:"pdf") { dest in try StorePaths.write(Files.merge(input),to:dest) }
            }.disabled(combine.isEmpty || app.busy != nil)
            ActionButton("Copy selected PDF’s text","doc.on.doc") {
                app.media.extract("PDF text") { [url] in try Files.pdfText(url) }
            }.disabled(!Files.matches(url,types:[.pdf]) || app.busy != nil)
        }
    }
    @ViewBuilder func referenceControls(_ url:URL) -> some View {
        HStack(spacing:10) {
            FileThumbnail(url:url,dimension:220).frame(width:185,height:135)
            VStack(alignment:.leading,spacing:9) {
                Text("Slideshow interval").foregroundStyle(Color.subtle)
                ChipMenu(title:interval == 0 ? "Manual" : "\(interval) seconds") {
                    ForEach([0,10,30,60,90,120,300],id:\.self) { n in Button(n == 0 ? "Manual" : "\(n) seconds") { interval = n } }
                }
            }
        }
        Spacer()
        HStack(spacing:7) {
            ActionButton("Pin image","pin",tint:app.accent) { app.media.reference([url],interval:Double(interval)) }
            ActionButton("Slideshow","play.fill") { app.media.reference(list,interval:Double(interval)) }.disabled(list.count < 2)
            if app.media.referenceCount > 0 { ActionButton("Close all") { app.media.closeAll() } }
        }
    }
}
