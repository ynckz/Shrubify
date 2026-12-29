import Orion
import EeveeSpotifyC
import UIKit
import Foundation
import ObjectiveC.runtime

func writeDebugLog(_ message: String) {
    EeveeLog.write("[Shrubify] " + DebugLogSanitizer.sanitize(message))
}

// Kept in the environment so Orion reinits in the same process don't restart the 30s auth window.
let tweakInitTime: Date = {
    if let existing = getenv("EEVEE_BOOT_TIME"),
       let interval = Double(String(cString: existing)) {
        return Date(timeIntervalSince1970: interval)
    }
    let now = Date()
    setenv("EEVEE_BOOT_TIME", "\(now.timeIntervalSince1970)", 1)
    return now
}()

func exitApplication() {
    UIControl().sendAction(#selector(URLSessionTask.suspend), to: UIApplication.shared, for: nil)
    Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { _ in
        exit(EXIT_SUCCESS)
    }
}

// Split so bootstrap patching survives UI hooks breaking on a given Spotify build.
struct ResponseTransportGroup: HookGroup { }
// Spotify 9.2 moved its RPC data delegate off SPTDataLoaderService.
struct CoreResponseTransportGroup: HookGroup { }
struct PremiumBootstrapGroup: HookGroup { }
struct PremiumUIHooksGroup: HookGroup { }

struct BasePremiumPatchingGroup: HookGroup { }

struct IOS14PremiumPatchingGroup: HookGroup { }
struct NonIOS14PremiumPatchingGroup: HookGroup { }
struct IOS14And15PremiumPatchingGroup: HookGroup { }
struct V91PremiumPatchingGroup: HookGroup { }
struct LatestPremiumPatchingGroup: HookGroup { }

// Early 9.1.x builds dropped the offline helper; newer ones bring it back.
func activateV91ServerSidedReminderIfAvailable() {
    let className = ContentOffliningUIHelperImplementationModernHook.targetName
    let selector = Selector((
        "downloadToggledWithCurrentAvailability:addAction:removeAction:pageIdentifier:pageURI:interactionID:"
    ))

    guard let cls = NSClassFromString(className),
          class_getInstanceMethod(cls, selector) != nil else {
        writeDebugLog("[INIT] Server-sided download reminder unavailable on this 9.1.x build")
        return
    }

    LatestPremiumPatchingGroup().activate()
    writeDebugLog("[INIT] Activated server-sided download reminder for 9.1.x")
}

// Hooking a method the class does not implement is fatal, so verify the whole
// delegate contract before touching SPTCoreURLSessionDataDelegate. Returns
// whether the patching transport is actually installed.
@discardableResult
func activateCoreResponseTransportIfAvailable() -> Bool {
    guard EeveeSpotify.usesCoreResponseTransport else { return false }

    let className = CoreURLSessionTransportHook.targetName
    guard let cls = NSClassFromString(className) else {
        writeDebugLog("[INIT] Core response transport unavailable: missing \(className)")
        return false
    }

    let required = [
        "URLSession:task:didCompleteWithError:",
        "URLSession:dataTask:didReceiveResponse:completionHandler:",
        "URLSession:dataTask:didReceiveData:",
    ]
    for selector in required where class_getInstanceMethod(cls, NSSelectorFromString(selector)) == nil {
        writeDebugLog("[INIT] Core response transport unavailable: \(className) lacks \(selector)")
        return false
    }

    CoreResponseTransportGroup().activate()
    writeDebugLog("[INIT] Activated core response transport (\(className))")
    return true
}

func activatePremiumPatchingGroup() {
    BasePremiumPatchingGroup().activate()

    if EeveeSpotify.hookTarget == .lastAvailableiOS14 {
        IOS14PremiumPatchingGroup().activate()
    }
    else if EeveeSpotify.hookTarget == .v91 {
        NonIOS14PremiumPatchingGroup().activate()
        // Removed in 9.1.28; hooking a missing method is fatal.
        let trackRowsSel = Selector(("initWithViewURI:onDemandSet:onDemandTrialService:trackRowsEnabled:productState:"))
        if UIView.instancesRespond(to: trackRowsSel) {
            V91PremiumPatchingGroup().activate()
        }
    }
    else {
        NonIOS14PremiumPatchingGroup().activate()

        if EeveeSpotify.hookTarget == .lastAvailableiOS15 {
            IOS14And15PremiumPatchingGroup().activate()
        }
        else {
            LatestPremiumPatchingGroup().activate()
        }
    }
}

// MARK: - Session protection activation
func activateSessionLogoutProtection(minimal: Bool) {
    func log(_ msg: String) {
        eeveeLog("[Shrubify][SessionProtect] %@", msg)
    }

    @inline(__always)
    func classHasInstanceMethod(_ cls: AnyClass, _ sel: Selector) -> Bool {
        return class_getInstanceMethod(cls, sel) != nil
    }

    if minimal {
        if let cls = NSClassFromString("NSURLSessionTask"), classHasInstanceMethod(cls, #selector(URLSessionTask.resume)) {
            SessionLogoutNetworkHookGroup().activate()
            log("Activated URLSessionTask hooks (minimal)")
        } else {
            log("Skipped URLSessionTask hooks (missing selector)")
        }
        return
    }

    if let cls = NSClassFromString("SPTAuthSessionImplementation") {
        let required: [Selector] = [
            Selector(("logout")),
            Selector(("logoutWithReason:")),
            Selector(("callSessionDidLogoutOnDelegateWithReason:")),
            Selector(("logWillLogoutEventWithLogoutReason:")),
            Selector(("destroy")),
        ]
        let ok = required.allSatisfy { classHasInstanceMethod(cls, $0) }
        if ok {
            SessionLogoutAuthHookGroup().activate()
            log("Activated auth hooks")
        } else {
            log("Skipped auth hooks (missing selector)")
        }
    } else {
        log("Skipped auth hooks (missing class SPTAuthSessionImplementation)")
    }

    if let cls = NSClassFromString("_TtC24Connectivity_SessionImpl18SessionServiceImpl") {
        let required: [Selector] = [
            Selector(("automatedLogoutThenLogin")),
            Selector(("userInitiatedLogout")),
            Selector(("sessionDidLogout:withReason:")),
        ]
        let ok = required.allSatisfy { classHasInstanceMethod(cls, $0) }
        if ok {
            SessionLogoutConnectivityHookGroup().activate()
            log("Activated connectivity hooks")
        } else {
            log("Skipped connectivity hooks (missing selector)")
        }
    } else {
        log("Skipped connectivity hooks (missing class SessionServiceImpl)")
    }

    if let cls = NSClassFromString("ARTWebSocketTransport") {
        let required: [Selector] = [
            Selector(("webSocket:didReceiveMessage:")),
            Selector(("webSocket:didFailWithError:")),
        ]
        let ok = required.allSatisfy { classHasInstanceMethod(cls, $0) }
        if ok {
            SessionLogoutAblyHookGroup().activate()
            log("Activated Ably hooks")
        } else {
            log("Skipped Ably hooks (missing selector)")
        }
    } else {
        log("Skipped Ably hooks (missing class ARTWebSocketTransport)")
    }

    if let cls = NSClassFromString("NSURLSessionTask"), classHasInstanceMethod(cls, #selector(URLSessionTask.resume)) {
        SessionLogoutNetworkHookGroup().activate()
        log("Activated URLSessionTask hooks")
    } else {
        log("Skipped URLSessionTask hooks (missing selector)")
    }
}

// MARK: - Bootstrap breadcrumbs
@inline(__always)
func eeveeBreadcrumb(_ label: String) {
    let path = NSTemporaryDirectory() + "eeveespotify_boot.txt"
    let ts = Date().description
    let line = "[\(ts)] \(label)\n"
    if let data = line.data(using: .utf8) {
        if FileManager.default.fileExists(atPath: path), let h = FileHandle(forWritingAtPath: path) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}

@inline(__always)
func eeveeEnvFlag(_ name: String) -> Bool {
    guard let v = getenv(name) else { return false }
    let s = String(cString: v).lowercased()
    return s == "1" || s == "true" || s == "yes" || s == "y"
}

struct EeveeSpotify: Tweak {
    static let version = GeneratedConfig.tweakVersion
    static let buildNumber = "1"
    static let spotifyVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    static let repoSlug = GeneratedConfig.repoSlug

    static var hookTarget: VersionHookTarget {
        let version = spotifyVersion

        eeveeLog("[Shrubify] Detected Spotify version: \(version)")

        switch version {
        case "9.0.48":
            return .lastAvailableiOS15
        case "8.9.8":
            return .lastAvailableiOS14
        case _ where version.hasPrefix("9.1.") || version.hasPrefix("9.2."):
            return .v91
        default:
            return .latest
        }
    }

    /// Spotify 9.2.x delivers its RPC responses through
    /// SPTCoreURLSessionDataDelegate instead of SPTDataLoaderService. Premium
    /// bodies (bootstrap, customize, browsita/casita feeds) only arrive there,
    /// so the 9.1 data-loader hooks never saw them: the account stayed on the
    /// Free plan and home-feed ads were not stripped.
    static var usesCoreResponseTransport: Bool {
        let parts = spotifyVersion.split(separator: ".")
        guard parts.count >= 2,
              let major = Int(parts[0]),
              let minor = Int(parts[1]) else {
            return false
        }
        return major > 9 || (major == 9 && minor >= 2)
    }

    // MARK: - Non-fatal hook error handling
    // Orion's default fatalErrors on any failed hook, including DefaultGroup hooks activated before init().
    static func handleError(_ error: OrionHookError) {
        let description = error.description
        eeveeLog("[Shrubify][OrionError] Hook activation failed (non-fatal): %@", description)
        writeDebugLog("[ORION ERROR] \(description)")
        eeveeBreadcrumb("Orion hook activation failed (continuing): \(description)")
    }

    init() {
        eeveeBreadcrumb("Tweak init() entered")
        if UserDefaults.standard.integer(forKey: "ShrubifyConfigurationSchema") < 5 {
            // The first beta/4.2.5 patched build persisted customize data gated
            // by the bearer token, which rejected the cache whenever Spotify
            // rotated the access token. Drop that state together with the
            // remote-config cache so the next customize request is a fresh 200
            // patched by the token-independent cache path.
            UserDefaults.cachedCustomizeData = nil
            UserDefaults.cachedCustomizeEnvironment = nil
            UserDefaults.overwriteConfiguration = false
            UserDefaults.standard.removeObject(forKey: "eeveeCachedCustomizeToken")
            OfflineHelper.resetData()
            UserDefaults.standard.set(5, forKey: "ShrubifyConfigurationSchema")
        }
        ShrubifyEvolvedMigration.apply()
        // A stale flag cancels the next bootstrap and hangs the splash screen.
        UserDefaults.hasPatchedBootstrap = false

        if eeveeEnvFlag("EEVEE_DISABLE_ALL") {
            eeveeBreadcrumb("EEVEE_DISABLE_ALL=1 -> returning without hooks")
            return
        }

        LaunchRecovery.begin()

        // Compatibility mode: disable hooks that commonly drift with Spotify UI changes.
        // Keep base settings and core initialization active so users can turn it off.
        let stabilityMode = LaunchRecovery.stabilityMode
        if stabilityMode { writeDebugLog("[STABILITY] Optional interface hooks disabled") }

        // Local-only premium force; independent of patching, so premium UI survives everything else being off.
        activateEeveePremiumForce()

        // Must run before Spotify issues its first attributes request, which it
        // does within a second of launch. On 9.2 that request is conditional and
        // answers 304 without a body, so strip its validators up front.
        activateNebulaAttributes()

        if LyricsActivationPolicy.shouldCapturePlayer(replacingLyrics: UserDefaults.shouldReplaceLyrics,
            stabilityMode: stabilityMode) {
            PlaybackCaptureGroup().activate()
            // The user's standalone lyrics view is independent of experimental
            // player/navigation styling, including iPad compatibility recovery.
            activateKaraokePlaybackCapture()
        }
        // Ad filtering and the local Shrubify badge also apply with native lyrics.
        ResponseTransportGroup().activate()
        let coreTransport = activateCoreResponseTransportIfAvailable()
        activateTelemetryBlock()
        activateTheme()
        // Lightweight, opt-in local statistics timer. No private Spotify hooks required.
        DispatchQueue.main.async { ShrubifyReplayStore.shared.start() }
        if !stabilityMode {
            activateEvolvedInterface()
            if EvolvedInterfaceAvailability.supportsCustomInterface {
                // 9.2 playlist mixing: keep the server feature-gate handler off
                // even if an older Shrubify build stored a true override for it.
                RemoteFlags.shared.force(
                    ["ios-playlistcuration-mats.feature_gate_enabled": false],
                    by: "MixingGate"
                )
                activateRemoteFlags()
            }
        }
        // 9.2 playlist mixing (b75): force the per-playlist mixing capability
        // getters to YES so the Mix button's tap predicate passes. Unconditional
        // and cheap; a safe no-op on builds without these selectors.
        MixingCapabilityHook.install()
        activateRatingPromptBlock()

        if !stabilityMode { activateEeveeCrossfadeForce() }
        activateEeveeAdBlockerExtended()
        activateUpsellPopupBlocker()
        activateUpsellServiceBlocker()
        activateClientMessagingPlatformBlocker()

        if NSClassFromString("HUBViewModelBuilderImplementation") != nil {
            AdBlockerGroup().activate()
            eeveeLog("[Shrubify] AdBlockerGroup activated")
        }

        // UIPasteboard.general is a private subclass whose setters bypass the base-class hooks.
        PasteboardConcreteSwizzler.install()

        // Full protection crashes some 9.1.x builds.
        if EeveeSpotify.hookTarget == .v91 {
            activateSessionLogoutProtection(minimal: true)
        } else {
            activateSessionLogoutProtection(minimal: false)
        }

        let spotifyBuild = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let iosVersion = UIDevice.current.systemVersion
        let deviceModel = UIDevice.current.model

        writeDebugLog("=== Shrubify \(EeveeSpotify.version) (build \(EeveeSpotify.buildNumber)) starting ===")
        writeDebugLog("[INIT] Spotify: \(EeveeSpotify.spotifyVersion) (build \(spotifyBuild))")
        writeDebugLog("[INIT] iOS: \(iosVersion), Device: \(deviceModel)")
        writeDebugLog("[INIT] Hook target: \(EeveeSpotify.hookTarget)")
        writeDebugLog("[INIT] Patch type: \(UserDefaults.patchType)")
        writeDebugLog("[INIT] Lyrics source: \(UserDefaults.lyricsSource)")
        writeDebugLog("[INIT] tweakInitTime: \(tweakInitTime)")

        activateCarPlayCrashFix()

        let hookTargets: [(String, String)] = [
            ("SPTAuthSessionImplementation", "SPTAuthSession"),
            ("_TtC24Connectivity_SessionImpl18SessionServiceImpl", "SessionServiceImpl"),
            ("SPTAuthLegacyLoginControllerImplementation", "LegacyLoginController"),
            ("_TtC24Connectivity_SessionImplP33_831B98CC28223E431E21CD27ADD20AF222OauthAccessTokenBridge", "OauthAccessTokenBridge"),
            ("ARTWebSocketTransport", "AblyWebSocket"),
            ("ARTSRWebSocket", "AblySRWebSocket"),
        ]
        var allFound = true
        for (className, label) in hookTargets {
            if NSClassFromString(className) != nil {
                writeDebugLog("[INIT] \(label) class found")
            } else {
                writeDebugLog("[INIT] MISSING class for \(label): \(className)")
                allFound = false
            }
        }
        if allFound {
            writeDebugLog("[INIT] All \(hookTargets.count) hook targets verified")
        }

        if EeveeSpotify.hookTarget == .v91 {

            if UserDefaults.patchType.isPatching || UserDefaults.patchType == .notSet {
                if coreTransport {
                    // The legacy bootstrap hook lives on SPTDataLoaderService,
                    // which no longer carries this build's traffic. The response
                    // transport patches bootstrap/customize itself, so activate
                    // the groups the bootstrap detection used to switch on.
                    activatePremiumPatchingGroup()
                    writeDebugLog("[INIT] Activated premium patching groups (core response transport)")
                } else {
                    PremiumBootstrapGroup().activate()
                    writeDebugLog("[INIT] Activated PremiumBootstrapGroup")
                }

                if let hub = NSClassFromString("HUBViewModelBuilderImplementation"),
                   class_getInstanceMethod(hub, Selector(("addJSONDictionary:"))) != nil {
                    PremiumUIHooksGroup().activate()
                } else {
                    writeDebugLog("[INIT] Skipped PremiumUIHooksGroup (missing HUBViewModelBuilderImplementation/addJSONDictionary:)")
                }

                activateV91ServerSidedReminderIfAvailable()
            }

            let lyricsEnabled = UserDefaults.shouldReplaceLyrics

            if lyricsEnabled {
                let npvOK: Bool = {
                    if let cls = NSClassFromString("NowPlaying_ScrollImpl.NPVScrollViewController") {
                        return class_getInstanceMethod(cls, #selector(UIViewController.viewWillAppear(_:))) != nil
                            && class_getInstanceMethod(cls, #selector(UIViewController.viewWillDisappear(_:))) != nil
                    }
                    return false
                }()

                BaseLyricsGroup().activate()
                if npvOK && !stabilityMode { ModernLyricsGroup().activate() }

            }

            if let cls = NSClassFromString("ProfileSettingsSection"),
               class_getInstanceMethod(cls, Selector(("numberOfRows"))) != nil,
               class_getInstanceMethod(cls, Selector(("didSelectRow:"))) != nil,
               class_getInstanceMethod(cls, Selector(("cellForRow:"))) != nil {

                UniversalSettingsIntegrationProfileGroup().activate()

                if NSClassFromString("SettingsViewController") != nil {
                    UniversalSettingsIntegrationSettingsVCGroup().activate()
                }
                // Removed in 9.1.36.
                if NSClassFromString("RootSettingsViewController") != nil {
                    UniversalSettingsIntegrationRootSettingsVCGroup().activate()
                }
                UniversalSettingsIntegrationNavGroup().activate()

            } else {
                writeDebugLog("[INIT] Skipped settings integration (ProfileSettingsSection API mismatch)")
            }

            // 9.1.44+: SettingsListViewController replaced ProfileSettingsSection.
            if NSClassFromString("_TtC21Settings_PlatformImpl26SettingsListViewController") != nil {
                UniversalSettingsIntegrationListVCGroup().activate()
                writeDebugLog("[INIT] Activated SettingsListViewController hook (9.1.44 path)")
            } else {
                writeDebugLog("[INIT] Settings_PlatformImpl.SettingsListViewController missing")
            }
            eeveeLog("[Shrubify] Initialization complete for 9.1.x")
            if !stabilityMode {
                TrueShuffleHook.install()
                activateEeveeProbes()
                activateSponsorBlock()
                activateShrubifyPlaybackSupport()
            }
            return
        }

        if UserDefaults.experimentsOptions.showInstagramDestination {
            InstgramDestinationGroup().activate()
        }

        if UserDefaults.darkPopUps {
            DarkPopUps().activate()
        }

        if UserDefaults.patchType.isPatching {
            activatePremiumPatchingGroup()
        }

        if UserDefaults.shouldReplaceLyrics {
            BaseLyricsGroup().activate()


            if EeveeSpotify.hookTarget == .latest && !stabilityMode {
                ModernLyricsGroup().activate()
            }
            else if !stabilityMode {
                LegacyLyricsGroup().activate()
            }
        }

        UniversalSettingsIntegrationProfileGroup().activate()
        UniversalSettingsIntegrationSettingsVCGroup().activate()
        if NSClassFromString("RootSettingsViewController") != nil {
            UniversalSettingsIntegrationRootSettingsVCGroup().activate()
        }
        if NSClassFromString("_TtC21Settings_PlatformImpl26SettingsListViewController") != nil {
            UniversalSettingsIntegrationListVCGroup().activate()
        }
        UniversalSettingsIntegrationNavGroup().activate()
        SettingsIntegrationGroup().activate()

        activateEeveeProbes()
        activateSponsorBlock()
        activateShrubifyPlaybackSupport()
    }
}
