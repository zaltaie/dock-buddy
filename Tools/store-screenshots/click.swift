// Clicks once at a point in global screen coordinates (points), then puts the pointer back.
// macOS won't let a script make another app frontmost; a real click on its window does.
//   swiftc click.swift -o click && ./click -1000 105
import CoreGraphics
import Foundation

let args = CommandLine.arguments.dropFirst().compactMap(Double.init)
guard args.count == 2 else { print("click x y"); exit(1) }
let point = CGPoint(x: args[0], y: args[1])
let before = CGEvent(source: nil)?.location ?? .zero
for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
        .post(tap: .cghidEventTap)
    usleep(60_000)
}
CGWarpMouseCursorPosition(before)
