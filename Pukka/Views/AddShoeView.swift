import SwiftUI

// AddShoeView registers a pair into the database. The flow starts by scanning
// the shoe so the sensor fingerprint is captured first, then asks for the small
// set of human details the scanner cannot know: brand, model, size, and color.
// On submit it shows the issued Authenticity Certificate.
struct AddShoeView: View {
    @Environment(CatalogStore.self) private var store
    @Environment(ScanStore.self) private var scanStore
    @Environment(ScanCoordinator.self) private var coordinator
    @Environment(PhotoSessionStore.self) private var photoSession
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss

    @State private var step = 0
    @State private var draft = ShoeDraft()
    @State private var registered: RegisteredShoe?
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var showingPhotoCapture = false
    @State private var showingRegistrationScan = false
    @State private var prefilledFromScan = false
    @State private var startedInitialScan = false
    @State private var scanRecordCountAtStart = 0

    private let lastStep = 2   // 0 scan · 1 shoe info · 2 review

    var body: some View {
        NavigationStack {
            Group {
                if let registered {
                    successView(registered)
                } else {
                    formView
                }
            }
            .navigationTitle(registered == nil ? "Add a shoe" : "Registered")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(registered == nil ? "Cancel" : "Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingPhotoCapture) {
                ImageCaptureView().presentationDetents([.large])
            }
            .fullScreenCover(isPresented: $showingRegistrationScan) {
                ScanFlowView(onDismiss: { finishScanAndContinue() })
            }
            .task { prepareAndStartScanIfNeeded() }
        }
    }

    // MARK: - Form

    private var formView: some View {
        Form {
            switch step {
            case 0: scanSection
            case 1: identitySection
            default: reviewSection
            }
        }
        .safeAreaInset(edge: .bottom) { navBar }
    }

    // Step 0 — scan first
    private var scanSection: some View {
        Section {
            if prefilledFromScan {
                Label("Scan captured", systemImage: "checkmark.seal.fill")
                    .font(.system(.headline, design: .rounded, weight: .semibold))
                    .foregroundStyle(PukkaTheme.accent)
                if let weight = draft.weightGrams.trimmedOrNil {
                    reviewRow("Weight", "\(weight) g")
                }
            } else {
                benefitRow(icon: "scope", title: "Scan this pair",
                           detail: "Pukka captures the sensor fingerprint before you type the shoe details.")
                benefitRow(icon: "square.and.pencil", title: "Add the label",
                           detail: "After the scan, enter brand, model, size, and color.")
            }

            Button {
                startRegistrationScan()
            } label: {
                Label(prefilledFromScan ? "Scan again" : "Start scan", systemImage: "dot.radiowaves.left.and.right")
            }
        } header: {
            Text("Scan first")
        } footer: {
            Text(prefilledFromScan
                 ? "Continue to add the shoe's human-readable details."
                 : "The scanner opens automatically. Keep the shoe on the scanner until the result appears.")
                .actionablePrompt(style: .footnote)
        }
    }

    // Step 1 — identity
    private var identitySection: some View {
        Section {
            labeledField("Brand", text: $draft.brand, prompt: "Nike", required: true)
            labeledField("Model", text: $draft.model, prompt: "Air Jordan 1 Retro High OG", required: true)
            labeledField("Size (US)", text: $draft.sizeUS, prompt: "10")
            labeledField("Color", text: $draft.colorway, prompt: "Chicago")
            labeledField("Weight (g)", text: $draft.weightGrams, prompt: "415.0", keyboard: .decimalPad)
        } header: {
            Text("Shoe info")
        } footer: {
            Text("The scan captures the spectral fingerprint. You enter the rest — brand, model, size, color, and weight — so the pair gets a name in the database.")
        }
    }

    // Step 2 — condition & value (drives insurance)
    private var conditionSection: some View {
        Section {
            Picker("Condition", selection: $draft.condition) {
                ForEach(Listing.Condition.allCases, id: \.self) { c in
                    Text(c.displayName).tag(c)
                }
            }
            HStack {
                Text("Declared value")
                Spacer()
                Text("$").foregroundStyle(.secondary)
                TextField("385", text: $draft.declaredValueDollars)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
            }
            Toggle("Original box included", isOn: $draft.boxIncluded)
            labeledField("Accessories", text: $draft.accessories, prompt: "Extra laces, hangtags")
            labeledField("Notes", text: $draft.notes, prompt: "Worn twice indoors")
        } header: {
            Text("Condition & value")
        } footer: {
            Text("The declared value sets the coverage amount on the Authenticity Certificate.")
        }
    }

    // Step 3 — sensor fingerprint
    private var metricsSection: some View {
        Section {
            if prefilledFromScan {
                Label("Prefilled from your last scan", systemImage: "sparkles")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(PukkaTheme.accent)
            }
            HStack {
                Text("Weight (grams)")
                Spacer()
                TextField("415.0", text: $draft.weightGrams)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 120)
            }
            if let bands = draft.spectralBands, !bands.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Spectral signature")
                    Text(bands.map { String(format: "%.2f", $0) }.joined(separator: "  "))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("No spectral reading yet — scan the pair on your Pukka device to capture one automatically.")
                    .font(.pukkaBody(.footnote))
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Sensor fingerprint")
        } footer: {
            Text("Weight and the spectral signature are what future scans authenticate against. Capture them on the scanner, or enter the weight manually.")
        }
    }

    // Step 4 — reference photos
    private var photosSection: some View {
        Section {
            Button {
                showingPhotoCapture = true
            } label: {
                Label("Capture reference photos", systemImage: "camera.viewfinder")
            }
            HStack {
                Text("Photos captured")
                Spacer()
                Text("\(photoSession.totalCount)")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if !photoSession.coveredCategories.isEmpty {
                Text(photoSession.coveredCategories
                    .map(\.displayName).sorted().joined(separator: ", "))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Reference photos")
        } footer: {
            Text("Top, side, sole, and the box tag give the reference library the most to match against. Optional, but recommended.")
        }
    }

    // Step 5 — review
    private var reviewSection: some View {
        Group {
            Section("Identity") {
                reviewRow("Shoe", draft.brand.trimmed.isEmpty ? "—" : "\(draft.brand) \(draft.model)")
                reviewRow("Size", draft.sizeUS.trimmedOrNil.map { "US \($0)" } ?? "—")
                reviewRow("Color", draft.colorway.trimmedOrNil ?? "—")
            }
            Section("Fingerprint") {
                reviewRow("Weight", draft.weightGrams.trimmedOrNil.map { "\($0) g" } ?? "—")
                reviewRow("Spectral", (draft.spectralBands?.isEmpty == false) ? "Captured" : "—")
            }
            if let errorMessage {
                Section {
                    Text(errorMessage).foregroundStyle(.pukkaCounterfeit)
                }
            }
            Section {
                Text("Registering adds this pair to the database and issues its Authenticity Certificate.")
                    .actionablePrompt(style: .footnote)
            }
        }
    }

    // MARK: - Bottom nav

    private var navBar: some View {
        HStack(spacing: 12) {
            if step > 0 {
                Button {
                    withAnimation { step -= 1 }
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
            }

            Button {
                advance()
            } label: {
                Group {
                    if isSubmitting {
                        ProgressView().tint(.white)
                    } else {
                        Text(primaryButtonTitle)
                            .fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canAdvance || isSubmitting)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var canAdvance: Bool {
        if step == 0 { return true }
        if step == 1 { return draft.isIdentityValid }
        return true
    }

    private func advance() {
        Haptics.impact(.light)
        if step == 0 {
            if prefilledFromScan {
                withAnimation { step = 1 }
            } else {
                startRegistrationScan()
            }
            return
        }
        if step < lastStep {
            withAnimation { step += 1 }
        } else {
            submit()
        }
    }

    private var primaryButtonTitle: String {
        if step == 0 { return prefilledFromScan ? "Enter shoe info" : "Start scan" }
        return step == lastStep ? "Register pair" : "Review"
    }

    // MARK: - Submit

    private func submit() {
        errorMessage = nil
        isSubmitting = true
        // Fold photo session into the draft right before sending.
        draft.photoCount = photoSession.totalCount
        draft.thumbnailB64 = photoSession.photos.first?.imageData.base64EncodedString()
        if draft.registrantName.trimmed.isEmpty {
            draft.registrantName = auth.user?.displayName ?? "Me"
        }

        Task {
            do {
                let result = try await store.register(draft.payload())
                await MainActor.run {
                    isSubmitting = false
                    Haptics.notify(.success)
                    withAnimation { registered = result }
                }
            } catch {
                await MainActor.run {
                    isSubmitting = false
                    Haptics.notify(.error)
                    errorMessage = (error as? LocalizedError)?.errorDescription ?? "Registration failed. Try again."
                }
            }
        }
    }

    // MARK: - Success

    private func successView(_ result: RegisteredShoe) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 64, weight: .bold))
                        .foregroundStyle(PukkaTheme.accent)
                    Text("Added to your verified inventory")
                        .font(.pukkaDisplay(.title2))
                        .multilineTextAlignment(.center)
                    Text(result.shoe.title)
                        .font(.pukkaBody(.body))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 12)

                CertificateCardView(certificate: result.certificate, shoe: result.shoe)

                Button {
                    dismiss()
                } label: {
                    Text("Done").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(20)
        }
    }

    // MARK: - Scan-first flow

    private func prepareAndStartScanIfNeeded() {
        if draft.registrantName.trimmed.isEmpty {
            draft.registrantName = auth.user?.displayName ?? ""
        }
        guard !startedInitialScan, !prefilledFromScan, registered == nil else { return }
        startRegistrationScan()
    }

    private func startRegistrationScan() {
        errorMessage = nil
        startedInitialScan = true
        scanRecordCountAtStart = scanStore.records.count
        coordinator.reset()
        showingRegistrationScan = true
        coordinator.startScan(present: false)
    }

    private func finishScanAndContinue() {
        showingRegistrationScan = false
        coordinator.reset()
        if scanStore.records.count > scanRecordCountAtStart,
           let latest = scanStore.records.first?.result {
            applyRegistrationScan(latest)
            Haptics.notify(.success)
            withAnimation { step = 1 }
        } else if !prefilledFromScan {
            errorMessage = "Scan was not completed. Start a scan to capture this pair's fingerprint."
            Haptics.notify(.warning)
        }
    }

    private func applyRegistrationScan(_ result: ScanResult) {
        // An unknown pair (demo Case C) is entered by hand on stage, so the form
        // is never preloaded. Only the spectral signature — which can't be typed —
        // is taken from the live scan of the actual pair in front of the judges.
        // Brand, model, size, color, and weight are all entered manually below.
        if result.detectedBrand != "Weight Demo", draft.spectralBands == nil {
            draft.spectralBands = result.spectralBands
        }
        prefilledFromScan = draft.spectralBands?.isEmpty == false
    }

    // MARK: - Small builders

    private func benefitRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(PukkaTheme.accent)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(.subheadline, design: .rounded, weight: .semibold))
                Text(detail).font(.pukkaBody(.footnote)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func labeledField(
        _ label: String,
        text: Binding<String>,
        prompt: String,
        required: Bool = false,
        keyboard: UIKeyboardType = .default
    ) -> some View {
        HStack {
            Text(label) + Text(required ? " *" : "").foregroundColor(.pukkaCounterfeit)
            Spacer()
            TextField(prompt, text: text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .autocorrectionDisabled()
        }
    }

    private func reviewRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.system(.subheadline, design: .rounded))
    }
}
