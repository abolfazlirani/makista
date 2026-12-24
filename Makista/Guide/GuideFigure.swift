import AppKit
import SceneKit

/// What Makista is doing.
enum GuideMood: Equatable { case calm, happy, pointing, thinking, asleep }

/// Makista in three dimensions: a pebble with two eyes and a sprout, built here from its outline so it is sharp at any size.
@MainActor final class GuideFigure {
    let scene = SCNScene()
    /// Stands on the ground at zero; everything that moves the whole figure is done to it.
    private let body = SCNNode()
    private let sprout = SCNNode()
    private var eyes: [SCNNode] = []
    private(set) var mood = GuideMood.calm

    /// Half the width at each height, measured from the logo, where the figure is 453 units tall.
    private static let outline: [(y: Double, r: Double)] = [
        (0, 0), (0, 120), (1, 205), (6, 240), (20, 266), (50, 290), (100, 302), (143, 304), (200, 298), (257, 281), (310, 253), (350, 223),
        (400, 166), (430, 108), (447, 54), (453, 0)]
    private static let unit = 1.0 / 304, depth = 0.86

    init() {
        let cream = Self.material(NSColor(srgbRed: 0.955, green: 0.875, blue: 0.735, alpha: 1), roughness: 0.82)
        let saffron = Self.material(NSColor(srgbRed: 0.96, green: 0.58, blue: 0.06, alpha: 1), roughness: 0.7)
        let ink = Self.material(NSColor(srgbRed: 0.02, green: 0.03, blue: 0.02, alpha: 1), roughness: 0.28)

        body.addChildNode(SCNNode(geometry: Self.pebble(cream)))
        sprout.geometry = Self.sprout(saffron)
        // It bends from where it grows.
        sprout.position = SCNVector3(0, 441 * Self.unit, 0)
        body.addChildNode(sprout)
        for side in [-1.0, 1.0] {
            let ball = SCNSphere(radius: 43 * Self.unit); ball.segmentCount = 48; ball.materials = [ink]
            let eye = SCNNode(geometry: ball), at = Self.surface(x: side * 145, y: 257)
            eye.position = at.point + SCNVector3(at.normal.x * 0.01, at.normal.y * 0.01, at.normal.z * 0.01)
            // Mostly forwards, or from the front they would look like slits.
            let facing = SCNVector3(at.normal.x * 0.75, at.normal.y * 0.75, at.normal.z + 0.2).normalized
            eye.look(at: at.point + facing, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, 1))
            eye.scale = SCNVector3(1, 1, 0.42)
            body.addChildNode(eye); eyes.append(eye)
        }
        scene.rootNode.addChildNode(body)
        light()
    }

    #if DEBUG
    /// How far the eyes are open.
    var testEyes: CGFloat { eyes[0].scale.y }
    var testHeight: CGFloat { body.position.y }
    #endif

    // MARK: Shape

    private static func material(_ color: NSColor, roughness: Double) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = color; m.roughness.contents = roughness; m.metalness.contents = 0.0
        return m
    }

    /// The outline as a smooth curve through its points.
    private static let curve: [(y: Double, r: Double)] = {
        let p = outline
        var out: [(Double, Double)] = []
        for i in 0..<p.count - 1 {
            let a = p[max(0, i - 1)], b = p[i], c = p[i + 1], d = p[min(p.count - 1, i + 2)]
            for s in 0..<8 {
                let t = Double(s) / 8, t2 = t * t, t3 = t2 * t
                func mix(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { 0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (3 * b - a - 3 * c + d) * t3) }
                out.append((max(0, mix(a.y, b.y, c.y, d.y)), max(0, mix(a.r, b.r, c.r, d.r))))
            }
        }
        return out + [(p.last!.y, 0)]
    }()

    private static func pebble(_ material: SCNMaterial) -> SCNGeometry {
        let turns = 96, rows = curve.count
        var points: [SCNVector3] = [], normals: [SCNVector3] = [], faces: [Int32] = []
        for (i, p) in curve.enumerated() {
            let a = curve[max(0, i - 1)], b = curve[min(rows - 1, i + 1)]
            // Across the outline's own direction, outwards.
            var ny = -(b.r - a.r), nr = b.y - a.y
            let size = max(hypot(ny, nr), 1e-6); ny /= size; nr /= size
            for k in 0...turns {
                let angle = Double(k) / Double(turns) * 2 * .pi, x = cos(angle), z = sin(angle)
                points.append(SCNVector3(p.r * unit * x, p.y * unit, p.r * unit * z * depth))
                let n = SCNVector3(nr * x, ny, nr * z / depth)
                normals.append(n.normalized)
            }
        }
        let w = turns + 1
        for i in 0..<rows - 1 { for k in 0..<turns {
            let a = Int32(i * w + k), b = Int32(i * w + k + 1), c = Int32((i + 1) * w + k), d = Int32((i + 1) * w + k + 1)
            faces += [a, c, b, b, c, d]
        } }
        return geometry(points, normals, faces, material)
    }

    /// A tube along a bend, a little thicker at its foot, closed with a round end.
    private static func sprout(_ material: SCNMaterial) -> SCNGeometry {
        func center(_ t: Double) -> (Double, Double) {
            // A curve through the logo's sprout: up from the pebble, then over to the right.
            let p = [(0.0, -10.0), (2.0, 74.0), (42.0, 104.0), (102.0, 101.0)], s = 1 - t
            let a = s * s * s, b = 3 * s * s * t, c = 3 * s * t * t, d = t * t * t
            return (a * p[0].0 + b * p[1].0 + c * p[2].0 + d * p[3].0, a * p[0].1 + b * p[1].1 + c * p[2].1 + d * p[3].1)
        }
        let around = 40, along = 40, cap = 14
        var points: [SCNVector3] = [], normals: [SCNVector3] = [], faces: [Int32] = []
        func ring(_ c: (Double, Double), _ dir: (Double, Double), _ radius: Double, _ lean: Double) {
            // The bend lies in the plane of the screen, so one side vector always points at the viewer.
            let side = (-dir.1, dir.0)
            for k in 0...around {
                let a = Double(k) / Double(around) * 2 * .pi, u = cos(a), v = sin(a)
                points.append(SCNVector3((c.0 + side.0 * u * radius) * unit, (c.1 + side.1 * u * radius) * unit, v * radius * unit))
                let flat = cos(lean), tip = sin(lean)
                normals.append(SCNVector3(side.0 * u * flat + dir.0 * tip, side.1 * u * flat + dir.1 * tip, v * flat).normalized)
            }
        }
        var last = (1.0, 0.0), rings = 0
        for i in 0...along {
            let t = Double(i) / Double(along), c = center(t), n = center(min(1, t + 0.01)), m = center(max(0, t - 0.01))
            let d = (n.0 - m.0, n.1 - m.1), size = max(hypot(d.0, d.1), 1e-6)
            last = (d.0 / size, d.1 / size)
            ring(c, last, 36, 0); rings += 1
        }
        let end = center(1)
        for i in 1...cap {
            let lean = Double(i) / Double(cap) * .pi / 2
            ring((end.0 + last.0 * 36 * sin(lean), end.1 + last.1 * 36 * sin(lean)), last, 36 * cos(lean), lean); rings += 1
        }
        let w = around + 1
        for i in 0..<rings - 1 { for k in 0..<around {
            let a = Int32(i * w + k), b = Int32(i * w + k + 1), c = Int32((i + 1) * w + k), d = Int32((i + 1) * w + k + 1)
            faces += [a, b, c, b, d, c]
        } }
        return geometry(points, normals, faces, material)
    }

    private static func geometry(_ points: [SCNVector3], _ normals: [SCNVector3], _ faces: [Int32], _ material: SCNMaterial) -> SCNGeometry {
        material.isDoubleSided = true
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals)], elements: [SCNGeometryElement(indices: faces, primitiveType: .triangles)])
        g.materials = [material]
        return g
    }

    /// The point of the pebble's front that is seen at a place in the logo, and which way it faces.
    private static func surface(x: Double, y: Double) -> (point: SCNVector3, normal: SCNVector3) {
        let i = curve.lastIndex { $0.y <= y && $0.r > 0 } ?? 0, a = curve[i], b = curve[min(curve.count - 1, i + 1)]
        let r = a.r + (b.r - a.r) * (y - a.y) / max(b.y - a.y, 1e-6), z = sqrt(max(0, r * r - x * x))
        let slope = -(b.r - a.r) / max(b.y - a.y, 1e-6)
        return (SCNVector3(x * unit, y * unit, z * unit * depth), SCNVector3(x / r, slope, z / r / depth).normalized)
    }

    /// The same outline in one colour for the menu bar, which tints it to suit.
    static func silhouette(_ size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { area in
            let scale = area.width * 0.94 / 608, foot = area.height * 0.06
            func at(_ x: Double, _ y: Double) -> NSPoint { NSPoint(x: area.midX + x * scale, y: foot + y * scale) }
            let shape = NSBezierPath()
            shape.move(to: at(0, 0))
            for p in curve { shape.line(to: at(p.r, p.y)) }
            for p in curve.reversed() { shape.line(to: at(-p.r, p.y)) }
            shape.close()
            // Eyes a little larger than life, or they would close up at this size.
            for side in [-1.0, 1.0] { shape.append(NSBezierPath(ovalIn: NSRect(x: at(side * 145, 0).x - 58 * scale, y: at(0, 247).y - 58 * scale, width: 116 * scale, height: 116 * scale))) }
            shape.windingRule = .evenOdd
            NSColor.black.setFill(); shape.fill()
            let sprout = NSBezierPath()
            sprout.move(to: at(0, 440)); sprout.curve(to: at(102, 542), controlPoint1: at(2, 515), controlPoint2: at(42, 545))
            sprout.lineWidth = 72 * scale; sprout.lineCapStyle = .round; NSColor.black.setStroke(); sprout.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: Light

    private func light() {
        func lamp(_ type: SCNLight.LightType, _ power: CGFloat, _ color: NSColor, from: SCNVector3) {
            let node = SCNNode(), light = SCNLight()
            light.type = type; light.intensity = power; light.color = color
            node.light = light; node.position = from
            node.look(at: SCNVector3(0, 0.6, 0))
            scene.rootNode.addChildNode(node)
        }
        lamp(.directional, 430, NSColor(srgbRed: 1, green: 0.97, blue: 0.92, alpha: 1), from: SCNVector3(-1.6, 3.2, 3))
        lamp(.directional, 90, NSColor(srgbRed: 0.8, green: 0.9, blue: 1, alpha: 1), from: SCNVector3(2.6, 1.2, 1.6))
        lamp(.ambient, 230, NSColor(srgbRed: 1, green: 0.96, blue: 0.9, alpha: 1), from: SCNVector3(0, 3, 0))
        // Reflections of a plain bright room, or the dark eyes would look like holes.
        scene.lightingEnvironment.contents = NSImage(size: NSSize(width: 64, height: 32), flipped: false) { r in
            NSGradient(starting: NSColor(white: 0.32, alpha: 1), ending: NSColor(white: 0.98, alpha: 1))?.draw(in: r, angle: 90); return true
        }
        scene.lightingEnvironment.intensity = 0.62
        let camera = SCNNode(); camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 24; camera.camera?.zNear = 0.1
        camera.position = SCNVector3(0, 1.0, 6.4); camera.look(at: SCNVector3(0, 0.88, 0))
        camera.name = "camera"
        scene.rootNode.addChildNode(camera)

        let shadow = SCNPlane(width: 2.7, height: 2.1), node = SCNNode(geometry: shadow)
        shadow.firstMaterial?.lightingModel = .constant
        shadow.firstMaterial?.diffuse.contents = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { r in
            NSGradient(colors: [NSColor(white: 0, alpha: 0.55), NSColor(white: 0, alpha: 0.34), NSColor(white: 0, alpha: 0)], atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)?
                .draw(fromCenter: NSPoint(x: r.midX, y: r.midY), radius: 0, toCenter: NSPoint(x: r.midX, y: r.midY), radius: r.width / 2, options: []); return true
        }
        shadow.firstMaterial?.writesToDepthBuffer = false
        node.eulerAngles.x = -.pi / 2; node.position.y = 0.002; node.renderingOrder = -1
        scene.rootNode.addChildNode(node)
    }

    // MARK: Life

    /// Turns the face a little towards a point: -1...1 across and up.
    func look(_ x: Double, _ y: Double) {
        guard mood != .asleep else { return }
        SCNTransaction.begin(); SCNTransaction.animationDuration = 0.35
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
        body.eulerAngles = SCNVector3(-max(-1, min(1, y)) * 0.14, max(-1, min(1, x)) * 0.36, 0)
        SCNTransaction.commit()
    }

    func blink() {
        guard mood != .asleep, mood != .happy else { return }
        for eye in eyes { eye.runAction(.sequence([lid(0.08, 0.07), lid(1, 0.11)]), forKey: "lid") }
    }
    private func lid(_ open: Double, _ time: Double) -> SCNAction { Self.change(time, from: { $0.scale.y }, to: { $0.scale.y = $1 }, reaching: { CGFloat(open) }) }

    /// Carries a value from what it is when the action begins to where it should end.
    /// SceneKit calls these on its own drawing thread, so nothing in them may belong to the main actor.
    nonisolated private static func change(_ time: Double, from read: @escaping @Sendable (SCNNode) -> CGFloat, to write: @escaping @Sendable (SCNNode, CGFloat) -> Void,
                                           reaching end: @escaping @Sendable () -> CGFloat) -> SCNAction {
        final class Start: @unchecked Sendable { var value: CGFloat?; var last: CGFloat = .infinity }
        let start = Start()
        return .customAction(duration: time) { @Sendable node, passed in
            // Time going back means the action is being repeated.
            if start.value == nil || passed < start.last { start.value = read(node) }
            start.last = passed
            let from = start.value ?? read(node), share = time > 0 ? min(1, passed / CGFloat(time)) : 1
            write(node, from + (end() - from) * share)
        }
    }

    func set(_ new: GuideMood, still: Bool = false) {
        guard new != mood else { return }
        mood = new
        body.removeAllActions(); sprout.removeAllActions()
        let slow = still ? 0 : 0.3
        // A jump brings itself back to the ground.
        if still || (new != .happy && new != .pointing) { body.runAction(.group([.move(to: SCNVector3Zero, duration: slow), .scale(to: 1, duration: slow)])) }
        for eye in eyes { eye.runAction(lid(new == .asleep ? 0.1 : new == .happy ? 0.55 : new == .thinking ? 0.75 : 1, slow), forKey: "lid") }
        guard !still else { return }
        switch new {
        case .happy: hop(2)
        case .pointing: hop(1); sprout.runAction(.repeat(.sequence([bend(-0.45, 0.28), bend(0, 0.28)]), count: 3))
        case .thinking: sprout.runAction(.sequence([bend(0.35, 0.5), .wait(duration: 0.8), bend(0, 0.5)]))
        case .asleep: sprout.runAction(bend(-0.6, 0.9)); body.runAction(.rotateTo(x: 0.12, y: 0, z: 0, duration: 0.9))
        case .calm: sprout.runAction(bend(0, 0.5))
        }
    }
    private func bend(_ angle: CGFloat, _ time: Double) -> SCNAction { let a = SCNAction.rotateTo(x: 0, y: 0, z: angle, duration: time); a.timingMode = .easeInEaseOut; return a }

    /// A soft jump: it gathers itself, leaves the ground and settles.
    func hop(_ times: Int = 1) {
        // Flatter is wider, as with anything soft.
        func shape(_ y: CGFloat, _ time: Double) -> SCNAction { Self.change(time, from: { $0.scale.y }, to: { let side = 1 / sqrt(max($1, 0.2)); $0.scale = SCNVector3(side, $1, side) }, reaching: { y }) }
        let up = SCNAction.move(to: SCNVector3(0, 0.28, 0), duration: 0.17), down = SCNAction.move(to: SCNVector3Zero, duration: 0.17)
        up.timingMode = .easeOut; down.timingMode = .easeIn
        let one = SCNAction.sequence([shape(0.86, 0.11), .group([shape(1.07, 0.12), up]), down, shape(0.9, 0.07), shape(1, 0.14)])
        body.runAction(.repeat(one, count: times), forKey: "hop")
        sprout.runAction(.repeat(.sequence([bend(0.22, 0.2), bend(-0.18, 0.2), bend(0, 0.2)]), count: times), forKey: "sway")
    }

    /// One slow breath, now and then, so it never looks like a picture.
    func breathe() {
        guard mood == .calm || mood == .asleep, body.action(forKey: "hop") == nil else { return }
        let grow = SCNAction.scale(to: 1.018, duration: 1.3), back = SCNAction.scale(to: 1, duration: 1.5)
        grow.timingMode = .easeInEaseOut; back.timingMode = .easeInEaseOut
        body.runAction(.sequence([grow, back]), forKey: "breath")
    }

    /// A picture of it, for the icon, the banner and the checks.
    func picture(_ size: CGSize) -> NSImage? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let renderer = SCNRenderer(device: device)
        renderer.scene = scene; renderer.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
        return renderer.snapshot(atTime: CACurrentMediaTime(), with: size, antialiasingMode: .multisampling4X)
    }
}

private extension SCNVector3 {
    static func + (a: SCNVector3, b: SCNVector3) -> SCNVector3 { SCNVector3(a.x + b.x, a.y + b.y, a.z + b.z) }
    var normalized: SCNVector3 { let l = max(sqrt(x * x + y * y + z * z), 1e-9); return SCNVector3(x / l, y / l, z / l) }
}
