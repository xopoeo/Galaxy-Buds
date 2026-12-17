import SwiftUI
import Charts
import Darwin
import UniformTypeIdentifiers

extension LogLevel {
    var tint: Color {
        switch self {
        case .debug: return .secondary
        case .info: return Theme.accent2
        case .warning: return Theme.warning
        case .error: return Theme.danger
        }
    }
    var symbol: String {
        switch self {
        case .debug: return "ant"
        case .info: return "info.circle"
        case .warning: return "exclamationmark.triangle"
        case .error: return "xmark.octagon"
        }
    }
}

struct LogBrowser: View {
    @ObservedObject var bt: BluetoothMonitor
    @State private var query = ""
    @State private var level: LogLevel?
    @State private var span = 0
    @State private var file: DiagnosticFile?
    @State private var exporting = false
    @State private var failed = false

    var body: some View {
        let now = Date()
        let rows = bt.events.filter {
            (level == nil || $0.level == level) &&
            (span == 0 || now.timeIntervalSince($0.time) <= Double(span)) && $0.matches(query)
        }
        List {
            Section {
                Picker("级别", selection: $level) {
                    Text("全部").tag(nil as LogLevel?)
                    ForEach(LogLevel.allCases) { item in
                        Label(item.rawValue, systemImage: item.symbol).tag(Optional(item))
                    }
                }
                Picker("时间", selection: $span) {
                    Text("全部").tag(0)
                    Text("5 分钟").tag(300)
                    Text("1 小时").tag(3600)
                    Text("24 小时").tag(86400)
                }.pickerStyle(.segmented)
                Button("导出筛选结果 · \(rows.count) 条") {
                    do {
                        file = DiagnosticFile(data: try DiagnosticEvent.export(rows))
                        exporting = true
                    } catch { failed = true }
                }.disabled(rows.isEmpty)
            } footer: { Text("保留最近 100 条，级别按事件及错误字段推断。可能包含蓝牙标识和原始广播，分享前请检查。") }
            if rows.isEmpty { Text("没有匹配记录").foregroundStyle(.secondary) }
            ForEach(rows.reversed()) { event in
                DisclosureGroup {
                    if let id = event.device { Text(id.uuidString).textSelection(.enabled) }
                    ForEach(event.fields.keys.sorted(), id: \.self) { key in
                        VStack(alignment: .leading) {
                            Text(key).font(.caption).foregroundStyle(.secondary)
                            Text(event.fields[key] ?? "").font(.caption.monospaced()).textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(event.event, systemImage: event.level.symbol).foregroundStyle(event.level.tint)
                        Text(event.level.rawValue + " · " + event.time.formatted(date: .numeric, time: .standard))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.navigationTitle("日志搜索")
        .searchable(text: $query, prompt: "事件、时间、设备或字段")
        .fileExporter(isPresented: $exporting, document: file, contentType: .plainText, defaultFilename: "Buds-filtered.txt") {
            if case .failure = $0 { failed = true }
        }
        .alert("无法导出日志", isPresented: $failed) { Button("好") {} }
    }
}

private struct MeterPoint: Identifiable {
    let id = UUID()
    let date = Date()
    let callbacks: Double
    let frames: Double
}

struct PerformanceView: View {
    @ObservedObject var bt: BluetoothMonitor
    @Environment(\.scenePhase) private var phase
    @State private var samples: [MeterPoint] = []
    @State private var memory: Double?
    @State private var paused = false

    private func footprint() -> Double? {
        var info = task_vm_info_data_t()
        let size = MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride
        var count = mach_msg_type_number_t(size)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: size) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1048576 : nil
    }

    var body: some View {
        let running = phase == .active && !paused
        List {
            Section("当前进程") {
                LabeledContent("内存占用", value: memory.map { String(format: "%.1f MiB", $0) } ?? "—")
                LabeledContent("扫描次数", value: "\(bt.scanCount)")
                LabeledContent("累计扫描", value: "\(Int(bt.scanSeconds)) 秒")
                LabeledContent("蓝牙回调", value: "\(bt.callbackTotal)")
                LabeledContent("处理电量帧", value: "\(bt.processedTotal)")
                LabeledContent("当前状态", value: bt.scanning ? "扫描中" : "空闲")
            }
            Section("实时速率 · 最近 60 秒") {
                if let last = samples.last {
                    LabeledContent("蓝牙回调 / 秒", value: String(format: "%.1f", last.callbacks))
                    LabeledContent("处理电量帧 / 秒", value: String(format: "%.1f", last.frames))
                }
                Chart(samples) { point in
                    LineMark(x: .value("时间", point.date), y: .value("每秒",point.callbacks))
                        .foregroundStyle(by: .value("类型","回调"))
                    LineMark(x: .value("时间", point.date), y: .value("每秒",point.frames))
                        .foregroundStyle(by: .value("类型","电量帧"))
                }.frame(height: 160)
                Button(paused ? "继续采样" : "暂停采样") { paused.toggle() }
                Text("仅在本页前台每 2 秒采样，离开即停止，不会额外启动扫描。回调含附近其他设备，电量帧仅计实际处理的读数。").font(.caption)
            }
            NavigationLink("日志搜索") { LogBrowser(bt: bt) }
        }
        .navigationTitle("性能监控")
        .task(id: running) {
            guard running else { return }
            var before = (bt.callbackTotal, bt.processedTotal, ProcessInfo.processInfo.systemUptime)
            samples.removeAll()
            memory = footprint()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                let after = (bt.callbackTotal, bt.processedTotal, ProcessInfo.processInfo.systemUptime)
                let elapsed = max(0.01, after.2 - before.2)
                samples.append(MeterPoint(callbacks: Double(after.0 - before.0) / elapsed,
                                          frames: Double(after.1 - before.1) / elapsed))
                samples.removeAll { $0.date.timeIntervalSinceNow < -60 }
                memory = footprint()
                before = after
            }
        }
    }
}
