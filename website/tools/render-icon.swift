// Renders app icons the way the Dock draws them, as square PNGs.
// Usage: swift render-icon.swift <outDir> <pixels> name=/path/to/App.app ...
import AppKit

let args = CommandLine.arguments
let out = URL(fileURLWithPath: args[1])
let px = Int(args[2])!
for pair in args.dropFirst(3) {
    let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
    let (name, path) = (parts[0], parts[1])
    let image: NSImage
    if path.hasSuffix(".icns") {
        guard let i = NSImage(contentsOfFile: path) else { print("missing \(path)"); continue }
        image = i
    } else {
        guard FileManager.default.fileExists(atPath: path) else { print("missing \(path)"); continue }
        image = NSWorkspace.shared.icon(forFile: path)
    }
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
    rep.size = NSSize(width: px, height: px)
    NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("\(name).png"))
    print("ok \(name)")
}
