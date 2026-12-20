import SwiftUI
import AppKit
import FoxletCore
import UniformTypeIdentifiers

struct PanelMetrics: Equatable {
    var notch:CGFloat = 0
    var top:CGFloat = 0
    var width:CGFloat = 760
    var bodyHeight:CGFloat = 211
    var centerWidth:CGFloat = 110
    var left:CompactBadge?
    var right:CompactBadge?
    var leftSpace:CGFloat { (left?.width ?? 0) + (left == nil ? 0 : 4) }
    var rightSpace:CGFloat { (right?.width ?? 0) + (right == nil ? 0 : 4) }
    var compactWidth:CGFloat { centerWidth + leftSpace + rightSpace }
    var compactHeight:CGFloat = 26
    var statusHeight:CGFloat = 26
    func frame(in screen:CGRect, expanded:Bool) -> CGRect {
        let w = expanded ? width : compactWidth
        let h = expanded ? height : compactHeight
        let x = screen.midX - (expanded ? width/2 : centerWidth/2 + leftSpace)
        return CGRect(x:x.rounded(),y:screen.maxY-h,width:w,height:h)
    }
    var layout: LayoutStyle = .floating
    var topPad: CGFloat { max(0,top-29) }
    var dockSpace: CGFloat { layout == .floating ? 56 : 49 }
    var barHeight: CGFloat { 46+topPad }
    var boxHeight: CGFloat { barHeight+bodyHeight+12+(layout == .floating ? 0 : dockSpace) }
    var height: CGFloat { barHeight+bodyHeight+12+dockSpace }
}

struct NotchShape: Shape {
    var top:CGFloat
    var bottom:CGFloat
    func path(in r:CGRect) -> Path {
        let w = r.width, h = r.height, a = top, b = min(bottom,(w-2*a)/2)
        var p = Path()
        p.move(to:CGPoint(x:0,y:0))
        p.addCurve(to:CGPoint(x:a,y:a),control1:CGPoint(x:a*0.68,y:0),control2:CGPoint(x:a,y:a*0.32))
        p.addLine(to:CGPoint(x:a,y:h-b))
        p.addCurve(to:CGPoint(x:a+b,y:h),control1:CGPoint(x:a,y:h-b*0.38),control2:CGPoint(x:a+b*0.38,y:h))
        p.addLine(to:CGPoint(x:w-a-b,y:h))
        p.addCurve(to:CGPoint(x:w-a,y:h-b),control1:CGPoint(x:w-a-b*0.38,y:h),control2:CGPoint(x:w-a,y:h-b*0.38))
        p.addLine(to:CGPoint(x:w-a,y:a))
        p.addCurve(to:CGPoint(x:w,y:0),control1:CGPoint(x:w-a,y:a*0.32),control2:CGPoint(x:w-a*0.68,y:0))
        p.closeSubpath()
        return p
    }
}

@MainActor @Observable
final class GeometryState {
    var metrics = PanelMetrics()
    var isLarge = false
}

struct PanelView: View {
    @Environment(Workspace.self) var app
    @Environment(GeometryState.self) var window
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @State private var hovered = false
    @State private var hoverTask:Task<Void,Never>?
    @State private var isDropping = false
    var m:PanelMetrics { window.metrics }
    var body: some View {
        ZStack(alignment:.top) {
            if window.isLarge {
                VStack(spacing:8) {
                    VStack(spacing:0) {
                        Header().frame(height:m.barHeight).padding(.horizontal,29)
                        if app.prefs.layout == .top { TabBar().frame(height:41).padding(.bottom,8) }
                        ZStack(alignment:.center) {
                            CurrentPage()
                                .id(app.tool?.rawValue ?? app.page.rawValue)
                                .transition(.opacity)
                            if app.infoCard { WelcomePanel().transition(.opacity) }
                            if isDropping {
                                ZStack {
                                    RoundedRectangle(cornerRadius:19).fill(Color.ink.opacity(0.98))
                                    RoundedRectangle(cornerRadius:19).strokeBorder(app.accent,style:StrokeStyle(lineWidth:2,dash:[8,5]))
                                    PromptView("tray.and.arrow.down.fill","Drop on the shelf","The originals stay where they are.",tint:app.accent)
                                }.allowsHitTesting(false)
                            }
                        }
                        .frame(width:m.width-52,height:m.bodyHeight)
                        .clipped()
                        .animation(app.animate ? .easeOut(duration:0.14) : nil, value:app.page)
                        if app.prefs.layout == .inset { TabBar().frame(height:41).padding(.top,8) }
                        Spacer(minLength:0)
                    }.frame(width:m.width,height:m.boxHeight)
                        .background {
                            let shape = NotchShape(top:12,bottom:29)
                            if app.prefs.glass && !reduceTransparency {
                                GlassBacking().overlay(Color.black.opacity(0.54)).clipShape(shape)
                            } else { shape.fill(Color.panel) }
                            shape.stroke(.white.opacity(0.11),lineWidth:1)
                        }
                        .overlay(alignment:.top) {
                            if let error = app.storageError {
                                Text(error).font(.ui(12)).foregroundStyle(Color.rose).padding(10)
                                    .frame(maxWidth:m.width-65).background(Color.ink,in:RoundedRectangle(cornerRadius:12))
                                    .onTapGesture { app.storageError = nil }.padding(.top,m.barHeight)
                            }
                        }
                    if app.prefs.layout == .floating { TabBar().frame(height:42) }
                }
                .scaleEffect(app.expanded ? 1 : 0.6,anchor:.top)
                .opacity(app.expanded ? 1 : 0)
                .accessibilityHidden(!app.expanded)
            }
            if !app.expanded {
                HStack(alignment:.top,spacing:4) {
                    if let side = m.left { ActivityButton(side:side,height:m.statusHeight) }
                    CompactPill(hovered:hovered,drop:isDropping)
                    .frame(width:m.centerWidth,height:m.compactHeight)
                    .contentShape(Rectangle())
                    .onTapGesture { app.host?.toggle() }
                    .onHover { inside in
                        hovered = inside
                        hoverTask?.cancel()
                        if inside && app.prefs.hover && !app.expanded {
                            hoverTask = Task { @MainActor in
                                try? await Task.sleep(for:.milliseconds(360))
                                if !Task.isCancelled && !app.expanded { app.navigate(app.prefs.activeTab) }
                            }
                        }
                    }
                    .contextMenu {
                        Button("Open Foxlet") { app.host?.toggle() }
                        if app.agents.connected && !app.agents.chatRoutes.isEmpty {
                            Menu("Chat with") {
                                ForEach(app.agents.chatRoutes) { route in
                                    Button(app.agents.title(route)) { app.agents.openChat(route) }
                                }
                            }
                        }
                        Button("Tools") { app.navigate(.tools) }
                        Button("Settings…") { app.navigate(.settings) }
                        Divider()
                        Button("Quit Foxlet") { NSApp.terminate(nil) }
                    }
                    .accessibilityElement(children:.combine).accessibilityLabel("Open Foxlet")
                    .accessibilityAddTraits(.isButton).accessibilityAction { app.host?.toggle() }
                    if let side = m.right { ActivityButton(side:side,height:m.statusHeight) }
                }.frame(width:m.compactWidth,height:m.compactHeight,alignment:.top)
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
        .onDrop(of:[UTType.fileURL],isTargeted:$isDropping) { providers in
            let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
            guard !files.isEmpty else { return false }
            Task { @MainActor in
                var urls: [URL] = []
                for item in files {
                    let url: URL? = await withCheckedContinuation { continuation in
                        item.loadItem(forTypeIdentifier:UTType.fileURL.identifier,options:nil) { data,_ in
                            if let bytes = data as? Data { continuation.resume(returning:URL(dataRepresentation:bytes,relativeTo:nil)) }
                            else { continuation.resume(returning:data as? URL) }
                        }
                    }
                    if let url { urls.append(url) }
                }
                if !urls.isEmpty { app.addFiles(urls) }
                else { app.notify("Couldn’t read this file","exclamationmark.triangle",error:true) }
            }
            return true
        }
        .font(.ui()).foregroundStyle(.white).tint(app.accent).preferredColorScheme(.dark)
        .environment(\.colorScheme,.dark)
    }
}

struct GlassBacking: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.appearance = NSAppearance(named:.darkAqua)
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct Header: View {
    @Environment(Workspace.self) var app
    @Environment(GeometryState.self) var window
    var body: some View {
        let home = app.page == .home
        HStack(spacing:6) {
            if app.tool != nil || app.page == .settings || app.infoCard {
                IconButton("chevron.left","Go back",color:.white,size:26,fill:.white.opacity(0.085)) { app.back() }
            } else {
                Button { app.infoCard.toggle() } label: { FoxMark().frame(width:25,height:25).padding(2) }
                    .buttonStyle(HoverButton()).help("Foxlet guide").accessibilityLabel("Foxlet guide")
            }
            Text(app.infoCard ? "Foxlet guide" : app.tool?.rawValue ?? (home ? "Foxlet" : app.page.rawValue))
                .font(.rounded(15,.bold)).lineLimit(1)
            if home && !app.infoCard {
                Text("·").foregroundStyle(Color.faint)
                Text(app.time.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.ui(12)).foregroundStyle(Color.subtle).lineLimit(1)
            }
            Spacer(minLength:0)
            if let note = app.alert, window.metrics.notch == 0 {
                HStack(spacing:5) {
                    Image(systemName:note.symbol).foregroundStyle(note.error ? Color.rose : app.accent)
                    Text(note.text).lineLimit(1).truncationMode(.tail)
                }.foregroundStyle(Color.white.opacity(0.88)).font(.ui(12)).help(note.text)
                    .onTapGesture { app.alert = nil }
                Spacer(minLength:0)
            }
            if app.capture.recordStart != nil || app.sound.memoStart != nil {
                IconButton("stop.circle.fill","Stop recording",color:.rose) {
                    if app.sound.memoStart != nil { app.sound.stopMemo() } else { app.capture.stopRecording() }
                }
            }
            Button { app.navigate(.tools) } label: {
                HStack(spacing:6) {
                    Image(systemName:"magnifyingglass").font(.ui(12,.semibold))
                    Keycap("⌘K")
                }.foregroundStyle(Color.subtle).padding(.horizontal,6).frame(height:27)
            }.buttonStyle(HoverButton()).help("Find a tool").accessibilityLabel("Find a tool")
            IconButton(app.pinned ? "pin.fill" : "pin",app.pinned ? "Unpin panel" : "Stay open",color:app.pinned ? app.accent : .subtle,size:26) {
                app.pinned.toggle()
            }
            IconButton("gearshape","Settings",color:app.page == .settings ? app.accent : .subtle,size:26) {
                if app.page == .settings { app.back() } else { app.navigate(.settings) }
            }
            IconButton("chevron.up","Collapse Foxlet",color:.white.opacity(0.8),size:25,fill:.white.opacity(0.09)) { app.collapse() }
        }
        .overlay(alignment:.bottom) {
            if let note = app.alert, window.metrics.notch > 0 {
                Text(note.text).font(.ui(11)).lineLimit(1).frame(maxWidth:220)
                    .foregroundStyle(note.error ? Color.rose : app.accent).help(note.text)
            }
        }
    }
}

struct TabBar: View {
    @Environment(Workspace.self) var app
    @Namespace var ns
    var body: some View {
        HStack(spacing:3) {
            ForEach(Array(app.tabs.enumerated()),id:\.element) { index,p in
                let selected = app.page == p && !app.infoCard
                Button { app.navigate(p) } label: {
                    HStack(spacing:6) {
                        Image(systemName:p.symbol).font(.ui(14,.semibold))
                            .overlay(alignment:.topTrailing) {
                                if p == .agents && (app.agents.waitingCount > 0 || app.agents.unreadChats > 0) {
                                    Circle().fill(Color.rose).frame(width:6,height:6).offset(x:5,y:-4)
                                }
                            }
                        if selected { Text(p.rawValue).font(.rounded(12.5,.bold)).transition(.opacity) }
                    }.frame(minWidth:16).padding(.horizontal,selected ? 13 : 10).frame(height:32)
                        .foregroundStyle(selected ? Color.ink : .white.opacity(0.70))
                        .background {
                            if selected { Capsule().fill(app.accent).matchedGeometryEffect(id:"tab",in:ns) }
                        }
                }.buttonStyle(HoverButton(radius:16)).help("\(p.rawValue)  ⌘\((index+1)%10)")
                    .accessibilityLabel(p.rawValue).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(5).background(.black.opacity(0.98),in:Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.18),lineWidth:1))
            .animation(app.animate ? .spring(duration:0.28,bounce:0.1) : nil,value:app.page)
    }
}

struct WelcomePanel: View {
    @Environment(Workspace.self) var app
    var body: some View {
        Surface(18,tint:app.accent) {
            HStack(spacing:22) {
                VStack(spacing:8) {
                    FoxMark().frame(width:70,height:70)
                    Text("Foxlet").font(.rounded(23,.bold))
                    Text("Version 1.3").font(.ui(11)).foregroundStyle(Color.subtle)
                }.frame(width:145)
                VStack(alignment:.leading,spacing:9) {
                    Text("At the top of your Mac").font(.rounded(18,.bold))
                    Text("Click the fox to open your panel. Drop files on it to keep them on the shelf. Press Esc to step back or close.").fixedSize(horizontal:false,vertical:true)
                    Text("⌘K finds tools. ⌘1 through ⌘0 switch tabs. Pin the panel to keep it open while you work.").fixedSize(horizontal:false,vertical:true)
                    HStack {
                        ActionButton("Read guide","book",tint:app.accent) { app.guide.show(app) }
                        ActionButton("Presets") { app.selectedSettings = "Appearance"; app.navigate(.settings) }
                        ActionButton("Shortcuts") { app.selectedSettings = "Shortcuts"; app.navigate(.settings) }
                        ActionButton("Done") { app.infoCard = false }
                    }
                }.font(.ui(13,.regular)).foregroundStyle(.white.opacity(0.85))
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.background(Color.panel)
    }
}
