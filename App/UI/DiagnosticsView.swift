import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @State private var file: DiagnosticFile?
    @State private var exporting = false
    @State private var exportError = false
    @State private var confirmingClear = false

    private var visibleDevices: [NearbyDevice] {
        bluetooth.devices.filter { $0.target || $0.samsung || bluetooth.captureAll }
            .sorted { lhs, rhs in
                if lhs.target != rhs.target { return lhs.target }
                return (lhs.rssi ?? Int.min) > (rhs.rssi ?? Int.min)
            }
    }

    var body: some View {
        List {
            Section {
                NavigationLink {
                    TrialView(bluetooth: bluetooth, recorder: bluetooth.recorder)
                } label: {
                    Label("降噪广播实验", systemImage: "waveform.badge.magnifyingglass")
                }
            }.listRowBackground(Theme.cardFill)
            probeSection
            exportSection
            Section {
                Toggle("记录所有附近广播", isOn: $bluetooth.captureAll).tint(Theme.accent)
                Button {
                    bluetooth.scanNearby()
                } label: {
                    Label("重新扫描", systemImage: "antenna.radiowaves.left.and.right")
                }
                .disabled(bluetooth.state != .poweredOn)
            } header: {
                Text("扫描")
            } footer: {
                Text("开启后，导出文件也会包含附近其他设备的广播。")
            }
            .listRowBackground(Theme.cardFill)

            devicesSection
            NavigationLink { LogBrowser(bt: bluetooth) } label: {
                Label("搜索与筛选全部日志", systemImage: "line.3.horizontal.decrease.circle")
            }
            eventsSection
        }
        .screen()
        .navigationTitle("蓝牙诊断")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: file, contentType: .plainText,
                      defaultFilename: "Galaxy-Buds-诊断记录") { result in
            if case .failure = result { exportError = true }
        }
        .alert("无法导出诊断记录", isPresented: $exportError) {
            Button("好", role: .cancel) {}
        }
        .confirmationDialog("清除全部诊断记录？", isPresented: $confirmingClear, titleVisibility: .visible) {
            Button("清除记录", role: .destructive) { bluetooth.clearEvents() }
        }
    }

    // MARK: 探测

    private var probeSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text("噪声控制无法使用时，按下面的顺序操作，把导出的文件发给开发者分析：")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("1. 打开充电盒，让耳机和 iPhone 保持蓝牙音频连接。\n2. 点「开始探测」，等待约 40 秒。\n3. 点「导出诊断记录」。")
                    .font(.footnote)
                Button {
                    bluetooth.probeControlChannel()
                } label: {
                    HStack(spacing: 8) {
                        if bluetooth.probing { ProgressView().controlSize(.small).tint(.white) }
                        Text(bluetooth.probing ? "探测中…" : "开始探测")
                    }.frame(maxWidth: .infinity)
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(bluetooth.state != .poweredOn || bluetooth.probing || bluetooth.reading)
                if bluetooth.canControl {
                    Button("发送只读版本查询") { bluetooth.sendVersionQuery() }
                        .buttonStyle(PillButtonStyle())
                }
                if let conclusion = bluetooth.events.last(where: { $0.event == "控制通道探测结论" })?.fields["结论"] {
                    Label(conclusion, systemImage: "stethoscope").font(.footnote).foregroundStyle(Theme.accent2)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("控制通道探测")
        }
        .listRowBackground(Theme.cardFill)
    }

    // MARK: 导出

    private var exportSection: some View {
        Section {
            Button {
                file = DiagnosticFile(data: bluetooth.exportData())
                exporting = true
            } label: {
                Label("导出诊断记录", systemImage: "square.and.arrow.up")
            }
            Button("清除记录", role: .destructive) { confirmingClear = true }
        } header: {
            Text("诊断记录")
        } footer: {
            Text("记录保存在本机，应用退出后仍会保留，常规日志可能包含设备名称、标识和原始广播。分析降噪请优先导出实验日志。")
        }
        .listRowBackground(Theme.cardFill)
    }

    // MARK: 设备和事件

    private var devicesSection: some View {
        Section {
            if visibleDevices.isEmpty {
                Text("暂无候选设备").foregroundStyle(.secondary)
            }
            ForEach(visibleDevices) { device in
                Button {
                    bluetooth.connect(to: device.id)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(device.name).foregroundStyle(.primary)
                        if let detail = device.detail {
                            Text(detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(device.identification + (device.rssi.map { " · \($0) dBm" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(bluetooth.link != .idle || (!device.connectable && !device.target))
            }
            if bluetooth.link == .connected || bluetooth.link == .connecting {
                Button("断开 BLE 连接") { bluetooth.disconnect() }
            }
        } header: {
            Text("附近设备")
        } footer: {
            Text("手机蓝牙设置里的名字来自经典蓝牙扫描，第三方应用拿不到。这里只能看到 BLE 广播，大多数广播不带名字，所以根据厂商和广播类型推断，名字后面的四位是设备标识的末尾。")
        }
        .listRowBackground(Theme.cardFill)
    }

    private var eventsSection: some View {
        Section("最近记录") {
            let broadcastCount = bluetooth.events.lazy.filter { $0.event == "BLE 广播" }.count
            if broadcastCount > 0 {
                NavigationLink {
                    broadcastList(bluetooth.events.filter { $0.event == "BLE 广播" })
                } label: {
                    LabeledContent("BLE 广播", value: "\(broadcastCount) 条")
                }
            }
            ForEach(Array(bluetooth.events.reversed().lazy.filter { $0.event != "BLE 广播" }.prefix(30))) { event in
                NavigationLink {
                    eventDetail(event)
                } label: {
                    LabeledContent {
                        Text(event.time, style: .time)
                    } label: {
                        Label(event.event, systemImage: event.level.symbol).foregroundStyle(event.level.tint)
                    }
                }
            }
        }
        .listRowBackground(Theme.cardFill)
    }

    private func broadcastList(_ broadcasts: [DiagnosticEvent]) -> some View {
        List {
            let groups = Dictionary(grouping: broadcasts, by: \.device)
            ForEach(groups.values.compactMap(\.last).sorted { $0.time > $1.time }) { event in
                DisclosureGroup {
                    ForEach(event.fields.keys.sorted(), id: \.self) { key in
                        detail(key, value: event.fields[key] ?? "")
                    }
                } label: {
                    VStack(alignment: .leading) {
                        Text(event.fields["设备名称"] ?? "未命名设备")
                        Text("\(groups[event.device]?.count ?? 1) 条记录 · \(event.time.formatted(.dateTime.hour().minute().second()))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .screen()
        .navigationTitle("BLE 广播")
    }

    private func eventDetail(_ event: DiagnosticEvent) -> some View {
        List {
            if let device = event.device {
                detail("设备标识", value: device.uuidString)
            }
            ForEach(event.fields.keys.sorted(), id: \.self) { key in
                detail(key, value: event.fields[key] ?? "")
            }
        }
        .screen()
        .navigationTitle(event.event)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detail(_ key: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(key).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
        }
    }
}
