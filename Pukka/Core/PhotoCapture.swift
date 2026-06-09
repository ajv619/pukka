import Foundation
import UIKit
import SwiftUI
import PhotosUI

// MARK: - PhotoCategory
//
// Every reference photo a user can capture for a pair of sneakers is
// pinned to one of these categories. The Pi's authentication pipeline
// gets richer signal when it can see specific angles instead of one
// generic shot. Receipt + tag categories let the user record provenance
// alongside the visual evidence — useful for consignment buyers who
// want a paper trail.

enum PhotoCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case top
    case side
    case sole
    case toe
    case heel
    case insole
    case tag
    case receipt
    case freeform

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .top:      return "Top down"
        case .side:     return "Side profile"
        case .sole:     return "Outsole"
        case .toe:      return "Toe box"
        case .heel:     return "Heel"
        case .insole:   return "Insole / tongue tag"
        case .tag:      return "Box tag / label"
        case .receipt:  return "Receipt"
        case .freeform: return "Other"
        }
    }

    var hint: String {
        switch self {
        case .top:      return "Lay the shoe flat. Centered, top-down."
        case .side:     return "Lateral side, full silhouette in frame."
        case .sole:     return "Sole facing up. Show tread, stitching, midsole."
        case .toe:      return "Toe box straight on. Stitch counts matter."
        case .heel:     return "Heel tab + counter. Logo and stitching visible."
        case .insole:   return "Pull the tongue forward. Capture the size tag."
        case .tag:      return "Box label with SKU, size, and color code."
        case .receipt:  return "Full receipt in frame. Don't crop the totals."
        case .freeform: return "Anything else worth keeping."
        }
    }

    var symbol: String {
        switch self {
        case .top:      return "rectangle.inset.topright.fill"
        case .side:     return "shoe.fill"
        case .sole:     return "square.grid.3x3.fill"
        case .toe:      return "triangle.fill"
        case .heel:     return "chevron.up.circle.fill"
        case .insole:   return "tag.fill"
        case .tag:      return "barcode"
        case .receipt:  return "doc.text.fill"
        case .freeform: return "photo.fill"
        }
    }

    /// The set we surface in the standard capture flow. Order matters —
    /// this is the order the chips render in the carousel.
    static let standardFlow: [PhotoCategory] = [
        .top, .side, .sole, .toe, .heel, .insole, .tag, .receipt, .freeform
    ]
}

// MARK: - CapturedPhoto

/// A single user-captured photo with metadata. Image bytes are stored as
/// JPEG so the file size stays reasonable even for a dozen photos per
/// scan. Codable so the photo session can be persisted alongside scan
/// records later if needed.

struct CapturedPhoto: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    let category: PhotoCategory
    let timestamp: Date
    /// JPEG-encoded bytes. ~800×800 max — see `PhotoSessionStore.add`.
    let imageData: Data

    init(
        id: UUID = UUID(),
        category: PhotoCategory,
        timestamp: Date = .now,
        imageData: Data
    ) {
        self.id = id
        self.category = category
        self.timestamp = timestamp
        self.imageData = imageData
    }
}

// MARK: - PhotoSessionStore
//
// In-memory store for the current scan's photos. Lifecycle is tied to one
// scan — when the user dismisses the scan flow we discard the session.
// Persisting longer-term would couple this to ScanStore; we deliberately
// don't do that yet because the demo flow doesn't ask for it.
//
// `@Observable` so SwiftUI re-renders the carousel as photos are added.
// `@MainActor` because UIKit image processing has to run on the main
// thread anyway and matching the isolation here avoids hop noise.

@Observable
@MainActor
final class PhotoSessionStore {
    private(set) var photos: [CapturedPhoto] = []

    /// Photos for a specific category, newest first.
    func photos(in category: PhotoCategory) -> [CapturedPhoto] {
        photos.filter { $0.category == category }.sorted { $0.timestamp > $1.timestamp }
    }

    /// Total count across all categories — used by the carousel summary.
    var totalCount: Int { photos.count }

    /// Categories the user has already captured at least one photo for.
    var coveredCategories: Set<PhotoCategory> {
        Set(photos.map(\.category))
    }

    /// Add a raw UIImage to a category. The image is downscaled and JPEG-
    /// compressed before storage so the in-memory footprint stays small
    /// (~150KB per photo at 800×800, quality 0.8).
    func add(_ image: UIImage, to category: PhotoCategory) {
        guard let data = encode(image) else { return }
        photos.insert(
            CapturedPhoto(category: category, imageData: data),
            at: 0
        )
    }

    func remove(_ photo: CapturedPhoto) {
        photos.removeAll { $0.id == photo.id }
    }

    func clear() {
        photos.removeAll()
    }

    // MARK: - Image processing
    //
    // 800px on the long edge is enough for the Pi's reference-matching
    // pipeline (it downscales again on its end) and small enough that
    // bundling a dozen photos into a single request stays under the
    // typical Wi-Fi MTU window. Quality 0.8 is the sweet spot where
    // JPEG artefacts stay invisible to a human eye on a phone screen.

    private func encode(_ image: UIImage) -> Data? {
        let resized = downscale(image, maxDimension: 800)
        return resized.jpegData(compressionQuality: 0.8)
    }

    private func downscale(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let size = image.size
        let scale = min(maxDimension / size.width, maxDimension / size.height, 1)
        guard scale < 1 else { return image }
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

// MARK: - CameraPicker (UIKit wrapper)
//
// SwiftUI doesn't yet ship a native camera capture view — `Camera` and
// the various AVKit views are read-only. UIImagePickerController is the
// supported path for tap-to-capture, and it composes cleanly into a
// SwiftUI sheet via UIViewControllerRepresentable.
//
// We deliberately use .camera here (not .photoLibrary) — the library
// path goes through PhotosPicker in the consuming view, which is the
// modern, privacy-respecting picker that doesn't require a permission
// prompt.

struct CameraPicker: UIViewControllerRepresentable {
    /// Called when the user accepts a captured photo. Nil if they cancel.
    let onCapture: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        picker.allowsEditing = false
        // The camera UI on iOS is already excellent — we don't override
        // any of the buttons or overlays. Hardware shutter button works
        // out of the box when the picker is the key controller.
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {
        // No-op — the picker's lifecycle is fully driven by user taps.
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCapture: onCapture) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: (UIImage?) -> Void
        init(onCapture: @escaping (UIImage?) -> Void) {
            self.onCapture = onCapture
        }
        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]
        ) {
            onCapture(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onCapture(nil)
        }
    }
}
