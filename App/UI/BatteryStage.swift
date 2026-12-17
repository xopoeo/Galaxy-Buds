import SwiftUI

/// A display-only snapshot. Preview data never reaches BluetoothMonitor.
struct StageReading {
    var levels: [BatteryPart:Int]
    var charging: Set<BatteryPart> = []
    var waiting = false
    var stale = false
    var stalled: BatteryPart?

    var status: String {
        if waiting { return "读取中" }
        if stale { return "上次读数" }
        if levels.isEmpty { return "等待连接" }
        if let stalled { return "\(stalled.rawValue)接触待检查" }
        if !charging.isEmpty { return "充电中" }
        switch (levels[.left], levels[.right]) {
        case (.some,.some): return "双耳电量"
        case (.some,nil): return "左耳读数"
        case (nil,.some): return "右耳读数"
        default: return "充电盒读数"
        }
    }
}

struct BatteryStage: View {
    let model: BudsModel
    let reading: StageReading
    let saving: Bool
    let compact: Bool
    let pull: Bool
    let reveal: Int
    let select: (BatteryPart) -> Void
    @Environment(\.dynamicTypeSize) private var size
    @AppStorage("screenMode") private var mode = "system"

    var body: some View {
        let left = reading.levels[.left] != nil
        let right = reading.levels[.right] != nil
        let single = left != right && !reading.stale && !reading.waiting
        let parts = BatteryPart.allCases.filter { !single || $0 == .chargingCase || reading.levels[$0] != nil }
        let stretch = pull
        VStack(spacing: 14) {
            ZStack {
                if mode != "oled" {
                    Ellipse().fill(RadialGradient(colors: [Theme.accent.opacity(0.24),Theme.accent2.opacity(0.07),.clear],
                                                 center: .center, startRadius: 6, endRadius: 136))
                    Ellipse().stroke(Theme.accent2.opacity(0.22), lineWidth: 1)
                        .frame(maxWidth: 235).scaleEffect(y: 0.36).offset(y: 22)
                }
                BudsImage(model: model, height: compact ? 74 : 92)
                    .opacity(reading.levels.isEmpty ? 0.52 : 1)
                    .phaseAnimator([false,true], trigger: reveal) { image, lifted in
                        image.scaleEffect(lifted ? 1.06 : 1).offset(y: lifted ? -6 : 0)
                    } animation: { _ in .easeInOut(duration: 0.4) }
                    .accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach([BatteryPart.left,.right]) { part in
                        Button { select(part) } label: {
                            HStack {
                                if part == .right { Spacer() }
                                Text(part == .left ? "L" : "R")
                                    .font(.caption2.bold()).foregroundStyle(reading.levels[part] == nil ? Color.secondary : Theme.accent2)
                                    .frame(width: 24,height: 24).background(Color.primary.opacity(0.07), in: Circle())
                                if part == .left { Spacer() }
                            }.frame(maxHeight: .infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel(part.rawValue + "详情")
                    }
                }
            }
            .frame(height: compact ? 82 : 114)
            .visualEffect { content, proxy in
                let y = min(100,max(0,proxy.frame(in: .named("homePull")).minY - 64))
                return content.scaleEffect(stretch ? 1 + y/700 : 1)
            }

            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            layout {
                ForEach(parts) { part in
                    Button { select(part) } label: {
                        BatteryRing(title: part.rawValue, symbol: part.icon, value: reading.levels[part],
                            tint: part == .left ? Theme.accent : (part == .right ? Theme.accent2 : Theme.good),
                            charging: !reading.stale && reading.charging.contains(part),
                            waiting: reading.waiting, saving: saving)
                    }.buttonStyle(.plain).accessibilityHint("查看电量详情")
                }
            }.opacity(reading.stale ? 0.65 : 1)
            if single {
                Button(left ? "未读到右耳 · 查看详情" : "未读到左耳 · 查看详情") { select(left ? .right : .left) }
                    .font(.caption)
            }
        }
    }
}

struct SimulatorView: View {
    let model: BudsModel
    @State private var sample = StageReading(levels: [.left:82,.right:76,.chargingCase:55])
    @State private var selected: BatteryPart?
    @AppStorage("lowText18") private var template = ""
    @AppStorage("alertThreshold") private var threshold = 20
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let presets: [(String, StageReading)] = [
        ("双耳", .init(levels:[.left:82,.right:76,.chargingCase:55])),
        ("左耳", .init(levels:[.left:65,.chargingCase:44])),
        ("右耳", .init(levels:[.right:48])),
        ("低电量", .init(levels:[.left:6,.right:14,.chargingCase:3])),
        ("充电中", .init(levels:[.left:52,.right:60,.chargingCase:78],charging:[.left,.right])),
        ("接触异常", .init(levels:[.left:22,.right:81,.chargingCase:38],charging:[.right],stalled:.left)),
        ("已充满", .init(levels:[.left:100,.right:100,.chargingCase:100])),
        ("读取中", .init(levels:[:],waiting:true)),
        ("过期", .init(levels:[.left:32,.right:30],stale:true)),
        ("未连接", .init(levels:[:]))
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Label("模拟预览 · 不保存、不发送通知", systemImage: "testtube.2").font(.footnote).foregroundStyle(Theme.warning)
                VStack {
                    Text(sample.status).font(.headline)
                    BatteryStage(model: model, reading: sample, saving: reduce, compact: false, pull: false, reveal: 0) { selected = $0 }
                    if let selected {
                        let value = sample.levels[selected].map { "\($0)%" } ?? "未读到"
                        Text("模拟 · \(selected.rawValue) \(value)").font(.caption)
                    }
                }.card()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(presets.indices, id: \.self) { i in
                            Button(presets[i].0) { sample = presets[i].1; selected = nil }.buttonStyle(.bordered)
                        }
                    }
                }
                ForEach(BatteryPart.allCases) { part in controls(part) }
            }.padding()
        }.screen().navigationTitle("模拟耳机").navigationBarTitleDisplayMode(.inline)
    }
    private func controls(_ part: BatteryPart) -> some View {
        let value = sample.levels[part]
        return VStack(alignment: .leading) {
            Toggle(part.rawValue, isOn: Binding(get: { sample.levels[part] != nil }, set: { enabled in
                sample.waiting = false; sample.stale = false; sample.stalled = nil
                sample.levels[part] = enabled ? 50 : nil
                sample.charging.remove(part)
            }))
            if let value {
                HStack {
                    Slider(value: Binding(get: { Double(sample.levels[part] ?? 0) }, set: {
                        sample.levels[part] = Int($0); sample.stale = false; sample.stalled = nil
                    }), in: 0...100, step: 1)
                    Text("\(value)%").monospacedDigit().frame(minWidth: 50)
                    Button {
                        if sample.charging.contains(part) { sample.charging.remove(part) }
                        else { sample.charging.insert(part) }
                        sample.stalled = nil; sample.stale = false
                    } label: { Image(systemName: sample.charging.contains(part) ? "bolt.fill" : "bolt").frame(width: 44,height:44) }
                    .accessibilityLabel("切换模拟充电状态")
                }
                if value <= threshold && !sample.charging.contains(part) {
                    Text(LowMessage.render(template, part: part, level: value)).font(.caption).foregroundStyle(Theme.warning)
                }
            }
        }.card(padding: 14)
    }
}
