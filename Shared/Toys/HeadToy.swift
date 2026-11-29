// Head: a simple 3D head wearing AirPods that copies your movement, with live angles, a motion trace and sensor details.
import SwiftUI
import SceneKit
import simd

#if os(iOS)
typealias PlatformColor = UIColor
#else
typealias PlatformColor = NSColor
#endif

final class HeadScene {
    let scene = SCNScene()
    let pivot = SCNNode()
    let camera = SCNNode()

    init() {
        scene.background.contents = PlatformColor(red: 17 / 255, green: 17 / 255, blue: 19 / 255, alpha: 1)

        func matte(_ white: CGFloat, _ rough: CGFloat = 0.85) -> SCNMaterial {
            let m = SCNMaterial()
            m.lightingModel = .physicallyBased
            m.diffuse.contents = PlatformColor(white: white, alpha: 1)
            m.roughness.contents = rough
            m.metalness.contents = 0
            return m
        }
        func node(_ geometry: SCNGeometry, _ material: SCNMaterial, at p: simd_float3, scale s: simd_float3 = simd_float3(1, 1, 1), euler e: simd_float3 = simd_float3(0, 0, 0)) -> SCNNode {
            geometry.firstMaterial = material
            let n = SCNNode(geometry: geometry)
            n.simdPosition = p
            n.simdScale = s
            n.simdEulerAngles = e
            return n
        }

        let skin = matte(0.34)
        let skull = SCNSphere(radius: 0.5)
        skull.segmentCount = 72
        pivot.addChildNode(node(skull, skin, at: simd_float3(0, 0, 0), scale: simd_float3(0.86, 1.08, 1)))
        let nose = SCNSphere(radius: 0.08)
        pivot.addChildNode(node(nose, skin, at: simd_float3(0, -0.07, -0.5), scale: simd_float3(0.75, 0.95, 1.35)))
        for side in [Float(-1), 1] {
            let ear = SCNSphere(radius: 0.12)
            pivot.addChildNode(node(ear, skin, at: simd_float3(side * 0.43, -0.03, 0.04), scale: simd_float3(0.36, 1, 0.68)))
            let white = matte(0.96, 0.35)
            let bud = SCNSphere(radius: 0.062)
            pivot.addChildNode(node(bud, white, at: simd_float3(side * 0.468, -0.05, -0.01), scale: simd_float3(0.8, 1, 1)))
            let stem = SCNCapsule(capRadius: 0.021, height: 0.2)
            pivot.addChildNode(node(stem, white, at: simd_float3(side * 0.485, -0.16, -0.045), euler: simd_float3(-0.32, 0, 0)))
        }
        scene.rootNode.addChildNode(pivot)

        let cloth = matte(0.16)
        let neck = SCNCylinder(radius: 0.2, height: 0.42)
        scene.rootNode.addChildNode(node(neck, skin, at: simd_float3(0, -0.66, 0.05)))
        let shoulders = SCNCapsule(capRadius: 0.21, height: 1.36)
        scene.rootNode.addChildNode(node(shoulders, cloth, at: simd_float3(0, -1.0, 0.06), euler: simd_float3(0, 0, .pi / 2)))

        let key = SCNLight()
        key.type = .directional
        key.intensity = 1100
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.simdEulerAngles = simd_float3(-0.7, 0.6, 0)
        scene.rootNode.addChildNode(keyNode)
        let rim = SCNLight()
        rim.type = .directional
        rim.intensity = 500
        let rimNode = SCNNode()
        rimNode.light = rim
        rimNode.simdEulerAngles = simd_float3(-0.3, -2.3, 0)
        scene.rootNode.addChildNode(rimNode)
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 260
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let lens = SCNCamera()
        lens.fieldOfView = 30
        camera.camera = lens
        setView(mirror: false)
        scene.rootNode.addChildNode(camera)
    }

    func setView(mirror: Bool) {
        camera.simdPosition = mirror ? simd_float3(-0.7, 0.3, -3.3) : simd_float3(1.0, 0.75, 3.2)
        camera.simdLook(at: simd_float3(0, -0.22, 0))
    }

    func apply(_ q: simd_quatd) {
        pivot.simdOrientation = simd_quatf(ix: Float(q.imag.x), iy: Float(q.imag.z), iz: Float(-q.imag.y), r: Float(q.real))
    }
}

#if os(iOS)
struct SceneContainer: UIViewRepresentable {
    let stage: HeadScene

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = stage.scene
        view.pointOfView = stage.camera
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = false
        view.backgroundColor = PlatformColor(red: 17 / 255, green: 17 / 255, blue: 19 / 255, alpha: 1)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {}
}
#else
struct SceneContainer: NSViewRepresentable {
    let stage: HeadScene

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = stage.scene
        view.pointOfView = stage.camera
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = false
        view.backgroundColor = PlatformColor(red: 17 / 255, green: 17 / 255, blue: 19 / 255, alpha: 1)
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {}
}
#endif

struct HeadTrace {
    var yaw: [Double] = []
    var pitch: [Double] = []
    var roll: [Double] = []

    mutating func push(_ s: HeadSample) {
        yaw.append(s.yaw)
        pitch.append(s.pitch)
        roll.append(s.roll)
        if yaw.count > 200 {
            yaw.removeFirst()
            pitch.removeFirst()
            roll.removeFirst()
        }
    }
}

struct HeadToy: View {
    @Environment(AppModel.self) private var app
    @State private var stage = HeadScene()
    @State private var trace = HeadTrace()
    @State private var mirror = false
    @State private var manual = CGSize.zero

    var body: some View {
        let head = app.hub.head
        let s = head.sample
        VStack(spacing: 10) {
            SceneContainer(stage: stage)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 220, maxHeight: 380)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    IconButton(symbol: "scope", size: 32) { head.recenter() }.padding(10)
                }
                .gesture(
                    DragGesture()
                        .onChanged { g in
                            guard head.source != .airpods else { return }
                            head.setManual(yaw: -(manual.width + g.translation.width) / 120, pitch: -(manual.height + g.translation.height) / 160)
                        }
                        .onEnded { g in
                            manual.width += g.translation.width
                            manual.height += g.translation.height
                        }
                )
                .cascade(1)

            HStack(spacing: 10) {
                Readout(label: "Turn", value: s.yaw)
                Readout(label: "Nod", value: s.pitch)
                Readout(label: "Tilt", value: s.roll)
            }
            .cascade(2)

            Canvas { context, size in
                let series: [([Double], Color)] = [(trace.yaw, Theme.accent), (trace.pitch, Theme.ink), (trace.roll, Theme.dim)]
                var mid = Path()
                mid.move(to: CGPoint(x: 0, y: size.height / 2))
                mid.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(mid, with: .color(Theme.line), style: StrokeStyle(lineWidth: 1))
                for (values, color) in series where values.count > 1 {
                    var p = Path()
                    for (i, v) in values.enumerated() {
                        let x = size.width * Double(i) / 199
                        let y = size.height / 2 - max(-1, min(1, v / 1.4)) * size.height * 0.46
                        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(height: 84)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .card(20)
            .cascade(3)

            ScrollView {
                VStack(spacing: 8) {
                    HeadNotice()
                    Row(title: "Update rate") {
                        Text(head.rate > 0 ? String(format: "%.0f Hz", head.rate) : "--").font(.mono(12.5)).foregroundStyle(Theme.dim)
                    }
                    Row(title: "Sensor in use") {
                        Text(head.source == .airpods ? (head.sensor == "default" ? "AirPods" : "\(head.sensor.capitalized) AirPod") : "--")
                            .font(.ui(12.5)).foregroundStyle(Theme.dim)
                    }
                    Row(title: "Rotation speed") {
                        Text(String(format: "%.0f°/s", simd_length(s.rotationRate) * 57.2958)).font(.mono(12.5)).foregroundStyle(Theme.dim)
                    }
                    Row(title: "Mirror view") {
                        Switch(isOn: Binding(get: { mirror }, set: { mirror = $0; stage.setView(mirror: $0) }))
                    }
                }
                .cascade(4)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .onChange(of: s.time) {
            stage.apply(s.orientation)
            trace.push(s)
        }
    }
}

struct Readout: View {
    let label: String
    let value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.ui(11.5)).foregroundStyle(Theme.dim)
            Text(String(format: "%+.0f°", value * 57.2958))
                .font(.mono(24, .medium))
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .card(18)
    }
}
