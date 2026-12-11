import AVFoundation
import SwiftUI

/// AVPlayer layer without controls.
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.playerLayer?.player = player
        v.playerLayer?.videoGravity = .resizeAspect
        v.backgroundColor = .black
        return v
    }

    func updateUIView(_ v: LayerView, context: Context) {}
}

/// The video with the skeleton, hand path and ball tracer drawn on top. Taps report video pixels.
struct VideoStage: View {
    @Bindable var model: SessionModel

    private static let bones: [(Joint, Joint)] = [
        (.leftShoulder, .rightShoulder), (.leftHip, .rightHip), (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist), (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
        (.neck, .nose),
    ]

    var body: some View {
        GeometryReader { g in
            let rect = AVMakeRect(aspectRatio: model.videoSize == .zero ? CGSize(width: 9, height: 16) : model.videoSize,
                                  insideRect: CGRect(origin: .zero, size: g.size))
            ZStack {
                PlayerLayerView(player: model.player)
                Canvas { ctx, _ in draw(&ctx, rect) }
                    .allowsHitTesting(false)
                if model.tapMode != .none {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { p in
                            guard rect.contains(p), model.videoSize.width > 0 else { return }
                            let s = model.videoSize.width / rect.width
                            model.handleTap(Pt(x: (p.x - rect.minX) * s, y: (p.y - rect.minY) * s))
                        }
                }
            }
        }
        .background(.black)
    }

    private func draw(_ ctx: inout GraphicsContext, _ rect: CGRect) {
        guard model.videoSize.width > 0 else { return }
        let s = rect.width / model.videoSize.width
        func v(_ p: Pt) -> CGPoint { CGPoint(x: rect.minX + p.x * s, y: rect.minY + p.y * s) }
        let now = model.realTime

        // Hand path from address to finish: white going back, yellow coming down.
        if let f = record.frames, let r = record.report {
            let p = r.phases
            for (range, color) in [(p.address...p.top, Color.white), (p.top...p.finish, Theme.flag)] {
                var path = Path()
                var started = false
                for i in range where f[i].time <= now + 0.001 {
                    guard let h = f[i].hands else { continue }
                    if started { path.addLine(to: v(h)) } else { path.move(to: v(h)); started = true }
                }
                ctx.stroke(path, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }

        if let pose = model.currentPose {
            var path = Path()
            for (a, b) in Self.bones {
                guard let pa = pose[a], let pb = pose[b] else { continue }
                path.move(to: v(pa))
                path.addLine(to: v(pb))
            }
            ctx.stroke(path, with: .color(.green), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            for p in pose.joints.values {
                ctx.fill(Path(ellipseIn: CGRect(x: v(p).x - 3, y: v(p).y - 3, width: 6, height: 6)), with: .color(.white))
            }
        }

        // Ball tracer, drawn up to the current time.
        let trace = model.tapMode == .manualTrace ? model.manualPoints : (record.ballPath ?? [])
        if let ball = record.ball {
            var path = Path()
            path.move(to: v(ball))
            for p in trace where p.time <= now + 0.001 || model.tapMode == .manualTrace { path.addLine(to: v(p.pt)) }
            ctx.stroke(path, with: .color(.red.opacity(0.5)), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            ctx.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            let c = v(ball)
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)), with: .color(Theme.flag), lineWidth: 2)
        }
        if let t = record.target {
            let c = v(t)
            var flag = Path()
            flag.move(to: CGPoint(x: c.x, y: c.y + 14)); flag.addLine(to: CGPoint(x: c.x, y: c.y - 14))
            flag.addLine(to: CGPoint(x: c.x + 12, y: c.y - 9)); flag.addLine(to: CGPoint(x: c.x, y: c.y - 4))
            ctx.stroke(flag, with: .color(Theme.flag), lineWidth: 2.5)
            if let ball = record.ball {
                var line = Path(); line.move(to: v(ball)); line.addLine(to: c)
                ctx.stroke(line, with: .color(Theme.flag.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
            }
        }
    }

    private var record: SessionRecord { model.record }
}
