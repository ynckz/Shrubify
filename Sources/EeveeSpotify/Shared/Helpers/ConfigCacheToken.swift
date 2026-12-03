import Foundation

/// Stable, non-reversible identifier for the bearer token that produced a
/// cached patched `customize` response. Only this fingerprint is persisted;
/// the token itself never touches UserDefaults. Rejecting a cached body from a
/// different token prevents another account's configuration from being
/// replayed after a switch or sign-in.
enum ConfigCacheToken {
    static func fingerprint(_ token: String) -> String {
        // FNV-1a 64-bit. Deterministic across processes (unlike Hasher), which
        // is required to compare a persisted value after a relaunch.
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in token.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        return String(format: "%016llx", hash)
    }

    static func fingerprint(_ token: String?) -> String? {
        guard let token, !token.isEmpty else { return nil }
        return fingerprint(token)
    }
}
