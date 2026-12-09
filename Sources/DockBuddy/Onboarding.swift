import AppKit
import SwiftUI

/// First launch, four pages: what Dock Buddy does, the folders to keep, a look and Apply, then
/// what changed and where things are. Every folder is made from apps already in your Dock, and
/// the apps you open most stay out of them unless you say otherwise.
///
/// Buddy stays at the top and says one line per page; each page slides in under it; the
/// buttons stay in one row at the bottom. Your Dock shows below only on the pages that change
/// it: it rises as it is, then folds into the folders you keep. Return goes on, Esc goes
/// back, and Not Now changes nothing. A double-click, or a key held down, takes one step.
struct Onboarding: View {
    enum Step: Int, Comparable {
        case welcome, helper, folders, look, done
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
        /// The pages the dots count. The helper is the Mac App Store edition's detour.
        static let dotted: [Step] = [.welcome, .folders, .look, .done]
        /// The pages that change your Dock show it; the others leave the room to the words.
        var showsDock: Bool { self == .folders || self == .look }
        var back: Step? {
            switch self {
            case .folders: .welcome
            case .look: .folders
            default: nil
            }
        }
        /// Buddy is bigger when it greets you and when it cheers.
        var buddySize: CGFloat { self == .welcome || self == .done ? 104 : 72 }
    }

    var finish: () -> Void
    @Environment(Store.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var titleFocused: Bool
    @State private var step = Step.welcome
    /// Which way the pages are sliding (`PageSlide`).
    @State private var heading = Heading()
    /// When the page on screen arrived (`takesInput`).
    @State private var arrived = ContinuousClock.now
    @State private var way = Tidy.favorites
    @State private var ways: [Tidy: [Suggestion]] = [:]
    @State private var chosen: Set<String> = []
    @State private var look = Prefs.newFolderLook
    @State private var before = 0
    @State private var landed = 0
    @State private var shown = 0
    @State private var gaze = Gaze()
    @State private var glancing = false
    /// Buddy's glance down as your Dock folds into the first way. Kept, so that leaving the
    /// page, Not Now or closing the window stops it before it drafts anything.
    @State private var glance: Task<Void, Never>?
    /// Whether your picks have been put in the Dock preview yet (`draftIfNeeded`).
    @State private var drafted = false
    @State private var cheering = false
    @State private var applying = false
    @State private var height: CGFloat = 600
    /// The tallest of the pages shown over your Dock so far.
    @State private var dockPages: CGFloat = 0

    private var offered: [Suggestion] { ways[way] ?? [] }
    private var picks: [Suggestion] { offered.filter { chosen.contains($0.name) } }
    private var after: Int { store.dockIconCount(after: picks) }
    /// Keeping your favorites out comes first: it's the way the page starts.
    private var available: [Tidy] { Tidy.allCases.filter { !(ways[$0] ?? []).isEmpty } }
    /// Nothing in your Dock to sort: the folders page asks you to make a folder yourself.
    private var nothingToSort: Bool { step == .folders && available.isEmpty }
    /// The switch shows when it changes something: with few apps, both ways make the same folders.
    private var offersFavorites: Bool { available.count == 2 && ways[.favorites] != ways[.byKind] }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 20)
                    header
                    // A ZStack, so the page leaving and the page arriving overlap as they slide,
                    // their titles on one line. The pages over your Dock all take the room of the
                    // tallest, so going from one to the next, Buddy and the title stay put.
                    ZStack(alignment: .top) {
                        let page = step
                        pageBody
                            .id(page)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                if page.showsDock { dockPages = max(dockPages, height) }
                            }
                            .transition(reduceMotion ? .opacity : AnyTransition(PageSlide(heading: heading)))
                    }
                    .frame(minHeight: step.showsDock ? dockPages : nil, alignment: .top)
                    .padding(.top, 16)
                    Spacer(minLength: 20)
                }
                .frame(maxWidth: 900)
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, minHeight: height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            footer
        }
        .background(Color.welcomePage)
        .contentShape(Rectangle())
        .tracksPointer(gaze, in: "onboarding")   // only Buddy redraws as the pointer moves
        .onAppear {
            store.addingApps = false
            store.onboarding = true
            store.onboardingShowsDock = false
            before = store.dockIconCount
        }
        .onDisappear {
            stopGlance()
            store.onboarding = false
        }
        .onChange(of: step) {
            // VoiceOver starts each page at its title, once the page has slid in.
            Task {
                try? await Task.sleep(for: .milliseconds(450))
                titleFocused = true
            }
        }
    }

    // MARK: Buddy, the pages, the buttons

    /// Buddy and its line. It stays while the pages slide under it: it grows or shrinks, hops,
    /// and its bubble pops open again with each new line.
    private var header: some View {
        let size = step.buddySize
        let line = bubble
        let down = CGSize(width: 0, height: 1)
        // Buddy watches the pointer, glances down as your Dock tidies itself, and rests its eyes
        // on the Dock when it asks you to make a folder there.
        return WatchingBuddy(gaze: gaze, space: "onboarding", size: size, mood: cheering ? .happy : .calm,
                             fixed: glancing ? down : nil, resting: nothingToSort ? down : .zero,
                             greets: true, nudge: step.rawValue)
            .overlay(alignment: .topTrailing) {
                // The guides go on a container that's always there: on the bubble itself, which is
                // replaced with each line so it pops again, the overlay ignores them.
                ZStack { SpeechBubble(line ?? "").id(line) }
                    .besideBuddy(size)
                    .opacity(line == nil ? 0 : 1)
                    .accessibilityHidden(line == nil)
            }
    }

    private var bubble: String? {
        switch step {
        case .welcome: "Hi, I’m Buddy!"
        case .helper: nil
        case .folders: available.isEmpty ? "Nothing to sort yet." : chosen.isEmpty ? "Nothing to tuck away." : way.bubble
        case .look: "Now make them yours."
        case .done: "All tidy!"
        }
    }

    @ViewBuilder private var pageBody: some View {
        switch step {
        case .welcome: welcome
        case .helper: helper
        case .folders: folders
        case .look: lookPage
        case .done: done
        }
    }

    /// One row along the bottom: Back on the leading side, the dots in the middle, Not Now
    /// and the page's one main button on the trailing side. It doesn't move between pages.
    private var footer: some View {
        HStack(spacing: 12) {
            if let back = step.back {
                Button { if takesInput { go(back) } } label: {
                    Label("Back", systemImage: "chevron.left").labelStyle(.titleAndIcon)
                }
                .keyboardShortcut(.cancelAction)
                .disabled(applying)
                .accessibilityIdentifier("onboarding-back")
                .transition(.opacity)
            }
            Spacer(minLength: 0)
            if offersNotNow {
                Button("Not Now") { skip() }
                    .disabled(applying)
                    .accessibilityIdentifier(step == .helper ? "onboarding-helper-skip" : "onboarding-skip")
                    .transition(.opacity)
            }
            // One button that changes its words, so it stays put and its glass reshapes.
            Button(action: primaryAction) {
                Text(primaryTitle).contentTransition(.opacity)
            }
            .buttonStyle(.glassProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(primaryDisabled)
            .accessibilityIdentifier(primaryID)
        }
        .buttonStyle(.glass)
        .controlSize(.extraLarge)
        .overlay {
            if step != .helper { PageDots(step: step) }
        }
        .frame(maxWidth: 836)
        .padding(.horizontal, 32)
        .padding(.top, 12)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
    }

    private var offersNotNow: Bool { step == .helper || step == .folders || step == .look }

    private var primaryTitle: String {
        switch step {
        case .welcome: "Continue"
        case .helper: "Install Helper…"
        case .folders: available.isEmpty ? (applying ? "Applying…" : "Apply") : "Continue"
        case .look: applying ? "Applying…" : "Apply"
        case .done: "Done"
        }
    }

    private var primaryID: String {
        switch step {
        case .welcome: "onboarding-start"
        case .helper: "onboarding-helper"
        case .folders: available.isEmpty ? "onboarding-apply" : "onboarding-continue"
        case .look: "onboarding-apply"
        case .done: "onboarding-done"
        }
    }

    /// While Apply works the button stays blue and says "Applying…"; a second click does nothing.
    private var primaryDisabled: Bool {
        switch step {
        case .folders: available.isEmpty ? !store.hasChanges || cheering : chosen.isEmpty
        case .look: picks.isEmpty || cheering
        default: false
        }
    }

    private func primaryAction() {
        guard takesInput else { return }
        switch step {
        case .welcome:
            // The Mac App Store edition asks for its helper first: without it there's no Dock to show.
            if store.reachesDock { start() } else { go(.helper) }
        case .helper: if store.installHelper() { start() }
        case .folders:
            if available.isEmpty { applyPicks() } else {
                draftIfNeeded()
                go(.look)
            }
        case .look: applyPicks()
        case .done: close()
        }
    }

    /// Whether the page takes this click or key press. It doesn't in its first half second: a
    /// click then is the second half of a double-click on the page before, and would take two
    /// steps, or close the last page as it arrives. Nor for a key held down: holding Return
    /// would walk every page and apply.
    private var takesInput: Bool {
        guard ContinuousClock.now - arrived > .milliseconds(500) else { return false }
        // Only a key event can be asked whether it repeats.
        guard let event = NSApp.currentEvent, event.type == .keyDown else { return true }
        return !event.isARepeat
    }

    /// A page's words: its title, one line under it, then what the page is about.
    private func page<Content: View>(title: String, subtitle: String?, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.welcomeTitle)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            if let subtitle {
                Text(subtitle)
                    .font(.welcomeSubtitle)
                    .foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            content()
                .padding(.top, 24)
        }
        .multilineTextAlignment(.center)
    }

    // MARK: 1. Welcome

    private var welcome: some View {
        page(title: "Welcome to Dock Buddy", subtitle: "Folders for your Dock, so every app is easy to find.") {
            VStack(alignment: .leading, spacing: 20) {
                Feature(icon: .folder, title: "A tidier Dock",  // copy-lint: ignore caps - a row heading; rows use sentence case, as System Settings does
                        detail: "Your apps go into folders. Nothing is moved or deleted.")
                    .arrives(0)
                Feature(icon: .menuBar, title: "In the menu bar too",  // copy-lint: ignore caps - a row heading; rows use sentence case, as System Settings does
                        detail: "Your folders, one click away at the top of your screen.")
                    .arrives(1)
                Feature(icon: .undo, title: "Easy to undo",  // copy-lint: ignore caps - a row heading; rows use sentence case, as System Settings does
                        detail: "Put your old Dock back any time.")
                    .arrives(2)
            }
            .frame(maxWidth: 440)
        }
    }

    // MARK: The helper (Mac App Store edition only)

    private var helper: some View {
        page(title: "Connect to Your Dock",
             subtitle: "Dock Buddy uses a small helper to show and update your Dock. You install it once and can remove it in Settings.") {
            Text("Without it, your folders open from the menu bar.")
                .font(.welcomeRowDetail)
                .foregroundStyle(Color.ink2)
        }
    }

    // MARK: 2. Folders

    /// Your Dock, already sorted: the apps you open most stay where they are and the rest sit in
    /// folders by kind. A click leaves a folder out; one switch puts the favorites in folders too.
    private var folders: some View {
        let empty = available.isEmpty
        return page(title: empty ? "Make Your First Folder" : "Choose Your Folders",
                    subtitle: empty ? "Drag one app onto another in your Dock below."
                                    : "Click a folder to leave it out. Its apps stay in your Dock.") {
            if !empty {
                VStack(spacing: 20) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(128), spacing: 16), count: min(max(offered.count, 1), 6)),
                              spacing: 20) {
                        ForEach(Array(offered.enumerated()), id: \.element.id) { order, suggestion in
                            PickCard(suggestion: suggestion, look: look, chosen: chosen.contains(suggestion.name)) {
                                withAnimation(Motion.choose) {
                                    if !chosen.insert(suggestion.name).inserted { chosen.remove(suggestion.name) }
                                }
                                redraft()
                            }
                            .arrives(order)
                        }
                    }
                    if offersFavorites {
                        // copy-lint: ignore caps - a switch row, in sentence case as System Settings writes them
                        Toggle("Keep most-used apps in the Dock", isOn: Binding(
                            get: { way == .favorites },
                            set: { choose($0 ? .favorites : .byKind) }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.welcomeRowDetail)
                        .fixedSize()
                        .accessibilityIdentifier("onboarding-favorites")
                    }
                    Tally(count: after, before: before, size: 34)
                }
            }
        }
    }

    // MARK: 3. Look, and Apply

    private var lookPage: some View {
        page(title: "Pick a Look", subtitle: "How your folders look in the Dock. Change it any time in Settings.") {
            VStack(spacing: 24) {
                HStack(spacing: 6) {
                    ForEach(Array(LookPreset.all.enumerated()), id: \.element.id) { order, preset in
                        LookCard(preset: preset, apps: Array((picks.first?.apps ?? []).prefix(4)), chosen: look == preset.look) {
                            withAnimation(Motion.choose) { look = preset.look }
                            redraft()
                        }
                        .arrives(order)
                    }
                }
                Text("Your Dock restarts once to show your folders.")
                    .font(.welcomeRowDetail)
                    .foregroundStyle(Color.ink2)
            }
        }
    }

    // MARK: 4. Done

    private var done: some View {
        page(title: "Your Dock Is Ready", subtitle: nil) {
            VStack(spacing: 32) {
                Tally(count: shown, before: before, size: 64)
                HStack(alignment: .top, spacing: 24) {
                    Tip(icon: .folder, title: "Open a folder", detail: "Click it in your Dock, then an app.")  // copy-lint: ignore caps - a row heading; rows use sentence case, as System Settings does
                        .arrives(2)
                    Tip(icon: .menuBar, title: "Use the menu bar", detail: "Click Buddy at the top of your screen.")  // copy-lint: ignore caps - a row heading; rows use sentence case, as System Settings does
                        .arrives(3)
                    Tip(icon: .undo, title: "Undo any time", detail: "Choose File > Restore Previous Dock.")  // copy-lint: ignore caps - a row heading; rows use sentence case, as System Settings does
                        .arrives(4)
                }
            }
        }
        .task {
            // The count rolls down from your old Dock to your new one.
            shown = before
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.6)) { shown = landed }
        }
    }

    // MARK: Steps

    private func go(_ next: Step) {
        stopGlance()
        heading.forward = next > step
        arrived = .now
        withAnimation(Motion.page(reduceMotion)) {
            step = next
            store.onboardingShowsDock = next.showsDock && store.reachesDock
        }
    }

    /// The folders are worked out once, from your Dock as it is; Back and Continue keep them.
    /// Your Dock rises as it is, then folds into them: the change you're choosing, shown.
    private func start() {
        if ways.isEmpty {
            before = store.dockIconCount
            ways = Dictionary(uniqueKeysWithValues: Tidy.allCases.map { ($0, store.tidy($0)) })
            let first = available.first ?? .byKind
            way = first
            chosen = Set((ways[first] ?? []).map(\.name))
        }
        // Nothing loose in a Dock that already has folders (Help > Show Welcome, later on): the
        // pages that tidy have nothing to offer, so the welcome goes straight to its tips.
        if available.isEmpty && !store.saved.isEmpty {
            landed = store.dockIconCount + store.saved.filter(\.inDock).count
            before = landed
            rememberFinished()
            go(.done)
            return
        }
        go(.folders)
        glance = Task {
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(650)) }
            // Not Now, Back, Continue or a closed window in that time: nothing is drafted after it.
            guard !Task.isCancelled else { return }
            glancing = !reduceMotion
            redraft()
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { glancing = false }
        }
    }

    private func stopGlance() {
        glance?.cancel()
        glance = nil
        glancing = false
    }

    /// The switch: your favorites stay in the Dock, or go into folders with the rest. A folder
    /// you left out stays left out.
    private func choose(_ option: Tidy) {
        let leftOut = Set(offered.map(\.name)).subtracting(chosen)
        withAnimation(Motion.choose) {
            way = option
            chosen = Set((ways[option] ?? []).map(\.name)).subtracting(leftOut)
        }
        redraft()
    }

    private func redraft() {
        drafted = true
        withAnimation(Motion.dock(reduceMotion)) { store.draft(picks, look: look) }
    }

    /// Puts your picks in the Dock preview when they aren't there: the glance drafts them a
    /// moment after its page arrives (`start`), and Continue or Apply can come first. Picks
    /// already there are left alone, with anything you changed in the Dock yourself.
    private func draftIfNeeded() {
        if !drafted || !store.hasChanges { redraft() }
    }

    private func applyPicks() {
        guard !applying else { return }
        draftIfNeeded()
        withAnimation(Motion.choose) { applying = true }
        Task {
            // A beat for the button to show "Applying…" before the work holds up the window.
            try? await Task.sleep(for: .milliseconds(60))
            // Nothing waiting (the window closed in that beat, say): nothing to apply, or to cheer.
            guard store.hasChanges else { applying = false; return }
            Prefs.newFolderLook = look   // the look you picked is the one new folders get
            let made = store.folders.count - store.saved.count
            store.apply(quietly: true)
            applying = false
            // Apply worked when it left nothing waiting. When it couldn't, an alert says why and
            // your picks stay, so Apply can try again.
            guard store.errorMessage == nil, !store.hasChanges else { return }
            rememberFinished()
            Feedback.applied.play()
            landed = store.dockIconCount + max(0, made)   // the apps side as it is now, plus the new folders
            withAnimation(Motion.choose) { cheering = true }   // Buddy's eyes smile and it hops
            go(.done)
        }
    }

    /// Your Dock is tidy, so the welcome is over, whatever happens to its last page: quit there
    /// or close the window, and it doesn't come back. The page itself stays until Done.
    private func rememberFinished() {
        Prefs.store.set(true, forKey: Prefs.onboarded)
    }

    private func close() {
        finish()
    }

    private func skip() {
        stopGlance()
        store.discardDrafts()
        finish()
    }
}

// MARK: - Sliding between pages

/// Which way the welcome's pages are moving. A class, so a page reads it as it moves.
private final class Heading {
    var forward = true
}

/// A page's slide: in from the trailing edge and out at the leading one going forward, the
/// other way going back. The way is read as the page moves, not when it was drawn: a page
/// that leaves after Back was last drawn while you were going forward, and would leave by
/// the wrong edge.
private struct PageSlide: Transition {
    let heading: Heading

    func body(content: Content, phase: TransitionPhase) -> some View {
        let arriving = phase == .willAppear
        MoveTransition(edge: arriving == heading.forward ? .trailing : .leading)
            .combined(with: .opacity)
            .apply(content: content, phase: phase)
    }
}

// MARK: - Icons, rows and tips

/// The three things the welcome promises, each with its own colour from Buddy's tabs, the
/// same on the first page and the last.
private enum FeatureIcon {
    case folder, menuBar, undo

    var symbol: String {
        switch self {
        case .folder: "folder.fill"
        case .menuBar: "menubar.rectangle"
        case .undo: "arrow.uturn.backward"
        }
    }

    var tile: Color {
        switch self {
        case .folder: .iconBlue
        case .menuBar: .iconPink
        case .undo: .iconYellow
        }
    }

    var glyph: Color { self == .undo ? .buddyEye : .white }
}

/// A solid tile with one bold symbol, as System Settings draws its icons.
private struct FeatureBadge: View {
    let icon: FeatureIcon

    var body: some View {
        Image(systemName: icon.symbol)
            .font(.welcomeIcon)
            .foregroundStyle(icon.glyph)
            .frame(width: 40, height: 40)
            .background(icon.tile, in: .rect(cornerRadius: 11, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A row on the first page: an icon, what you get, and one line on it.
private struct Feature: View {
    let icon: FeatureIcon
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            FeatureBadge(icon: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.welcomeRowTitle)
                Text(detail)
                    .font(.welcomeRowDetail)
                    .foregroundStyle(Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .combine)
    }
}

/// A tip on the last page: an icon, what to do, and how.
private struct Tip: View {
    let icon: FeatureIcon
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            FeatureBadge(icon: icon)
            Text(title).font(.welcomeRowTitle)
            Text(detail)
                .font(.welcomeRowDetail)
                .foregroundStyle(Color.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 240)   // wide enough that each tip's line stays on one line
        .accessibilityElement(children: .combine)
    }
}

/// Lets something arrive a beat after the one before it: it rises a little and fades in
/// (only fades under Reduce Motion).
private struct Arrival: ViewModifier {
    let order: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .task {
                try? await Task.sleep(for: Motion.stagger(order))
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Motion.arrive) { shown = true }
            }
    }
}

private extension View {
    func arrives(_ order: Int) -> some View { modifier(Arrival(order: order)) }
}

/// The number of icons in your Dock, large, with what it was. It rolls when it changes.
private struct Tally: View {
    let count: Int
    let before: Int
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(count, format: .number)
                .font(.system(size: size, weight: .bold))   // the title's weight, so the page is one voice
                .contentTransition(.numericText(value: Double(count)))
            let icons = count == 1 ? "icon" : "icons"
            Text(count < before ? "\(icons) in your Dock, down from \(before)" : "\(icons) in your Dock")
                .font(size > 40 ? .welcomeSubtitle : .welcomeRowDetail)
                .foregroundStyle(Color.ink2)
        }
        .animation(Motion.choose, value: count)
        .accessibilityElement(children: .combine)
    }
}

/// Where you are in the welcome: a dot per page, the current one long.
private struct PageDots: View {
    let step: Onboarding.Step

    var body: some View {
        let pages = Onboarding.Step.dotted
        HStack(spacing: 6) {
            ForEach(pages, id: \.self) { page in
                Capsule()
                    .fill(page == step ? Color.primary : Color.ink3)
                    .frame(width: page == step ? 20 : 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Page \((pages.firstIndex(of: step) ?? 0) + 1) of \(pages.count)")
    }
}

// MARK: - Choosing

/// A look to pick, shown on one of your own folders.
private struct LookCard: View {
    let preset: LookPreset
    let apps: [URL]
    let chosen: Bool
    let choose: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let tile: CGFloat = 72

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                FolderTileView(apps: apps, look: preset.look, size: tile)
                    .padding(4)
                    .overlay {
                        // Concentric with the tile: its corner (186 on the 1024 grid) plus the gap.
                        RoundedRectangle(cornerRadius: tile * 186 / 1024 + 4, style: .continuous)
                            .strokeBorder(chosen ? Color.accentColor : .clear, lineWidth: 2)
                    }
                    .scaleEffect(hovering && !reduceMotion ? 1.06 : 1)
                Text(preset.name)
                    .font(.welcomeRowDetail.weight(chosen ? .semibold : .regular))
                    .foregroundStyle(chosen ? Color.primary : Color.ink2)
            }
            .frame(width: 88)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)   // grows on hover, sinks while pressed, rings when chosen
        .onHover { over in withAnimation(Motion.hover) { hovering = over } }
        .accessibilityLabel(preset.name)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("onboarding-look-\(preset.name)")
    }
}

/// A folder onboarding offers. Chosen ones carry a tick; the others fade to grey.
struct PickCard: View {
    let suggestion: Suggestion
    let look: TileLook
    let chosen: Bool
    let toggle: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                            .foregroundStyle(chosen ? Color.white : Color.ink3, chosen ? Color.accentColor : Color.clear)
                            .background(Circle().fill(Color.welcomePage).padding(2))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .scaleEffect(hovering && !reduceMotion ? 1.05 : 1)
                Text(suggestion.name)
                    .font(.welcomeRowTitle)
                    .lineLimit(1)
                Text(chosen ? (suggestion.apps.count == 1 ? "1 app" : "\(suggestion.apps.count) apps") : "Left out")
                    .font(.welcomeRowDetail)
                    .foregroundStyle(Color.ink2)
            }
            .frame(width: 128)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)   // grows on hover, sinks while pressed, shows a tick
        .onHover { over in withAnimation(Motion.hover) { hovering = over } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(suggestion.name)
        .accessibilityValue(chosen ? (suggestion.apps.count == 1 ? "1 app" : "\(suggestion.apps.count) apps") : "Left out")
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        // One element in place of the button's own, so it needs the button's press back:
        // without it VoiceOver reads the card and can't turn it on or off.
        .accessibilityAction(.default, toggle)
        .accessibilityIdentifier("pick-\(suggestion.name)")
    }
}

// MARK: - Buddy's bubble

/// Buddy's line: one short sentence in a bubble beside its head, the tail pointing back at it.
/// It pops open a moment after it appears (fades in under Reduce Motion).
struct SpeechBubble: View {
    let line: String
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ line: String) { self.line = line }

    var body: some View {
        Text(line)
            .font(.welcomeBubble)
            .fixedSize()
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background {
                BubbleShape()
                    .fill(Color.welcomeCard)
                    .shadow(color: .black.opacity(0.1), radius: 6, y: 2)
                    .overlay(BubbleShape().stroke(Color.welcomeEdge, lineWidth: 1))
            }
            .scaleEffect(shown || reduceMotion ? 1 : 0.6, anchor: .bottomLeading)
            .opacity(shown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .seconds(0.3))
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : Motion.pop) { shown = true }
            }
            .accessibilityLabel("Buddy: \(line)")
    }

}

private extension View {
    /// Puts Buddy's bubble by the side of its head, the tail just off its body, without moving
    /// Buddy. Buddy is drawn on the icon's grid: its body ends at 83% across and starts 34% down.
    func besideBuddy(_ buddy: CGFloat) -> some View {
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
