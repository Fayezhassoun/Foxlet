import SwiftUI
import AppKit
import FoxletCore

struct StatsView:View {
    @Environment(Workspace.self) var app
    let tool:Tool
    var stats:SystemStats { app.stats }
    var body:some View {
        switch tool {
        case .speed:speed
        case .battery:power
        default:summary
        }
    }
    var summary:some View {
        VStack(spacing:10) {
            HStack(spacing:9) {
                MetricTile(title:"Processor",icon:"cpu",tint:.minty,value:stats.cpu.map { "\(Int(round($0*100)))%" } ?? "…",
                           subtitle:"\(ProcessInfo.processInfo.activeProcessorCount) active cores",fraction:stats.cpu ?? 0,history:stats.history)
                MetricTile(title:"Memory",icon:"memorychip",tint:.lilac,value:String(format:"%.1f GB",stats.ram),
                           subtitle:"Estimated · \(Int(stats.memory)) GB total",fraction:stats.ram/max(1,stats.memory))
                MetricTile(title:"Disk available",icon:"internaldrive",tint:.sky,value:String(format:"%.1f GB",stats.diskFree),
                           subtitle:"\(Int(stats.diskTotal)) GB volume",fraction:stats.diskFree/max(1,stats.diskTotal))
            }
            HStack {
                Text("Uptime  \(stats.uptime)").font(.ui(12)).foregroundStyle(Color.subtle)
                Spacer()
                ActionButton("Power","bolt",small:true) { app.openTool(.battery) }
                ActionButton("Speed test","speedometer",small:true) { app.openTool(.speed) }
            }
        }.onAppear { stats.refresh() }
    }
    var power:some View {
        @Bindable var p = app.prefs
        return HStack(spacing:10) {
            Surface(tint:.minty) {
                VStack(spacing:12) {
                    Image(systemName:stats.battery == nil ? "powerplug.fill" : stats.charging ? "battery.100percent.bolt" : "battery.\(((stats.battery ?? 0)+12)/25*25)percent")
                        .font(.ui(41)).foregroundStyle(Color.minty)
                    Text(stats.battery.map { "\($0)%" } ?? "AC power").font(.rounded(24,.bold))
                    Text(stats.battery == nil ? "No internal battery" : stats.charging ? "Charging" : stats.powerConnected ? "Power connected" : "On battery")
                        .foregroundStyle(Color.subtle)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.frame(width:289)
            Surface(18) {
                VStack(alignment:.leading,spacing:13) {
                    SectionLabel("Power status","bolt.fill",color:.minty)
                    if let m = stats.remaining, m > 0 {
                        Text("\(m/60)h \(m%60)m \(stats.charging ? "to full" : "remaining")").font(.rounded(18,.semibold))
                    }
                    if stats.battery != nil { SwitchRow("Show a low battery alert at 20%",value:$p.batteryAlert) }
                    else { Text("This Mac is running on external power. Battery alerts are available on Mac laptops.").font(.ui(13,.regular)).foregroundStyle(Color.subtle).fixedSize(horizontal:false,vertical:true) }
                    Spacer()
                    ActionButton(app.awake ? "Keep Awake is on" : "Keep Awake","cup.and.saucer.fill",small:true) { app.openTool(.awake) }
                }
            }
        }.onAppear { stats.refresh() }
    }
    var speed:some View {
        VStack(spacing:9) {
            HStack(spacing:9) {
                metric("Download",icon:"arrow.down.circle.fill",value:stats.result?.down,unit:"Mbps",tint:.sky)
                metric("Upload",icon:"arrow.up.circle.fill",value:stats.result?.up,unit:"Mbps",tint:.minty)
                metric("Idle latency",icon:"waveform.path.ecg",value:stats.result?.latency,unit:"ms",tint:.lilac)
            }
            HStack(spacing:9) {
                if stats.speedRunning { ProgressView().controlSize(.small) }
                Text(stats.issue ?? (stats.speedRunning ? "Measuring the connection…" : "Uses Apple’s networkQuality test. This can transfer a lot of data."))
                    .font(.ui(12)).foregroundStyle(stats.issue == nil ? Color.subtle : .rose).lineLimit(2)
                Spacer()
                ActionButton(stats.speedRunning ? "Cancel" : "Run test",stats.speedRunning ? "xmark" : "play.fill",tint:app.accent) {
                    if stats.speedRunning { stats.cancelSpeed() } else { stats.testSpeed() }
                }
            }
        }
    }
    func metric(_ title:String,icon:String,value:Double?,unit:String,tint:Color) -> some View {
        Surface(13,tint:tint) {
            VStack(spacing:9) {
                Image(systemName:icon).font(.ui(21,.medium)).foregroundStyle(tint)
                Text(title).font(.ui(12)).foregroundStyle(Color.subtle)
                Text(value.map { String(format:"%.1f",$0) } ?? "—").font(.rounded(27,.semibold)).monospacedDigit()
                Text(unit).font(.ui(11)).foregroundStyle(Color.faint)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
    }
}
struct MetricTile:View {
    var title:String
    var icon:String
    var tint:Color
    var value:String
    var subtitle:String
    var fraction:Double
    var history:[Double] = []
    var body:some View {
        Surface(15,tint:tint) {
            VStack(alignment:.leading,spacing:9) {
                SectionLabel(title,icon,color:tint)
                Text(value).font(.rounded(29,.bold)).monospacedDigit()
                Text(subtitle).font(.ui(11)).foregroundStyle(Color.subtle)
                Spacer()
                if history.count > 1 {
                    Canvas { ctx,size in
                        var path = Path()
                        for (i,p) in history.enumerated() {
                            let point = CGPoint(x:Double(i)/Double(history.count-1)*size.width,y:size.height*(1-p))
                            if i == 0 { path.move(to:point) } else { path.addLine(to:point) }
                        }
                        ctx.stroke(path,with:.color(tint),style:.init(lineWidth:2,lineCap:.round,lineJoin:.round))
                        path.addLine(to:CGPoint(x:size.width,y:size.height)); path.addLine(to:CGPoint(x:0,y:size.height))
                        path.closeSubpath()
                        ctx.fill(path,with:.linearGradient(Gradient(colors:[tint.opacity(0.6),tint.opacity(0.05)]),startPoint:.zero,endPoint:.init(x:0,y:size.height)))
                    }.frame(height:42)
                } else {
                    HStack(alignment:.bottom,spacing:3) {
                        ForEach(0..<24,id:\.self) { i in
                            Capsule().fill(Double(i)/24 < fraction ? tint : .white.opacity(0.115)).frame(height:9+CGFloat(i)*0.82)
                        }
                    }
                }
            }
        }
    }
}
