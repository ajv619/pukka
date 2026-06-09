import SwiftUI

// HomeView is the Scan tab. The redesign collapses the old layout into one
// idea: this screen exists to launch a scan. Everything else is supporting
// material.
//
// Information architecture (per WWDC25 "Design foundations"):
//   - Removed the time-of-day greeting. It was non-essential and pushed the
//     primary CTA below the fold on small phones.
//   - Moved profile access to a toolbar avatar (trailing). Tapping it routes
//     to the Account tab — quick reach, no extra navigation depth.
//   - Moved the device-status pill into the toolbar (leading). It's an
//     orientation cue, not part of the content.
//   - Recent scans collapse into "the last three" with a tap-through to
//     History when there's more. Progressive disclosure: the full list lives
//     on its own tab.
//
// Visual design (per WWDC25 Liquid Glass):
//   - The hero scan launcher is a tinted Liquid Glass surface with the brand
//     accent. Interactive glass — taps press inward, the system animates.
//   - Recent scans are wrapped in a GlassEffectContainer so the row glass
//     surfaces blend/morph cleanly on scroll and on appear.
//   - Concentric corner radii: outer launcher uses `.hero` (36), inner rows
//     use `.medium` (20). Padding inside the launcher matches `.hero - .medium`.

struct HomeView: View {
    @Environment(AuthService.self) private var auth
    @Environment(AppSession.self) private var session
    @Environment(ScanStore.self) private var store
    @Environment(ScanCoordinator.self) private var coordinator

    // Secondary capture sheet. Lives here (not on the coordinator) because
    // the photo capture is a self-contained user flow that doesn't drive
    // the scan state machine. If we later wire reference photos into the
    // Pi authentication request, this state hops to the coordinator.
    @State private var showingPhotoCapture = false

    var body: some View {
        @Bindable var coordinator = coordinator

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    scanLauncher
                    secondaryActions
                    recentScansSection
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            // Soft scroll edge effect (per WWDC25 "Get to know the new
            // design system") — content fades behind the floating toolbar
            // instead of butting up against a hard divider.
            .scrollEdgeEffectStyle(.soft, for: .top)
            .navigationTitle("Pukka")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    deviceStatusPill
                }
                ToolbarItem(placement: .topBarTrailing) {
                    accountButton
                }
            }
            .fullScreenCover(isPresented: $coordinator.isPresentingScan) {
                ScanFlowView(onDismiss: { coordinator.reset() })
            }
            .sheet(isPresented: $showingPhotoCapture) {
                ImageCaptureView()
                    .presentationDetents([.large])
            }
        }
    }

    // MARK: - Secondary actions
    //
    // Two-up tile row below the hero. Today: "Add reference photos"
    // (opens the new image capture flow) and "Shop locally" (deep links
    // to the Shop tab). Both are glass tiles tinted with the brand
    // accent at low opacity so they read as adjacent to the hero
    // without competing with it.
    //
    // The italic-Times caption under each tile names the next action,
    // per the design system — that's the actionable-prompt slot.

    private var secondaryActions: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                actionTile(
                    title: "Capture photos",
                    prompt: "Top, sole, tags, receipts.",
                    symbol: "camera.viewfinder",
                    isDestructive: false
                ) {
                    showingPhotoCapture = true
                    Haptics.impact(.light)
                }

                actionTile(
                    title: "Shop locally",
                    prompt: "See what nearby shops have.",
                    symbol: "bag.fill",
                    isDestructive: false
                ) {
                    session.selectedTab = .shop
                    Haptics.impact(.light)
                }
            }

            actionTile(
                title: "Add a shoe",
                prompt: "Register a pair to the database.",
                symbol: "plus.square.on.square",
                isDestructive: false
            ) {
                session.selectedTab = .registry
                Haptics.impact(.light)
            }
        }
    }

    private func actionTile(
        title: String,
        prompt: String,
        symbol: String,
        isDestructive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(PukkaTheme.accent)
                Text(title)
                    .font(.pukkaDisplay(.headline, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(prompt)
                    .actionablePrompt(style: .caption)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .buttonStyle(.plain)
        .glassEffect(
            .regular.tint(PukkaTheme.accent.opacity(0.10)).interactive(),
            in: .rect(cornerRadius: PukkaTheme.Radius.medium)
        )
        .accessibilityLabel("\(title). \(prompt)")
    }

    // MARK: - Toolbar pieces

    /// Compact "Ready" / "Connecting" indicator. Glass capsule with the brand
    /// accent so it matches the launcher below — visually, this pill and the
    /// big scan card are the same idea expressed at two scales.
    private var deviceStatusPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.caption.weight(.semibold))
            Text("Ready")
                .font(.system(.caption, design: .rounded, weight: .semibold))
        }
        .foregroundStyle(PukkaTheme.accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .glassEffect(.regular.tint(PukkaTheme.accent.opacity(0.18)), in: .capsule)
        .accessibilityLabel("Pukka scanner ready")
    }

    /// Avatar puck in the trailing toolbar slot. Tap → Account tab. Replaces
    /// the old behavior where users had to leave the scan flow's mental
    /// model to find the Profile tab.
    private var accountButton: some View {
        Button {
            session.selectedTab = .account
        } label: {
            avatar
                .frame(width: 32, height: 32)
        }
        .accessibilityLabel("Account")
        .accessibilityHint("Open your profile and settings")
    }

    @ViewBuilder
    private var avatar: some View {
        if let data = auth.user?.avatarData, let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .clipShape(Circle())
        } else {
            ZStack {
                Circle()
                    .fill(PukkaTheme.accent.opacity(0.2))
                Text(initials)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(PukkaTheme.accent)
            }
        }
    }

    private var initials: String {
        guard let name = auth.user?.displayName, !name.isEmpty else { return "U" }
        let parts = name.split(separator: " ", omittingEmptySubsequences: true)
        if parts.count >= 2 {
            return (parts[0].prefix(1) + parts[1].prefix(1)).uppercased()
        }
        return name.prefix(1).uppercased()
    }

    // MARK: - Hero scan launcher

    /// The single most important pixel real-estate in the app. Big, glass,
    /// tinted with the brand accent, interactive (presses inward). The card
    /// itself is the affordance — no separate "Scan" button needed.
    private var scanLauncher: some View {
        Button {
            coordinator.startScan()
        } label: {
            ZStack {
                // Decorative oversized viewfinder symbol bleeding off the
                // top-right. Sits on top of the glass tint so it reads as
                // texture, not content.
                Image(systemName: "viewfinder")
                    .font(.system(size: 280, weight: .regular))
                    .foregroundStyle(.white.opacity(0.10))
                    .rotationEffect(.degrees(-12))
                    .offset(x: 100, y: -40)
                    .clipped()

                VStack(alignment: .leading, spacing: 14) {
                    Spacer()
                    Text("Scan a pair")
                        .font(.pukkaDisplay(.largeTitle))
                        .foregroundStyle(.white)
                    Text("Tap to start. Your Pukka scanner takes it from here.")
                        .font(.system(.callout, design: .rounded, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(2)
                    HStack {
                        Spacer()
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 44, weight: .bold))
                            .foregroundStyle(.white)
                            .accessibilityHidden(true)
                    }
                }
                .padding(24)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 280)
        }
        .buttonStyle(.plain)
        // Tinted, interactive Liquid Glass. `.interactive()` gives the press
        // animation for free; the brand accent tint keeps the card on-brand
        // without resorting to a heavy gradient fill.
        .glassEffect(
            .regular.tint(PukkaTheme.accent.opacity(0.85)).interactive(),
            in: .rect(cornerRadius: PukkaTheme.Radius.hero)
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: coordinator.isPresentingScan) { _, new in new }
        .accessibilityLabel("Scan a pair of sneakers")
        .accessibilityHint("Starts a new scan on your Pukka scanner")
    }

    // MARK: - Recent scans

    /// "The last three." If the user has more, the section header tips them
    /// toward the History tab. No "View all" button — the tab bar is the
    /// view-all affordance, per HIG.
    @ViewBuilder
    private var recentScansSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Recent")
                    .font(.pukkaDisplay(.title3))
                Spacer()
                if store.records.count > 3 {
                    Text("\(store.records.count) total")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            if store.records.isEmpty {
                emptyRecent
            } else {
                // GlassEffectContainer lets sibling glass surfaces blend
                // their edges and morph cleanly when rows enter/leave. Per
                // WWDC25 "Build a SwiftUI app with the new design", this is
                // the canonical pattern for a vertical stack of glass cards.
                GlassEffectContainer(spacing: 10) {
                    VStack(spacing: 10) {
                        ForEach(Array(store.records.prefix(3))) { record in
                            NavigationLink(value: record) {
                                ScanRowView(record: record)
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .glassEffect(
                                        .regular,
                                        in: .rect(cornerRadius: PukkaTheme.Radius.medium)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .navigationDestination(for: ScanRecord.self) { record in
                    LogDetailView(record: record)
                }
            }
        }
    }

    /// System-style empty state. Replaces the placeholder mascot card — the
    /// new design system encourages using `ContentUnavailableView` here so
    /// the look matches Mail, Reminders, and the rest of the platform.
    private var emptyRecent: some View {
        ContentUnavailableView {
            Label("No scans yet", systemImage: "shoeprints.fill")
        } description: {
            Text("Your first scan will land here.")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .glassCard(radius: PukkaTheme.Radius.medium)
    }
}
