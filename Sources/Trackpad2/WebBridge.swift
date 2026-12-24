import Foundation
import Network

/// Lets the demo on the Trackpad2 website click the real trackpad.
///
/// It listens on 127.0.0.1 only and answers only pages from the website, and all it can do is play
/// one haptic or pause the trigger key for a moment (so holding the key on the demo page works the
/// demo instead of opening the pad). It never reads anything or runs any action.
final class WebBridge {
    static let port: UInt16 = 47_821
    /// The website, and a local preview of docs/ (scripts/docs-media.sh serves it on 8765).
    static let allowedOrigins: Set<String> = ["https://ankitsny.github.io", "http://127.0.0.1:8765", "http://localhost:8765"]
    /// How long one heartbeat from the demo keeps the trigger paused.
    static let pauseWindow: TimeInterval = 2.5

    enum Haptic: String { case detent, fire }

    struct Request: Equatable {
        let method: String
        let path: String
        let query: [String: String]
        let origin: String?

        /// Parses the request line and headers; nil until the header block is complete or if malformed.
        init?(_ data: Data) {
            guard let text = String(data: data, encoding: .utf8), let end = text.range(of: "\r\n\r\n") else { return nil }
            let lines = text[..<end.lowerBound].components(separatedBy: "\r\n")
            let parts = lines[0].split(separator: " ")
            guard parts.count == 3 else { return nil }
            method = String(parts[0])
            let target = URLComponents(string: String(parts[1]))
            path = target?.path ?? ""
            query = Dictionary((target?.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
            origin = lines.dropFirst().first { $0.lowercased().hasPrefix("origin:") }
                .map { $0.dropFirst("origin:".count).trimmingCharacters(in: .whitespaces) }
        }
    }

    struct Response: Equatable {
        let status: Int
        var headers: [(String, String)] = []
        var body = ""

        static func == (a: Response, b: Response) -> Bool {
            a.status == b.status && a.body == b.body && a.headers.map { "\($0.0): \($0.1)" } == b.headers.map { "\($0.0): \($0.1)" }
        }

        var data: Data {
            let reason = [200: "OK", 204: "No Content", 400: "Bad Request", 403: "Forbidden", 404: "Not Found"][status] ?? "Error"
            var head = "HTTP/1.1 \(status) \(reason)\r\nConnection: close\r\nContent-Length: \(body.utf8.count)\r\n"
            if !body.isEmpty { head += "Content-Type: application/json\r\n" }
            for (k, v) in headers { head += "\(k): \(v)\r\n" }
            return Data((head + "\r\n" + body).utf8)
        }
    }

    var onHaptic: ((Haptic) -> Void)?
    var onDemoHeartbeat: (() -> Void)?

    private var listener: NWListener?
    private var lastHaptic = Date.distantPast

    var isRunning: Bool { listener != nil }

    func start() {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: Self.port)!)
        params.allowLocalEndpointReuse = true
        do {
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { [weak self] conn in self?.serve(conn) }
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    log.error("web bridge stopped: \(error.localizedDescription, privacy: .public)")
                    self?.stop()
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            log.error("web bridge could not start: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func serve(_ conn: NWConnection, buffer: Data = Data()) {
        if buffer.isEmpty { conn.start(queue: .main) }
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, done, error in
            guard let self else { return conn.cancel() }
            let buffer = buffer + (data ?? Data())
            if let request = Request(buffer) {
                conn.send(content: self.handle(request).data, completion: .contentProcessed { _ in conn.cancel() })
            } else if done || error != nil || buffer.count > 8192 {
                conn.send(content: Response(status: 400).data, completion: .contentProcessed { _ in conn.cancel() })
            } else {
                self.serve(conn, buffer: buffer)
            }
        }
    }

    /// Main thread.
    func handle(_ request: Request, now: Date = Date()) -> Response {
        guard let origin = request.origin, Self.allowedOrigins.contains(origin) else { return Response(status: 403) }
        var cors = [("Access-Control-Allow-Origin", origin), ("Vary", "Origin")]
        if request.method == "OPTIONS" {
            // Preflight, including Chrome's check before a public page talks to this Mac.
            cors += [("Access-Control-Allow-Methods", "GET, POST"),
                     ("Access-Control-Allow-Private-Network", "true"),
                     ("Access-Control-Max-Age", "600")]
            return Response(status: 204, headers: cors)
        }
        switch (request.method, request.path) {
        case ("GET", "/v1/hello"):
            return Response(status: 200, headers: cors, body: #"{"app":"Trackpad2","version":"\#(Updater.currentVersion)"}"#)
        case ("POST", "/v1/haptic"):
            guard let kind = request.query["kind"].flatMap(Haptic.init) else { return Response(status: 400, headers: cors) }
            // A wheel detent comes at most every few milliseconds; anything faster is dropped.
            if now.timeIntervalSince(lastHaptic) >= 0.008 {
                lastHaptic = now
                onHaptic?(kind)
            }
            return Response(status: 204, headers: cors)
        case ("POST", "/v1/demo"):
            onDemoHeartbeat?()
            return Response(status: 204, headers: cors)
        default:
            return Response(status: 404, headers: cors)
        }
    }
}
