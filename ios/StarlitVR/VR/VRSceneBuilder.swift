import SceneKit
import UIKit

/// Builds native SceneKit cozy environments and curved IMAX screen geometry.
final class VRSceneBuilder {
    let scene = SCNScene()
    let headNode = SCNNode()
    let leftEyeNode = SCNNode()
    let rightEyeNode = SCNNode()

    let screenNode = SCNNode()
    let bezelNode = SCNNode()
    let ambilightNode = SCNNode()

    private var cabinGroup = SCNNode()
    private var starlitGroup = SCNNode()
    private var loftGroup = SCNNode()
    private var rooftopGroup = SCNNode()
    private var campfireGroup = SCNNode()
    private var voidGroup = SCNNode()

    private var fireLightNode = SCNNode()
    private var lampLightNode = SCNNode()
    private var fillLightNode = SCNNode()
    private var ambientNode = SCNNode()
    private var flames: [SCNNode] = []
    private var campFlames: [SCNNode] = []
    private var campLightNode = SCNNode()
    private var rainDrops: [SCNNode] = []
    private var fireflies: [SCNNode] = []
    private var currentRoomLight: Double = 0.85
    private var activeEnv: VREnvironment = .cabin

    init() {
        scene.background.contents = UIColor(red: 0.03, green: 0.04, blue: 0.08, alpha: 1)

        headNode.position = SCNVector3(0, 1.55, 0)
        scene.rootNode.addChildNode(headNode)

        let leftCam = SCNCamera()
        leftCam.zNear = 0.08
        leftCam.zFar = 140
        leftCam.fieldOfView = 78
        leftEyeNode.camera = leftCam
        leftEyeNode.position = SCNVector3(-0.032, 0, 0)
        headNode.addChildNode(leftEyeNode)

        let rightCam = SCNCamera()
        rightCam.zNear = 0.08
        rightCam.zFar = 140
        rightCam.fieldOfView = 78
        rightEyeNode.camera = rightCam
        rightEyeNode.position = SCNVector3(0.032, 0, 0)
        headNode.addChildNode(rightEyeNode)

        let amb = SCNLight()
        amb.type = .ambient
        amb.color = UIColor(red: 0.18, green: 0.2, blue: 0.34, alpha: 1)
        amb.intensity = 600
        ambientNode.light = amb
        scene.rootNode.addChildNode(ambientNode)

        let bounce = SCNLight()
        bounce.type = .omni
        bounce.color = UIColor(red: 0.61, green: 0.45, blue: 1.0, alpha: 1)
        bounce.intensity = 700
        bounce.attenuationStartDistance = 1
        bounce.attenuationEndDistance = 16
        ambilightNode.light = bounce
        ambilightNode.position = SCNVector3(0, 2.5, -4.6)
        scene.rootNode.addChildNode(ambilightNode)

        buildCabin()
        buildStarlit()
        buildRainyLoft()
        buildRooftop()
        buildCampfire()
        buildVoid()

        scene.rootNode.addChildNode(cabinGroup)
        scene.rootNode.addChildNode(starlitGroup)
        scene.rootNode.addChildNode(loftGroup)
        scene.rootNode.addChildNode(rooftopGroup)
        scene.rootNode.addChildNode(campfireGroup)
        scene.rootNode.addChildNode(voidGroup)

        scene.rootNode.addChildNode(bezelNode)
        scene.rootNode.addChildNode(screenNode)

        rebuildScreen(size: 1.0, distance: 5.0, curve: 0.30)
        setEnvironment(.cabin)
        setDemoTexture()
    }

    func setEnvironment(_ env: VREnvironment) {
        activeEnv = env
        cabinGroup.isHidden = env != .cabin
        starlitGroup.isHidden = env != .starlit
        loftGroup.isHidden = env != .rainyLoft
        rooftopGroup.isHidden = env != .rooftop
        campfireGroup.isHidden = env != .campfire
        voidGroup.isHidden = env != .oledVoid
        switch env {
        case .cabin:
            scene.background.contents = UIColor(red: 0.05, green: 0.07, blue: 0.16, alpha: 1)
            ambilightNode.light?.color = UIColor(red: 0.98, green: 0.68, blue: 0.42, alpha: 1)
        case .starlit:
            scene.background.contents = UIColor(red: 0.04, green: 0.04, blue: 0.12, alpha: 1)
            ambilightNode.light?.color = UIColor(red: 0.22, green: 0.9, blue: 0.82, alpha: 1)
        case .rainyLoft:
            scene.background.contents = UIColor(red: 0.04, green: 0.06, blue: 0.13, alpha: 1)
            ambilightNode.light?.color = UIColor(red: 0.42, green: 0.72, blue: 1.0, alpha: 1)
        case .rooftop:
            scene.background.contents = UIColor(red: 0.07, green: 0.03, blue: 0.13, alpha: 1)
            ambilightNode.light?.color = UIColor(red: 0.98, green: 0.36, blue: 0.72, alpha: 1)
        case .campfire:
            scene.background.contents = UIColor(red: 0.02, green: 0.04, blue: 0.09, alpha: 1)
            ambilightNode.light?.color = UIColor(red: 1.0, green: 0.56, blue: 0.22, alpha: 1)
        case .oledVoid:
            scene.background.contents = UIColor.black
            ambilightNode.light?.color = UIColor(red: 0.61, green: 0.45, blue: 1.0, alpha: 1)
        }
        updateRoomLight(currentRoomLight)
    }

    func updateOptics(ipdMm: Double, fov: Double) {
        let half = Float(ipdMm / 2000.0)
        leftEyeNode.position = SCNVector3(-half, 0, 0)
        rightEyeNode.position = SCNVector3(half, 0, 0)
        leftEyeNode.camera?.fieldOfView = fov
        rightEyeNode.camera?.fieldOfView = fov
    }

    func updateRoomLight(_ level: Double) {
        currentRoomLight = max(0.0, min(1.0, level))
        let l = currentRoomLight
        switch activeEnv {
        case .cabin:
            ambientNode.light?.color = UIColor(red: 0.34, green: 0.30, blue: 0.36, alpha: 1)
            ambientNode.light?.intensity = 90 + 820 * l
            fireLightNode.light?.intensity = 1450 * l
            lampLightNode.light?.intensity = 950 * l
            fillLightNode.light?.intensity = 750 * l
            campLightNode.light?.intensity = 0
            ambilightNode.light?.intensity = 420 + 480 * (1.0 - l * 0.45)
        case .starlit:
            ambientNode.light?.color = UIColor(red: 0.28, green: 0.28, blue: 0.52, alpha: 1)
            ambientNode.light?.intensity = 110 + 720 * l
            fireLightNode.light?.intensity = 0
            lampLightNode.light?.intensity = 820 * l
            fillLightNode.light?.intensity = 420 * l
            campLightNode.light?.intensity = 0
            ambilightNode.light?.intensity = 650
        case .rainyLoft:
            ambientNode.light?.color = UIColor(red: 0.26, green: 0.32, blue: 0.48, alpha: 1)
            ambientNode.light?.intensity = 100 + 740 * l
            fireLightNode.light?.intensity = 0
            lampLightNode.light?.intensity = 900 * l
            fillLightNode.light?.intensity = 520 * l
            campLightNode.light?.intensity = 0
            ambilightNode.light?.intensity = 580
        case .rooftop:
            ambientNode.light?.color = UIColor(red: 0.34, green: 0.22, blue: 0.44, alpha: 1)
            ambientNode.light?.intensity = 110 + 680 * l
            fireLightNode.light?.intensity = 0
            lampLightNode.light?.intensity = 0
            fillLightNode.light?.intensity = 380 * l
            campLightNode.light?.intensity = 0
            ambilightNode.light?.intensity = 700
        case .campfire:
            ambientNode.light?.color = UIColor(red: 0.14, green: 0.20, blue: 0.30, alpha: 1)
            ambientNode.light?.intensity = 70 + 420 * l
            fireLightNode.light?.intensity = 0
            lampLightNode.light?.intensity = 0
            fillLightNode.light?.intensity = 0
            campLightNode.light?.intensity = 1650 * l
            ambilightNode.light?.intensity = 420
        case .oledVoid:
            ambientNode.light?.color = UIColor(red: 0.14, green: 0.14, blue: 0.20, alpha: 1)
            ambientNode.light?.intensity = 20 + 260 * l
            fireLightNode.light?.intensity = 0
            lampLightNode.light?.intensity = 0
            fillLightNode.light?.intensity = 0
            campLightNode.light?.intensity = 0
            ambilightNode.light?.intensity = 600 + 400 * l
        }
    }

    func tick(time: TimeInterval) {
        let flicker = 0.88 + 0.12 * sin(time * 7.5)
        for (idx, f) in flames.enumerated() {
            let s = Float(0.85 + 0.24 * sin(time * 8.0 + Double(idx) * 1.3))
            f.scale = SCNVector3(0.95, s, 0.95)
        }
        if activeEnv == .cabin {
            fireLightNode.light?.intensity = 1450 * currentRoomLight * flicker
        } else if activeEnv == .campfire {
            campLightNode.light?.intensity = 1650 * currentRoomLight * flicker
            for (idx, f) in campFlames.enumerated() {
                let s = Float(0.8 + 0.3 * sin(time * 9.0 + Double(idx) * 1.6))
                f.scale = SCNVector3(0.9, s, 0.9)
            }
            for (idx, ff) in fireflies.enumerated() {
                ff.position.y = 0.7 + 0.8 * Float(0.5 + 0.5 * sin(time * 1.1 + Double(idx) * 0.9))
            }
        } else if activeEnv == .rainyLoft {
            for r in rainDrops {
                r.position.y -= 0.08
                if r.position.y < 0.4 {
                    r.position.y = 4.9
                }
            }
        }
    }

    func rebuildScreen(size: Double, distance: Double, curve: Double) {
        let width = Float(6.6 * size)
        let height = width * (9.0 / 16.0)
        let theta = Float(max(0.05, curve) * 1.45)
        let radius = width / theta
        let zOffset = radius - Float(distance)

        let existingContents = screenNode.geometry?.firstMaterial?.diffuse.contents

        let geo = makeCurvedPanel(radius: radius, height: height, thetaLen: theta, segments: 36, yCenter: 2.35, zOffset: zOffset)
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.isDoubleSided = true
        mat.diffuse.contents = existingContents
        geo.materials = [mat]
        screenNode.geometry = geo

        let bGeo = makeCurvedPanel(radius: radius + 0.08, height: height + 0.16, thetaLen: theta + 0.03, segments: 36, yCenter: 2.35, zOffset: zOffset - 0.03)
        let bMat = SCNMaterial()
        bMat.lightingModel = .constant
        bMat.isDoubleSided = true
        bMat.diffuse.contents = UIColor(red: 0.04, green: 0.05, blue: 0.09, alpha: 1)
        bGeo.materials = [bMat]
        bezelNode.geometry = bGeo
    }

    func setScreenContents(_ contents: Any?) {
        screenNode.geometry?.firstMaterial?.diffuse.contents = contents
    }

    func setDemoTexture() {
        let img = Self.renderDemoCard()
        setScreenContents(img)
    }

    private func makeCurvedPanel(radius: Float, height: Float, thetaLen: Float, segments: Int, yCenter: Float, zOffset: Float) -> SCNGeometry {
        var vertices: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var indices: [Int32] = []

        let halfH = height * 0.5
        for i in 0...segments {
            let u = Float(i) / Float(segments)
            let angle = (u - 0.5) * thetaLen
            let x = sin(angle) * radius
            let z = -cos(angle) * radius + zOffset
            vertices.append(SCNVector3(x, yCenter - halfH, z))
            uvs.append(CGPoint(x: CGFloat(u), y: 1.0))
            vertices.append(SCNVector3(x, yCenter + halfH, z))
            uvs.append(CGPoint(x: CGFloat(u), y: 0.0))
        }

        for i in 0..<segments {
            let b0 = Int32(i * 2)
            let t0 = b0 + 1
            let b1 = b0 + 2
            let t1 = b0 + 3
            indices.append(contentsOf: [b0, b1, t0, t0, b1, t1])
        }

        let vSrc = SCNGeometrySource(vertices: vertices)
        let uvSrc = SCNGeometrySource(textureCoordinates: uvs)
        let elem = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        return SCNGeometry(sources: [vSrc, uvSrc], elements: [elem])
    }

    private func buildCabin() {
        // Warm timber floor
        let floor = SCNBox(width: 14, height: 0.1, length: 15, chamferRadius: 0)
        floor.firstMaterial?.diffuse.contents = UIColor(red: 0.24, green: 0.15, blue: 0.10, alpha: 1)
        floor.firstMaterial?.roughness.contents = 0.8
        let floorNode = SCNNode(geometry: floor)
        floorNode.position = SCNVector3(0, -0.05, -1.5)
        cabinGroup.addChildNode(floorNode)

        // Cozy rug
        let rug = SCNBox(width: 5.4, height: 0.03, length: 4.0, chamferRadius: 0.02)
        rug.firstMaterial?.diffuse.contents = UIColor(red: 0.25, green: 0.14, blue: 0.19, alpha: 1)
        let rugNode = SCNNode(geometry: rug)
        rugNode.position = SCNVector3(0, 0.015, -2.1)
        cabinGroup.addChildNode(rugNode)

        // Cabin walls
        let wallMat = SCNMaterial()
        wallMat.diffuse.contents = UIColor(red: 0.18, green: 0.12, blue: 0.08, alpha: 1)
        for x: Float in [-6.8, 6.8] {
            let wall = SCNBox(width: 0.3, height: 5.2, length: 14.2, chamferRadius: 0)
            wall.materials = [wallMat]
            let n = SCNNode(geometry: wall)
            n.position = SCNVector3(x, 2.6, -1.5)
            cabinGroup.addChildNode(n)
        }
        let backWall = SCNBox(width: 14, height: 5.2, length: 0.3, chamferRadius: 0)
        backWall.materials = [wallMat]
        let backNode = SCNNode(geometry: backWall)
        backNode.position = SCNVector3(0, 2.6, 5.4)
        cabinGroup.addChildNode(backNode)

        // Window sill & mullions
        let sill = SCNBox(width: 14, height: 0.9, length: 0.35, chamferRadius: 0)
        sill.materials = [wallMat]
        let sillNode = SCNNode(geometry: sill)
        sillNode.position = SCNVector3(0, 0.45, -8.3)
        cabinGroup.addChildNode(sillNode)

        let beamMat = SCNMaterial()
        beamMat.diffuse.contents = UIColor(red: 0.12, green: 0.08, blue: 0.05, alpha: 1)
        for x: Float in [-6.7, -3.35, 0, 3.35, 6.7] {
            let post = SCNBox(width: 0.2, height: 5.2, length: 0.22, chamferRadius: 0)
            post.materials = [beamMat]
            let p = SCNNode(geometry: post)
            p.position = SCNVector3(x, 2.6, -8.25)
            cabinGroup.addChildNode(p)
        }

        // Ceiling
        let ceil = SCNBox(width: 14.2, height: 0.25, length: 14.5, chamferRadius: 0)
        ceil.materials = [beamMat]
        let ceilNode = SCNNode(geometry: ceil)
        ceilNode.position = SCNVector3(0, 5.2, -1.5)
        cabinGroup.addChildNode(ceilNode)

        // Warm fairy lights
        for i in 0..<16 {
            let t = Float(i) / 15.0
            let bulb = SCNSphere(radius: 0.06)
            bulb.firstMaterial?.lightingModel = .constant
            bulb.firstMaterial?.diffuse.contents = UIColor(red: 1.0, green: 0.82, blue: 0.56, alpha: 1)
            let b = SCNNode(geometry: bulb)
            b.position = SCNVector3(-6.0 + t * 12.0, 4.9 - sin(t * .pi) * 0.25, -7.8)
            cabinGroup.addChildNode(b)
        }

        // Moon & lake outside panoramic window
        let lake = SCNPlane(width: 72, height: 34)
        lake.firstMaterial?.diffuse.contents = UIColor(red: 0.05, green: 0.10, blue: 0.22, alpha: 1)
        let lakeNode = SCNNode(geometry: lake)
        lakeNode.eulerAngles.x = -.pi / 2
        lakeNode.position = SCNVector3(0, -0.3, -26)
        cabinGroup.addChildNode(lakeNode)

        let moon = SCNSphere(radius: 1.45)
        moon.firstMaterial?.lightingModel = .constant
        moon.firstMaterial?.diffuse.contents = UIColor(red: 1.0, green: 0.96, blue: 0.86, alpha: 1)
        let moonNode = SCNNode(geometry: moon)
        moonNode.position = SCNVector3(10, 9.8, -32)
        cabinGroup.addChildNode(moonNode)

        // Fireplace on left
        let stone = SCNBox(width: 1.2, height: 4.9, length: 1.9, chamferRadius: 0.04)
        stone.firstMaterial?.diffuse.contents = UIColor(red: 0.22, green: 0.23, blue: 0.27, alpha: 1)
        let stoneNode = SCNNode(geometry: stone)
        stoneNode.position = SCNVector3(-6.15, 2.45, -3.4)
        cabinGroup.addChildNode(stoneNode)

        let firebox = SCNBox(width: 0.6, height: 1.0, length: 1.15, chamferRadius: 0)
        firebox.firstMaterial?.lightingModel = .constant
        firebox.firstMaterial?.diffuse.contents = UIColor(red: 0.09, green: 0.05, blue: 0.03, alpha: 1)
        let fbNode = SCNNode(geometry: firebox)
        fbNode.position = SCNVector3(-5.7, 0.8, -3.4)
        cabinGroup.addChildNode(fbNode)

        let flameColors: [UIColor] = [
            UIColor(red: 1.0, green: 0.48, blue: 0.14, alpha: 0.95),
            UIColor(red: 1.0, green: 0.72, blue: 0.24, alpha: 0.95),
            UIColor(red: 1.0, green: 0.88, blue: 0.52, alpha: 0.95),
        ]
        for i in 0..<4 {
            let cone = SCNCone(topRadius: 0, bottomRadius: 0.16, height: 0.62)
            cone.firstMaterial?.lightingModel = .constant
            cone.firstMaterial?.diffuse.contents = flameColors[i % flameColors.count]
            let fn = SCNNode(geometry: cone)
            fn.position = SCNVector3(-5.48, 0.7, -3.4 + Float(i - 1) * 0.18 - 0.09)
            cabinGroup.addChildNode(fn)
            flames.append(fn)
        }

        let fireLight = SCNLight()
        fireLight.type = .omni
        fireLight.color = UIColor(red: 1.0, green: 0.58, blue: 0.24, alpha: 1)
        fireLight.intensity = 1450
        fireLight.attenuationEndDistance = 18
        fireLightNode.light = fireLight
        fireLightNode.position = SCNVector3(-4.5, 1.45, -3.4)
        cabinGroup.addChildNode(fireLightNode)

        // Warm reading lamp light on right side
        let lampStem = SCNCylinder(radius: 0.03, height: 1.8)
        lampStem.firstMaterial?.diffuse.contents = UIColor(red: 0.22, green: 0.18, blue: 0.14, alpha: 1)
        let stemNode = SCNNode(geometry: lampStem)
        stemNode.position = SCNVector3(4.5, 0.9, -3.5)
        cabinGroup.addChildNode(stemNode)

        let lampShade = SCNCylinder(radius: 0.26, height: 0.36)
        lampShade.firstMaterial?.lightingModel = .constant
        lampShade.firstMaterial?.diffuse.contents = UIColor(red: 1.0, green: 0.85, blue: 0.62, alpha: 1)
        let shadeNode = SCNNode(geometry: lampShade)
        shadeNode.position = SCNVector3(4.5, 1.85, -3.5)
        cabinGroup.addChildNode(shadeNode)

        let lampLight = SCNLight()
        lampLight.type = .omni
        lampLight.color = UIColor(red: 1.0, green: 0.78, blue: 0.52, alpha: 1)
        lampLight.intensity = 950
        lampLight.attenuationEndDistance = 15
        lampLightNode.light = lampLight
        lampLightNode.position = SCNVector3(4.3, 1.85, -3.3)
        cabinGroup.addChildNode(lampLightNode)

        // Soft warm ceiling fill light so wood walls & floor read nicely
        let fill = SCNLight()
        fill.type = .omni
        fill.color = UIColor(red: 1.0, green: 0.88, blue: 0.74, alpha: 1)
        fill.intensity = 750
        fill.attenuationEndDistance = 22
        fillLightNode.light = fill
        fillLightNode.position = SCNVector3(0, 4.4, -1.5)
        cabinGroup.addChildNode(fillLightNode)

        // Low coffee table + mug
        let table = SCNBox(width: 2.0, height: 0.08, length: 0.95, chamferRadius: 0.02)
        table.firstMaterial?.diffuse.contents = UIColor(red: 0.24, green: 0.15, blue: 0.09, alpha: 1)
        let tableNode = SCNNode(geometry: table)
        tableNode.position = SCNVector3(0, 0.55, -2.0)
        cabinGroup.addChildNode(tableNode)

        let mug = SCNCylinder(radius: 0.065, height: 0.13)
        mug.firstMaterial?.diffuse.contents = UIColor(red: 0.85, green: 0.88, blue: 0.92, alpha: 1)
        let mugNode = SCNNode(geometry: mug)
        mugNode.position = SCNVector3(0.55, 0.66, -1.9)
        cabinGroup.addChildNode(mugNode)
    }

    private func buildStarlit() {
        // Floating obsidian deck
        let deck = SCNCylinder(radius: 6.5, height: 0.24)
        deck.firstMaterial?.diffuse.contents = UIColor(red: 0.05, green: 0.07, blue: 0.14, alpha: 1)
        deck.firstMaterial?.metalness.contents = 0.6
        deck.firstMaterial?.roughness.contents = 0.25
        let deckNode = SCNNode(geometry: deck)
        deckNode.position = SCNVector3(0, -0.12, -1.6)
        starlitGroup.addChildNode(deckNode)

        // Glowing rim torus
        let rim = SCNTorus(ringRadius: 6.3, pipeRadius: 0.03)
        rim.firstMaterial?.lightingModel = .constant
        rim.firstMaterial?.diffuse.contents = UIColor(red: 0.22, green: 0.9, blue: 0.82, alpha: 0.85)
        let rimNode = SCNNode(geometry: rim)
        rimNode.position = SCNVector3(0, 0.02, -1.6)
        starlitGroup.addChildNode(rimNode)

        let rim2 = SCNTorus(ringRadius: 3.9, pipeRadius: 0.02)
        rim2.firstMaterial?.lightingModel = .constant
        rim2.firstMaterial?.diffuse.contents = UIColor(red: 0.61, green: 0.45, blue: 1.0, alpha: 0.7)
        let rim2Node = SCNNode(geometry: rim2)
        rim2Node.position = SCNVector3(0, 0.02, -1.6)
        starlitGroup.addChildNode(rim2Node)

        // Ringed planet
        let planet = SCNSphere(radius: 5.0)
        planet.firstMaterial?.diffuse.contents = UIColor(red: 0.31, green: 0.24, blue: 0.48, alpha: 1)
        let planetNode = SCNNode(geometry: planet)
        planetNode.position = SCNVector3(-17, 8.2, -32)
        starlitGroup.addChildNode(planetNode)

        let ring = SCNTorus(ringRadius: 8.2, pipeRadius: 0.65)
        ring.firstMaterial?.lightingModel = .constant
        ring.firstMaterial?.diffuse.contents = UIColor(red: 0.46, green: 0.84, blue: 0.90, alpha: 0.32)
        let ringNode = SCNNode(geometry: ring)
        ringNode.scale = SCNVector3(1, 0.06, 1)
        ringNode.position = planetNode.position
        ringNode.eulerAngles = SCNVector3(0.35, 0, -0.22)
        starlitGroup.addChildNode(ringNode)

        // Starfield
        let starGeo = SCNSphere(radius: 0.09)
        starGeo.firstMaterial?.lightingModel = .constant
        starGeo.firstMaterial?.diffuse.contents = UIColor.white
        for _ in 0..<180 {
            let s = SCNNode(geometry: starGeo)
            let theta = Float.random(in: 0...(Float.pi * 2))
            let phi = Float.random(in: 0.12...1.38)
            let r: Float = 44
            s.position = SCNVector3(
                r * sin(phi) * cos(theta),
                r * cos(phi),
                r * sin(phi) * sin(theta)
            )
            starlitGroup.addChildNode(s)
        }

        // Amber reading lantern
        let lantern = SCNSphere(radius: 0.16)
        lantern.firstMaterial?.lightingModel = .constant
        lantern.firstMaterial?.diffuse.contents = UIColor(red: 1.0, green: 0.76, blue: 0.48, alpha: 1)
        let ln = SCNNode(geometry: lantern)
        ln.position = SCNVector3(2.4, 0.62, -1.8)
        starlitGroup.addChildNode(ln)
    }

    private func buildRainyLoft() {
        // Slate concrete floor & rug
        let floor = SCNBox(width: 14, height: 0.1, length: 14, chamferRadius: 0)
        floor.firstMaterial?.diffuse.contents = UIColor(red: 0.14, green: 0.16, blue: 0.22, alpha: 1)
        floor.firstMaterial?.roughness.contents = 0.5
        let floorNode = SCNNode(geometry: floor)
        floorNode.position = SCNVector3(0, -0.05, -1.5)
        loftGroup.addChildNode(floorNode)

        let rug = SCNBox(width: 5.5, height: 0.03, length: 4.0, chamferRadius: 0.02)
        rug.firstMaterial?.diffuse.contents = UIColor(red: 0.18, green: 0.20, blue: 0.28, alpha: 1)
        let rugNode = SCNNode(geometry: rug)
        rugNode.position = SCNVector3(0, 0.015, -2.0)
        loftGroup.addChildNode(rugNode)

        // Moody side walls & ceiling
        let wallMat = SCNMaterial()
        wallMat.diffuse.contents = UIColor(red: 0.12, green: 0.14, blue: 0.21, alpha: 1)
        for x: Float in [-6.8, 6.8] {
            let wall = SCNBox(width: 0.3, height: 5.6, length: 14, chamferRadius: 0)
            wall.materials = [wallMat]
            let n = SCNNode(geometry: wall)
            n.position = SCNVector3(x, 2.8, -1.5)
            loftGroup.addChildNode(n)
        }
        let ceil = SCNBox(width: 14.2, height: 0.25, length: 14.5, chamferRadius: 0)
        ceil.materials = [wallMat]
        let ceilNode = SCNNode(geometry: ceil)
        ceilNode.position = SCNVector3(0, 5.5, -1.5)
        loftGroup.addChildNode(ceilNode)

        // Panoramic skyscraper skyline outside window
        for i in 0..<22 {
            let bx: Float = -22.0 + Float(i) * 2.1
            let bh = Float.random(in: 7.0...18.0)
            let bw = Float.random(in: 1.4...2.4)
            let b = SCNBox(width: CGFloat(bw), height: CGFloat(bh), length: 1.5, chamferRadius: 0)
            b.firstMaterial?.diffuse.contents = UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1)
            let bn = SCNNode(geometry: b)
            bn.position = SCNVector3(bx, bh * 0.5 - 2.0, -24 - Float.random(in: 0...8))
            loftGroup.addChildNode(bn)

            // Glowing city window lights
            for _ in 0..<5 {
                let win = SCNPlane(width: 0.24, height: 0.16)
                win.firstMaterial?.lightingModel = .constant
                win.firstMaterial?.diffuse.contents = Bool.random()
                    ? UIColor(red: 1.0, green: 0.84, blue: 0.56, alpha: 0.9)
                    : UIColor(red: 0.35, green: 0.80, blue: 1.0, alpha: 0.85)
                let wn = SCNNode(geometry: win)
                wn.position = SCNVector3(
                    bn.position.x + Float.random(in: -0.5...0.5),
                    Float.random(in: 1.0...(bh - 1.5)),
                    bn.position.z + 0.78
                )
                loftGroup.addChildNode(wn)
            }
        }

        // Falling rain streaks on window plane
        let dropGeo = SCNBox(width: 0.025, height: 0.36, length: 0.02, chamferRadius: 0)
        dropGeo.firstMaterial?.lightingModel = .constant
        dropGeo.firstMaterial?.diffuse.contents = UIColor(red: 0.62, green: 0.82, blue: 1.0, alpha: 0.45)
        for _ in 0..<48 {
            let d = SCNNode(geometry: dropGeo)
            d.position = SCNVector3(Float.random(in: -6.4...6.4), Float.random(in: 0.4...5.0), -8.1)
            loftGroup.addChildNode(d)
            rainDrops.append(d)
        }

        // Warm amber desk lamp
        let globe = SCNSphere(radius: 0.22)
        globe.firstMaterial?.lightingModel = .constant
        globe.firstMaterial?.diffuse.contents = UIColor(red: 1.0, green: 0.82, blue: 0.56, alpha: 1)
        let gn = SCNNode(geometry: globe)
        gn.position = SCNVector3(-4.2, 1.4, -3.2)
        loftGroup.addChildNode(gn)
    }

    private func buildRooftop() {
        // Rooftop terrace floor & railing
        let floor = SCNBox(width: 14, height: 0.2, length: 12, chamferRadius: 0)
        floor.firstMaterial?.diffuse.contents = UIColor(red: 0.11, green: 0.10, blue: 0.17, alpha: 1)
        floor.firstMaterial?.roughness.contents = 0.45
        let floorNode = SCNNode(geometry: floor)
        floorNode.position = SCNVector3(0, -0.1, -1.5)
        rooftopGroup.addChildNode(floorNode)

        let rail = SCNBox(width: 14, height: 0.08, length: 0.08, chamferRadius: 0.02)
        rail.firstMaterial?.lightingModel = .constant
        rail.firstMaterial?.diffuse.contents = UIColor(red: 0.22, green: 0.90, blue: 0.82, alpha: 0.75)
        let railNode = SCNNode(geometry: rail)
        railNode.position = SCNVector3(0, 1.05, -7.2)
        rooftopGroup.addChildNode(railNode)

        // Neon synthwave skyline towers
        for i in 0..<26 {
            let bx: Float = -26.0 + Float(i) * 2.1
            let bh = Float.random(in: 5.0...17.0)
            let tower = SCNBox(width: 1.6, height: CGFloat(bh), length: 1.6, chamferRadius: 0)
            tower.firstMaterial?.diffuse.contents = UIColor(red: 0.08, green: 0.04, blue: 0.14, alpha: 1)
            let tn = SCNNode(geometry: tower)
            tn.position = SCNVector3(bx, bh * 0.5 - 3.5, -24 - Float.random(in: 0...10))
            rooftopGroup.addChildNode(tn)

            let neon = SCNBox(width: 1.62, height: 0.14, length: 0.08, chamferRadius: 0)
            neon.firstMaterial?.lightingModel = .constant
            neon.firstMaterial?.diffuse.contents = i % 2 == 0
                ? UIColor(red: 1.0, green: 0.28, blue: 0.68, alpha: 0.92)
                : UIColor(red: 0.22, green: 0.92, blue: 0.90, alpha: 0.92)
            let nn = SCNNode(geometry: neon)
            nn.position = SCNVector3(bx, bh - 3.8, tn.position.z + 0.82)
            rooftopGroup.addChildNode(nn)
        }

        // Stars overhead
        let starGeo = SCNSphere(radius: 0.08)
        starGeo.firstMaterial?.lightingModel = .constant
        starGeo.firstMaterial?.diffuse.contents = UIColor(red: 0.95, green: 0.88, blue: 1.0, alpha: 1)
        for _ in 0..<110 {
            let s = SCNNode(geometry: starGeo)
            let theta = Float.random(in: 0...(Float.pi * 2))
            let phi = Float.random(in: 0.15...1.25)
            s.position = SCNVector3(42 * sin(phi) * cos(theta), 42 * cos(phi), 42 * sin(phi) * sin(theta))
            rooftopGroup.addChildNode(s)
        }
    }

    private func buildCampfire() {
        // Forest clearing ground
        let ground = SCNFloor()
        ground.reflectivity = 0.03
        ground.firstMaterial?.diffuse.contents = UIColor(red: 0.09, green: 0.13, blue: 0.09, alpha: 1)
        campfireGroup.addChildNode(SCNNode(geometry: ground))

        // Pine trees ring around clearing
        let trunkMat = SCNMaterial()
        trunkMat.diffuse.contents = UIColor(red: 0.18, green: 0.11, blue: 0.07, alpha: 1)
        let leafMat = SCNMaterial()
        leafMat.diffuse.contents = UIColor(red: 0.06, green: 0.16, blue: 0.10, alpha: 1)
        for i in 0..<26 {
            let angle = Float(i) / 26.0 * Float.pi * 2.0
            let dist = Float.random(in: 9.5...14.5)
            let x = sin(angle) * dist
            let z = -cos(angle) * dist - 2.0
            if abs(x) < 4.5 && z < -4.0 { continue } // leave clear view to movie screen
            let h = Float.random(in: 4.5...8.0)
            let cone = SCNCone(topRadius: 0, bottomRadius: 1.4, height: CGFloat(h))
            cone.materials = [leafMat]
            let cn = SCNNode(geometry: cone)
            cn.position = SCNVector3(x, h * 0.5 + 0.6, z)
            campfireGroup.addChildNode(cn)
        }

        // Campfire stone ring & flames on left-front
        let pitPos = SCNVector3(-2.6, 0.0, -3.2)
        for i in 0..<8 {
            let a = Float(i) / 8.0 * Float.pi * 2.0
            let stone = SCNSphere(radius: 0.18)
            stone.firstMaterial?.diffuse.contents = UIColor(red: 0.25, green: 0.25, blue: 0.27, alpha: 1)
            let sn = SCNNode(geometry: stone)
            sn.position = SCNVector3(pitPos.x + cos(a) * 0.55, 0.12, pitPos.z + sin(a) * 0.55)
            campfireGroup.addChildNode(sn)
        }

        let colors: [UIColor] = [
            UIColor(red: 1.0, green: 0.45, blue: 0.12, alpha: 0.95),
            UIColor(red: 1.0, green: 0.72, blue: 0.22, alpha: 0.95),
            UIColor(red: 1.0, green: 0.90, blue: 0.55, alpha: 0.95),
        ]
        for i in 0..<5 {
            let cone = SCNCone(topRadius: 0, bottomRadius: 0.18, height: 0.72)
            cone.firstMaterial?.lightingModel = .constant
            cone.firstMaterial?.diffuse.contents = colors[i % colors.count]
            let fn = SCNNode(geometry: cone)
            fn.position = SCNVector3(pitPos.x + Float(i - 2) * 0.12, 0.42, pitPos.z)
            campfireGroup.addChildNode(fn)
            campFlames.append(fn)
        }

        let cLight = SCNLight()
        cLight.type = .omni
        cLight.color = UIColor(red: 1.0, green: 0.56, blue: 0.20, alpha: 1)
        cLight.intensity = 1650
        cLight.attenuationEndDistance = 18
        campLightNode.light = cLight
        campLightNode.position = SCNVector3(pitPos.x, 1.0, pitPos.z)
        campfireGroup.addChildNode(campLightNode)

        // Fireflies floating around the clearing
        let ffGeo = SCNSphere(radius: 0.04)
        ffGeo.firstMaterial?.lightingModel = .constant
        ffGeo.firstMaterial?.diffuse.contents = UIColor(red: 0.95, green: 1.0, blue: 0.55, alpha: 0.9)
        for _ in 0..<24 {
            let ff = SCNNode(geometry: ffGeo)
            ff.position = SCNVector3(Float.random(in: -6.5...6.5), Float.random(in: 0.7...2.2), Float.random(in: -6.5...1.0))
            campfireGroup.addChildNode(ff)
            fireflies.append(ff)
        }

        // Stars
        let starGeo = SCNSphere(radius: 0.09)
        starGeo.firstMaterial?.lightingModel = .constant
        starGeo.firstMaterial?.diffuse.contents = UIColor.white
        for _ in 0..<140 {
            let s = SCNNode(geometry: starGeo)
            let theta = Float.random(in: 0...(Float.pi * 2))
            let phi = Float.random(in: 0.12...1.32)
            s.position = SCNVector3(44 * sin(phi) * cos(theta), 44 * cos(phi), 44 * sin(phi) * sin(theta))
            campfireGroup.addChildNode(s)
        }
    }

    private func buildVoid() {
        let floor = SCNFloor()
        floor.reflectivity = 0.18
        floor.firstMaterial?.diffuse.contents = UIColor(red: 0.03, green: 0.03, blue: 0.05, alpha: 1)
        voidGroup.addChildNode(SCNNode(geometry: floor))

        let ring = SCNTorus(ringRadius: 11.5, pipeRadius: 0.04)
        ring.firstMaterial?.lightingModel = .constant
        ring.firstMaterial?.diffuse.contents = UIColor(red: 0.61, green: 0.45, blue: 1.0, alpha: 0.35)
        let rn = SCNNode(geometry: ring)
        rn.position = SCNVector3(0, 0.02, -2)
        voidGroup.addChildNode(rn)
    }

    private static func renderDemoCard() -> UIImage {
        let size = CGSize(width: 1280, height: 720)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let colors = [
                UIColor(red: 0.05, green: 0.07, blue: 0.16, alpha: 1).cgColor,
                UIColor(red: 0.11, green: 0.08, blue: 0.24, alpha: 1).cgColor,
                UIColor(red: 0.05, green: 0.16, blue: 0.22, alpha: 1).cgColor,
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }

            let title = "StarlitVR Native"
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 82, weight: .bold),
                .foregroundColor: UIColor.white,
            ]
            let ts = (title as NSString).size(withAttributes: titleAttrs)
            (title as NSString).draw(at: CGPoint(x: (size.width - ts.width) / 2, y: 245), withAttributes: titleAttrs)

            let sub = "Metal · SceneKit · CoreMotion 120Hz · Trinus VR"
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 32, weight: .medium),
                .foregroundColor: UIColor(red: 0.22, green: 0.90, blue: 0.82, alpha: 0.92),
            ]
            let ss = (sub as NSString).size(withAttributes: subAttrs)
            (sub as NSString).draw(at: CGPoint(x: (size.width - ss.width) / 2, y: 360), withAttributes: subAttrs)

            let hint = "Выбери «ПК» или «Видео с iPhone» в меню ⚙"
            let hAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 26, weight: .regular),
                .foregroundColor: UIColor(white: 0.8, alpha: 0.85),
            ]
            let hs = (hint as NSString).size(withAttributes: hAttrs)
            (hint as NSString).draw(at: CGPoint(x: (size.width - hs.width) / 2, y: 425), withAttributes: hAttrs)
        }
    }
}
