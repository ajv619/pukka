import SwiftUI
import PhotosUI
import UIKit

// ProfileView is the Account tab. The redesign keeps the same logic — avatar
// editing via PhotosPicker, name editing in a half-sheet, settings sections
// — but reorganizes the layout against the WWDC25 design foundations:
//
// Information architecture:
//   - Two visual zones now: identity hero (avatar + name + member-since
//     + scan counter) and operational settings (scanner, feedback,
//     appearance, data, about, sign out). The mixing of identity stats
//     and toggle rows in the old version made the hero compete with the
//     scanner controls.
//   - "Sign out" stays at the bottom in its own section. Destructive,
//     account-level. Hard to mis-tap; easy to find when wanted.
//
// Visual design:
//   - Hero panel is a tinted Liquid Glass card. Replaces the freestanding
//     gradient avatar puck.
//   - Stats are inside the same hero card so they read as one identity
//     block instead of two stacked panels.
//   - Settings sections use the system-default `Form` styling — iOS 26
//     already renders form rows with the right materials, separators, and
//     scroll edge effect. We don't second-guess it.

struct ProfileView: View {
    @Environment(AuthService.self) private var auth
    @Environment(UserSettings.self) private var settings
    @Environment(ScanStore.self) private var store
    @Environment(AppSession.self) private var session

    @State private var piReachable: Bool? = nil
    @State private var pinging = false
    @State private var catalogReachable: Bool? = nil
    @State private var pingingCatalog = false

    @State private var photoItem: PhotosPickerItem? = nil
    @State private var showingNameEdit = false
    @State private var nameDraft = ""

    var body: some View {
        NavigationStack {
            List {
                // The hero spans a full section with a clear row background
                // so the glass card reads as one panel — not as a styled
                // list row.
                Section {
                    heroPanel
                        .listRowBackground(Color.clear)
                        .listRowInsets(.init(top: 12, leading: 16, bottom: 12, trailing: 16))
                        .listRowSeparator(.hidden)
                }

                Section {
                    @Bindable var bindable = settings
                    HStack {
                        Label {
                            Text("Pukka device")
                        } icon: {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .foregroundStyle(scannerHostTrimmed.isEmpty ? .secondary : (piReachable == true ? PukkaTheme.accent : .secondary))
                        }
                        Spacer()
                        scannerStatusLabel
                    }
                    TextField(
                        "Scanner address",
                        text: $bindable.scannerHost,
                        prompt: Text("pukka-pi.local")
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onChange(of: settings.scannerHost) { piReachable = nil }
                    .accessibilityLabel("Scanner address")
                    .accessibilityHint("The Pi's address on your Wi-Fi. Leave blank to use demo data.")

                    Button {
                        pingScanner()
                    } label: {
                        HStack {
                            Label("Test real connection", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if pinging {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(pinging || scannerHostTrimmed.isEmpty)
                    .accessibilityHint("Checks whether the scanner is reachable on your Wi-Fi")
                } header: {
                    Text("Scanner")
                } footer: {
                    Text(scannerHostTrimmed.isEmpty
                         ? "Leave blank to use built-in demo data. Enter your Pi's address (e.g. pukka-pi.local or 192.168.1.50) to use the real scanner."
                         : "Connecting to your Pi at this address. Clear the field to return to demo data.")
                }

                Section {
                    @Bindable var bindable = settings
                    HStack {
                        Label {
                            Text("Shoe database")
                        } icon: {
                            Image(systemName: "cylinder.split.1x2.fill")
                                .foregroundStyle(catalogReachable == true ? PukkaTheme.accent : .secondary)
                        }
                        Spacer()
                        catalogStatusLabel
                    }
                    TextField(
                        "Database address",
                        text: $bindable.catalogHost,
                        prompt: Text("localhost:8000")
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.done)
                    .onChange(of: settings.catalogHost) { catalogReachable = nil }
                    .accessibilityLabel("Database address")

                    Button {
                        pingCatalog()
                    } label: {
                        HStack {
                            Label("Test connection", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if pingingCatalog { ProgressView() }
                        }
                    }
                    .disabled(pingingCatalog)
                } header: {
                    Text("Database")
                } footer: {
                    Text(settings.catalogHost.trimmingCharacters(in: .whitespaces).isEmpty
                         ? "Leave blank to use the built-in demo catalog. Enter the address of the Pukka catalog (Docker) backend (e.g. localhost:8000 from the simulator) to use the real database."
                         : "Using the catalog at this address. Clear the field to return to the demo catalog.")
                }

                Section("Feedback") {
                    @Bindable var bindable = settings
                    Toggle(isOn: $bindable.soundEnabled) {
                        Label("Sound effects", systemImage: "speaker.wave.2.fill")
                    }
                    .sensoryFeedback(.selection, trigger: bindable.soundEnabled)

                    Toggle(isOn: $bindable.hapticsEnabled) {
                        Label("Haptics", systemImage: "hand.tap.fill")
                    }
                    .sensoryFeedback(.selection, trigger: bindable.hapticsEnabled)
                }

                Section("Appearance") {
                    @Bindable var bindable = settings
                    Picker(selection: $bindable.colorSchemePreference) {
                        ForEach(ColorSchemePreference.allCases) { option in
                            Text(option.displayName).tag(option)
                        }
                    } label: {
                        Label("Theme", systemImage: "paintbrush.fill")
                    }
                    .sensoryFeedback(.selection, trigger: bindable.colorSchemePreference)
                }

                Section("Data") {
                    Button(role: .destructive) {
                        store.clear()
                    } label: {
                        Label("Clear scan history", systemImage: "trash")
                    }
                    .disabled(store.records.isEmpty)
                    .sensoryFeedback(.warning, trigger: store.records.count) { old, new in
                        new == 0 && old > 0
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.shortVersion)
                    Link(destination: URL(string: "https://pukka.example.com/privacy")!) {
                        Label("Privacy policy", systemImage: "lock.shield")
                    }
                    Link(destination: URL(string: "https://pukka.example.com/help")!) {
                        Label("Help & support", systemImage: "questionmark.circle")
                    }
                }

                Section {
                    Button("Sign out", role: .destructive) {
                        auth.signOut()
                    }
                    .sensoryFeedback(.impact(weight: .heavy), trigger: auth.user?.id) { old, _ in
                        old != nil
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .navigationTitle("Account")
            .onChange(of: photoItem) { _, newItem in
                guard let newItem else { return }
                Task { await processPickedPhoto(newItem) }
            }
            .sheet(isPresented: $showingNameEdit) {
                NameEditSheet(nameDraft: $nameDraft) { saved in
                    auth.updateDisplayName(saved)
                }
                .presentationDetents([.medium])
                // iOS 26 — sheets pick up Liquid Glass automatically, but
                // explicitly opting in to the glass background ensures it
                // matches the hero panel's material on the screen behind.
                .presentationBackground(.regularMaterial)
            }
        }
    }

    // MARK: - Hero panel

    /// Full identity block: avatar, name, email, member-since, scan counter,
    /// and per-verdict breakdown. All in one Liquid Glass card so the
    /// account screen has a clear primary surface.
    private var heroPanel: some View {
        VStack(spacing: 18) {
            avatarRow
            nameRow
            metadataRow
            Divider().opacity(0.4)
            statsRow
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .glassCard(radius: PukkaTheme.Radius.large, tint: PukkaTheme.accent)
    }

    private var avatarRow: some View {
        PhotosPicker(
            selection: $photoItem,
            matching: .images,
            photoLibrary: .shared()
        ) {
            ZStack(alignment: .bottomTrailing) {
                avatarCircle
                cameraBadge
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Change profile photo")
        .accessibilityHint("Opens your photo library")
    }

    @ViewBuilder
    private var avatarCircle: some View {
        ZStack {
            if let data = auth.user?.avatarData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 96, height: 96)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(PukkaTheme.accent.gradient)
                    .frame(width: 96, height: 96)
                Text(initials)
                    .font(.pukkaDisplay(.title))
                    .foregroundStyle(.white)
            }
        }
        .shadow(color: PukkaTheme.accent.opacity(0.3), radius: 18, y: 8)
    }

    private var cameraBadge: some View {
        Image(systemName: "camera.fill")
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .padding(7)
            .background(PukkaTheme.accent, in: Circle())
            .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 2.5))
            .offset(x: 2, y: 2)
            .accessibilityHidden(true)
    }

    private var nameRow: some View {
        Button {
            nameDraft = auth.user?.displayName ?? ""
            showingNameEdit = true
        } label: {
            HStack(spacing: 8) {
                Text(auth.user?.displayName ?? "You")
                    .font(.pukkaDisplay(.title2))
                    .foregroundStyle(.primary)
                Image(systemName: "pencil.circle.fill")
                    .font(.body)
                    .foregroundStyle(PukkaTheme.accent)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Edit display name")
        .accessibilityHint("Current name: \(auth.user?.displayName ?? "You")")
        .sensoryFeedback(.impact(weight: .light), trigger: showingNameEdit) { _, new in new }
    }

    private var metadataRow: some View {
        VStack(spacing: 4) {
            if let email = auth.user?.email, !email.isEmpty {
                Text(email)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            if let memberSinceText {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.caption2.weight(.semibold))
                    Text(memberSinceText)
                        .font(.system(.caption, design: .rounded, weight: .medium))
                }
                .foregroundStyle(.secondary)
            }
        }
    }

    private var statsRow: some View {
        VStack(spacing: 12) {
            VStack(spacing: 4) {
                AnimatedCounter(value: store.records.count)
                    .foregroundStyle(PukkaTheme.accent)
                Text(store.records.count == 1 ? "Sneaker scanned" : "Sneakers scanned")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .tracking(0.6)
            }
            if !store.records.isEmpty {
                HStack(spacing: 10) {
                    StatPill(count: count(of: .genuine),      label: "Genuine", color: .pukkaGenuine)
                    StatPill(count: count(of: .counterfeit),  label: "Fake",    color: .pukkaCounterfeit)
                    StatPill(count: count(of: .inconclusive), label: "Unclear", color: .pukkaInconclusive)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(statsAccessibilityLabel)
    }

    // MARK: - Helpers

    private var memberSinceText: String? {
        guard let since = auth.user?.memberSince else { return nil }
        let formatted = since.formatted(.dateTime.month(.wide).year())
        return "Member since \(formatted)"
    }

    private var initials: String {
        guard let name = auth.user?.displayName, !name.isEmpty else { return "U" }
        let parts = name.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        if parts.count >= 2 {
            return ((parts[0].first.map(String.init) ?? "") +
                    (parts[1].first.map(String.init) ?? "")).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }

    private var statsAccessibilityLabel: String {
        let total = store.records.count
        let unit = total == 1 ? "sneaker" : "sneakers"
        var parts = ["\(total) \(unit) scanned"]
        if total > 0 {
            parts.append("\(count(of: .genuine)) genuine")
            parts.append("\(count(of: .counterfeit)) counterfeit")
            parts.append("\(count(of: .inconclusive)) inconclusive")
        }
        return parts.joined(separator: ", ")
    }

    private func count(of verdict: Verdict) -> Int {
        store.records.reduce(0) { $0 + ($1.result.verdict == verdict ? 1 : 0) }
    }

    // MARK: - Scanner ping

    private var scannerHostTrimmed: String {
        settings.scannerHost.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ViewBuilder
    private var scannerStatusLabel: some View {
        if scannerHostTrimmed.isEmpty {
            Text("Demo mode")
                .foregroundStyle(.secondary)
                .font(.system(.subheadline, design: .rounded))
        } else {
            switch piReachable {
            case .some(true):
                Text("Connected")
                    .foregroundStyle(PukkaTheme.accent)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            case .some(false):
                Text("Unreachable")
                    .foregroundStyle(.pukkaCounterfeit)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            case .none:
                Text("Unknown")
                    .foregroundStyle(.secondary)
                    .font(.system(.subheadline, design: .rounded))
            }
        }
    }

    private func pingScanner() {
        guard !scannerHostTrimmed.isEmpty else {
            piReachable = nil
            return
        }
        pinging = true
        Task {
            // With a non-empty address, RoutingPiClient uses LANPiClient and
            // this is a real network check against the Pi.
            let reachable = await session.pi.ping()
            await MainActor.run {
                piReachable = reachable
                pinging = false
                Haptics.notify(reachable ? .success : .error)
            }
        }
    }

    @ViewBuilder
    private var catalogStatusLabel: some View {
        switch catalogReachable {
        case .some(true):
            Text("Connected")
                .foregroundStyle(PukkaTheme.accent)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
        case .some(false):
            Text("Unreachable")
                .foregroundStyle(.pukkaCounterfeit)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
        case .none:
            Text("Unknown")
                .foregroundStyle(.secondary)
                .font(.system(.subheadline, design: .rounded))
        }
    }

    private func pingCatalog() {
        pingingCatalog = true
        Task {
            let reachable = await session.catalog.ping()
            await MainActor.run {
                catalogReachable = reachable
                pingingCatalog = false
                Haptics.notify(reachable ? .success : .error)
            }
        }
    }

    // MARK: - Photo pipeline

    @MainActor
    private func processPickedPhoto(_ item: PhotosPickerItem) async {
        defer { photoItem = nil }
        do {
            guard let rawData = try await item.loadTransferable(type: Data.self) else { return }
            guard let downscaled = downscaleJPEG(data: rawData, maxDimension: 300) else { return }
            auth.updateAvatar(downscaled)
            Haptics.notify(.success)
        } catch {
            // Silent failure — cancellation or corrupt image; user can retry.
        }
    }

    private nonisolated func downscaleJPEG(data: Data, maxDimension: CGFloat) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        let scale = min(maxDimension / size.width, maxDimension / size.height, 1)
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}

// MARK: - StatPill

private struct StatPill: View {
    let count: Int
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(count.formatted(.number))
                .font(.system(.title3, design: .rounded, weight: .heavy))
                .foregroundStyle(color)
                .monospacedDigit()
            Text(label)
                .font(.system(.caption2, design: .rounded, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .tracking(0.5)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .glassEffect(
            .regular.tint(color.opacity(0.15)),
            in: .rect(cornerRadius: PukkaTheme.Radius.small)
        )
    }
}

// MARK: - NameEditSheet

private struct NameEditSheet: View {
    @Binding var nameDraft: String
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    private var trimmed: String {
        nameDraft.trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Display name", text: $nameDraft)
                        .focused($focused)
                        .textContentType(.name)
                        .submitLabel(.done)
                        .onSubmit { commit() }
                } footer: {
                    Text("This is how your name appears throughout the app.")
                }
            }
            .navigationTitle("Edit name")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { commit() }
                        .disabled(trimmed.isEmpty)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    focused = true
                }
            }
        }
    }

    private func commit() {
        guard !trimmed.isEmpty else { return }
        onSave(trimmed)
        Haptics.notify(.success)
        dismiss()
    }
}

extension Bundle {
    var shortVersion: String {
        (object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "—"
    }
}
