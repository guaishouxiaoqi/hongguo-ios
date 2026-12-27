// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main
struct AccountThrottleSelfTest {
    static func main() throws {
        func check(_ value: @autoclosure () -> Bool, _ name: String) throws {
            guard value() else { throw HGError.message("FAIL " + name) }
        }
        func throttle(_ json: String) throws -> Int? {
            AccountRecovery.uploadThrottleSeconds(in: try ProtocolJSON.object(Data(json.utf8)))
        }
        // Code 100 is server throttling on write endpoints, not session expiry.
        let cases: [(String, Int?, String)] = [
            (#"{"code":100,"message":"操作频繁，请稍后再试"}"#, 90, "default-90"),
            (#"{"code":100,"message":"x","data":{"min_ban_time":45}}"#, 45, "data-45"),
            (#"{"code":100,"message":"x","data":{"min_ban_time":5}}"#, 30, "clamp-min-30"),
            (#"{"code":100,"message":"x","data":{"min_ban_time":3600}}"#, 600, "clamp-max-600"),
            (#"{"code":100,"message":"min_ban_time=120"}"#, 120, "message-120"),
            (#"{"code":100,"message":"\"min_ban_time\": 180"}"#, 180, "message-quoted-180"),
            (#"{"code":100,"message":"x","data":{"min_ban_time":"60"}}"#, 60, "data-string-60"),
            (#"{"code":100,"message":"x","data":{"min_ban_time":0}}"#, 90, "data-zero-default"),
            (#"{"code":100,"message":"x","data":null}"#, 90, "data-null-default"),
            // Other codes (success and session expiry) are not throttling.
            (#"{"code":0,"message":"success"}"#, nil, "success-nil"),
            (#"{"code":1003,"message":"x"}"#, nil, "expired-nil"),
        ]
        for (json, expected, name) in cases {
            let actual = try throttle(json)
            try check(actual == expected, name)
        }
        // Recoverable network failures get a delayed retry with backoff
        // (30s, 60s, then capped at 120s); other errors do not.
        let timeout = URLError(.timedOut)
        let offline = URLError(.notConnectedToInternet)
        let cancelled = URLError(.cancelled)
        try check(AccountRecovery.isTimedOut(timeout), "timeout-is-timedout")
        try check(!AccountRecovery.isTimedOut(offline), "offline-not-timedout")
        try check(!AccountRecovery.isTimedOut(cancelled), "cancelled-not-timedout")
        try check(AccountRecovery.canRetryAfterReconnect(timeout), "timeout-recoverable")
        try check(AccountRecovery.uploadRetryDelaySeconds(attempt: 1, error: timeout) == 30, "backoff-1")
        try check(AccountRecovery.uploadRetryDelaySeconds(attempt: 2, error: timeout) == 60, "backoff-2")
        try check(AccountRecovery.uploadRetryDelaySeconds(attempt: 3, error: timeout) == 120, "backoff-3")
        try check(AccountRecovery.uploadRetryDelaySeconds(attempt: 9, error: offline) == 120, "backoff-cap")
        try check(AccountRecovery.uploadRetryDelaySeconds(attempt: 0, error: timeout) == 30, "backoff-zero-clamped")
        try check(AccountRecovery.uploadRetryDelaySeconds(attempt: 1, error: cancelled) == nil, "backoff-cancelled-nil")
        print("PASS account-throttle")
    }
}
