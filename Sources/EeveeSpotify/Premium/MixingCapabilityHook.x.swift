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

        // Raw code patching is deferred until after launch: in LiveContainer the
        // tweak is loaded very early by TweakLoader, and touching Mach-O images
        // there can take the guest app down before it ever renders. Getter
        // swizzling below is safe and runs immediately; the predicate patch runs
        // once the app is up so its synchronous diagnostics are persisted first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
            MixingCapabilityHook.patchMixTapPredicate()
        }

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

    // The Swift predicate at 0x105ec1088 in the arm64 Spotify 9.2.8 binary
    // returns true iff the playlist's entity-capabilities dictionary maps
    // "mix" to "true". Its first 24 bytes (prologue + first helper call) are
    // unique in the binary, so locate it by signature in the __TEXT of every
    // loaded image instead of assuming the Spotify executable is dyld image 0
    // at a fixed slide. Sideloader containers wrap/relocate the app bundle, so
    // image 0 is not necessarily the Spotify binary at runtime.
    private static let mixTapPredicateSignature: [UInt8] = [
        0xF4, 0x4F, 0xBE, 0xA9, 0xFD, 0x7B, 0x01, 0xA9,
        0xFD, 0x43, 0x00, 0x91, 0x08, 0x08, 0x40, 0xF9,
        0x48, 0x01, 0x00, 0xB4, 0x91, 0x35, 0x0F, 0x95
    ]
    // `stp x20, x19, [sp, #-0x20]!` — first instruction of the predicate.
    private static let mixTapPredicateFirstWord: UInt32 = 0xA9BE4FF4

    // Offset of the predicate from its image base (0x105ec1088 - 0x100000000).
    private static let mixTapPredicateOffset: Int = 0x5EC1088
    private static var tapPatchAttempted = false

    private static func mixLog(_ line: String) {
        EeveeLog.writeSync("[Shrubify][MixCap] " + line)
    }

    private static func patchMixTapPredicate() {
        guard !tapPatchAttempted else { return }
        tapPatchAttempted = true

        let imageCount = _dyld_image_count()
        mixLog("enumeration start: \(imageCount) loaded image(s)")

        let offset = UInt(mixTapPredicateOffset)
        var matched: UnsafeRawPointer?
        for index in 0..<imageCount {
            guard let header = _dyld_get_image_header(index) else { continue }
            let headerRaw = UnsafeRawPointer(header)
            let base = UInt(bitPattern: headerRaw)
            let namePtr = _dyld_get_image_name(index)
            let name = namePtr != nil ? String(cString: namePtr!) : "?"
            let magic = headerRaw.loadUnaligned(fromByteOffset: 0, as: UInt32.self)
            guard magic == 0xFEEDFACF else {
                mixLog("image \(index) \(name) non-64 magic \(String(magic, radix: 16))")
                continue
            }
            let filetype = headerRaw.loadUnaligned(fromByteOffset: 12, as: UInt32.self)
            guard let text = textSegment(of: headerRaw) else { continue }
            let hasWord = UInt(text.size) > offset + 4
            var word: UInt32 = 0
            if hasWord, let ptr = UnsafeRawPointer(bitPattern: base + offset) {
                word = ptr.loadUnaligned(fromByteOffset: 0, as: UInt32.self)
            }
            if index == 0 || filetype == 2 || text.size >= 0x01000000 || name.lowercased().contains("spotify") {
                mixLog("image \(index) \(name) type=\(filetype) base=\(String(base, radix: 16)) text=\(String(text.size, radix: 16)) word@5ec1088=\(hasWord ? String(word, radix: 16) : "out")")
            }
            if hasWord && word == mixTapPredicateFirstWord,
               let ptr = UnsafeRawPointer(bitPattern: base + offset),
               signatureMatches(at: ptr) {
                matched = ptr
                mixLog("full signature matched in image \(index) \(name) at \(String(base + offset, radix: 16)) (base \(String(base, radix: 16)), text \(String(text.size, radix: 16)), type \(filetype))")
                break
            }
        }
        guard let target = matched else {
            mixLog("predicate signature not found in \(imageCount) image(s); not patched")
            return
        }
        // Full __TEXT signature must match before touching code.
        patchTapPredicateCode(at: target)
    }

    private static func signatureMatches(at target: UnsafeRawPointer) -> Bool {
        for (i, byte) in mixTapPredicateSignature.enumerated() {
            if target.loadUnaligned(fromByteOffset: i, as: UInt8.self) != byte { return false }
        }
        return true
    }

    // __TEXT (address, vmsize) of a 64-bit Mach-O image; nil for other images.
    private static func textSegment(of header: UnsafeRawPointer) -> (address: UInt, size: Int)? {
        let magic = header.loadUnaligned(fromByteOffset: 0, as: UInt32.self)
        guard magic == 0xFEEDFACF else { return nil }
        let ncmds = Int(header.loadUnaligned(fromByteOffset: 16, as: UInt32.self))
        var cmd = header.advanced(by: 32)
        for _ in 0..<ncmds {
            let cmdId = cmd.loadUnaligned(fromByteOffset: 0, as: UInt32.self)
            let cmdSize = Int(cmd.loadUnaligned(fromByteOffset: 4, as: UInt32.self))
            if cmdId == 0x19 { // LC_SEGMENT_64
                let segPtr = cmd.advanced(by: 8).assumingMemoryBound(to: CChar.self)
                var nameBytes: [UInt8] = []
                for i in 0..<16 {
                    let c = segPtr[i]
                    if c == 0 { break }
                    nameBytes.append(UInt8(bitPattern: c))
                }
                let name = String(decoding: nameBytes, as: UTF8.self)
                if name == "__TEXT" {
                    let vmsize = cmd.loadUnaligned(fromByteOffset: 32, as: UInt64.self)
                    return (UInt(bitPattern: header), Int(vmsize))
                }
            }
            guard cmdSize > 0 else { break }
            cmd = cmd.advanced(by: cmdSize)
        }
        return nil
    }

    private static func patchTapPredicateCode(at target: UnsafeRawPointer) {
        let targetAddr = UInt(bitPattern: target)
        let first = target.loadUnaligned(fromByteOffset: 0, as: UInt32.self)
        guard first == mixTapPredicateFirstWord else {
            mixLog("matched signature but first word is \(String(first, radix: 16)); not patched")
            return
        }

        let pageSize = UInt(getpagesize())
        let pageStart = targetAddr & ~(pageSize - 1)
        let length = vm_size_t(pageSize)
        let mutable = UnsafeMutableRawPointer(mutating: target)

        mixLog("patching code at \(String(targetAddr, radix: 16)) page \(String(pageStart, radix: 16)): calling vm_protect(RW|COPY)")
        // VM_PROT_COPY gives us a private writable copy of the signed code
        // page; fall back to plain RW if COPY is rejected.
        var kr = vm_protect(
            mach_task_self_,
            vm_address_t(pageStart),
            length,
            0,
            VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY
        )
        mixLog("vm_protect(RW|COPY) returned \(kr)")
        if kr != KERN_SUCCESS {
            kr = vm_protect(
                mach_task_self_,
                vm_address_t(pageStart),
                length,
                0,
                VM_PROT_READ | VM_PROT_WRITE
            )
            mixLog("vm_protect(RW) returned \(kr)")
        }
        guard kr == KERN_SUCCESS else {
            mixLog("tap predicate page not writable (kr=\(kr)); not patched")
            return
        }

        // `mov w0, #1` ; `ret`
        let patch: [UInt32] = [0x52800020, 0xD65F03C0]
        patch.withUnsafeBytes { raw in
            guard let src = raw.baseAddress else { return }
            mutable.copyMemory(from: src, byteCount: raw.count)
        }
        mixLog("patch bytes written")
        typealias IcacheInvalidateFn = @convention(c) (UnsafeMutableRawPointer?, Int) -> Void
        if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sys_icache_invalidate") {
            let invalidate = unsafeBitCast(sym, to: IcacheInvalidateFn.self)
            invalidate(mutable, patch.count * MemoryLayout<UInt32>.size)
            mixLog("icache invalidated")
        } else {
            mixLog("sys_icache_invalidate symbol unavailable")
        }

        _ = vm_protect(
            mach_task_self_,
            vm_address_t(pageStart),
            length,
            0,
            VM_PROT_READ | VM_PROT_EXECUTE
        )
        mixLog("page restored to RX")

        let patched = target.loadUnaligned(fromByteOffset: 0, as: UInt32.self)
        mixLog("tap predicate patched at \(String(targetAddr, radix: 16)): \(String(first, radix: 16)) -> \(String(patched, radix: 16))")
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
