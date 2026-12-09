import AppKit

/// The app's few settings. Test mode keeps its own, so a test run never marks
/// onboarding as done for the real app.
enum Prefs {
    static let store: UserDefaults = {
        #if DEBUG
        if TestMode.dir != nil { return UserDefaults(suiteName: "local.dockbuddy.test") ?? .standard }
        #endif
        return .standard
    }()
    static let sounds = "playSounds"
    static let autoApply = "autoApply"
    static let onboarded = "onboarded"
    static let menuBarIcon = "menuBarIcon"
    static let launcherSize = "launcherSize"
    static let suggestionsShown = "suggestionsExpanded"
    /// Whether suggestions are offered at all: in the sidebar and when you have no folders.
    static let showSuggestions = "showSuggestions"
    static let hiddenSuggestions = "hiddenSuggestions"
    static let leftOutApps = "leftOutApps"
    static let dockBackground = "dockBackground"
    private static let newLook = "newFolderLook"
    private static let iconsDarkKey = "folderIconsDark"
    private static let openersDarkKey = "appIconsDark"

    /// Whether the folder icons on disk were drawn for dark mode. Nil before the first Apply.
    static var iconsDark: Bool? {
        get { store.object(forKey: iconsDarkKey) as? Bool }
        set { store.set(newValue, forKey: iconsDarkKey) }
    }

    /// Whether the app icons in the folders on disk (`AppOpener`) were drawn for dark mode.
    static var openersDark: Bool? {
        get { store.object(forKey: openersDarkKey) as? Bool }
        set { store.set(newValue, forKey: openersDarkKey) }
    }

    /// The look new folders start with: yours, once you pick one in Settings or in the welcome.
    static var newFolderLook: TileLook {
        get {
            store.data(forKey: newLook).flatMap { try? JSONDecoder().decode(TileLook.self, from: $0) } ?? .glass
        }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: newLook) }
    }
}

/// Sound and a trackpad tap for the moments that matter, once each. Sounds follow the
/// Play Sounds setting; the trackpad only taps while a finger is on it.
@MainActor
enum Feedback {
    case made      // a new folder: a pop
    case applied   // your Dock changed: a chime
    case lineUp    // a dragged app is over a drop target

    static var soundsOn: Bool { Prefs.store.object(forKey: Prefs.sounds) as? Bool ?? true }

    func play() {
        let sound: String?
        let pattern: NSHapticFeedbackManager.FeedbackPattern
        switch self {
        case .made: (sound, pattern) = ("Pop", .levelChange)
        case .applied: (sound, pattern) = ("Glass", .generic)
        case .lineUp: (sound, pattern) = (nil, .alignment)
        }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
        if let sound, Self.soundsOn, let player = NSSound(named: sound) {
            player.stop()   // the same sound twice in a row plays twice
            player.play()
        }
    }
}
