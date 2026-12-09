// Drives an app for screen recordings and end-to-end checks, through Accessibility.
// The commands in the first group never move the pointer, type, or bring the app to the front,
// so they are safe while someone is using the Mac. The second group posts real pointer events.
//   ui tree <pid> [maxDepth]            every element: role, labels, frame (global points)
//   ui find <pid> <text> [role] [nth]   "midX midY minX minY width height" of the nth element whose label contains text
//   ui actions <pid> <text>             each match's role, labels, accessibility actions and selected state
//   ui press <pid> <text> [role] [nth]  AXPress on that element
//   ui menu <pid> <Menu> <Item>         AXPress on a menu item (exit 5 when it's disabled)
//   ui close <pid>                      press each window's close button
//   ui setframe <pid> <x> <y> <w> <h>   move and size the app's first window
//   ui key <pid> <keycode> [cmd] [shift]  a key press posted to that app only, never to the front app
//   ui idle                             seconds since the person last touched mouse or keyboard
//
//   ui pos | warp <x> <y>               the real pointer's position; jump it there
//   ui move <x> <y> <seconds> [ex ey]   glide the real pointer there
//   ui click | down | up | drag <x> <y> <seconds>   real clicks and drags at the pointer
import ApplicationServices
import CoreGraphics
import Foundation

let argv = Array(CommandLine.arguments.dropFirst())
guard let command = argv.first else { print("ui tree|find|pos|idle|move|click|down|up|drag|warp|key"); exit(1) }

func pointer() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }

func post(_ type: CGEventType, _ p: CGPoint) {
    guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left) else { return }
    if type == .leftMouseDown || type == .leftMouseUp { e.setIntegerValueField(.mouseEventClickState, value: 1) }
    e.post(tap: .cghidEventTap)
}

/// Ease in and out, with a slight arc so the path isn't a ruler line.
func glide(to end: CGPoint, seconds: Double, type: CGEventType) {
    let start = pointer()
    let dx = end.x - start.x, dy = end.y - start.y
    let distance = (dx * dx + dy * dy).squareRoot()
    guard distance > 0.5 else { post(type, end); return }
    let bow = min(distance * 0.08, 28)
    let nx = -dy / distance, ny = dx / distance
    let steps = max(Int(seconds * 120), 2)
    for i in 1...steps {
        let t = Double(i) / Double(steps)
        let e = t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        let arc = sin(e * .pi) * bow
        post(type, CGPoint(x: start.x + dx * e + nx * arc, y: start.y + dy * e + ny * arc))
        usleep(UInt32(seconds / Double(steps) * 1_000_000))
    }
    post(type, end)
}

func attr<T>(_ element: AXUIElement, _ name: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value as? T
}

func frame(_ element: AXUIElement) -> CGRect? {
    var p: CFTypeRef?, s: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &p) == .success,
          AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &s) == .success else { return nil }
    var point = CGPoint.zero, size = CGSize.zero
    AXValueGetValue(p as! AXValue, .cgPoint, &point)
    AXValueGetValue(s as! AXValue, .cgSize, &size)
    return CGRect(origin: point, size: size)
}

struct Found { let role: String; let labels: [String]; let frame: CGRect; let depth: Int; let element: AXUIElement }

func walk(_ element: AXUIElement, depth: Int, max: Int, into out: inout [Found]) {
    let role: String = attr(element, kAXRoleAttribute) ?? "?"
    var labels: [String] = []
    for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute, kAXHelpAttribute] {
        if let s: String = attr(element, name), !s.isEmpty { labels.append(s) }
    }
    if let v: String = attr(element, kAXValueAttribute), !v.isEmpty { labels.append("=" + v) }
    if let f = frame(element) { out.append(Found(role: role, labels: labels, frame: f, depth: depth, element: element)) }
    guard depth < max else { return }
    let children: [AXUIElement] = attr(element, kAXChildrenAttribute) ?? []
    for child in children { walk(child, depth: depth + 1, max: max, into: &out) }
}

func elements(pid: pid_t, max: Int) -> [Found] {
    let app = AXUIElementCreateApplication(pid)
    var out: [Found] = []
    let windows: [AXUIElement] = attr(app, kAXWindowsAttribute) ?? []
    for window in windows { walk(window, depth: 0, max: max, into: &out) }
    // The menu bar extra (status item) hangs off the app, not a window.
    if let extras: AXUIElement = attr(app, "AXExtrasMenuBar") { walk(extras, depth: 0, max: max, into: &out) }
    return out
}

switch command {
case "tree":
    guard argv.count >= 2, let pid = pid_t(argv[1]) else { exit(1) }
    for e in elements(pid: pid, max: argv.count > 2 ? Int(argv[2]) ?? 40 : 40) {
        let f = e.frame
        print(String(repeating: " ", count: e.depth) + "\(e.role) \(e.labels) [\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))]")
    }
case "find":
    guard argv.count >= 3, let pid = pid_t(argv[1]) else { exit(1) }
    let text = argv[2].lowercased()
    let role = argv.count > 3 && argv[3] != "-" ? argv[3] : nil
    let nth = argv.count > 4 ? Int(argv[4]) ?? 0 : 0
    let hits = elements(pid: pid, max: 60).filter { e in
        (role == nil || e.role == role) && e.labels.contains { $0.lowercased().contains(text) } && e.frame.width > 0
    }
    guard hits.indices.contains(nth) else { FileHandle.standardError.write("not found: \(argv[2]) (\(hits.count) hits)\n".data(using: .utf8)!); exit(4) }
    let f = hits[nth].frame
    print(String(format: "%.1f %.1f %.0f %.0f %.0f %.0f", f.midX, f.midY, f.minX, f.minY, f.width, f.height))
case "actions":
    // ui actions <pid> <text>: each match's role, labels and the actions accessibility offers.
    guard argv.count >= 3, let pid = pid_t(argv[1]) else { exit(1) }
    let text = argv[2].lowercased()
    for e in elements(pid: pid, max: 60) where e.labels.contains(where: { $0.lowercased().contains(text) }) {
        var names: CFArray?
        AXUIElementCopyActionNames(e.element, &names)
        let selected: Bool? = attr(e.element, kAXSelectedAttribute)
        print(e.role, e.labels, (names as? [String]) ?? [], "selected:", selected as Any)
    }
case "close":
    // ui close <pid>: presses each window's close button through accessibility.
    guard argv.count >= 2, let pid = pid_t(argv[1]) else { exit(1) }
    let windows: [AXUIElement] = attr(AXUIElementCreateApplication(pid), kAXWindowsAttribute) ?? []
    for window in windows {
        var button: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &button) == .success {
            AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
        }
    }
    print(windows.count)
case "press":
    // ui press <pid> <text> [role|-] [nth]: presses a control through accessibility. The pointer
    // doesn't move and the app doesn't need to be in front.
    guard argv.count >= 3, let pid = pid_t(argv[1]) else { exit(1) }
    let text = argv[2].lowercased()
    let role = argv.count > 3 && argv[3] != "-" ? argv[3] : nil
    let nth = argv.count > 4 ? Int(argv[4]) ?? 0 : 0
    let hits = elements(pid: pid, max: 60).filter { e in
        (role == nil || e.role == role) && e.labels.contains { $0.lowercased().contains(text) } && e.frame.width > 0
    }
    guard hits.indices.contains(nth) else { FileHandle.standardError.write("not found: \(argv[2]) (\(hits.count) hits)\n".data(using: .utf8)!); exit(4) }
    exit(AXUIElementPerformAction(hits[nth].element, kAXPressAction as CFString) == .success ? 0 : 6)
case "menu":
    // ui menu <pid> <Menu> <Item>: presses a menu item without opening the menu. Exit 5 when it's disabled.
    guard argv.count >= 4, let pid = pid_t(argv[1]) else { exit(1) }
    let app = AXUIElementCreateApplication(pid)
    guard let bar: AXUIElement = attr(app, kAXMenuBarAttribute) else { exit(4) }
    let menus: [AXUIElement] = attr(bar, kAXChildrenAttribute) ?? []
    for m in menus {
        let title: String = attr(m, kAXTitleAttribute) ?? ""
        guard title == argv[2] else { continue }
        let subs: [AXUIElement] = attr(m, kAXChildrenAttribute) ?? []
        for sub in subs {
            let items: [AXUIElement] = attr(sub, kAXChildrenAttribute) ?? []
            for item in items {
                let name: String = attr(item, kAXTitleAttribute) ?? ""
                guard name == argv[3] else { continue }
                let enabled: Bool = attr(item, kAXEnabledAttribute) ?? true
                if !enabled { print("disabled"); exit(5) }
                exit(AXUIElementPerformAction(item, kAXPressAction as CFString) == .success ? 0 : 6)
            }
        }
    }
    FileHandle.standardError.write("no such menu item\n".data(using: .utf8)!)
    exit(4)
case "pos":
    let p = pointer(); print(String(format: "%.1f %.1f", p.x, p.y))
case "idle":
    let kinds: [CGEventType] = [.mouseMoved, .leftMouseDown, .keyDown, .scrollWheel, .leftMouseDragged, .rightMouseDown]
    let idle = kinds.map { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) }.min() ?? 0
    print(String(format: "%.1f", idle))
case "move", "drag":
    guard argv.count >= 4, let x = Double(argv[1]), let y = Double(argv[2]), let seconds = Double(argv[3]) else { exit(1) }
    if argv.count >= 6, let ex = Double(argv[4]), let ey = Double(argv[5]) {
        let p = pointer()
        if abs(p.x - ex) > 4 || abs(p.y - ey) > 4 { print("interference: pointer at \(p), expected \(ex),\(ey)"); exit(9) }
    }
    glide(to: CGPoint(x: x, y: y), seconds: seconds, type: command == "drag" ? .leftMouseDragged : .mouseMoved)
case "click":
    let p = pointer(); post(.leftMouseDown, p); usleep(70_000); post(.leftMouseUp, p)
case "down": post(.leftMouseDown, pointer())
case "up": post(.leftMouseUp, pointer())
case "warp":
    guard argv.count >= 3, let x = Double(argv[1]), let y = Double(argv[2]) else { exit(1) }
    CGWarpMouseCursorPosition(CGPoint(x: x, y: y))
case "key":
    // ui key <pid> <code> [cmd] [shift]: to that process only, never to whatever app is in front.
    guard argv.count >= 3, let target = pid_t(argv[1]), let code = UInt16(argv[2]) else {
        FileHandle.standardError.write("ui key <pid> <code> [cmd] [shift]\n".data(using: .utf8)!); exit(1)
    }
    var flags: CGEventFlags = []
    if argv.contains("cmd") { flags.insert(.maskCommand) }
    if argv.contains("shift") { flags.insert(.maskShift) }
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        e?.flags = flags
        e?.postToPid(target)
        usleep(40_000)
    }
case "setframe":
    // ui setframe <pid> <x> <y> <w> <h>   move and size the app's main window (global points, top-left origin)
    guard argv.count >= 6, let pid = pid_t(argv[1]), let x = Double(argv[2]), let y = Double(argv[3]),
          let w = Double(argv[4]), let h = Double(argv[5]) else { exit(1) }
    let app = AXUIElementCreateApplication(pid)
    let windows: [AXUIElement] = attr(app, kAXWindowsAttribute) ?? []
    guard let window = windows.first(where: { (attr($0, kAXSubroleAttribute) as String?) == "AXStandardWindow" }) ?? windows.first else {
        FileHandle.standardError.write("no window\n".data(using: .utf8)!); exit(4)
    }
    var point = CGPoint(x: x, y: y), size = CGSize(width: w, height: h)
    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &point)!)
    AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &point)!)
    if let f = frame(window) { print("\(Int(f.minX)) \(Int(f.minY)) \(Int(f.width)) \(Int(f.height))") }
default:
    print("unknown command \(command)"); exit(1)
}
