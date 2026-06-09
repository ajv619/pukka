import SwiftUI
import PhotosUI

// MARK: - ImageCaptureView
//
// The "more than just the box" capture flow. Users pick a category
// (top-down, side, sole, toe, heel, insole, box tag, receipt, free-form),
// then capture a photo via the camera or pick from their library. Photos
// are grouped by category so the Pi gets labelled reference frames.
//
// Information architecture:
//
//   - Category strip at top — horizontal scroll, chips for every
//     PhotoCategory. The active chip is tinted brand green and shows
//     the count of photos captured for that category.
//
//   - Big capture surface in the middle — empty-state when there are no
//     photos for the active category, otherwise a grid of thumbnails
//     with tap-to-preview and swipe-to-delete.
//
//   - Actionable prompt below the category title — italic Times New
//     Roman in brand green per the design system. This is the line that
//     tells the user what to do next ("Lay the shoe flat. Centered,
//     top-down.").
//
//   - Two-up action bar at the bottom — Camera + Library, both Liquid
//     Glass buttons. The system handles the press animation and the
//     loading state on the library picker.
//
//   - Done button in the navigation bar — dismisses the sheet. The
//     photos persist for the duration of the session (see
//     PhotoSessionStore).

struct ImageCaptureView: View {
    @Environment(PhotoSessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var activeCategory: PhotoCategory = .top
    @State private var showingCamera = false
    @State private var libraryItem: PhotosPickerItem?
    @State private var previewPhoto: CapturedPhoto?
    @State private var loadingLibrary = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                categoryStrip
                categoryHeader
                gridArea
                actionBar
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Capture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingCamera) {
                CameraPicker { image in
                    if let image {
                        store.add(image, to: activeCategory)
                        Haptics.notify(.success)
                    }
                    showingCamera = false
                }
                .ignoresSafeArea()
            }
            .sheet(item: $previewPhoto) { photo in
                PhotoPreviewSheet(photo: photo) {
                    store.remove(photo)
                    previewPhoto = nil
                }
            }
            .onChange(of: libraryItem) { _, newItem in
                guard let newItem else { return }
                Task { await loadFromLibrary(newItem) }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Done") { dismiss() }
                .font(.pukkaDisplay(.body, weight: .semibold))
        }
        ToolbarItem(placement: .topBarTrailing) {
            // Summary chip — total photos across all categories. Tap to
            // see them all in one preview grid (future enhancement;
            // today it just shows a count badge).
            HStack(spacing: 5) {
                Image(systemName: "photo.stack.fill")
                    .font(.caption.weight(.semibold))
                Text("\(store.totalCount)")
                    .font(.pukkaDisplay(.caption, weight: .bold))
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(PukkaTheme.accent)
            .glassEffect(.regular.tint(PukkaTheme.accent.opacity(0.18)), in: .capsule)
            .accessibilityLabel("\(store.totalCount) photos captured")
        }
    }

    // MARK: - Category strip

    /// Horizontal scrolling chip rail. Active chip is filled glass tinted
    /// with the brand accent and shows a photo count badge.
    private var categoryStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PhotoCategory.standardFlow) { cat in
                        CategoryChip(
                            category: cat,
                            count: store.photos(in: cat).count,
                            isActive: cat == activeCategory
                        ) {
                            withAnimation(.smooth(duration: 0.25)) {
                                activeCategory = cat
                            }
                            Haptics.impact(.light)
                        }
                        .id(cat.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .onChange(of: activeCategory) { _, new in
                withAnimation(.smooth(duration: 0.3)) {
                    proxy.scrollTo(new.id, anchor: .center)
                }
            }
        }
        .background(.regularMaterial)
    }

    // MARK: - Category header

    /// Big Poppins title for the active category + italic Times New Roman
    /// actionable prompt explaining what to capture. The prompt is the one
    /// place in this screen that uses italic serif — that's the "do this
    /// next" signal per the design system.
    private var categoryHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(activeCategory.displayName)
                .font(.pukkaDisplay(.title, weight: .bold))
                .foregroundStyle(.primary)
            Text(activeCategory.hint)
                .actionablePrompt()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    // MARK: - Grid

    /// Either the empty-state hero or a 3-column grid of thumbnails for
    /// the active category. Thumbnails tap to preview, long-press to
    /// delete.
    @ViewBuilder
    private var gridArea: some View {
        let photos = store.photos(in: activeCategory)
        ScrollView {
            if photos.isEmpty {
                emptyState
                    .padding(.top, 20)
                    .padding(.bottom, 40)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 100), spacing: 8)],
                    spacing: 8
                ) {
                    ForEach(photos) { photo in
                        Thumbnail(photo: photo) {
                            previewPhoto = photo
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// System-style empty state. Big symbol, plain language, then a
    /// single italic Times line nudging the user toward the action.
    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: activeCategory.symbol)
                .font(.system(size: 56, weight: .regular))
                .foregroundStyle(PukkaTheme.accent.opacity(0.65))
                .padding(.bottom, 4)
            Text("No \(activeCategory.displayName.lowercased()) photos yet")
                .font(.pukkaDisplay(.title3, weight: .semibold))
                .foregroundStyle(.primary)
            Text("Tap a button below to capture or pick one from your library.")
                .actionablePrompt()
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    // MARK: - Action bar

    /// Camera + Library, glass buttons, equal width. The library button
    /// shows a small spinner while the PhotosPicker hands us bytes.
    private var actionBar: some View {
        HStack(spacing: 12) {
            Button {
                showingCamera = true
                Haptics.impact(.light)
            } label: {
                Label("Camera", systemImage: "camera.fill")
                    .font(.pukkaDisplay(.body, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.extraLarge)
            .tint(PukkaTheme.accent)
            .foregroundStyle(.white)
            .accessibilityHint("Open the camera to take a \(activeCategory.displayName.lowercased()) photo")

            PhotosPicker(
                selection: $libraryItem,
                matching: .images,
                photoLibrary: .shared()
            ) {
                HStack(spacing: 6) {
                    if loadingLibrary {
                        ProgressView()
                            .controlSize(.small)
                            .tint(PukkaTheme.accent)
                    } else {
                        Image(systemName: "photo.on.rectangle.angled")
                    }
                    Text("Library")
                }
                .font(.pukkaDisplay(.body, weight: .semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.extraLarge)
            .foregroundStyle(PukkaTheme.accent)
            .accessibilityHint("Pick an existing photo from your library")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(.regularMaterial)
    }

    // MARK: - Library loader

    @MainActor
    private func loadFromLibrary(_ item: PhotosPickerItem) async {
        defer {
            libraryItem = nil
            loadingLibrary = false
        }
        loadingLibrary = true
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { return }
            store.add(image, to: activeCategory)
            Haptics.notify(.success)
        } catch {
            // PhotosPicker cancellation or unreadable item — silent
            // failure is fine; the user can retry without ceremony.
        }
    }
}

// MARK: - CategoryChip

private struct CategoryChip: View {
    let category: PhotoCategory
    let count: Int
    let isActive: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: category.symbol)
                    .font(.caption.weight(.semibold))
                Text(category.displayName)
                    .font(.pukkaDisplay(.subheadline, weight: .semibold))
                if count > 0 {
                    Text("\(count)")
                        .font(.pukkaDisplay(.caption, weight: .bold))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isActive
                                ? Color.white.opacity(0.25)
                                : PukkaTheme.accent.opacity(0.15),
                            in: .capsule
                        )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(isActive ? .white : PukkaTheme.accent)
        }
        .buttonStyle(.plain)
        .glassEffect(
            isActive
                ? .regular.tint(PukkaTheme.accent.opacity(0.95)).interactive()
                : .regular.tint(PukkaTheme.accent.opacity(0.12)).interactive(),
            in: .capsule
        )
        .accessibilityLabel("\(category.displayName), \(count) photo\(count == 1 ? "" : "s")")
        .accessibilityAddTraits(isActive ? [.isSelected, .isButton] : .isButton)
    }
}

// MARK: - Thumbnail

private struct Thumbnail: View {
    let photo: CapturedPhoto
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ZStack {
                if let image = UIImage(data: photo.imageData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(.tertiary)
                }
            }
            .aspectRatio(1, contentMode: .fill)
            .clipShape(RoundedRectangle(cornerRadius: PukkaTheme.Radius.small, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: PukkaTheme.Radius.small, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(photo.category.displayName) photo")
        .accessibilityHint("Tap to preview or delete")
    }
}

// MARK: - PhotoPreviewSheet

/// Modal preview for a single captured photo. Big image, category +
/// timestamp metadata, and a destructive delete button. Pull-to-dismiss
/// from the navigation chrome works automatically.

private struct PhotoPreviewSheet: View {
    let photo: CapturedPhoto
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let image = UIImage(data: photo.imageData) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: PukkaTheme.Radius.large, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Label(photo.category.displayName, systemImage: photo.category.symbol)
                            .font(.pukkaDisplay(.headline, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(photo.timestamp.formatted(date: .abbreviated, time: .shortened))
                            .font(.pukkaBody(.subheadline))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .glassCard(radius: PukkaTheme.Radius.medium)

                    Button(role: .destructive) {
                        onDelete()
                        Haptics.notify(.warning)
                        dismiss()
                    } label: {
                        Label("Delete photo", systemImage: "trash")
                            .font(.pukkaDisplay(.body, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .foregroundStyle(.pukkaCounterfeit)
                }
                .padding(20)
            }
            .navigationTitle("Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .font(.pukkaDisplay(.body, weight: .semibold))
                }
            }
        }
    }
}
