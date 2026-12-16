import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The two Spotify transports expose the same contract. Only their Orion
/// trampolines differ; buffering, recovery, queue and callback order do not.
enum SpotifySessionTransport {
    // One task belongs to exactly one transport hook. 9.2 exposes two delegate
    // classes whose method chains can overlap; without an owner a body would be
    // buffered and delivered twice. The owner is the hook that touched the task
    // first, and only that hook may buffer or replay it.
    private static let claimLock = NSLock()
    private static var taskOwners: [ObjectIdentifier: String] = [:]

    private static func owns(_ owner: String, _ task: URLSessionDataTask) -> Bool {
        let key = ObjectIdentifier(task)
        claimLock.lock(); defer { claimLock.unlock() }
        if let existing = taskOwners[key] { return existing == owner }
        taskOwners[key] = owner
        return true
    }

    private static func release(_ owner: String, _ task: URLSessionDataTask) {
        let key = ObjectIdentifier(task)
        claimLock.lock(); defer { claimLock.unlock() }
        if taskOwners[key] == owner { taskOwners.removeValue(forKey: key) }
    }

    /// Route breadcrumb for the premium bodies only, so a log tells us which
    /// delegate class actually carries bootstrap/customize on this build.
    static func logRoute(_ label: String, task: URLSessionDataTask) {
        guard let url = task.currentRequest?.url,
              url.isBootstrap || url.isCustomize
                || url.isNebulaAttributes || url.isRemoteConfiguration else { return }
        writeDebugLog("[TRANSPORT] \(label) → \(url.path)")
    }

    static func complete(_ session: URLSession, task: URLSessionDataTask, error: Error?,
                         owner: String = "default",
                         deliver: @escaping (Data) -> Void, finish: @escaping (Error?) -> Void) {
        guard owns(owner, task) else {
            finish(error)
            return
        }
        defer { release(owner, task) }
        captureAccessToken(from: task.currentRequest)
        let buffer = URLSessionHelper.shared.obtainData(for: task)
        let replay = URLSessionHelper.shared.obtainReplay(for: task)
        guard let url = task.currentRequest?.url else {
            finish(error)
            return
        }
        if CasitaResponseProbe.shouldProbe(url) { CasitaResponseProbe.flush(task, url: url) }
        guard error == nil else {
            finish(error)
            return
        }
        if let replay {
            deliver(replay)
            finish(nil)
            return
        }
        if SpotifyResponsePatcher.shouldBlock(url) {
            deliver(SpotifyResponsePatcher.blockedResponseData(for: url))
            finish(nil)
            return
        }
        guard let buffer else {
            if url.isNebulaAttributes || url.isRemoteConfiguration {
                writeDebugLog("[Nebula] No body for \(url.path) (status 304 or empty)")
            }
            finish(nil)
            return
        }
        if url.isLyrics {
            LyricsURLCachePurge.remember(session: session, url: url)
            let original = try? Lyrics(serializedBytes: buffer)
            loadLyricsDataAsync(url.path, originalLyrics: original) { data in
                // The modern lyrics consumer is main-actor isolated.
                DispatchQueue.main.async {
                    deliver(data ?? original.flatMap { try? $0.serializedData() } ?? emptyLyricsData() ?? Data())
                    finish(nil)
                }
            }
            return
        }
        // Never turn an unsuccessful patch into a missing body/completion.
        let patched = try? SpotifyResponsePatcher.patch(url: url, buffer: buffer)
        deliver(patched?.data ?? buffer)
        finish(nil)
    }

    static func response(_ response: HTTPURLResponse, for task: URLSessionDataTask,
                         owner: String = "default") -> HTTPURLResponse {
        guard owns(owner, task) else { return response }
        captureAccessToken(from: task.currentRequest)
        guard let url = task.currentRequest?.url else {
            return response
        }
        if url.isNebulaAttributes || url.isRemoteConfiguration {
            writeDebugLog("[Nebula] \(url.path) -> \(response.statusCode)")
        }
        if response.statusCode == 304,
           SpotifyResponsePatcher.shouldHandleCustomize(url),
           let cached = SpotifyResponsePatcher.cachedCustomizeData,
           let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "2.0", headerFields: [:]) {
            URLSessionHelper.shared.setReplay(cached, for: task)
            return ok
        }
        if url.isLyrics, UserDefaults.shouldHandleLyricsTraffic {
            // A missing native lyric may still have a valid custom/fallback result.
            // Buffer a zero-byte native response too. Do not synthesize completion here.
            URLSessionHelper.shared.setOrAppend(Data(), for: task)
            if response.statusCode != 200,
               let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "2.0", headerFields: [:]) {
                return ok
            }
        }
        return response
    }

    /// True means forward this chunk unchanged; otherwise it is buffered or consumed.
    static func forwards(_ data: Data, for task: URLSessionDataTask,
                         owner: String = "default") -> Bool {
        // A second delegate hook in the same chain must not re-buffer.
        guard owns(owner, task) else { return true }
        guard let url = task.currentRequest?.url else { return true }
        if SpotifyResponsePatcher.shouldBlock(url) { return false }
        if CasitaResponseProbe.shouldProbe(url) { CasitaResponseProbe.append(data, for: task) }
        if SpotifyResponsePatcher.shouldModify(url) {
            URLSessionHelper.shared.setOrAppend(data, for: task)
            return false
        }
        return true
    }
}
