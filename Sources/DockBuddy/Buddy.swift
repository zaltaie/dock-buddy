import SwiftUI

/// The app's character, drawn from its icon: a chunky folder with two eyes and apps tucked
/// in behind. Its eyes follow the pointer and blink now and then; click it and it hops.
/// It's happy when your Dock updates.
struct Buddy: View {
    enum Mood { case calm, happy }
    var size: CGFloat
    var mood: Mood = .calm
    /// Where the eyes look, from -1 to 1 on each axis.
    var gaze: CGSize = .zero
    @State private var blinking = false
    @State private var hops = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        .phaseAnimator([0.0, -1.0, 0.0], trigger: hops) { content, lift in
            content.offset(y: lift * 70 * u)
        } animation: { _ in .snappy(duration: 0.16) }
        .contentShape(Rectangle())
        .onTapGesture { hop() } // design-lint: ignore tap-gesture - a toy; the hop is the feedback and nothing depends on it
        .onChange(of: mood) { if mood == .happy { hop() } }
        .task(id: reduceMotion) { await blinkNowAndThen() }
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
        .animation(.snappy(duration: 0.18), value: gaze)
    }

    private func hop() {
        guard !reduceMotion else { return }
        hops += 1
    }

    private func blinkNowAndThen() async {
        guard !reduceMotion else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(.random(in: 2.5...6)))
            withAnimation(.easeOut(duration: 0.06)) { blinking = true }
            try? await Task.sleep(for: .milliseconds(110))
            withAnimation(.easeOut(duration: 0.1)) { blinking = false }
        }
    }
}

/// Points Buddy's eyes at the pointer anywhere in `space`.
struct Gaze {
    var pointer: CGPoint?
    var center: CGPoint = .zero

    var direction: CGSize {
        guard let pointer else { return .zero }
        let dx = pointer.x - center.x, dy = pointer.y - center.y
        let distance = max(1, hypot(dx, dy))
        let reach = min(1, distance / 260)   // looks straight at things close by, fully aside further out
        return CGSize(width: dx / distance * reach, height: dy / distance * reach)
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
}
