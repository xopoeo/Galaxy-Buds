import CoreBluetooth
import SwiftUI
import UIKit

struct DashboardView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var showingDiagnostics = false

    private let accent = Color(red: 0.18, green: 0.47, blue: 0.54)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    connectionCard

                    VStack(alignment: .leading, spacing: 0) {
                        Text("电量")
                            .font(.headline)
                            .padding(.bottom, 8)
                        ForEach(BatteryPart.allCases) { part in
                            batteryRow(part)
                            if part != .chargingCase { Divider().padding(.leading, 50) }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            bluetooth.refresh()
                        } label: {
                            Label("刷新电量", systemImage: "arrow.clockwise")
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity, minHeight: 30)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!canRefresh)

                        Text(bluetooth.status)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if bluetooth.state == .unauthorized {
                            Button("打开系统设置") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Galaxy Buds 中文助手")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingDiagnostics = true
                    } label: {
                        Image(systemName: "waveform.path")
                    }
                    .accessibilityLabel("蓝牙诊断")
                }
            }
            .sheet(isPresented: $showingDiagnostics) {
                DiagnosticsView(bluetooth: bluetooth)
            }
        }
        .tint(accent)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { bluetooth.resume() }
            if phase == .background { bluetooth.pause() }
        }
    }

    private var canRefresh: Bool {
        bluetooth.state == .poweredOn && !bluetooth.reading && bluetooth.link != .closing
    }

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "earbuds.case")
                .font(.system(size: 36, weight: .regular))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Text(bluetooth.deviceName ?? "Galaxy Buds FE")
                .font(.title2.bold())
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(bluetooth.link == .connected ? Color.green : accent)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(bluetooth.link.title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if bluetooth.scanning || bluetooth.reading {
                    ProgressView()
                        .accessibilityLabel(bluetooth.reading ? "正在读取" : "正在扫描")
                }
            }
            Text(bluetooth.radioStatus)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    private func batteryRow(_ part: BatteryPart) -> some View {
        let level = bluetooth.levels[part]
        return HStack(spacing: 12) {
            Image(systemName: part.icon)
                .font(.system(size: 18, weight: .medium))
                .frame(width: 38, height: 38)
                .foregroundStyle(accent)
                .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(part.rawValue)
                    .font(.body.weight(.medium))
                if let source = bluetooth.batterySource[part] {
                    Text(source)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let level {
                Text("\(level)%")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(level < 15 ? Color.orange : Color.primary)
            } else {
                Text("暂不可用")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}

private struct DiagnosticsView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @Environment(\.dismiss) private var dismiss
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

                    ForEach(Array(bluetooth.events.suffix(35).reversed())) { event in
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
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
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
