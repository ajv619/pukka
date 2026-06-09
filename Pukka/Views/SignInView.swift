import SwiftUI
import UIKit

// SignInView is the placeholder authentication screen. The redesign tightens
// the layout against WWDC25 design foundations:
//
//   - Form-styled fields replace the custom card. The system already knows
//     how to render a label-over-input row inside a Section — reaching for
//     a custom `PukkaField` was unnecessary chrome.
//   - Hero crest sits in a Liquid Glass circle (same shape language as the
//     scan orb). Concentricity in action.
//   - Continue button is a `.buttonStyle(.glassProminent)` extra-large
//     button. Sign In with Apple is queued in as a comment placeholder so
//     the swap path is obvious when the real auth backend lands.

struct SignInView: View {
    @Environment(AuthService.self) private var auth

    @State private var email = ""
    @State private var displayName = ""
    @FocusState private var focus: Field?

    enum Field { case email, name }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    crest
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowInsets(.init(top: 32, leading: 0, bottom: 8, trailing: 0))
                        .listRowSeparator(.hidden)
                }

                Section {
                    welcomeHeader
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowInsets(.init(top: 0, leading: 16, bottom: 16, trailing: 16))
                        .listRowSeparator(.hidden)
                }

                Section("Your details") {
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focus = .name }

                    TextField("Display name", text: $displayName)
                        .textContentType(.name)
                        .focused($focus, equals: .name)
                        .submitLabel(.go)
                        .onSubmit(submit)
                }

                Section {
                    Button {
                        submit()
                    } label: {
                        Label("Continue", systemImage: "arrow.right")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .tint(PukkaTheme.accent)
                    .foregroundStyle(.white)
                    .disabled(!isValid)
                    .listRowBackground(Color.clear)
                    .listRowInsets(.init(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .sensoryFeedback(.success, trigger: auth.user?.id) { _, new in new != nil }

                    // TODO: drop Sign In with Apple here when the real auth
                    // backend lands. The button below is a hint — uncomment
                    // and import AuthenticationServices when ready.
                    //
                    // SignInWithAppleButton(
                    //     onRequest: { req in req.requestedScopes = [.fullName, .email] },
                    //     onCompletion: { result in handleAppleSignIn(result) }
                    // )
                    // .signInWithAppleButtonStyle(.white)
                    // .frame(height: 52)
                } footer: {
                    Text("By continuing you agree to Pukka's terms.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { focus = .email }
    }

    // MARK: - Pieces

    /// Logo crest in a tinted Liquid Glass circle. Same shape pattern as the
    /// scan orb and onboarding hero so the user recognizes it as the Pukka
    /// motif on first run.
    private var crest: some View {
        ZStack {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 96, height: 96)
                .glassEffect(
                    .regular.tint(PukkaTheme.accent.opacity(0.85)),
                    in: .circle
                )
        }
        .shadow(color: PukkaTheme.accent.opacity(0.3), radius: 24, y: 12)
        .accessibilityLabel("Pukka")
    }

    private var welcomeHeader: some View {
        VStack(spacing: 6) {
            Text("Welcome to Pukka")
                .font(.pukkaDisplay(.largeTitle))
            Text("Sign in to sync your scans.")
                .font(.system(.body, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Validation

    private var isValid: Bool {
        email.contains("@") && email.contains(".")
    }

    private func submit() {
        guard isValid else {
            Haptics.notify(.warning)
            return
        }
        Haptics.notify(.success)
        auth.signIn(email: email, displayName: displayName)
    }
}
