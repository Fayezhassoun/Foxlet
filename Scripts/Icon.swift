import SwiftUI
import AppKit

extension Color {
    init(hex:String) {
        let v = UInt32(hex,radix:16) ?? 0
        self.init(.sRGB,red:Double(v>>16)/255,green:Double((v>>8)&255)/255,blue:Double(v&255)/255,opacity:1)
    }
}

struct Icon:View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius:199,style:.continuous)
        ZStack {
            shape.fill(LinearGradient(colors:[Color(hex:"463650"),Color(hex:"201A33"),Color(hex:"14111B")],startPoint:.top,endPoint:.bottom))
                .shadow(color:.black.opacity(0.35),radius:21,y:19)
            shape.fill(RadialGradient(colors:[Color(hex:"E17744").opacity(0.57),.clear],center:.center,startRadius:20,endRadius:468))
            shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.32),.white.opacity(0.035)],startPoint:.top,endPoint:.bottom),lineWidth:6)
            FoxMark().frame(width:650,height:650).offset(y:10).shadow(color:.black.opacity(0.27),radius:28,y:25)
        }.frame(width:834,height:834).frame(width:1024,height:1024)
    }
}
@main
struct RenderIcon {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        let url = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        for size in [16,32,128,256,512] {
            for factor in [1,2] {
                let render = ImageRenderer(content:Icon())
                render.scale = CGFloat(size*factor)/1024
                guard let image = render.cgImage else { fatalError("Icon rendering failed") }
                let bitmap = NSBitmapImageRep(cgImage:image)
                let suffix = factor == 1 ? "" : "@2x"
                try bitmap.representation(using:.png,properties:[:])!.write(to:url.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
            }
        }
    }
}
