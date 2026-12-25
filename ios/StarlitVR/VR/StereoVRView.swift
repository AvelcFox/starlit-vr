import AVFoundation
import SceneKit
import SwiftUI
import UIKit

/// Native hardware-accelerated dual-eye stereoscopic VR view.
/// - Cinema mode: shared SceneKit Metal scene with left/right eye cameras
/// - Trinus VR mode: zero-overhead direct CALayer stereo visor for minimum latency
/// Video frames are pushed directly via `stream.onFrame` and `browser.onSnapshot`
/// so SwiftUI NEVER re-renders on every frame!
struct StereoVRView: UIViewRepresentable {
    @EnvironmentObject var state: VRAppState
    @ObservedObject var tracker: MotionTracker
    @ObservedObject var stream: StreamClient
    @ObservedObject var browser: BrowserScreenHost
    let player: AVPlayer?

    func makeUIView(context: Context) -> VRHostContainerView {
        let view = VRHostContainerView(tracker: tracker)
        stream.onFrame = { [weak view] cgImage in
            view?.pushStreamFrame(cgImage)
        }
        browser.onSnapshot = { [weak view] uiImage in
            view?.pushBrowserSnapshot(uiImage)
        }
        return view
    }

    func updateUIView(_ uiView: VRHostContainerView, context: Context) {
        uiView.apply(state: state, player: player)
    }
}

final class VRHostContainerView: UIView, SCNSceneRendererDelegate {
    private let builder = VRSceneBuilder()
    private let tracker: MotionTracker

    private let leftSCN = SCNView()
    private let rightSCN = SCNView()
    private let divider = UIView()

    // Direct zero-overhead Trinus layers
    private let trinusContainer = UIView()
    private let trinusLeft = CALayer()
    private let trinusRight = CALayer()
    private let trinusDivider = UIView()

    private var currentStereo = false
    private var currentMode: VRMode = .cinema
    private var currentEnv: VREnvironment = .cabin
    private var currentSize: Double = 1.0
    private var currentDist: Double = 5.0
    private var currentCurve: Double = 0.30
    private var currentSource: MediaSource = .demo
    private var lastIpdMm: Double = 64.0
    private var lastZoom: Double = 1.0
    private var lastPanPoint: CGPoint = .zero

    init(tracker: MotionTracker) {
        self.tracker = tracker
        super.init(frame: .zero)
        backgroundColor = .black

        for (v, cam) in [(leftSCN, builder.leftEyeNode), (rightSCN, builder.rightEyeNode)] {
            v.scene = builder.scene
            v.pointOfView = cam
            v.preferredFramesPerSecond = 60
            v.antialiasingMode = .multisampling2X
            v.backgroundColor = .black
            v.isPlaying = true
            v.rendersContinuously = true
            v.autoenablesDefaultLighting = false
            addSubview(v)
        }
        leftSCN.delegate = self

        divider.backgroundColor = .black
        addSubview(divider)

        // Zero-overhead Trinus visor
        trinusContainer.backgroundColor = .black
        trinusContainer.isHidden = true
        trinusLeft.contentsGravity = .resizeAspect
        trinusRight.contentsGravity = .resizeAspect
        trinusContainer.layer.addSublayer(trinusLeft)
        trinusContainer.layer.addSublayer(trinusRight)
        trinusDivider.backgroundColor = .black
        trinusContainer.addSubview(trinusDivider)
        addSubview(trinusContainer)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        addGestureRecognizer(pan)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not used")
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        if g.state == .began {
            lastPanPoint = t
            return
        }
        let dx = Float(t.x - lastPanPoint.x)
        let dy = Float(t.y - lastPanPoint.y)
        lastPanPoint = t
        tracker.applyDrag(dx: dx, dy: dy)
    }

    /// Direct zero-overhead frame push straight to GPU layer / SceneKit texture.
    func pushStreamFrame(_ image: CGImage) {
        if currentMode == .trinus {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            trinusLeft.contents = image
            trinusRight.contents = image
            CATransaction.commit()
        } else if currentSource == .pc {
            builder.setScreenContents(image)
        }
    }

    /// Push live WKWebView browser snapshot onto the curved 3D screen.
    func pushBrowserSnapshot(_ image: UIImage) {
        if currentMode == .cinema && currentSource == .browser {
            builder.setScreenContents(image)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height

        if currentStereo {
            let half = w / 2.0
            leftSCN.frame = CGRect(x: 0, y: 0, width: half, height: h)
            rightSCN.frame = CGRect(x: half, y: 0, width: half, height: h)
            rightSCN.isHidden = false
            divider.frame = CGRect(x: half - 1, y: 0, width: 2, height: h)
            divider.isHidden = false
        } else {
            leftSCN.frame = bounds
            rightSCN.isHidden = true
            divider.isHidden = true
        }

        trinusContainer.frame = bounds
        let zoom = CGFloat(max(0.75, min(1.35, lastZoom)))
        let ipdShift = CGFloat((lastIpdMm - 64.0) * 1.4)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if currentStereo {
            let half = w / 2.0
            let eyeW = half * zoom
            let eyeH = h * zoom
            trinusLeft.frame = CGRect(
                x: (half - eyeW) / 2.0 - ipdShift,
                y: (h - eyeH) / 2.0,
                width: eyeW,
                height: eyeH
            )
            trinusRight.frame = CGRect(
                x: half + (half - eyeW) / 2.0 + ipdShift,
                y: (h - eyeH) / 2.0,
                width: eyeW,
                height: eyeH
            )
            trinusRight.isHidden = false
            trinusDivider.frame = CGRect(x: half - 1, y: 0, width: 2, height: h)
            trinusDivider.isHidden = false
        } else {
            trinusLeft.frame = bounds
            trinusRight.isHidden = true
            trinusDivider.isHidden = true
        }
        CATransaction.commit()
    }

    func apply(state: VRAppState, player: AVPlayer?) {
        let modeChanged = currentMode != state.mode || currentStereo != state.stereo
        currentMode = state.mode
        currentStereo = state.stereo
        lastIpdMm = state.ipdMm
        lastZoom = state.trinusZoom

        if currentEnv != state.environment {
            currentEnv = state.environment
            builder.setEnvironment(state.environment)
        }

        if currentSize != state.screenSize || currentDist != state.screenDistance || currentCurve != state.screenCurve {
            currentSize = state.screenSize
            currentDist = state.screenDistance
            currentCurve = state.screenCurve
            builder.rebuildScreen(size: currentSize, distance: currentDist, curve: currentCurve)
        }

        builder.updateOptics(ipdMm: state.ipdMm, fov: state.fov)
        builder.updateRoomLight(state.roomLight)

        let showTrinusDirect = (state.mode == .trinus)
        trinusContainer.isHidden = !showTrinusDirect
        leftSCN.isHidden = showTrinusDirect
        rightSCN.isHidden = showTrinusDirect || !state.stereo
        divider.isHidden = showTrinusDirect || !state.stereo

        if showTrinusDirect {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if state.trinusLayout == .sbs {
                trinusLeft.contentsRect = CGRect(x: 0.0, y: 0.0, width: 0.5, height: 1.0)
                trinusRight.contentsRect = CGRect(x: 0.5, y: 0.0, width: 0.5, height: 1.0)
            } else {
                trinusLeft.contentsRect = CGRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0)
                trinusRight.contentsRect = CGRect(x: 0.0, y: 0.0, width: 1.0, height: 1.0)
            }
            CATransaction.commit()
        } else if currentSource != state.source {
            currentSource = state.source
            if state.source == .demo {
                builder.setDemoTexture()
            } else if state.source == .video, let player = player {
                builder.setScreenContents(player)
            }
        } else if state.source == .video, let player = player {
            builder.setScreenContents(player)
        }

        if modeChanged {
            setNeedsLayout()
        }
    }

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        builder.headNode.simdOrientation = tracker.poseWithDrag()
        builder.tick(time: time)
    }
}
