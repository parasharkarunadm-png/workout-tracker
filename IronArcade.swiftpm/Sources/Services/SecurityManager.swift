import Foundation
import LocalAuthentication
import SwiftUI

@MainActor
final class SecurityManager: ObservableObject {
    @AppStorage("faceIDLockEnabled") var isLockEnabled: Bool = false {
        didSet {
            if !isLockEnabled {
                isLocked = false
            }
        }
    }

    @Published var isLocked: Bool = false
    @Published var lastAuthError: String?

    init() {
        if UserDefaults.standard.bool(forKey: "faceIDLockEnabled") {
            isLocked = true
        }
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        if isLockEnabled && phase == .background {
            isLocked = true
        }
    }

    func authenticate() async {
        guard isLockEnabled else {
            isLocked = false
            return
        }

        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            lastAuthError = error?.localizedDescription ?? "Authentication unavailable on this device."
            isLocked = false
            return
        }

        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Unlock your private Iron Arcade workout log."
            )
            if success {
                isLocked = false
                lastAuthError = nil
            }
        } catch {
            lastAuthError = error.localizedDescription
            isLocked = true
        }
    }
}
