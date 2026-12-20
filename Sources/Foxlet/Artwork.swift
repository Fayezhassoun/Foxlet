import SwiftUI

/// The app mark is drawn from the same curves in the menu, the window and the app icon.
struct FoxMark: View {
    var asleep = false
    var mono = false
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x:size.width/100,y:size.height/100)
            let orange = mono ? Color.white : Color(hex:"FF893B")
            let light = mono ? Color.white : Color(hex:"FFBE71")
            let cheek = mono ? Color.white : Color(hex:"FFF1CF")
            let dark = mono ? Color.black : Color(hex:"301630")
            var head = Path()
            head.move(to:CGPoint(x:6,y:6))
            head.addQuadCurve(to:CGPoint(x:39,y:24),control:CGPoint(x:23,y:7))
            head.addQuadCurve(to:CGPoint(x:61,y:24),control:CGPoint(x:50,y:21))
            head.addQuadCurve(to:CGPoint(x:94,y:6),control:CGPoint(x:77,y:7))
            head.addQuadCurve(to:CGPoint(x:90,y:47),control:CGPoint(x:99,y:31))
            head.addLine(to:CGPoint(x:99,y:62))
            head.addQuadCurve(to:CGPoint(x:50,y:95),control:CGPoint(x:70,y:88))
            head.addQuadCurve(to:CGPoint(x:1,y:62),control:CGPoint(x:30,y:88))
            head.addLine(to:CGPoint(x:10,y:47))
            head.addQuadCurve(to:CGPoint(x:6,y:6),control:CGPoint(x:1,y:31))
            head.closeSubpath()
            context.fill(head,with:.linearGradient(Gradient(colors:[light,orange,mono ? light : Color(hex:"ED5027")]),startPoint:CGPoint(x:50,y:10),endPoint:CGPoint(x:50,y:90)))
            // A status item's template image uses alpha only. Cut holes for the face.
            if mono { context.blendMode = .destinationOut }
            for flip in [false,true] {
                var ctx = context
                if flip { ctx.translateBy(x:100,y:0); ctx.scaleBy(x:-1,y:1) }
                func shape(_ points: [(Double,Double)], _ c: Color) {
                    var path = Path()
                    for point in points {
                        if path.isEmpty { path.move(to:.init(x:point.0,y:point.1)) }
                        else { path.addLine(to:.init(x:point.0,y:point.1)) }
                    }
                    path.closeSubpath(); ctx.fill(path,with:.color(c))
                }
                shape([(14,16),(33,29),(18,41)], mono ? .black : Color(hex:"9B3526"))
                var patch = Path()
                patch.move(to:.init(x:2,y:62))
                patch.addQuadCurve(to:.init(x:50.5,y:79),control:.init(x:31,y:56))
                patch.addLine(to:.init(x:50.5,y:95))
                patch.addQuadCurve(to:.init(x:2,y:62),control:.init(x:22,y:81))
                if !mono { ctx.fill(patch,with:.color(cheek)) }
                if asleep {
                    var line = Path()
                    line.move(to:.init(x:23,y:54)); line.addQuadCurve(to:.init(x:36,y:54),control:.init(x:30,y:65))
                    ctx.stroke(line,with:.color(dark),style:.init(lineWidth:4,lineCap:.round))
                } else {
                    ctx.fill(Path(ellipseIn:.init(x:25,y:46,width:10,height:14)),with:.color(dark))
                    if !mono { ctx.fill(Path(ellipseIn:.init(x:27,y:47,width:3,height:3)),with:.color(.white)) }
                }
            }
            var nose = Path()
            nose.move(to:.init(x:44,y:72))
            nose.addQuadCurve(to:.init(x:56,y:72),control:.init(x:50,y:69))
            nose.addQuadCurve(to:.init(x:50,y:80),control:.init(x:59,y:76))
            nose.addQuadCurve(to:.init(x:44,y:72),control:.init(x:41,y:76))
            context.fill(nose,with:.color(dark))
        }
        .aspectRatio(1,contentMode:.fit)
        .accessibilityHidden(true)
    }
}

/// A tiny mountain print, rendered as vectors at the current backing scale.
struct Dusk: View {
    var progress: Double = 0
    var body: some View {
        Canvas { context, size in
            let w = 300.0, h = 174.0
            context.scaleBy(x:size.width/w,y:size.height/h)
            func point(_ x:Double,_ y:Double) -> CGPoint { .init(x:x,y:y) }
            func poly(_ values:[(Double,Double)]) -> Path {
                var p = Path()
                for v in values {
                    if p.isEmpty { p.move(to: point(v.0,v.1)) } else { p.addLine(to:point(v.0,v.1)) }
                }
                p.closeSubpath(); return p
            }
            func mountain(_ values:[(Double,Double)], _ a:String, _ b:String, _ top:Double) {
                let path = poly(values + [(310,180),(-5,180)])
                context.fill(path,with:.linearGradient(Gradient(colors:[Color(hex:a),Color(hex:b)]),startPoint:point(180,top),endPoint:point(140,173)))
            }
            let sky = Gradient(stops:[
                .init(color:Color(hex:"31284C"),location:0),
                .init(color:Color(hex:"95507D"),location:0.32),
                .init(color:Color(hex:"F08874"),location:0.58),
                .init(color:Color(hex:"FFCB81"),location:0.76),
                .init(color:Color(hex:"EC6862"),location:1)
            ])
            let rect = Path(CGRect(x:0,y:0,width:w,height:h))
            context.fill(rect,with:.linearGradient(sky,startPoint:point(165,-4),endPoint:point(208,136)))
            let spot = point(218,61+progress*28)
            context.fill(rect,with:.radialGradient(Gradient(colors:[Color(hex:"FFDC91").opacity(0.9),Color(hex:"FF9460").opacity(0.47),.clear]),center:spot,startRadius:5,endRadius:96))
            var seed: UInt64 = 3485
            func random() -> Double {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return Double(seed >> 40)/16777216.0
            }
            for _ in 0..<72 {
                let x = random()*w, y = random()*69, d = 0.38 + random()*1.25
                context.fill(Path(ellipseIn:CGRect(x:x,y:y,width:d,height:d)),with:.color(.white.opacity((0.2+random()*0.8)*(1-y/78))))
            }
            for (x,y) in [(176.0,21.0),(260,32),(148,43),(229,14)] {
                let star = poly([(x,y-2.6),(x+0.55,y-0.5),(x+2.2,y),(x+0.55,y+0.5),(x,y+2.6),(x-0.55,y+0.5),(x-2.2,y),(x-0.55,y-0.5)])
                context.fill(star,with:.color(Color(hex:"FFE3BE").opacity(0.85)))
            }
            context.fill(Path(ellipseIn:.init(x:spot.x-21,y:spot.y-21,width:42,height:42)),with:.linearGradient(Gradient(colors:[Color(hex:"FFF6CE"),Color(hex:"FFD38D")]),startPoint:point(218,40),endPoint:point(218,85)))
            for i in 0..<14 {
                let x = 138+random()*162, y = 44+random()*56, l = random()*40+4
                context.fill(poly([(x,y),(x+l*0.6,y-Double(i%3)*0.7),(x+l,y),(x+l*0.45,y+0.8)]),with:.color(Color(hex:"FFE2B0").opacity(0.38)))
            }
            mountain([(-5,60),(50,69),(90,72),(117,83),(139,74),(153,80),(182,63),(191,74),(199,71),(212,82),(234,85),(256,68),(267,74),(290,56),(310,60)],"B45E78","F88967",64)
            context.fill(poly([(154,80),(182,63),(171,76),(176,75),(158,88)]),with:.color(Color(hex:"E78F89")))
            mountain([(-5,78),(42,71),(76,77),(108,73),(128,82),(147,78),(171,93),(187,90),(205,96),(230,89),(246,91),(284,70),(312,74)],"77456F","DA6A73",72)
            mountain([(-5,75),(37,71),(78,83),(85,79),(117,92),(154,100),(165,96),(184,104),(218,109),(236,103),(260,97),(306,75)],"54305D","9D4F76",78)
            func pine(_ x:Double,_ ground:Double,_ size:Double,_ c:Color) {
                var p = Path()
                p.addRect(.init(x:x-size*0.019,y:ground-size*0.82,width:size*0.04,height:size*0.83))
                for j in 0..<6 {
                    let tier = Double(j)
                    let radius = size*(0.058+tier*0.022)
                    let y = ground-size+size*(0.22+tier*0.128)
                    p.addPath(poly([(x,y-size*(0.23+tier*0.011)),(x-radius*0.63,y-size*0.08),(x-radius*0.5,y-size*0.09),(x-radius,y),(x,y-size*0.03),(x+radius,y),(x+radius*0.6,y-size*0.09),(x+radius*0.77,y-size*0.07)]))
                }
                context.fill(p,with:.color(c))
            }
            for i in 0..<123 {
                let x = 98 + Double(i)*1.7
                let base = 121-abs(202-x)*0.3 + sin(x*0.13)*2
                pine(x,base+8,random()*14+6,Color(hex:"4A2C59"))
            }
            mountain([(-5,91),(126,97),(174,115),(202,120),(232,111),(275,98),(310,83)],"4A2C59","41214B",110)
            let near = Color(hex:"201930")
            for i in 0..<54 {
                let x = 106+Double(i)*3.9
                pine(x,159-abs(194-x)*0.32,random()*26+11,Color(hex:"302043"))
            }
            for (x,y,s) in [(293.0,112.0,84.0),(276,117,54),(305,123,107),(159,151,46),(173,160,29),(140,153,67),(263,128,26)] {
                pine(x,y,s,near)
            }
            mountain([(-4,111),(123,119),(155,137),(174,150),(201,158),(221,160),(214,148),(223,143),(211,140),(205,132),(225,128),(249,126),(263,115),(310,105)],"201930","12121E",116)
            context.fill(poly([(205,132),(228,127),(252,124),(264,115),(251,129),(218,134)]),with:.color(Color(hex:"563050")))
            // The lookout fox, with a white-tipped tail.
            var tail = Path()
            tail.move(to:point(242,117))
            tail.addCurve(to:point(268,123),control1:point(253,105),control2:point(256,126))
            tail.addCurve(to:point(240,124),control1:point(260,131),control2:point(249,125))
            context.fill(tail,with:.color(Color(hex:"E86537")))
            context.fill(poly([(259,121),(268,123),(262,126),(257,126),(259,124),(256,123)]),with:.color(Color(hex:"FFE2AC")))
            context.fill(poly([(227,128),(231,122),(230,110),(228,106),(221,103),(226,100),(228,91),(233,97),(240,92),(239,103),(247,116),(246,124),(241,126)]),with:.linearGradient(Gradient(colors:[Color(hex:"FFB958"),Color(hex:"F97635"),Color(hex:"AD3332")]),startPoint:point(228,98),endPoint:point(246,126)))
            context.fill(poly([(222,103),(232,104),(235,101),(233,109),(232,119),(229,110)]),with:.color(Color(hex:"FFE7BB")))
            context.fill(poly([(237,101),(234,99),(239,94)]),with:.color(Color(hex:"542439")))
            context.fill(Path(ellipseIn:.init(x:227,y:100,width:1.75,height:1.75)),with:.color(near))
            context.fill(poly([(220,103),(223,102),(222,104)]),with:.color(near))
            context.fill(rect,with:.linearGradient(Gradient(stops:[.init(color:Color(hex:"100F22").opacity(0.92),location:0),.init(color:Color(hex:"16112A").opacity(0.75),location:0.30),.init(color:.clear,location:0.66)]),startPoint:point(0,0),endPoint:point(300,0)))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
