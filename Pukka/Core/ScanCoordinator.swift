import Foundation
import UIKit
import SwiftUI

// ScanCoordinator is the brain of the scan flow. A view binds to it, taps
// `startScan()`, and observes `phase` — that's the whole public surface.
// Progress updates from the Pi get translated into the current phase's
// associated value on the main actor so SwiftUI can animate them smoothly.
//
// Every phase transition also fires:
//   - A haptic (tactile signal)
//   - An audio tone (auditory signal)
//   - A VoiceOver announcement (for blind users)
// Together these guarantee the user perceives the state change through at
// least one modality regardless of where their attention is.
@Observable
@MainActor
final class ScanCoordinator {
    private(set) var phase: ScanPhase = .idle

    // Presentation state lives here (not on HomeView) so external triggers —
    // Home Screen quick action, Siri intent, deep link — can surface the scan
    // flow without needing to reach into a specific view's @State.
    var isPresentingScan: Bool = false

    private let client: any PiClient
    private let store: ScanStore
    private var task: Task<Void, Never>?
    private var materialContinuation: CheckedContinuation<Void, Never>?

    init(client: any PiClient, store: ScanStore) {
        self.client = client
        self.store = store
    }

    func startScan(present: Bool = true) {
        if present { isPresentingScan = true }
        guard case .idle = phase else { return }
        task?.cancel()
        task = Task { [weak self] in
            await self?.runScan()
        }
    }

    func cancel() {
        task?.cancel()
        resumeMaterialPromptIfNeeded()
        Task { await client.cancel() }
        setPhase(.idle)
        isPresentingScan = false
    }

    func reset() {
        task?.cancel()
        resumeMaterialPromptIfNeeded()
        setPhase(.idle)
        isPresentingScan = false
    }

    func confirmMaterialReady() {
        resumeMaterialPromptIfNeeded()
    }

    // MARK: - Main flow

    private func runScan() async {
        do {
            // 1. Connecting
            setPhase(.connecting)
            Haptics.impact(.soft)
            let reachable = await client.ping()
            guard reachable else {
                throw PukkaError.deviceUnreachable
            }

            // 2. Capturing
            setPhase(.capturing(progress: 0))
            AudioFeedback.shared.playCapture()
            Haptics.playCapture()
            announce("Capturing photos")

            let captureID = try await client.capture { [weak self] progress in
                Task { @MainActor in
                    self?.setPhase(.capturing(progress: progress))
                }
            }

            // 3. Material spectra
            for material in MaterialScanTarget.allCases {
                setPhase(.materialPrompt(material))
                Haptics.impact(.soft)
                announce("Place the sensor on \(material.displayName)")
                await waitForMaterialConfirmation()
                try Task.checkCancellation()

                setPhase(.materialScanning(material, progress: 0))
                Haptics.playCapture()
                announce("Scanning \(material.displayName)")
                try await client.captureMaterial(captureID: captureID, material: material) { [weak self] progress in
                    Task { @MainActor in
                        self?.setPhase(.materialScanning(material, progress: progress))
                    }
                }
            }

            // 4. Authenticating
            setPhase(.authenticating(progress: 0))
            AudioFeedback.shared.playTransition()
            Haptics.impact(.light)
            announce("Authenticating")

            let result = try await client.authenticate(captureID: captureID) { [weak self] progress in
                Task { @MainActor in
                    self?.setPhase(.authenticating(progress: progress))
                }
            }

            // 5. Result
            setPhase(.result(result))
            playResultFeedback(for: result)
            announceResult(result)

            // Persist in history
            store.append(ScanRecord(result: result))

        } catch is CancellationError {
            setPhase(.failed(.cancelled))
        } catch let error as PukkaError {
            setPhase(.failed(error))
            Haptics.notify(.error)
        } catch {
            setPhase(.failed(.invalidResponse))
            Haptics.notify(.error)
        }
    }

    // MARK: - Helpers

    private func setPhase(_ phase: ScanPhase) {
        withAnimation(.smooth(duration: 0.35)) {
            self.phase = phase
        }
    }

    private func waitForMaterialConfirmation() async {
        await withCheckedContinuation { continuation in
            materialContinuation = continuation
        }
    }

    private func resumeMaterialPromptIfNeeded() {
        guard let continuation = materialContinuation else { return }
        materialContinuation = nil
        continuation.resume()
    }

    private func playResultFeedback(for result: ScanResult) {
        switch result.verdict {
        case .genuine:
            AudioFeedback.shared.playGenuine()
            Haptics.playGenuine()
        case .counterfeit:
            AudioFeedback.shared.playCounterfeit()
            Haptics.playCounterfeit()
        case .inconclusive:
            AudioFeedback.shared.playInconclusive()
            Haptics.notify(.warning)
        }
    }

    private func announce(_ text: String) {
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    private func announceResult(_ result: ScanResult) {
        let pct = Int(result.confidence * 100)
        let text = "\(result.verdict.displayName). Confidence \(pct) percent."
        // Delay slightly so the verdict tone and haptic land first
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }
}
