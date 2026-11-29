import Foundation

/// Sends queued incidents in batches of up to 20, oldest first.
final class Uploader {
    typealias Send = (URLRequest) throws -> Int

    private static let batchSize = 20
    private static let rejected: Set<Int> = [400, 401, 413, 422]

    private let store: IncidentStore
    private let endpoint: URL
    private let appToken: String
    private let execute: (@escaping () -> Void) -> Void
    private let send: Send
    private let log: (String) -> Void

    init(store: IncidentStore, endpoint: URL, appToken: String,
         execute: @escaping (@escaping () -> Void) -> Void,
         send: @escaping Send = Uploader.urlSessionSend,
         log: @escaping (String) -> Void = { _ in }) {
        self.store = store
        self.endpoint = endpoint
        self.appToken = appToken
        self.execute = execute
        self.send = send
        self.log = log
    }

    /// Schedules one drain through `execute`.
    func drain() {
        execute { [self] in drainNow() }
    }

    private func drainNow() {
        let all = store.readAll()
        for start in stride(from: 0, to: all.count, by: Self.batchSize) {
            let batch = Array(all[start..<min(start + Self.batchSize, all.count)])
            do {
                let code = try send(request(for: batch.map { $0.1 }))
                if (200..<300).contains(code) {
                    store.delete(batch.map { $0.0 })
                } else if Self.rejected.contains(code) {
                    log("incident upload rejected: HTTP \(code)")
                    store.delete(batch.map { $0.0 })
                } else {
                    return
                }
            } catch {
                // Type name only: a URLError description can carry the endpoint host.
                log("incident upload failed: \(type(of: error))")
                return
            }
        }
    }

    private func request(for incidents: [[String: Any]]) throws -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(appToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: incidents)
        return request
    }

    /// Blocks on a semaphore, so it must only run on the upload queue.
    static func urlSessionSend(_ request: URLRequest) throws -> Int {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let done = DispatchSemaphore(value: 0)
        var outcome: Result<Int, Error> = .failure(URLError(.unknown))
        session.dataTask(with: request) { _, response, error in
            if let http = response as? HTTPURLResponse {
                outcome = .success(http.statusCode)
            } else if let error {
                outcome = .failure(error)
            }
            done.signal()
        }.resume()
        done.wait()
        return try outcome.get()
    }

    /// A followed redirect would replay the bearer token to wherever the 3xx points.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
