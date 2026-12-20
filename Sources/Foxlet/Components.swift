import SwiftUI
import AppKit
import FoxletCore
import UniformTypeIdentifiers

extension Font {
    static func rounded(_ n: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size:n,weight:weight,design:.rounded)
    }
    static func ui(_ n: CGFloat = 13, _ weight: Font.Weight = .medium) -> Font {
        .system(size:n, weight:weight)
    }
    static func code(_ n: CGFloat = 12, _ weight: Font.Weight = .regular) -> Font {
        .system(size:n,weight:weight,design:.monospaced)
    }
}

struct HoverButton: ButtonStyle {
    var radius: Double = 9
    var intensity: Double = 0.09
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration:Configuration) -> some View {
        HoverContent(configuration:configuration,radius:radius,intensity:intensity)
            .opacity(enabled ? 1 : 0.42)
    }
    struct HoverContent: View {
        let configuration: ButtonStyle.Configuration
        var radius: Double
        var intensity: Double
        @State var hover = false
        @Environment(\.accessibilityReduceMotion) var reduce
        var body: some View {
            configuration.label
                .contentShape(RoundedRectangle(cornerRadius:radius,style:.continuous))
                .background(.white.opacity(configuration.isPressed ? 0.16 : (hover ? intensity : 0)),in:RoundedRectangle(cornerRadius:radius,style:.continuous))
                .scaleEffect(configuration.isPressed && !reduce ? 0.965 : 1)
                .animation(reduce ? nil : .easeOut(duration:0.11),value:configuration.isPressed)
                .animation(reduce ? nil : .easeOut(duration:0.13),value:hover)
                .onHover { hover = $0 }
        }
    }
}

struct IconButton: View {
    var symbol: String
    var hint: String
    var color: Color
    var size: CGFloat
    var fill: Color
    var action: () -> Void
    init(_ symbol:String, _ hint:String, color:Color = .subtle, size:CGFloat = 28, fill:Color = .clear, action:@escaping ()->Void) {
        self.symbol = symbol; self.hint = hint; self.color = color; self.size = size; self.fill = fill; self.action = action
    }
    var body: some View {
        Button(action:action) {
            Image(systemName:symbol).font(.ui(max(11,size*0.49),.semibold))
                .foregroundStyle(color).frame(width:size,height:size).background(fill,in:Circle())
        }.buttonStyle(HoverButton(radius:size/2)).help(hint).accessibilityLabel(hint)
    }
}

struct ActionButton: View {
    var text:String
    var symbol:String?
    var tint:Color?
    var small:Bool
    var action:()->Void
    init(_ text:String,_ symbol:String? = nil,tint:Color? = nil,small:Bool = false, action:@escaping ()->Void) {
        self.text = text; self.symbol = symbol; self.tint = tint; self.small = small; self.action = action
    }
    var body: some View {
        Button(action:action) {
            HStack(spacing:6) {
                if let symbol { Image(systemName:symbol).font(.ui(small ? 11 : 12,.semibold)) }
                Text(text).font(.ui(small ? 11.5 : 12.5,.semibold)).lineLimit(1)
            }
            .foregroundStyle(tint == nil ? Color.white.opacity(0.90) : Color.ink)
            .padding(.horizontal,small ? 10 : 14).frame(height:small ? 26 : 32)
            .background(tint ?? Color.white.opacity(0.115),in:Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.07)))
        }.buttonStyle(HoverButton(radius:18))
    }
}

struct Keycap: View {
    var keys:String
    init(_ keys:String) { self.keys = keys }
    var body: some View {
        Text(keys).font(.rounded(10.5,.semibold)).foregroundStyle(Color.subtle)
            .padding(.horizontal,5).frame(height:18)
            .background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:5))
            .overlay(RoundedRectangle(cornerRadius:5).strokeBorder(.white.opacity(0.06)))
    }
}

struct Surface<Content:View>: View {
    var pad: CGFloat
    var radius: CGFloat
    var tint: Color
    var content: Content
    init(_ pad:CGFloat = 14,radius:CGFloat = 17,tint:Color = .clear,@ViewBuilder content:()->Content) {
        self.pad = pad; self.radius = radius; self.tint = tint; self.content = content()
    }
    var body: some View {
        content.padding(pad).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(LinearGradient(colors:[tint.opacity(0.105),tint.opacity(0.012)],startPoint:.topLeading,endPoint:.bottomTrailing))
            .background(.white.opacity(0.061))
            .clipShape(RoundedRectangle(cornerRadius:radius,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:radius,style:.continuous).strokeBorder(.white.opacity(0.065),lineWidth:1))
    }
}

struct SectionLabel: View {
    let title: String
    let icon: String?
    var color: Color
    init(_ title:String, _ icon:String? = nil, color:Color = .subtle) {
        self.title = title; self.icon = icon; self.color = color
    }
    var body: some View {
        HStack(spacing:6) {
            if let icon { Image(systemName:icon).font(.ui(12,.semibold)).foregroundStyle(color) }
            Text(title).font(.rounded(13,.semibold)).lineLimit(1)
        }.foregroundStyle(Color.white.opacity(0.88))
    }
}

struct PromptView: View {
    var icon:String
    var title:String
    var detail:String
    var tint:Color
    var actionLabel:String?
    var action:(()->Void)?
    init(_ icon:String,_ title:String,_ detail:String, tint:Color = .peach, button:String? = nil, action:(()->Void)? = nil) {
        self.icon = icon; self.title = title; self.detail = detail; self.tint = tint; self.actionLabel = button; self.action = action
    }
    var body: some View {
        VStack(spacing:10) {
            Image(systemName:icon).font(.ui(27,.medium)).foregroundStyle(tint)
                .frame(width:58,height:54).background(tint.opacity(0.10),in:RoundedRectangle(cornerRadius:16,style:.continuous))
            Text(title).font(.rounded(17,.semibold))
            if !detail.isEmpty {
                Text(detail).font(.ui(12.5,.regular)).foregroundStyle(Color.subtle)
                    .multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal:false,vertical:true).frame(maxWidth:385)
            }
            if let actionLabel, let action { ActionButton(actionLabel,tint:tint,action:action).padding(.top,3) }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

struct FilterChip: View {
    var title:String
    var selected:Bool
    var color:Color
    var action:()->Void
    init(_ title:String,selected:Bool,tint:Color = .peach,action:@escaping ()->Void) {
        self.title = title; self.selected = selected; self.color = tint; self.action = action
    }
    var body: some View {
        Button(action:action) {
            Text(title).font(.ui(12,.semibold)).lineLimit(1).foregroundStyle(selected ? color : .subtle)
                .padding(.horizontal,11).frame(height:27)
                .background(selected ? color.opacity(0.135) : .white.opacity(0.05),in:Capsule())
        }.buttonStyle(HoverButton(radius:14)).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SearchBox: View {
    let prompt:String
    @Binding var query:String
    var focus:UUID?
    var onSubmit:(()->Void)?
    @FocusState private var active:Bool
    var body: some View {
        HStack(spacing:8) {
            Image(systemName:"magnifyingglass").foregroundStyle(Color.subtle).font(.ui(13,.medium))
            TextField(prompt,text:$query)
                .textFieldStyle(.plain).font(.ui(13.5,.regular)).focused($active)
                .onSubmit { onSubmit?() }
                .onChange(of:focus,initial:true) { _,_ in if focus != nil { DispatchQueue.main.async { active = true } } }
            if !query.isEmpty {
                IconButton("xmark.circle.fill","Clear search",size:21) { query = ""; active = true }
            }
        }
        .padding(.horizontal,11).frame(height:34)
        .background(.white.opacity(0.075),in:RoundedRectangle(cornerRadius:11))
        .overlay(RoundedRectangle(cornerRadius:11).strokeBorder(.white.opacity(active ? 0.19 : 0.055)))
    }
}

struct InlineField: View {
    var hint:String
    @Binding var text:String
    var onSubmit:(()->Void)?
    var body: some View {
        TextField(hint,text:$text).textFieldStyle(.plain).font(.ui(13,.regular)).padding(.horizontal,11).frame(height:33)
            .background(.white.opacity(0.077),in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(.white.opacity(0.055)))
            .onSubmit { onSubmit?() }
    }
}

struct WritingPad: View {
    @Binding var text:String
    var prompt:String
    var mono = false
    var size = 14.0
    var autoFocus:UUID?
    @FocusState private var focused:Bool
    var body: some View {
        ZStack(alignment:.topLeading) {
            if text.isEmpty {
                Text(prompt).font(mono ? .code(size) : .ui(size,.regular)).padding(.leading,5)
                    .foregroundStyle(Color.faint).allowsHitTesting(false)
            }
            TextEditor(text:$text)
                .font(mono ? .code(size) : .ui(size,.regular)).lineSpacing(2)
                .scrollContentBackground(.hidden).focused($focused)
                .autocorrectionDisabled(mono)
                .onChange(of:autoFocus,initial:true) { _,_ in
                    if autoFocus != nil { DispatchQueue.main.async { focused = true } }
                }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}

struct ChipMenu<Content:View>: View {
    let title:String
    var icon:String? = nil
    @ViewBuilder var content:Content
    var body: some View {
        Menu { content } label: {
            HStack(spacing:6) {
                if let icon { Image(systemName:icon) }
                Text(title).lineLimit(1)
                Image(systemName:"chevron.down").font(.ui(9,.bold))
            }.font(.ui(12,.semibold)).padding(.horizontal,11).frame(height:29)
                .background(.white.opacity(0.095),in:Capsule())
        }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}

extension View {
    func rowWash(_ selected:Bool,_ tint:Color = .white, radius:CGFloat = 10) -> some View {
        background(selected ? tint.opacity(0.135) : .clear,in:RoundedRectangle(cornerRadius:radius,style:.continuous))
    }
    func lineBorder(_ tint:Color = .rule,radius:CGFloat = 12) -> some View {
        overlay(RoundedRectangle(cornerRadius:radius,style:.continuous).strokeBorder(tint,lineWidth:1))
    }
}

func age(_ date:Date, now:Date) -> String {
    let s = Int(now.timeIntervalSince(date))
    if s < 60 { return "now" }
    if s < 3600 { return "\(s/60)m" }
    if s < 86400 { return "\(s/3600)h" }
    return "\(s/86400)d"
}

struct ClipBadge: View {
    @Environment(Workspace.self) var app
    let clip:Clip
    var size:Double = 29
    @State private var thumbnail: NSImage?
    var color:Color {
        switch clip.type {
        case .text: .lilac
        case .link: .sky
        case .color: Color(hex:clip.text)
        case .image: .rose
        case .files: .honey
        }
    }
    var body: some View {
        Group {
            if let thumbnail {
                Image(nsImage:thumbnail).resizable().scaledToFill()
            } else if clip.type == .color { color }
            else {
                color.opacity(0.12).overlay(Image(systemName:clip.type.symbol).font(.ui(size*0.46,.semibold)).foregroundStyle(color))
            }
        }.frame(width:size,height:size).clipShape(RoundedRectangle(cornerRadius:size*0.28,style:.continuous))
            .task(id:clip.id) {
                thumbnail = nil
                guard clip.type == .image, let bytes = app.originalClip(clip)?.image else { return }
                let image = await Task.detached(priority:.utility) { () -> CGImage? in
                    guard let source = CGImageSourceCreateWithData(bytes as CFData,nil) else { return nil }
                    return CGImageSourceCreateThumbnailAtIndex(source,0,[
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceCreateThumbnailWithTransform:true,
                        kCGImageSourceThumbnailMaxPixelSize:96
                    ] as CFDictionary)
                }.value
                if !Task.isCancelled, let image { thumbnail = NSImage(cgImage:image,size:.zero) }
            }
    }
}
