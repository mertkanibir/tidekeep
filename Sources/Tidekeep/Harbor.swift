import SwiftUI

/// The panorama is drawn in a fixed design space. The tower and sun stay round
/// when the dashboard changes width. Only the moving layer ticks.
struct Harbor: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("animateWater") private var animate = true
    var isScanning = false
    private var night: Bool { scheme == .dark }
    var body: some View {
        ZStack {
            Canvas { context, size in
                Maritime.draw(&context, size: size, dark: night)
            }
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduce || !animate || phase != .active)) { time in
                Canvas { context, size in
                    let seconds = time.date.timeIntervalSinceReferenceDate
                    Maritime.motion(&context, size: size, dark: night,
                                    time: reduce || !animate ? 6 : seconds, scanning: isScanning)
                }
            }
            LinearGradient(stops: [
                .init(color: Color(hex: 0x082147).opacity(0.97), location: 0),
                .init(color: Color(hex: 0x0a3157).opacity(0.84), location: 0.32),
                .init(color: Color(hex: 0x0a3157).opacity(0.28), location: 0.54),
                .init(color: .clear, location: 0.69)
            ], startPoint: .leading, endPoint: .trailing)
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

private enum Maritime {
    static func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
    static func shape(_ xy: [Double]) -> Path {
        var path = Path()
        path.move(to: pt(xy[0], xy[1]))
        for i in stride(from: 2, to: xy.count, by: 2) { path.addLine(to: pt(xy[i], xy[i+1])) }
        path.closeSubpath()
        return path
    }

    static func layout(_ c: inout GraphicsContext, _ size: CGSize) {
        let s = size.height / 254
        c.translateBy(x: size.width * 0.815 - 749 * s, y: 0)
        c.scaleBy(x: s, y: s)
    }

    static func draw(_ c: inout GraphicsContext, size: CGSize, dark: Bool) {
        layout(&c, size)
        func tint(_ light: UInt32, _ night: UInt32) -> Color { Color(hex: dark ? night : light) }
        let bounds = CGRect(x: -1200, y: 0, width: 3600, height: 254)
        let sky = Gradient(colors: [tint(0x3c96cc,0x0a163c), tint(0x84cddb,0x173a70),
                                    tint(0xffd394,0x777abc), tint(0xff9867,0xd79683)])
        c.fill(Path(bounds), with: .linearGradient(sky, startPoint: pt(660,-14), endPoint: pt(660,166)))
        let sun = pt(623, 105)
        let light = tint(0xffde8f,0x9aabff)
        c.fill(Path(bounds), with: .radialGradient(Gradient(colors:[light.opacity(0.82),.clear]),
               center: sun, startRadius: 7, endRadius: 135))
        if dark {
            for i in 0..<76 {
                let x = 308 + Double((i * 491) % 670)
                let y = 5 + Double((i * 719) % 117)
                let d = i % 4 == 0 ? 1.85 : 1.1
                c.fill(Path(ellipseIn: CGRect(x:x,y:y,width:d,height:d)),with:.color(.white.opacity(0.68)))
            }
        }
        let diskRadius: Double = dark ? 21 : 36
        c.fill(Path(ellipseIn: CGRect(x:sun.x-diskRadius, y:sun.y-diskRadius,
                                      width:diskRadius*2,height:diskRadius*2)),
               with:.color(tint(0xfff8d1,0xfff4df)))
        // Long, wind-sheared clouds.
        for (x,y,w) in [(487.0,53.0,118.0),(786,48,151),(569,113,93),(666,74,58),(395,92,193)] {
            var cloud = Path()
            cloud.move(to: pt(x,y))
            cloud.addCurve(to:pt(x+w*0.53,y-5),control1:pt(x+w*0.18,y-1),control2:pt(x+w*0.35,y-13))
            cloud.addQuadCurve(to:pt(x+w,y-2),control:pt(x+w*0.76,y-9))
            cloud.closeSubpath()
            c.fill(cloud,with:.color(.white.opacity(dark ? 0.08 : 0.32)))
        }
        let far = tint(0x719abb,0x454e89)
        let mid = tint(0x2f749a,0x253e6c)
        let near = tint(0x185677,0x172c53)
        c.fill(shape([-1200,20,372,49,453,85,490,86,540,116,558,114,593,132,639,143,
                      683,116,707,112,779,88,826,97,907,43,955,67,2200,7,2200,169,-1200,169]),
               with:.color(far.opacity(0.68)))
        c.fill(shape([-1200,65,405,61,443,106,504,118,528,138,559,133,592,149,654,151,
                      687,138,730,114,789,131,869,83,885,89,950,70,2150,55,2150,169,-1200,169]),
               with:.color(mid.opacity(0.76)))
        c.fill(shape([-1200,31,368,70,396,93,422,93,479,126,527,141,561,156,670,155,
                      702,140,825,139,855,115,924,94,959,100,2000,80,2000,165,-1200,165]),with:.color(near))
        // The water changes hue with the sky, but remains dark behind the readout.
        let sea = Path(CGRect(x:-1200,y:157,width:3300,height:110))
        c.fill(sea,with:.linearGradient(Gradient(colors:[tint(0x57bfd0,0x677fba),tint(0x157ea5,0x265385),
                                                        tint(0x074570,0x102955)]),
                                       startPoint:pt(600,157),endPoint:pt(600,247)))
        c.fill(sea,with:.radialGradient(Gradient(colors:[light.opacity(0.83),.clear]),
                                       center:pt(623,150),startRadius:2,endRadius:91))
        for i in 0..<91 {
            let x = Double((i * 211) % 619) + 341
            let y = 160 + Double((i * 73) % 96)
            let w = Double((i * 43) % 87) + 6
            c.fill(shape([x,y,x+w,y,x+w*0.28,y+1.6]),with:.color(.white.opacity(i%3 == 0 ? 0.22 : 0.09)))
        }
        // A small fishing village beyond the headland.
        for i in 0..<10 {
            let x = 821 + Double((i*17) % 115)
            let y = 143 - Double((i*43) % 17)
            let w = 7 + Double(i%3)*2
            c.fill(shape([x,y,x+w/2,y-5,x+w,y,x+w,y+7,x,y+7]),with:.color(tint(0xe2ceb3,0x25486c)))
            c.fill(shape([x-1,y,x+w/2,y-6,x+w+1,y]),with:.color(tint(0xab6257,0x122744)))
            c.fill(Path(CGRect(x:x+2,y:y+2,width:2,height:3)),with:.color(Color(hex:0xffce7a)))
        }
        let headland = shape([653,182,666,167,677,167,679,158,704,153,709,144,749,140,767,144,810,139,
                              833,146,884,101,944,101,1800,100,1800,189,788,194,736,184,684,186])
        c.fill(headland,with:.linearGradient(Gradient(colors:[tint(0x336659,0x1a465f),tint(0x0c3653,0x102342)]),
                                              startPoint:pt(761,137),endPoint:pt(764,185)))
        c.fill(shape([653,182,669,166,681,165,681,157,706,152,710,144,749,140,730,149,694,160,688,174]),
               with:.color(tint(0xb49b64,0x606694)))
        c.fill(shape([685,184,696,175,699,163,713,158,717,170,741,175,746,159,768,152,
                      760,175,801,177,835,166,861,190,780,194]),with:.color(tint(0x0c324a,0x0e1d39)))
        for i in 0..<27 {
            let x = 786 + Double(i)*5.8
            let y = 150 - max(0,x-811)*0.28 + sin(Double(i)*2.9)*5
            let h = 9 + Double((i*17)%23)
            c.fill(shape([x-5,y,x,y-h,x+5,y,x+2,y-2,x+7,y+4,x-7,y+4]),
                   with:.color(tint(0x124849,0x0d273c)))
        }
        tower(&c,dark:dark)
        c.fill(shape([788,251,815,230,858,225,873,213,907,207,932,179,1800,127,1800,268,731,268]),
               with:.color(tint(0x082846,0x0c1a34)))
        for i in 0..<18 {
            let x = 865 + Double(i)*8
            let y = 234 - (x-860)*0.56 + sin(Double(i))*9
            let h = 28 + Double((i*13)%46)
            c.fill(shape([x-11,y,x,y-h,x+10,y,x+5,y-3,x+13,y+5,x-15,y+5]),
                   with:.color(tint(0x082846,0x0c1a34)))
        }
    }

    private static func tower(_ c: inout GraphicsContext, dark: Bool) {
        let navy = Color(hex:0x102940)
        func block(_ x: Double,_ y: Double,_ w: Double,_ h: Double,_ tint: Color) {
            c.fill(Path(CGRect(x:x,y:y,width:w,height:h)),with:.color(tint))
        }
        block(757,122,27,20,Color(hex:dark ? 0x586389 : 0xffdeb0))
        c.fill(shape([753,123,768,112,782,112,790,123]),with:.color(Color(hex:0x943f3e)))
        block(774,128,5,8,Color(hex:0xffc961))
        let base = shape([738,72,760,72,767,144,730,144])
        c.fill(base,with:.linearGradient(Gradient(colors:[Color(hex:0xffd992),Color(hex:0xfff4dd),
             Color(hex:dark ? 0x4c6295 : 0x8aaec2)]),startPoint:pt(733,109),endPoint:pt(760,109)))
        c.fill(shape([736,96,761,86,763,102,735,114]),
               with:.linearGradient(Gradient(colors:[Color(hex:0xff7455),Color(hex:0x9a3543)]),
                                    startPoint:pt(735,100),endPoint:pt(762,100)))
        block(742,118,4,8,navy)
        block(747,132,6,12,navy)
        block(735,141,31,4,navy)
        block(739,51,20,20,navy)
        block(742,55,14,13,Color(hex:0xffb944))
        block(748,56,2,11,Color(hex:0xfffaaf))
        block(733,70,32,4,navy)
        block(748,33,1.6,13,navy)
        c.fill(shape([735,52,749,40,763,52]),with:.color(Color(hex:0xdf513e)))
        block(735,51,28,2.5,navy)
        for i in 0..<5 { block(734+Double(i)*7.2,64,1,7,navy) }
        block(733,64,32,1,navy)
        if dark { c.fill(base,with:.color(navy.opacity(0.25))) }
    }

    static func motion(_ c: inout GraphicsContext, size: CGSize, dark: Bool, time: Double, scanning: Bool) {
        layout(&c, size)
        let beam = sin(time * (scanning ? 1.8 : 0.56))
        let offset = beam * 47
        let warm = Color(hex:0xffedab)
        c.fill(shape([749,58,439,-12+offset,439,80+offset,749,64]),
               with:.linearGradient(Gradient(colors:[warm.opacity(dark ? 0.74 : 0.51),.clear]),
                                    startPoint:pt(749,60),endPoint:pt(450,60+offset)))
        c.fill(Path(ellipseIn:CGRect(x:720,y:32,width:58,height:58)),
               with:.radialGradient(Gradient(colors:[.white,warm.opacity(0.68),.clear]),center:pt(749,61),
                                   startRadius:1,endRadius:dark ? 28 : 20))
        for i in 0..<25 {
            let k = Double(i)
            let x = 625 + sin(k*3.38) * k*1.1 + cos(time+k)*4
            let y = 157 + k*3.8
            let w = 9 + sin(time*1.6+k*0.8)*8 + k/2
            c.fill(shape([x-w,y,x+w,y,x+2,y+1.6]),with:.color(warm.opacity(0.48+0.23*sin(time+k))))
        }
        // A bobbing sloop and its reflection.
        let x = 519 + sin(time*0.16)*21
        let y = 193 + sin(time*1.36)*1.5
        c.fill(shape([x-16,y,x+15,y,x+10,y+4,x-12,y+4]),with:.color(Color(hex:0x133757)))
        c.fill(shape([x-1,y-3,x-1,y-34,x-14,y-4]),with:.color(Color(hex:0xffefcd)))
        c.fill(shape([x+1,y-3,x+1,y-30,x+12,y-4]),with:.color(Color(hex:0xff8861)))
        c.fill(shape([x-15,y+6,x+12,y+6,x,y+9]),with:.color(.white.opacity(0.4)))
        for i in 0..<5 {
            let v = Double(i)
            let bx = 539 + v*28 + sin(time*0.31+v)*9
            let by = 71 - sin(v*0.7)*26 + cos(time*0.83+v)*3
            let w = i == 1 ? 9.0 : 5.8
            let dy = sin(time*2+v)*2
            var bird = Path()
            bird.move(to:pt(bx-w,by+dy))
            bird.addQuadCurve(to:pt(bx,by+2),control:pt(bx-2,by-2))
            bird.addQuadCurve(to:pt(bx+w,by-2+dy),control:pt(bx+2,by-3))
            c.stroke(bird,with:.color(dark ? .white.opacity(0.65) : Color(hex:0x1c4462)),lineWidth:1.35)
        }
    }
}
