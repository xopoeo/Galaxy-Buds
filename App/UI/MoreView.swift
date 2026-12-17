import SwiftUI

/// 设置页：按用途分成几组卡片，和其他页面保持同一套样式。
struct MoreView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @ObservedObject var updates: UpdateChecker
    @Environment(\.openURL) private var openURL

    @AppStorage("screenMode") private var screenMode = "system"
    @State private var search = ""
    private let keywords = [
        "耳机型号": "设备 图片 图标 切换 自动识别 手动 纠正 " + BudsModel.all.map {
            $0.name + " " + $0.modelNumbers.joined(separator: " ")
        }.joined(separator: " "),
        "节能与数据中心":"省电 夜间 休眠 自适应 智能 刷新 统计 过滤 扫描 场景 提醒 通勤 桌面 横屏 极简 图标 续航",
        "底部导航":"标签 排序 隐藏 工具 页签",
        "外观与布局":"颜色 调色 强调色 主题 深色 浅色 纯黑 OLED 背景 图片 玻璃 液态 弹窗 首页 布局 预设 名称 电量环 提醒文案 自定义 高级个性化",
        "提醒":"通知 电量 阈值 充满 休息 时间 充电 接触 异常 耗电",
        "系统设置与快捷入口":"iPhone 权限 控制中心",
        "Siri 与快捷指令":"语音 自动化",
        "显示":"锁屏 灵动岛 实时活动 后台 电量 位置 地图 定位",
        "刷新":"频率 间隔 自动 电量",
        "工具":"蓝牙 实验室 降噪 广播 诊断 控制通道 日志 导出 备份 恢复 数据 迁移 桌面 小组件 回放 对比",
        "开发者":"模拟 耳机 调试 充电 异常 预览 性能 监控 内存 速率 日志 搜索 分级 Debug Warning Info Error",
        "高级":"强制 声音 功能 控制",
        "关于":"版本 检查 升级 更新 下载"
    ]

    private func matches(_ group: String) -> Bool {
        let text = group + " " + (keywords[group] ?? "")
        return search.split(whereSeparator: { $0.isWhitespace }).allSatisfy { text.localizedCaseInsensitiveContains(String($0)) }
    }

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("搜索设置，例如提醒、模拟、强调色", text: $search)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .accessibilityLabel("清空搜索")
            }
        }.padding(.horizontal, 14).frame(minHeight: 44)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 15))
    }

    @ViewBuilder private var developerRows: some View {
        NavigationLink { SimulatorView(model: bluetooth.displayModel) } label: {
            NavLabel(title: "模拟耳机", subtitle: "预览电量、充电、单耳及异常状态", symbol: "testtube.2")
        }.buttonStyle(.plain)
        divider
        NavigationLink { PerformanceView(bt: bluetooth) } label: {
            NavLabel(title: "性能监控", subtitle: "内存、扫描时长与广播处理速率", symbol: "gauge.with.dots.needle.67percent")
        }.buttonStyle(.plain)
        divider
        NavigationLink { LogBrowser(bt: bluetooth) } label: {
            NavLabel(title: "日志搜索", subtitle: "按级别、时间和内容筛选导出", symbol: "text.magnifyingglass")
        }.buttonStyle(.plain)
    }

    private let breakOptions = [30, 45, 60, 90]
    private let thresholds = [10, 15, 20, 30]
    private let intervals: [(title: String, seconds: Int)] = [
        ("手动", 0), ("1 分", 60), ("5 分", 300), ("15 分", 900), ("30 分", 1800)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    PageTitle(text: "设置")
                    searchBar
                    if matches("耳机型号") { deviceCard }
                    if !keywords.keys.contains(where: matches) {
                        ContentUnavailableView.search(text: search)
                    }
                    if matches("节能与数据中心") {
                        NavigationLink { EnergyView(bt: bluetooth) } label: {
                            NavLabel(title: "节能与数据中心", subtitle: "智能刷新、使用场景、提醒与桌面模式", symbol: "leaf.fill")
                        }.buttonStyle(.plain).card()
                    }
                    if matches("底部导航") {
                        NavigationLink { PageEditor() } label: {
                            NavLabel(title: "底部导航", subtitle: "排序或隐藏标签页", symbol: "rectangle.bottomthird.inset.filled")
                        }.buttonStyle(.plain).card()
                    }
                    group("外观与布局") {
                        Picker("外观", selection: $screenMode) {
                            Text("跟随系统").tag("system")
                            Text("浅色").tag("light")
                            Text("深色").tag("dark")
                            Text("纯黑").tag("oled")
                        }.pickerStyle(.segmented)
                        PalettePicker()
                        AccentPicker()
                        NavigationLink { PersonalView(bt: bluetooth) } label: {
                            NavLabel(title: "高级个性化", subtitle: "名称、玻璃、背景、电量环、弹窗与提醒", symbol: "paintpalette.fill")
                        }.buttonStyle(.plain)
                        NavigationLink { LayoutEditor() } label: {
                            NavLabel(title: "自定义首页", subtitle: "拖动排序或隐藏卡片", symbol: "rectangle.3.group")
                        }.buttonStyle(.plain)
                    }
                    group("提醒") { alertRows }
                    group("系统设置与快捷入口") {
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } label: {
                            NavLabel(title: "打开 iPhone 设置", subtitle: "电量管理、通知、主题和实时活动", symbol: "gearshape")
                        }.buttonStyle(.plain)
                        if #available(iOS 18.0, *) {
                            Text("在控制中心长按空白处，轻点「添加控制」，搜索「耳机电量」即可添加首页快捷入口。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    group("Siri 与快捷指令") {
                        Label("查询 Galaxy Buds 电量", systemImage: "waveform.circle.fill")
                            .font(.headline).foregroundStyle(Theme.accent2)
                        Text("对 Siri 说上面这句话，也可以在「快捷指令」里搜索「查询耳机电量」。返回上次采样的电量和时间，开盒后打开应用可刷新。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    group("显示") { displayRows }
                    group("刷新") { refreshRows }
                    group("开发者") { developerRows }
                    group("工具") { toolRows }
                    group("高级") { advancedRows }
                    group("关于") { updateRows }
                }
                .padding(.horizontal, 18).padding(.bottom, 28)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .screen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: 当前耳机

    private var deviceCard: some View {
        NavigationLink {
            ModelPicker(bluetooth: bluetooth)
        } label: {
            HStack(spacing: 12) {
                BudsImage(model: bluetooth.displayModel, height: 48)
                    .frame(width: 86).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(bluetooth.localName).font(.headline)
                    Text(bluetooth.manualModel == nil ? "耳机型号 · 自动识别" : "手动选择 · \(bluetooth.displayName)")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityHint("切换耳机型号")
    }

    // MARK: 分组

    @ViewBuilder private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        if matches(title) {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle(text: title)
                VStack(alignment: .leading, spacing: 12) { content() }.card()
            }
        }
    }

    private var divider: some View { Divider().overlay(Color.white.opacity(0.08)) }

    private var alertRows: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToggleRow(title: "低电量和充满提醒", subtitle: "只在应用运行并收到耳机电量时提醒", symbol: "bell.badge",
                      isOn: $bluetooth.alertsEnabled)
            if bluetooth.alertsEnabled {
                ChoiceBar(title: "低电量阈值", options: thresholds.map { "\($0)%" },
                          selection: thresholds.firstIndex(of: bluetooth.alertThreshold) ?? 2) { index in
                    bluetooth.alertThreshold = thresholds[index]
                }
                ToggleRow(title: "充电接触异常提醒", subtitle: "仅在持续收到三项电量且单耳未见上升时提示。", symbol: "bolt.trianglebadge.exclamationmark", isOn: $bluetooth.contactAlerts)
                ToggleRow(title: "双耳耗电异常提醒", subtitle: "连续对比至少 20 分钟，每次连接最多提醒一次。", symbol: "chart.line.downtrend.xyaxis", isOn: $bluetooth.imbalanceAlerts)
                Text("充满时通知").font(.subheadline).foregroundStyle(.secondary)
                ForEach(BatteryPart.allCases) { part in
                    Toggle(part.rawValue, isOn: Binding(
                        get: { bluetooth.fullParts.contains(part) },
                        set: { enabled in
                            if enabled { bluetooth.fullParts.insert(part) }
                            else { bluetooth.fullParts.remove(part) }
                        }
                    )).tint(Theme.accent)
                }
            }
            divider
            ToggleRow(title: "听歌休息提醒", subtitle: "音频输出切到耳机后开始计时，每次连接提醒一次。暂停播放仍会计时，系统挂起时可能延迟发现断开。",
                      symbol: "cup.and.saucer.fill", isOn: $bluetooth.breakEnabled)
            if bluetooth.breakEnabled {
                ChoiceBar(title: "提醒间隔（分钟）", options: breakOptions.map { String($0) },
                          selection: breakOptions.firstIndex(of: bluetooth.breakMinutes) ?? 2) { index in
                    bluetooth.breakMinutes = breakOptions[index]
                }
            }
            if bluetooth.alertsDenied {
                Text("系统没有允许通知。请在 iPhone「设置」中打开本应用的通知，再重新开启。")
                    .font(.footnote).foregroundStyle(Theme.warning)
            }
        }
    }

    private var displayRows: some View {
        VStack(alignment: .leading, spacing: 12) {
            ToggleRow(title: "锁屏和灵动岛电量", subtitle: liveActivitySubtitle, symbol: "platter.filled.top.iphone",
                      isOn: $bluetooth.liveActivityEnabled)
            divider
            if #available(iOS 26.0, *) {
                ToggleRow(title: "后台更新电量", subtitle: "需实时活动。连续 3 分钟未收到耳机电量广播时停止监听，回到前台后可恢复。持续监听会增加耗电。",
                          symbol: "antenna.radiowaves.left.and.right", isOn: $bluetooth.backgroundBattery)
                    .disabled(!bluetooth.liveActivityEnabled || !bluetooth.liveActivityAllowed)
                divider
            }
            LocationToggleRow(finder: bluetooth.finder)
        }
    }

    private var liveActivitySubtitle: String {
        bluetooth.liveActivityAllowed
            ? "显示最近读数和充电状态。关闭后停止后台电量更新。"
            : "系统没有允许实时活动，请在 iPhone「设置」中打开本应用的「实时活动」。"
    }

    private var refreshRows: some View {
        ChoiceBar(title: "自动刷新电量", options: intervals.map(\.title),
                  selection: intervals.firstIndex { $0.seconds == bluetooth.refreshInterval } ?? 2) { index in
            bluetooth.refreshInterval = intervals[index].seconds
        }
    }

    private var toolRows: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                LabView(bluetooth: bluetooth, recorder: bluetooth.recorder)
            } label: {
                NavLabel(title: "蓝牙实验室", subtitle: "实时差分、场景标记与离线回放", symbol: "waveform.path.ecg")
            }.buttonStyle(.plain)
            divider
            NavigationLink {
                DiagnosticsView(bluetooth: bluetooth)
            } label: {
                NavLabel(title: "蓝牙诊断与日志", subtitle: "降噪广播实验、控制通道探测和日志导出", symbol: "stethoscope")
            }
            .buttonStyle(.plain)
            divider
            NavigationLink {
                BackupView(bluetooth: bluetooth)
            } label: {
                NavLabel(title: "备份与恢复", subtitle: "导出记录或从 JSON 文件恢复", symbol: "externaldrive")
            }
            .buttonStyle(.plain)
            divider
            NavigationLink {
                WidgetHelpView()
            } label: {
                NavLabel(title: "桌面小组件", subtitle: "查看应用组检测结果和添加方法", symbol: "square.grid.2x2")
            }
            .buttonStyle(.plain)
        }
    }

    private var advancedRows: some View {
        ToggleRow(title: "强制显示声音和功能页", subtitle: "耳机提供可写的控制通道时会自动显示。很多型号在 iPhone 上没有，打开仅用于测试。",
                  symbol: "slider.horizontal.3", isOn: $bluetooth.showControls)
    }

    @ViewBuilder private var updateRows: some View {
        HStack(spacing: 14) {
            Image(systemName: "number")
                .font(.body.weight(.semibold)).foregroundStyle(Theme.accent2)
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("当前版本").font(.body)
                Text(updates.currentVersion).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            updateTrailing
        }
        if case let .available(release) = updates.state {
            Button {
                openURL(release.url)
            } label: {
                Label("前往下载 v\(release.version)", systemImage: "arrow.down.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(prominent: true))
        }
    }

    @ViewBuilder private var updateTrailing: some View {
        switch updates.state {
        case .checking:
            ProgressView().controlSize(.small)
        case .available(let release):
            Text("有新版本 v\(release.version)").font(.caption.weight(.semibold)).foregroundStyle(Theme.good)
        case .upToDate:
            Text("已是最新").font(.caption).foregroundStyle(.secondary)
        case .failed:
            Button("重新检查") { Task { await updates.check() } }.font(.caption).buttonStyle(.plain).foregroundStyle(Theme.accent2)
        case .idle:
            Button("检查更新") { Task { await updates.check() } }.font(.caption).buttonStyle(.plain).foregroundStyle(Theme.accent2)
        }
    }
}

/// 可点击进入下一页的行。
private struct NavLabel: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.accent2)
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

/// 单独观察 FinderModel，开关状态才会随之刷新。
private struct LocationToggleRow: View {
    @ObservedObject var finder: FinderModel

    var body: some View {
        ToggleRow(title: "记录耳机位置", subtitle: "收到耳机广播时记下手机的位置，在「位置」页查看。关闭后该页隐藏。",
                  symbol: "mappin.and.ellipse", isOn: $finder.recordLocation)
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
                Text("没有应用组权限时，请使用「设置」里的「锁屏和灵动岛电量」，它不依赖应用组。")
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
