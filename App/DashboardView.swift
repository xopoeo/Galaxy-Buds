import CoreBluetooth
import AVFoundation
import Combine
import SwiftUI
import UIKit

struct DashboardView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var textSize
    private var accent: Color { scheme == .dark ? .mint : Color(red: 0.02, green: 0.38, blue: 0.41) }

    var body: some View {
        TabView {
            overview.tabItem { Label("耳机", systemImage: "earbuds") }
            NavigationStack {
                ScrollView { soundPanel.padding(19) }
                    .background(backdrop)
                    .navigationTitle("噪声控制")
            }.tabItem { Label("控制", systemImage: "waveform") }
            DiagnosticsView(bluetooth: bluetooth)
                .tabItem { Label("诊断", systemImage: "waveform.path.ecg") }
            NavigationStack {
                settings
            }.tabItem { Label("设置", systemImage: "gearshape") }
        }
        .tint(accent)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            bluetooth.updateAudioRoute()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { bluetooth.resume() }
            if phase == .background { bluetooth.pause() }
        }
    }

    private var overview: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Galaxy Buds FE").font(.largeTitle.bold())
                            HStack(spacing: 7) {
                                Circle().fill(bluetooth.levels.isEmpty ? Color.secondary : accent).frame(width: 7)
                                Text(bluetooth.state == .poweredOn ? bluetooth.connectionSummary : bluetooth.radioStatus)
                                if bluetooth.scanning || bluetooth.reading { ProgressView().controlSize(.small) }
                            }.font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }.padding(.horizontal, 6)
                    VStack(spacing: 18) {
                        Image("BudsFE")
                            .resizable().scaledToFit()
                            .frame(maxWidth: 235, maxHeight: 142)
                            .padding(.vertical, 8)
                            .accessibilityHidden(true)
                        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 10))
                        layout {
                            ForEach(BatteryPart.allCases) { part in batteryGauge(part) }
                        }
                        Divider()
                        if let date = bluetooth.lastReading {
                            Text("读于 \(date.formatted(.dateTime.hour().minute()))")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button(action: bluetooth.refresh) {
                            Label("刷新电量", systemImage: "arrow.clockwise")
                                .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .tint(Color(red: 0.02, green: 0.39, blue: 0.42))
                        .disabled(bluetooth.state != .poweredOn || bluetooth.reading || bluetooth.link == .closing)
                    }.panel()
                    Text(bluetooth.status).font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8)
                    if bluetooth.state == .unauthorized {
                        Button("打开系统设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                }.padding(19).frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .background {
                ZStack {
                    Color(uiColor: .systemGroupedBackground)
                    LinearGradient(colors: [.mint.opacity(0.32), .cyan.opacity(0.12), .indigo.opacity(0.22)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Circle().fill(.cyan.opacity(0.24)).blur(radius: 62).offset(x: 150, y: -145)
                }.ignoresSafeArea()
            }
            .navigationTitle("Galaxy Buds")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var backdrop: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
            LinearGradient(colors: [.cyan.opacity(0.22), .indigo.opacity(0.29)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }.ignoresSafeArea()
    }

    private var settings: some View {
        Form {
            Section {
                Picker("自动刷新间隔", selection: $bluetooth.refreshInterval) {
                    Text("手动刷新").tag(0)
                    Text("1 分钟").tag(60)
                    Text("5 分钟").tag(300)
                    Text("15 分钟").tag(900)
                    Text("30 分钟").tag(1800)
                }
            } footer: {
                Text("仅在应用打开时自动刷新。每次扫描最多 12 秒，首页保留最近一次读数。")
            }
            NavigationLink("桌面小组件") { widgetHelp }
        }
        .navigationTitle("设置")
    }

    private func batteryGauge(_ part: BatteryPart) -> some View {
        let value = bluetooth.levels[part]
        let color = (value ?? 100) < 15 ? Color.orange : accent
        return VStack(spacing: 9) {
            ZStack {
                Circle().stroke(.secondary.opacity(0.15), lineWidth: 6)
                if let value {
                    Circle().trim(from: 0, to: CGFloat(value) / 100)
                        .stroke(color.gradient, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.smooth, value: value)
                }
                Text(value.map { "\($0)%" } ?? "暂不可用")
                    .font(value == nil ? .caption : .title3.bold()).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.48).padding(7)
                    .contentTransition(.numericText())
            }.aspectRatio(1, contentMode: .fit).frame(maxWidth: 106)
            Text(part.rawValue).font(.subheadline.weight(.medium))
            if let source = bluetooth.batterySource[part] {
                Text(source).font(.caption2).foregroundStyle(.secondary)
            }
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    private var soundPanel: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("噪声控制").font(.headline)
            HStack(spacing: 6) {
                mode(.anc, "waveform")
                mode(.off, "power")
                mode(.ambient, "ear")
            }.disabled(!bluetooth.canControl)
            if bluetooth.canControl || bluetooth.pendingSound != nil {
                strength("降噪强度", [.ancLow, .ancHigh], ["低", "高"])
                strength("环境音量", [.quiet, .normal, .loud], ["弱", "中", "强"])
                Text(bluetooth.controlMessage ?? "先选择模式，再调节对应强度。请以实际听感为准。")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(bluetooth.reading ? "正在检测控制通道…" : "尚未发现耳机可用的控制通道。仅收到电量广播时，可长按耳机切换模式。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("重新检测控制通道", action: bluetooth.detectControls)
                    .disabled(bluetooth.state != .poweredOn || bluetooth.reading)
            }
        }.panel()
    }

    private func mode(_ command: Sound, _ icon: String) -> some View {
        Button { bluetooth.send(command) } label: {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.title3)
                Text(command.rawValue).font(.subheadline.weight(.medium))
            }.frame(maxWidth: .infinity, minHeight: 64)
        }.buttonStyle(.bordered).buttonBorderShape(.roundedRectangle(radius: 18))
    }

    private func strength(_ title: String, _ commands: [Sound], _ labels: [String]) -> some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            ForEach(commands.indices, id: \.self) { index in
                Button(labels[index]) { bluetooth.send(commands[index]) }
                    .buttonStyle(.bordered).disabled(!bluetooth.canControl)
            }
        }
    }

    private var widgetHelp: some View {
        List {
            Section("电量共享") {
                Text(Reading.defaults == nil ? "当前签名缺少应用组权限" : "主应用已获得共享权限")
                Text("用全能签安装时请保留小组件扩展，并为主应用和扩展使用均包含下方应用组的描述文件。")
                Text(Reading.group).font(.footnote.monospaced()).textSelection(.enabled)
            }
            Section("添加到主屏幕") {
                Text("长按主屏幕空白处，轻点「编辑」和「添加小组件」，搜索「耳机电量」并选择尺寸。")
                Text("小组件显示上次读取的数据和时间。打开助手刷新后，系统会安排更新。")
            }
        }.navigationTitle("桌面小组件")
    }
}

private extension View {
    @ViewBuilder func panel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let card = padding(18).frame(maxWidth: .infinity, alignment: .leading)
        if #available(iOS 26.0, *) {
            card.glassEffect(.regular, in: shape)
        } else {
            card.background(.regularMaterial, in: shape)
        }
    }
}

private struct DiagnosticsView: View {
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
        NavigationStack {
            List {
                Section {
                    Toggle("记录所有附近广播", isOn: $bluetooth.captureAll)
                    Button {
                        bluetooth.scanNearby()
                    } label: {
                        Label("重新扫描", systemImage: "antenna.radiowaves.left.and.right")
                    }
                    .disabled(bluetooth.state != .poweredOn)
                } footer: {
                    Text("开启后，导出文件也会包含附近其他设备的广播。")
                }

                Section("附近设备") {
                    if visibleDevices.isEmpty {
                        Text("暂无候选设备")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visibleDevices) { device in
                        Button {
                            bluetooth.connect(to: device.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(device.name).foregroundStyle(.primary)
                                Text(device.identification + (device.rssi.map { " · \($0) dBm" } ?? ""))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(bluetooth.link != .idle || (!device.connectable && !device.target))
                    }
                    if bluetooth.link == .connected || bluetooth.link == .connecting {
                        Button("断开 BLE 连接") { bluetooth.disconnect() }
                    }
                }

                Section("诊断记录") {
                    Button {
                        do {
                            file = try DiagnosticFile(data: DiagnosticEvent.export(bluetooth.events))
                            exporting = true
                        } catch {
                            exportError = true
                        }
                    } label: {
                        Label("导出诊断记录", systemImage: "square.and.arrow.up")
                    }
                    .disabled(bluetooth.events.isEmpty)

                    Button("清除记录", role: .destructive) { confirmingClear = true }
                        .disabled(bluetooth.events.isEmpty)

                    let broadcasts = bluetooth.events.filter { $0.event == "BLE 广播" }
                    if !broadcasts.isEmpty {
                        NavigationLink {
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
                            }.navigationTitle("BLE 广播")
                        } label: {
                            LabeledContent("BLE 广播", value: "\(broadcasts.count) 条")
                        }
                    }
                    ForEach(Array(bluetooth.events.filter { $0.event != "BLE 广播" }.suffix(24).reversed())) { event in
                        NavigationLink {
                            List {
                                if let device = event.device {
                                    detail("设备标识", value: device.uuidString)
                                }
                                ForEach(event.fields.keys.sorted(), id: \.self) { key in
                                    detail(key, value: event.fields[key] ?? "")
                                }
                            }
                            .navigationTitle(event.event)
                            .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            LabeledContent {
                                Text(event.time, style: .time)
                            } label: {
                                Text(event.event)
                            }
                        }
                    }
                }
            }
            .navigationTitle("蓝牙诊断")
            .navigationBarTitleDisplayMode(.inline)
            .fileExporter(isPresented: $exporting, document: file, contentType: .plainText,
                          defaultFilename: "Galaxy-Buds-诊断记录") { result in
                if case .failure = result { exportError = true }
            }
            .alert("无法导出诊断记录", isPresented: $exportError) {
                Button("好", role: .cancel) {}
            }
            .confirmationDialog("清除本次诊断记录？", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("清除记录", role: .destructive) { bluetooth.clearEvents() }
            }
        }
    }

    private func detail(_ key: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(key).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
        }
    }
}
