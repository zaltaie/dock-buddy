import AppKit
import SwiftUI

// macOS 13 and 14 stand-ins for what Dock Buddy uses from later macOS, so it runs on Intel Macs
// that stop at Ventura. Each takes the newer API where there is one, so on macOS 26 nothing
// looks or works differently. The older look is plain and light on the graphics chip:
// materials in place of Liquid Glass, and no effects that redraw every frame.

extension NSApplication {
    /// Comes to the front. `activate()` arrived in macOS 14; before it, apps asked to ignore others.
    func activateNow() {
        if #available(macOS 14, *) { activate() } else { activate(ignoringOtherApps: true) }
    }
}

extension View {
    /// A key pressed while this has focus; `action` says whether it used it. macOS 13 has no
    /// such handler, so there these keys do what they'd do anyway: a click ticks a row, and
    /// Return in a search opens the first match.
    @ViewBuilder func onKey(_ key: KeyEquivalent, _ action: @escaping () -> Bool) -> some View {
        if #available(macOS 14, *) {
            onKeyPress(key) { action() ? .handled : .ignored }
        } else {
            self
        }
    }
}

// MARK: Animation

extension Animation {
    /// `.snappy`, which arrived in macOS 14. Before it, the same spring by its older name: a
    /// snappy spring is a response of `duration` with a little bounce (damping 0.85).
    static var brisk: Animation { brisk() }

    static func brisk(duration: TimeInterval = 0.5) -> Animation {
        if #available(macOS 14, *) { .snappy(duration: duration) } else { .spring(response: duration, dampingFraction: 0.85) }
    }

    /// `.spring(duration:bounce:)` (macOS 14), as a response and damping before it.
    static func springy(duration: TimeInterval, bounce: Double) -> Animation {
        if #available(macOS 14, *) { .spring(duration: duration, bounce: bounce) }
        else { .spring(response: duration, dampingFraction: 1 - bounce) }
    }
}

extension View {
    /// `onChange(of:)` that hands over the old and new values. macOS 14 has it built in; on
    /// macOS 13 the closure from the last draw still holds the old value.
    @ViewBuilder func onChanged<V: Equatable>(of value: V, initial: Bool = false,
                                              _ action: @escaping (_ old: V, _ new: V) -> Void) -> some View {
        if #available(macOS 14, *) {
            onChange(of: value, initial: initial, action)
        } else {
            onChange(of: value) { [value] new in action(value, new) }
                .onAppear { if initial { action(value, value) } }
        }
    }

    /// `onChange(of:)` with nothing handed over.
    func onChanged<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some View {
        onChanged(of: value, initial: initial) { _, _ in action() }
    }

    /// Lifts the view and sets it down each time `trigger` changes: a hop `height` points high.
    /// A nil trigger never hops.
    func hops<T: Equatable>(on trigger: T?, height: CGFloat) -> some View {
        modifier(Hop(trigger: trigger, height: height))
    }
}

private struct Hop<T: Equatable>: ViewModifier {
    let trigger: T?
    let height: CGFloat
    @State private var lift: CGFloat = 0

    func body(content: Content) -> some View {
        if #available(macOS 14, *) {
            content.phaseAnimator([0.0, -1.0, 0.0], trigger: trigger) { content, lift in
                content.offset(y: lift * height)
            } animation: { _ in .snappy(duration: 0.16) }
        } else {
            content
                .offset(y: lift * height)
                .onChange(of: trigger) { now in
                    guard now != nil else { return }
                    withAnimation(.brisk(duration: 0.16)) { lift = -1 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                        withAnimation(.brisk(duration: 0.16)) { lift = 0 }
                    }
                }
        }
    }
}

// MARK: Liquid Glass, and what stands in for it

extension View {
    /// Liquid Glass on macOS 26; before it, a frosted material in the same shape.
    /// `interactive` glass also reacts to the pointer.
    @ViewBuilder func glassSurface<S: Shape>(in shape: S, interactive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay { shape.stroke(Color.primary.opacity(0.08), lineWidth: 0.5) }
        }
    }

    /// The Dock preview's glass. Before macOS 26 it's a flat tint over the band, as the
    /// band behind it is a flat colour: nothing to blur, so nothing for the graphics chip to do.
    @ViewBuilder func dockSurface<S: Shape>(in shape: S) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(Color.primary.opacity(0.07), in: shape)
                .overlay { shape.stroke(Color.primary.opacity(0.12), lineWidth: 0.5) }
        }
    }

    /// The main button of a place: glass, prominent on macOS 26; filled with the accent before it.
    @ViewBuilder func prominentButton() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glassProminent) } else { buttonStyle(.borderedProminent) }
    }

    /// A glass button on macOS 26; a bordered one before it.
    @ViewBuilder func glassButton() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }

    /// Round glass on macOS 26. A circle button arrived in macOS 14; on 13 it's a bordered one.
    @ViewBuilder func roundGlassButton() -> some View {
        if #available(macOS 26, *) {
            buttonStyle(.glass).buttonBorderShape(.circle)
        } else if #available(macOS 14, *) {
            buttonStyle(.bordered).buttonBorderShape(.circle)
        } else {
            buttonStyle(.bordered)
        }
    }

    /// The welcome's big buttons. Extra large arrived in macOS 14; before it, large.
    @ViewBuilder func extraLargeControls() -> some View {
        if #available(macOS 14, *) { controlSize(.extraLarge) } else { controlSize(.large) }
    }
}

/// Glass shapes near each other blend as one on macOS 26. Before it, just the content.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

// MARK: Small things from later macOS

/// Nothing to show here: `ContentUnavailableView` from macOS 14, drawn the same way before it.
struct EmptyState: View {
    let title: String
    let systemImage: String

    init(_ title: String, systemImage: String) {
        self.title = title
        self.systemImage = systemImage
    }

    var body: some View {
        if #available(macOS 14, *) {
            ContentUnavailableView(title, systemImage: systemImage)
        } else {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.title2.weight(.bold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension View {
    /// Lets what's inside a scroll view draw past its edges (macOS 14). Before it, it's clipped.
    @ViewBuilder func unclippedScroll() -> some View {
        if #available(macOS 14, *) { scrollClipDisabled() } else { self }
    }

    /// No bounce when everything fits (macOS 13.3).
    @ViewBuilder func bouncesOnlyWhenScrolling() -> some View {
        if #available(macOS 13.3, *) { scrollBounceBehavior(.basedOnSize) } else { self }
    }

    /// A symbol bounces each time `value` changes (macOS 14). Before it, it stays still.
    @ViewBuilder func bounces<V: Equatable>(on value: V) -> some View {
        if #available(macOS 14, *) { symbolEffect(.bounce, value: value) } else { self }
    }

    /// One symbol turns into the next (macOS 14). Before it, they cross-fade.
    @ViewBuilder func replacesSymbol() -> some View {
        if #available(macOS 14, *) { contentTransition(.symbolEffect(.replace)) } else { contentTransition(.opacity) }
    }

    /// A number rolls to the next (`value` steers its direction, macOS 14). Before it, it rolls
    /// without being told which way.
    @ViewBuilder func rollsNumber(_ value: Double) -> some View {
        if #available(macOS 14, *) { contentTransition(.numericText(value: value)) } else { contentTransition(.numericText()) }
    }

    /// The open hand over something you drag (macOS 15).
    @ViewBuilder func grabPointer() -> some View {
        if #available(macOS 15, *) { pointerStyle(.grabIdle) } else { self }
    }
}

/// Settings…, from a menu outside the app's own menus. `openSettings` from macOS 14; before it,
/// the action the app menu's Settings item sends.
struct SettingsButton: View {
    var body: some View {
        if #available(macOS 14, *) {
            Modern()
        } else {
            Button("Settings…") {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                NSApp.activateNow()
            }
        }
    }

    @available(macOS 14, *)
    private struct Modern: View {
        @Environment(\.openSettings) private var openSettings

        var body: some View {
            Button("Settings…") {
                openSettings()
                NSApp.activateNow()
            }
        }
    }
}
