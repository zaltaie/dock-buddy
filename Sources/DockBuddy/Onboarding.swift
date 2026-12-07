import SwiftUI

/// First launch, in two steps and two clicks: a welcome, then your own Dock grouped into
/// folders (click one to leave it out) and Apply. Buddy says one line on each step, in its
/// bubble; the titles and the safety line are in the app's plain voice. No permissions, no settings, no looks to pick:
/// folders start in the New Folders look from Settings. The Dock preview under it shows the
/// result live the whole time.
struct Onboarding: View {
    enum Step { case welcome, helper, folders }

    var finish: () -> Void
    @Environment(Store.self) private var store
    @State private var step = Step.welcome
    @State private var offered: [Suggestion] = []
    @State private var chosen: Set<String> = []
    @State private var gaze = Gaze()
    @State private var cheering = false
    private let look = Prefs.newFolderLook

    var body: some View {
        Group {
            switch step {
            case .welcome: welcome
            case .helper: helper
            case .folders: folders
            }
        }
        .frame(maxWidth: 560, maxHeight: .infinity)
        .padding(.horizontal, 32)
        .padding(.bottom, 20)
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                removal: .move(edge: .leading).combined(with: .opacity)))
        .id(step)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .coordinateSpace(.named("onboarding"))
        .onContinuousHover(coordinateSpace: .named("onboarding")) { phase in
            if case .active(let point) = phase { gaze.pointer = point } else { gaze.pointer = nil }
        }
        .onAppear {
            store.addingApps = false
            store.onboarding = true
        }
        .onDisappear { store.onboarding = false }
    }

    // MARK: 1. Welcome

    private var welcome: some View {
        VStack(spacing: 24) {
            Spacer()
            watchingBuddy(size: 160, mood: .calm)
                .overlay(alignment: .topTrailing) { SpeechBubble("Hi, I’m Buddy!").beside(160) }
            VStack(spacing: 8) {
                Text("Welcome to Dock Buddy")
                    .font(.largeTitle.weight(.bold))
                Text("Tuck your apps into folders and give your Dock room to breathe.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Button("Continue") {
                // The Mac App Store edition asks for its helper first: without it there's no Dock to show.
                if store.reachesDock { start() } else { withAnimation(.snappy(duration: 0.3)) { step = .helper } }
            }
                .buttonStyle(.glassProminent)
                .controlSize(.extraLarge)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("onboarding-start")
            Spacer()
        }
        .multilineTextAlignment(.center)
    }

    // MARK: The helper (Mac App Store edition only)

    private var helper: some View {
        VStack(spacing: 24) {
            Spacer()
            watchingBuddy(size: 120, mood: .calm)
            VStack(spacing: 8) {
                Text("Connect to Your Dock")
                    .font(.largeTitle.weight(.bold))
                Text("Dock Buddy uses a small helper to show and update your Dock. You install it once and can remove it in Settings.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 12) {
                Button("Install Helper…") { if store.installHelper() { start() } }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("onboarding-helper")
                Button("Not Now") { skip() }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("onboarding-helper-skip")
            }
            Text("Without it, your folders open from the menu bar.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .multilineTextAlignment(.center)
    }

    // MARK: 2. Folders

    private var folders: some View {
        VStack(spacing: 24) {
            Spacer()
            watchingBuddy(size: 96, mood: cheering ? .happy : .calm,
                          gaze: offered.isEmpty ? CGSize(width: 0, height: 1) : nil)
                .overlay(alignment: .topTrailing) {
                    SpeechBubble(cheering ? "All tidy!"
                                 : offered.isEmpty ? "Nothing to sort yet." : "I sorted your apps by kind.")
                        .beside(96)
                }
            VStack(spacing: 8) {
                Text(offered.isEmpty ? "Make Your First Folder" : "Choose Your Folders")
                    .font(.largeTitle.weight(.bold))
                Text(offered.isEmpty
                     ? "Drag one app onto another in the Dock below."
                     : "Click a folder to leave it out.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)

            if !offered.isEmpty {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(offered.prefix(4)) { suggestion in
                        PickCard(suggestion: suggestion, look: look, chosen: chosen.contains(suggestion.name)) {
                            withAnimation(.snappy(duration: 0.2)) {
                                if !chosen.insert(suggestion.name).inserted { chosen.remove(suggestion.name) }
                            }
                            redraft()
                        }
                    }
                }
            }

            VStack(spacing: 12) {
                Button("Apply") { applyPicks() }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!store.hasChanges || cheering)
                    .accessibilityIdentifier("onboarding-apply")
                Button("Not Now") { skip() }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("onboarding-skip")
            }
            Text("To undo, choose File > Restore Previous Dock.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    // MARK: Steps

    private func watchingBuddy(size: CGFloat, mood: Buddy.Mood, gaze fixed: CGSize? = nil) -> some View {
        Buddy(size: size, mood: mood, gaze: gaze.pointer == nil ? (fixed ?? .zero) : gaze.direction)
            .onGeometryChange(for: CGPoint.self) { proxy in
                let frame = proxy.frame(in: .named("onboarding"))
                return CGPoint(x: frame.midX, y: frame.midY)
            } action: { gaze.center = $0 }
    }

    private func start() {
        offered = store.suggestions
        chosen = Set(offered.prefix(4).map(\.name))
        redraft()
        withAnimation(.snappy(duration: 0.3)) { step = .folders }
    }

    private func redraft() {
        store.draft(offered.filter { chosen.contains($0.name) }, look: look)
    }

    private func applyPicks() {
        store.apply(quietly: true)
        guard store.errorMessage == nil else { return }
        Feedback.applied.play()
        withAnimation(.snappy) { cheering = true }   // Buddy hops and says so, then the app opens
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            finish()
        }
    }

    private func skip() {
        store.discardDrafts()
        finish()
    }
}

/// A folder onboarding offers. Chosen ones carry a tick; the others fade.
struct PickCard: View {
    let suggestion: Suggestion
    let look: TileLook
    let chosen: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 8) {
                FolderTileView(apps: suggestion.apps, look: look, size: 104)
                    .saturation(chosen ? 1 : 0)
                    .opacity(chosen ? 1 : 0.45)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(chosen ? Color.white : Color.secondary, chosen ? Color.accentColor : Color.clear)
                            .background(Circle().fill(.background).padding(2))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .scaleEffect(hovering ? 1.05 : 1)
                Text(suggestion.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(chosen ? (suggestion.apps.count == 1 ? "1 app" : "\(suggestion.apps.count) apps") : "Left out")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 128)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain) // design-lint: ignore plain-button - a folder you tick or untick; it grows on hover and shows a tick
        .onHover { over in withAnimation(.snappy(duration: 0.15)) { hovering = over } }
        .accessibilityLabel(suggestion.name)
        .accessibilityValue(chosen ? "Chosen" : "Left out")
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("pick-\(suggestion.name)")
    }
}

/// Buddy's line: one short sentence in a bubble beside its head, the tail pointing back at it.
/// It pops in a moment after the step appears (fades in under Reduce Motion).
struct SpeechBubble: View {
    let line: String
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ line: String) { self.line = line }

    var body: some View {
        Text(line)
            .font(.headline)
            .fixedSize()
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background {
                BubbleShape()
                    .fill(.background)
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            }
            .contentTransition(.opacity)
            .animation(.snappy(duration: 0.2), value: line)
            .scaleEffect(shown || reduceMotion ? 1 : 0.6, anchor: .bottomLeading)
            .opacity(shown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .seconds(0.35))
                withAnimation(.spring(duration: 0.35, bounce: 0.4)) { shown = true }
            }
            .accessibilityLabel("Buddy: \(line)")
    }

    /// Sits by the side of Buddy's head, the tail just off its body, without moving Buddy.
    /// Buddy is drawn on the icon's grid: its body ends at 83% across and starts 34% down.
    func beside(_ buddy: CGFloat) -> some View {
        alignmentGuide(.trailing) { $0[.leading] + buddy * 0.12 }
            .alignmentGuide(.top) { $0[.bottom] - buddy * 0.38 }
    }
}

/// A rounded bubble with a small tail at the lower leading corner.
private struct BubbleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var tail = Path()
        tail.move(to: CGPoint(x: rect.minX + 10, y: rect.maxY - 12))
        tail.addLine(to: CGPoint(x: rect.minX - 8, y: rect.maxY + 4))
        tail.addLine(to: CGPoint(x: rect.minX + 22, y: rect.maxY - 2))
        tail.closeSubpath()
        return Path(roundedRect: rect, cornerRadius: min(16, rect.height / 2), style: .continuous).union(tail)
    }
}
