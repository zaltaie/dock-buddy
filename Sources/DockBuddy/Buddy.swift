import SwiftUI

/// The app's character, drawn from its icon: a chunky folder with two eyes and apps tucked
/// in behind. Its eyes follow the pointer and blink now and then; click it and it hops.
/// It's happy when your Dock updates. It only blinks in the window you're using.
struct Buddy: View {
    enum Mood { case calm, happy }
    var size: CGFloat
    var mood: Mood = .calm
    /// Where the eyes look, from -1 to 1 on each axis.
    var gaze: CGSize = .zero
    /// Hops once as it appears.
    var greets = false
    /// Hops each time this changes: the welcome passes its page, so Buddy hops on each one.
    var nudge = 0
    @State private var blinking = false
    @State private var hops = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState
    /// Not under Reduce Motion, and not in a window you aren't using: with Dock Buddy in the
    /// background the loop isn't running at all, so it never wakes the Mac to blink unseen.
    private var blinks: Bool { activeState != .inactive && !reduceMotion }

    var body: some View {
        let u = size / 1024   // the icon's 1024-point grid
        ZStack(alignment: .topLeading) {
            tile(.tuckedBlue, x: 236, y: 178, side: 236, radius: 64, angle: -11, u: u)
            tile(.tuckedPink, x: 552, y: 178, side: 236, radius: 64, angle: 10, u: u)
            tile(.tuckedYellow, x: 400, y: 140, side: 224, radius: 62, angle: -2, u: u)
            RoundedRectangle(cornerRadius: 156 * u, style: .continuous)
                .fill(Color.buddyBody)
                .frame(width: 684 * u, height: 512 * u)
                .shadow(color: .buddyShadow, radius: 24 * u, y: 10 * u)
                .offset(x: 170 * u, y: 352 * u)
            eye(x: 388, u: u)
            eye(x: 576, u: u)
        }
        .frame(width: size, height: size, alignment: .topLeading)
        .hops(on: hops, height: 70 * u)
        .contentShape(Rectangle())
        .onTapGesture { hop() } // design-lint: ignore tap-gesture - a toy; the hop is the feedback and nothing depends on it
        .onChanged(of: mood) { if mood == .happy { hop() } }
        .onChanged(of: nudge) { hop() }
        .task {
            guard greets else { return }
            try? await Task.sleep(for: .milliseconds(320))
            hop()
        }
        .task(id: blinks) { await blinkNowAndThen() }
        .accessibilityHidden(true)
    }

    private func tile(_ color: Color, x: CGFloat, y: CGFloat, side: CGFloat, radius: CGFloat, angle: Double, u: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius * u, style: .continuous)
            .fill(color)
            .frame(width: side * u, height: side * u)
            .rotationEffect(.degrees(angle))
            .offset(x: x * u, y: y * u)
    }

    @ViewBuilder private func eye(x: CGFloat, u: CGFloat) -> some View {
        let look = reduceMotion ? .zero : CGSize(width: gaze.width * 30 * u, height: gaze.height * 22 * u)
        Group {
            if mood == .happy {
                // A happy eye is a little arch.
                Path { path in
                    path.addArc(center: CGPoint(x: 40 * u, y: 92 * u), radius: 46 * u,
                                startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
                }
                .stroke(Color.buddyEye, style: StrokeStyle(lineWidth: 34 * u, lineCap: .round))
            } else {
                Capsule().fill(Color.buddyEye)
                    .scaleEffect(x: 1, y: blinking ? 0.08 : 1)
            }
        }
        .frame(width: 80 * u, height: 156 * u)
        .offset(x: x * u + look.width, y: 520 * u + look.height)
        .animation(.brisk(duration: 0.18), value: gaze)
    }

    private func hop() {
        guard !reduceMotion else { return }
        hops += 1
    }

    private func blinkNowAndThen() async {
        guard blinks else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(.random(in: 2.5...6)))
            guard !Task.isCancelled else { return }   // stopped mid-wait: no last blink on the way out
            withAnimation(.easeOut(duration: 0.06)) { blinking = true }
            try? await Task.sleep(for: .milliseconds(110))
            withAnimation(.easeOut(duration: 0.1)) { blinking = false }
        }
    }
}

/// Points Buddy's eyes at the pointer anywhere in `space`. A class the page writes as the
/// pointer moves (`tracksPointer`): only the view that reads it (`WatchingBuddy`) redraws,
/// not the whole page under it, many times a second.
@MainActor
final class Gaze: ObservableObject {
    @Published var pointer: CGPoint?
    @Published var center: CGPoint = .zero

    var direction: CGSize {
        guard let pointer else { return .zero }
        let dx = pointer.x - center.x, dy = pointer.y - center.y
        let distance = max(1, hypot(dx, dy))
        let reach = min(1, distance / 260)   // looks straight at things close by, fully aside further out
        return CGSize(width: dx / distance * reach, height: dy / distance * reach)
    }
}

/// Buddy, its eyes on the pointer anywhere in the coordinate space named `space`. The pointer
/// is read here, so this is all that redraws as it moves.
struct WatchingBuddy: View {
    @ObservedObject var gaze: Gaze
    let space: String
    var size: CGFloat
    var mood: Buddy.Mood = .calm
    /// Where the eyes look instead of at the pointer, when set: a glance down at the Dock, say.
    var fixed: CGSize? = nil
    /// Where the eyes rest while the pointer is away.
    var resting: CGSize = .zero
    var greets = false
    var nudge = 0

    var body: some View {
        Buddy(size: size, mood: mood, gaze: fixed ?? (gaze.pointer == nil ? resting : gaze.direction),
              greets: greets, nudge: nudge)
            .onGeometryChange(for: CGPoint.self) { proxy in
                let frame = proxy.frame(in: CoordinateSpace.named(space))
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { if gaze.center != $0 { gaze.center = $0 } }
    }
}

extension View {
    /// Tells `gaze` where the pointer is over this view, in a coordinate space named `space`.
    /// Writing it doesn't redraw this view; only a `WatchingBuddy` inside reads it.
    func tracksPointer(_ gaze: Gaze, in space: String) -> some View {
        coordinateSpace(name: space)
            .onContinuousHover(coordinateSpace: CoordinateSpace.named(space)) { phase in
                let point: CGPoint? = if case .active(let p) = phase { p } else { nil }
                if gaze.pointer != point { gaze.pointer = point }
            }
    }
}

// The character's own colours, from the app icon.
extension Color {
    static let buddyBody = Color.white
    static let buddyEye = Color(red: 0.067, green: 0.067, blue: 0.067)
    static let buddyShadow = Color.black.opacity(0.18)
    static let tuckedBlue = Color(red: 0.239, green: 0.545, blue: 1)
    static let tuckedPink = Color(red: 1, green: 0.31, blue: 0.545)
    static let tuckedYellow = Color(red: 1, green: 0.788, blue: 0.2)
    // The same three as solid icon tiles, deepened so a white symbol on them reaches 3:1
    // (blue 3.9:1, pink 3.7:1); the yellow carries Buddy's black eye colour instead (12:1).
    static let iconBlue = Color(red: 0.184, green: 0.486, blue: 0.965)
    static let iconPink = Color(red: 0.941, green: 0.247, blue: 0.494)
    static let iconYellow = tuckedYellow
}
