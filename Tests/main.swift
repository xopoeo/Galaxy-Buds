import Foundation

func data(_ s: String) -> Data { Data(s.split(separator: " ").map { UInt8($0, radix: 16)! }) }
func hex(_ d: Data) -> String { d.map { String(format: "%02X", $0) }.joined(separator: " ") }

// nRF Connect displays the company identifier separately from the payload.
let feFrame = data("75 00 42 09 81 02 14 15 03 21 01 09 52 17 01 4B 05 3C 8B 49 00 00 00 00 FA 00 00 B2 7E AA A5 4D 00 4E 64 64 00 01 44")
let feIdentity = AdvertisementDecoder.identity(localName: nil, peripheralName: nil, manufacturer: feFrame)
precondition(feIdentity.model.id == "budsfe" && feIdentity.manufacturerID == 0x0075 && feIdentity.likelyBuds)
precondition(AdvertisementDecoder.identity(localName: "My earbuds", peripheralName: "Galaxy Buds FE", manufacturer: nil).model.id == "budsfe")
precondition(AdvertisementDecoder.identity(localName: "Buds FE", peripheralName: nil, manufacturer: nil).model.id == "budsfe")
precondition(AdvertisementDecoder.identity(localName: nil, peripheralName: nil, manufacturer: data("75 00 01 02")).likelyBuds == false)
precondition(BudsModel.detect(modelNumber: "SM-R400N").id == "budsfe")
precondition(BudsModel.manualSelection(nil) == nil)
precondition(BudsModel.manualSelection("invalid") == nil)
for model in BudsModel.all {
    precondition(BudsModel.manualSelection(model.id) == model)
    precondition(model.imageName == "Buds-\(model.id)")
    precondition(BackupExtras.options[BudsModel.overrideKey]?.contains(model.id) == true)
}
precondition(AdvertisementDecoder.modelColorID(feFrame) == 0x014B)
let feBattery = AdvertisementDecoder.decode(feFrame)
precondition(feBattery?.frameHex == hex(feFrame))
var passiveGate = PassiveBatteryGate()
let gateStart = Date(timeIntervalSince1970: 1000)
precondition(passiveGate.accept([80, 90, 90], at: gateStart))
precondition(!passiveGate.accept([80, 90, 90], at: gateStart.addingTimeInterval(59)))
precondition(passiveGate.accept([80, 90, 90], at: gateStart.addingTimeInterval(60)))
precondition(!passiveGate.accept([80, 89, 90], at: gateStart.addingTimeInterval(60.5)))
precondition(passiveGate.accept([80, 89, 90], at: gateStart.addingTimeInterval(61)))
precondition(passiveGate.accept([80, 89, 90], at: gateStart))
precondition(feBattery?.caseLevel == 78 && feBattery?.a == 100 && feBattery?.b == 100)
var feWithoutCase = feFrame
feWithoutCase[33] = 0x65
feWithoutCase[34] = 0x63
feWithoutCase[35] = 0x62
let partialFE = AdvertisementDecoder.decode(feWithoutCase)
precondition(partialFE?.caseLevel == nil && partialFE?.a == 99 && partialFE?.b == 98)

let feModel = feIdentity.model
precondition(feModel.controlPeerIndex(names: ["Galaxy Buds3 FE", "Galaxy Buds FE"], selectedName: "Buds FE") == 1)
precondition(feModel.controlPeerIndex(names: ["Buds FE", "Galaxy Buds FE"], selectedName: "Buds FE") == 0)
precondition(feModel.controlPeerIndex(names: ["Buds FE", "Buds FE"], selectedName: "Buds FE") == nil)
precondition(feModel.controlPeerIndex(names: ["Galaxy Buds3 FE", nil], selectedName: "Buds FE") == nil)
precondition(feModel.controlPeerIndex(names: ["Buds FE"], selectedName: "Studio earbuds") == nil)

// Real 39-byte merged advertisement + scan response from the inspected Buds3 Pro.
let frame = data("75 00 42 09 81 02 14 15 03 21 01 08 A2 0C 01 54 06 3C 00 00 00 00 00 00 00 00 00 5A 1E 77 C3 08 00 2C 58 58 00 03 14")
let token = data("5A 1E 77 C3 08 00")

precondition(frame.count == 39)
precondition(AdvertisementDecoder.isBudsFrame(frame))
precondition(AdvertisementDecoder.learnedToken(from: frame) == token)

let full = AdvertisementDecoder.decode(frame)!
precondition(full.caseLevel == 44 && full.a == 88 && full.b == 88)
precondition(full.status == 0x00)
precondition(full.suffix == [0x00, 0x03, 0x14])
precondition(full.token == token)
precondition(full.batteryCount == 3 && !full.partial && full.hasBatteryValues)
precondition(full.validBatteryCount == 3)
precondition(full.rawValues == [44, 88, 88])

// Bit-7 charging is an unverified diagnostics candidate only.
precondition(AdvertisementDecoder.chargingCandidate(0x2C) == nil)
precondition(AdvertisementDecoder.chargingCandidate(0xFF) == nil)
precondition(AdvertisementDecoder.chargingCandidate(0x80) == 0)
precondition(AdvertisementDecoder.chargingCandidate(0xE4) == 100)
precondition(AdvertisementDecoder.chargingCandidate(0xE5) == nil)

// Each percentage is independently optional; >100 is "unavailable", not a flag.
for index in [33, 34, 35] {
    var b = [UInt8](frame); b[index] = 255
    let p = AdvertisementDecoder.decode(Data(b))!
    let values = [p.caseLevel, p.a, p.b]
    precondition(values[index - 33] == nil)
    precondition(p.validBatteryCount == 2)
    for other in 0..<3 where other != index - 33 { precondition(values[other] != nil) }
}

var b = [UInt8](frame)
b[33] = 255; b[35] = 255
let leftOnly = AdvertisementDecoder.decode(Data(b))!
precondition(leftOnly.caseLevel == nil && leftOnly.a == 88 && leftOnly.b == nil)
b[34] = 0
precondition(AdvertisementDecoder.decode(Data(b))?.a == 0)
b[34] = 255
let none = AdvertisementDecoder.decode(Data(b))!
precondition(none.a == nil && none.b == nil && none.caseLevel == nil && !none.hasBatteryValues)
precondition(none.validBatteryCount == 0)

// A raw byte of 0x80|percent stays "unavailable" for the real values and only
// shows up as a charging candidate in diagnostics.
var charging = [UInt8](frame)
charging[34] = 0xE4
let candidateFrame = AdvertisementDecoder.decode(Data(charging))!
precondition(candidateFrame.a == nil && candidateFrame.validBatteryCount == 2)
precondition(candidateFrame.rawValues == [44, 0xE4, 88])
precondition(AdvertisementDecoder.chargingCandidate(candidateFrame.rawValues[1]) == 100)

// 充电状态：趋势和标志位。
var tracker = ChargeTracker()
let t0 = Date(timeIntervalSince1970: 1_000_000)
precondition(tracker.update(level: 50, flagged: false, now: t0) == false && tracker.state == .unknown)
precondition(tracker.update(level: 50, flagged: false, now: t0 + 30) == false && tracker.state == .unknown)
precondition(tracker.update(level: 51, flagged: false, now: t0 + 60) && tracker.isCharging)
precondition(tracker.update(level: 51, flagged: false, now: t0 + 120) == false && tracker.isCharging)
precondition(tracker.update(level: 51, flagged: false, now: t0 + 60 + 600) && tracker.state == .idle)
precondition(tracker.update(level: 49, flagged: false, now: t0 + 1000) == false && tracker.state == .idle)
precondition(tracker.update(level: nil, flagged: false, now: t0 + 1100) == false)
precondition(tracker.update(level: 49, flagged: true, now: t0 + 1200) && tracker.isCharging)
precondition(tracker.update(level: 49, flagged: false, now: t0 + 1300) && tracker.state == .idle)
tracker.reset()
precondition(tracker.state == .unknown)

// 电量历史与续航估算。
var history = BatteryHistory()
let h0 = Date(timeIntervalSince1970: 2_000_000)
precondition(history.add(BatterySample(date: h0, left: 80, right: 82, box: 60)))
precondition(history.add(BatterySample(date: h0 + 300, left: 80, right: 82, box: 60)) == false)
precondition(history.add(BatterySample(date: h0 + 900, left: 80, right: 82, box: 60)))
precondition(history.add(BatterySample(date: h0 + 1800, left: 78, right: 80, box: 60)))
precondition(history.add(BatterySample(date: h0 + 3600, left: 76, right: 78, box: 60)))
precondition(history.samples.count == 4)
precondition(history.add(BatterySample(date: h0 + 3610, left: 75, right: 78, box: 60)))
precondition(history.samples.count == 4 && history.samples.last?.left == 75)
precondition(history.add(BatterySample(date: h0 + 3700, left: nil, right: nil, box: nil)) == false)
// 80 -> 75 用了 3610 秒，剩余 75% 大约还能用 15 小时。
let remaining = history.estimatedRemaining(.left, now: h0 + 3700)!
precondition(remaining > 14 * 3600 && remaining < 16 * 3600)
precondition(history.estimatedRemaining(.chargingCase, now: h0 + 3700) == nil)
precondition(history.estimatedRemaining(.left, now: h0 + 3600 + 4000) == nil)
var charged = BatteryHistory()
charged.add(BatterySample(date: h0, left: 40, right: nil, box: nil))
charged.add(BatterySample(date: h0 + 1800, left: 60, right: nil, box: nil))
precondition(charged.estimatedRemaining(.left, now: h0 + 1800) == nil)
precondition(history.points(.left, since: h0 + 1000).count == 2)
let encoded = try! JSONEncoder().encode(history)
precondition(try! JSONDecoder().decode(BatteryHistory.self, from: encoded) == history)
var old = history
old.add(BatterySample(date: h0 + BatteryHistory.retention + 10_000, left: 50, right: nil, box: nil))
precondition(old.samples.count == 1)

// 使用记录。
var usage = UsageLog()
var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "UTC")!
let u0 = Date(timeIntervalSince1970: TimeInterval(3_000_000 - 3_000_000 % 86_400 + 8 * 3600))   // 某天 08:00 UTC
precondition(usage.update(connected: false, now: u0) == nil)
precondition(usage.update(connected: true, now: u0) == .started)
precondition(usage.update(connected: true, now: u0 + 600) == nil)
precondition(usage.update(connected: false, now: u0 + 660) == .ended)
precondition(usage.sessions.count == 1 && usage.sessions[0].duration == 660)
precondition(usage.update(connected: false, now: u0 + 700) == nil)
// 应用被结束期间耳机断开：用最后确认时间作为结束。
precondition(usage.update(connected: true, now: u0 + 3600) == .started)
precondition(usage.update(connected: true, now: u0 + 4200) == nil)
precondition(usage.update(connected: false, now: u0 + 90_000) == .ended)
precondition(usage.sessions[1].duration == 600)
// 跨天裁剪：一段从 23:00 持续到次日 01:00。
var cross = UsageLog()
let night = u0 + 15 * 3600   // 23:00
cross.update(connected: true, now: night)
cross.update(connected: true, now: night + 60)
for step in stride(from: 120, through: 7200, by: 60) { cross.update(connected: true, now: night + Double(step)) }
cross.update(connected: false, now: night + 7200)
let totals = cross.dailyTotals(days: 2, now: night + 7200, calendar: calendar)
precondition(totals.count == 2 && totals[0].seconds == 3600 && totals[1].seconds == 3600)
let usageData = try! JSONEncoder().encode(usage)
precondition(try! JSONDecoder().decode(UsageLog.self, from: usageData) == usage)

// 设备描述。
let appleAd = DeviceLabeler.describe(manufacturer: data("4C 00 10 05 01 02 03"), serviceUUIDs: [], model: nil)
precondition(appleAd.title == "Apple 设备" && appleAd.detail.contains("附近信息"))
let unknownAd = DeviceLabeler.describe(manufacturer: data("EE EE 01"), serviceUUIDs: [], model: nil)
precondition(unknownAd.title == nil && unknownAd.detail.contains("0xEEEE"))
let serviceAd = DeviceLabeler.describe(manufacturer: nil, serviceUUIDs: ["FE2C", "180F"], model: nil)
precondition(serviceAd.detail.contains("Google Fast Pair") && serviceAd.detail.contains("电池"))
let feAd = DeviceLabeler.describe(manufacturer: feFrame, serviceUUIDs: [], model: BudsModel.detect(modelNumber: "SM-R400"))
precondition(feAd.title == "Galaxy Buds FE" && feAd.detail.contains("三星耳机"))
precondition(DeviceLabeler.describe(manufacturer: nil, serviceUUIDs: [], model: nil).detail == "没有可识别的广播信息")

// 更新检测的版本比较和版本号解析。
precondition(VersionCheck.compare("1.7.0.25", "1.7.0.24") == 1)
precondition(VersionCheck.compare("1.7.0.24", "1.7.0.24") == 0)
precondition(VersionCheck.compare("1.8.0.1", "1.7.0.99") == 1)
precondition(VersionCheck.compare("1.7.0", "1.7.0.1") == -1)
precondition(VersionCheck.compare("2.0.0.0", "1.9.9.9") == 1)
precondition(VersionCheck.extractVersion(GitHubRelease(name: "最新构建 #24（v1.7.0.24）", tagName: "latest",
    body: "版本 1.7.0.24\n<!-- version: 1.7.0.24 -->")) == "1.7.0.24")
precondition(VersionCheck.extractVersion(GitHubRelease(name: "最新构建 #24（v1.7.0.24）", tagName: "latest", body: String?.none)) == "1.7.0.24")
precondition(VersionCheck.extractVersion(GitHubRelease(name: String?.none, tagName: "v1.7.0.24", body: String?.none)) == "1.7.0.24")
precondition(VersionCheck.extractVersion(GitHubRelease(name: "latest", tagName: "latest", body: "no marker")) == nil)

// Advertising-only frame: still recognised as Buds, but no battery block.
let advertisingOnly = Data(frame.prefix(26))
precondition(AdvertisementDecoder.isBudsFrame(advertisingOnly))
precondition(AdvertisementDecoder.decode(advertisingOnly) == nil)
precondition(AdvertisementDecoder.learnedToken(from: advertisingOnly) == nil)

// Learned identity finds the same block when the blob is shifted or reordered.
let shifted = Data(frame.prefix(26)) + Data([0xAA, 0xBB]) + Data(frame[26...])
precondition(shifted.count == 41)
let shiftedDecoded = AdvertisementDecoder.decode(shifted, tokens: [token])!
precondition(shiftedDecoded.caseLevel == 44 && shiftedDecoded.a == 88 && shiftedDecoded.b == 88)
precondition(shiftedDecoded.frameLength == 41 && shiftedDecoded.batteryCount == 3)
precondition(AdvertisementDecoder.decode(shifted) == nil)

// A coincidental token match in the advertising tail must not hide the real
// block near the end of the blob.
let earlyToken = Data(frame.prefix(15)) + token + Data(frame[21...])
precondition(earlyToken.count == 39)
let earlyDecoded = AdvertisementDecoder.decode(earlyToken, tokens: [token])!
precondition(earlyDecoded.caseLevel == 44 && earlyDecoded.a == 88 && earlyDecoded.b == 88)
precondition(earlyDecoded.batteryCount == 3)

// Bootstrapping without a learned token: a shortened scan response keeps the
// block at the observed offset and still decodes the values it carries.
let oneValueFrame = Data(frame.prefix(26)) + data("00") + token + data("2C") + data("00 03 14")
precondition(oneValueFrame.count == 37)
let oneValue = AdvertisementDecoder.decode(oneValueFrame)!
precondition(oneValue.caseLevel == 44 && oneValue.a == nil && oneValue.b == nil)
precondition(oneValue.batteryCount == 1 && oneValue.partial && oneValue.token == token)

let twoValueFrame = Data(frame.prefix(26)) + data("00") + token + data("2C 58") + data("00 03 14")
precondition(twoValueFrame.count == 38)
let twoValues = AdvertisementDecoder.decode(twoValueFrame)!
precondition(twoValues.caseLevel == 44 && twoValues.a == 88 && twoValues.b == nil)
precondition(twoValues.batteryCount == 2 && twoValues.partial && twoValues.token == token)

// A learned identity also wins when the trailing bytes are not the known
// 00 03 14 suffix; the decoder must not drop the frame because of it.
let otherSuffix = Data(frame.prefix(26)) + data("00") + token + data("2C 58 58") + data("01 07 22")
let tolerant = AdvertisementDecoder.decode(otherSuffix, tokens: [token])!
precondition(tolerant.caseLevel == 44 && tolerant.a == 88 && tolerant.b == 88)
precondition(tolerant.suffix == [0x01, 0x07, 0x22])
precondition(AdvertisementDecoder.decode(otherSuffix) == nil)

// Without a learned identity only the canonical block positions are accepted.
for n in 0..<frame.count { precondition(AdvertisementDecoder.decode(Data(frame.prefix(n))) == nil) }
b = [UInt8](frame); b[36] = 1
precondition(AdvertisementDecoder.decode(Data(b)) == nil)
precondition(AdvertisementDecoder.decode(frame + Data([0])) == nil)
precondition(AdvertisementDecoder.decode(data("75 00 42 09 81 02 14 15 03 21 02 08 A2 0C 01 54 06 3C 00 00 00 00 00 00 00 00 00 5A 1E 77 C3 08 00 2C 58 58 00 03 14")) == nil)
precondition(!AdvertisementDecoder.isBudsFrame(data("4C 00 42 09 81 02 14 15 03 21 01")))
precondition(!AdvertisementDecoder.isBudsFrame(Data()))

// Standard GATT battery roles are interpreted independently of Samsung advertisements.
let left = BatteryDescription(presentationFormat: data("04 00 AD 27 01 0D 01"))
let right = BatteryDescription(presentationFormat: data("04 00 AD 27 01 0E 01"))
let main = BatteryDescription(presentationFormat: data("04 00 AD 27 01 06 01"))
precondition(left == .left && right == .right && main == .main)
precondition(BatteryDescription(presentationFormat: data("04 00 AD 27 00 0D 01")) == nil)
precondition(BatteryDescription.level(from: data("00")) == 0)
precondition(BatteryDescription.level(from: data("64")) == 100)
precondition(BatteryDescription.level(from: data("65")) == nil)
precondition(BatteryDescription.level(from: data("32 00")) == nil)
precondition(BatteryDescription.identifiedLevels([(.left, 42), (.right, 63), (.main, 85)])
             == [.left: 42, .right: 63, .chargingCase: 85])
precondition(BatteryDescription.identifiedLevels([(.main, 85)]).isEmpty)
precondition(BatteryDescription.identifiedLevels([(.left, 5), (.left, 22), (.main, 85)]) == [:])
precondition(AdvertisementDecoder.identity(localName: "XExU", peripheralName: nil, manufacturer: nil).model == .unknown)
precondition(BudsModel.detect(modelNumber: "SM-R420").id != "budsfe")

precondition(hex(BudsCommand.noise(.off).frame) == "FD 04 00 78 00 F0 81 DD")
precondition(hex(BudsCommand.noise(.anc).frame) == "FD 04 00 78 01 D1 91 DD")
precondition(hex(BudsCommand.noise(.ambient).frame) == "FD 04 00 78 02 B2 A1 DD")
let allCommands: [BudsCommand] = [
    .noise(.off), .noise(.anc), .noise(.ambient), .noise(.adaptive), .ancLevel(0, levels: 2), .ancLevel(1, levels: 2),
    .ambientLevel(0, levels: 3), .ambientLevel(2, levels: 3), .ancOneEarbud(true, padded: true),
    .equalizer(0), .equalizer(5), .balance(0), .balance(32), .sidetone(true), .gamingMode(false), .ancOneEarbud(true),
    .pauseMediaOnRemove(true), .inEarCalls(true), .seamless(true), .edgeVolume(true), .find(true), .find(false),
    .versionQuery(), .touchHoldNoiseModes([.anc, .ambient])
]
for command in allCommands {
    let decoded = FrameCodec.decode(command.frame)
    precondition(decoded?.id == command.id && decoded?.payload == command.payload)
}
// 取值会被限制在耳机接受的范围内。
precondition(BudsCommand.ancLevel(9, levels: 2).payload == Data([1]))
precondition(BudsCommand.ancLevel(9, levels: 5).payload == Data([4]))
precondition(BudsCommand.ambientLevel(-3, levels: 3).payload == Data([0]))
precondition(BudsCommand.ancOneEarbud(true).payload == Data([1]))
precondition(BudsCommand.ancOneEarbud(true, padded: true).payload == Data([0, 0, 1]))
precondition(BudsCommand.equalizer(99).payload == Data([5]))
precondition(BudsCommand.balance(99).payload == Data([32]))
// 两个设置在耳机内部是反向保存的。
precondition(BudsCommand.inEarCalls(true).payload == Data([0]))
precondition(BudsCommand.seamless(false).payload == Data([1]))
precondition(BudsCommand.touchHoldNoiseModes([.anc, .ambient]).payload == Data([0x09, 0x09]))
precondition(BudsCommand.equalizerPresets.count == 6)
// 外形分类：Buds3 起是带柄设计，其余是豆形。
precondition(BudsModel.detect(modelNumber: "SM-R630").style == .stem)
precondition(BudsModel.detect(modelNumber: "SM-R640").style == .stem)
precondition(BudsModel.detect(modelNumber: "SM-R400").style == .bean)
precondition(BudsModel.detect(modelNumber: "SM-R510").style == .bean)
precondition(BudsModel.unknown.style == .bean)
precondition(Set(BudsModel.all.map(\.id)).count == BudsModel.all.count)

// 长按切换组合按型号生成。
let fePairs = BudsModel.detect(modelNumber: "SM-R400").touchHoldNoiseModePairs
precondition(fePairs == [[.anc, .ambient], [.anc, .off], [.ambient, .off]])
precondition(BudsCommand.pairTitle([.ambient, .anc]) == "降噪 与 环境音")
precondition(BudsModel.detect(modelNumber: "SM-R630").touchHoldNoiseModePairs.count == 6)
precondition(BudsModel.detect(modelNumber: "SM-R175").touchHoldNoiseModePairs.isEmpty)
// 型号识别：型号编号、名称、广播颜色编号。
precondition(BudsModel.detect(modelNumber: "SM-R510").id == "buds2pro")
precondition(BudsModel.detect(modelNumber: nil, name: "Galaxy Buds3 Pro (1A2B)").id == "buds3pro")
precondition(BudsModel.detect(modelNumber: nil, name: "Galaxy Buds2 (1A2B)").id == "buds2")
precondition(BudsModel.detect(colorID: 340).id == "buds3pro")
precondition(BudsModel.detect(colorID: 1) == .unknown)
print("广播、GATT 电量和声音控制帧测试通过")

// Synthetic FE frames: the stable change is bit 2 of byte 26. A varying
// counter and battery changes must not appear in the result.
do {
    let start = Date(timeIntervalSince1970: 1000)
    var trial = ModeTrial(started: start, os: "test", build: "test", model: "budsfe")
    for i in 0..<4 {
        let date = start.addingTimeInterval(Double(30 * i))
        trial.mark(i % 2 == 0 ? "anc" : "ambient", at: date)
        for j in 0..<6 {
            var bytes = feFrame
            if i % 2 == 1 { bytes[26] ^= 4; bytes[33] = 42 }
            if j == 0 { bytes[26] ^= 1 }
            bytes[20] = UInt8(j)
            trial.sample(bytes, battery: AdvertisementDecoder.decode(bytes), rssi: -60, connectable: false,
                         background: false, at: date.addingTimeInterval(Double(j)))
        }
        if i < 3 { precondition(trial.candidates.isEmpty) }
    }
    precondition(trial.frames == 24)
    precondition(trial.candidates == ["39B [26] 0x04"])
    // 只有两种模式，还不算完成。
    precondition(!trial.isComplete)
    let saved = try JSONEncoder().encode(trial)
    let restored = try JSONDecoder().decode(ModeTrial.self, from: saved)
    precondition(restored.candidates == trial.candidates)
    precondition(!String(decoding: saved, as: UTF8.self).contains("baselines"))
    precondition(restored.entries.compactMap(\.delta).allSatisfy { $0[27..<36].allSatisfy { $0 == 0 } })
    trial.mark("off")
    precondition(trial.candidates.isEmpty)
}
// 三种模式各两轮、每轮切换 2 秒后有 3 帧以上：数据够用，实验可以自动结束。
do {
    let start = Date(timeIntervalSince1970: 5000)
    var trial = ModeTrial(started: start, os: "test", build: "test", model: "budsfe")
    let labels = ["anc", "ambient", "off", "anc", "ambient", "off"]
    for (i, label) in labels.enumerated() {
        let date = start.addingTimeInterval(Double(30 * i))
        trial.mark(label, at: date)
        precondition(!trial.isComplete)
        for j in 0..<6 {
            trial.sample(feFrame, battery: AdvertisementDecoder.decode(feFrame), rssi: -60, connectable: false,
                         background: false, at: date.addingTimeInterval(Double(j)))
        }
    }
    precondition(trial.isComplete)
}
print("ANC comparison passed")

do {
    let sample = BatterySample(date: Date(timeIntervalSince1970: 0), left: 0, right: nil, box: 100)
    let table = String(decoding: BatteryHistory.csv([sample]), as: UTF8.self)
    precondition(table.hasSuffix("1970-01-01T00:00:00Z,0,,100\r\n"))
    precondition(table.hasPrefix("\u{FEFF}时间(UTC)"))
}

do {
    var gate = FullChargeGate()
    precondition(!gate.reachedFull(.left, level: 100, charging: false))
    precondition(!gate.reachedFull(.left, level: 97, charging: false))
    precondition(gate.reachedFull(.left, level: 100, charging: true))
    precondition(!gate.reachedFull(.left, level: 100, charging: true))
    precondition(gate.reachedFull(.right, level: 100, charging: true))
    precondition(gate.reachedFull(.chargingCase, level: 100, charging: true))
    precondition(!gate.reachedFull(.left, level: 99, charging: false))
    precondition(!gate.reachedFull(.left, level: 100, charging: true))
    precondition(!gate.reachedFull(.left, level: 94, charging: false))
    precondition(gate.reachedFull(.left, level: 100, charging: false))
}
do {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let start = Date(timeIntervalSince1970: 0)
    var history = BatteryHistory()
    func record(_ minute: Int, _ left: Int?, _ right: Int?) {
        history.add(BatterySample(date: start.addingTimeInterval(Double(minute * 60)),
                                  left: left, right: right, box: 90))
    }
    record(0, 100, 96)
    record(10, 98, nil)
    record(20, 96, 90)
    record(30, 99, 88)
    record(40, 97, 86)
    record(60, 96, 84)
    record(100, 50, 42)
    record(1430, 40, 40)
    record(1440, 30, 30)
    record(1450, 25, 29)
    let days = history.dischargeDays(now: start.addingTimeInterval(87000), calendar: calendar)
    precondition(days.count == 2)
    precondition(days[0].part == .left && days[0].seconds == 3000 && days[0].drop == 7)
    precondition(abs(days[0].rate - 8.4) < 0.001)
    precondition(days[1].part == .right && days[1].seconds == 2400 && days[1].rate == 9)
    precondition(history.dischargeDays(now: start.addingTimeInterval(16 * 86400), calendar: calendar).isEmpty)
}
print("Full charge and discharge tests passed")

do {
    let base = Date(timeIntervalSince1970: 1700000000)
    var power = BatteryHistory()
    var log = UsageLog()
    for step in 0...2 {
        let now = base + Double(step * 600)
        let l = 95 - step * 5
        let r = 80 - step * 2
        power.add(BatterySample(date: now, left: l, right: r, box: 30 + step * 10))
        log.update(connected: true, now: now)
        log.recordLevels([.left: l, .right: r], at: now)
    }
    let last = base + 1200
    let left = power.forecast(.left, charging: false, now: last)!
    precondition(left.perHour == 30 && left.finish == last + 10200)
    precondition(power.forecast(.chargingCase, charging: true, now: last)?.finish == last + 3000)
    precondition(power.forecast(.right, charging: false, now: last + 901) == nil)
    precondition(power.forecast(.left, charging: false, now: last, since: base + 600) == nil)
    precondition(power.imbalance(since: base, now: last) == .left)
    precondition(power.imbalance(since: base + 600, now: last) == nil)
    precondition(log.sessions.last?.leftDrain?.used == 10 && log.sessions.last?.rightDrain?.used == 4)
    log.update(connected: true, now: last + 1500)
    log.recordLevels([.left: 30, .right: 100], at: last + 1500)
    precondition(log.sessions.last?.leftDrain?.used == 10 && log.sessions.last?.rightDrain?.used == 4)
    log.closeOpenSession()

    for step in 0...2 {
        power.add(BatterySample(date: base + 4000 + Double(step * 600),
                                left: 100 - step * 3, right: 80, box: nil))
    }
    power.add(BatterySample(date: base + 8000, left: 60, right: nil, box: nil))
    let prior = power.forecast(.left, charging: false, now: base + 8000)!
    precondition(!prior.usesCurrentRate && prior.historicalRuns == 2 && prior.perHour == 24)
    precondition(power.imbalance(since: base, now: base + 8000) == nil)

    let backup = BudsBackup(version: 1, created: base + 9000, history: power, usage: log,
                            palette: "薄荷绿", threshold: 20, breakMinutes: 60, refreshInterval: 300,
                            fullParts: ["左耳", "充电盒"])
    let bytes = try backup.encoded()
    let copy = try BudsBackup.read(bytes)
    precondition(copy.history == power && copy.usage == log && copy.fullParts == backup.fullParts)
    var json = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
    json["version"] = 9
    let invalid = try JSONSerialization.data(withJSONObject: json)
    precondition((try? BudsBackup.read(invalid)) == nil)
    json["version"] = 1
    json["threshold"] = 120
    let badSetting = try JSONSerialization.data(withJSONObject: json)
    precondition((try? BudsBackup.read(badSetting)) == nil)
    precondition((try? BudsBackup.read(Data("{}".utf8))) == nil)
}
print("Power insights and backup checks passed")

do {
    let start = Date(timeIntervalSince1970: 1700000000)
    func row(_ minute: Int, _ l: Int, _ r: Int, _ box: Int) -> BatterySample {
        BatterySample(date: start + Double(minute * 60), left: l, right: r, box: box)
    }
    let stuck = [row(0,20,30,90), row(5,26,30,87), row(10,35,30,84)]
    precondition(CaseLearning(samples: stuck).stalled == .right)
    precondition(CaseLearning(samples: stuck + [row(20,40,32,81)]).stalled == nil)
    precondition(CaseLearning(samples: [stuck[0], stuck[1],row(45,35,30,84)]).stalled == nil)
    let cycle = [row(0,10,10,90),row(5,20,20,85),row(10,30,30,80)]
    precondition(CaseLearning(samples: cycle).refills(box: 50) == nil)
    let cycles = CaseLearning(samples: cycle + [row(60,10,10,80),row(65,20,20,75),row(70,30,30,70)])
    precondition(cycles.refills(box: 50) == 1)
    let plan = TripPlan(hours: 3, levels: [.left: 75,.right: 50], rates: [.left: 25,.right: 25],
                        charging: [.right: 50])
    precondition(plan?.shortfall == 60 && plan?.topUp == 30)
    precondition(TripPlan(hours: 3, levels: [.right: 90], rates: [:], charging: [:]) == nil)
    var summary = EnduranceLog()
    let day = DischargeDay(day: start, part: .left, seconds: 3600, drop: 20)
    summary.merge([day])
    summary.merge([day])
    precondition(summary.valid && summary.days.count == 1 && EnduranceLog.hours(summary.days) == 5)

    var trial = ModeTrial(started: start, os: "test", build: "1.6", model: "budsfe")
    for i in 0..<4 {
        let t = start + Double(i * 10)
        trial.mark(i % 2 == 0 ? "A" : "B", at: t)
        var data = feFrame
        if i % 2 != 0 { data[26] ^= 4 }
        for j in 2...4 {
            trial.sample(data, battery: AdvertisementDecoder.decode(data), rssi: -45, connectable: false,
                         background: false, at: t + Double(j))
        }
    }
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let report = try LabReport.read(encoder.encode(LabReport(trial)))
    precondition(report.trial.frames == 12)
    precondition(report.frequentOffsets() == ["39B [26] · 3 次变化"])
    precondition(LabReport.repeatScore([report, report]).contains("100%"))
    precondition(LabReport.common([report, report]) == ["39B [26] 0x04"])
    precondition((try? LabReport.read(Data("{}".utf8))) == nil)
    let (box, left, right) = AdvertisementDecoder.levels(from: [255, 0, 100])
    precondition(box == nil && left == 0 && right == 100)
}
print("Travel, case charging, endurance and lab checks passed")

do {
    var policy = EnergyPolicy()
    precondition(policy.interval(base: 0, level: 20, misses: 3) == 0)
    precondition(policy.interval(base: 300, level: 70, misses: 0) == 600)
    precondition(policy.interval(base: 300, level: 20, misses: 0) == 150)
    precondition(policy.interval(base: 60, level: 1, misses: 0) == 60)
    precondition(policy.interval(base: 300, level: nil, misses: 2) == 1200)
    precondition(policy.interval(base: 300, level: nil, misses: 4) == 1800)
    policy.adaptive = false
    precondition(policy.interval(base: 300, level: nil, misses: 4) == 300)
    policy.night = true
    precondition(policy.quiet(23) && policy.quiet(0) && !policy.quiet(7))
    policy.start = 7
    precondition(!policy.quiet(7))
    policy.end = 9
    precondition(policy.quiet(8) && !policy.quiet(9))
    var log = UsageLog()
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let origin = Date(timeIntervalSince1970: 8 * 3600)
    for i in 0..<3 {
        let t = origin.addingTimeInterval(Double(i) * 86400)
        log.update(connected: true, now: t)
        log.update(connected: true, now: t + 660)
        log.update(connected: false, now: t + 661)
        let hour = log.usualHour(now: t + 700, calendar: cal)
        precondition(i == 2 ? hour == 8 : hour == nil)
    }
}
print("Adaptive refresh, sleep and habit checks passed")

do {
    var gate = BoxNoticeGate()
    let now = Date(timeIntervalSince1970: 1000)
    precondition(!gate.observe(box: 50, now: now, eligible: false))
    precondition(!gate.observe(box: nil, now: now, eligible: true))
    precondition(gate.observe(box: 50, now: now, eligible: true))
    precondition(!gate.observe(box: 50, now: now + 1, eligible: true))
    gate.missedBox()
    precondition(!gate.observe(box: 50, now: now + 299, eligible: true))
    precondition(gate.observe(box: 50, now: now + 300, eligible: true))
    precondition(!gate.observe(box: 49, now: now + 901, eligible: true))
    precondition(LowMessage.render("{部位}还剩{电量}", part: .right, level: 18) == "右耳还剩18%")
    precondition(LowMessage.render(" ", part: .chargingCase, level: 5) == "充电盒只剩 5%，请尽快充电。")
}
print("Box notice and low battery template checks passed")

do {
    let suite = "BudsSettingsTest." + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = SystemPreferences(defaults)
    precondition(prefs.full == Set(BatteryPart.allCases))
    precondition(prefs.refresh == 300 && prefs.threshold == 20)
    precondition(prefs.live && !prefs.background && !prefs.alerts)
    var legacy = EnergyPolicy()
    legacy.adaptive = false
    legacy.start = 21
    legacy.habit = true
    defaults.set(try JSONEncoder().encode(legacy), forKey: "energy17")
    defaults.set([BatteryPart.left.rawValue], forKey: "fullParts")
    defaults.set(true, forKey: "fullRight")
    prefs.save(prefs.energy)
    prefs.save(prefs.full)
    precondition(!defaults.bool(forKey: "adaptiveRefresh"))
    precondition(prefs.full == Set([BatteryPart.left, .right]))
    precondition(!defaults.bool(forKey: "fullCase"))
    defaults.set(true, forKey: "energySaver")
    defaults.set(false, forKey: "followLowPower")
    defaults.set(0, forKey: "refreshInterval")
    defaults.set(15, forKey: "alertThreshold")
    precondition(prefs.refresh == 0 && prefs.threshold == 15)
    let merged = prefs.energy
    precondition(merged.saver && !merged.followSystem && !merged.adaptive)
    precondition(merged.habit && merged.start == 21)
    prefs.save(Set<BatteryPart>())
    precondition(prefs.full.isEmpty && !defaults.bool(forKey: "fullLeft"))
    prefs.save(EnergyPolicy())
    precondition(defaults.bool(forKey: "adaptiveRefresh") && !defaults.bool(forKey: "energySaver"))
    defaults.set(-1, forKey: "refreshInterval")
    defaults.set(99, forKey: "alertThreshold")
    precondition(prefs.refresh == 300 && prefs.threshold == 20)
}
print("System settings migration and round-trip checks passed")

do {
    let origin = Date(timeIntervalSince1970: 1700000000)
    var usage = UsageLog()
    var labels: [String:String] = [:]
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    for index in 0..<3 {
        let t = origin.addingTimeInterval(86400 * Double(index))
        usage.update(connected: true, now: t)
        usage.update(connected: true, now: t + 900)
        usage.update(connected: false, now: t + 920)
        labels[String(t.timeIntervalSince1970)] = "通勤"
    }
    let now = origin + 3 * 86400
    precondition(usage.suggestion(at: now, labels: labels, calendar: calendar) == "通勤")
    precondition(usage.suggestion(at: now + 4 * 3600, labels: labels, calendar: calendar) == nil)
    var history = BatteryHistory()
    history.add(BatterySample(date: origin, left: 60, right: 65, box: 70))
    history.add(BatterySample(date: origin + 720, left: 61, right: 59, box: 67))
    precondition(history.chargeNotes(.left).count == 1)
    precondition(history.chargeNotes(.right).count == 1)
    let events = BudsEvent.timeline(usage, history)
    precondition(events.count == 9 && events.first?.date == usage.sessions.last?.finish)
    let extras = BackupExtras(strings: ["nickname18":"通勤耳机"], bools: ["simple17":true],
        order: ["tabs19":["工具","耳机"]], hours: 3, shade: 0.55, energy: EnergyPolicy(),
        scenes: labels, radio: [], photo: nil, trials: [], controls: Data("{}".utf8),
        alternateIcon: false, cleaningInterval: 7)
    let backup = BudsBackup(version: 2, created: now, history: history, usage: usage,
        palette: "薄荷绿", threshold: 20, breakMinutes: 60, refreshInterval: 300, fullParts: [], extras: extras)
    let data = try backup.encoded()
    let recovered = try BudsBackup.read(data, now: now)
    precondition(recovered.extras?.scenes == labels && recovered.usage == usage)
    var root = try JSONSerialization.jsonObject(with: data) as! [String:Any]
    var invalid = root["extras"] as! [String:Any]
    invalid["bools"] = ["notAnAllowedKey":true]
    root["extras"] = invalid
    let bad = try JSONSerialization.data(withJSONObject: root)
    precondition((try? BudsBackup.read(bad, now: now)) == nil)
}
print("Scene suggestions, timeline, charging diagnostics and v2 backup checks passed")

do {
    var calibration = RateCalibration()
    calibration.record(predicted: 20, actual: 10)
    calibration.record(predicted: 20, actual: 10)
    precondition(calibration.factor == 1)
    calibration.record(predicted: 20, actual: 10)
    precondition(calibration.factor == 0.85)
    for _ in 0..<9 { calibration.record(predicted: 20, actual: 40) }
    precondition(calibration.factor == 1.15 && calibration.ratios.count == 8)
    calibration.record(predicted: 0, actual: 40)
    precondition(calibration.ratios.count == 8)

    let first = Date(timeIntervalSince1970: 1700000000)
    var history = BatteryHistory()
    for i in 0..<4 {
        let session = first + Double(7200 * i)
        for (j, level) in [100,98,96,92,88].enumerated() {
            if i == 3 && j > 2 { break }
            history.add(BatterySample(date: session + Double(600*j), left: level, right: 100 - 2*j,
                                      box: nil, sessionStart: session))
        }
    }
    let current = first + 21600
    let a = history.forecast(.left, charging: false, now: current + 1200, since: current)!
    let b = history.forecast(.right, charging: false, now: current + 1200, since: current)!
    precondition(a.calibration.ratios.count == 3 && a.calibration.factor == 1.15)
    precondition(abs(a.perHour - 15.87) < 0.001)
    precondition(abs(b.perHour - 12) < 0.001 && b.calibration.factor == 1)
    precondition(LogLevel.classify("BLE 广播", fields: [:]) == .debug)
    precondition(LogLevel.classify("耳机已连接", fields: [:]) == .info)
    precondition(LogLevel.classify("读取超时", fields: [:]) == .warning)
    precondition(LogLevel.classify("GATT 特征", fields: ["错误":"ATT 5"]) == .error)
}
print("Per-ear calibration and log severity checks passed")
