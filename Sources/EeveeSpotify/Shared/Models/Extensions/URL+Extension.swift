import Foundation

extension URL {
    var isLyrics: Bool {
        self.path.contains("color-lyrics/v2")
    }
    
    var isPlanOverview: Bool {
        self.path.contains("GetPlanOverview")
    }
    
    var isShuffle: Bool {
        self.path.contains("shuffle")
    }
    
    var isPremiumPlanRow: Bool {
        self.lastPathComponent.hasPrefix("GetPremiumPlanRow")
    }
    
    var isPremiumBadge: Bool {
        self.path.contains("GetYourPremiumBadge")
    }

    var isOpenSpotifySafariExtension: Bool {
        self.host == "eevee"
    }
    
    var isCustomize: Bool {
        self.path.contains("v1/customize")
    }
    
    var isBootstrap: Bool {
        self.path.contains("v1/bootstrap")
    }

    // Spotify 9.2 feeds product state (the Premium entitlement) through the
    // account attributes endpoint instead of the bootstrap/customize bodies.
    var isNebulaAttributes: Bool {
        self.path.contains("nebula/v1/configuration/attributes")
    }

    // Spotify 9.2's signed-in remote configuration (feature flags). The
    // request hook keeps it from answering 304 with no body.
    var isRemoteConfiguration: Bool {
        self.path.contains("remote-config-resolver/v3/configuration")
    }

    // Blocked endpoint matchers (session protection)

    var isDeleteToken: Bool {
        self.path.contains("DeleteToken")
    }

    var isAccountValidate: Bool {
        self.path.contains("signup/public")
    }

    var isOndemandSelector: Bool {
        self.path.contains("select-ondemand-set")
    }

    var isTrialsFacade: Bool {
        self.path.contains("trials-facade/start-trial")
    }

    var isPremiumMarketing: Bool {
        self.path.contains("premium-marketing/upsellOffer")
    }

    // ClientMessagingPlatform marketing messages (win-back fullscreens, Home
    // Premium banners). 9.1.84 renamed the RPC set from FetchMessageList to
    // FetchMessage / FetchMessageForPreview on
    // com.spotify.pendragon.v1.ClientMessageService; "FetchMessage" is a
    // substring of all three, so one match covers every known variant.
    var isPendragonFetchMessageList: Bool {
        self.path.contains("pendragon") && self.path.contains("FetchMessage")
    }

    var isPushkaTokens: Bool {
        self.path.contains("pushka-tokens")
    }
    
    // The playback delegate also carries media, authentication and Connect traffic.
    var isCoreAdRequest: Bool {
        guard let host = host?.lowercased() else { return false }
        if ["ad.spotify.com", "ads.spotify.com", "aet.spotify.com"].contains(host) { return true }
        guard host == "spclient.wg.spotify.com" || host.hasSuffix("-spclient.spotify.com") else { return false }
        let segments = path.lowercased().split(separator: "/")
        return segments.contains { ["ads", "ad-logic", "adlogic", "ad-inventory", "audio-ad", "video-ad"].contains($0) }
    }

    var isAdRelated: Bool {
        let path = self.path.lowercased()
        let host = (self.host ?? "").lowercased()
        
        // Block the "Ad on App Open" home-screen banner (Pepsi, etc.)
        if path.contains("/ad-on-app-open") || path.contains("/ads/ad-on-app-open") {
            return true
        }
        
        // Block all other spclient /ads/* endpoints
        if path.contains("/ads/") {
            return true
        }
        
        // Block ad-logic (Marquee, in-stream ads)
        if path.contains("/ad-logic/") || path.contains("/adlogic/") {
            return true
        }

        // Ad-break bookkeeping and ad-state RPCs. These decide whether an
        // in-stream audio ad is eligible, so a free-tier account can still get
        // an ad even when the creative endpoints are blocked.
        if path.contains("adbreak") || path.contains("ad-break")
            || path.contains("adslot") || path.contains("ad-slot")
            || path.contains("updateadstate")
            || path.contains("setalwayseligibleforadbreak") {
            return true
        }

        // Match explicit creative path segments, including terminal and plural forms.
        if host == "spotify.com" || host.hasSuffix(".spotify.com") || host.hasSuffix(".scdn.co") {
            let creativeSegments: Set<String> = ["audio-ad", "audio-ads", "video-ad", "video-ads", "audio_ad", "video_ad"]
            if path.split(separator: "/").contains(where: { creativeSegments.contains(String($0)) }) { return true }
        }

        // Ad creative media and its player plumbing.
        if path.contains("audio-ad/") || path.contains("video-ad/")
            || path.contains("in-stream-ad") || path.contains("in-streamad")
            || path.contains("ad-player/") || path.contains("adplayer/") {
            return true
        }
        
        // Block DAC (Display Ad Container) — delivers search-page and home-page display ads
        // (Cartier on Search, Ross on Home as shown in the screenshots)
        if path.contains("/dac/view/v1/") {
            return true
        }
        
        // Block Esperanto ad slot service (in-stream and overlay ads)
        if path.contains("/esperanto/") && self.path.lowercased().split(separator: "/").contains(where: { segment in
            let name = String(segment)
            return ["ads", "ad", "ad-slot", "ad-slots", "adslotservice", "adservice"].contains(name)
                || name.hasSuffix(".adslotservice") || name.hasSuffix(".adservice")
                || name.contains("adbreak") || name.contains("adslot")
        }) {
            return true
        }
        
        // Block other known ad paths
        if path.contains("/ad-slot/") ||
           path.contains("/ad-inventory/") ||
           path.contains("/ad-on-app-open") ||
           path.contains("/sponsored/") ||
           path.contains("/promoted/") ||
           path.contains("/upsell/") ||
           path.contains("/premium-upsell") ||
           path.contains("/upsell-banner") ||
           path.contains("/upsell-card") ||
           path.contains("/referrals/upsell") ||
           path.contains("/campaign/") ||
           path.contains("/billboard/") ||
           path.contains("/banner/") ||
           path.contains("/interstitial/") ||
           path.contains("/overlay/") ||
           path.contains("/popup/") ||
           path.contains("/pop-up/") ||
           path.contains("/search-ad/") ||
           path.contains("/home-ad/") ||
           path.contains("/marquee/") ||
           path.contains("/leavebehind") ||
           path.contains("/leave-behind") ||
           path.contains("/display-ad/") ||
           path.contains("/fullbleed/") ||
           path.contains("/leaderboard/") ||
           path.contains("/ad-card/") ||
           path.contains("/sponsored-content/") ||
           path.contains("/sponsored-ad/") ||
           path.contains("/native-ad/") ||
           path.contains("/sponsored-shelf/") ||
           path.contains("/sponsored-row/") ||
           path.contains("/ad-shelf/") ||
           path.contains("/ad-row/") ||
           path.contains("/sponsored-item/") ||
           path.contains("/ad-item/") ||
           path.contains("/merchandising/") ||
           path.contains("/upgrade-component/") ||
           path.contains("/marketing/") ||
           path.contains("/home-ads/") ||
           path.contains("/search-ads/") {
            return true
        }
        
        // Block known ad hostnames
        if host.contains("doubleclick") ||
           host.contains("googlesyndication") ||
           host == "ad.spotify.com" ||
           host == "ads.spotify.com" ||
           host == "aet.spotify.com" ||
           host.hasPrefix("aet.") {
            return true
        }
        
        return false
    }

    // Additional session protection endpoints
    var isSessionInvalidation: Bool {
        self.path.contains("logout") || self.path.contains("sign-out") ||
        self.path.contains("session/purge") || self.path.contains("token/revoke") ||
        self.path.contains("auth/expire") ||
        (self.path.contains("melody") && self.path.contains("check")) ||
        self.path.contains("product-state") ||
        (self.path.contains("license") && self.path.contains("check"))
    }
}
