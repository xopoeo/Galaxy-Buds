import SwiftUI

struct TrialView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @ObservedObject var recorder: TrialRecorder
    @State private var document: DiagnosticFile?
    @State private var exporting = false
    @State private var failed = false
    @State private var replacing = false

    var body: some View {
        List {
            Section("降噪广播对照") {
                Text("戴好双耳，保持播放状态不变。长按耳机切换模式，听到提示后立即点对应标签。每段保持 30 秒，按降噪、环境音、降噪、环境音的顺序交替。能切换到关闭时也可加入两轮。")
                Text("按钮只记录你听到的模式，不会向耳机发送指令。至少三种标记各记录两轮且数据足够后会自动结束，最长 4 分钟。")
                    .font(.footnote).foregroundStyle(.secondary)
                if recorder.running {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        if let trial = recorder.trial {
                            let last = trial.entries.last { $0.event == "mark" }?.ms ?? 0
                            let seconds = max(0, Int(tick.date.timeIntervalSince(trial.started)) - last / 1000)
                            LabeledContent(trial.mode.isEmpty ? "等待标记" : "第 \(trial.round) 段 · \(trial.mode)",
                                           value: "\(seconds) 秒")
                        }
                    }
                    HStack {
                        ForEach(["降噪", "环境音", "关闭"], id: \.self) { label in
                            Button(label) { recorder.mark(label) }.buttonStyle(.bordered)
                        }
                    }
                    Menu("标记其他场景") {
                        ForEach(["开盖", "关盖", "双耳佩戴", "摘下", "仅左耳", "仅右耳", "放入盒内"], id: \.self) { label in
                            Button(label) { recorder.mark(label) }
                        }
                    }
                    Button("结束并分析") { bluetooth.finishTrial() }
                } else {
                    Button("开始采样") {
                        if recorder.trial == nil { bluetooth.startTrial() } else { replacing = true }
                    }.disabled(!bluetooth.canStartTrial)
                    if !bluetooth.canStartTrial {
                        Text("先开盒并在首页刷新到耳机电量，等控制探测结束后再试。").font(.footnote)
                    }
                }
            }
            if recorder.running, let activeTrial = recorder.trial {
                Section("实时广播 · 新帧在上") {
                    LiveFrames(trial: activeTrial)
                    Text("横向滚动查看首帧差分，橙色表示相较上一条同长度广播的变化。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if let trial = recorder.trial {
                Section("最近一次实验") {
                    LabeledContent("采样帧数", value: "\(recorder.count)")
                    LabeledContent("后台采样", value: "\(trial.entries.filter { $0.event == "frame" && $0.background }.count)")
                    if !recorder.running {
                        let masks = trial.candidates
                        Text(masks.isEmpty ? "未找到稳定差异。请检查样本与标记次数，耳机也可能没有广播模式。" :
                             "候选位（需复测）\n" + masks.joined(separator: "、"))
                            .font(.footnote)
                    }
                    Button("导出实验日志") {
                        do {
                            document = DiagnosticFile(data: try recorder.export())
                            exporting = true
                        } catch { failed = true }
                    }
                    if !recorder.running {
                        Button("删除本次实验", role: .destructive) { recorder.clear() }
                    }
                }
                Section("导出范围") {
                    Text("只记录本次实验的时间、系统和应用版本、型号、标记、前后台状态、信号、可连接性、电量原始值和相对首帧的字节差分。没有设备名称、蓝牙标识、原始整帧或位置。")
                        .font(.footnote)
                }
            }
        }
        .screen()
        .navigationTitle("降噪广播实验")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("新实验会替换上次记录，请先导出需要保留的数据。", isPresented: $replacing, titleVisibility: .visible) {
            Button("替换并开始", role: .destructive) { bluetooth.startTrial() }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .plainText,
                      defaultFilename: "Galaxy-Buds-ANC") { result in
            if case .failure = result { failed = true }
        }
        .alert("无法导出实验日志", isPresented: $failed) { Button("好", role: .cancel) {} }
    }
}
