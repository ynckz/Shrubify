import Foundation

// Shared by SPTDataLoaderServiceHook and HttpClientURLSessionHook. Lyrics is
// kept in each caller because its async fetch doesn't fit a sync transform.
enum SpotifyResponsePatcher {

    private static let lock = NSLock()
    private static var customize: Data?
    private static var customizeEnvironment: String?

    // Keep this in sync with the ShrubifyConfigurationSchema migration in
    // Tweak.x.swift. Bumping it discards cached bodies from older patch logic.
    private static let cacheEnvironmentVersion = 5

    /// Patched customize must survive a warm relaunch: Spotify revalidates it
    /// with ETag and answers 304 with no body, so without the persisted copy its
    /// unpatched disk cache (ads + free-tier flags) wins.
    ///
    /// Do not bind this to the bearer token. Spotify rotates access tokens
    /// between launches, so every rotation invalidated the cached body and made
    /// the 304 replay fall back to the unpatched Free-tier configuration. Bind
    /// it to the Spotify build and cache schema instead; sign-in/account changes
    /// force a fresh customize response that replaces the persisted copy.
    private static var currentEnvironment: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(cacheEnvironmentVersion)|\(version)|\(build)"
    }

    static var cachedCustomizeData: Data? {
        get {
            let environment = currentEnvironment
            lock.lock(); defer { lock.unlock() }
            if let customize, customizeEnvironment == environment {
                return customize
            }
            guard let persisted = UserDefaults.cachedCustomizeData,
                  UserDefaults.cachedCustomizeEnvironment == environment else {
                return nil
            }
            customize = persisted
            customizeEnvironment = environment
            return persisted
        }
        set {
            let environment = currentEnvironment
            lock.lock(); defer { lock.unlock() }
            customize = newValue
            customizeEnvironment = newValue == nil ? nil : environment
            UserDefaults.cachedCustomizeData = newValue
            UserDefaults.cachedCustomizeEnvironment = newValue == nil ? nil : environment
        }
    }

    static func invalidateCache() {
        cachedCustomizeData = nil
    }

    static func shouldBlock(_ url: URL) -> Bool {
        let elapsed = Date().timeIntervalSince(tweakInitTime)
        let path = url.path.lowercased()

        if url.isDeleteToken || url.isSessionInvalidation
            || path.contains("session/purge") || path.contains("token/revoke")
            || url.isAdRelated {
            return true
        }
        if path.contains("/dac/view/v1/") { return true }
        // Required signup, access-point lookup and configuration requests must
        // keep working regardless of how long the user has had the app open.
        if elapsed > 30 {
            // Opt-in 3.0.6 parity: when the bundled Premium configuration is
            // enabled, keep answering account validation with the synthetic OK
            // so the backend cannot downgrade the spoofed entitlement. Left
            // alone by default to preserve 4.x reconnect behaviour.
            let fullPremium = UserDefaults.overwriteConfiguration
            return url.isOndemandSelector || url.isTrialsFacade || url.isPremiumMarketing
                || url.isPendragonFetchMessageList
                || (fullPremium && url.isAccountValidate)
        }
        return false
    }

    // Customize policy shared by shouldBlock/shouldModify. We do NOT blanket-block
    // customize: when the cache is cold there is nothing to replay, and serving an
    // empty body re-enables free-tier flags (crash/ad recurrence). Instead we let
    // the request through to a real 200 (patched on arrival), or synthesize a 200
    // from cache for 304s — see the URLSession hooks.
    static func shouldHandleCustomize(_ url: URL) -> Bool {
        url.isCustomize && UserDefaults.patchType.isPatching
    }

    static func shouldModify(_ url: URL) -> Bool {
        // Patching groups are activated up front on 9.2 (the bootstrap delegate
        // never fires there), so the user setting is the authoritative signal.
        let premiumEnabled = UserDefaults.patchType.isPatching
            || BasePremiumPatchingGroup.isActive
            || PremiumBootstrapGroup.isActive
        // First launch with no stored choice: buffer the bootstrap so the
        // account type can be read and patching enabled or disabled.
        let bootstrapProbe = url.isBootstrap && UserDefaults.patchType == .notSet
        let shouldReplaceLyrics = BaseLyricsGroup.isActive
        let isDAC = url.path.lowercased().contains("/dac/view/v1/")

        return (url.isLyrics && (NgzhwmSettingsViewModel.isLyricsFeatureDisabled
                || (shouldReplaceLyrics && UserDefaults.shouldReplaceLyrics)))
            // Local plan branding is independent of account entitlement patching.
            || url.isPremiumPlanRow || url.isPremiumBadge || url.isPlanOverview
            || bootstrapProbe
            || (premiumEnabled && (
                url.isBootstrap || url.isCustomize ||
                url.isNebulaAttributes || url.isRemoteConfiguration ||
                url.isPremiumPlanRow || url.isPremiumBadge || url.isPlanOverview ||
                isDAC
            ))
            || BrowsitaSectionStripper.shouldHandle(url)
    }

    static func blockedResponseData(for url: URL) -> Data {
        if url.isAccountValidate {
            return #"{"status":1,"country":"US","is_country_launched":true}"#.data(using: .utf8)!
        }
        if url.isTrialsFacade {
            return #"{"result":"NOT_ELIGIBLE"}"#.data(using: .utf8)!
        }
        if url.isPremiumMarketing {
            return #"{}"#.data(using: .utf8)!
        }
        if url.isSessionInvalidation
            || url.path.contains("session/purge")
            || url.path.contains("token/revoke")
            || url.path.contains("signup/public")
            || url.path.contains("apresolve") {
            // Logout daemons parse the body; synthetic OK keeps them off the
            // actual logout codepath.
            return #"{"status":"OK"}"#.data(using: .utf8)!
        }
        if url.path.contains("pses/screenconfig") {
            return #"{}"#.data(using: .utf8)!
        }
        if shouldHandleCustomize(url), let cached = cachedCustomizeData {
            return cached
        }
        return Data()
    }

    enum PatchTag: String {
        case bootstrap   = "bootstrap"
        case customize   = "customize"
        case planRow     = "PremiumPlanRow"
        case planBadge   = "YourPremiumBadge"
        case planOverview = "PlanOverview"
        case dacEmpty    = "dac"
        case casitaStrip = "casitaStrip"
        case nebulaAttributes = "nebulaAttributes"
        case remoteConfiguration = "remoteConfiguration"
    }

    struct PatchResult {
        let data: Data
        let tag: PatchTag
    }

    static func patch(url: URL, buffer: Data) throws -> PatchResult? {
        // 9.2 feeds product state through account attributes instead of the
        // bootstrap/customize bodies. The request hook in NebulaAttributes
        // drops the cache validators so a real 200 body arrives here.
        if url.isNebulaAttributes {
            guard let rewritten = rewriteAccountAttributesData(buffer) else { return nil }
            return PatchResult(data: rewritten, tag: .nebulaAttributes)
        }
        // 9.2's remote configuration, which the bootstrap/customize rewrites no
        // longer reach; it carries the ad/upsell/crossfade assignments.
        if url.isRemoteConfiguration {
            guard let rewritten = rewriteRemoteConfigurationData(buffer) else { return nil }
            return PatchResult(data: rewritten, tag: .remoteConfiguration)
        }
        if url.isPremiumPlanRow {
            return PatchResult(
                data: try getPremiumPlanRowData(
                    originalPremiumPlanRow: try PremiumPlanRow(serializedBytes: buffer)
                ),
                tag: .planRow
            )
        }
        if url.isPremiumBadge {
            return PatchResult(data: try getPremiumPlanBadge(), tag: .planBadge)
        }
        if url.isBootstrap {
            var msg = try BootstrapMessage(serializedBytes: buffer)
            // On 9.2 the legacy bootstrap delegate never fires, so the
            // first-run "is this account already Premium?" decision happens
            // here instead of in SpotifySessionDelegateBootstrapHook.
            if UserDefaults.patchType == .notSet {
                if msg.attributes["type"]?.stringValue == "premium" {
                    UserDefaults.patchType = .disabled
                    showHavePremiumPopUp()
                } else {
                    UserDefaults.patchType = .requests
                    DispatchQueue.main.async { activatePremiumPatchingGroup() }
                }
            }
            UserDefaults.hasPatchedBootstrap = true
            if UserDefaults.patchType == .requests {
                writeDebugLog("[BOOTSTRAP] Patching bootstrap UCS response (transport)")
                modifyRemoteConfiguration(&msg.ucsResponse)
            }
            return PatchResult(data: try msg.serializedBytes(), tag: .bootstrap)
        }
        if url.isCustomize {
            var msg = try CustomizeMessage(serializedBytes: buffer)
            modifyRemoteConfiguration(&msg.response)
            let data = try msg.serializedData()
            cachedCustomizeData = data
            writeDebugLog("[CUSTOMIZE] patched customize response (\(data.count) bytes)")
            return PatchResult(data: data, tag: .customize)
        }
        if url.isPlanOverview {
            return PatchResult(data: try getPlanOverviewData(original: SpotifyPlan(serializedBytes: buffer)), tag: .planOverview)
        }
        if url.path.lowercased().contains("/dac/view/v1/") {
            // Empty body = "no ad to render" to the DAC consumer.
            return PatchResult(data: Data(), tag: .dacEmpty)
        }
        if BrowsitaSectionStripper.shouldHandle(url) {
            if let stripped = BrowsitaSectionStripper.strip(buffer, url: url) {
                return PatchResult(data: stripped, tag: .casitaStrip)
            }
            // Ad survived in a feed we parse but found no marker in — visible
            // only via this log. Testers hitting ads can now hand us the exact
            // feed + payload size to dig new markers out of.
            writeDebugLog("[STRIP] no-match \(url.path) size=\(buffer.count)")
            return nil
        }
        return nil
    }
}
