// wall <displayID> <image>   sets the desktop picture of one display only; prints before and after for every screen.
import AppKit
let args = CommandLine.arguments
guard args.count == 3, let id = UInt32(args[1]) else { print("wall <displayID> <image>"); exit(1) }
let url = URL(fileURLWithPath: args[2])
for screen in NSScreen.screens {
    let sid = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    print("before", sid, NSWorkspace.shared.desktopImageURL(for: screen)?.lastPathComponent ?? "-")
    if sid == id {
        do { try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [.imageScaling: NSImageScaling.scaleAxesIndependently.rawValue, .allowClipping: true]) }
        catch { print("failed", error) }
    }
}
for screen in NSScreen.screens {
    let sid = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    print("after", sid, NSWorkspace.shared.desktopImageURL(for: screen)?.lastPathComponent ?? "-")
}
