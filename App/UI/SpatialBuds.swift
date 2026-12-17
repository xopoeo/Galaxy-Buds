import SwiftUI
import SceneKit

/// A stylized pair built from solid parts. The camera orbits the shared center.
struct SpatialBuds: View {
    @State private var reset = 0
    private static func model() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor(white: 0.07, alpha: 1)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.position = SCNVector3(0,0.35,6)
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        for sign: Float in [-1,1] {
            let bud = SCNNode()
            bud.position.x = sign * 1.02
            bud.eulerAngles = SCNVector3(-0.22, -sign * 0.52, sign * 0.24)
            scene.rootNode.addChildNode(bud)
            func add(_ shape: SCNGeometry, at p: SCNVector3, shade: CGFloat, gloss: CGFloat = 0.4) -> SCNNode {
                let node = SCNNode(geometry: shape)
                node.position = p
                let finish = SCNMaterial()
                finish.lightingModel = .blinn
                finish.diffuse.contents = UIColor(white: shade, alpha: 1)
                finish.specular.contents = UIColor(white: gloss, alpha: 1)
                shape.materials = [finish]
                bud.addChildNode(node)
                return node
            }
            let shell = add(SCNSphere(radius: 0.78), at: SCNVector3Zero, shade: 0.33)
            shell.scale = SCNVector3(0.87,1.13,0.91)
            let plate = add(SCNBox(width: 1.05, height: 1.28, length: 0.35, chamferRadius: 0.17), at: SCNVector3(0,0,0.55), shade: 0.19)
            plate.eulerAngles.z = sign * 0.14
            let tip = add(SCNTorus(ringRadius: 0.28, pipeRadius: 0.17), at: SCNVector3(-sign*0.34,-0.32,-0.7), shade: 0.15, gloss: 0.1)
            tip.eulerAngles.x = .pi/2
            _ = add(SCNSphere(radius: 0.22), at: SCNVector3(-sign*0.34,-0.32,-0.56), shade: 0.05)
            _ = add(SCNSphere(radius: 0.043), at: SCNVector3(sign*0.26,0.39,0.72), shade: 0.02)
            for x: Float in [-0.14,0.14] {
                let pin = add(SCNSphere(radius: 0.067), at: SCNVector3(x,0.32,-0.65), shade: 0.8)
                pin.geometry?.firstMaterial?.diffuse.contents = UIColor.systemYellow
            }
        }
        return scene
    }
    @State private var scene = SpatialBuds.model()
    var body: some View {
        VStack {
            SceneView(scene: scene, options: [.allowsCameraControl,.autoenablesDefaultLighting], preferredFramesPerSecond: 30)
                .id(reset).clipShape(RoundedRectangle(cornerRadius: 24))
            Text("拖动旋转 · 双指缩放 · 示意模型，仅供展示").font(.caption)
            Button("重置视角") { scene = Self.model(); reset += 1 }
        }.padding().navigationTitle("3D 耳机")
    }
}
