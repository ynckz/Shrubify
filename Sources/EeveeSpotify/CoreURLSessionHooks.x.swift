import Foundation
import Orion

// Spotify 9.2 moved the app's RPC data delegate from SPTDataLoaderService to
// SPTCoreURLSessionDataDelegate. Every premium body (bootstrap, customize,
// browsita/casita home feeds) arrives there, so the 9.1 hooks never saw them:
// the account stayed on the Free plan and home-feed ads were not stripped.
// This hook mirrors the SPTDataLoaderService transport on the class that
// actually carries the traffic on 9.2 and later.
//
// The response parameter is URLResponse, not HTTPURLResponse: that is how this
// class declares the delegate method (the ad blocker hook on the same class
// uses it too). SpotifySessionTransport narrows it back to HTTPURLResponse.
class CoreURLSessionTransportHook: ClassHook<NSObject> {
    // Conformance to SpotifySessionDelegate is deliberately omitted: that
    // protocol spells the response as HTTPURLResponse, while this class
    // declares URLResponse, and the two cannot be the same hook method.
    typealias Group = CoreResponseTransportGroup
    static let targetName = "SPTCoreURLSessionDataDelegate"

    func URLSession(_ session: URLSession, task: URLSessionDataTask, didCompleteWithError error: Error?) {
        SpotifySessionTransport.logRoute("core", task: task)
        SpotifySessionTransport.complete(session, task: task, error: error, owner: "core", deliver: { [self] data in
            orig.URLSession(session, dataTask: task, didReceiveData: data)
        }, finish: { [self] error in
            orig.URLSession(session, task: task, didCompleteWithError: error)
        })
    }

    func URLSession(_ session: URLSession, dataTask task: URLSessionDataTask,
                    didReceiveResponse response: URLResponse,
                    completionHandler handler: @escaping (URLSession.ResponseDisposition) -> Void) {
        SpotifySessionTransport.logRoute("core", task: task)
        guard let http = response as? HTTPURLResponse else {
            orig.URLSession(session, dataTask: task, didReceiveResponse: response, completionHandler: handler)
            return
        }
        orig.URLSession(session, dataTask: task,
                        didReceiveResponse: SpotifySessionTransport.response(http, for: task, owner: "core"),
                        completionHandler: handler)
    }

    func URLSession(_ session: URLSession, dataTask task: URLSessionDataTask, didReceiveData data: Data) {
        if SpotifySessionTransport.forwards(data, for: task, owner: "core") {
            orig.URLSession(session, dataTask: task, didReceiveData: data)
        }
    }
}
