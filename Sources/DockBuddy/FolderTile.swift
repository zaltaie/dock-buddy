import AppKit
import Combine
import SwiftUI

/// The iOS-style folder icon: a tile on the macOS icon grid with the apps inside,
/// 2×2 up to four apps, 3×3 after that. The same view draws the Dock preview, the
/// sidebar, the menu bar launcher and the icon written to the folder.
struct FolderTileView: View {
    let apps: [URL]
    let look: TileLook
    let size: CGFloat

    var body: some View {
        let unit = size / 1024
        let many = apps.count > 4
        let columns = many ? 3 : 2
        let cell = (many ? 200 : 292) * unit     // visible body of each small icon
        let gap = (many ? 44 : 56) * unit
        let drawn = cell * 1024 / 824            // app icons carry a transparent margin

        ZStack {
            // Crisp grain in the icon, a soft texture when small.
            LookSurface(look: look, shape: RoundedRectangle(cornerRadius: 186 * unit, style: .continuous),
                        rim: max(0.5, 6 * unit), grain: size >= 256 ? .crisp : .soft)
            VStack(spacing: gap) {
                ForEach(0..<columns, id: \.self) { row in
                    HStack(spacing: gap) {
                        ForEach(0..<columns, id: \.self) { column in
                            let i = row * columns + column
                            Color.clear
                                .frame(width: cell, height: cell)
                                .overlay {
                                    if i < apps.count {
                                        AppIcon(url: apps[i])   // 256 px: sharp even in the icon on disk
                                            .frame(width: drawn, height: drawn)
                                    }
                                }
                        }
                    }
                }
            }
        }
        .frame(width: 824 * unit, height: 824 * unit)   // the macOS app icon body
        .frame(width: size, height: size)
    }
}

/// A look as a surface: its colour, grain and rim in any shape. The closed tile and the
/// open folder in the menu bar are both made of it, as they are on iOS.
struct LookSurface<S: InsettableShape>: View {
    enum GrainStyle { case crisp, soft, tiled }

    let look: TileLook
    let shape: S
    var rim: CGFloat = 1
    var grain = GrainStyle.soft
    /// An open folder is a paler sheet of its tile, so the names on it stay readable.
    var frosted = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            shape.fill(look.fill(scheme))
            if frosted { shape.fill(look.frost(scheme)) }
            if look.grain > 0 {
                Group {
                    switch grain {
                    // The icon on disk: 2 px specks. Stretched, they were 4 px blocks that read as noise in the Dock.
                    case .crisp: Image(nsImage: Grain.icon).resizable(resizingMode: .tile).interpolation(.none)
                    case .soft: Image(nsImage: Grain.image).resizable().interpolation(.high)
                    case .tiled: Image(nsImage: Grain.fine).resizable(resizingMode: .tile)   // a big surface repeats it, so the grain stays fine
                    }
                }
                .blendMode(.overlay)
                .opacity(grain == .tiled ? look.grain / 2 : look.grain)   // quieter under names you read
                .clipShape(shape)
            }
            shape.strokeBorder(look.rim(scheme), lineWidth: rim)
        }
    }
}

// MARK: Colours (the only place colours are made)

extension TileLook {
    /// Glass follows light and dark: a white veil on a dark Dock, a grey one on a light Dock,
    /// deep enough that the tile's edge still reads on a white Dock.
    /// A colour look runs from its first dot to its second; one dot shades itself.
    func fill(_ scheme: ColorScheme) -> LinearGradient {
        switch kind {
        case .glass where scheme == .dark:
            LinearGradient(colors: [.white.opacity(0.36), .white.opacity(0.22)], startPoint: .top, endPoint: .bottom)
        case .glass:
            LinearGradient(colors: [.black.opacity(0.09), .black.opacity(0.17)], startPoint: .top, endPoint: .bottom)
        case .paper:
            LinearGradient(colors: [Color(white: 0.98), Color(white: 0.89)], startPoint: .top, endPoint: .bottom)
        case .graphite:
            LinearGradient(colors: [Color(white: 0.24), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
        case .color:
            dots.count > 1
                ? LinearGradient(colors: dots.map(\.color), startPoint: .topLeading, endPoint: .bottomTrailing)
                : LinearGradient(colors: [(dots.first ?? Self.fallback).light, (dots.first ?? Self.fallback).color],
                                 startPoint: .top, endPoint: .bottom)
        }
    }

    func rim(_ scheme: ColorScheme) -> Color {
        switch kind {
        case .glass where scheme == .dark: .white.opacity(0.32)
        case .graphite: .white.opacity(0.12)
        case .color: .white.opacity(0.28)
        case .glass: .black.opacity(0.12)
        case .paper: .black.opacity(0.08)
        }
    }

    /// Whether names on the open folder are dark (`.light`) or light (`.dark`): the one that
    /// keeps more contrast at the look's palest and deepest colours.
    func textScheme(_ scheme: ColorScheme) -> ColorScheme {
        switch kind {
        case .glass: return scheme
        case .paper: return .light
        case .graphite: return .dark
        case .color:
            let all = (dots.isEmpty ? [Self.fallback] : dots).map(\.luminance)
            let deepest = all.min() ?? 0.5, palest = all.max() ?? 0.5
            return (deepest + 0.05) / 0.05 >= 1.05 / (palest + 0.05) ? .light : .dark
        }
    }

    /// The veil that makes an open folder a paler (or deeper) sheet of its tile.
    func frost(_ scheme: ColorScheme) -> Color {
        guard kind == .color else { return .clear }
        return textScheme(scheme) == .light ? .white.opacity(0.28) : .black.opacity(0.18)
    }

    /// A soft wash of the look's colour behind the folder's settings, as Arc tints a space.
    var wash: Color? {
        guard kind == .color, let first = dots.first else { return nil }
        return first.color.opacity(0.22)
    }

    private static let fallback = Dot(hue: 0.08, vivid: 0.7)
}

extension TileLook.Dot {
    var color: Color { Color(hue: hue, saturation: 0.22 + 0.62 * vivid, brightness: 1 - 0.14 * vivid) }
    var light: Color { Color(hue: hue, saturation: (0.22 + 0.62 * vivid) * 0.6, brightness: 1) }

    /// The colour's relative luminance (0 black, 1 white), to pick text that shows on it.
    var luminance: Double {
        let s = 0.22 + 0.62 * vivid, v = 1 - 0.14 * vivid
        let h = hue * 6, c = v * s, x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = v - c
        let (r, g, b): (Double, Double, Double) = switch Int(h) % 6 {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        func linear(_ channel: Double) -> Double {
            let value = channel + m
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
}

/// The colour pad: every hue across, strong at the top, soft at the bottom.
enum Pad {
    static let hues = LinearGradient(
        colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map { TileLook.Dot(hue: $0, vivid: 1).color },
        startPoint: .leading, endPoint: .trailing)
    static let softening = LinearGradient(colors: [.white.opacity(0), .white.opacity(0.75)], startPoint: .top, endPoint: .bottom)
    static let rainbow = AngularGradient(
        colors: stride(from: 0.0, through: 1.0, by: 1.0 / 8).map { TileLook.Dot(hue: $0, vivid: 0.8).color },
        center: .center)
    static let dotRing = Color.white
    static let dotShadow = Color.black.opacity(0.25)
}

/// Film-like grain: fixed noise, drawn over the tile's colour in overlay mode.
@MainActor
enum Grain {
    static let image: NSImage = {
        let side = 192
        var rng = SplitMix(seed: 7)
        var bytes = [UInt8](repeating: 0, count: side * side)
        for i in bytes.indices { bytes[i] = UInt8(truncatingIfNeeded: rng.next() >> 56) }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                               space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return NSImage() }   // no grain rather than no app
        return NSImage(cgImage: cg, size: NSSize(width: side, height: side))
    }()

    /// The same noise at twice the size, for the 1024 px icon: each speck is 2 px there and
    /// still a fine texture when the Dock shrinks the icon.
    static let icon: NSImage = {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        return NSImage(cgImage: cg, size: NSSize(width: 384, height: 384))
    }()

    /// The same noise at half the size, so on a Retina display each speck is one pixel.
    static let fine: NSImage = {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        return NSImage(cgImage: cg, size: NSSize(width: 96, height: 96))
    }()

    /// The same noise every launch, so a folder's icon doesn't change when it's written again.
    struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}

extension Color {
    static let pending = Color.orange   // edits not applied yet
    static let dockLight = Color(red: 0.925, green: 0.925, blue: 0.935)   // behind the Dock preview, Light
    static let dockDark = Color(red: 0.105, green: 0.105, blue: 0.115)    // behind the Dock preview, Dark
    static let pane = Color(nsColor: .windowBackgroundColor)   // under a folder's settings, below its wash
    static let forming = Color.white.opacity(0.35)              // the folder that forms when you hold an app over another
    static let hovered = Color.primary.opacity(0.08)            // under the pointer in the menu bar launcher
    static let pressed = Color.primary.opacity(0.16)            // while it's clicked
}

// MARK: Rendering

@MainActor
enum Appearance {
    static var isDark: Bool { NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

@MainActor
enum FolderIcon {
    /// 512 px in the system's current look, ready for NSWorkspace.setIcon, which makes a 512 px
    /// icon anyway (a 1024 px picture cost twice the disk and time for nothing). Drawn on the
    /// 1024-point grid at half scale, so the grain stays as fine as it was.
    static func image(apps: [URL], look: TileLook) -> NSImage? {
        // Every small app has to be in the picture before it's drawn, so these don't wait.
        // They're the 256 px icons the window already shows.
        for url in apps.prefix(9) { IconCache.shared.iconNow(url) }
        let renderer = ImageRenderer(content: FolderTileView(apps: apps, look: look, size: 1024)
            .environment(\.colorScheme, Appearance.isDark ? .dark : .light))
        renderer.scale = 0.5
        return renderer.cgImage.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }
}

/// A folder as the Dock shows it: its tile, or its first app when it's a stack.
struct FolderFace: View {
    let folder: DockFolder
    let size: CGFloat

    var body: some View {
        if folder.asStack, let first = folder.sortedApps.first {
            AppIcon(url: first.url).frame(width: size, height: size)
        } else {
            FolderTileView(apps: folder.appURLs, look: folder.look, size: size)
        }
    }
}

extension EnvironmentValues {
    /// How large app icons are drawn. 256 px in the window, where they run large and a folder's
    /// own icon is made from them. The menu bar panel asks for 128: its icons are small, it's
    /// what stays open all day, and each one then takes a quarter of the memory.
    @Entry var iconPixels = 256
}

/// An app's icon, filling its frame. When the icon arrives, only this redraws.
struct AppIcon: View {
    let url: URL?
    /// Nil for the size its place asks for (`iconPixels`).
    var pixels: Int?
    @Environment(\.iconPixels) private var inherited
    /// Bumped to draw again: when this icon was still on its way and icons arrived, or when
    /// the look changed. An icon already drawn ignores arrivals, so a window filling with
    /// 40 icons redraws only the ones still waiting.
    @State private var redraws = 0

    var body: some View {
        _ = redraws
        let cache = IconCache.shared
        let image = cache.icon(url, pixels: pixels ?? inherited)
        let waiting = cache.isPlaceholder(image)
        return Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .onReceive(cache.changes) { change in
                if waiting || change == .look { redraws &+= 1 }
            }
    }
}

/// App icons, drawn once in the system's light or dark look so they match the real Dock.
/// A first draw takes about 15 ms, so it happens off the main thread: a view gets an
/// empty image at once and draws again when its icon arrives.
@MainActor
final class IconCache {
    static let shared = IconCache()
    private var images: [String: NSImage] = [:]
    private var drawing: Set<String> = []
    /// The look the kept icons were drawn in.
    private var drawnDark = Appearance.isDark
    /// What changed, for the views showing icons (`AppIcon`).
    enum Change { case arrived, look }
    let changes = PassthroughSubject<Change, Never>()
    /// Arrivals are told once for all the icons that land in one turn of the main thread, not
    /// once each: a window filling with 40 icons would otherwise redraw hundreds of times.
    private var arrivalPending = false
    private static let empty = NSImage(size: NSSize(width: 1, height: 1))

    func isPlaceholder(_ image: NSImage) -> Bool { image === Self.empty }

    func icon(_ url: URL?, pixels: Int = 256) -> NSImage {
        let dark = Appearance.isDark, key = Self.key(url, pixels, dark)
        if let image = images[key] { return image }
        if drawing.insert(key).inserted {
            Task.detached(priority: .userInitiated) {
                let image = Self.draw(url, pixels: pixels, dark: dark)
                await self.keep(image, for: key)
            }
        }
        return Self.empty
    }

    /// The icon now, drawn here if it isn't ready: for a picture about to be written to disk.
    @discardableResult
    func iconNow(_ url: URL?, pixels: Int = 256) -> NSImage {
        let dark = Appearance.isDark, key = Self.key(url, pixels, dark)
        if let image = images[key] { return image }
        let image = Self.draw(url, pixels: pixels, dark: dark)
        images[key] = image
        return image
    }

    /// Starts drawing these apps' icons, so they're ready before anything shows them.
    func warm(_ urls: [URL], pixels: Int = 256) {
        for url in urls { _ = icon(url, pixels: pixels) }
    }

    /// The window closed: the large icons only it shows are let go, about a quarter of a
    /// megabyte each. The menu bar panel's smaller ones stay, ready for its next click.
    func trim(above pixels: Int) {
        images = images.filter { $0.value.size.width <= CGFloat(pixels) }
    }

    /// The Mac's look changed. After a switch between light and dark every icon is drawn again,
    /// and the old look's are let go rather than kept for the next switch.
    func appearanceChanged() {
        guard Appearance.isDark != drawnDark else { return }
        drawnDark.toggle()
        images.removeAll()
        changes.send(.look)
    }

    nonisolated static let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
    lazy var trash = Self.rasterize(
        NSImage(named: NSImage.trashEmptyName) ?? NSImage(), size: NSSize(width: 256, height: 256), dark: Appearance.isDark)

    private func keep(_ image: NSImage, for key: String) {
        drawing.remove(key)
        guard images[key] == nil else { return }
        images[key] = image
        guard !arrivalPending else { return }
        arrivalPending = true
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.arrivalPending = false
                self.changes.send(.arrived)
            }
        }
    }

    private static func key(_ url: URL?, _ pixels: Int, _ dark: Bool) -> String {
        "\(url?.path ?? "?")#\(pixels)\(dark ? "d" : "l")"
    }

    /// Safe off the main thread: Apple documents `icon(forFile:)` as callable from any thread.
    nonisolated private static func draw(_ url: URL?, pixels: Int, dark: Bool) -> NSImage {
        let source = url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .data)
        return rasterize(source, size: NSSize(width: pixels, height: pixels), dark: dark)
    }

    nonisolated static func rasterize(_ source: NSImage, size: NSSize, dark: Bool) -> NSImage {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return source }
        rep.size = size
        (NSAppearance(named: dark ? .darkAqua : .aqua) ?? .currentDrawing()).performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.imageInterpolation = .high
            source.draw(in: NSRect(origin: .zero, size: size))
            NSGraphicsContext.restoreGraphicsState()
        }
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}
