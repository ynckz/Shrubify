import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
func check(_ value: @autoclosure () -> Bool, _ name: String) {
    guard value() else { fatalError("FAILED: " + name) }
}
// Active release regressions: task buffering, account policy and Replay boundaries.
check(ServerSidedFeaturePolicy.shouldOverwriteResolvedConfiguration(requested: true), "opted-in overwrite restores Premium configuration flags")
check(!ServerSidedFeaturePolicy.shouldOverwriteResolvedConfiguration(requested: false), "overwrite stays opt-in")
check(ConfigCacheToken.fingerprint("bearer-one") == ConfigCacheToken.fingerprint("bearer-one"), "cache token fingerprint is stable")
check(ConfigCacheToken.fingerprint("bearer-one") != ConfigCacheToken.fingerprint("bearer-two"), "cache token fingerprint differs per token")
check(ConfigCacheToken.fingerprint(nil) == nil, "missing token has no fingerprint")
for route in ["https://spclient.wg.spotify.com/esperanto/metadata/get", "https://spclient.wg.spotify.com/esperanto/load"] {
    check(!URL(string: route)!.isAdRelated, "ordinary Esperanto request permitted")
}
check(URL(string: "https://spclient.wg.spotify.com/esperanto/ads/slot")!.isAdRelated, "known ad route still classified")
let sessionA = URLSession(configuration: .ephemeral)
let sessionB = URLSession(configuration: .ephemeral)
let taskA = sessionA.dataTask(with: URL(string: "https://example.com/a")!)
let taskB = sessionB.dataTask(with: URL(string: "https://example.com/b")!)
check(taskA.taskIdentifier == taskB.taskIdentifier, "fixture has colliding session-local IDs")
let buffers = URLSessionHelper.shared
buffers.setReplay(Data([1]), for: taskA)
buffers.setReplay(Data([2]), for: taskB)
check(buffers.obtainReplay(for: taskB) == Data([2]), "replay isolated across sessions")
check(buffers.obtainReplay(for: taskA) == Data([1]), "other session cannot consume replay")
buffers.setOrAppend(Data([1]), for: taskA); buffers.setOrAppend(Data([2]), for: taskA)
check(buffers.obtainData(for: taskA) == Data([1, 2]), "body assembled in order")
check(buffers.obtainData(for: taskA) == nil, "terminal read releases body")
buffers.setOrAppend(Data([3]), for: taskA); buffers.setReplay(Data([4]), for: taskA)
buffers.discardData(for: taskA)
check(buffers.obtainData(for: taskA) == nil && buffers.obtainReplay(for: taskA) == nil, "discard removes all request state")
sessionA.invalidateAndCancel(); sessionB.invalidateAndCancel()
check(ReplayPlaybackBoundary.didRepeat(previous: 235, current: 5, duration: 240, elapsed: 10, rate: 1), "natural Repeat One wrap counted")
check(!ReplayPlaybackBoundary.didRepeat(previous: 100, current: 5, duration: 240, elapsed: 10, rate: 1), "ordinary backward seek does not count as repeat")
check(!ReplayPlaybackBoundary.didRepeat(previous: 235, current: 5, duration: 240, elapsed: 90, rate: 1), "background gap not backfilled as a repeat")
print("V4 release reliability regression checks passed")

for version in ["v1", "v2", "v3"] {
    check(URL(string: "https://spclient.wg.spotify.com/plan/\(version)/GetPremiumPlanRow")!.isPremiumPlanRow,
          "Shrubify plan branding follows endpoint version changes")
}
check(!URL(string: "https://spclient.wg.spotify.com/plan/v2/GetOtherPlan")!.isPremiumPlanRow, "Unrelated plan requests remain untouched")
for path in ["/ads/slot", "/ad-logic/slot", "/dac/view/v1/home", "/esperanto/com.spotify.ads.v1.AdService/load"] {
    check(URL(string: "https://spclient.wg.spotify.com" + path)!.isAdRelated, "Known audio/display ad route blocked")
}
for path in ["/metadata/4/track/abc", "/color-lyrics/v2/track/abc", "/esperanto/metadata/get"] {
    check(!URL(string: "https://spclient.wg.spotify.com" + path)!.isAdRelated, "Playback and lyrics routes stay usable")
}
