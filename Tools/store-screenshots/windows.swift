// Lists the on-screen windows of one process: id, layer, bounds (points), title.
// `screencapture -o -l <id>` then captures one of them at the display's own scale.
//   swiftc windows.swift -o windows && ./windows DockBuddy
import CoreGraphics
import Foundation

let owner = CommandLine.arguments.dropFirst().first ?? "DockBuddy"
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for window in list where (window[kCGWindowOwnerName as String] as? String) == owner {
    let id = window[kCGWindowNumber as String] as? Int ?? 0
    let layer = window[kCGWindowLayer as String] as? Int ?? 0
    let b = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
    let title = window[kCGWindowName as String] as? String ?? ""
    print(id, layer, Int(b["X"] ?? 0), Int(b["Y"] ?? 0), Int(b["Width"] ?? 0), Int(b["Height"] ?? 0), title)
}
