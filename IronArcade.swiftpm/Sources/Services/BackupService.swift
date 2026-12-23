import CommonCrypto
import CryptoKit
import Foundation
import Security
import SwiftData

/// Versioned encrypted JSON wrapper for local backups.
struct EncryptedBackupEnvelope: Codable {
    var format: String
    var version: Int
    var saltB64: String
    var iterations: Int
    var sealedBoxB64: String

    enum CodingKeys: String, CodingKey {
        case format
        case version
        case saltB64 = "salt_b64"
        case iterations
        case sealedBoxB64 = "sealed_box_b64"
    }
}

enum BackupError: LocalizedError {
    case passwordTooShort(minimum: Int)
    case passwordRequired
    case wrongPasswordOrCorrupted
    case unsupportedEnvelopeVersion(Int)
    case invalidEnvelopeParameters(String)
    case corruptedData(String)
    case keyDerivationFailed(Int32)
    case randomGenerationFailed(OSStatus)
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .passwordTooShort(let minimum):
            return "Passphrase must be at least \(minimum) characters long."
        case .passwordRequired:
            return "This backup is encrypted. Enter your passphrase to unlock it."
        case .wrongPasswordOrCorrupted:
            return "Incorrect passphrase or the encrypted backup file is corrupted."
        case .unsupportedEnvelopeVersion(let version):
            return "Unsupported encrypted backup version: \(version)."
        case .invalidEnvelopeParameters(let detail):
            return "Invalid encrypted backup header: \(detail)."
        case .corruptedData(let detail):
            return "Could not read backup file: \(detail)."
        case .keyDerivationFailed(let status):
            return "Key derivation failed (error \(status))."
        case .randomGenerationFailed(let status):
            return "Could not generate secure random salt (status \(status))."
        case .encodingFailed:
            return "Failed to encode exported data as UTF-8."
        }
    }
}

enum BackupService {
    static let encryptedFormatIdentifier = "iron-arcade-encrypted"
    static let encryptedFormatVersion = 1
    static let defaultIterations = 200_000
    static let minimumPasswordLength = 8

    private static let saltLength = 16
    private static let derivedKeyLength = 32
    private static let minAllowedIterations = 10_000
    private static let maxAllowedIterations = 2_000_000

    // MARK: - Plain & Encrypted JSON Export

    @MainActor
    static func exportPlainJSON(from context: ModelContext) throws -> Data {
        let bundle = try DataService.exportBundle(from: context)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(bundle)
    }

    /// Encodes the current SwiftData store to compact JSON on `@MainActor` so encryption can run off the main thread.
    @MainActor
    static func encodePlainPayload(from context: ModelContext) throws -> Data {
        let bundle = try DataService.exportBundle(from: context)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(bundle)
    }

    @MainActor
    static func exportEncryptedBackup(from context: ModelContext, password: String) throws -> Data {
        guard password.count >= minimumPasswordLength else {
            throw BackupError.passwordTooShort(minimum: minimumPasswordLength)
        }
        let plaintext = try encodePlainPayload(from: context)
        return try encryptPayload(plaintext, password: password, iterations: defaultIterations)
    }

    // MARK: - Envelope Detection & Decode

    /// Returns `true` if `data` appears to be an encrypted Iron Arcade envelope JSON.
    static func isEncryptedBackup(_ data: Data) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let format = object["format"] as? String else {
            return false
        }
        return format == encryptedFormatIdentifier
    }

    /// Auto-detects an encrypted envelope vs a plain `ExportBundle` JSON and decodes it.
    static func decodeBackup(from data: Data, password: String?) throws -> ExportBundle {
        if isEncryptedBackup(data) {
            return try decodeEncryptedEnvelope(data, password: password)
        }
        return try decodePlainBundle(data)
    }

    // MARK: - CSV Export

    @MainActor
    static func exportLoggedSetsCSV(from context: ModelContext) throws -> Data {
        let descriptor = FetchDescriptor<LoggedSet>(sortBy: [SortDescriptor(\.loggedAt), SortDescriptor(\.setNum), SortDescriptor(\.externalID)])
        let sets = try context.fetch(descriptor)

        let sortedSets = sets.sorted { lhs, rhs in
            let lhsSessionDate = lhs.session?.startedAt ?? lhs.loggedAt
            let rhsSessionDate = rhs.session?.startedAt ?? rhs.loggedAt
            if lhsSessionDate != rhsSessionDate { return lhsSessionDate < rhsSessionDate }
            if lhs.loggedAt != rhs.loggedAt { return lhs.loggedAt < rhs.loggedAt }
            if lhs.setNum != rhs.setNum { return lhs.setNum < rhs.setNum }
            return lhs.externalID < rhs.externalID
        }

        var lines: [String] = [
            "session_date,program_name,day_label,exercise_name,weight_lb,reps,rir,rest_secs,set_type,is_pr"
        ]
        lines.reserveCapacity(sortedSets.count + 1)

        for loggedSet in sortedSets {
            let sessionDate = ISO8601DateHelper.format(loggedSet.session?.startedAt ?? loggedSet.loggedAt)
            let programName = loggedSet.session?.programDay?.program?.name ?? ""
            let dayLabel = loggedSet.session?.programDay?.label ?? ""
            let exerciseName = loggedSet.exercise?.name ?? ""
            let weightString = formatCSVWeight(loggedSet.weightLb)
            let repsString = String(loggedSet.reps)
            let rirString = loggedSet.rir.map(String.init) ?? ""
            let restString = loggedSet.restSecs.map(String.init) ?? ""
            let setTypeString = loggedSet.setTypeRaw
            let isPRString = loggedSet.isPR ? "true" : "false"

            let row = [
                sessionDate,
                programName,
                dayLabel,
                exerciseName,
                weightString,
                repsString,
                rirString,
                restString,
                setTypeString,
                isPRString
            ]
            .map(escapeCSVField)
            .joined(separator: ",")

            lines.append(row)
        }

        let csvString = lines.joined(separator: "\n") + "\n"
        guard let data = csvString.data(using: .utf8) else {
            throw BackupError.encodingFailed
        }
        return data
    }

    // MARK: - Crypto Helpers (PBKDF2-HMAC-SHA256 + AES-256-GCM)

    static func encryptPayload(_ plaintext: Data, password: String, iterations: Int = defaultIterations) throws -> Data {
        guard password.count >= minimumPasswordLength else {
            throw BackupError.passwordTooShort(minimum: minimumPasswordLength)
        }
        let salt = try generateRandomBytes(count: saltLength)
        let key = try deriveSymmetricKey(password: password, salt: salt, iterations: iterations)
        let sealedBox = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealedBox.combined else {
            throw BackupError.corruptedData("Unable to serialize encrypted payload")
        }

        let envelope = EncryptedBackupEnvelope(
            format: encryptedFormatIdentifier,
            version: encryptedFormatVersion,
            saltB64: salt.base64EncodedString(),
            iterations: iterations,
            sealedBoxB64: combined.base64EncodedString()
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(envelope)
    }

    private static func decodeEncryptedEnvelope(_ data: Data, password: String?) throws -> ExportBundle {
        let envelope: EncryptedBackupEnvelope
        do {
            envelope = try JSONDecoder().decode(EncryptedBackupEnvelope.self, from: data)
        } catch {
            throw BackupError.corruptedData("Malformed encrypted backup envelope")
        }

        guard envelope.version == encryptedFormatVersion else {
            throw BackupError.unsupportedEnvelopeVersion(envelope.version)
        }
        guard envelope.iterations >= minAllowedIterations && envelope.iterations <= maxAllowedIterations else {
            throw BackupError.invalidEnvelopeParameters("iteration count out of supported range")
        }
        guard let salt = Data(base64Encoded: envelope.saltB64), salt.count >= 8 else {
            throw BackupError.invalidEnvelopeParameters("missing or invalid salt")
        }
        guard let combined = Data(base64Encoded: envelope.sealedBoxB64), !combined.isEmpty else {
            throw BackupError.invalidEnvelopeParameters("missing or invalid sealed box")
        }
        guard let password, !password.isEmpty else {
            throw BackupError.passwordRequired
        }

        let key = try deriveSymmetricKey(password: password, salt: salt, iterations: envelope.iterations)

        let plaintext: Data
        do {
            let sealedBox = try AES.GCM.SealedBox(combined: combined)
            plaintext = try AES.GCM.open(sealedBox, using: key)
        } catch {
            throw BackupError.wrongPasswordOrCorrupted
        }

        return try decodePlainBundle(plaintext)
    }

    private static func decodePlainBundle(_ data: Data) throws -> ExportBundle {
        do {
            return try JSONDecoder().decode(ExportBundle.self, from: data)
        } catch {
            throw BackupError.corruptedData(error.localizedDescription)
        }
    }

    private static func deriveSymmetricKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        guard let passwordData = password.data(using: .utf8), !passwordData.isEmpty else {
            throw BackupError.passwordRequired
        }

        var derivedKey = Data(count: derivedKeyLength)
        let status = derivedKey.withUnsafeMutableBytes { derivedBytes -> Int32 in
            salt.withUnsafeBytes { saltBytes -> Int32 in
                passwordData.withUnsafeBytes { passwordBytes -> Int32 in
                    guard let derivedBase = derivedBytes.bindMemory(to: UInt8.self).baseAddress,
                          let saltBase = saltBytes.bindMemory(to: UInt8.self).baseAddress,
                          let passwordBase = passwordBytes.bindMemory(to: Int8.self).baseAddress else {
                        return Int32(kCCParamError)
                    }
                    return CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBase,
                        passwordData.count,
                        saltBase,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        derivedBase,
                        derivedKeyLength
                    )
                }
            }
        }

        guard status == Int32(kCCSuccess) else {
            throw BackupError.keyDerivationFailed(status)
        }
        return SymmetricKey(data: derivedKey)
    }

    private static func generateRandomBytes(count: Int) throws -> Data {
        var bytes = Data(count: count)
        let status = bytes.withUnsafeMutableBytes { buffer -> OSStatus in
            guard let baseAddress = buffer.baseAddress else {
                return errSecParam
            }
            return SecRandomCopyBytes(kSecRandomDefault, count, baseAddress)
        }
        guard status == errSecSuccess else {
            throw BackupError.randomGenerationFailed(status)
        }
        return bytes
    }

    // MARK: - CSV Formatting Helpers

    static func escapeCSVField(_ field: String) -> String {
        if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return field
    }

    private static func formatCSVWeight(_ weight: Double) -> String {
        if weight.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(weight))
        }
        let formatted = String(format: "%.2f", weight)
        var trimmed = formatted
        while trimmed.hasSuffix("0") {
            trimmed.removeLast()
        }
        if trimmed.hasSuffix(".") {
            trimmed.removeLast()
        }
        return trimmed
    }
}
