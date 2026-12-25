import CoreGraphics
import Foundation
import ImageIO
import UIKit

/// Low-latency native URLSessionWebSocketTask client.
/// Uses a direct `onFrame` callback instead of `@Published` so video frames NEVER trigger SwiftUI body re-renders!
final class StreamClient: ObservableObject {
    @Published var connected: Bool = false
    @Published var streaming: Bool = false
    @Published var fps: Int = 0
    @Published var rttMs: Int? = nil
    @Published var monitors: [(id: Int, name: String)] = [(1, "Display 1")]

    /// High-frequency frame callback invoked on the main queue directly into CALayer/SCNMaterial.
    var onFrame: ((CGImage) -> Void)?

    private let session: URLSession
    private var controlTask: URLSessionWebSocketTask?
    private var streamTask: URLSessionWebSocketTask?
    private let decodeQueue = DispatchQueue(label: "fox.avelc.starlitvr.decode", qos: .userInteractive)
    private var isDecoding = false
    private var frameCount = 0
    private var fpsStart = CFAbsoluteTimeGetCurrent()
    private var pingTimer: Timer?
    private var currentHost: String = "192.168.31.208"
    private var currentPort: Int = 8080

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 6
        self.session = URLSession(configuration: cfg)
    }

    func connectControl(host: String, port: Int) {
        currentHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        currentPort = port
        controlTask?.cancel(with: .goingAway, reason: nil)
        guard let url = URL(string: "ws://\(currentHost):\(currentPort)/ws/control") else { return }
        let task = session.webSocketTask(with: url)
        controlTask = task
        task.resume()
        connected = true
        listenControl(task)

        pingTimer?.invalidate()
        pingTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.sendControl(["t": "ping", "ts": CFAbsoluteTimeGetCurrent() * 1000.0])
        }
    }

    func connectStream(host: String, port: Int) {
        currentHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        currentPort = port
        if streamTask != nil { return }
        guard let url = URL(string: "ws://\(currentHost):\(currentPort)/ws/stream") else { return }
        let task = session.webSocketTask(with: url)
        task.maximumMessageSize = 16 * 1024 * 1024
        streamTask = task
        task.resume()
        streaming = true
        frameCount = 0
        fpsStart = CFAbsoluteTimeGetCurrent()
        listenStream(task)
    }

    func disconnectStream() {
        streamTask?.cancel(with: .normalClosure, reason: nil)
        streamTask = nil
        DispatchQueue.main.async {
            self.streaming = false
            self.fps = 0
        }
    }

    func sendControl(_ payload: [String: Any]) {
        guard let task = controlTask,
              let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }

    func sendOrientation(yaw: Double, pitch: Double, roll: Double, trinus: Bool) {
        sendControl([
            "t": "ori",
            "y": (yaw * 100).rounded() / 100,
            "p": (pitch * 100).rounded() / 100,
            "r": (roll * 100).rounded() / 100,
            "trinus": trinus,
        ])
    }

    private func listenControl(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message,
                   let data = text.data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    self.handleControlMessage(json)
                }
                self.listenControl(task)
            case .failure:
                DispatchQueue.main.async {
                    self.connected = false
                }
            }
        }
    }

    private func handleControlMessage(_ json: [String: Any]) {
        let type = json["t"] as? String ?? ""
        if type == "pong", let ts = json["ts"] as? Double {
            let rtt = Int((CFAbsoluteTimeGetCurrent() * 1000.0 - ts).rounded())
            DispatchQueue.main.async {
                self.rttMs = max(0, rtt)
            }
        } else if type == "hello", let mons = json["monitors"] as? [[String: Any]] {
            let parsed = mons.compactMap { m -> (Int, String)? in
                guard let id = m["id"] as? Int, let name = m["name"] as? String else { return nil }
                return (id, name)
            }
            if !parsed.isEmpty {
                DispatchQueue.main.async {
                    self.monitors = parsed
                }
            }
        }
    }

    private func listenStream(_ task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let message):
                if case .data(let data) = message {
                    self.decodeFrame(data)
                }
                self.listenStream(task)
            case .failure:
                DispatchQueue.main.async {
                    self.streaming = false
                    self.fps = 0
                }
                self.streamTask = nil
            }
        }
    }

    private func decodeFrame(_ data: Data) {
        if isDecoding { return } // drop stale frame to keep latency minimal
        isDecoding = true
        decodeQueue.async { [weak self] in
            defer { self?.isDecoding = false }
            let opts: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: false]
            guard let source = CGImageSourceCreateWithData(data as CFData, opts as CFDictionary),
                  let cg = CGImageSourceCreateImageAtIndex(source, 0, opts as CFDictionary) else { return }
            let now = CFAbsoluteTimeGetCurrent()
            guard let self = self else { return }
            self.frameCount += 1
            let elapsed = now - self.fpsStart
            var newFps: Int? = nil
            if elapsed >= 0.75 {
                newFps = Int((Double(self.frameCount) / elapsed).rounded())
                self.frameCount = 0
                self.fpsStart = now
            }
            DispatchQueue.main.async {
                self.onFrame?(cg)
                if let f = newFps { self.fps = f }
            }
        }
    }
}
