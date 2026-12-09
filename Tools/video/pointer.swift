// pointer: draws an arrow pointer on one display and moves it on command, for recordings made
// while the real pointer stays with the person using the Mac. It never takes focus or clicks.
//   pointer <displayID>            then, one command per line on stdin:
//   at x y            jump there (global points, top-left origin)
//   move x y seconds  glide there, easing in and out
//   click             a ring at the tip
//   hide | show | quit
import AppKit
import QuartzCore

let displayID = CGDirectDisplayID(CommandLine.arguments.count > 1 ? UInt32(CommandLine.arguments[1]) ?? 0 : 0)
let bounds = CGDisplayBounds(displayID)   // global, top-left origin
let app = NSApplication.shared
app.setActivationPolicy(.accessory)

guard let screen = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID }) else {
    FileHandle.standardError.write("no such display\n".data(using: .utf8)!); exit(2)
}
let window = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
window.isOpaque = false
window.backgroundColor = .clear
window.hasShadow = false
window.ignoresMouseEvents = true
window.level = .screenSaver
window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
view.wantsLayer = true
window.contentView = view

let scale: CGFloat = 1.7
let arrow = NSCursor.arrow
let image = arrow.image
let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
let hot = CGPoint(x: arrow.hotSpot.x * scale, y: arrow.hotSpot.y * scale)
let pointer = CALayer()
var rect = CGRect(origin: .zero, size: CGSize(width: size.width * 2, height: size.height * 2))
pointer.contents = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
pointer.bounds = CGRect(origin: .zero, size: size)
pointer.contentsScale = 2
// The layer's anchor is the pointer's tip, so a position is where it points.
pointer.anchorPoint = CGPoint(x: hot.x / size.width, y: 1 - hot.y / size.height)
pointer.shadowOpacity = 0.25; pointer.shadowRadius = 3; pointer.shadowOffset = CGSize(width: 0, height: -2)
view.layer?.addSublayer(pointer)

func local(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x - bounds.minX, y: bounds.height - (y - bounds.minY)) }
var tip = local(bounds.midX, bounds.midY)
CATransaction.begin(); CATransaction.setDisableActions(true); pointer.position = tip; CATransaction.commit()
window.orderFrontRegardless()

func run(_ line: String) {
    let parts = line.split(separator: " ").map(String.init)
    guard let command = parts.first else { return }
    switch command {
    case "at", "move":
        guard parts.count >= 3, let x = Double(parts[1]), let y = Double(parts[2]) else { return }
        let seconds = command == "move" && parts.count > 3 ? Double(parts[3]) ?? 0.5 : 0
        let end = local(x, y)
        CATransaction.begin()
        CATransaction.setAnimationDuration(seconds)
        CATransaction.setDisableActions(seconds == 0)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.45, 0, 0.2, 1))
        pointer.position = end
        CATransaction.commit()
        tip = end
    case "click":
        let ring = CAShapeLayer()
        let r: CGFloat = 22
        ring.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r), transform: nil)
        ring.fillColor = NSColor(white: 0.08, alpha: 0.16).cgColor
        ring.strokeColor = NSColor(white: 0.08, alpha: 0.45).cgColor
        ring.lineWidth = 2
        ring.position = tip
        view.layer?.insertSublayer(ring, below: pointer)
        let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.35; grow.toValue = 1.15
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0
        let both = CAAnimationGroup(); both.animations = [grow, fade]; both.duration = 0.38
        both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        both.fillMode = .forwards; both.isRemovedOnCompletion = false
        ring.add(both, forKey: "click")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { ring.removeFromSuperlayer() }
        // The pointer dips as a press does.
        let dip = CAKeyframeAnimation(keyPath: "transform.scale"); dip.values = [1, 0.86, 1]; dip.duration = 0.22
        pointer.add(dip, forKey: "dip")
    case "hide": pointer.isHidden = true
    case "show": pointer.isHidden = false
    case "quit": exit(0)
    default: break
    }
}

let input = FileHandle.standardInput
var pending = Data()
input.readabilityHandler = { handle in
    let data = handle.availableData
    if data.isEmpty { DispatchQueue.main.async { exit(0) }; return }
    pending.append(data)
    while let newline = pending.firstIndex(of: 10) {
        let line = String(data: pending[pending.startIndex..<newline], encoding: .utf8) ?? ""
        pending.removeSubrange(pending.startIndex...newline)
        DispatchQueue.main.async { run(line) }
    }
}
app.run()
