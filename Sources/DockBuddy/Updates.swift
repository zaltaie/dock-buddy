#if DIRECT
import Combine
import Sparkle
import SwiftUI

/// The downloaded edition keeps itself up to date with Sparkle. Once a day it fetches the
/// appcast.xml attached to the latest GitHub release (`SUFeedURL` in Resources/Updates.plist)
/// and offers a newer version, which must be signed with the key in `SUPublicEDKey`.
///
/// Only the DockBuddyDirect target (`./build.sh --dmg`) sets `DIRECT` and links Sparkle. The
/// Mac App Store edition gets its updates from the store (App Review 2.4.5(vii)), and plain
/// `swift build` / `./build.sh` copies have no updater.
@MainActor
enum Updates {
    static let controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    static var updater: SPUUpdater { controller.updater }
    private static var started = false

    /// Starts the updater, so the daily check runs even if no one opens the menu. `AppDelegate`
    /// leaves it out of a launch that only opens an app from a Dock folder and quits: a check
    /// cut short there would still count as that day's, and a newer version would never be offered.
    static func start() {
        guard !started else { return }
        started = true
        controller.startUpdater()
    }
}

/// Dock Buddy → Check for Updates…, off while a check is already running.
struct CheckForUpdatesButton: View {
    @StateObject private var model = CheckForUpdatesModel()

    var body: some View {
        Button("Check for Updates…") { Updates.controller.checkForUpdates(nil) }
            .disabled(!model.canCheck)
    }
}

@MainActor
private final class CheckForUpdatesModel: ObservableObject {
    @Published var canCheck = false

    init() {
        Updates.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
    }
}

/// Settings → General → Updates.
struct UpdateSettings: View {
    @State private var automatic = Updates.updater.automaticallyChecksForUpdates

    var body: some View {
        Section {
            Toggle("Check for updates automatically", isOn: $automatic) // copy-lint: ignore caps - macOS settings rows use sentence case, as System Settings does
                .accessibilityIdentifier("settings-updates")
                .onChanged(of: automatic) { Updates.updater.automaticallyChecksForUpdates = automatic }
            Button("Check Now") { Updates.controller.checkForUpdates(nil) }
                .accessibilityIdentifier("settings-check-now")
                .onAppear { Updates.start() }
        } header: {
            Text("Updates")
        } footer: {
            Text("Once a day, Dock Buddy asks GitHub for a newer version. Nothing about you or your Dock is sent.")
                .foregroundStyle(.secondary)
        }
    }
}
#endif
