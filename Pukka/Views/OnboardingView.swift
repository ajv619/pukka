import SwiftUI

// OnboardingView is the three-card welcome flow that runs once on first
// launch. The redesign keeps the same three pages and the same color
// progression (jade → coral → indigo) but redoes the chrome around them:
//
//   - Action buttons use `.buttonStyle(.glassProminent)` and
//     `.controlSize(.extraLarge)`. The new Liquid Glass button styles give
//     us the press behavior, focus outline, and tint blending for free.
//   - Skip uses `.buttonStyle(.glass)` so the secondary action reads as
//     subordinate without dropping to a bare text button.
//   - The page indicator is the system one — same as iOS Photos onboarding.
//   - Hero icons live above pulsing rings, mirroring the orb pattern in
//     the scan flow. Continuity per WWDC25: the user sees the same shape
//     language used consistently across screens.

struct OnboardingView: View {
    @Environment(UserSettings.self) private var settings

    @State private var page = 0

    private struct Page {
        let title: String
        let body: String
        let systemImage: String
        let tint: Color
    }

    private let pages: [Page] = [
        .init(
            title: "Know what's real.",
            body: "Pukka authenticates sneakers in seconds using your Pukka scanner.",
            systemImage: "checkmark.seal.fill",
            tint: PukkaTheme.accent
        ),
        .init(
            title: "Point, scan, done.",
            body: "Place the shoe on your scanner. We'll capture the angles we need.",
            systemImage: "camera.aperture",
            tint: Color(hex: 0xFF6B6B)
        ),
        .init(
            title: "Verdict in seconds.",
            body: "See confidence scores, stitch and material notes, and a full history of every scan.",
            systemImage: "sparkles",
            tint: Color(hex: 0x7B7AE6)
        )
    ]

    var body: some View {
        ZStack {
            backgroundWash
                .ignoresSafeArea()
                .animation(.smooth(duration: 0.6), value: page)

            VStack {
                Spacer()
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { i in
                        pageView(pages[i])
                            .tag(i)
                            .padding(.horizontal, 20)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                .frame(maxHeight: .infinity)

                actions
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Pieces

    private var backgroundWash: some View {
        let tint = pages[page].tint
        return LinearGradient(
            colors: [
                tint.opacity(0.85),
                tint.opacity(0.5),
                Color(hex: 0x121214)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func pageView(_ p: Page) -> some View {
        VStack(spacing: 28) {
            ZStack {
                PulsingRing(color: .white, size: 240)
                Image(systemName: p.systemImage)
                    .font(.system(size: 72, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 160, height: 160)
                    .glassEffect(
                        .regular.tint(p.tint.opacity(0.55)),
                        in: .circle
                    )
            }
            .accessibilityHidden(true)

            VStack(spacing: 12) {
                Text(p.title)
                    .font(.pukkaDisplay(.largeTitle))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                Text(p.body)
                    .font(.system(.title3, design: .rounded, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(p.title). \(p.body)")
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button {
                if page == pages.count - 1 {
                    settings.hasSeenOnboarding = true
                } else {
                    withAnimation { page += 1 }
                }
            } label: {
                Label(
                    page == pages.count - 1 ? "Get started" : "Continue",
                    systemImage: page == pages.count - 1 ? "arrow.right" : "chevron.right"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .tint(.white)
            .foregroundStyle(.black)
            .sensoryFeedback(.impact(weight: .medium), trigger: page)

            Button("Skip") {
                settings.hasSeenOnboarding = true
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .accessibilityHint("Skip onboarding and go to sign in")
        }
    }
}
