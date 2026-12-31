import Foundation
import ObjectiveC.runtime
import Darwin
import MachO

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
// and to multiple conforming types.
//
// The tap predicate itself does not go through the ObjC getters: it reads the
// raw entity-capabilities dictionary directly and checks `"mix" == "true"`.
// That dictionary is populated from server data that never includes "mix" for
// a free account, so we also patch the Swift predicate at 0x105ec1088
// (`ldr x8, [x0, #0x10]; cbz ...`) to `mov w0, #1; ret`. The patch verifies the
// original first instruction before writing, and logs every step.
//
// Installed unconditionally like the b74 feature-gate bypass; safe no-op on
// Spotify builds without these selectors.

enum MixingCapabilityHook {
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true

        patchMixTapPredicate()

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

    // MARK: - Raw tap-predicate patch

    // Image-relative offset of the Swift predicate in Spotify 9.2.8
    // (0x105ec1088 - 0x100000000 image base). It returns true iff the
    // playlist's entity-capabilities dictionary maps "mix" to "true".
    private static let mixTapPredicateOffset: UInt = 0x5EC1088
    // `stp x20, x19, [sp, #-0x20]!` — expected first instruction, used as a
    // build fingerprint so the patch is skipped on any different binary.
    private static let mixTapPredicateFirstWord: UInt32 = 0xA9BE4FF4

    private static func patchMixTapPredicate() {
        guard let header = _dyld_get_image_header(0) else {
            eeveeLog("[Shrubify][MixCap] main image header unavailable; tap predicate not patched")
            return
        }
        let base = UInt(bitPattern: UnsafeRawPointer(header))
        let targetAddr = base + mixTapPredicateOffset
        guard let target = UnsafeMutableRawPointer(bitPattern: targetAddr) else {
            eeveeLog("[Shrubify][MixCap] invalid tap predicate address")
            return
        }

        let first = target.load(fromByteOffset: 0, as: UInt32.self)
        guard first == mixTapPredicateFirstWord else {
            eeveeLog("[Shrubify][MixCap] tap predicate fingerprint mismatch at \(String(targetAddr, radix: 16)): found \(String(first, radix: 16))")
            return
        }

        let pageSize = UInt(getpagesize())
        let pageStart = targetAddr & ~(pageSize - 1)
        let length = vm_size_t(pageSize)

        // VM_PROT_COPY gives us a private writable copy of the signed code
        // page; fall back to plain RW if COPY is rejected.
        var kr = vm_protect(
            mach_task_self_,
            vm_address_t(pageStart),
            length,
            0,
            VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY
        )
        if kr != KERN_SUCCESS {
            kr = vm_protect(
                mach_task_self_,
                vm_address_t(pageStart),
                length,
                0,
                VM_PROT_READ | VM_PROT_WRITE
            )
        }
        guard kr == KERN_SUCCESS else {
            eeveeLog("[Shrubify][MixCap] tap predicate page not writable (kr=\(kr)); not patched")
            return
        }

        // `mov w0, #1` ; `ret`
        let patch: [UInt32] = [0x52800020, 0xD65F03C0]
        patch.withUnsafeBytes { raw in
            guard let src = raw.baseAddress else { return }
            target.copyMemory(from: src, byteCount: raw.count)
        }
        typealias IcacheInvalidateFn = @convention(c) (UnsafeMutableRawPointer?, Int) -> Void
        if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sys_icache_invalidate") {
            let invalidate = unsafeBitCast(sym, to: IcacheInvalidateFn.self)
            invalidate(target, rawByteCount(2))
        }

        _ = vm_protect(
            mach_task_self_,
            vm_address_t(pageStart),
            length,
            0,
            VM_PROT_READ | VM_PROT_EXECUTE
        )

        let patched = target.load(fromByteOffset: 0, as: UInt32.self)
        eeveeLog("[Shrubify][MixCap] tap predicate patched at \(String(targetAddr, radix: 16)): \(String(first, radix: 16)) -> \(String(patched, radix: 16))")
    }

    private static func rawByteCount(_ wordCount: Int) -> Int {
        return wordCount * MemoryLayout<UInt32>.size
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
