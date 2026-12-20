import AppKit
import SwiftUI
import AVFoundation
import FoxletCore

struct CaptureView:View {
    @Environment(Workspace.self) var app
    let tool:Tool
    @State private var mode:CaptureMode = .selection
    var c:CaptureService { app.capture }
    var body:some View {
        switch tool {
        case .screenshot,.record:
            if let start = c.recordStart {
                Surface(tint:.rose) {
                    VStack(spacing:12) {
                        Label("Recording screen",systemImage:"record.circle").font(.ui(14,.semibold)).foregroundStyle(Color.rose)
                        Text(Countdown.clock(Int(app.time.timeIntervalSince(start)))).font(.rounded(43,.semibold)).monospacedDigit()
                        ActionButton(c.stopping ? "Saving…" : "Stop & save","stop.fill",tint:.rose) { c.stopRecording() }.disabled(c.stopping)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            } else { capture }
        case .picker: colorPicker
        case .measure:
            Surface(tint:.sky) {
                PromptView("ruler","Measure on screen","Drag a rectangle to see its size in points and pixels. Release to copy the pixel dimensions, or press Esc to cancel.",tint:.sky,button:"Start measuring") {
                    c.measure()
                }
            }
        case .mirror:
            Surface(9,tint:.sky) {
                if let session = c.mirror {
                    ZStack(alignment:.bottom) {
                        MirrorPreview(session:session).clipShape(RoundedRectangle(cornerRadius:13))
                        ActionButton("Stop camera","video.slash.fill",tint:.white,small:true) { c.stopMirror() }.padding(9)
                    }
                } else {
                    PromptView("web.camera","Camera mirror",c.cameraError ?? "Preview your camera below the menu bar. Nothing is recorded, and the camera stops when you leave this page.",
                               tint:.sky,button:c.mirrorStarting ? "Opening…" : "Start camera") { c.startMirror() }
                }
            }
        default: EmptyView()
        }
    }
    var capture:some View {
        @Bindable var camera = app.capture
        let photo = tool == .screenshot
        return HStack(spacing:10) {
            Surface(12,tint:photo ? .sky : .rose) {
                VStack(spacing:10) {
                    HStack(spacing:7) {
                        ForEach(CaptureMode.allCases,id:\.self) { m in
                            let color = photo ? Color.sky : .rose
                            Button { mode = m } label: {
                                VStack(spacing:9) {
                                    Image(systemName:m == .selection ? "viewfinder" : m == .window ? "macwindow" : "display")
                                        .font(.ui(22,.medium))
                                    Text(m.rawValue).font(.ui(12,.semibold))
                                }.foregroundStyle(mode == m ? color : .subtle)
                                    .frame(maxWidth:.infinity).frame(height:85).rowWash(true,mode == m ? color : .gray,radius:12)
                            }.buttonStyle(HoverButton(radius:12))
                        }
                    }
                    Text(photo ? "Saved as PNG in Captures." : "Saved as MP4. Click the red timer for controls.")
                        .font(.ui(11.5,.regular)).foregroundStyle(Color.subtle).lineLimit(2)
                    Spacer(minLength:0)
                    ActionButton(c.preparing ? "Preparing…" : photo ? "Take screenshot" : c.renderingGIF ? "Making GIF…" : "Start recording",
                                 photo ? "camera.viewfinder" : "record.circle",tint:photo ? .sky : .rose) {
                        if photo { c.screenshot(mode) } else { c.record(mode) }
                    }.disabled(c.preparing || (!photo && c.renderingGIF))
                }.padding(.vertical,5)
            }.frame(width:362)
            Surface(15) {
                VStack(alignment:.leading,spacing:photo ? 10 : 6) {
                    SectionLabel("Options","slider.horizontal.3")
                    if photo {
                        SwitchRow("Copy image after saving",value:$camera.screenshotCopy)
                        HStack {
                            Text("Delay")
                            Spacer()
                            ChipMenu(title:c.screenshotDelay == 0 ? "None" : "\(c.screenshotDelay) seconds") {
                                ForEach([0,3,5,10],id:\.self) { n in
                                    Button(n == 0 ? "None" : "\(n) seconds") { c.screenshotDelay = n }
                                }
                            }
                        }
                    } else {
                        SwitchRow("Include system audio",value:$camera.includeSound)
                        SwitchRow("Show pointer",value:$camera.showPointer)
                        SwitchRow("Also save a GIF of the first 10s",value:$camera.saveGIF)
                    }
                    Divider()
                    Text(c.screenIssue ?? "macOS may request Screen Recording access when you start a capture.")
                        .font(.ui(11.5,.regular)).foregroundStyle(c.screenIssue == nil ? Color.subtle : .rose).lineLimit(3)
                    Spacer(minLength:0)
                    ActionButton("View captures","photo.on.rectangle",small:true) { app.navigate(.captures) }
                }
            }
        }
    }
    var colorPicker:some View {
        HStack(spacing:10) {
            Surface(12,tint:.lilac) {
                PromptView("eyedropper.halffull","Pick a screen color","Click a pixel to copy it and add it to your palette.",tint:.lilac,button:"Open eyedropper") { c.pickColor() }
            }
            Surface {
                VStack(alignment:.leading,spacing:13) {
                    SectionLabel("Copy as","paintpalette",color:.lilac)
                    HStack {
                        ForEach(["HEX","RGB","HSL"],id:\.self) { f in
                            FilterChip(f,selected:app.prefs.colorFormat == f,tint:.lilac) { app.prefs.colorFormat = f }
                        }
                    }
                    if let last = app.data.palette.first {
                        HStack {
                            RoundedRectangle(cornerRadius:10).fill(Color(hex:last)).frame(width:49,height:42)
                            Text(c.formatted(last)).font(.code(13))
                            Spacer()
                            IconButton("doc.on.doc","Copy color") { app.copy(c.formatted(last)) }
                        }
                    } else { Text("Recent picks appear here.").foregroundStyle(Color.subtle) }
                    Spacer()
                    ActionButton("Open palette","paintpalette.fill",small:true) { app.openTool(.palette) }
                }
            }.frame(width:312)
        }
    }
}

final class PreviewHost:NSView {
    var preview:AVCaptureVideoPreviewLayer?
    override func layout() { super.layout(); preview?.frame = bounds }
}
struct MirrorPreview:NSViewRepresentable {
    let session:AVCaptureSession
    func makeNSView(context:Context) -> PreviewHost {
        let v = PreviewHost()
        v.wantsLayer = true
        let layer = AVCaptureVideoPreviewLayer(session:session)
        layer.videoGravity = .resizeAspectFill
        if let connection = layer.connection,connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        v.layer?.addSublayer(layer); v.preview = layer
        return v
    }
    func updateNSView(_ nsView:PreviewHost,context:Context) { nsView.preview?.frame = nsView.bounds }
}

struct PaletteView:View {
    @Environment(Workspace.self) var app
    @State private var a = "#FFAD78"
    @State private var b = "#111115"
    @State private var foreground = true
    var body:some View {
        let fg = RGB(hex:a), bg = RGB(hex:b)
        HStack(spacing:10) {
            Surface(14,tint:.lilac) {
                VStack(alignment:.leading,spacing:10) {
                    HStack {
                        SectionLabel("Saved colors","paintpalette.fill",color:.lilac)
                        Spacer()
                        ActionButton("Pick","eyedropper",tint:.lilac,small:true) { app.capture.pickColor() }
                    }
                    if app.data.palette.isEmpty {
                        Text("Pick a screen color or save a hex value from the contrast check.")
                            .foregroundStyle(Color.subtle).font(.ui(12.5,.regular)).fixedSize(horizontal:false,vertical:true)
                            .padding(.top,10)
                        Spacer()
                    } else {
                        ScrollView {
                            LazyVStack(spacing:5) {
                                ForEach(app.data.palette,id:\.self) { hex in
                                    HStack {
                                        Button {
                                            if foreground { a = hex } else { b = hex }
                                        } label: {
                                            HStack(spacing:9) {
                                                RoundedRectangle(cornerRadius:9).fill(Color(hex:hex)).frame(width:36,height:31)
                                                Text(app.capture.formatted(hex)).font(.code(11.5,.medium)).lineLimit(1)
                                                Spacer(minLength:0)
                                            }.frame(height:36)
                                        }.buttonStyle(HoverButton())
                                        IconButton("doc.on.doc","Copy color",size:24) { app.copy(app.capture.formatted(hex)) }
                                        IconButton("xmark","Remove color",size:22) { app.data.palette.removeAll { $0 == hex } }
                                    }
                                }
                            }
                        }
                    }
                    HStack {
                        ForEach(["HEX","RGB","HSL"],id:\.self) { f in
                            FilterChip(f,selected:app.prefs.colorFormat == f,tint:.lilac) { app.prefs.colorFormat = f }
                        }
                    }
                }
            }.frame(width:311)
            Surface(14) {
                VStack(alignment:.leading,spacing:9) {
                    HStack {
                        SectionLabel("Contrast check","circle.lefthalf.filled")
                        Spacer()
                        IconButton("arrow.left.arrow.right","Swap colors",size:24) { let t = a; a = b; b = t }
                    }
                    HStack(spacing:9) {
                        colorField("Text",value:$a,active:true)
                        colorField("Background",value:$b,active:false)
                    }
                    if let fg,let bg {
                        let ratio = fg.contrast(bg)
                        HStack {
                            Text("Aa").font(.rounded(37,.bold))
                            Spacer()
                            Text("Sample text").font(.ui(15,.medium))
                        }.foregroundStyle(Color(hex:fg.hex)).padding(.horizontal,16).frame(height:73)
                            .background(Color(hex:bg.hex),in:RoundedRectangle(cornerRadius:13)).lineBorder(radius:13)
                        HStack {
                            Text(String(format:"%.2f ∶ 1",ratio)).font(.rounded(21,.bold))
                            Spacer()
                            Text(ratio >= 7 ? "AAA" : ratio >= 4.5 ? "AA" : ratio >= 3 ? "AA large text" : "Low contrast")
                                .font(.ui(12,.semibold)).foregroundStyle(ratio >= 4.5 ? Color.minty : .honey)
                        }
                    } else { Text("Use a 3- or 6-digit hex value.").foregroundStyle(Color.rose) }
                }
            }
        }.onAppear { if let first = app.data.palette.first { a = first } }
    }
    func colorField(_ label:String,value:Binding<String>,active:Bool) -> some View {
        VStack(alignment:.leading,spacing:5) {
            FilterChip(label,selected:foreground == active,tint:app.accent) { foreground = active }
            HStack(spacing:4) {
                InlineField(hint:"#FFAD78",text:value).onTapGesture { foreground = active }
                IconButton("plus","Save color",size:25) { app.data.addColor(value.wrappedValue) }.disabled(RGB(hex:value.wrappedValue) == nil)
            }
        }
    }
}
