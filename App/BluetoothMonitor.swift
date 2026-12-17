import Combine
import AVFoundation
import WidgetKit
import CoreBluetooth
import UserNotifications
import Foundation

struct NearbyDevice: Identifiable {
    let id: UUID
    let name: String
    let rssi: Int?
    let target: Bool
    let samsung: Bool
    let connectable: Bool
    /// 名字是否来自广播或系统。false 表示是根据厂商推断出来的称呼。
    var named = true
    /// 厂商、广播类型、服务等可读描述。
    var detail: String?
    /// 识别出的三星耳机型号，未识别为 `.unknown`。
    var model: BudsModel = .unknown

    var identification: String {
        let label = model == .unknown ? "Galaxy Buds" : model.name
        if target { return connectable ? "\(label) · 支持尝试 BLE 连接" : "\(label) · 可接收广播" }
        if samsung { return "三星广播或服务 · 型号待确认" }
        return "其他 BLE 设备"
    }
}

final class BluetoothMonitor: NSObject, ObservableObject {
    private enum UUIDs {
        static let control = CBUUID(string: "A7A48311-19C6-491B-AEA6-7EA92B8F043A")
        static let battery = CBUUID(string: "180F")
        static let level = CBUUID(string: "2A19")
        static let format = CBUUID(string: "2904")
        static let information = CBUUID(string: "180A")
        static let model = CBUUID(string: "2A24")
        static let firmware = CBUUID(string: "2A26")
        static let samsung = CBUUID(string: "A7A473E9-19C6-491B-AEA6-7EA92B8F043A")
        static let fastPair = CBUUID(string: "FE2C")
        /// 探测时向系统查询的服务。覆盖三星私有服务、标准服务、Fast Pair 和 LE Audio。
        static let probeServices: [CBUUID] = [
            samsung, battery, information, CBUUID(string: "1800"), fastPair,
            CBUUID(string: "1844"), CBUUID(string: "1846"), CBUUID(string: "184E")
        ]
    }

    /// 一次控制通道探测的统计，用来在日志末尾给出结论。
    private struct ProbeStats {
        var retrievedPeers = 0
        var samsungAdvertisements = 0
        var connectableSamsung = 0
        var connectionEvents = 0
        var connectAttempts = 0
        var connected = false
        var services: [String] = []
        var controlFound = false
        var notifyCharacteristics = 0
        var notificationsReceived = 0
        var lastError: String?
    }

    enum LinkState {
        case idle, connecting, connected, closing

        var title: String {
            switch self {
            case .idle: return "BLE 未连接"
            case .connecting: return "正在建立 BLE 连接"
            case .connected: return "BLE 已连接"
            case .closing: return "正在断开 BLE 连接"
            }
        }
    }

    @Published private(set) var state: CBManagerState = .unknown
    @Published private(set) var link: LinkState = .idle
    @Published private(set) var scanning = false
    /// 正在进行一轮有时限的刷新扫描（最多 12 秒）。首页转圈只看它和 `reading`，
    /// 降噪实验、后台监听这类持续扫描不会让首页一直转圈。
    @Published private(set) var refreshing = false
    /// 本轮扫描由刷新发起，结束时要清掉没有收到数据的旧电量。
    private var clearsStaleOnFinish = false
    /// 手动刷新后、新电量到达前为 true，界面显示“读取中”。
    @Published private(set) var awaitingFresh = false
    /// 本轮刷新已经安排提前结束。
    private var earlyStopScheduled = false
    @Published private(set) var reading = false
    @Published private(set) var levels: [BatteryPart: Int] = [:]
    @Published private(set) var devices: [NearbyDevice] = []
    @Published private(set) var events: [DiagnosticEvent] = DiagnosticLogFile.shared.recent()
    private(set) var callbackTotal = 0
    private(set) var processedTotal = 0
    private(set) var scanCount = 0
    private var scanBegan: TimeInterval?
    private var scanAccumulated: TimeInterval = 0
    var scanSeconds: Double {
        scanAccumulated + (scanBegan.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0)
    }

    private func noteScan() {
        guard scanBegan == nil else { return }
        scanBegan = ProcessInfo.processInfo.systemUptime
        scanCount += 1
    }
    @Published private(set) var deviceName: String?
    @Published private(set) var batterySource: [BatteryPart: String] = [:]
    /// 自动识别出的耳机型号。上次识别的结果会保存，下次启动先显示它。
    @Published private(set) var model: BudsModel = {
        let id = UserDefaults.standard.string(forKey: "detectedModelID")
        return BudsModel.all.first { $0.id == id } ?? .unknown
    }()
    // 手动纠正只影响展示，控制能力和协议仍使用自动识别结果。
    @Published private(set) var manualModel = BudsModel.manualSelection(
        UserDefaults.standard.string(forKey: BudsModel.overrideKey)
    )
    var displayModel: BudsModel { manualModel ?? model }

    /// 根据广播电量变化推断出的充电状态。没有数据的部分不在字典里。
    @Published private(set) var charging: [BatteryPart: Bool] = [:]
    private var chargeTrackers: [BatteryPart: ChargeTracker] = [:]
    @Published private(set) var status = "打开充电盒，将耳机靠近 iPhone。"
    @Published var captureAll = false
    @Published private(set) var controlMessage: String?
    @Published private(set) var pendingCommand: BudsCommand?
    @Published private(set) var probing = false
    @Published var settings = ControlSettings.load() {
        didSet { settings.save() }
    }
    @Published var liveActivityEnabled = SystemPreferences().live {
        didSet {
            UserDefaults.standard.set(liveActivityEnabled, forKey: "liveActivityEnabled")
            syncLiveActivity(force: true)
        }
    }
    private let liveActivity = LiveActivityController()
    let recorder = TrialRecorder()
    private var trialDeadline: DispatchWorkItem?
    private var activityObserver: Task<Void, Never>?
    private var backgroundPackets = 0
    @Published var energy = SystemPreferences().energy {
        didSet {
            SystemPreferences().save(energy)
            policyChanged()
            planCharge()
        }
    }
    @Published private(set) var saving = false
    @Published private(set) var misses = 0
    @Published private(set) var radioDays = UserDefaults.standard.data(forKey: "radio17").flatMap {
        try? JSONDecoder().decode([RadioDay].self, from: $0)
    } ?? []
    @Published var scenes = UserDefaults.standard.dictionary(forKey: "usageScenes") as? [String:String] ?? [:] {
        didSet { UserDefaults.standard.set(scenes, forKey: "usageScenes") }
    }
    private var boundary: DispatchWorkItem?
    private var regularScan = false
    private var lastChargeCheck = Date.distantPast
    private var chargeEligible = false
    var cadence: Int {
        energy.interval(base: refreshInterval, level: [levels[.left], levels[.right]].compactMap { $0 }.min(), misses: misses)
    }

    func policyChanged() {
        let cal = Calendar.current
        let now = Date()
        let quiet = energy.quiet(cal.component(.hour, from: now))
        saving = energy.saver || (energy.followSystem && ProcessInfo.processInfo.isLowPowerModeEnabled) || quiet
        finder.suspended = saving
        boundary?.cancel()
        if energy.night, energy.start != energy.end {
            let hour = quiet ? energy.end : energy.start
            if let date = cal.nextDate(after: now, matching: DateComponents(hour: hour, minute: 0), matchingPolicy: .nextTime) {
                let task = DispatchWorkItem { [weak self] in self?.policyChanged() }
                boundary = task
                DispatchQueue.main.asyncAfter(deadline: .now() + date.timeIntervalSince(now) + 0.5, execute: task)
            }
        }
        if !energy.forgotten { cancelAdvice("forgotten") }
        if saving && !foreground && listening && !recorder.running { stopBackground("energyPolicy") }
        scheduleRefresh()
    }

    private func account(from start: Date, passive: Bool) {
        let now = Date(), cal = Calendar.current
        let day = cal.startOfDay(for: now)
        var rows = radioDays.filter { now.timeIntervalSince($0.day) < 7 * 86400 }
        var row = RadioDay(day: day)
        if rows.last?.day == day { row = rows.removeLast() }
        let duration = max(0, now.timeIntervalSince(start))
        row.callbacks += callbacks
        if passive {
            row.passive += duration
            row.frames += backgroundPackets
            row.applied += batteryUpdates
        } else {
            row.scans += 1
            row.active += duration
        }
        if duration >= 10 && Double(callbacks) / duration >= 40 {
            row.busy = Array((row.busy + [start]).suffix(24))
            log("高频扫描时段", nil, ["回调次数": String(callbacks), "秒": String(Int(duration))])
        }
        radioDays = rows + [row]
        UserDefaults.standard.set(try? JSONEncoder().encode(radioDays), forKey: "radio17")
    }

    private func closeRegularScan() {
        guard regularScan else { return }
        regularScan = false
        account(from: scanStarted, passive: false)
    }

    private func cancelAdvice(_ key: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [key])
    }

    private func advice(_ key: String, body: String, after seconds: Double) {
        let text = UNMutableNotificationContent()
        text.title = "Galaxy Buds"
        text.body = body
        text.sound = .default
        let timer = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: text, trigger: timer))
    }

    private func planCharge() {
        cancelAdvice("habitCharge")
        guard alertsEnabled, energy.habit, let lastReading, Date().timeIntervalSince(lastReading) < 900,
              let hour = usage.usualHour(now: Date()),
              let next = Calendar.current.nextDate(after: Date(), matching: DateComponents(hour: hour, minute: 0), matchingPolicy: .nextTime),
              next.timeIntervalSinceNow < 3 * 3600,
              [BatteryPart.left, .right].contains(where: { (levels[$0] ?? 101) <= 30 && !isCharging($0) }) else { return }
        let key = "habitChargeTarget"
        if next.timeIntervalSinceNow <= 1800 && UserDefaults.standard.double(forKey: key) == next.timeIntervalSince1970 { return }
        UserDefaults.standard.set(next.timeIntervalSince1970, forKey: key)
        advice("habitCharge", body: "通常在 \(hour) 点使用耳机，上次读到单耳电量不超过 30%，出发前记得检查充电。", after: next.timeIntervalSinceNow - 1800)
    }

    private func routeAdvice() {
        cancelAdvice("forgotten")
        guard !audioRouted, alertsEnabled, energy.forgotten,
              let session = usage.sessions.last, session.isOpen, Date().timeIntervalSince(session.start) >= 120,
              !isCharging(.left), !isCharging(.right) else { return }
        let hint = finder.recordLocation && finder.place != nil ? "可在位置页查看上次记录。" : ""
        advice("forgotten", body: "耳机音频已断开，请确认已随身携带。" + hint, after: 90)
    }

    private var passiveGate = PassiveBatteryGate()
    private var lastPassiveBattery: AdvertisedBattery?
    private var silenceDeadline: DispatchWorkItem?
    private var lastSignal = Date.distantPast
    private var backgroundStarted: Date?
    private var batteryUpdates = 0
    private var scanStarted = Date.distantPast
    private var lastRefreshEnd = Date.distantPast
    private var callbacks = 0
    private var lastTargetFrame: (id: UUID, data: Data, name: String?, time: Date)?
    private var startupScan = false
    private var checkingRoute = false

    // One deadline, not a timer reset on every advertisement.
    private func checkSilence(after delay: TimeInterval) {
        silenceDeadline?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self, !self.foreground, self.listening, !self.recorder.running else { return }
            let remaining = 180 - Date().timeIntervalSince(self.lastSignal)
            if remaining <= 0 { self.stopBackground("noSignal") }
            else { self.checkSilence(after: min(180, remaining)) }
        }
        silenceDeadline = task
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: task)
    }

    private func endMonitoring(_ reason: String) {
        silenceDeadline?.cancel()
        silenceDeadline = nil
        activityObserver?.cancel()
        activityObserver = nil
        guard let start = backgroundStarted else { return }
        backgroundStarted = nil
        account(from: start, passive: true)
        log("后台监听结束", nil, ["原因": reason, "时长秒": String(Int(Date().timeIntervalSince(start))),
            "回调次数": String(callbacks), "电量帧": String(backgroundPackets), "处理次数": String(batteryUpdates)])
    }
    @Published var backgroundBattery = SystemPreferences().background {
        didSet {
            UserDefaults.standard.set(backgroundBattery, forKey: "backgroundBattery")
            log("后台电量开关", nil, ["开启": String(backgroundBattery)])
        }
    }

    var canStartTrial: Bool {
        state == .poweredOn && advertisedToken != nil && selectedID != nil && !probing && !finding && foreground
    }

    func startTrial() {
        guard canStartTrial, !recorder.running else { return }
        scheduledRefresh?.cancel()
        recorder.start(model: model.id)
        log("降噪实验开始", nil)
        startPassiveScan()
        let end = DispatchWorkItem { [weak self] in self?.finishTrial("timeout") }
        trialDeadline = end
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.trialLimit, execute: end)
    }

    /// 降噪实验最长 4 分钟：三种模式各两轮、每轮 30 秒约 3 分钟，留一分钟余量。
    /// 数据足够判断时会更早自动结束（见 `ModeTrial.isComplete`）。
    static let trialLimit: TimeInterval = 240

    func finishTrial(_ reason: String = "stop") {
        guard recorder.running else { return }
        trialDeadline?.cancel()
        recorder.stop(reason, background: !foreground)
        log("降噪实验结束", nil, ["原因": reason, "帧数": String(recorder.count)])
        if foreground { stopScan(); scheduleRefresh() }
        else if listening && saving { stopBackground("energyPolicy") }
        else if listening {
            lastSignal = Date()
            checkSilence(after: 180)
        }
    }

    private func startPassiveScan() {
        noteScan()
        closeRegularScan()
        passiveGate = PassiveBatteryGate()
        lastPassiveBattery = nil
        scanDeadline?.cancel()
        listening = true
        scanning = true
        if !central.isScanning {
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        }
    }

    private func stopBackground(_ reason: String) {
        guard !foreground else { return }
        endMonitoring(reason)
        stopScan()
        finishTrial(reason)
    }
    /// 查找耳机和最后出现的位置。单独的对象，避免每条广播刷新其他页面。
    let finder = FinderModel()

    // 电量历史和提醒
    @Published private(set) var history = BatteryHistoryStore.load() {
        didSet { predictionCache.removeAll(); travelRates = nil }
    }
    private struct CachedPrediction {
        let charging: Bool
        let session: Date?
        let value: PowerForecast?
    }
    private var predictionCache: [BatteryPart: CachedPrediction] = [:]
    private let alerts = BatteryAlerts()
    @Published private(set) var alertsDenied = false
    private var checkedAlertPermission = false
    private func checkAlertPermission() {
        checkedAlertPermission = true
        alertsDenied = false
        alerts.requestAuthorization { [weak self] granted in
            guard let self, self.alertsEnabled, !granted else { return }
            self.alertsDenied = true
            self.alertsEnabled = false
        }
    }

    @Published var alertsEnabled = SystemPreferences().alerts {
        didSet {
            UserDefaults.standard.set(alertsEnabled, forKey: "alertsEnabled")
            guard alertsEnabled != oldValue else { return }
            if !alertsEnabled { cancelAdvice("forgotten"); cancelAdvice("habitCharge") }
            if alertsEnabled { checkAlertPermission() }
            else { alerts.reset() }
        }
    }
    @Published var fullParts = SystemPreferences().full {
        didSet { SystemPreferences().save(fullParts) }
    }
    @Published var breakEnabled = UserDefaults.standard.bool(forKey: "breakEnabled") {
        didSet {
            guard oldValue != breakEnabled else { return }
            UserDefaults.standard.set(breakEnabled, forKey: "breakEnabled")
            if breakEnabled {
                alertsDenied = false
                alerts.requestAuthorization { [weak self] granted in
                    guard let self, self.breakEnabled else { return }
                    if granted { self.updateBreak() }
                    else { self.alertsDenied = true; self.breakEnabled = false }
                }
            } else { updateBreak() }
        }
    }
    @Published var breakMinutes = UserDefaults.standard.object(forKey: "breakMinutes") as? Int ?? 60 {
        didSet {
            UserDefaults.standard.set(breakMinutes, forKey: "breakMinutes")
            if breakEnabled { updateBreak() }
        }
    }

    private func updateBreak() {
        let schedule = breakEnabled && audioRouted
        if !schedule { log("休息提醒已取消", nil) }
        alerts.scheduleBreak(minutes: schedule ? breakMinutes : nil) { [weak self] text in
            self?.log("休息提醒", nil, ["状态": text])
        }
    }

    @Published var alertThreshold = SystemPreferences().threshold {
        didSet {
            UserDefaults.standard.set(alertThreshold, forKey: "alertThreshold")
            alerts.resetLow()
        }
    }
    /// 强制显示“声音”和“功能”页。关闭时，只有连上耳机并发现可写控制通道后才自动显示。
    @Published var showControls = UserDefaults.standard.bool(forKey: "showControls") {
        didSet { UserDefaults.standard.set(showControls, forKey: "showControls") }
    }
    @Published private var control: CBCharacteristic?
    private var pendingUpdate: ((inout ControlSettings) -> Void)?
    private var lastProcessed: [UUID: Date] = [:]
    private var pendingEvents: [DiagnosticEvent] = []
    private var eventFlushScheduled = false
    private var probeStats = ProbeStats()
    private var probeTimers: [DispatchWorkItem] = []
    private var notifying: Set<ObjectIdentifier> = []
    private var lastShared: Date?
    private var sharedCharge: [Bool] = []
    private var foreground = true
    private var scheduledRefresh: DispatchWorkItem?
    @Published private(set) var lastReading = Reading.cached?.date
    @Published private(set) var audioRouted = false {
        didSet { if audioRouted != oldValue { audioRouteChanged() } }
    }
    @Published private(set) var usage = UsageStore.load()
    /// 实时更新的使用记录。`usage` 只在开始、结束或定期落盘时同步，避免每次广播都刷新界面。
    private var usageWorking = UsageStore.load()
    private var lastUsageSave = Date.distantPast
    @Published private(set) var endurance: EnduranceLog = {
        guard let data = UserDefaults.standard.data(forKey: "endurance.v1"),
              let value = try? JSONDecoder().decode(EnduranceLog.self, from: data), value.valid else { return EnduranceLog() }
        return value
    }()
    @Published private(set) var caseLearning = CaseLearning(samples: [])
    @Published var contactAlerts = UserDefaults.standard.bool(forKey: "contactAlerts") {
        didSet { UserDefaults.standard.set(contactAlerts, forKey: "contactAlerts") }
    }
    private var notifiedContact: BatteryPart?

    private func saveEndurance(_ value: EnduranceLog) {
        endurance = value
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: "endurance.v1") }
    }

    private func learnPower(now: Date, notify: Bool) {
        var summary = endurance
        summary.merge(history.dischargeDays(now: now))
        if summary != endurance { saveEndurance(summary) }
        let learned = CaseLearning(samples: history.samples)
        if caseLearning.stalled != learned.stalled || caseLearning.ratios != learned.ratios {
            caseLearning = learned
        }
        guard notify, !audioRouted, let part = learned.stalled else {
            notifiedContact = nil
            return
        }
        if notifiedContact != part {
            notifiedContact = part
            log("疑似单耳充电异常", nil, ["部件": part.rawValue])
            if alertsEnabled && contactAlerts { alerts.checkContact(part) }
        }
    }

    private var alertedImbalance = false
    @Published private(set) var fasterEar: BatteryPart?
    @Published var imbalanceAlerts = UserDefaults.standard.bool(forKey: "imbalanceAlerts") {
        didSet { UserDefaults.standard.set(imbalanceAlerts, forKey: "imbalanceAlerts") }
    }

    var currentSession: UsageSession? {
        guard audioRouted, let last = usage.sessions.last, last.isOpen else { return nil }
        return last
    }

    func forecast(_ part: BatteryPart, now: Date) -> PowerForecast? {
        guard state == .poweredOn, let observed = lastReading, now.timeIntervalSince(observed) < 900,
              let level = levels[part], history.samples.last?.level(part) == level else { return nil }
        let charging = isCharging(part)
        guard charging || (part != .chargingCase && audioRouted) else { return nil }
        let start = charging ? nil : currentSession?.start
        guard let last = history.samples.last, now.timeIntervalSince(last.date) < 900 else { return nil }
        if let saved = predictionCache[part], saved.charging == charging, saved.session == start {
            guard let estimate = saved.value, estimate.finish > now else { return nil }
            return estimate
        }
        let value = history.forecast(part, charging: charging, now: max(now, last.date), since: start)
        predictionCache[part] = CachedPrediction(charging: charging, session: start, value: value)
        return value
    }

    private var travelRates: (discharge: [BatteryPart: Double], charge: [BatteryPart: Double])?

    func trip(hours: Int, now: Date) -> TripPlan? {
        guard let sample = history.samples.last, now.timeIntervalSince(sample.date) < 900,
              sample.left == levels[.left], sample.right == levels[.right] else { return nil }
        if travelRates == nil {
            var rates: [BatteryPart: Double] = [:]
            var charge: [BatteryPart: Double] = [:]
            for part in [BatteryPart.left, .right] {
                let date = max(sample.date, now)
                rates[part] = history.forecast(part, charging: false, now: date, planning: true)?.perHour
                charge[part] = history.forecast(part, charging: true, now: date, planning: true)?.perHour
            }
            travelRates = (rates, charge)
        }
        guard let travelRates else { return nil }
        return TripPlan(hours: hours, levels: levels, rates: travelRates.discharge, charging: travelRates.charge)
    }

    func backup(includeTrials: Bool = false, alternateIcon: Bool = false) throws -> BudsBackup {
        let prefs = UserDefaults.standard
        let strings = Array(BackupExtras.options.keys) + ["nickname18","lowText18",AccentTone.key]
        let extra = BackupExtras(
            strings: Dictionary(uniqueKeysWithValues: strings.compactMap { key in prefs.string(forKey: key).map { (key,$0) } }),
            bools: Dictionary(uniqueKeysWithValues: BackupExtras.flags.compactMap { key in (prefs.object(forKey: key) as? Bool).map { (key,$0) } }),
            order: Dictionary(uniqueKeysWithValues: BackupExtras.lists.map { ($0,prefs.stringArray(forKey:$0) ?? []) }),
            hours: prefs.object(forKey: "tripHours") as? Int ?? 3,
            shade: prefs.object(forKey: "wallShade18") as? Double ?? 0.55,
            energy: energy, scenes: scenes, radio: radioDays, photo: try Wallpaper.snapshot(),
            trials: includeTrials ? try recorder.archive.map { try Data(contentsOf: $0) } : nil,
            controls: try JSONEncoder().encode(settings), alternateIcon: alternateIcon,
            cleaningInterval: prefs.object(forKey: "cleanEvery19") as? Int ?? 7)
        var snapshot = usageWorking
        snapshot.closeOpenSession()
        return BudsBackup(version: 2, created: Date(), history: history, usage: snapshot,
                          palette: AppearanceSettings.shared.palette.rawValue,
                          threshold: alertThreshold, breakMinutes: breakMinutes,
                          refreshInterval: refreshInterval, fullParts: fullParts.map(\.rawValue).sorted(), endurance: endurance, extras: extra)
    }

    func restore(_ archive: BudsBackup) throws {
        guard let palette = BudsPalette(rawValue: archive.palette) else { throw BudsBackup.Failure.invalid }
        guard !recorder.running, !finding else { throw BudsBackup.Failure.invalid }
        let restoredControls = try archive.extras.map { try JSONDecoder().decode(ControlSettings.self, from: $0.controls) }
        if let c = restoredControls {
            guard (0...32).contains(c.balance), [c.equalizer,c.ancLevel,c.ambientLevel,c.holdPair].allSatisfy({ (0...64).contains($0) }) else { throw BudsBackup.Failure.invalid }
        }
        try Wallpaper.validate(archive.extras?.photo)
        let oldPhoto = try Wallpaper.snapshot()
        try BatteryHistoryStore.replace(archive.history)
        do {
            try UsageStore.replace(archive.usage)
            if let extra = archive.extras {
                try Wallpaper.shared.set(extra.photo)
                if let files = extra.trials { try recorder.replaceSaved(files) }
            }
        } catch {
            try? Wallpaper.shared.set(oldPhoto)
            try? UsageStore.replace(usageWorking)
            try? BatteryHistoryStore.replace(history)
            throw error
        }
        if let extra = archive.extras, let restoredControls {
            let prefs = UserDefaults.standard
            for key in Array(BackupExtras.options.keys) + ["nickname18","lowText18",AccentTone.key] { prefs.set(extra.strings[key], forKey: key) }
            selectDisplayModel(BudsModel.manualSelection(extra.strings[BudsModel.overrideKey]))
            for key in BackupExtras.lists { prefs.set(extra.order[key], forKey: key) }
            for key in BackupExtras.flags { prefs.set(extra.bools[key], forKey: key) }
            prefs.set(extra.cleaningInterval, forKey: "cleanEvery19")
            prefs.set(extra.hours, forKey: "tripHours")
            prefs.set(extra.shade, forKey: "wallShade18")
            settings = restoredControls
            scenes = extra.scenes
            radioDays = extra.radio
            prefs.set(try? JSONEncoder().encode(radioDays), forKey: "radio17")
            HomeLayout.shared.reload()
            PageLayout.shared.reload()
            AppearanceSettings.shared.custom = extra.strings[AccentTone.key] ?? ""
            AppearanceSettings.shared.nickname = extra.strings["nickname18"] ?? ""
            WidgetMetrics.publish(WidgetMetrics.layout, value: extra.strings[WidgetMetrics.layout] ?? "电量")
            WidgetMetrics.publish(WidgetMetrics.style, value: extra.strings[WidgetMetrics.style] ?? "彩色")
            energy = extra.energy
            showControls = prefs.bool(forKey: "showControls")
            contactAlerts = prefs.bool(forKey: "contactAlerts")
            imbalanceAlerts = prefs.bool(forKey: "imbalanceAlerts")
            breakEnabled = prefs.bool(forKey: "breakEnabled")
            applySystemPreferences()
        }
        lastUsageSave = .distantPast
        WidgetMetrics.storeEnd(nil)
        cancelAdvice("habitCharge")
        cancelAdvice("forgotten")
        history = archive.history
        saveEndurance(archive.endurance ?? EnduranceLog())
        learnPower(now: Date(), notify: false)
        usageWorking = archive.usage
        usage = usageWorking
        fasterEar = nil
        alertedImbalance = false
        AppearanceSettings.shared.palette = palette
        alertThreshold = archive.threshold
        breakMinutes = archive.breakMinutes
        refreshInterval = archive.refreshInterval
        fullParts = Set(archive.fullParts.compactMap { BatteryPart(rawValue: $0) })
        syncUsage()
        log("恢复完成", nil, ["电量记录": String(history.samples.count), "使用记录": String(usage.sessions.count)])
    }
    @Published var refreshInterval = SystemPreferences().refresh {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: "refreshInterval")
            scheduleRefresh()
        }
    }

    var connectionSummary: String {
        if audioRouted { return "已连接" }
        if link != .idle { return link.title }
        // 最近 15 分钟内读到过电量，说明耳机在广播，只是没有和手机连成音频设备。
        if let last = lastReading, Date().timeIntervalSince(last) < 900 { return "仅检测到广播" }
        return scanning ? "正在查找耳机" : "未连接"
    }

    @Published private var lastBroadcast: Date?
    private var vendorPeers: [UUID: (peripheral: CBPeripheral, seen: Date)] = [:]

    func updateAudioRoute() {
        let routed = AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType) &&
                Self.matchesTarget($0.portName)
        }
        if audioRouted != routed { audioRouted = routed }
        syncUsage()
    }

    /// 只在耳机连着（音频输出到耳机）或最近 15 分钟内读到过电量时才定时扫描。
    /// 耳机没连接、也没在广播时，定时扫描只会空转耗电。手动刷新不受影响。
    private var shouldRefreshPeriodically: Bool {
        if audioRouted { return true }
        guard let last = lastReading else { return false }
        return Date().timeIntervalSince(last) < 900
    }

    /// 音频路由到耳机或离开耳机时：记录使用时长，连上时立即读一次电量，断开时停止定时刷新。
    private func audioRouteChanged() {
        if !audioRouted { WidgetMetrics.storeEnd(nil) }
        routeAdvice()
        if breakEnabled { updateBreak() }
        fasterEar = nil
        alertedImbalance = false
        log(audioRouted ? "耳机已连接" : "耳机已断开", selectedID)
        syncUsage()
        scheduleRefresh()
        if !audioRouted, liveActivityEnabled, liveActivity.active, let lastReading,
           Date().timeIntervalSince(lastReading) < 900 { syncLiveActivity() }
        if audioRouted, foreground, !saving, !scanning, !checkingRoute { refresh() }
    }

    /// 更新使用记录。开始或结束一段时立即保存，其余只更新“最后确认时间”，每 5 分钟落盘一次。
    private func syncUsage(_ readings: [BatteryPart: Int]? = nil) {
        let now = Date()
        let change = usageWorking.update(connected: audioRouted, now: now)
        if let readings, audioRouted { usageWorking.recordLevels(readings, at: now) }
        let drainChanged = usageWorking.sessions.last?.leftDrain?.used != usage.sessions.last?.leftDrain?.used ||
            usageWorking.sessions.last?.rightDrain?.used != usage.sessions.last?.rightDrain?.used
        if change != nil || drainChanged || now.timeIntervalSince(lastUsageSave) >= 300 {
            usage = usageWorking
            UsageStore.save(usageWorking)
            lastUsageSave = now
            WidgetMetrics.storeUsage(usageWorking.duration(in: DateInterval(start: Calendar.current.startOfDay(for: now), end: now)), at: now)
        }
    }

    func clearUsage() {
        WidgetMetrics.storeUsage(0, at: Date())
        scenes = [:]
        cancelAdvice("habitCharge")
        cancelAdvice("forgotten")
        usageWorking.clear()
        fasterEar = nil
        alertedImbalance = false
        usageWorking.update(connected: audioRouted, now: Date())
        usage = usageWorking
        UsageStore.save(usageWorking)
    }

    private func scheduleRefresh() {
        scheduledRefresh?.cancel()
        scheduledRefresh = nil
        guard foreground, !recorder.running, state == .poweredOn, !saving, refreshInterval > 0, shouldRefreshPeriodically else { return }
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.scheduledRefresh = nil
            guard self.shouldRefreshPeriodically else { return }
            if !self.scanning && !self.reading && self.pendingCommand == nil && !self.probing { self.refresh() }
            else { self.scheduleRefresh() }
        }
        scheduledRefresh = task
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(cadence), execute: task)
    }

    func detectControls() {
        guard state == .poweredOn, pendingCommand == nil else { return }
        if link == .idle {
            var peers = central.retrieveConnectedPeripherals(withServices: [UUIDs.samsung])
            let tracked = Set(peers.map(\.identifier))
            let cutoff = Date().addingTimeInterval(-30)
            peers += vendorPeers.values.filter { $0.seen > cutoff && !tracked.contains($0.peripheral.identifier) }.map(\.peripheral)
            let model = self.model
            if let index = model.controlPeerIndex(names: peers.map(\.name), selectedName: deviceName) {
                let peer = peers[index]
                _ = register(peer, advertisedName: peer.name, rssi: nil, samsung: true, connectable: true, assumeBuds: true)
                connect(to: peer.identifier, preservingSelection: true)
                return
            }
            log("控制通道检测", selectedID, ["系统三星服务候选数": String(peers.count)])
            if let selectedID, let peer = peripherals[selectedID],
               let candidate = devices.first(where: { $0.id == selectedID && $0.target }) {
                _ = register(peer, advertisedName: candidate.name, rssi: candidate.rssi, samsung: true,
                             connectable: true, assumeBuds: true)
                connect(to: selectedID)
                return
            }
        }
        refresh()
    }

    // MARK: 控制通道探测

    /// 一次完整的控制通道探测：向系统查询已连接外设、注册连接事件、扫描、开启传输桥接后连接，
    /// 然后列出全部服务和特征并订阅通知。每一步都写入诊断记录，最后给出结论。
    func probeControlChannel() {
        guard !finding, !recorder.running, state == .poweredOn, !probing, pendingCommand == nil else { return }
        probing = true
        probeStats = ProbeStats()
        probeTimers.forEach { $0.cancel() }
        probeTimers.removeAll()
        log("控制通道探测开始", selectedID, environmentFields())

        for output in AVAudioSession.sharedInstance().currentRoute.outputs {
            log("音频输出", nil, ["名称": output.portName, "类型": output.portType.rawValue, "UID": output.uid])
        }
        var systemPeers = Set<UUID>()
        for service in UUIDs.probeServices {
            let found = central.retrieveConnectedPeripherals(withServices: [service])
            systemPeers.formUnion(found.map(\.identifier))
            log("系统已连接外设查询", nil, [
                "服务": service.uuidString, "数量": String(found.count),
                "设备": found.map { "\($0.name ?? "未命名") \($0.identifier.uuidString)" }.joined(separator: "; ")
            ])
        }
        probeStats.retrievedPeers = systemPeers.count
        central.registerForConnectionEvents(options: [.serviceUUIDs: UUIDs.probeServices])
        log("已注册系统连接事件", nil, ["服务": UUIDs.probeServices.map(\.uuidString).joined(separator: ", ")])

        suppressAutomaticConnection = false
        if link == .connected, let active {
            inspect(active)
        } else {
            beginScan()
        }
        schedule(after: 13) { [weak self] in self?.probeConnectStep() }
        schedule(after: 36) { [weak self] in self?.finishProbe() }
    }

    private func schedule(after seconds: Double, _ work: @escaping () -> Void) {
        let item = DispatchWorkItem(block: work)
        probeTimers.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func probeConnectStep() {
        guard probing else { return }
        log("探测设备清单", nil, [
            "数量": String(devices.count),
            "设备": devices.map { "\($0.name)|\($0.target ? "Buds" : "-")|\($0.samsung ? "三星" : "-")|\($0.connectable ? "可连接" : "不可连接")" }
                .joined(separator: "; ")
        ])
        guard link == .idle else { return }
        var candidate = devices.first { $0.target && $0.connectable }
        if candidate == nil {
            outer: for service in UUIDs.probeServices {
                for peer in central.retrieveConnectedPeripherals(withServices: [service]) where Self.matchesTarget(peer.name ?? "") {
                    candidate = register(peer, advertisedName: peer.name, rssi: nil, samsung: true, connectable: true, assumeBuds: true)
                    break outer
                }
            }
        }
        if candidate == nil { candidate = devices.first { $0.samsung && $0.connectable } }
        if let candidate {
            connect(to: candidate.id, preservingSelection: true)
        } else {
            log("探测没有可连接的候选外设", nil)
        }
    }

    private func finishProbe() {
        guard probing else { return }
        let stats = probeStats
        let verdict: String
        if stats.controlFound {
            verdict = "找到可写的三星控制特征，可以尝试发送命令。"
        } else if stats.connected {
            verdict = stats.services.isEmpty
                ? "BLE 已连接，但没有发现任何服务。"
                : "BLE 已连接，但没有三星控制服务（A7A473E9 / A7A48311），耳机不通过 BLE 接受控制命令。"
        } else if stats.connectAttempts > 0 {
            verdict = "已尝试 BLE 连接但没有成功。最后错误：\(stats.lastError ?? "无回调，连接超时")"
        } else if stats.samsungAdvertisements > 0 && stats.connectableSamsung == 0 {
            verdict = "只收到不可连接的三星广播，iOS 无法与耳机建立 BLE 连接，BLE 路径不可行。"
        } else if stats.samsungAdvertisements == 0 {
            verdict = "没有收到三星广播。请打开充电盒、让耳机靠近 iPhone 后重试。"
        } else {
            verdict = "没有可连接的候选外设。"
        }
        log("控制通道探测结论", selectedID, [
            "结论": verdict,
            "系统已连接外设数": String(stats.retrievedPeers),
            "三星广播数": String(stats.samsungAdvertisements),
            "可连接的三星广播数": String(stats.connectableSamsung),
            "系统连接事件数": String(stats.connectionEvents),
            "连接尝试次数": String(stats.connectAttempts),
            "BLE 已连接": stats.connected ? "是" : "否",
            "服务": stats.services.joined(separator: ", "),
            "找到控制特征": stats.controlFound ? "是" : "否",
            "通知特征数": String(stats.notifyCharacteristics),
            "收到通知数": String(stats.notificationsReceived)
        ])
        probing = false
        status = verdict
    }

    /// 向耳机发只读版本查询，看它是否有任何回应。
    func sendVersionQuery() {
        send(.versionQuery())
    }

    /// 显示名称：识别出型号用型号名，否则用通用名称。
    @Published private(set) var boxNotice = 0
    private var boxGate = BoxNoticeGate()
    private var receivedBox = false
    var displayName: String { displayModel.name }
    var localName: String {
        let name = AppearanceSettings.shared.nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? displayName : name
    }

    /// “声音”和“功能”页是否显示：手动打开，或者已经发现可写的控制通道（说明这副耳机在 iPhone 上可控）。
    var controlsVisible: Bool { showControls || control != nil }

    var canControl: Bool {
        link == .connected && trustedTarget &&
            !reading && control != nil && pendingCommand == nil
    }

    /// 控制不可用时，界面上显示的具体原因。
    var controlUnavailableReason: String {
        if state != .poweredOn { return radioStatus }
        if probing { return "正在探测控制通道，请稍候。" }
        if reading { return "正在读取耳机的数据服务。" }
        if link == .connecting { return "正在建立 BLE 连接。" }
        if link == .idle {
            return lastBroadcast != nil
                ? "耳机只发出不可连接的广播，iOS 无法与它建立数据连接，只能读取电量。"
                : "还没有找到耳机的数据连接。打开充电盒，点「检测控制通道」。"
        }
        if control == nil { return "已连接，但耳机没有提供可写入的三星控制特征。" }
        return "控制通道暂时忙碌。"
    }

    private func resetControl() {
        control = nil
        pendingCommand = nil
        pendingUpdate = nil
        controlMessage = nil
        notifying.removeAll()
    }

    /// 发送一条设置。写入成功后才调用 `update` 更新“上次发送的值”。
    @discardableResult
    func send(_ command: BudsCommand, update: ((inout ControlSettings) -> Void)? = nil) -> Bool {
        guard canControl, let active, let control, active.state == .connected else {
            log("控制命令被拒绝", selectedID, [
                "操作": command.name, "原因": controlUnavailableReason,
                "连接": link.title, "已识别为三星耳机": trustedTarget ? "是" : "否",
                "控制特征": control == nil ? "无" : "有"
            ])
            controlMessage = controlUnavailableReason
            return false
        }
        let response = control.properties.contains(.write)
        guard response || active.canSendWriteWithoutResponse else {
            controlMessage = "蓝牙繁忙，请稍后再试。"
            log("控制命令被拒绝", active.identifier, ["操作": command.name, "原因": "写入队列已满"])
            return false
        }
        log("发送控制命令", active.identifier, [
            "操作": command.name, "帧": command.hex, "写入方式": response ? "withResponse" : "withoutResponse",
            "特征属性": DiagnosticValue.properties(control.properties)
        ])
        if response {
            pendingCommand = command
            pendingUpdate = update
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak control] in
                guard let self, let control, self.control === control, self.pendingCommand == command else { return }
                self.log("控制写入超时", self.selectedID, ["操作": command.name])
                self.disconnect()
                self.resetControl()
            }
            controlMessage = "正在发送「\(command.name)」…"
            active.writeValue(command.frame, for: control, type: .withResponse)
        } else {
            active.writeValue(command.frame, for: control, type: .withoutResponse)
            if let update { update(&settings) }
            controlMessage = "已发送「\(command.name)」。耳机不会回报状态，请以听感为准。"
        }
        return true
    }

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var active: CBPeripheral?
    private var trustedTarget = false
    private var selectedID: UUID?
    private var advertisedToken: Data?
    let radar = RadarSignal()
    @Published private(set) var finding = false
    var canFind: Bool {
        foreground && !scanning && !reading && !probing && !recorder.running &&
            state == .poweredOn && advertisedToken != nil && pendingCommand == nil
    }

    func startFinding() {
        guard canFind else { return }
        scheduledRefresh?.cancel()
        radar.clear()
        finding = true
        scanStarted = Date()
        callbacks = 0
        startPassiveScan()
        regularScan = true
        log("近距离查找开始", nil)
        let end = DispatchWorkItem { [weak self] in self?.endFinding() }
        scanDeadline = end
        DispatchQueue.main.asyncAfter(deadline: .now() + 60, execute: end)
    }

    func endFinding() {
        guard finding else { return }
        stopScan()
        scheduleRefresh()
    }
    private var broadcastLevels: [BatteryPart: Int] = [:]
    private var suppressAutomaticConnection = false
    private var scanDeadline: DispatchWorkItem?
    private var connectionDeadline: DispatchWorkItem?
    private var readDeadline: DispatchWorkItem?
    private var pendingServices: Set<ObjectIdentifier> = []
    private var pendingDescriptors: Set<ObjectIdentifier> = []
    private var pendingReads: Set<ObjectIdentifier> = []
    private var pendingFormats: Set<ObjectIdentifier> = []
    private var serviceLabels: [ObjectIdentifier: String] = [:]
    private var characteristicLabels: [ObjectIdentifier: String] = [:]
    private var batteryCharacteristics: Set<ObjectIdentifier> = []
    private var modelCharacteristics: Set<ObjectIdentifier> = []
    private var descriptions: [ObjectIdentifier: BatteryDescription] = [:]
    private var values: [ObjectIdentifier: Int] = [:]
    private var advertisements: [UUID: (fields: [String: String], time: Date)] = [:]
    private var listening = false

    override init() {
        super.init()
        if usageWorking.sessions.last?.isOpen == true {
            usageWorking.closeOpenSession()
            usage = usageWorking
            UsageStore.save(usageWorking)
        }
        if let previous = Reading.cached {
            levels[.left] = previous.left
            levels[.right] = previous.right
            levels[.chargingCase] = previous.box
        }
        let prefs = SystemPreferences()
        prefs.save(energy)
        prefs.save(fullParts)
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            UserDefaults.standard.set(version, forKey: "appSettingsVersion")
        }
        central = CBCentralManager(delegate: self, queue: .main)
        policyChanged()
        learnPower(now: Date(), notify: false)
        log("应用启动", nil, environmentFields())
        if breakEnabled {
            // Discard a timer from a previous process before checking the current route.
            alerts.scheduleBreak(minutes: nil) { _ in }
            updateAudioRoute()
        }
    }

    var radioStatus: String {
        switch state {
        case .poweredOn: return "蓝牙已开启"
        case .poweredOff: return "蓝牙已关闭"
        case .unauthorized: return "未授予蓝牙权限"
        case .unsupported: return "设备不支持蓝牙"
        case .resetting: return "蓝牙正在重置"
        case .unknown: return "正在检查蓝牙"
        @unknown default: return "蓝牙暂不可用"
        }
    }

    /// 用户点刷新：先清掉界面上的电量，进入“读取中”，等本轮的新结果，不显示旧值。
    func manualRefresh() {
        guard !finding, foreground, !recorder.running, state == .poweredOn, !reading, pendingCommand == nil else { return }
        levels = [:]
        batterySource = [:]
        awaitingFresh = true
        log("手动刷新", selectedID)
        refresh()
    }

    func refresh() {
        guard !finding, foreground, !recorder.running, state == .poweredOn, !reading, pendingCommand == nil else { return }
        checkingRoute = true
        updateAudioRoute()
        checkingRoute = false
        scheduleRefresh()
        broadcastLevels = [:]
        clearsStaleOnFinish = true
        earlyStopScheduled = false
        if link == .connected, let active {
            inspect(active)
            beginScan()
        } else {
            suppressAutomaticConnection = false
            beginScan()
        }
    }

    private func applySystemPreferences() {
        let prefs = SystemPreferences()
        let policy = prefs.energy
        let parts = prefs.full
        if alertThreshold != prefs.threshold { alertThreshold = prefs.threshold }
        if fullParts != parts { fullParts = parts }
        if alertsEnabled != prefs.alerts { alertsEnabled = prefs.alerts }
        // Settings can enable notifications before the app has ever launched.
        if alertsEnabled && !checkedAlertPermission { checkAlertPermission() }
        if energy != policy { energy = policy }
        if refreshInterval != prefs.refresh { refreshInterval = prefs.refresh }
        if backgroundBattery != prefs.background { backgroundBattery = prefs.background }
        if liveActivityEnabled != prefs.live { liveActivityEnabled = prefs.live }
        else if !liveActivityEnabled && liveActivity.active { syncLiveActivity(force: true) }
    }

    func resume() {
        applySystemPreferences()
        if !foreground {
            if awaitingFresh || clearsStaleOnFinish { lastRefreshEnd = .distantPast }
            if recorder.running, let start = recorder.trial?.started, Date().timeIntervalSince(start) >= Self.trialLimit {
                finishTrial("timeout")
            }
            endMonitoring("foreground")
            log("回到前台", nil, ["后台电量帧": String(backgroundPackets)])
            recorder.note("foreground")
            if !recorder.running { stopScan() }
        }
        foreground = true
        policyChanged()
        updateAudioRoute()
        scheduleRefresh()
        // 短时间内切换页面或重新激活时合并自动刷新，手动刷新不受限制。
        if state == .poweredOn, !scanning { refreshOnShow() }
    }

    func pause() {
        endFinding()
        guard foreground else { return }
        foreground = false
        scheduledRefresh?.cancel()
        backgroundPackets = 0
        closeRegularScan()
        guard #available(iOS 26.0, *) else { stopBackground("requiresIOS26"); return }
        guard !saving || recorder.running else { stopBackground("energyPolicy"); return }
        guard backgroundBattery else { stopBackground("disabled"); return }
        guard state == .poweredOn, advertisedToken != nil else { stopBackground("noTarget"); return }
        guard liveActivityEnabled, liveActivity.active else { stopBackground("noLiveActivity"); return }
        activityObserver = liveActivity.observeEnd { [weak self] in self?.stopBackground("activityEnded") }
        guard activityObserver != nil else { stopBackground("activityMissing"); return }
        backgroundStarted = Date()
        lastSignal = Date()
        callbacks = 0
        batteryUpdates = 0
        startPassiveScan()
        if !recorder.running { checkSilence(after: 180) }
        log("后台监听开始", nil)
        recorder.note("background", background: true)
    }

    func scanNearby() {
        guard !finding, state == .poweredOn else { return }
        beginScan()
    }

    func disconnect() {
        guard let active, link == .connected || link == .connecting else { return }
        suppressAutomaticConnection = true
        connectionDeadline?.cancel()
        finishRead()
        descriptions.removeAll()
        values.removeAll()
        updateLevels()
        link = .closing
        central.cancelPeripheralConnection(active)
    }

    func connect(to id: UUID, preservingSelection: Bool = false) {
        guard state == .poweredOn, link == .idle,
              let peripheral = peripherals[id],
              let candidate = devices.first(where: { $0.id == id }) else { return }
        if candidate.target, !preservingSelection || selectedID == nil { select(candidate) }
        guard candidate.connectable else { return }
        active = peripheral
        deviceName = candidate.name
        trustedTarget = candidate.target
        peripheral.delegate = self
        link = .connecting
        status = "正在连接耳机的数据服务。"
        log("连接请求", id, [
            "名称": candidate.name, "传输桥接": "开启",
            "系统连接状态": String(describing: peripheral.state.rawValue),
            "可连接广播": candidate.connectable ? "是" : "否"
        ])
        probeStats.connectAttempts += 1
        // 传输桥接让 iOS 把同一设备的经典蓝牙和 BLE 当作一个设备，可能暴露经典蓝牙一侧的 GATT。
        central.connect(peripheral, options: [CBConnectPeripheralOptionEnableTransportBridgingKey: true])
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, self.active?.identifier == id, self.link == .connecting else { return }
            self.log("连接超时", id)
            self.disconnect()
            self.status = "BLE 连接超时。请打开充电盒，再点刷新。"
        }
        connectionDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: deadline)
    }

    /// 记录识别出的型号。型号变化时保存并写入日志。
    func selectDisplayModel(_ selection: BudsModel?) {
        guard manualModel != selection else { return }
        manualModel = selection
        UserDefaults.standard.set(selection?.id, forKey: BudsModel.overrideKey)
        log("切换显示型号", selectedID, ["选择": selection?.id ?? "自动", "识别": model.id, "显示": displayName])
        refreshModelPresentation()
    }

    private func refreshModelPresentation() {
        if var reading = Reading.cached,
           reading.deviceName != displayName || reading.artwork != displayModel.imageName {
            reading.deviceName = displayName
            reading.artwork = displayModel.imageName
            reading.save()
            if Reading.defaults != nil { WidgetCenter.shared.reloadAllTimelines() }
        }
        if liveActivityEnabled, liveActivity.active, lastReading != nil {
            syncLiveActivity(force: true)
        }
    }

    private func setModel(_ newModel: BudsModel, source: String) {
        guard newModel != .unknown, newModel != model else { return }
        model = newModel
        if manualModel == nil { refreshModelPresentation() }
        UserDefaults.standard.set(newModel.id, forKey: "detectedModelID")
        log("识别型号", selectedID, ["型号": newModel.name, "型号编号": newModel.modelNumbers.joined(separator: ", "), "依据": source])
    }

    /// 切到“耳机”页或回到前台时调用：没有在扫描就立即读一次电量。
    func refreshOnShow() {
        guard !saving, state == .poweredOn, !scanning, !reading,
              Date().timeIntervalSince(lastRefreshEnd) >= 30 else { return }
        refresh()
    }

    private func beginScan(startup: Bool = false) {
        guard foreground, !recorder.running else { return }
        stopScan()
        noteScan()
        startupScan = startup
        receivedBox = false
        earlyStopScheduled = false
        regularScan = true
        scanStarted = Date()
        callbacks = 0
        lastTargetFrame = nil
        advertisements.removeAll()
        lastProcessed.removeAll()
        devices.removeAll { $0.id != active?.identifier && $0.id != selectedID }
        peripherals = peripherals.filter { $0.key == active?.identifier || $0.key == selectedID }
        scanning = true
        listening = true
        refreshing = true
        if link == .idle { status = "正在查找三星 Galaxy Buds。" }

        let connected = central.retrieveConnectedPeripherals(withServices: [UUIDs.samsung, UUIDs.battery, UUIDs.information])
        for peripheral in connected {
            let candidate = register(peripheral, advertisedName: nil, rssi: nil, samsung: false, connectable: true)
            if candidate.target || captureAll {
                log("系统已连接的 GATT 外设", peripheral.identifier, ["名称": candidate.name])
            }
        }

        log("开始扫描", nil, ["范围": captureAll ? "所有附近 BLE 广播" : "耳机候选广播"])
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        connectAutomatically()
        let deadline = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if (self.clearsStaleOnFinish || self.startupScan), !self.broadcastLevels.isEmpty {
                self.lastRefreshEnd = Date()
            }
            if self.clearsStaleOnFinish || self.startupScan {
                if !self.receivedBox && !self.probing { self.boxGate.missedBox() }
                self.misses = self.broadcastLevels.isEmpty && self.values.isEmpty ? min(4, self.misses + 1) : 0
                self.scheduleRefresh()
            }
            self.stopScan()
            self.log("首轮扫描结束", nil, ["发现数量": String(self.devices.count),
                "时长毫秒": String(Int(Date().timeIntervalSince(self.scanStarted) * 1000)),
                "回调次数": String(self.callbacks)])
            // 只有刷新（开始时清空过广播电量）才清掉过期的部分；诊断页的重新扫描不清。
            if self.clearsStaleOnFinish { self.updateLevels(scanFinished: true) }
            self.clearsStaleOnFinish = false
            self.awaitingFresh = false
            if self.link == .idle && self.broadcastLevels.isEmpty {
                self.status = "本次未收到电量广播。打开充电盒后可重新刷新。"
            }
        }
        scanDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: deadline)
    }

    /// 收到耳机的电量广播且耳机不可连接时调用：既然连不上，再扫下去也拿不到更多数据，
    /// 等 2 秒收齐交替发送的几帧后就结束本轮刷新，不用扫满 12 秒。
    /// 只用于刷新；诊断扫描、控制通道探测、降噪实验、记录所有广播时不提前结束。
    private func finishRefreshEarly() {
        guard clearsStaleOnFinish || startupScan, !earlyStopScheduled, !probing, !captureAll, !recorder.running,
              link == .idle, let deadline = scanDeadline, !deadline.isCancelled else { return }
        earlyStopScheduled = true
        log("提前结束刷新", selectedID, ["原因": "已收到电量广播，耳机不可连接"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: deadline)
    }

    private func stopScan() {
        scanAccumulated = scanSeconds
        scanBegan = nil
        if finding {
            finding = false
            log("近距离查找结束", nil, ["回调次数": String(callbacks)])
        }
        closeRegularScan()
        scanDeadline?.cancel()
        lastPassiveBattery = nil
        lastTargetFrame = nil
        if central?.isScanning == true { central.stopScan() }
        scanning = false
        listening = false
        refreshing = false
    }

    @discardableResult
    private func register(_ peripheral: CBPeripheral, advertisedName: String?, rssi: Int?, samsung: Bool,
                          model: BudsModel? = nil, connectable: Bool, fallbackName: String? = nil,
                          detail: String? = nil, assumeBuds: Bool = false) -> NearbyDevice {
        let id = peripheral.identifier
        let old = devices.first { $0.id == id }
        let names = [advertisedName, peripheral.name].compactMap { $0 }
        let known = names.first(where: Self.matchesTarget) ?? names.first
        let oldNamed = old?.named == true
        // 没有名字时，用厂商推断的称呼加标识后四位，方便区分同类设备。
        let inferred = fallbackName.map { "\($0) · \(String(id.uuidString.suffix(4)))" }
        let name = known ?? (oldNamed ? (old?.name ?? "未命名设备") : (inferred ?? old?.name ?? "未命名设备"))
        // 型号来源：广播里的型号编号 > 名称 > 之前已识别的结果。任何一种识别出三星耳机，就算目标设备。
        let nameModel = names.lazy.map { BudsModel.detect(modelNumber: nil, name: $0) }.first { $0 != .unknown }
        let resolved = [model, nameModel, old?.model].compactMap { $0 }.first { $0 != .unknown }
        var candidate = NearbyDevice(
            id: id, name: name, rssi: rssi ?? old?.rssi,
            target: resolved != nil || assumeBuds || old?.target == true || names.contains(where: Self.matchesTarget),
            samsung: samsung || old?.samsung == true, connectable: connectable
        )
        candidate.model = resolved ?? .unknown
        candidate.named = known != nil || oldNamed
        candidate.detail = old?.detail ?? detail
        peripherals[id] = peripheral
        if let index = devices.firstIndex(where: { $0.id == id }) {
            if old?.name != name || old?.target != candidate.target || old?.samsung != candidate.samsung
                || old?.model != candidate.model
                || old?.connectable != candidate.connectable || abs((old?.rssi ?? -150) - (candidate.rssi ?? -150)) >= 5 {
                devices[index] = candidate
            }
        } else {
            devices.append(candidate)
        }
        return candidate
    }

    private static func matchesTarget(_ value: String) -> Bool {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if BudsModel.detect(modelNumber: nil, name: name) != .unknown { return true }
        // 以型号编号命名的设备，例如 “SM-R510”。
        return name.range(of: #"^SM-R\d{3}[A-Z]?( \([0-9A-F]{4}\))?$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private func connectAutomatically() {
        guard listening, link == .idle, !suppressAutomaticConnection else { return }
        let matches = devices.filter(\.target)
        if let selected = matches.first(where: { $0.id == selectedID }) {
            if selected.connectable { connect(to: selected.id) }
        } else if selectedID == nil, matches.count == 1, let match = matches.first {
            select(match)
            if match.connectable { connect(to: match.id) }
        }
    }

    private func select(_ candidate: NearbyDevice) {
        guard selectedID != candidate.id else { return }
        boxGate = BoxNoticeGate()
        if selectedID != nil {
            misses = 0
            cancelAdvice("habitCharge")
            cancelAdvice("forgotten")
            finishTrial("deviceChanged")
            usageWorking.closeOpenSession()
            fasterEar = nil
            alertedImbalance = false
            syncUsage()
            alerts.reset()
            chargeTrackers = [:]
            charging = [:]
            levels = [:]
            batterySource = [:]
            lastReading = nil
        }
        selectedID = candidate.id
        lastBroadcast = nil
        deviceName = candidate.named ? candidate.name : (candidate.model == .unknown ? "Galaxy Buds" : candidate.model.name)
        advertisedToken = nil
        broadcastLevels = [:]
        setModel(candidate.model, source: "选择设备")
        updateLevels()
        log("选择耳机", candidate.id, ["名称": candidate.name, "型号": candidate.model == .unknown ? "未识别" : candidate.model.name])
    }

    // 从选中的耳机身份学到一个 6 字节标识，之后只接收匹配这个标识的广播。
    private func receiveBattery(_ data: Data, from candidate: NearbyDevice) -> AdvertisedBattery? {
        let selected = selectedID == candidate.id && candidate.target
        guard selected || advertisedToken != nil,
              let decoded = AdvertisementDecoder.decode(data, tokens: advertisedToken.map { [$0] } ?? []),
              let token = decoded.token else { return nil }
        if advertisedToken == nil, selected, decoded.hasBatteryValues { advertisedToken = token }
        guard advertisedToken == token else { return nil }
        applyBattery(decoded)
        return decoded
    }

    private func applyBattery(_ decoded: AdvertisedBattery) {
        processedTotal += 1
        if lastBroadcast == nil { lastBroadcast = Date() }
        // 广播电量区顺序：充电盒、左耳、右耳。
        let parts: [(part: BatteryPart, level: Int?)] = [
            (.chargingCase, decoded.caseLevel), (.left, decoded.a), (.right, decoded.b)
        ]
        for (index, entry) in parts.enumerated() {
            var level = entry.level
            var flagged = false
            // 带 0x80 标志的字节：只有换算后的电量和上次读数接近时才采信。
            if level == nil, index < decoded.rawValues.count,
               let candidate = AdvertisementDecoder.chargingCandidate(decoded.rawValues[index]),
               let known = levels[entry.part], abs(known - candidate) <= 15 {
                level = candidate
                flagged = true
            }
            broadcastLevels[entry.part] = level
            trackCharge(entry.part, level: level, flagged: flagged, decoded: decoded)
        }
        updateLevels()
        let normal = foreground && !probing && !recorder.running && (clearsStaleOnFinish || startupScan)
        if normal && broadcastLevels[.chargingCase] != nil { receivedBox = true }
        if boxGate.observe(box: broadcastLevels[.chargingCase], now: Date(), eligible: normal) {
            boxNotice += 1
        }
        if link == .idle, !broadcastLevels.isEmpty {
            let message = "已从耳机的 BLE 广播读取电量。"
            if status != message { status = message }
        } else if link == .idle, broadcastLevels.isEmpty {
            status = "已收到耳机广播，电量暂不可用。"
        }
    }

    private func trackCharge(_ part: BatteryPart, level: Int?, flagged: Bool, decoded: AdvertisedBattery) {
        var tracker = chargeTrackers[part] ?? ChargeTracker()
        let changed = tracker.update(level: level, flagged: flagged, now: Date())
        chargeTrackers[part] = tracker
        guard changed else { return }
        charging[part] = tracker.isCharging
        // 记录完整帧，方便用真机的插拔对比确认广播里是否有充电标志。
        log("充电状态变化", selectedID, [
            "部分": part.rawValue,
            "状态": tracker.isCharging ? "充电中" : "未充电",
            "依据": tracker.reason,
            "电量": level.map(String.init) ?? "无",
            "电量区原始值": DiagnosticValue.display(Data(decoded.rawValues)),
            "状态字节": decoded.status.map { String(format: "%02X", $0) } ?? "无",
            "尾部字节": DiagnosticValue.display(Data(decoded.suffix)),
            "完整帧": decoded.frameHex
        ])
    }

    private func inspect(_ peripheral: CBPeripheral) {
        resetControl()
        reading = true
        status = "正在查找 GATT 服务和可识别的电池电量。"
        pendingServices.removeAll()
        pendingDescriptors.removeAll()
        pendingReads.removeAll()
        pendingFormats.removeAll()
        batteryCharacteristics.removeAll()
        modelCharacteristics.removeAll()
        descriptions.removeAll()
        values.removeAll()
        updateLevels()
        serviceLabels.removeAll()
        characteristicLabels.removeAll()
        log("发现 GATT 服务", peripheral.identifier)
        peripheral.discoverServices(nil)
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, self.active?.identifier == peripheral.identifier, self.reading else { return }
            self.log("GATT 读取超时", peripheral.identifier)
            self.finishRead()
            self.status = "部分 GATT 请求超时。未确认的电量暂不可用。"
        }
        readDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: deadline)
    }

    private func finishReadIfReady() {
        if pendingServices.isEmpty && pendingDescriptors.isEmpty && pendingReads.isEmpty && pendingFormats.isEmpty {
            finishRead()
        }
    }

    private func finishRead() {
        readDeadline?.cancel()
        guard reading else { return }
        reading = false
        if !trustedTarget {
            status = "此设备尚未确认为三星 Galaxy Buds。诊断页可查看已发现的服务。"
        } else if levels.isEmpty {
            status = "本次未读到能确认归属的电量。打开充电盒后可再试。"
        } else {
            status = "已读取 \(levels.count) 项电量。"
        }
    }

    /// 把读数写给小组件并请求刷新。电量或充电状态变化时立即写入，没变化时每 60 秒确认一次读取时间。
    private var lastWidgetReload = Date.distantPast
    private func shareReading(_ current: [BatteryPart: Int], force: Bool = false) {
        let now = Date()
        let charge = [isCharging(.left), isCharging(.right), isCharging(.chargingCase)]
        let changed = levels != current || sharedCharge != charge
        guard force || changed || now.timeIntervalSince(lastShared ?? .distantPast) >= 60 else { return }
        Reading(date: now, left: current[.left], right: current[.right], box: current[.chargingCase],
                leftCharging: charge[0], rightCharging: charge[1], boxCharging: charge[2],
                deviceName: displayName, artwork: displayModel.imageName).save()
        sharedCharge = charge
        lastShared = now
        lastReading = now
        if Reading.defaults != nil, changed || force || now.timeIntervalSince(lastWidgetReload) >= 600 {
            lastWidgetReload = now
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// - Parameter scanFinished: 一轮刷新扫描结束时为 true。这时本轮没有收到数据的部分会从界面上清掉，
    ///   避免一直显示之前的旧电量（例如单耳使用后放回充电盒，盒盖合上不再广播）。
    private func updateLevels(scanFinished: Bool = false) {
        var current = broadcastLevels
        var sources = Dictionary(uniqueKeysWithValues: current.keys.map { ($0, "三星广播") })
        if trustedTarget {
            for (part, charge) in BatteryDescription.identifiedLevels(descriptions.map { ($0.value, values[$0.key]) })
                where current[part] == nil {
                current[part] = charge
                sources[part] = "GATT 电池服务"
            }
        }
        if !current.isEmpty { shareReading(current) }
        if !current.isEmpty, levels != current { levels = current }
        if !current.isEmpty, awaitingFresh { awaitingFresh = false }
        if !current.isEmpty {
            if foreground, !recorder.running, scheduledRefresh == nil { scheduleRefresh() }
            syncUsage(current)
            recordHistory(current)
            syncLiveActivity()
            evaluateAlerts()
            if energy.forgotten && (isCharging(.left) || isCharging(.right)) { cancelAdvice("forgotten") }
            if energy.habit && alertsEnabled {
                let low = [BatteryPart.left, .right].contains { (levels[$0] ?? 101) <= 30 && !isCharging($0) }
                if low != chargeEligible || (low && Date().timeIntervalSince(lastChargeCheck) >= 600) {
                    chargeEligible = low
                    lastChargeCheck = Date()
                    planCharge()
                }
            }
        }
        if !sources.isEmpty, batterySource != sources { batterySource = sources }
        if scanFinished {
            let dropped = Set(levels.keys).subtracting(current.keys)
            if !dropped.isEmpty {
                for part in dropped {
                    levels[part] = nil
                    batterySource[part] = nil
                    charging[part] = nil
                    chargeTrackers[part] = nil
                }
                log("清除过期电量", selectedID, ["部分": dropped.map(\.rawValue).sorted().joined(separator: "、"),
                                              "原因": "本轮扫描没有收到这部分的电量"])
            }
        }
    }

    private func finishConnection(_ peripheral: CBPeripheral, error: Error?) {
        guard active?.identifier == peripheral.identifier else { return }
        connectionDeadline?.cancel()
        finishRead()
        peripheral.delegate = nil
        resetControl()
        active = nil
        if selectedID == nil { deviceName = nil }
        descriptions.removeAll()
        values.removeAll()
        trustedTarget = false
        updateLevels()
        link = .idle
        suppressAutomaticConnection = true
        if let error {
            probeStats.lastError = DiagnosticValue.error(error)
            log("连接结束", peripheral.identifier, ["错误": DiagnosticValue.error(error)])
        } else {
            log("连接结束", peripheral.identifier)
        }
        if !status.contains("连接超时") {
            status = broadcastLevels.isEmpty ? "耳机的 BLE 连接已结束。点刷新可重新查找。" : "正在通过 BLE 广播接收电量。"
        }
    }

    private func log(_ event: String, _ device: UUID?, _ fields: [String: String] = [:]) {
        let entry = DiagnosticEvent(event: event, device: device, fields: fields)
        DiagnosticLogFile.shared.append(entry)
        // 界面上的记录合并后每秒刷新一次，避免扫描时每条广播都重绘页面。
        pendingEvents.append(entry)
        guard !eventFlushScheduled else { return }
        eventFlushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.flushEvents() }
    }

    private func flushEvents() {
        eventFlushScheduled = false
        guard !pendingEvents.isEmpty else { return }
        events.append(contentsOf: pendingEvents)
        pendingEvents.removeAll()
        if events.count > DiagnosticLogFile.maxEvents { events.removeFirst(events.count - DiagnosticLogFile.maxEvents) }
    }

    private func recordHistory(_ current: [BatteryPart: Int]) {
        var next = history
        let sample = BatterySample(date: Date(), left: current[.left], right: current[.right],
                                   box: current[.chargingCase], sessionStart: currentSession?.start)
        guard next.add(sample) else { return }
        history = next
        BatteryHistoryStore.save(next)
        learnPower(now: sample.date, notify: true)
        if let session = currentSession, !isCharging(.left), !isCharging(.right) {
            let fast = next.imbalance(since: session.start, now: sample.date)
            if fasterEar != fast {
                fasterEar = fast
                log("双耳放电对比", nil, ["耗电较快": fast?.rawValue ?? "无"])
            }
            if let fast, alertsEnabled, imbalanceAlerts, !alertedImbalance {
                alerts.imbalance(fast)
                alertedImbalance = true
                log("异常耗电提醒", nil, ["部件": fast.rawValue])
            }
        } else if fasterEar != nil { fasterEar = nil }
    }

    private func evaluateAlerts() {
        guard alertsEnabled else { return }
        alerts.evaluate(levels: levels, isCharging: { [unowned self] in self.isCharging($0) },
                        threshold: alertThreshold, fullParts: fullParts) { [weak self] message in
            self?.log("电量提醒", nil, ["信息": message])
        }
    }

    func clearHistory() {
        WidgetMetrics.storeEnd(nil)
        cancelAdvice("habitCharge")
        saveEndurance(EnduranceLog())
        caseLearning = CaseLearning(samples: [])
        notifiedContact = nil
        fasterEar = nil
        var next = history
        next.clear()
        history = next
        BatteryHistoryStore.save(next)
    }

    var liveActivityAllowed: Bool { liveActivity.available }

    /// 是否应当显示“充电中”。超过 15 分钟没有新读数时，不再显示。
    func isCharging(_ part: BatteryPart) -> Bool {
        guard charging[part] == true, let last = lastReading else { return false }
        return Date().timeIntervalSince(last) < 900
    }

    private func syncLiveActivity(force: Bool = false) {
        let now = Date()
        let finish = [BatteryPart.left, .right].compactMap { part -> Date? in
            guard audioRouted, !isCharging(part) else { return nil }
            return forecast(part, now: now)?.finish
        }.min()
        WidgetMetrics.storeEnd(finish)
        let state = BatteryActivityAttributes.ContentState(
            left: levels[.left], right: levels[.right], box: levels[.chargingCase], date: lastReading ?? now,
            leftCharging: levels[.left] == nil ? nil : isCharging(.left),
            rightCharging: levels[.right] == nil ? nil : isCharging(.right),
            boxCharging: levels[.chargingCase] == nil ? nil : isCharging(.chargingCase),
            deviceName: displayName, artwork: displayModel.imageName, estimatedEnd: finish
        )
        liveActivity.sync(enabled: liveActivityEnabled, state: state, force: force) { [weak self] message in
            self?.log("实时活动", nil, ["信息": message])
        }
    }

    func clearEvents() {
        pendingEvents.removeAll()
        events.removeAll()
        advertisements.removeAll()
        DiagnosticLogFile.shared.clear()
    }

    /// 导出内容：开头是环境信息，之后是磁盘上保存的全部记录（包含此前运行的）。
    func exportData() -> Data {
        let header = DiagnosticEvent(event: "导出信息", device: nil, fields: environmentFields())
        var data = DiagnosticEvent.line(header) ?? Data()
        data.append(DiagnosticLogFile.shared.read())
        return data
    }

    private func environmentFields() -> [String: String] {
        var fields = DeviceInfo.summary
        fields["休息提醒"] = breakEnabled ? "\(breakMinutes) 分钟" : "关"
        fields["充满提醒"] = alertsEnabled ? fullParts.map(\.rawValue).sorted().joined(separator: ",") : "关"
        fields["充电盒学习段数"] = String(caseLearning.ratios.count)
        fields["疑似接触异常"] = caseLearning.stalled?.rawValue ?? "无"
        fields["本次观测耗电"] = currentSession?.drainText ?? "无"
        fields["双耳耗电异常提醒"] = String(alertsEnabled && imbalanceAlerts)
        fields["耗电较快"] = fasterEar?.rawValue ?? "无"
        for part in BatteryPart.allCases {
            if let value = forecast(part, now: Date()) {
                fields["\(part.rawValue)预测"] = String(format: "%.1f 点/小时", value.perHour)
                    + "，历史段数 \(value.historicalRuns)，当前速度参与 \(value.usesCurrentRate)"
            }
        }
        fields["节能暂停"] = String(saving)
        fields["自适应间隔秒"] = String(cadence)
        fields["连续未读到电量"] = String(misses)
        fields["后台电量开关"] = String(backgroundBattery)
        fields["实时活动有效"] = String(liveActivity.active)
        fields["最近后台电量帧"] = String(backgroundPackets)
        fields["蓝牙状态"] = radioStatus
        fields["已选耳机"] = selectedID?.uuidString ?? "无"
        fields["音频输出"] = AVAudioSession.sharedInstance().currentRoute.outputs
            .map { "\($0.portName)(\($0.portType.rawValue))" }.joined(separator: ", ")
        fields["已识别电量"] = levels.isEmpty ? "无" : levels.map { "\($0.key.rawValue)=\($0.value)" }.sorted().joined(separator: ", ")
        fields["BLE 连接"] = link.title
        fields["控制特征"] = control == nil ? "无" : "有"
        return fields
    }
}

extension BluetoothMonitor: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
        scheduleRefresh()
        log("蓝牙状态", nil, ["状态": radioStatus])
        if state == .poweredOn {
            suppressAutomaticConnection = false
            if !saving { beginScan(startup: true) }
        } else {
            if foreground { finishTrial("bluetoothUnavailable") } else { stopBackground("bluetoothUnavailable") }
            stopScan()
            connectionDeadline?.cancel()
            finishRead()
            active?.delegate = nil
            resetControl()
            active = nil
            deviceName = nil
            selectedID = nil
            advertisedToken = nil
            broadcastLevels = [:]
            alerts.reset()
            trustedTarget = false
            updateLevels()
            link = .idle
            devices.removeAll()
            peripherals.removeAll()
            status = state == .unauthorized ? "请在 iPhone 的「设置」中允许本应用使用蓝牙。" : radioStatus
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard listening else { return }
        callbacks += 1
        callbackTotal += 1
        let id = peripheral.identifier
        let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        if finding {
            if let manufacturer, let token = advertisedToken, RSSI.intValue < 0,
               Date().timeIntervalSince(radar.last) >= 0.4,
               AdvertisementDecoder.manufacturerID(manufacturer) == 0x0075,
               AdvertisementDecoder.decode(manufacturer, tokens: [token])?.token == token {
                radar.receive(RSSI.intValue)
            }
            return
        }
        // Passive monitoring never registers nearby devices, connects, or records location.
        if recorder.running, let start = recorder.trial?.started,
           Date().timeIntervalSince(start) >= Self.trialLimit {
            finishTrial("timeout")
            if foreground { return }
        }
        if !foreground, !recorder.running, energy.night, callbacks % 64 == 1,
           energy.quiet(Calendar.current.component(.hour, from: Date())) {
            stopBackground("night")
            return
        }
        if !foreground || recorder.running {
            guard let manufacturer, AdvertisementDecoder.manufacturerID(manufacturer) == 0x0075,
                  let token = advertisedToken,
                  devices.contains(where: { $0.id == selectedID }) else { return }
            let decoded: AdvertisedBattery?
            if let cached = lastPassiveBattery, cached.token == token, cached.frame == manufacturer {
                decoded = cached
            } else {
                decoded = AdvertisementDecoder.decode(manufacturer, tokens: [token])
                if decoded?.token == token { lastPassiveBattery = decoded }
            }
            guard decoded?.token == token || (decoded == nil && id == selectedID) else { return }
            let framesBefore = recorder.count
            recorder.sample(manufacturer, battery: decoded, rssi: RSSI.intValue == 127 ? nil : RSSI.intValue,
                            connectable: (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue,
                            background: !foreground)
            // 新记下一帧时检查数据是否已经够用，够用就自动结束实验，不用扫满时限。
            if recorder.running, recorder.count != framesBefore, recorder.trial?.isComplete == true {
                finishTrial("complete")
                if foreground { return }
            }
            guard let decoded else { return }
            let now = Date()
            if !foreground {
                backgroundPackets += 1
                lastSignal = now
                if backgroundPackets == 1 { log("后台首帧", nil) }
            }
            guard passiveGate.accept(decoded.rawValues, at: now) else { return }
            if !foreground {
                guard liveActivity.active else { stopBackground("activityEnded"); return }
                batteryUpdates += 1
            }
            applyBattery(decoded)
            return
        }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        // Keep alternating payloads and connection changes. Only skip identical FE
        // manufacturer data during routine scans, never discovery or diagnostics.
        if (clearsStaleOnFinish || startupScan), !captureAll, !probing, id == selectedID,
           let manufacturer, (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue == false,
           advertisementData[CBAdvertisementDataServiceUUIDsKey] == nil,
           advertisementData[CBAdvertisementDataServiceDataKey] == nil {
            let now = Date()
            if let last = lastTargetFrame, last.id == id, last.name == name, last.data == manufacturer,
               now.timeIntervalSince(last.time) < 1 { return }
            lastTargetFrame = (id, manufacturer, name, now)
        } else if id == selectedID { lastTargetFrame = nil }
        let identity = AdvertisementDecoder.identity(localName: name, peripheralName: peripheral.name, manufacturer: manufacturer)
        let vendorMatch = identity.manufacturerID == 0x0075
        let serviceIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] ?? [:]
        let samsungService = serviceIDs.contains(UUIDs.samsung) || serviceData[UUIDs.samsung] != nil
        let budsAd = identity.model != .unknown || identity.likelyBuds
        let existing = devices.first { $0.id == id }

        // 附近的设备很多时，广播每秒成百上千条。和耳机无关的设备直接跳过，
        // 其他三星设备和“记录所有广播”时的杂项设备每秒最多处理一次，避免占满主线程。
        if !budsAd, existing?.target != true, active?.identifier != id {
            if !vendorMatch, !samsungService, !captureAll, existing == nil { return }
            let now = Date()
            if now.timeIntervalSince(lastProcessed[id] ?? .distantPast) < 1 { return }
            lastProcessed[id] = now
        }

        let rssi = RSSI.intValue == 127 ? nil : RSSI.intValue
        // 描述只在第一次需要时计算。
        let label = existing?.detail == nil
            ? DeviceLabeler.describe(
                manufacturer: manufacturer,
                serviceUUIDs: serviceIDs.map(\.uuidString) + serviceData.keys.map(\.uuidString),
                model: identity.model)
            : nil
        let candidate = register(peripheral,
            advertisedName: name, rssi: rssi,
            samsung: vendorMatch || samsungService,
            model: identity.model == .unknown ? nil : identity.model,
            connectable: (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue == true
                || peripheral.state == .connected,
            fallbackName: label?.title, detail: label?.detail
        )
        if candidate.target, candidate.id == selectedID, candidate.model != .unknown {
            setModel(candidate.model, source: "广播里的型号编号")
        }
        if candidate.connectable && (serviceIDs.contains(UUIDs.samsung) || serviceData[UUIDs.samsung] != nil) {
            vendorPeers = vendorPeers.filter { Date().timeIntervalSince($0.value.seen) < 30 }
            vendorPeers[peripheral.identifier] = (peripheral, Date())
        }
        if candidate.target { finder.sighting() }
        if candidate.target || candidate.samsung {
            probeStats.samsungAdvertisements += 1
            if candidate.connectable { probeStats.connectableSamsung += 1 }
        }
        connectAutomatically()
        let battery = manufacturer.flatMap { receiveBattery($0, from: candidate) }
        if battery != nil, !candidate.connectable, !broadcastLevels.isEmpty { finishRefreshEarly() }

        if candidate.target || candidate.samsung || captureAll || active?.identifier == candidate.id || battery != nil {
            let previous = advertisements[candidate.id]
            let now = Date()
            guard now.timeIntervalSince(previous?.time ?? .distantPast) >= 10 else { return }
            let fields = advertisementData.mapValues(DiagnosticValue.display)
            if previous?.fields != fields {
                advertisements[candidate.id] = (fields, now)
                var snapshot = fields
                snapshot["设备名称"] = candidate.name
                snapshot["名称来源"] = candidate.named ? "广播或系统" : "根据厂商推断"
                if let detail = candidate.detail { snapshot["广播描述"] = detail }
                snapshot["RSSI"] = rssi.map { String($0) } ?? "不可用"
                if let battery { snapshot["三星电量区原始值"] = DiagnosticValue.display(Data(battery.rawValues)) }
                log("BLE 广播", candidate.id, snapshot)
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard active?.identifier == peripheral.identifier, link == .connecting else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        connectionDeadline?.cancel()
        link = .connected
        probeStats.connected = true
        log("BLE 已连接", peripheral.identifier)
        inspect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finishConnection(peripheral, error: error)
    }

    /// 由 `registerForConnectionEvents` 触发：系统层面（含经典蓝牙桥接）有匹配服务的设备连上或断开。
    func centralManager(_ central: CBCentralManager, connectionEventDidOccur event: CBConnectionEvent,
                        for peripheral: CBPeripheral) {
        probeStats.connectionEvents += 1
        log("系统连接事件", peripheral.identifier, [
            "事件": event == .peerConnected ? "已连接" : "已断开",
            "名称": peripheral.name ?? "未命名",
            "系统连接状态": String(peripheral.state.rawValue)
        ])
        guard event == .peerConnected else { return }
        let candidate = register(peripheral, advertisedName: peripheral.name, rssi: nil, samsung: true, connectable: true)
        if probing, link == .idle, candidate.target { connect(to: peripheral.identifier, preservingSelection: true) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        finishConnection(peripheral, error: error)
    }
}

extension BluetoothMonitor: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard active === peripheral, characteristic === control, let command = pendingCommand else { return }
        let update = pendingUpdate
        pendingCommand = nil
        pendingUpdate = nil
        if error == nil, let update { update(&settings) }
        controlMessage = error == nil
            ? "「\(command.name)」已写入。耳机不会回报状态，请以听感为准。"
            : "「\(command.name)」写入失败，请导出诊断记录。"
        log("控制写入结果", peripheral.identifier, [
            "操作": command.name, "帧": command.hex,
            "结果": error.map(DiagnosticValue.error) ?? "写入成功"
        ])
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard active?.identifier == peripheral.identifier, reading else { return }
        if let error {
            probeStats.lastError = DiagnosticValue.error(error)
            log("服务发现失败", peripheral.identifier, ["错误": DiagnosticValue.error(error)])
            finishRead()
            return
        }
        probeStats.services = (peripheral.services ?? []).map { $0.uuid.uuidString }
        log("服务清单", peripheral.identifier, [
            "数量": String(peripheral.services?.count ?? 0),
            "服务": probeStats.services.joined(separator: ", ")
        ])

        for (index, service) in (peripheral.services ?? []).enumerated() {
            let key = ObjectIdentifier(service)
            let label = "\(service.uuid.uuidString) #\(index + 1)"
            serviceLabels[key] = label
            pendingServices.insert(key)
            log("GATT 服务", peripheral.identifier, ["服务": label, "主服务": service.isPrimary ? "是" : "否"])
            peripheral.discoverCharacteristics(nil, for: service)
        }
        finishReadIfReady()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let serviceKey = ObjectIdentifier(service)
        guard active?.identifier == peripheral.identifier, reading, pendingServices.remove(serviceKey) != nil else { return }
        let serviceLabel = serviceLabels[serviceKey] ?? service.uuid.uuidString
        if let error {
            log("特征发现失败", peripheral.identifier, ["服务": serviceLabel, "错误": error.localizedDescription])
        }

        for (index, characteristic) in (error == nil ? service.characteristics ?? [] : []).enumerated() {
            let key = ObjectIdentifier(characteristic)
            let label = "\(serviceLabel) / \(characteristic.uuid.uuidString) #\(index + 1)"
            characteristicLabels[key] = label
            log("GATT 特征", peripheral.identifier, [
                "特征": label, "属性位掩码": String(format: "0x%02llX", UInt64(characteristic.properties.rawValue)),
                "属性": DiagnosticValue.properties(characteristic.properties)
            ])

            let isBattery = service.uuid == UUIDs.battery && characteristic.uuid == UUIDs.level
            if service.uuid == UUIDs.samsung, characteristic.uuid == UUIDs.control,
               characteristic.properties.contains(.write) || characteristic.properties.contains(.writeWithoutResponse) {
                control = characteristic
                probeStats.controlFound = true
                log("发现可写控制通道", peripheral.identifier, ["特征": label])
            }
            if service.uuid == UUIDs.samsung,
               characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                notifying.insert(key)
                probeStats.notifyCharacteristics += 1
                log("订阅三星通知特征", peripheral.identifier, ["特征": label])
                peripheral.setNotifyValue(true, for: characteristic)
            }
            let isModel = service.uuid == UUIDs.information && characteristic.uuid == UUIDs.model
            let isFirmware = service.uuid == UUIDs.information && characteristic.uuid == UUIDs.firmware
            if isBattery { batteryCharacteristics.insert(key) }
            if isModel { modelCharacteristics.insert(key) }
            if (isBattery || isModel || isFirmware) && characteristic.properties.contains(.read) {
                pendingReads.insert(key)
                peripheral.readValue(for: characteristic)
            }
            pendingDescriptors.insert(key)
            peripheral.discoverDescriptors(for: characteristic)
        }
        finishReadIfReady()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverDescriptorsFor characteristic: CBCharacteristic, error: Error?) {
        let key = ObjectIdentifier(characteristic)
        guard active?.identifier == peripheral.identifier, reading, pendingDescriptors.remove(key) != nil else { return }
        let label = characteristicLabels[key] ?? characteristic.uuid.uuidString
        if let error {
            log("描述符发现失败", peripheral.identifier, ["特征": label, "错误": error.localizedDescription])
        }

        for descriptor in error == nil ? characteristic.descriptors ?? [] : [] {
            log("GATT 描述符", peripheral.identifier, ["特征": label, "描述符": descriptor.uuid.uuidString])
            if batteryCharacteristics.contains(key), descriptor.uuid == UUIDs.format {
                pendingFormats.insert(ObjectIdentifier(descriptor))
                peripheral.readValue(for: descriptor)
            }
        }
        finishReadIfReady()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        log("通知订阅结果", peripheral.identifier, [
            "特征": characteristicLabels[ObjectIdentifier(characteristic)] ?? characteristic.uuid.uuidString,
            "通知已开启": characteristic.isNotifying ? "是" : "否",
            "错误": error.map(DiagnosticValue.error) ?? "无"
        ])
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let key = ObjectIdentifier(characteristic)
        if notifying.contains(key), active?.identifier == peripheral.identifier {
            let data = characteristic.value ?? Data()
            let frame = FrameCodec.decode(data)
            probeStats.notificationsReceived += 1
            log("收到三星通知", peripheral.identifier, [
                "原始值": DiagnosticValue.display(data),
                "消息 ID": frame.map { String(format: "0x%02X", $0.id) } ?? "无法解析为完整帧",
                "负载": frame.map(\.hex) ?? "",
                "错误": error.map(DiagnosticValue.error) ?? "无"
            ])
            return
        }
        guard active?.identifier == peripheral.identifier, reading, pendingReads.remove(key) != nil else { return }
        let label = characteristicLabels[key] ?? characteristic.uuid.uuidString
        if let error {
            log("特征读取失败", peripheral.identifier, ["特征": label, "错误": error.localizedDescription])
        } else if let data = characteristic.value {
            var fields = ["特征": label, "原始值": DiagnosticValue.display(data)]
            if batteryCharacteristics.contains(key) {
                values[key] = BatteryDescription.level(from: data)
                fields["标准电量百分比"] = values[key].map { String($0) } ?? "无效"
            } else if let text = String(data: data, encoding: .utf8) {
                fields["文本"] = text
                if modelCharacteristics.contains(key) {
                    let model = text.trimmingCharacters(in: .controlCharacters.union(.whitespacesAndNewlines))
                    let detected = BudsModel.detect(modelNumber: model)
                    trustedTarget = detected != .unknown || Self.matchesTarget(model)
                    setModel(detected, source: "设备信息服务 \(model)")
                    if trustedTarget && selectedID == nil,
                       let candidate = devices.first(where: { $0.id == peripheral.identifier }) {
                        select(candidate)
                    } else if !trustedTarget && selectedID == peripheral.identifier {
                        selectedID = nil
                        advertisedToken = nil
                        broadcastLevels = [:]
                    }
                }
            }
            log("GATT 特征值", peripheral.identifier, fields)
            updateLevels()
        }
        finishReadIfReady()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor descriptor: CBDescriptor, error: Error?) {
        guard active?.identifier == peripheral.identifier, reading,
              pendingFormats.remove(ObjectIdentifier(descriptor)) != nil,
              let characteristic = descriptor.characteristic else { return }
        let key = ObjectIdentifier(characteristic)
        let label = characteristicLabels[key] ?? characteristic.uuid.uuidString
        if let error {
            log("描述符读取失败", peripheral.identifier, ["特征": label, "错误": error.localizedDescription])
        } else if let raw = descriptor.value {
            log("GATT 格式描述符值", peripheral.identifier, ["特征": label, "原始值": DiagnosticValue.display(raw)])
            if let data = raw as? Data {
                descriptions[key] = BatteryDescription(presentationFormat: data)
                updateLevels()
            }
        }
        finishReadIfReady()
    }

    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        guard active?.identifier == peripheral.identifier, link == .connected else { return }
        log("GATT 服务已变更", peripheral.identifier, ["服务": invalidatedServices.map { $0.uuid.uuidString }.joined(separator: ", ")])
        finishRead()
        inspect(peripheral)
    }
}
