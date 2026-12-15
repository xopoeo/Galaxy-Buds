import Combine
import AVFoundation
import WidgetKit
import CoreBluetooth
import Foundation

struct NearbyDevice: Identifiable {
    let id: UUID
    let name: String
    let rssi: Int?
    let target: Bool
    let samsung: Bool
    let connectable: Bool

    var identification: String {
        if target { return connectable ? "Buds FE · 支持尝试 BLE 连接" : "Buds FE · 可接收广播" }
        if samsung { return "三星广播或服务 · 型号待确认" }
        return "型号待确认"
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
    @Published private(set) var reading = false
    @Published private(set) var levels: [BatteryPart: Int] = [:]
    @Published private(set) var devices: [NearbyDevice] = []
    @Published private(set) var events: [DiagnosticEvent] = []
    @Published private(set) var deviceName: String?
    @Published private(set) var batterySource: [BatteryPart: String] = [:]
    @Published private(set) var status = "打开充电盒，将耳机靠近 iPhone。"
    @Published var captureAll = false
    @Published private(set) var controlMessage: String?
    @Published private(set) var pendingSound: Sound?
    @Published private var control: CBCharacteristic?
    private var lastShared: Date?
    private var foreground = true
    private var scheduledRefresh: DispatchWorkItem?
    @Published private(set) var lastReading = Reading.cached?.date
    @Published private(set) var audioRouted = false
    @Published var refreshInterval = UserDefaults.standard.object(forKey: "refreshInterval") as? Int ?? 300 {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: "refreshInterval")
            scheduleRefresh()
        }
    }

    var connectionSummary: String {
        if audioRouted { return "音频正在输出到 Buds FE" }
        if link != .idle { return link.title }
        if lastBroadcast != nil { return "已识别 Buds FE · 广播电量" }
        return scanning ? "正在查找耳机" : "等待耳机广播"
    }

    @Published private var lastBroadcast: Date?
    private var vendorPeers: [UUID: (peripheral: CBPeripheral, seen: Date)] = [:]

    func updateAudioRoute() {
        let routed = AVAudioSession.sharedInstance().currentRoute.outputs.contains {
            [.bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType) &&
                Self.matchesTarget($0.portName)
        }
        if audioRouted != routed { audioRouted = routed }
    }

    private func scheduleRefresh() {
        scheduledRefresh?.cancel()
        guard foreground, state == .poweredOn, refreshInterval > 0 else { return }
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if !self.scanning && !self.reading && self.pendingSound == nil { self.refresh() }
            self.scheduleRefresh()
        }
        scheduledRefresh = task
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(refreshInterval), execute: task)
    }

    func detectControls() {
        guard state == .poweredOn, pendingSound == nil else { return }
        if link == .idle {
            var peers = central.retrieveConnectedPeripherals(withServices: [UUIDs.samsung])
            let tracked = Set(peers.map(\.identifier))
            let cutoff = Date().addingTimeInterval(-30)
            peers += vendorPeers.values.filter { $0.seen > cutoff && !tracked.contains($0.peripheral.identifier) }.map(\.peripheral)
            let model = BudsModel.detect(modelNumber: "SM-R400")
            if let index = model.controlPeerIndex(names: peers.map(\.name), selectedName: deviceName) {
                let peer = peers[index]
                _ = register(peer, advertisedName: peer.name, rssi: nil, samsung: true, modelMatch: true, connectable: true)
                connect(to: peer.identifier, preservingSelection: true)
                return
            }
            log("控制通道检测", selectedID, ["系统三星服务候选数": String(peers.count)])
            if let selectedID, let peer = peripherals[selectedID],
               let candidate = devices.first(where: { $0.id == selectedID && $0.target }) {
                _ = register(peer, advertisedName: candidate.name, rssi: candidate.rssi, samsung: true,
                             modelMatch: true, connectable: true)
                connect(to: selectedID)
                return
            }
        }
        refresh()
    }

    var canControl: Bool {
        link == .connected && trustedTarget &&
            !reading && control != nil && pendingSound == nil
    }

    private func resetControl() {
        control = nil
        pendingSound = nil
        controlMessage = nil
    }

    func send(_ command: Sound) {
        guard canControl, let active, let control, active.state == .connected else { return }
        let response = control.properties.contains(.write)
        guard response || active.canSendWriteWithoutResponse else {
            controlMessage = "蓝牙繁忙，请稍后再试。"
            return
        }
        if response {
            pendingSound = command
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak control] in
                guard let self, let control, self.control === control, self.pendingSound == command else { return }
                self.log("控制写入超时", self.selectedID)
                self.disconnect()
                self.resetControl()
            }
        }
        controlMessage = response ? "正在发送\(command.rawValue)…" : "已发送\(command.rawValue)，耳机未回报模式。"
        log("发送声音控制", active.identifier, ["操作": command.rawValue, "帧": BudsFrame.hex(command.frame)])
        active.writeValue(command.frame, for: control, type: response ? .withResponse : .withoutResponse)
    }

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var active: CBPeripheral?
    private var trustedTarget = false
    private var selectedID: UUID?
    private var advertisedToken: Data?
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
        if let previous = Reading.cached {
            levels[.left] = previous.left
            levels[.right] = previous.right
            levels[.chargingCase] = previous.box
        }
        central = CBCentralManager(delegate: self, queue: .main)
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

    func refresh() {
        guard state == .poweredOn, !reading, pendingSound == nil else { return }
        updateAudioRoute()
        scheduleRefresh()
        broadcastLevels = [:]
        if link == .connected, let active {
            inspect(active)
            beginScan()
        } else {
            suppressAutomaticConnection = false
            beginScan()
        }
    }

    func resume() {
        foreground = true
        updateAudioRoute()
        scheduleRefresh()
        if state == .poweredOn, lastReading == nil, !listening { refresh() }
    }

    func pause() {
        foreground = false
        scheduledRefresh?.cancel()
        stopScan()
    }

    func scanNearby() {
        guard state == .poweredOn else { return }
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
        log("连接请求", id, ["名称": candidate.name])
        central.connect(peripheral)
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, self.active?.identifier == id, self.link == .connecting else { return }
            self.log("连接超时", id)
            self.disconnect()
            self.status = "BLE 连接超时。请打开充电盒，再点刷新。"
        }
        connectionDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: deadline)
    }

    private func beginScan() {
        stopScan()
        advertisements.removeAll()
        devices.removeAll { $0.id != active?.identifier && $0.id != selectedID }
        peripherals = peripherals.filter { $0.key == active?.identifier || $0.key == selectedID }
        scanning = true
        listening = true
        if link == .idle { status = "正在查找第一代 Galaxy Buds FE。" }

        let connected = central.retrieveConnectedPeripherals(withServices: [UUIDs.samsung, UUIDs.battery, UUIDs.information])
        for peripheral in connected {
            let candidate = register(peripheral, advertisedName: nil, rssi: nil, samsung: false, modelMatch: nil, connectable: true)
            if candidate.target || captureAll {
                log("系统已连接的 GATT 外设", peripheral.identifier, ["名称": candidate.name])
            }
        }

        log("开始扫描", nil, ["范围": captureAll ? "所有附近 BLE 广播" : "耳机候选广播"])
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        connectAutomatically()
        let deadline = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.stopScan()
            self.log("首轮扫描结束", nil, ["发现数量": String(self.devices.count)])
            if self.link == .idle && self.broadcastLevels.isEmpty {
                self.status = "本次未收到电量广播。打开充电盒后可重新刷新。"
            }
        }
        scanDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: deadline)
    }

    private func stopScan() {
        scanDeadline?.cancel()
        if central?.isScanning == true { central.stopScan() }
        scanning = false
        listening = false
    }

    @discardableResult
    private func register(_ peripheral: CBPeripheral, advertisedName: String?, rssi: Int?, samsung: Bool,
                          modelMatch: Bool?, connectable: Bool) -> NearbyDevice {
        let id = peripheral.identifier
        let old = devices.first { $0.id == id }
        let names = [advertisedName, peripheral.name].compactMap { $0 }
        let name = names.first(where: Self.matchesTarget) ?? names.first ?? old?.name ?? "未命名设备"
        let candidate = NearbyDevice(
            id: id, name: name, rssi: rssi ?? old?.rssi,
            target: modelMatch ?? (old?.target == true || names.contains(where: Self.matchesTarget)),
            samsung: samsung || old?.samsung == true, connectable: connectable
        )
        peripherals[id] = peripheral
        if let index = devices.firstIndex(where: { $0.id == id }) {
            if old?.name != name || old?.target != candidate.target || old?.samsung != candidate.samsung
                || old?.connectable != candidate.connectable || abs((old?.rssi ?? -150) - (candidate.rssi ?? -150)) >= 5 {
                devices[index] = candidate
            }
        } else {
            devices.append(candidate)
        }
        return candidate
    }

    private static func matchesTarget(_ value: String) -> Bool {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return name.range(of: #"^((GALAXY )?BUDS FE|SM-R400N?)( \([0-9A-F]{4}\))?$"#, options: .regularExpression) != nil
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
        if selectedID != nil {
            levels = [:]
            batterySource = [:]
            lastReading = nil
        }
        selectedID = candidate.id
        lastBroadcast = nil
        deviceName = candidate.name == "未命名设备" ? "Galaxy Buds FE" : candidate.name
        advertisedToken = nil
        broadcastLevels = [:]
        updateLevels()
        log("选择 Buds FE", candidate.id, ["名称": candidate.name])
    }

    // Pinna-Buds-FE learns a set token from the selected identity, then matches later broadcasts to it.
    private func receiveBattery(_ data: Data, from candidate: NearbyDevice) -> [String: String] {
        let selected = selectedID == candidate.id && candidate.target
        let model = AdvertisementDecoder.modelColorID(data).map { BudsModel.detect(colorID: $0) }
        guard model == nil || model == .unknown || model?.id == "budsfe",
              selected || advertisedToken != nil,
              let decoded = AdvertisementDecoder.decode(data, tokens: advertisedToken.map { [$0] } ?? []),
              let token = decoded.token else { return [:] }
        if advertisedToken == nil, selected, decoded.hasBatteryValues { advertisedToken = token }
        guard advertisedToken == token else { return [:] }
        if lastBroadcast == nil { lastBroadcast = Date() }
        broadcastLevels[.left] = decoded.a
        broadcastLevels[.right] = decoded.b
        broadcastLevels[.chargingCase] = decoded.caseLevel
        updateLevels()
        if link == .idle, !broadcastLevels.isEmpty {
            let message = "已从耳机的 BLE 广播读取电量。"
            if status != message { status = message }
        } else if link == .idle, broadcastLevels.isEmpty {
            status = "已收到耳机广播，电量暂不可用。"
        }
        return ["三星电量区原始值": DiagnosticValue.display(Data(decoded.rawValues))]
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
            status = "此设备尚未确认为第一代 Buds FE。诊断页可查看已发现的服务。"
        } else if levels.isEmpty {
            status = "本次未读到能确认归属的电量。打开充电盒后可再试。"
        } else {
            status = "已读取 \(levels.count) 项电量。"
        }
    }

    private func updateLevels() {
        var current = broadcastLevels
        var sources = Dictionary(uniqueKeysWithValues: current.keys.map { ($0, "三星广播") })
        if trustedTarget {
            for (part, charge) in BatteryDescription.identifiedLevels(descriptions.map { ($0.value, values[$0.key]) })
                where current[part] == nil {
                current[part] = charge
                sources[part] = "GATT 电池服务"
            }
        }
        let now = Date()
        if !current.isEmpty, levels != current || (scanning || reading) && now.timeIntervalSince(lastShared ?? .distantPast) >= Double(max(12, refreshInterval)) {
            Reading(date: now, left: current[.left], right: current[.right], box: current[.chargingCase]).save()
            lastShared = now
            lastReading = now
            if Reading.defaults != nil {
                WidgetCenter.shared.reloadTimelines(ofKind: "BudsBattery")
            }
        }
        if !current.isEmpty, levels != current { levels = current }
        if !sources.isEmpty, batterySource != sources { batterySource = sources }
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
            log("连接结束", peripheral.identifier, ["错误": error.localizedDescription])
        } else {
            log("连接结束", peripheral.identifier)
        }
        if !status.contains("连接超时") {
            status = broadcastLevels.isEmpty ? "耳机的 BLE 连接已结束。点刷新可重新查找。" : "正在通过 BLE 广播接收电量。"
        }
    }

    private func log(_ event: String, _ device: UUID?, _ fields: [String: String] = [:]) {
        events.append(DiagnosticEvent(event: event, device: device, fields: fields))
        if events.count > 750 { events.removeFirst(events.count - 750) }
    }

    func clearEvents() {
        events.removeAll()
        advertisements.removeAll()
    }
}

extension BluetoothMonitor: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
        scheduleRefresh()
        log("蓝牙状态", nil, ["状态": radioStatus])
        if state == .poweredOn {
            suppressAutomaticConnection = false
            beginScan()
        } else {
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
        let manufacturer = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let identity = AdvertisementDecoder.identity(localName: name, peripheralName: peripheral.name, manufacturer: manufacturer)
        let vendorMatch = identity.manufacturerID == 0x0075
        let serviceIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] ?? [:]
        let rssi = RSSI.intValue == 127 ? nil : RSSI.intValue
        let candidate = register(peripheral,
            advertisedName: name, rssi: rssi,
            samsung: vendorMatch || serviceIDs.contains(UUIDs.samsung) || serviceData[UUIDs.samsung] != nil,
            modelMatch: identity.model == .unknown ? nil : identity.model.id == "budsfe",
            connectable: (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue == true
                || peripheral.state == .connected
        )
        if candidate.connectable && (serviceIDs.contains(UUIDs.samsung) || serviceData[UUIDs.samsung] != nil) {
            vendorPeers = vendorPeers.filter { Date().timeIntervalSince($0.value.seen) < 30 }
            vendorPeers[peripheral.identifier] = (peripheral, Date())
        }
        connectAutomatically()
        let decodedFields = manufacturer.map { receiveBattery($0, from: candidate) } ?? [:]

        if candidate.target || candidate.samsung || captureAll || active?.identifier == candidate.id || !decodedFields.isEmpty {
            let fields = advertisementData.mapValues(DiagnosticValue.display)
            let previous = advertisements[candidate.id]
            let now = Date()
            if previous?.fields != fields && now.timeIntervalSince(previous?.time ?? .distantPast) >= 2 {
                advertisements[candidate.id] = (fields, now)
                var snapshot = fields
                snapshot["设备名称"] = candidate.name
                snapshot["RSSI"] = rssi.map { String($0) } ?? "不可用"
                snapshot.merge(decodedFields, uniquingKeysWith: { _, new in new })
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
        log("BLE 已连接", peripheral.identifier)
        inspect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finishConnection(peripheral, error: error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        finishConnection(peripheral, error: error)
    }
}

extension BluetoothMonitor: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard active === peripheral, characteristic === control, let command = pendingSound else { return }
        pendingSound = nil
        controlMessage = error == nil ? "\(command.rawValue)已写入，耳机未回报模式。" : "写入失败，请重新检测控制通道。"
        log("声音控制写入结果", peripheral.identifier, ["操作": command.rawValue, "结果": error?.localizedDescription ?? "写入成功"])
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard active?.identifier == peripheral.identifier, reading else { return }
        if let error {
            log("服务发现失败", peripheral.identifier, ["错误": error.localizedDescription])
            finishRead()
            return
        }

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
                "特征": label, "属性位掩码": String(format: "0x%02llX", UInt64(characteristic.properties.rawValue))
            ])

            let isBattery = service.uuid == UUIDs.battery && characteristic.uuid == UUIDs.level
            if service.uuid == UUIDs.samsung, characteristic.uuid == UUIDs.control,
               characteristic.properties.contains(.write) || characteristic.properties.contains(.writeWithoutResponse) {
                control = characteristic
                log("发现可写声音控制通道", peripheral.identifier)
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

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let key = ObjectIdentifier(characteristic)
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
                    trustedTarget = BudsModel.detect(modelNumber: model).id == "budsfe" || Self.matchesTarget(model)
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
