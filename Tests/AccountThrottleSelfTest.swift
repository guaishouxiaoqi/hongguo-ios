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
        try check(try throttle(#"{"code":100,"message":"操作频繁，请稍后再试"}"#) == 90, "default-90")
        try check(try throttle(#"{"code":100,"message":"x","data":{"min_ban_time":45}}"#) == 45, "data-45")
        try check(try throttle(#"{"code":100,"message":"x","data":{"min_ban_time":5}}"#) == 30, "clamp-min-30")
        try check(try throttle(#"{"code":100,"message":"x","data":{"min_ban_time":3600}}"#) == 600, "clamp-max-600")
        try check(try throttle(#"{"code":100,"message":"min_ban_time=120"}"#) == 120, "message-120")
        try check(try throttle(#"{"code":100,"message":"\"min_ban_time\": 180"}"#) == 180, "message-quoted-180")
        try check(try throttle(#"{"code":100,"message":"x","data":{"min_ban_time":"60"}}"#) == 60, "data-string-60")
        try check(try throttle(#"{"code":100,"message":"x","data":{"min_ban_time":0}}"#) == 90, "data-zero-default")
        try check(try throttle(#"{"code":100,"message":"x","data":null}"#) == 90, "data-null-default")
        // Other codes (success and session expiry) are not throttling.
        try check(try throttle(#"{"code":0,"message":"success"}"#) == nil, "success-nil")
        try check(try throttle(#"{"code":1003,"message":"x"}"#) == nil, "expired-nil")
        print("PASS account-throttle")
    }
}
