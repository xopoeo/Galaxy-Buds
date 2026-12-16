import SwiftUI

struct MoreView: View {
    @ObservedObject var bluetooth: BluetoothMonitor

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker(selection: $bluetooth.refreshInterval) {
                        Text("手动刷新").tag(0)
                        Text("1 分钟").tag(60)
                        Text("5 分钟").tag(300)
                        Text("15 分钟").tag(900)
                        Text("30 分钟").tag(1800)
                    } label: {
                        Label("自动刷新电量", systemImage: "arrow.triangle.2.circlepath")
                    }
                } footer: {
                    Text("仅在应用打开时自动刷新。每次扫描最多 12 秒，首页保留最近一次读数。")
                }
                .listRowBackground(Theme.cardFill)

                Section {
                    Toggle(isOn: $bluetooth.alertsEnabled) {
                        Label("低电量和充满提醒", systemImage: "bell.badge")
                    }
                    .tint(Theme.accent)
                    if bluetooth.alertsEnabled {
                        Picker(selection: $bluetooth.alertThreshold) {
                            ForEach([10, 15, 20, 30], id: \.self) { Text("\($0)%").tag($0) }
                        } label: {
                            Label("低电量阈值", systemImage: "battery.25")
                        }
                    }
                } footer: {
                    Text(bluetooth.alertsDenied
                         ? "系统没有允许通知。请在 iPhone「设置」中打开本应用的通知，再重新开启。"
                         : "只在应用运行并收到耳机电量时提醒。应用被关闭后无法监测。")
                }
                .listRowBackground(Theme.cardFill)

                Section {
                    LocationToggleRow(finder: bluetooth.finder)
                } footer: {
                    Text("收到耳机广播时，记下手机当时所在的位置，在「位置」页的地图上查看。关闭后不再定位，「位置」页也会隐藏。")
                }
                .listRowBackground(Theme.cardFill)

                Section {
                    Toggle(isOn: $bluetooth.showControls) {
                        Label("显示声音和功能页", systemImage: "slider.horizontal.3")
                    }
                    .tint(Theme.accent)
                } footer: {
                    Text("不少三星耳机（例如 Buds FE）在 iPhone 上没有可用的控制通道。应用发现耳机提供可写的控制通道时，这两页会自动出现；打开这个开关可以强制显示，仅用于测试。")
                }
                .listRowBackground(Theme.cardFill)

                Section {
                    Toggle(isOn: $bluetooth.liveActivityEnabled) {
                        Label("锁屏和灵动岛电量", systemImage: "platter.filled.top.iphone")
                    }
                    .tint(Theme.accent)
                } footer: {
                    Text(liveActivityFooter)
                }
                .listRowBackground(Theme.cardFill)

                Section {
                    NavigationLink {
                        DiagnosticsView(bluetooth: bluetooth)
                    } label: {
                        Label("蓝牙诊断与日志", systemImage: "stethoscope")
                    }
                    NavigationLink {
                        WidgetHelpView()
                    } label: {
                        Label("桌面小组件", systemImage: "square.grid.2x2")
                    }
                }
                .listRowBackground(Theme.cardFill)

                Section("关于") {
                    LabeledContent("版本", value: DeviceInfo.appVersion)
                    LabeledContent("当前耳机", value: bluetooth.model == .unknown ? "自动识别中" : bluetooth.model.name)
                }
                .listRowBackground(Theme.cardFill)
            }
            .screen()
            .navigationTitle("更多")
        }
    }
}

/// 单独观察 FinderModel，开关状态才会随之刷新。
private struct LocationToggleRow: View {
    @ObservedObject var finder: FinderModel

    var body: some View {
        Toggle(isOn: $finder.recordLocation) {
            Label("记录耳机位置", systemImage: "mappin.and.ellipse")
        }
        .tint(Theme.accent)
    }
}

extension MoreView {
    var liveActivityFooter: String {
        if !bluetooth.liveActivityAllowed {
            return "系统没有允许实时活动。请在 iPhone「设置」中打开本应用的「实时活动」。"
        }
        return "在锁屏和灵动岛显示电量，只在应用刷新电量时更新，不会持续扫描。关闭后会立即结束，也能省电。"
    }
}

struct WidgetHelpView: View {
    var body: some View {
        List {
            Section("电量共享") {
                Label(Reading.defaults == nil ? "主应用无法访问共享容器" : "主应用可访问共享容器",
                      systemImage: Reading.defaults == nil ? "xmark.circle" : "checkmark.circle")
                Text("桌面小组件需要主应用和小组件共用一个应用组，这要求签名用的描述文件包含「应用组」权限。应用会自动检测描述文件授权的应用组，并在下方「应用组检测」里列出每个的可用情况。")
                    .font(.footnote).foregroundStyle(.secondary)
                Text("没有应用组权限时，请使用「更多」里的「锁屏和灵动岛电量」，它不依赖应用组。")
                    .font(.footnote).foregroundStyle(.secondary)
                LabeledContent("使用的应用组") {
                    Text(Reading.defaults == nil ? "无" : Reading.group)
                        .font(.footnote.monospaced()).textSelection(.enabled)
                }
            }
            .listRowBackground(Theme.cardFill)
            Section("应用组检测") {
                ForEach(Reading.probes, id: \.name) { probe in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(probe.accessible ? "可用" : "不可用")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(probe.accessible ? Theme.good : Theme.warning)
                            Text(probe.source).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(probe.name).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .listRowBackground(Theme.cardFill)
            Section("添加到主屏幕") {
                Text("长按主屏幕空白处，轻点「编辑」和「添加小组件」，搜索「耳机电量」并选择尺寸。")
                Text("小组件显示上次读取的数据和时间。打开应用刷新后，系统会安排更新。")
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Theme.cardFill)
        }
        .screen()
        .navigationTitle("桌面小组件")
        .navigationBarTitleDisplayMode(.inline)
    }
}
