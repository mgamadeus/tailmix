#if canImport(AppKit)
import Foundation
import TailmixKit

/// Asks whether this Mac reaches the internet: a name lookup and a request,
/// the way a browser would. Used before and after tailmix is turned on.
enum Connectivity {
    /// Apple's own pages for this question. Either answering counts.
    static let targets = ["captive.apple.com", "www.apple.com"]
    private static let urls = [
        URL(string: "https://captive.apple.com/hotspot-detect.html")!,
        URL(string: "https://www.apple.com/library/test/success.html")!,
    ]

    /// Answers on the main thread, within about four seconds.
    static func probe(_ completion: @escaping @MainActor (Bool) -> Void) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 4
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: configuration)
        let state = ProbeState(remaining: urls.count)
        for url in urls {
            var request = URLRequest(url: url)
            request.httpMethod = "HEAD"
            session.dataTask(with: request) { _, response, _ in
                let answered = (response as? HTTPURLResponse) != nil
                if let result = state.record(answered) {
                    session.invalidateAndCancel()
                    DispatchQueue.main.async { MainActor.assumeIsolated { completion(result) } }
                }
            }.resume()
        }
    }

    /// Collects the answers: true with the first one that came, false when
    /// none did. Gives its result once.
    private final class ProbeState: @unchecked Sendable {
        private let lock = NSLock()
        private var remaining: Int
        private var done = false

        init(remaining: Int) { self.remaining = remaining }

        func record(_ answered: Bool) -> Bool? {
            lock.lock()
            defer { lock.unlock() }
            remaining -= 1
            guard !done, answered || remaining == 0 else { return nil }
            done = true
            return answered
        }
    }
}

/// Asks a login server for its key before a connection is created for it.
enum LoginServerProbe {
    /// Answers on the main thread with nil, or with what is wrong in words.
    static func check(_ loginServer: String?, completion: @escaping @MainActor (String?) -> Void) {
        func finish(_ failure: String?) {
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(failure) } }
        }
        // Tailscale's own server needs no check, and macOS lets an app ask
        // only https servers.
        guard let loginServer, let url = LoginServerCheck.keyURL(loginServer), url.scheme?.lowercased() == "https" else {
            finish(nil)
            return
        }
        let host = ConnectionIdentity.serverName(loginServer)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 8
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        session.dataTask(with: url) { data, response, _ in
            session.finishTasksAndInvalidate()
            guard let http = response as? HTTPURLResponse else {
                finish("No answer from \(host). Check the address and your network connection.")
                return
            }
            if LoginServerCheck.isLoginServer(status: http.statusCode, body: data ?? Data()) {
                finish(nil)
            } else {
                finish("\(host) answers, but not as a login server. Check the address.")
            }
        }.resume()
    }
}
#endif
