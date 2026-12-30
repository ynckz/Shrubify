import Foundation
import ObjectiveC.runtime

// Spotify 9.2 gates the playlist "Mix" button on a per-playlist mixing
// capability. Even with the global mixing feature gate forced off (b74) and
// mixing-tools=EDIT, a free account's playlist user-capabilities can still
// report the mixing capability as absent, so the button's tap predicate
// (userCapabilities.contains("mix")) fails and the button renders but does
// nothing — the state machine logs "User attempted to enable mixing without
// permissions `none`." and no-ops.
//
// This hook forces the mixing capability getters to YES so the capability is
// reported as present and the Mix action fires. Every no-argument BOOL getter
// whose selector names a mixing capability (canMixPlaylist and close variants)
// is patched across all loaded classes, so it is robust to Swift name-mangling
// and to multiple conforming types. Installed unconditionally like the b74
// feature-gate bypass; safe no-op on Spotify builds without these selectors.

enum MixingCapabilityHook {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true

        let total = objc_getClassList(nil, 0)
        guard total > 0 else {
            eeveeLog("[Shrubify][MixCap] no classes enumerated")
            return
        }
        let buf = UnsafeMutablePointer<AnyClass>.allocate(capacity: Int(total))
        defer { buf.deallocate() }
        let n = objc_getClassList(AutoreleasingUnsafeMutablePointer<AnyClass>(buf), total)

        var patchedCount = 0
        var patchedNames: [String] = []

        for i in 0..<Int(n) {
            let raw = UnsafeRawPointer(buf).load(
                fromByteOffset: i * MemoryLayout<UnsafeRawPointer>.size,
                as: UnsafeRawPointer.self)
            let cls: AnyClass = unsafeBitCast(raw, to: AnyClass.self)
            let className = String(cString: class_getName(cls))

            var count: UInt32 = 0
            guard let methods = class_copyMethodList(cls, &count) else { continue }
            defer { free(methods) }

            for index in 0..<Int(count) {
                let m = methods[index]
                let selName = String(cString: sel_getName(method_getName(m)))

                guard isMixingCapabilitySelector(selName) else { continue }
                // Only replace no-argument BOOL getters to avoid ABI mismatches.
                guard method_getNumberOfArguments(m) == 2 else { continue }
                let retPtr = method_copyReturnType(m)
                let retType = String(cString: retPtr)
                free(retPtr)
                // Accept ObjC char/bool ("c"/"B") and Swift scalar encodings
                // ("Sb" = Swift Bool, etc.) so Swift-native capability getters
                // are not skipped. A Bool-returning block is ABI-compatible
                // with all of these.
                guard retType.hasPrefix("c") || retType.hasPrefix("B") || retType.hasPrefix("S") else { continue }

                let block: @convention(block) (AnyObject) -> Bool = { _ in true }
                method_setImplementation(m, imp_implementationWithBlock(block as Any))
                patchedCount += 1
                if patchedNames.count < 12 {
                    patchedNames.append("\(className)#\(selName)")
                }
            }
        }

        if patchedCount == 0 {
            eeveeLog("[Shrubify][MixCap] no mixing-capability BOOL getters found (selector mismatch?)")
        } else {
            eeveeLog("[Shrubify][MixCap] forced \(patchedCount) mixing capability getter(s) to YES: \(patchedNames.joined(separator: ", "))")
        }
    }

    /// Mixing-capability getter selectors we force to YES. Exact match is the
    /// primary target; the looser case-insensitive substrings catch
    /// Swift-mangled or suffixed variants on conforming types.
    private static func isMixingCapabilitySelector(_ name: String) -> Bool {
        if name == "canMixPlaylist" { return true }
        let lowered = name.lowercased()
        return lowered.contains("canmix")
            || lowered.contains("mixplaylist")
            || lowered.contains("mixable")
    }
}
