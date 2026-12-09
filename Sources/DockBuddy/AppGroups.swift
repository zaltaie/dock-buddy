import CoreServices
import Foundation

/// The kinds Dock Buddy groups apps by, after the iOS App Library: a few broad groups
/// instead of the App Store's two dozen categories, so a folder holds enough to be worth it.
enum AppGroup: String, CaseIterable, Sendable {
    case web = "Web"
    case social = "Social"
    case productivity = "Productivity"
    case creativity = "Creativity"
    case entertainment = "Entertainment"
    case reading = "Reading"
    case developer = "Developer Tools"
    case utilities = "Utilities"
    case games = "Games"
    case education = "Education"
    case finance = "Finance"
    case health = "Health & Fitness"
    case travel = "Travel"
    case lifestyle = "Lifestyle"

    var name: String { rawValue }

    /// Other names a folder of this kind may already have, compared without case,
    /// spaces or punctuation. Includes the App Store names earlier versions gave folders.
    var aliases: [String] {
        switch self {
        case .web: ["Browsers", "Browser", "Internet"]
        case .social: ["Social Networking", "Communication", "Messaging", "Chat", "Mail"]
        case .productivity: ["Work", "Office", "Business", "Notes", "Productivity & Finance"]
        case .creativity: ["Graphics Design", "Graphics & Design", "Design", "Photography", "Photo", "Photos", "Creative"]
        case .entertainment: ["Media", "Music", "Video", "TV"]
        case .reading: ["Books", "News", "Reference", "Information & Reading"]
        case .developer: ["Developer", "Development", "Dev", "Code", "Coding", "Programming"]
        case .utilities: ["Utility", "Tools", "System", "Other"]
        case .games: ["Game", "Board Games", "Gaming"]
        case .education: ["Learning", "School"]
        case .finance: ["Money"]
        case .health: ["Healthcare Fitness", "Health", "Fitness", "Medical", "Sports"]
        case .travel: ["Navigation", "Maps"]
        case .lifestyle: ["Food And Drink", "Food & Drink", "Shopping", "Shopping & Food", "Home"]
        }
    }

    /// Whether a folder with this name is a folder of this kind.
    func matches(folderName: String) -> Bool {
        let name = Self.fold(folderName)
        return !name.isEmpty && Self.names[self, default: []].contains(name)
    }

    /// Each kind's name and aliases, folded once rather than on every suggestion.
    private static let names = Dictionary(uniqueKeysWithValues: allCases.map { group in
        (group, Set(([group.rawValue] + group.aliases).map(fold)))
    })

    static func fold(_ s: String) -> String {
        s.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains).map(String.init).joined()
    }
}

/// Works out an app's group, quickly: the answer is kept per app, so it reads each
/// app's Info.plist once.
enum AppGroups {
    private static var cache: [String: AppGroup?] = [:]
    private static let lock = NSLock()   // the catalog classifies off the main thread

    static func group(of url: URL) -> AppGroup? {
        let path = url.path   // as given: asking again doesn't touch the disk
        if let known = lock.withLock({ cache[path] }) { return known }
        let info = Bundle(url: url)?.infoDictionary ?? [:]
        let group = classify(bundleID: info["CFBundleIdentifier"] as? String,
                             name: AppInfo.name(url),
                             category: info["LSApplicationCategoryType"] as? String)
        lock.withLock { cache[path] = group }
        return group
    }

    /// The name a new folder of this app gets, as iOS names a folder after its apps' kind.
    static func folderName(_ url: URL) -> String? { group(of: url)?.name }

    /// The rules, most certain first: apps we know by bundle ID, then by family of bundle ID,
    /// then the App Store category (with clear words in the name refining the catch-all
    /// Productivity and Utilities that many apps pick), then words in the name alone.
    static func classify(bundleID: String?, name: String, category: String?) -> AppGroup? {
        let id = bundleID?.lowercased() ?? ""
        if let known = known[id] { return known }
        if let family = families.first(where: { id.hasPrefix($0.prefix) }) { return family.group }
        let fromStore = category.flatMap(storeGroup)
        if let fromStore, fromStore != .productivity && fromStore != .utilities { return fromStore }
        return keywordGroup(id: id, name: name.lowercased()) ?? fromStore
    }

    private static func storeGroup(_ type: String) -> AppGroup? {
        let prefix = "public.app-category."
        guard type.hasPrefix(prefix) else { return nil }
        let kind = String(type.dropFirst(prefix.count))
        if kind.hasSuffix("-games") || kind == "games" { return .games }
        switch kind {
        case "utilities", "weather": return .utilities
        case "productivity", "business": return .productivity
        case "developer-tools": return .developer
        case "graphics-design", "photography": return .creativity
        case "music", "video", "entertainment": return .entertainment
        case "social-networking": return .social
        case "reference", "books", "news", "magazines": return .reading
        case "education": return .education
        case "finance": return .finance
        case "healthcare-fitness", "medical", "sports": return .health
        case "travel", "navigation": return .travel
        case "food-and-drink", "lifestyle", "shopping": return .lifestyle
        default: return nil
        }
    }

    /// Words that settle an app's kind when they're in its name or bundle ID.
    private static let keywords: [(words: [String], group: AppGroup)] = [
        (["browser"], .web),
        (["messenger", "whatsapp", "telegram", "signal", "slack", "discord", "zoom", "mail", "chat"], .social),
        (["terminal", "xcode", "ide", "git", "docker", "simulator", "sql", "postman", "vscode", "devtools"], .developer),
        (["photoshop", "lightroom", "illustrator", "premiere", "final cut", "logic pro", "davinci", "blender", "affinity", "sketch", "figma", "capture one", "pixelmator"], .creativity),
        (["spotify", "netflix", "vlc", "iina", "plex", "podcast", "player"], .entertainment),
        (["vpn", "cleaner", "unarchiver", "clipboard", "screenshot", "password", "backup", "uninstaller", "monitor"], .utilities),
        (["notes", "todo", "to do", "tasks", "calendar", "word", "excel", "powerpoint", "pdf", "notion", "obsidian"], .productivity),
        (["steam", "game"], .games),
    ]

    private static func keywordGroup(id: String, name: String) -> AppGroup? {
        let idWords = id.split(whereSeparator: { $0 == "." || $0 == "-" }).map(String.init)
        for rule in keywords {
            for word in rule.words {
                if word.contains(" ") ? name.contains(word) : (hasWord(name, word) || idWords.contains(word)) {
                    return rule.group
                }
            }
        }
        return nil
    }

    /// "Mail" in "Spark Mail", not "mail" in "Mailchimp-ish" words run together.
    private static func hasWord(_ text: String, _ word: String) -> Bool {
        text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { $0 == word }
    }

    private static let families: [(prefix: String, group: AppGroup)] = [
        ("com.jetbrains.", .developer),
        ("com.adobe.acrobat", .productivity), ("com.adobe.reader", .productivity),
        ("com.adobe.", .creativity),
        ("com.seriflabs.", .creativity),
        ("com.microsoft.vscode", .developer),
        ("com.microsoft.word", .productivity), ("com.microsoft.excel", .productivity),
        ("com.microsoft.powerpoint", .productivity), ("com.microsoft.onenote", .productivity),
        ("com.microsoft.teams", .social), ("com.microsoft.outlook", .social),
        ("com.microsoft.edge", .web),
    ]

    /// Apps that are common on a Mac, and Apple's own, whose App Store category is too broad
    /// to group by (Safari and Mail both say Productivity) or missing.
    private static let known: [String: AppGroup] = {
        var map: [String: AppGroup] = [:]
        func put(_ group: AppGroup, _ ids: [String]) { for id in ids { map[id] = group } }
        put(.web, ["com.apple.safari", "com.apple.safaritechnologypreview", "com.google.chrome", "com.google.chrome.canary",
                   "org.mozilla.firefox", "com.brave.browser", "company.thebrowser.browser", "company.thebrowser.dia",
                   "com.operasoftware.opera", "com.vivaldi.vivaldi", "app.zen-browser.zen", "com.kagi.kagimacos",
                   "org.chromium.chromium", "com.openai.atlas"])
        put(.social, ["com.apple.mail", "com.apple.mobilesms", "com.apple.facetime", "com.apple.mobilephone",
                      "com.apple.addressbook", "com.tinyspeck.slackmacgap", "com.hnc.discord", "us.zoom.xos",
                      "net.whatsapp.whatsapp", "desktop.whatsapp", "ru.keepcoder.telegram", "org.telegram.desktop",
                      "org.whispersystems.signal-desktop", "com.readdle.smartemail-mac", "com.superhuman.electron",
                      "com.skype.skype", "com.facebook.archon", "com.microsoft.outlook", "com.microsoft.teams2",
                      "com.google.gmail", "it.bloop.airmail2", "com.mimestream.mimestream"])
        put(.productivity, ["com.apple.ical", "com.apple.reminders", "com.apple.notes", "com.apple.freeform",
                            "com.apple.pages", "com.apple.numbers", "com.apple.keynote", "com.apple.stickies",
                            "com.apple.textedit", "com.apple.preview", "com.apple.journal", "notion.id", "md.obsidian",
                            "com.culturedcode.thingsmac", "com.todoist.mac.todoist", "net.shinyfrog.bear",
                            "com.lukilabs.lukiapp", "com.evernote.evernote", "com.microsoft.to-do-mac",
                            "com.flexibits.fantastical2.mac", "com.openai.chat", "com.anthropic.claudefordesktop",
                            "com.linear", "com.amazon.kindle"])
        put(.creativity, ["com.apple.photos", "com.apple.photobooth", "com.apple.generativeplaygroundapp",
                          "com.apple.finalcut", "com.apple.logic10", "com.apple.garageband10", "com.apple.imovieapp",
                          "com.apple.mainstageapp", "com.apple.motionapp", "com.apple.compressor", "com.apple.pixelmator",
                          "com.pixelmatorteam.pixelmator.x", "com.figma.desktop", "com.bohemiancoding.sketch3",
                          "com.blackmagic-design.davinciresolve", "org.blenderfoundation.blender", "com.apple.sfsymbols",
                          "com.apple.image_capture", "com.apple.fontbook", "com.apple.digitalcolormeter", "com.apple.colorsyncutility"])
        put(.entertainment, ["com.apple.music", "com.apple.tv", "com.apple.podcasts", "com.spotify.client",
                             "com.colliderli.iina", "org.videolan.vlc", "com.apple.quicktimeplayerx", "com.shazam.mac.shazam",
                             "tv.plex.desktop", "com.netflix.netflix"])
        put(.reading, ["com.apple.ibooksx", "com.apple.news", "com.apple.dictionary", "developer.apple.wwdc-release",
                       "com.reederapp.5.macos", "com.ranchero.netnewswire-evergreen"])
        put(.developer, ["com.apple.dt.xcode", "com.apple.terminal", "com.apple.console", "com.apple.scripteditor2",
                         "com.apple.testflight", "com.apple.dt.instruments", "com.apple.automator",
                         "com.googlecode.iterm2", "dev.warp.warp-stable", "com.mitchellh.ghostty", "com.todesktop.230313mzl4w4u92",
                         "com.sublimetext.4", "com.github.githubclient", "com.docker.docker", "com.postmanlabs.mac",
                         "com.google.android.studio", "com.fournova.tower3", "com.t3tools.t3code", "dev.zed.zed"])
        put(.utilities, ["com.apple.systempreferences", "com.apple.appstore", "com.apple.activitymonitor",
                         "com.apple.diskutility", "com.apple.calculator", "com.apple.clock", "com.apple.findmy",
                         "com.apple.passwords", "com.apple.home", "com.apple.magnifier", "com.apple.screencontinuity",
                         "com.apple.weather", "com.apple.shortcuts", "com.apple.voicememos", "com.apple.apps.launcher",
                         "com.apple.screenshot.launcher", "com.apple.siri.launcher", "com.apple.backup.launcher",
                         "com.apple.exposelauncher", "com.apple.printcenter", "com.apple.systemprofiler",
                         "com.1password.1password", "com.bitwarden.desktop", "com.raycast.macos", "com.runningwithcrayons.alfred"])
        put(.games, ["com.apple.chess", "com.apple.games", "com.valvesoftware.steam"])
        put(.finance, ["com.apple.stocks"])
        put(.travel, ["com.apple.maps"])
        return map
    }()
}

/// Every app on this Mac, with its group and when you last opened it (from Spotlight).
/// Built off the main thread, so suggestions can look past your Dock without waiting on disk.
struct AppCatalog: Sendable {
    struct Entry: Sendable, Hashable {
        let url: URL
        let key: String
        let group: AppGroup
        let lastUsed: Date?
        let uses: Int
    }

    var entries: [Entry] = []
    var scanned: Date = .distantPast

    /// Apps you've opened lately, most used first: the ones worth offering beside your Dock.
    func recent(within days: Double = 30, now: Date = .now) -> [Entry] {
        let since = now.addingTimeInterval(-days * 86_400)
        return entries
            .filter { ($0.lastUsed ?? .distantPast) >= since }
            .sorted { ($0.uses, $0.lastUsed ?? .distantPast) > ($1.uses, $1.lastUsed ?? .distantPast) }
    }

    /// Reads every installed app. About 100 apps take a few tens of milliseconds; call it
    /// off the main thread.
    static func scan(now: Date = .now) -> AppCatalog {
        let own = Bundle.main.bundleIdentifier?.lowercased()
        let entries: [Entry] = AppInfo.installed().compactMap { url in
            // Dock Buddy itself (any edition) never goes in a folder.
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier?.lowercased(),
                  id != own, !id.contains("dockbuddy") else { return nil }
            let info = bundle.infoDictionary ?? [:]
            // Menu bar helpers, login items and URL handlers don't belong in a folder.
            if (info["LSUIElement"] as? Bool) == true || (info["LSUIElement"] as? String) == "1"
                || (info["LSBackgroundOnly"] as? Bool) == true { return nil }
            let name = AppInfo.name(url).lowercased()
            if ["uninstall", "installer", "updater", "helper", "url handler"].contains(where: name.contains) { return nil }
            guard let group = AppGroups.group(of: url) else { return nil }
            let usage = Self.usage(url)
            return Entry(url: url, key: AppKey.of(url), group: group, lastUsed: usage.last, uses: usage.count)
        }
        return AppCatalog(entries: entries, scanned: now)
    }

    /// One app's use count, for when the whole scan isn't back yet.
    static func uses(of url: URL) -> Int { usage(url).count }

    private static func usage(_ url: URL) -> (last: Date?, count: Int) {
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else { return (nil, 0) }
        let last = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        let count = (MDItemCopyAttribute(item, "kMDItemUseCount" as CFString) as? NSNumber)?.intValue ?? 0
        return (last, count)
    }
}
