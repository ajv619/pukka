import Foundation
import Observation
import SwiftUI

// AuthService is a stand-in while the real auth backend isn't ready. It
// keeps a single `User?` in memory + a lightweight UserDefaults persistence
// for the display name. Swap this for Sign In with Apple / Firebase / your
// own backend — the views only call `signIn`, `signOut`, and read `user`,
// so the swap is mechanical.
@Observable
@MainActor
final class AuthService {
    private(set) var user: User?

    private let defaults = UserDefaults.standard
    private let storageKey = "pukka.auth.user"

    init() {
        if let data = defaults.data(forKey: storageKey),
           var decoded = try? JSONDecoder.pukka.decode(User.self, from: data) {
            // Migration: users stored before `memberSince` existed decode
            // with nil here. Backfill to now so the UI has something to
            // render. Not strictly accurate for genuinely-old accounts, but
            // it's the best anchor we have without a backend.
            if decoded.memberSince == nil {
                decoded.memberSince = .now
                self.user = decoded
                persist()
                return
            }
            self.user = decoded
        }
    }

    func signIn(email: String, displayName: String) {
        let normalized = displayName.trimmingCharacters(in: .whitespaces)
        let name = normalized.isEmpty ? email.split(separator: "@").first.map(String.init) ?? "You" : normalized
        // New signups record their join date immediately. When a real backend
        // lands, replace this with the server-returned creation timestamp.
        let u = User(
            id: UUID(),
            email: email,
            displayName: name,
            avatarData: nil,
            memberSince: .now
        )
        self.user = u
        persist()
    }

    func signOut() {
        self.user = nil
        defaults.removeObject(forKey: storageKey)
    }

    // MARK: - Profile edits
    //
    // Both mutations follow the same pattern: copy the stored user, mutate
    // the field, reassign. Reassigning `user` is what triggers the
    // @Observable update — mutating a nested field on the same instance
    // wouldn't. Persisting in one place keeps in-memory and on-disk state
    // from drifting.

    /// Update the user's display name. Blank/whitespace-only input is
    /// ignored — call sites are expected to validate, but belt-and-braces.
    func updateDisplayName(_ newName: String) {
        guard var current = user else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        current.displayName = trimmed
        user = current
        persist()
    }

    /// Update the user's avatar. Pass `nil` to clear back to initials.
    /// Callers should downscale before passing — see ProfileView's
    /// `processPickedPhoto` for the current resize pipeline.
    func updateAvatar(_ data: Data?) {
        guard var current = user else { return }
        current.avatarData = data
        user = current
        persist()
    }

    private func persist() {
        guard let user, let data = try? JSONEncoder.pukka.encode(user) else { return }
        defaults.set(data, forKey: storageKey)
    }
}

// User-facing settings. Kept separate from AuthService because these are
// per-device preferences, not identity.
@Observable
@MainActor
final class UserSettings {
    var soundEnabled: Bool {
        didSet { defaults.set(soundEnabled, forKey: "pukka.settings.sound") }
    }
    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: "pukka.settings.haptics") }
    }
    var hasSeenOnboarding: Bool {
        didSet { defaults.set(hasSeenOnboarding, forKey: "pukka.settings.onboarded") }
    }
    var colorSchemePreference: ColorSchemePreference {
        didSet { defaults.set(colorSchemePreference.rawValue, forKey: "pukka.settings.colorScheme") }
    }

    // The Pukka scanner's address on the local network — e.g. "pukka-pi.local"
    // or "192.168.1.50" (an optional ":port" is allowed). Blank means "use the
    // built-in demo data"; once set, the app talks to the real Pi. Stored under
    // the same key LANPiClient reads, so the two never drift apart.
    var scannerHost: String {
        didSet { defaults.set(scannerHost, forKey: LANPiClient.hostDefaultsKey) }
    }

    // The Pukka catalog (database) backend address — e.g. "localhost" from the
    // simulator, or the laptop/Pi running the Docker stack. Blank means "use the
    // built-in demo catalog". Same key LANCatalogClient reads.
    var catalogHost: String {
        didSet { defaults.set(catalogHost, forKey: LANCatalogClient.hostDefaultsKey) }
    }

    private let defaults = UserDefaults.standard

    init() {
        self.soundEnabled = defaults.object(forKey: "pukka.settings.sound") as? Bool ?? true
        self.hapticsEnabled = defaults.object(forKey: "pukka.settings.haptics") as? Bool ?? true
        self.hasSeenOnboarding = defaults.bool(forKey: "pukka.settings.onboarded")
        let raw = defaults.string(forKey: "pukka.settings.colorScheme") ?? ColorSchemePreference.system.rawValue
        self.colorSchemePreference = ColorSchemePreference(rawValue: raw) ?? .system
        self.scannerHost = defaults.string(forKey: LANPiClient.hostDefaultsKey) ?? ""
        self.catalogHost = defaults.string(forKey: LANCatalogClient.hostDefaultsKey) ?? ""
    }

    var colorScheme: ColorScheme? {
        switch colorSchemePreference {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum ColorSchemePreference: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}
