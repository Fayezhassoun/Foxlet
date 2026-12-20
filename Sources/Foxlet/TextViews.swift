import SwiftUI
import AppKit
import Translation
import CoreServices
import FoxletCore
import UniformTypeIdentifiers

struct TextTool:View {
    @Environment(Workspace.self) var app
    @State private var transform = Transform.pretty
    @State private var input = ""
    @State private var output = ""
    @State private var failure:String?
    var body:some View {
        VStack(spacing:10) {
            HStack(spacing:7) {
                ChipMenu(title:transform.rawValue,icon:"textformat") {
                    ForEach(Transform.allCases,id:\.self) { t in Button(t.rawValue) { transform = t } }
                }
                ActionButton("Paste","clipboard",small:true) { let text = app.pasteText(); if !text.isEmpty { input = text } }
                Spacer()
                ActionButton("Use result","arrow.left",small:true) { input = output }.disabled(output.isEmpty)
                ActionButton("Copy result","doc.on.doc",tint:app.accent,small:true) { app.copy(output) }.disabled(output.isEmpty)
            }
            HStack(spacing:10) {
                Surface {
                    VStack(alignment:.leading,spacing:9) {
                        SectionLabel("Input","text.cursor",color:.honey)
                        WritingPad(text:$input,prompt:"Enter text to transform…",mono:true,size:13,autoFocus:app.keyboardFocus)
                    }
                }
                Surface(tint:.honey) {
                    VStack(alignment:.leading,spacing:9) {
                        SectionLabel("Result","wand.and.stars",color:.honey)
                        ScrollView {
                            if let failure { Text(failure).foregroundStyle(Color.rose).font(.ui(12,.regular)) }
                            else { Text(output).font(.code(13)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                        }
                    }
                }
            }
            HStack {
                Text("\(input.count) characters  ·  \(input.utf8.count) bytes")
                Spacer()
                Text("\(output.count) characters  ·  \(output.utf8.count) bytes")
            }.font(.ui(11)).foregroundStyle(Color.faint)
        }.onAppear { input = app.toolInput }
            .task(id:Work(text:input,operation:transform)) {
                let t = transform, text = input
                output = ""; failure = nil
                guard !text.isEmpty else { return }
                try? await Task.sleep(for:.milliseconds(130))
                guard !Task.isCancelled else { return }
                do {
                    let result = try await Task.detached { try t.apply(text) }.value
                    if !Task.isCancelled { output = result }
                } catch { if !Task.isCancelled { failure = error.localizedDescription } }
            }
    }
    private struct Work:Equatable { let text:String; let operation:Transform }
}

struct GenerateView:View {
    @Environment(Workspace.self) var app
    @State private var mode = Generator.uuid
    @State private var output = Generator.uuid.generate()
    @State private var length = 24.0
    @State private var reveal = false
    var body:some View {
        HStack(spacing:10) {
            Surface(8) {
                VStack(spacing:3) {
                    ForEach(Generator.allCases,id:\.self) { g in
                        Button { mode = g; generate() } label: {
                            HStack {
                                Text(g.rawValue).font(.ui(12.5,.semibold))
                                Spacer()
                                if mode == g { Image(systemName:"checkmark").font(.ui(11,.bold)).foregroundStyle(app.accent) }
                            }.padding(.horizontal,10).frame(height:34).rowWash(g == mode,app.accent)
                        }.buttonStyle(HoverButton())
                    }
                }
            }.frame(width:167)
            Surface(17,tint:.honey) {
                VStack(alignment:.leading,spacing:13) {
                    HStack {
                        SectionLabel(mode.rawValue,"wand.and.stars",color:.honey)
                        Spacer()
                        if mode == .password { IconButton(reveal ? "eye.slash" : "eye","Show or hide",size:25) { reveal.toggle() } }
                    }
                    ScrollView {
                        HStack(spacing:9) {
                            if mode == .color { RoundedRectangle(cornerRadius:11).fill(Color(hex:output)).frame(width:66,height:54) }
                            if mode == .password && !reveal { Text("••••••••••••••••").font(.code(19)) }
                            else { Text(output).font(mode == .filler ? .ui(15,.regular) : .code(17,.medium)).textSelection(.enabled) }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                    if mode == .password {
                        HStack { Text("\(Int(length)) characters").font(.ui(12)); Slider(value:$length,in:8...80,step:1).onChange(of:length) { _,_ in generate() } }
                        Text("Copied as concealed text and excluded from Foxlet history.").font(.ui(11.5)).foregroundStyle(Color.subtle)
                    }
                    HStack {
                        ActionButton("Generate","arrow.clockwise") { generate() }
                        ActionButton("Copy","doc.on.doc",tint:app.accent) { app.copy(output,sensitive:mode == .password) }
                        if mode == .color { ActionButton("Save to palette","plus") { app.data.addColor(output); app.notify("Color saved") } }
                    }
                }
            }
        }
    }
    func generate() { output = mode.generate(length:Int(length)); reveal = false }
}

struct DefinitionView:View {
    @Environment(Workspace.self) var app
    @State private var term = ""
    @State private var result = ""
    @State private var word = ""
    @State private var working = false
    var body:some View {
        VStack(spacing:10) {
            HStack {
                SearchBox(prompt:"Look up a word",query:$term,focus:app.keyboardFocus,onSubmit:lookup)
                ActionButton("Paste","clipboard") { let t = app.pasteText(); if !t.isEmpty { term = t; lookup() } }
                ActionButton("Look up","book.closed",tint:app.accent,action:lookup).disabled(term.trimmed.isEmpty || working)
            }
            Surface(tint:.honey) {
                if word.isEmpty {
                    PromptView("book.closed","Mac Dictionary","Search installed dictionaries without leaving the panel.",tint:.honey)
                } else {
                    VStack(alignment:.leading,spacing:9) {
                        HStack {
                            Text(word).font(.rounded(18,.semibold)).lineLimit(1)
                            Spacer()
                            if !result.isEmpty { ActionButton("Copy definition","doc.on.doc",small:true) { app.copy(result) } }
                            ActionButton("Dictionary","arrow.up.right",small:true) {
                                if let safe = word.addingPercentEncoding(withAllowedCharacters:.alphanumerics),let url = URL(string:"dict://"+safe) { app.open(url) }
                            }
                        }
                        ScrollView {
                            Text(working ? "Looking up…" : result.or("No local definition. Try another word or enable a dictionary in Dictionary settings."))
                                .font(.ui(14,.regular)).lineSpacing(3).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                }
            }
        }.onAppear { term = app.toolInput; if !term.isEmpty { lookup() } }
    }
    func lookup() {
        guard !term.trimmed.isEmpty, !working else { return }
        word = String(term.trimmed.prefix(160)); result = ""; working = true
        let text = word
        Task {
            let value = await Task.detached {
                DCSCopyTextDefinition(nil,text as CFString,CFRange(location:0,length:(text as NSString).length))?.takeRetainedValue() as String?
            }.value
            result = value ?? ""; working = false
        }
    }
}

struct TranslateView:View {
    @Environment(Workspace.self) var app
    @State private var source = "en"
    @State private var target = "de"
    @State private var input = ""
    @State private var output = ""
    @State private var config:TranslationSession.Configuration?
    @State private var loading = false
    @State private var problem:String?
    @State private var languages = [String]()
    func name(_ code:String) -> String { Locale.current.localizedString(forIdentifier:code) ?? code }
    func selector(_ binding:Binding<String>) -> some View {
        ChipMenu(title:name(binding.wrappedValue)) {
            ForEach(languages,id:\.self) { code in Button(name(code)) { binding.wrappedValue = code; output = ""; problem = nil } }
        }
    }
    var body:some View {
        VStack(spacing:11) {
            HStack {
                selector($source)
                IconButton("arrow.left.arrow.right","Swap languages",size:25) {
                    let a = source; source = target; target = a
                    if !output.isEmpty { input = output; output = "" }
                }
                selector($target)
                Spacer()
                ActionButton("Paste",small:true) { let text = app.pasteText(); if !text.isEmpty { input = text } }
                ActionButton("Translate",tint:app.accent,small:true) {
                    let from = Locale.Language(identifier:source), to = Locale.Language(identifier:target)
                    loading = true; problem = nil; output = ""
                    if var c = config, c.source == from && c.target == to { c.invalidate(); config = c }
                    else { config = TranslationSession.Configuration(source:from,target:to) }
                }.disabled(input.trimmed.isEmpty || source == target || loading)
            }.disabled(loading)
            HStack(spacing:10) {
                Surface { WritingPad(text:$input,prompt:"Enter text to translate…",size:15,autoFocus:app.keyboardFocus).disabled(loading) }
                Surface(tint:.honey) {
                    if loading { ProgressView("Translating…").frame(maxWidth:.infinity,maxHeight:.infinity) }
                    else if let problem { Text(problem).font(.ui(12.5)).foregroundStyle(Color.rose) }
                    else {
                        ScrollView {
                            Text(output.or("Translation")).font(.ui(15,.regular)).textSelection(.enabled)
                                .foregroundStyle(output.isEmpty ? Color.faint : .white).frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }
                }
            }
            HStack {
                Text("Uses Apple Translation. macOS may ask to download languages.").font(.ui(11.5)).foregroundStyle(Color.subtle)
                Spacer()
                ActionButton("Copy translation","doc.on.doc",small:true) { app.copy(output) }.disabled(output.isEmpty)
            }
        }.task {
            input = app.toolInput
            let available = await LanguageAvailability().supportedLanguages
            languages = Array(Set(available.map { $0.minimalIdentifier } + [source,target])).sorted { name($0) < name($1) }
        }.onChange(of:input) { _,_ in if !loading { output = ""; problem = nil } }
            .translationTask(config) { session in
                guard loading else { return }
                do { let response = try await session.translate(input); output = response.targetText }
                catch { problem = error.localizedDescription }
                loading = false
            }
    }
}

struct QRView:View {
    @Environment(Workspace.self) var app
    @State private var text = ""
    @State private var cg:CGImage?
    @State private var errorText:String?
    var body:some View {
        HStack(spacing:10) {
            Surface(15) {
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        SectionLabel("QR content","qrcode",color:.lilac)
                        Spacer()
                        ActionButton("Paste","clipboard",small:true) { let value = app.pasteText(); if !value.isEmpty { text = value } }
                    }
                    WritingPad(text:$text,prompt:"A link, contact details or any text…",size:14,autoFocus:app.keyboardFocus)
                        .padding(9).background(.white.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
                    HStack {
                        Text("\(text.utf8.count) / 2,000 bytes").font(.ui(11)).foregroundStyle(Color.subtle)
                        Spacer()
                        ActionButton("Copy text","doc.on.doc",small:true) { app.copy(text) }.disabled(text.isEmpty)
                    }
                    HStack {
                        ChipMenu(title:"Read from shelf",icon:"viewfinder") {
                            let list = app.media.candidates([.image])
                            if list.isEmpty { Text("No images on shelf") }
                            ForEach(list,id:\.self) { url in Button(url.lastPathComponent) { scan(url) } }
                        }
                        ActionButton("Scan image…","photo",small:true) {
                            app.chooseFiles([.image],directories:false,multiple:false) { files in if let first = files.first { scan(first) } }
                        }
                    }
                }
            }
            Surface(11,tint:.lilac) {
                if let cg {
                    VStack(spacing:9) {
                        Image(decorative:cg,scale:1).resizable().interpolation(.none).scaledToFit().frame(maxWidth:.infinity,maxHeight:.infinity)
                        HStack {
                            ActionButton("Copy QR",small:true) {
                                do { app.copyImage(try Files.encode(cg,format:.png,quality:1)) } catch { app.fail(error) }
                            }
                            ActionButton("Save PNG",tint:app.accent,small:true) {
                                let url = app.paths.output("QR",ext:"png")
                                do { try StorePaths.write(Files.encode(cg,format:.png,quality:1),to:url); app.addFiles([url],show:false) }
                                catch { app.fail(error) }
                            }
                        }
                    }
                } else { PromptView("qrcode","QR code",errorText ?? "Enter text or scan an image.",tint:.lilac) }
            }.frame(width:280)
        }.onAppear { text = app.toolInput }
            .task(id:text) {
                cg = nil; errorText = nil
                guard !text.trimmed.isEmpty else { return }
                let value = text
                try? await Task.sleep(for:.milliseconds(160))
                guard !Task.isCancelled else { return }
                do {
                    let image = try await Task.detached { try Files.qr(value) }.value
                    if !Task.isCancelled { cg = image }
                } catch { if !Task.isCancelled { errorText = error.localizedDescription } }
            }
    }
    func scan(_ url:URL) {
        app.media.extract("Reading QR",work:{ try Files.readQR(Files.thumbnail(url,maxPixels:3000)) }) { result in text = result }
    }
}
