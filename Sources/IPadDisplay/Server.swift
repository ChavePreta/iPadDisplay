import Foundation
import Network
import CoreVideo

private let logFile: FileHandle? = {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/IPadDisplay.log")
    FileManager.default.createFile(atPath: url.path, contents: nil)
    return try? FileHandle(forWritingTo: url)
}()

func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
    let line = "[\(f.string(from: Date()))] \(s)"
    print(line)
    fflush(stdout)
    logFile?.write(Data((line + "\n").utf8))
}

/// Minimal HTTP server that serves the iPad page.
final class HTTPServer {
    private let listener: NWListener
    private let page: () -> Data

    init(port: UInt16, page: @escaping () -> Data) throws {
        self.page = page
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
        listener.newConnectionHandler = { [weak self] conn in self?.serve(conn) }
        listener.stateUpdateHandler = { state in
            if case .failed(let e) = state { log("HTTP listener failed: \(e)") }
        }
        listener.start(queue: .main)
    }

    private func serve(_ conn: NWConnection) {
        conn.start(queue: .main)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = String(decoding: data ?? Data(), as: UTF8.self)
            let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            let body: Data
            let status: String
            let type: String
            if path == "/" || path.hasPrefix("/?") || path.hasPrefix("/index.html") {
                body = self.page(); status = "200 OK"; type = "text/html; charset=utf-8"
            } else {
                body = Data("not found".utf8); status = "404 Not Found"; type = "text/plain"
            }
            var response = Data("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n".utf8)
            response.append(body)
            conn.send(content: response, completion: .contentProcessed { _ in conn.cancel() })
        }
    }
}

/// WebSocket server: sends JPEG frames one at a time (each acknowledged by the client) and receives touches.
final class StreamServer {
    final class Client {
        let conn: NWConnection
        var authed = false
        var inFlight = false
        var lastSeq = 0
        init(_ conn: NWConnection) { self.conn = conn }
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "stream")
    private var clients: [ObjectIdentifier: Client] = [:]
    private let token: String
    private let input: Input
    private var info: [String: Any]

    private var latest: CVPixelBuffer?
    private var seq = 0
    private var cachedSeq = -1
    private var cachedJPEG: Data?
    private(set) var quality: Double
    private(set) var scale: Int
    var onScaleChange: ((Int) -> Void)?
    var onClientsChange: ((Int) -> Void)?
    var onOrientationChange: ((Bool) -> Void)?

    init(port: UInt16, token: String, input: Input, quality: Double, scale: Int, info: [String: Any]) throws {
        self.token = token
        self.input = input
        self.quality = quality
        self.scale = scale
        self.info = info
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let ws = NWProtocolWebSocket.Options()
        ws.autoReplyPing = true
        ws.maximumMessageSize = 1 << 16
        params.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
        listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
        listener.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        listener.stateUpdateHandler = { state in
            if case .failed(let e) = state { log("WebSocket listener failed: \(e)") }
        }
        listener.start(queue: queue)
    }

    /// Tells every connected iPad about a new display size and resends the current image.
    func updateInfo(_ changes: [String: Any]) {
        queue.async {
            for (k, v) in changes { self.info[k] = v }
            for c in self.clients.values where c.authed {
                self.sendInfo(c)
                c.lastSeq = 0
                self.pump(c)
            }
        }
    }

    private func sendInfo(_ c: Client) {
        var i = info; i["t"] = "info"; i["q"] = quality; i["s"] = scale
        send(c, text: i)
    }

    private func notifyClients() {
        let n = clients.values.filter { $0.authed }.count
        DispatchQueue.main.async { self.onClientsChange?(n) }
    }

    // MARK: Frames

    func newFrame(_ pb: CVPixelBuffer) {
        queue.async {
            self.latest = pb
            self.seq += 1
            for c in self.clients.values { self.pump(c) }
        }
    }

    private func currentJPEG() -> Data? {
        if cachedSeq == seq, let cachedJPEG { return cachedJPEG }
        guard let latest, let jpeg = encodeJPEG(latest, quality: quality) else { return nil }
        cachedSeq = seq
        cachedJPEG = jpeg
        return jpeg
    }

    private func pump(_ c: Client) {
        guard c.authed, !c.inFlight, seq > c.lastSeq, let jpeg = currentJPEG() else { return }
        c.inFlight = true
        c.lastSeq = seq
        send(c, binary: jpeg)
    }

    // MARK: Connections

    private func accept(_ conn: NWConnection) {
        let c = Client(conn)
        let id = ObjectIdentifier(conn)
        clients[id] = c
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.queue.async {
                    if self?.clients.removeValue(forKey: id) != nil, c.authed {
                        log("iPad disconnected.")
                        self?.notifyClients()
                    }
                }
            default: break
            }
        }
        conn.start(queue: queue)
        receive(c)
    }

    private func receive(_ c: Client) {
        c.conn.receiveMessage { [weak self] data, context, _, error in
            guard let self else { return }
            if error != nil { c.conn.cancel(); return }
            let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            if meta?.opcode == .close { c.conn.cancel(); return }
            if meta?.opcode == .text, let data,
               let m = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                self.handle(c, m)
            }
            self.receive(c)
        }
    }

    private func handle(_ c: Client, _ m: [String: Any]) {
        let t = m["t"] as? String ?? ""
        if t == "hello" {
            guard isAuthorizedHello(m, token: token) else {
                log("Connection refused: wrong access code.")
                send(c, text: ["t": "err", "msg": "Invalid access code. Open the address shown in the Mac menu bar."])
                queue.asyncAfter(deadline: .now() + 0.5) { c.conn.cancel() }
                return
            }
            c.authed = true
            log("iPad connected.")
            notifyClients()
            applyConfig(m)
            sendInfo(c)
            c.lastSeq = 0
            pump(c)
            return
        }
        guard c.authed else { return }
        switch t {
        case "ack":
            c.inFlight = false
            pump(c)
        case "cfg":
            applyConfig(m)
            if let o = m["o"] as? String, o == "portrait" || o == "landscape" {
                let portrait = o == "portrait"
                DispatchQueue.main.async { self.onOrientationChange?(portrait) }
            }
        default:
            input.handle(m)
        }
    }

    private func applyConfig(_ m: [String: Any]) {
        if let q = m["q"] as? Double, q >= 0.1, q <= 1.0, abs(q - quality) > 0.001 {
            quality = q
            cachedSeq = -1
            for c in clients.values { c.lastSeq = 0; pump(c) }
            log("JPEG quality: \(Int(q * 100))%")
        }
        if let s = m["s"] as? Int, s == 1 || s == 2, s != scale {
            scale = s
            log("Resolution: \(s == 2 ? "Retina (2x)" : "normal (1x)")")
            onScaleChange?(s)
        }
    }

    // MARK: Sending

    private func send(_ c: Client, binary: Data) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .binary)
        let ctx = NWConnection.ContentContext(identifier: "frame", metadata: [meta])
        c.conn.send(content: binary, contentContext: ctx, isComplete: true, completion: .contentProcessed { _ in })
    }

    private func send(_ c: Client, text obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "msg", metadata: [meta])
        c.conn.send(content: data, contentContext: ctx, isComplete: true, completion: .contentProcessed { _ in })
    }
}
