import CoreMotion
import Foundation
import simd
import UIKit

/// Hardware 120Hz CoreMotion 3DOF head tracker with quaternion recentering.
final class MotionTracker: ObservableObject {
    private let motion = CMMotionManager()
    private let queue = OperationQueue()

    private var baseYaw: Double = 0
    private var lastRawQuat = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    private var hasSample = false

    @Published var currentOrientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    var onEulerSample: ((Double, Double, Double) -> Void)?

    private var lastSendTime: CFTimeInterval = 0
    private var dragYaw: Float = 0
    private var dragPitch: Float = 0
    private var cachedOrientation: UIInterfaceOrientation = .landscapeRight
    private var orientObserver: NSObjectProtocol?

    init() {
        queue.name = "fox.avelc.starlitvr.motion"
        queue.qualityOfService = .userInteractive
    }

    deinit {
        if let obs = orientObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func start() {
        guard motion.isDeviceMotionAvailable else { return }
        if motion.isDeviceMotionActive { return }
        updateCachedOrientation()
        orientObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateCachedOrientation()
        }
        motion.deviceMotionUpdateInterval = 1.0 / 120.0
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] data, _ in
            guard let self = self, let data = data else { return }
            self.process(attitude: data.attitude)
        }
    }

    private func updateCachedOrientation() {
        if let o = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first?.interfaceOrientation, o != .unknown {
            cachedOrientation = o
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
    }

    func recenter() {
        let forward = lastRawQuat.act(SIMD3<Float>(0, 0, -1))
        baseYaw = Double(atan2(forward.x, -forward.z))
        dragYaw = 0
        dragPitch = 0
    }

    func applyDrag(dx: Float, dy: Float) {
        dragYaw -= dx * 0.0045
        dragPitch = max(-1.1, min(1.1, dragPitch - dy * 0.0045))
    }

    private func process(attitude: CMAttitude) {
        let q = attitude.quaternion
        // Raw device quaternion in reference frame (X right, Y up-phone, Z out-of-screen)
        let qDevice = simd_quatf(ix: Float(q.x), iy: Float(q.y), iz: Float(q.z), r: Float(q.w))

        // Rotate world frame so phone held vertically in landscape looks toward -Z horizon
        let qWorld = simd_quatf(angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))
        let screenAngle: Float = (cachedOrientation == .landscapeLeft) ? (.pi / 2) : (-.pi / 2)
        let qScreen = simd_quatf(angle: screenAngle, axis: SIMD3<Float>(0, 0, 1))

        let combined = simd_mul(simd_mul(qWorld, qDevice), qScreen)
        lastRawQuat = combined
        if !hasSample {
            hasSample = true
            let fwd = combined.act(SIMD3<Float>(0, 0, -1))
            baseYaw = Double(atan2(fwd.x, -fwd.z))
        }

        let qRecenter = simd_quatf(angle: Float(baseYaw), axis: SIMD3<Float>(0, 1, 0))
        let finalQ = simd_mul(qRecenter, combined)

        let now = CACurrentMediaTime()
        if now - lastSendTime >= 1.0 / 60.0 {
            lastSendTime = now
            let (yaw, pitch, roll) = Self.toYawPitchRollDeg(finalQ)
            onEulerSample?(yaw, pitch, roll)
        }

        DispatchQueue.main.async {
            self.currentOrientation = finalQ
        }
    }

    func poseWithDrag() -> simd_quatf {
        if hasSample {
            return currentOrientation
        }
        let qY = simd_quatf(angle: dragYaw, axis: SIMD3<Float>(0, 1, 0))
        let qP = simd_quatf(angle: dragPitch, axis: SIMD3<Float>(1, 0, 0))
        return simd_mul(qY, qP)
    }

    private static func toYawPitchRollDeg(_ q: simd_quatf) -> (Double, Double, Double) {
        let sinp = 2.0 * Double(q.real * q.imag.x - q.imag.z * q.imag.y)
        let pitch = abs(sinp) >= 1 ? copysign(.pi / 2, sinp) : asin(sinp)

        let siny = 2.0 * Double(q.real * q.imag.y + q.imag.x * q.imag.z)
        let cosy = 1.0 - 2.0 * Double(q.imag.x * q.imag.x + q.imag.y * q.imag.y)
        let yaw = atan2(siny, cosy)

        let sinr = 2.0 * Double(q.real * q.imag.z + q.imag.x * q.imag.y)
        let cosr = 1.0 - 2.0 * Double(q.imag.x * q.imag.x + q.imag.z * q.imag.z)
        let roll = atan2(sinr, cosr)

        let rad2deg = 180.0 / .pi
        return (yaw * rad2deg, pitch * rad2deg, roll * rad2deg)
    }
}
