import SwiftUI
import Charts
import CoreBluetooth

final class RadarSignal: ObservableObject {
    @Published private(set) var points: [Int] = []
    private(set) var last = Date.distantPast
    func clear() { last = .distantPast; points = [] }
    func receive(_ value: Int) {
        let now = Date()
        let gap = now.timeIntervalSince(last)
        guard gap >= 0.4, (-110 ... -1).contains(value) else { return }
        if gap > 5 { points = [] }
        last = now
        points = Array((points + [value]).suffix(40))
    }
    var average: Int? {
        let recent = points.suffix(4)
        return recent.isEmpty ? nil : recent.reduce(0,+) / recent.count
    }
    var trend: String {
        guard points.count >= 8, let average else { return "请缓慢移动" }
        let delta = average - points.dropLast(4).suffix(4).reduce(0,+) / 4
        return delta >= 4 ? "信号增强" : (delta <= -4 ? "信号减弱" : "信号平稳")
    }
}

struct RadarView: View {
    @ObservedObject var bt: BluetoothMonitor
    @ObservedObject var signal: RadarSignal
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if bt.finding {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        let level = tick.date.timeIntervalSince(signal.last) < 5 ? signal.average : nil
                        ZStack {
                            ForEach(1...4, id: \.self) { i in
                                Circle().stroke(Theme.accent.opacity(0.35), lineWidth: 1)
                                    .frame(width: CGFloat(i * 54), height: CGFloat(i * 54))
                            }
                            if let level {
                                Circle().fill(Theme.accent2.opacity(0.25))
                                    .frame(width: CGFloat(min(216, max(45, (110 + level) * 3))))
                                    .animation(reduce || bt.saving ? nil : .smooth, value: level)
                            }
                            Image(systemName: "earbuds").font(.largeTitle)
                        }.frame(height: 220)
                        Text(level.map { "\($0) dBm" } ?? "等待目标广播").font(.title.bold()).monospacedDigit()
                        Text(level == nil ? "请打开充电盒" : signal.trend).foregroundStyle(.secondary)
                    }
                    Chart(Array(signal.points.enumerated()), id: \.offset) { item in
                        LineMark(x: .value("采样", item.offset), y: .value("信号", item.element))
                    }.chartYScale(domain: -110...0).chartXAxis(.hidden).frame(height: 100)
                    Button("停止查找") { bt.endFinding() }.buttonStyle(.bordered)
                } else {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 58)).foregroundStyle(Theme.accent)
                    Text(bt.canFind ? "已识别目标耳机" : "请先在首页开盒刷新，等待读取结束。")
                    Button("查找 60 秒") { bt.startFinding() }.buttonStyle(.borderedProminent).disabled(!bt.canFind)
                }
                Text("只匹配本次已识别的耳机广播。数值越接近 0 通常信号越强，遮挡和反射会影响结果。无法判定方向或精确距离，合盖后可能无信号。")
                    .font(.footnote).foregroundStyle(.secondary)
            }.padding()
        }.navigationTitle("近距离查找").screen()
        .sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger: (signal.average ?? -110) > -55) { _, near in bt.finding && near }
        .onDisappear { bt.endFinding() }
    }
}
