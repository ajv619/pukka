import SwiftUI
import UIKit

@main
struct PukkaApp: App {
    // AppDelegate adaptor is the only reliable way to catch a Home Screen
    // quick action both on cold start (configurationForConnecting) and while
    // the app is already running (performActionFor). SwiftUI alone doesn't
    // expose either hook yet.
    @UIApplicationDelegateAdaptor(PukkaAppDelegate.self) private var appDelegate
    @State private var session = AppSession()

    init() {
        // Register bundled fonts (Poppins) before SwiftUI builds any view
        // hierarchy. Times New Roman is already loaded by iOS; this call
        // is a no-op for it. Safe to call multiple times — see
        // PukkaFont.register() for the "already registered" handling.
        PukkaFont.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(session.scanStore)
                .environment(session.coordinator)
                .environment(session.auth)
                .environment(session.settings)
                .environment(session.marketplace)
                .environment(session.photoSession)
                .environment(session.catalogStore)
                .tint(PukkaTheme.accent)
                .preferredColorScheme(session.settings.colorScheme)
                .task { handlePendingShortcut() }
                .onReceive(NotificationCenter.default.publisher(for: .pukkaShortcutTriggered)) { note in
                    if let type = note.object as? String {
                        handleShortcut(type: type)
                    }
                }
        }
    }

    // Cold-start entry point: the adaptor stashes the shortcut type in a
    // static property before our SwiftUI hierarchy exists. We drain it on
    // the first render.
    private func handlePendingShortcut() {
        guard let type = PukkaAppDelegate.pendingShortcutType else { return }
        PukkaAppDelegate.pendingShortcutType = nil
        handleShortcut(type: type)
    }

    private func handleShortcut(type: String) {
        guard type == PukkaShortcut.startScan else { return }
        // Don't trigger a scan if the user hasn't finished onboarding or
        // signed in — the scan UI assumes both.
        guard session.settings.hasSeenOnboarding, session.auth.user != nil else { return }
        session.selectedTab = .scan
        session.coordinator.startScan()
    }
}

// MARK: - Shortcut item types

// Central registry of shortcut types so the Info.plist string and the code
// stay in sync. Adding a new shortcut = one entry here + one Info.plist dict.
enum PukkaShortcut {
    static let startScan = "com.pukka.app.scan"
}

extension Notification.Name {
    static let pukkaShortcutTriggered = Notification.Name("PukkaShortcutTriggered")
}

// MARK: - AppDelegate (shortcut plumbing only)

final class PukkaAppDelegate: NSObject, UIApplicationDelegate {
    // Captured on cold start before SwiftUI is ready to receive a notification.
    // Read and cleared in the App's .task once on first appear.
    static var pendingShortcutType: String?

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let shortcut = options.shortcutItem {
            Self.pendingShortcutType = shortcut.type
        }
        return UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    }

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        NotificationCenter.default.post(
            name: .pukkaShortcutTriggered,
            object: shortcutItem.type
        )
        completionHandler(true)
    }
}

// MARK: - AppSession

// AppSession owns every singleton the app needs. Keeping them on one object
// means the scene only injects one environment root and every view can pull
// whichever pieces it cares about. If the surface grows (push notifications,
// cloud sync, etc.) they slot in here.
//
// @MainActor matches the services it holds (AuthService, ScanStore,
// UserSettings, ScanCoordinator are all @MainActor). Without this, init()
// would run nonisolated and couldn't call those MainActor-isolated inits
// synchronously — which is exactly what the Swift 5.9 compiler complains
// about. Since SwiftUI's App evaluates on the main actor anyway, marking
// AppSession MainActor is free.
@Observable
@MainActor
final class AppSession {
    let auth: AuthService
    let scanStore: ScanStore
    let coordinator: ScanCoordinator
    let settings: UserSettings
    let pi: any PiClient
    // v0.2 additions: marketplace data + per-scan photo session.
    // Both are MainActor @Observable stores; views read through the
    // SwiftUI Environment just like the existing services.
    let marketplace: MarketplaceStore
    let photoSession: PhotoSessionStore
    // Shoe database (catalog) — the registry resellers add pairs into.
    let catalog: any CatalogClient
    let catalogStore: CatalogStore

    // Tab selection lives here (not in MainTabView) so the Home Screen quick
    // action can push the user to the Scan tab before surfacing the scan flow.
    var selectedTab: AppTab = .scan

    init() {
        // RoutingPiClient hits the real Pi when a scanner address is set in
        // Settings, and falls back to MockPiClient otherwise — so the app is
        // fully runnable with no hardware and switches to the real scanner the
        // moment a teammate enters the Pi's address. See Core/PiClient.swift.
        let client: any PiClient = RoutingPiClient()
        let store = ScanStore()
        self.pi = client
        self.scanStore = store
        self.auth = AuthService()
        self.settings = UserSettings()
        self.coordinator = ScanCoordinator(client: client, store: store)
        self.marketplace = MarketplaceStore()
        self.photoSession = PhotoSessionStore()

        // Catalog routes to the real Docker backend when a database address is
        // set in Settings, else an in-memory mock — same pattern as the Pi client.
        let catalog: any CatalogClient = RoutingCatalogClient()
        self.catalog = catalog
        self.catalogStore = CatalogStore(client: catalog)
    }
}
