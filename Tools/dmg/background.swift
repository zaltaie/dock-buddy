// Draws the DMG window's background: <folder>/background.png (1x) and background@2x.png.
//   swiftc Tools/dmg/background.swift -o build/dmgtools/background && build/dmgtools/background <folder>
// make-dmg.sh does this on every build, so the art is never stale and no picture is checked in.
// The window is 660 x 400 pt. Finder puts the icons' centres at the points in settings.py
// (`app` and `applications` below must match them) and their names just under them, in black in
// light mode and white in dark mode. So the band under the icons is one burnt orange,
// #C8500A, that both read on: 4.6:1 against black and against white.
import AppKit
import CoreText

let size = CGSize(width: 660, height: 400)
let app = CGPoint(x: 180, y: 205)            // settings.py: icon_locations["Dock Buddy.app"]
let applications = CGPoint(x: 480, y: 205)   // settings.py: icon_locations["Applications"]
let labelBand = 262.0...306.0                // where the names sit: flat #C8500A, no glow

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// The icon's own colours (sampled from Documentation/media/icon.png).
let cardBlue = rgb(0x5289F7), cardYellow = rgb(0xF7CB54), cardPink = rgb(0xEC5C8B)

func render(scale: CGFloat, to url: URL) {
    let w = Int(size.width * scale), h = Int(size.height * scale)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    // Draw in points with the origin at the top left, as Finder's icon positions are.
    ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: scale, y: -scale)

    // 1. One orange, top to bottom: the brand orange above, deepening to the label band's
    //    burnt orange where the icons stand, and a step deeper under it.
    let stops: [(CGFloat, CGColor)] = [
        (0, rgb(0xF0611C)),                       // white title on it: 3.3:1
        (0.42, rgb(0xE85A18)),
        (labelBand.lowerBound / size.height, rgb(0xC8500A)),
        (labelBand.upperBound / size.height, rgb(0xC8500A)),
        (1, rgb(0xA9440A)),
    ]
    let base = CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
    ctx.drawLinearGradient(base, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])

    // 2. A soft pool of light behind each icon, gone before the label band.
    for centre in [app, applications] {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 0, width: size.width, height: labelBand.lowerBound))
        let glow = CGGradient(colorsSpace: space,
                              colors: [rgb(0xFFD9B0, 0.55), rgb(0xFFB774, 0.28), rgb(0xFF9A48, 0)] as CFArray,
                              locations: [0, 0.55, 1])!
        let c = CGPoint(x: centre.x, y: centre.y - 14)
        ctx.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: 104, options: [])
        ctx.restoreGState()
    }
    // Fade the pools into the band rather than cutting them off.
    let fade = CGGradient(colorsSpace: space, colors: [rgb(0xC8500A, 0), rgb(0xC8500A, 1)] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: labelBand.lowerBound - 30),
                           end: CGPoint(x: 0, y: labelBand.lowerBound), options: [])

    // 3. Fine grain: the same monochrome noise on every pixel, ±3 levels.
    if let data = ctx.data?.assumingMemoryBound(to: UInt8.self) {
        var seed: UInt64 = 0x00D0_CB0D_D1E5   // fixed, so the art is the same on every run
        for i in 0..<(w * h) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let a = Int(seed >> 59), b = Int(seed >> 54 & 0x1F)   // two 0...31 draws: a soft bell
            let d = (a + b - 31) / 10                              // -3...3
            for c in 0..<3 {
                let p = i * 4 + c
                data[p] = UInt8(clamping: Int(data[p]) + d)
            }
        }
    }

    // 4. The arrow: three of the icon's tucked cards, tipping as they go, then a white arrow
    //    to Applications. Each card has a thin white edge so pink and blue hold on orange.
    let mid = (app.x + applications.x) / 2, y = app.y
    for (i, (colour, turn)) in zip([cardBlue, cardYellow, cardPink], [-14.0, -5.0, 6.0]).enumerated() {
        let side = 9 + CGFloat(i) * 1.5
        let r = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
        let corner = side * 0.28
        ctx.saveGState()
        ctx.translateBy(x: mid - 50 + CGFloat(i) * 18, y: y)
        ctx.rotate(by: turn * .pi / 180)
        ctx.addPath(CGPath(roundedRect: r.insetBy(dx: -1.25, dy: -1.25), cornerWidth: corner + 1.25,
                           cornerHeight: corner + 1.25, transform: nil))
        ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.setFillColor(colour); ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.setStrokeColor(rgb(0xFFFFFF)); ctx.setLineWidth(9); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    let tip = CGPoint(x: mid + 50, y: y)
    ctx.move(to: CGPoint(x: mid + 8, y: y)); ctx.addLine(to: CGPoint(x: tip.x - 2, y: y))
    ctx.move(to: CGPoint(x: tip.x - 15, y: y - 15)); ctx.addLine(to: tip); ctx.addLine(to: CGPoint(x: tip.x - 15, y: y + 15))
    ctx.strokePath()

    // 5. The words.
    func text(_ string: String, points: CGFloat, weight: NSFont.Weight, centreY: CGFloat) {
        let font = NSFont.systemFont(ofSize: points, weight: weight)
        let attributed = NSAttributedString(string: string, attributes: [
            .font: font, .foregroundColor: NSColor.white, .kern: -0.2,
        ])
        let line = CTLineCreateWithAttributedString(attributed)
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let baseline = centreY + (font.capHeight / 2)
        ctx.saveGState()
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: (size.width - width) / 2, y: baseline)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
    text("Drag Dock Buddy to Applications", points: 22, weight: .semibold, centreY: 64)
    // Above the bottom 28 pt, which Finder's path bar covers for people who keep it on.
    text("Then open it from Applications.", points: 13, weight: .medium, centreY: 346)

    let image = ctx.makeImage()!
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    let dpi = 72 * scale
    CGImageDestinationAddImage(dest, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { fatalError("couldn't write \(url.path)") }
    print("Wrote \(url.path) (\(w) x \(h))")
}

guard let path = CommandLine.arguments.dropFirst().first else { print("background <folder>"); exit(1) }
let folder = URL(fileURLWithPath: path)
render(scale: 1, to: folder.appendingPathComponent("background.png"))
render(scale: 2, to: folder.appendingPathComponent("background@2x.png"))
