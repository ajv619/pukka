import SwiftUI

// AppTab encodes the top-level destinations. Lifted into AppSession so
// Home Screen quick actions and deep links can route to a tab before
// presenting the scan sheet on top of it.
//
// The Shop tab joined the rotation in v0.2 — buyers can browse what
// local consignment shops are listing without leaving the app that
// authenticates the pairs. It sits between Scan and History because the
// shop browse fits the "what could I buy" mental flow naturally between
// "scan a pair" and "what have I scanned before".
enum AppTab: Hashable {
    case scan       // primary: launch a scan
    case shop       // marketplace: browse local consignment shops
    case registry   // the shoe database: browse + add authenticated pairs
    case history    // secondary: browse past scans
    case account    // tertiary: identity, device, settings
}

// RootView is the routing layer. It watches AuthService and UserSettings to
// decide which flow to show: first-run onboarding, sign-in, or the main tab
// shell. Keeping routing here (not in PukkaApp) lets previews exercise each
// branch without spinning up the whole app.
struct RootView: View {
    @Environment(AuthService.self) private var auth
    @Environment(UserSettings.self) private var settings

    var body: some View {
        Group {
            if !settings.hasSeenOnboarding {
                OnboardingView()
                    .transition(.opacity)
            } else if auth.user == nil {
                SignInView()
                    .transition(.opacity)
            } else {
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: settings.hasSeenOnboarding)
        .animation(.smooth(duration: 0.35), value: auth.user?.id)
    }
}

// MainTabView uses iOS 18+'s value-based `Tab` API. On iOS 26 the tab bar
// is rendered as Liquid Glass automatically — no opt-in needed. Active and
// inactive symbol weights are also handled by the system, so the per-tab
// `.fill` switching that the old code did by hand is gone.
//
// The three tabs map directly to the simplified information architecture:
//   - Scan    : launching a new authentication is the app's job-to-be-done
//   - History : every scan ever taken, searchable and filterable
//   - Account : identity, device status, and per-device settings
struct MainTabView: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        @Bindable var session = session

        TabView(selection: $session.selectedTab) {
            Tab("Scan", systemImage: "viewfinder.circle.fill", value: AppTab.scan) {
                HomeView()
            }
            Tab("Shop", systemImage: "bag.fill", value: AppTab.shop) {
                MarketplaceView()
            }
            Tab("Registry", systemImage: "square.stack.3d.up.fill", value: AppTab.registry) {
                RegistryView()
            }
            Tab("History", systemImage: "clock.fill", value: AppTab.history) {
                LogView()
            }
            Tab("Account", systemImage: "person.crop.circle.fill", value: AppTab.account) {
                ProfileView()
            }
        }
        // Light selection haptic on tab change. The new `.sensoryFeedback`
        // modifier replaces the old `.onChange { Haptics.selection() }` with
        // a declarative trigger that the system can suppress under low-power
        // mode and Reduce Motion.
        .sensoryFeedback(.selection, trigger: session.selectedTab)
    }
}
