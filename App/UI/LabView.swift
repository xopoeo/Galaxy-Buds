import SwiftUI
import UniformTypeIdentifiers

private struct FrameStrip: View {
    let frame: ModeTrial.Entry
    let prior: ModeTrial.Entry?

    var body: some View {
        let changed = Set(frame.changed(from: prior))
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(String(format: "%.1fs", Double(frame.ms) / 1000))
                Text(frame.mode.isEmpty ? "未标记" : frame.mode).foregroundStyle(Theme.accent2)
                Spacer()
                Text(frame.rssi.map { "\($0) dBm" } ?? "—")
            }
            Text(frame.batteryText)
            if let bytes = frame.delta {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(bytes.indices, id: \.self) { i in
                            VStack(spacing: 1) {
                                Text("\(i)").foregroundStyle(.secondary).font(.caption2)
                                Text(String(format: "%02X", bytes[i]))
                                    .foregroundStyle(changed.contains(i) ? Theme.warning : Color.primary)
                            }.frame(width: 24)
                        }
                    }
                }
            } else { Text("没有可比较的字节").foregroundStyle(.secondary) }
        }.font(.system(.caption, design: .monospaced))
    }
}

struct LiveFrames: View {
    let trial: ModeTrial
    var body: some View {
        let rows = Array(trial.entries.filter { $0.event == "frame" }.suffix(5))
        ForEach(rows.indices.reversed(), id: \.self) { index in
            if index > 0 || rows.count < 5 {
                FrameStrip(frame: rows[index], prior: rows[..<index].last { $0.length == rows[index].length })
            }
        }
    }
}

private struct PlaybackView: View {
    let report: LabReport
    @State private var index = 0
    @State private var playing = false
    @State private var speed = 1
    @State private var offsets = [String]()

    var body: some View {
        let rows = report.trial.entries
        List {
            if rows.indices.contains(index) {
                let row = rows[index]
                Section("回放 · \(index + 1) / \(rows.count)") {
                    if row.event == "frame" {
                        FrameStrip(frame: row, prior: rows[..<index].last { $0.event == "frame" && $0.length == row.length })
                        Text("长度 \(row.length ?? 0) 字节 · \(row.background ? "后台" : "前台") · \(row.connectable.map { $0 ? "可连接" : "不可连接" } ?? "未知")")
                            .font(.caption)
                    } else {
                        Text("\(row.ms) ms · \(row.event) · \(row.mode)")
                    }
                    if rows.count > 1 {
                        Slider(value: Binding(get: { Double(index) }, set: { playing = false; index = Int($0) }),
                               in: 0...Double(rows.count - 1), step: 1)
                        HStack {
                            Button("上一条") { playing = false; index = max(0, index - 1) }.disabled(index == 0)
                            Spacer()
                            Button(playing ? "暂停" : "播放") {
                                if index == rows.count - 1 { index = 0 }
                                playing.toggle()
                            }
                            Spacer()
                            Button("下一条") { playing = false; index = min(index + 1, rows.count - 1) }
                                .disabled(index == rows.count - 1)
                        }.buttonStyle(.bordered)
                        Picker("速度", selection: $speed) {
                            ForEach([1, 2, 4, 8], id: \.self) { Text("\($0)×").tag($0) }
                        }.pickerStyle(.segmented)
                    }
                }
                Section("标记时间线") {
                    ForEach(rows.indices.filter { rows[$0].event == "mark" }, id: \.self) { i in
                        Button("\(rows[i].mode) · \(rows[i].ms / 1000) 秒") { playing = false; index = i }
                    }
                }
                Section("反复变化的字节") {
                    if offsets.isEmpty { Text("暂无重复变化") }
                    ForEach(offsets, id: \.self) { Text($0).monospacedDigit() }
                    Text("格式为帧长 [从零开始的偏移]。只比较相同长度的相邻有效帧。").font(.caption)
                }
                Section("重新分析") {
                    Text(report.candidateMasks.isEmpty ? "没有稳定候选位" : report.candidateMasks.joined(separator: "、"))
                    Text("字节是相对首帧的异或值，橙色标出与上一条同长度广播的差异。电量由独立保留的电量区重算。回放不会影响真实读数。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else { Text("日志中没有事件。") }
        }
        .navigationTitle("实验回放")
        .task { offsets = report.frequentOffsets() }
        .task(id: "\(playing)-\(speed)-\(index)") {
            guard playing, rows.indices.contains(index + 1) else { return }
            let i = index
            let delay = max(40, (rows[i + 1].ms - rows[i].ms) / speed)
            do { try await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000) } catch { return }
            guard playing, !Task.isCancelled, index == i else { return }
            index += 1
            if index == rows.count - 1 { playing = false }
        }
    }
}

struct LabView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @ObservedObject var recorder: TrialRecorder
    @State private var importing = false
    @State private var reports: [LabReport] = []
    @State private var error = ""

    var body: some View {
        List {
            Section("现场采样") {
                NavigationLink {
                    TrialView(bluetooth: bluetooth, recorder: recorder)
                } label: { Label("降噪与场景实验", systemImage: "waveform") }
                if let trial = recorder.trial, !recorder.running {
                    NavigationLink("回放本机最近一次实验") { PlaybackView(report: LabReport(trial)) }
                }
            }
            Section {
                Text("本机自动保留最近 12 次已结束的有效实验。点选加入对比，左滑删除归档。").font(.caption)
                if !recorder.archiveError.isEmpty { Text(recorder.archiveError) }
                ForEach(recorder.archive, id: \.self) { url in
                    let seconds = Double(url.deletingPathExtension().lastPathComponent) ?? 0
                    Button(Date(timeIntervalSince1970: seconds).formatted()) {
                        do {
                            let item = try LabReport.read(Data(contentsOf: url))
                            if !reports.contains(where: { $0.trial.started == item.trial.started }) { reports.append(item) }
                            error = ""
                        } catch { self.error = "归档读取失败" }
                    }.disabled(reports.count >= 4)
                    .swipeActions { Button("删除", role: .destructive) { recorder.removeSaved(url) } }
                }
            } header: { Text("本机归档") }
            Section {
                Button("导入实验日志") { importing = true }.disabled(reports.count >= 4)
                if !error.isEmpty { Text(error).foregroundStyle(Theme.warning).font(.footnote) }
                ForEach(reports.indices, id: \.self) { i in
                    let report = reports[i]
                    NavigationLink {
                        PlaybackView(report: report)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(report.trial.started.formatted())
                            Text("\(report.trial.model) · \(report.trial.frames) 帧").font(.caption)
                        }
                    }
                }
                if reports.count >= 2 {
                    let masks = LabReport.common(reports)
                    Text(LabReport.repeatScore(reports)).font(.footnote)
                    Text(masks.isEmpty ? "没有共同候选位，请检查型号和标记集合是否一致。" :
                         "共同候选位（需要复测）\n" + masks.joined(separator: "、"))
                        .font(.footnote)
                    ShareLink(item: comparison(masks)) { Label("分享对比报告", systemImage: "square.and.arrow.up") }
                }
                if !reports.isEmpty { Button("移除导入的日志") { reports = []; error = "" } }
            } header: {
                Text("离线回放与对比")
            } footer: {
                Text("选择「导出实验日志」生成的 TXT 或 JSON 文件。最多 4 份，每份不超过 4 MB。仅在本页保留，比较同型号、同标记集合的重复变化。")
            }
        }
        .navigationTitle("蓝牙实验室")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .json], allowsMultipleSelection: true) { result in
            do {
                var next = reports
                for url in try result.get() {
                    guard next.count < 4 else { throw CocoaError(.fileReadTooLarge) }
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    let report = try LabReport.read(handle.read(upToCount: LabReport.limit + 1) ?? Data())
                    if !next.contains(where: { $0.trial.started == report.trial.started }) { next.append(report) }
                }
                reports = next
                error = ""
            } catch {
                self.error = "请检查实验文件格式、数量和大小。常规诊断日志不支持回放。"
            }
        }
    }

    private func comparison(_ masks: [String]) -> String {
        let rows = reports.enumerated().map { i, r in "实验 \(i+1) · \(r.trial.frames) 帧 · \(r.candidateMasks.joined(separator: " "))" }
        return (["Galaxy Buds 实验对照", LabReport.repeatScore(reports)] + rows + ["共同候选位 " + (masks.isEmpty ? "无" : masks.joined(separator: " "))]).joined(separator: "\n")
    }
}
