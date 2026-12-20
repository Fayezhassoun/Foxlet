import AppKit
let input = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let files = try FileManager.default.contentsOfDirectory(at:input,includingPropertiesForKeys:nil).filter { $0.pathExtension == "png" && !$0.lastPathComponent.hasPrefix("sheet") }.sorted {$0.lastPathComponent < $1.lastPathComponent}
let w = 555, h = 340, cols = 3, rows = 4
for i in stride(from:0,to:files.count,by:cols*rows) {
    let n = min(files.count-i,cols*rows)
    let height = ((n+cols-1)/cols)*h
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w*cols,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx = NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high
    NSColor(white:0.23,alpha:1).setFill(); NSRect(x:0,y:0,width:w*cols,height:height).fill()
    for j in 0..<n {
        let file = files[i+j]
        guard let img = NSImage(contentsOf:file) else { continue }
        let targetWidth = min(539, img.size.width, Double(h-16)*img.size.width/img.size.height)
        let targetHeight = img.size.height*targetWidth/img.size.width
        let x = Double((j%cols)*w+8), y = Double(height - (j/cols)*h-8)-targetHeight
        img.draw(in:CGRect(x:x,y:y,width:targetWidth,height:targetHeight))
    }
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using:.png,properties:[:])!.write(to:input.appendingPathComponent("sheet\(i/(cols*rows)).png"))
}
