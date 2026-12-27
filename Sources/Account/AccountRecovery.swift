// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import CryptoKit

/// An opt-in always belongs to a verified profile. Never carry it across an account switch.
struct ProgressUploadPreference {
    let defaults: UserDefaults
    private let legacy = "account.progressUploadsEnabled"

    private func key(_ owner: String) -> String {
        let digest = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return "account.progressUploadsEnabled." + digest
    }

    func restore(savedOwner: String?) -> Bool {
        defer { defaults.removeObject(forKey: legacy) }
        guard let owner = savedOwner, !owner.isEmpty else { return false }
        if defaults.object(forKey: key(owner)) == nil, let old = defaults.object(forKey: legacy) as? Bool {
            set(old, for: owner)
        }
        return enabled(for: owner)
    }

    func enabled(for owner: String) -> Bool {
        !owner.isEmpty && defaults.bool(forKey: key(owner))
    }

    func set(_ enabled: Bool, for owner: String) {
        guard !owner.isEmpty else { return }
        defaults.set(enabled, forKey: key(owner))
    }
}

enum AccountRecovery {
    static func networkJustBecameAvailable(from previous: Bool?, to available: Bool) -> Bool {
        available && previous == false
    }

    /// Default wait when a throttled (code 100) response carries no ban time.
    static let uploadThrottleDefaultSeconds = 90

    /// Extracts the server throttle window from a code-100 response: prefers
    /// `data.min_ban_time`, falls back to a `min_ban_time` mention in the
    /// message, clamps to 30...600 seconds, and defaults to 90 seconds.
    /// Returns nil for any other business code.
    static func uploadThrottleSeconds(in json: [String: Any]) -> Int? {
        guard ProtocolJSON.integer(json["code"]) == 100 else { return nil }
        var seconds = ProtocolJSON.integer(ProtocolJSON.dictionary(json["data"])["min_ban_time"])
        if seconds <= 0 {
            let message = ProtocolJSON.text(json["message"]) + ProtocolJSON.text(json["msg"])
            if let match = message.range(of: #"min_ban_time"?\s*[:=]\s*(\d+)"#, options: .regularExpression) {
                let digits = message[match].filter { $0.isNumber }
                seconds = Int(digits) ?? 0
            }
        }
        guard seconds > 0 else { return uploadThrottleDefaultSeconds }
        return min(max(seconds, 30), 600)
    }

    static func canRetryAfterReconnect(_ error: Error) -> Bool {
        guard let network = error as? URLError else { return false }
        switch network.code {
        case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost,
             .dnsLookupFailed, .timedOut, .dataNotAllowed, .internationalRoamingOff: return true
        default: return false
        }
    }

    /// True only for a request timeout (NSURLErrorTimedOut, -1001). Timeouts are
    /// usually transient slow responses, so the upload retries once silently
    /// before surfacing the failure.
    static func isTimedOut(_ error: Error) -> Bool {
        (error as? URLError)?.code == .timedOut
    }

    /// Backoff before the next automatic upload attempt after a recoverable
    /// network failure: 30s, 60s, then capped at 120s. `attempt` is the count
    /// of consecutive recoverable failures (1-based). Returns nil when the
    /// error is not recoverable, so no delayed retry is scheduled.
    static func uploadRetryDelaySeconds(attempt: Int, error: Error) -> Int? {
        guard canRetryAfterReconnect(error) else { return nil }
        switch max(attempt, 1) {
        case 1: return 30
        case 2: return 60
        default: return 120
        }
    }

    static func uploadFailureDetail(_ error: Error) -> String {
        if let network = error as? URLError {
            return "网络请求错误 \(network.code.rawValue)：\(network.localizedDescription)"
        }
        if let localized = error as? LocalizedError, let detail = localized.errorDescription, !detail.isEmpty {
            return detail
        }
        return error.localizedDescription
    }
}
