import SwiftUI
import AppKit
import FoxletCore

struct GuideChapter:Identifiable {
    let title:String
    let icon:String
    let blocks:[AttributedString]
    var id:String { title }
    static func read() throws -> [GuideChapter] {
        let icons = ["sparkles","command","clipboard","note.text","tray","wand.and.stars","music.note","terminal","hand.raised"]
        guard let file = Bundle.main.url(forResource:"Guide",withExtension:"md") else { throw ToolError("Guide not found in the app bundle.") }
        let source = try String(contentsOf:file,encoding:.utf8)
        return source.components(separatedBy:"\n## ").dropFirst().enumerated().compactMap { i,part in
            let sections = part.components(separatedBy:"\n\n")
            guard let title = sections.first, !title.isEmpty else { return nil }
            let blocks = sections.dropFirst().compactMap { raw -> AttributedString? in
                let value = raw.trimmed
                guard !value.isEmpty else { return nil }
                let formatted = value.components(separatedBy:"\n").map { line in
                    line.hasPrefix("- ") ? "•  " + String(line.dropFirst(2)) : line
                }.joined(separator:"\n")
                return (try? AttributedString(markdown:formatted,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(formatted)
            }
            return GuideChapter(title:title,icon:icons.indices.contains(i) ? icons[i] : "book",blocks:blocks)
        }
    }
}

struct GuideView:View {
    @Environment(Workspace.self) var app
    let chapters:[GuideChapter]
    @State private var index = 0
    var body:some View {
        let chapter = chapters[index]
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:9) {
                    FoxMark().frame(width:31,height:31)
                    Text("Foxlet").font(.rounded(22,.bold))
                }.padding(.horizontal,9).padding(.bottom,19)
                ForEach(chapters.indices,id:\.self) { i in
                    let section = chapters[i]
                    Button { index = i } label: {
                        HStack(spacing:9) {
                            Image(systemName:section.icon).frame(width:17).foregroundStyle(i == index ? app.accent : .subtle)
                            Text(section.title).font(.ui(13,.medium)).lineLimit(1).minimumScaleFactor(0.9)
                            Spacer(minLength:0)
                        }.padding(.horizontal,11).frame(height:34).rowWash(i == index,app.accent)
                    }.buttonStyle(HoverButton()).accessibilityAddTraits(i == index ? .isSelected : [])
                }
                Spacer(minLength:2)
                Text("Foxlet 1.3  ·  User guide").font(.ui(11)).foregroundStyle(Color.subtle).padding(.leading,11)
            }.padding(.vertical,24).padding(.horizontal,12).frame(width:201).background(Color.panel)
            Divider()
            VStack(alignment:.leading,spacing:0) {
                ScrollView {
                    VStack(alignment:.leading,spacing:15) {
                        if index == 0 {
                            let shade = Color(hex:"121024")
                            ZStack(alignment:.leading) {
                                shade
                                Dusk().frame(width:252,height:146)
                                    .overlay(LinearGradient(stops:[.init(color:shade,location:0),.init(color:.clear,location:0.45)],startPoint:.leading,endPoint:.trailing))
                                    .frame(maxWidth:.infinity,alignment:.trailing)
                                VStack(alignment:.leading,spacing:9) {
                                    Text(chapter.title).font(.rounded(27,.bold))
                                    HStack(spacing:4) { Keycap("Control"); Keycap("Shift"); Keycap("Space") }
                                }.padding(.leading,23)
                            }.frame(height:146).clipShape(RoundedRectangle(cornerRadius:16)).lineBorder(.white.opacity(0.1),radius:16)
                        } else { Text(chapter.title).font(.rounded(27,.bold)).padding(.bottom,3) }
                        ForEach(chapter.blocks.indices,id:\.self) { block in
                            Text(chapter.blocks[block]).font(.system(size:14)).lineSpacing(5).textSelection(.enabled)
                                .foregroundStyle(.white.opacity(0.88)).fixedSize(horizontal:false,vertical:true)
                        }
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(27)
                }.id(chapter.id)
                Divider()
                HStack {
                    if index > 0 { ActionButton("Previous","chevron.left",small:true) { index -= 1 } }
                    Spacer()
                    Text("\(index+1) of \(chapters.count)").font(.ui(12)).foregroundStyle(Color.subtle)
                    Spacer()
                    if index < chapters.count - 1 {
                        ActionButton("Next","chevron.right",tint:app.accent,small:true) { index += 1 }
                    } else { ActionButton("Start over","arrow.counterclockwise",small:true) { index = 0 } }
                }.frame(height:52).padding(.horizontal,20)
            }.background(Color.ink)
        }.frame(minWidth:690,minHeight:515).preferredColorScheme(.dark).tint(app.accent).foregroundStyle(.white)
    }
}

@MainActor
final class GuideWindow {
    private var window:NSWindow?
    func show(_ app:Workspace) {
        if window == nil {
            do {
                let chapters = try GuideChapter.read()
                guard !chapters.isEmpty else { throw ToolError("The user guide is missing.") }
                let window = NSWindow(contentRect:NSRect(x:0,y:0,width:770,height:590),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
                window.title = "Foxlet Guide"
                window.appearance = NSAppearance(named:.darkAqua)
                window.contentView = NSHostingView(rootView:GuideView(chapters:chapters).environment(app))
                window.setContentSize(NSSize(width:770,height:590))
                window.contentMinSize = NSSize(width:690,height:515)
                window.isReleasedWhenClosed = false
                window.center()
                self.window = window
            } catch { app.fail(error); return }
        }
        app.host?.hide(immediate:true)
        if !app.isolated { NSApp.activate() }
        window?.makeKeyAndOrderFront(nil)
    }
    func close() { window?.close(); window = nil }
}
