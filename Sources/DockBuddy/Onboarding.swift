import AppKit
import SwiftUI

/// First launch, four pages: what Dock Buddy does, the folders to keep, a look and Apply, then
/// what changed and where things are. Every folder is made from apps already in your Dock: the
/// suggested ones (the apps you open most stay out of them unless you say otherwise), or ones
/// you build yourself, clicking the apps that go in each.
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
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var titleFocused: Bool
    @State private var step = Step.welcome
    /// Which way the pages are sliding (`PageSlide`).
    @State private var heading = Heading()
    /// When the page on screen arrived (`takesInput`).
    @State private var arrived = ContinuousClock.now
    /// Suggested folders, or ones you build yourself.
    @State private var mode = FolderMode.suggested
    /// The folders you build, and the one the apps you click go into.
    @State private var own: [OwnFolder] = []
    @State private var editing: UUID?
    @FocusState private var naming: UUID?
    /// The apps in your Dock that aren't in a folder, as the welcome found them.
    @State private var dockApps: [DockApp] = []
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
    private var picks: [Suggestion] {
        switch mode {
        case .suggested: offered.filter { chosen.contains($0.name) }
        case .own: own.enumerated().filter { !$0.element.apps.isEmpty }.map { $0.element.suggestion(title(of: $0.offset)) }
        }
    }
    private var after: Int { store.dockIconCount(after: picks) }
    /// Keeping your favorites out comes first: it's the way the page starts.
    private var available: [Tidy] { Tidy.allCases.filter { !(ways[$0] ?? []).isEmpty } }
    /// Nothing in your Dock to sort or build from: the folders page asks you to make a folder
    /// in the Dock below.
    private var dockOnly: Bool { available.isEmpty && dockApps.isEmpty }
    private var nothingToSort: Bool { step == .folders && dockOnly }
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
                                // Build Your Own is the tallest by far; the other pages don't take its height.
                                if page.showsDock && !(page == .folders && mode == .own) { dockPages = max(dockPages, height) }
                            }
                            .transition(reduceMotion ? .opacity : pageSlide(heading))
                    }
                    .frame(minHeight: step.showsDock ? dockPages : nil, alignment: .top)
                    .padding(.top, 16)
                    Spacer(minLength: 20)
                }
                .frame(maxWidth: 900)
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, minHeight: height)
            }
            .bouncesOnlyWhenScrolling()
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
        .onChanged(of: step) {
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
        case .folders:
            if dockOnly { "Nothing to sort yet." }
            // Building your own, the count is Buddy's to say: the page has no room for it below.
            else if mode == .own { picks.isEmpty ? "Your Dock, your way." : after < before ? "\(after) icons, down from \(before)!" : "Looking tidy!" }
            else { chosen.isEmpty ? "Nothing to tuck away." : way.bubble }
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
            .prominentButton()
            .keyboardShortcut(.defaultAction)
            .disabled(primaryDisabled)
            .accessibilityIdentifier(primaryID)
        }
        .glassButton()
        .extraLargeControls()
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
        case .folders: dockOnly ? (applying ? "Applying…" : "Apply") : "Continue"
        case .look: applying ? "Applying…" : "Apply"
        case .done: "Done"
        }
    }

    private var primaryID: String {
        switch step {
        case .welcome: "onboarding-start"
        case .helper: "onboarding-helper"
        case .folders: dockOnly ? "onboarding-apply" : "onboarding-continue"
        case .look: "onboarding-apply"
        case .done: "onboarding-done"
        }
    }

    /// While Apply works the button stays blue and says "Applying…"; a second click does nothing.
    private var primaryDisabled: Bool {
        switch step {
        case .folders: dockOnly ? !store.hasChanges || cheering : picks.isEmpty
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
            if dockOnly { applyPicks() } else {
                // A name you typed reaches the Dock below when you leave its field; Continue may come first.
                if mode == .own { redraft() } else { draftIfNeeded() }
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
                    .contentTransition(.opacity)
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
    /// Or Build Your Own: make a folder, then click the apps that go in it.
    private var folders: some View {
        let subtitle = dockOnly ? "Drag one app onto another in your Dock below."
            : mode == .own ? fillingLine
            : "Click a folder to leave it out. Its apps stay in your Dock."
        return page(title: dockOnly ? "Make Your First Folder" : "Choose Your Folders", subtitle: subtitle) {
            if !dockOnly {
                VStack(spacing: mode == .own ? 16 : 20) {
                    if !available.isEmpty {
                        Picker("Folders", selection: Binding(get: { mode }, set: switchMode)) {
                            Text("Suggested").tag(FolderMode.suggested)
                            Text("Build Your Own").tag(FolderMode.own)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.large)
                        .fixedSize()
                        .accessibilityIdentifier("onboarding-mode")
                    }
                    switch mode {
                    case .suggested: suggested
                    case .own: builder
                    }
                    if mode == .suggested { Tally(count: after, before: before, size: 34) }
                }
            }
        }
    }

    private var suggested: some View {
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
        }
    }

    /// What a click on an app does now, as Build Your Own's subtitle.
    private var fillingLine: String {
        guard let index = own.firstIndex(where: { $0.id == editing }) else { return "Click an app to start a folder." }
        return "Click apps to put them in \(title(of: index))."
    }

    /// Your folders along the top, the one being filled ringed, then the apps in your Dock. A
    /// click puts an app in that folder, or takes it out again; an app in another folder moves.
    private var builder: some View {
        let filling = own.firstIndex { $0.id == editing }
        let homes = Dictionary(own.enumerated().flatMap { index, folder in folder.apps.map { (AppKey.of($0), index) } },
                               uniquingKeysWith: { first, _ in first })
        return VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(112), spacing: 12), count: min(own.count + 1, 7)), spacing: 12) {
                ForEach($own) { $folder in
                    let index = own.firstIndex { $0.id == folder.id } ?? 0
                    OwnFolderCard(folder: $folder, placeholder: title(of: index), look: look,
                                  filling: folder.id == editing, naming: $naming,
                                  select: { withAnimation(Motion.choose) { editing = folder.id } },
                                  delete: { deleteOwn(folder.id) })
                }
                NewFolderCard {
                    addOwn()
                    naming = editing   // a new folder's name is ready to type
                }
            }
            // Your Dock's apps in a tray of its own, two rows and a peek at the third, so the folders,
            // the count and the Dock below stay in view however many apps there are.
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68, maximum: 68), spacing: 4)], spacing: 12) {
                    ForEach(dockApps) { app in
                        let home = homes[app.key]
                        DockAppCell(app: app, inFolder: home.map { title(of: $0) }, inFilling: home != nil && home == filling) {
                            toggle(app)
                        }
                    }
                }
                .padding(16)
            }
            .bouncesOnlyWhenScrolling()
            .frame(maxWidth: 780, maxHeight: 160)
            .fixedSize(horizontal: false, vertical: true)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .onChanged(of: naming) { left, now in
            if let now { editing = now }       // clicking a name picks its folder
            if left != nil { redraft() }       // a name reaches the Dock below as you leave it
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
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .brisk(duration: 0.6)) { shown = landed }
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
            dockApps = store.looseDockApps.map(DockApp.init)
            ways = Dictionary(uniqueKeysWithValues: Tidy.allCases.map { ($0, store.tidy($0)) })
            let first = available.first ?? .byKind
            way = first
            chosen = Set((ways[first] ?? []).map(\.name))
            // Nothing to suggest, but apps to build from: the page starts on Build Your Own.
            if available.isEmpty && !dockApps.isEmpty {
                mode = .own
                addOwn()
            }
        }
        // Nothing loose in a Dock that already has folders (Help > Show Welcome, later on): the
        // pages that tidy have nothing to offer, so the welcome goes straight to its tips.
        if dockOnly && !store.saved.isEmpty {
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

    /// Suggested or Build Your Own. Each keeps its own picks, so switching back finds them.
    private func switchMode(_ next: FolderMode) {
        guard next != mode else { return }
        withAnimation(Motion.choose) {
            mode = next
            if next == .own && own.isEmpty { addOwn() }
        }
        redraft()
    }

    /// The name a folder you build gets when you leave its name empty, as Apply would number it.
    private func title(of index: Int) -> String {
        guard own.indices.contains(index) else { return "New Folder" }
        let name = own[index].name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { return name }
        return index == 0 ? "New Folder" : "New Folder \(index + 1)"
    }

    private func addOwn() {
        let folder = OwnFolder()
        withAnimation(Motion.choose) {
            own.append(folder)
            editing = folder.id
        }
    }

    private func deleteOwn(_ id: UUID) {
        withAnimation(Motion.choose) {
            own.removeAll { $0.id == id }
            if editing == id { editing = own.last?.id }
        }
        redraft()
    }

    /// Puts an app in the folder being filled, or takes it out of it. An app in another folder
    /// moves. With no folder yet, the first click makes one.
    private func toggle(_ app: DockApp) {
        if !own.contains(where: { $0.id == editing }) { addOwn() }
        guard let i = own.firstIndex(where: { $0.id == editing }) else { return }
        withAnimation(Motion.choose) {
            if own[i].apps.contains(where: { AppKey.of($0) == app.key }) {
                own[i].apps.removeAll { AppKey.of($0) == app.key }
            } else {
                for j in own.indices { own[j].apps.removeAll { AppKey.of($0) == app.key } }
                own[i].apps.append(app.url)
            }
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
@available(macOS 14, *)
private struct PageSlide: Transition {
    let heading: Heading

    func body(content: Content, phase: TransitionPhase) -> some View {
        let arriving = phase == .willAppear
        MoveTransition(edge: arriving == heading.forward ? .trailing : .leading)
            .combined(with: .opacity)
            .apply(content: content, phase: phase)
    }
}

/// The slide, or before macOS 14 a short one built from offsets that reads the way as it runs too.
private func pageSlide(_ heading: Heading) -> AnyTransition {
    if #available(macOS 14, *) { return AnyTransition(PageSlide(heading: heading)) }
    return .asymmetric(
        insertion: .modifier(active: OldPageSlide(heading: heading, arriving: true, active: true),
                             identity: OldPageSlide(heading: heading, arriving: true, active: false)),
        removal: .modifier(active: OldPageSlide(heading: heading, arriving: false, active: true),
                           identity: OldPageSlide(heading: heading, arriving: false, active: false)))
}

/// macOS 13's page slide: a page comes in from 60 points to one side and leaves to the other.
private struct OldPageSlide: ViewModifier {
    let heading: Heading
    let arriving: Bool
    let active: Bool

    func body(content: Content) -> some View {
        let fromTrailing = arriving == heading.forward
        content
            .offset(x: active ? (fromTrailing ? 60 : -60) : 0)
            .opacity(active ? 0 : 1)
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
            .background(icon.tile, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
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
                .rollsNumber(Double(count))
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
                            .replacesSymbol()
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

// MARK: - Building your own

/// How the folders page starts: the suggested folders, or ones you build.
enum FolderMode: Hashable { case suggested, own }

/// A folder you build on the welcome. Its name may be empty: it then gets "New Folder".
private struct OwnFolder: Identifiable, Equatable {
    let id = UUID()
    var name = ""
    var apps: [URL] = []

    /// As a pick for the Dock preview and Apply. The group only has to be unique.
    func suggestion(_ title: String) -> Suggestion {
        Suggestion(name: title, apps: apps, into: nil, group: "own-\(id.uuidString)", inDock: apps.count)
    }
}

/// An app in your Dock, with its name read once.
private struct DockApp: Identifiable {
    let url: URL
    let key: String
    let name: String
    var id: String { key }

    init(_ url: URL) {
        self.url = url
        key = AppKey.of(url)
        name = AppInfo.name(url)
    }
}

/// A folder you're building: its tile (ringed while the apps you click go into it), its name to
/// type, and how many apps it holds. The pointer over it shows a button that deletes it.
private struct OwnFolderCard: View {
    @Binding var folder: OwnFolder
    let placeholder: String
    let look: TileLook
    let filling: Bool
    var naming: FocusState<UUID?>.Binding
    let select: () -> Void
    let delete: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let tile: CGFloat = 64

    var body: some View {
        VStack(spacing: 6) {
            Button(action: select) {
                FolderTileView(apps: folder.apps, look: look, size: tile)
                    .padding(4)
                    .overlay {
                        // Concentric with the tile: its corner (186 on the 1024 grid) plus the gap.
                        RoundedRectangle(cornerRadius: tile * 186 / 1024 + 4, style: .continuous)
                            .strokeBorder(filling ? Color.accentColor : .clear, lineWidth: 2.5)
                    }
                    .scaleEffect(hovering && !reduceMotion ? 1.04 : 1)
            }
            .buttonStyle(.press)
            .overlay(alignment: .topLeading) {
                if hovering {
                    Button(action: delete) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Color.white, Color.ink3)
                            .background(Circle().fill(Color.welcomePage).padding(2))
                    }
                    .buttonStyle(.press)
                    .help("Delete Folder")
                    .accessibilityLabel("Delete \(placeholder)")
                    .transition(.opacity)
                }
            }
            .accessibilityLabel(placeholder)
            .accessibilityValue(count)
            .accessibilityAddTraits(filling ? [.isButton, .isSelected] : .isButton)
            TextField(placeholder, text: $folder.name)
                .textFieldStyle(.plain)
                .font(.welcomeRowTitle)
                .multilineTextAlignment(.center)
                .focused(naming, equals: folder.id)
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .background {
                    Capsule()
                        .fill(Color.primary.opacity(naming.wrappedValue == folder.id ? 0.07 : hovering ? 0.04 : 0))
                }
                .accessibilityLabel("Folder name")
                .accessibilityIdentifier("own-name")
            Text(count)
                .font(.welcomeRowDetail)
                .foregroundStyle(Color.ink2)
        }
        .frame(width: 112)
        .contentShape(Rectangle())
        .onHover { over in withAnimation(Motion.hover) { hovering = over } }
        .contextMenu { Button("Delete Folder", action: delete) }
        .accessibilityIdentifier("own-folder")
    }

    private var count: String {
        switch folder.apps.count {
        case 0: "Empty"
        case 1: "1 app"
        case let n: "\(n) apps"
        }
    }
}

/// The card after your folders that makes another.
private struct NewFolderCard: View {
    let add: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let tile: CGFloat = 64

    var body: some View {
        Button(action: add) {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: tile * 186 / 1024, style: .continuous)
                    .strokeBorder(Color.ink3, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .frame(width: tile, height: tile)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.welcomeAddGlyph)
                            .foregroundStyle(Color.ink2)
                    }
                    .padding(4)
                    .scaleEffect(hovering && !reduceMotion ? 1.04 : 1)
                Text("New Folder")
                    .font(.welcomeRowTitle)
                    .padding(.vertical, 4)
            }
            .frame(width: 112)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .onHover { over in withAnimation(Motion.hover) { hovering = over } }
        .accessibilityIdentifier("own-new-folder")
    }
}

/// An app in your Dock, to click into the folder you're filling. In it, it carries a tick; in
/// another of your folders, it fades and says which.
private struct DockAppCell: View {
    let app: DockApp
    /// The folder it's in, if any.
    let inFolder: String?
    /// Whether that's the folder being filled.
    let inFilling: Bool
    let toggle: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: toggle) {
            VStack(spacing: 4) {
                AppIcon(url: app.url, pixels: 128)
                    .frame(width: 44, height: 44)
                    .overlay(alignment: .topTrailing) {
                        if inFilling {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(Color.white, Color.accentColor)
                                .background(Circle().fill(Color.welcomePage).padding(1))
                                .offset(x: 6, y: -6)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .scaleEffect(hovering && !reduceMotion ? 1.08 : 1)
                Text(app.name)
                    .font(.welcomeAppName)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: 68)
            .opacity(inFolder != nil && !inFilling ? 0.35 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .onHover { over in withAnimation(Motion.hover) { hovering = over } }
        .help(inFolder.map { "In \($0)" } ?? app.name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(app.name)
        .accessibilityValue(inFolder.map { "In \($0)" } ?? "Not in a folder")
        .accessibilityAddTraits(inFilling ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, toggle)   // one element in place of the button's own
        .accessibilityIdentifier("own-app-\(app.name)")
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
        let radius = min(16, rect.height / 2)
        if #available(macOS 14, *) {
            return Path(roundedRect: rect, cornerRadius: radius, style: .continuous).union(tail)
        }
        // Before macOS 14 there's no union, and the outline is stroked, so it's drawn as one
        // line: the lower leading corner runs straight into the tail.
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.maxY), radius: radius)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY), radius: radius)
        path.addLine(to: CGPoint(x: rect.minX + 22, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX - 8, y: rect.maxY + 4))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - 12))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: radius)
        path.closeSubpath()
        return path
    }
}
