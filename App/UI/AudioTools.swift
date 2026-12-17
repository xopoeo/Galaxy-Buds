import SwiftUI
import AVFoundation

/// Short, low-amplitude stereo PCM with a fade at each end.
private func testTone(pan: Int) -> Data {
    let frames = 11025
    var wave = Data()
    func ascii(_ s: String) { wave.append(contentsOf: s.utf8) }
    func put<T: FixedWidthInteger>(_ n: T) {
        var v = n.littleEndian
        withUnsafeBytes(of: &v) { wave.append(contentsOf: $0) }
    }
    ascii("RIFF"); put(UInt32(36 + frames * 4)); ascii("WAVEfmt ")
    put(UInt32(16)); put(UInt16(1)); put(UInt16(2)); put(UInt32(44100))
    put(UInt32(176400)); put(UInt16(4)); put(UInt16(16))
    ascii("data"); put(UInt32(frames * 4))
    for i in 0..<frames {
        let gain = min(1.0, Double(min(i, frames - 1 - i)) / 440)
        let sample = Int16(2400 * gain * sin(2 * Double.pi * 523.25 * Double(i) / 44100))
        put(pan == 1 ? Int16(0) : sample)
        put(pan == -1 ? Int16(0) : sample)
    }
    return wave
}

@MainActor private final class AudioBench: ObservableObject {
    @Published var note = "请先调低音量，确认输出设备。"
    @Published var recording = false
    @Published var hasClip = false
    @Published var waiting = false
    @Published var trials: [Int] = []
    private var start: TimeInterval?
    private var player: AVAudioPlayer?
    private var mic: AVAudioRecorder?
    private var work: Task<Void, Never>?
    private let session = AVAudioSession.sharedInstance()
    private let clip = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
    private var active = false
    private var previousInput: AVAudioSessionPortDescription?
    private var selectedInput = false
    private var saved: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?

    private func activate(microphone: Bool) throws {
        saved = (session.category, session.mode, session.categoryOptions)
        try session.setCategory(microphone ? .playAndRecord : .playback, mode: .default,
                                options: microphone ? [.allowBluetooth] : [])
        try session.setActive(true)
        active = true
    }
    func stop() {
        work?.cancel(); work = nil
        player?.stop(); player = nil
        if let mic {
            mic.stop()
            hasClip = (try? AVAudioPlayer(contentsOf: clip)) != nil
            note = hasClip ? "录音已停止，可回放或删除。" : "没有可播放的录音。"
        }
        mic = nil
        recording = false; waiting = false; start = nil
        if selectedInput {
            try? session.setPreferredInput(previousInput)
            selectedInput = false
            previousInput = nil
        }
        if active { try? session.setActive(false, options: .notifyOthersOnDeactivation); active = false }
        if let saved { try? session.setCategory(saved.0, mode: saved.1, options: saved.2) }
        saved = nil
    }
    func erase() {
        stop()
        try? FileManager.default.removeItem(at: clip)
        hasClip = false
        note = "测试已结束。"
    }
    private func finish(after seconds: Double) {
        work = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            let timedOut = self?.waiting == true
            self?.stop()
            if timedOut { self?.note = "本轮已超时，请重新测试。" }
        }
    }
    func play(_ pan: Int? = nil, timed: Bool = false) {
        stop()
        do {
            let sound: AVAudioPlayer
            if let pan { sound = try AVAudioPlayer(data: testTone(pan: pan)) }
            else { sound = try AVAudioPlayer(contentsOf: clip) }
            try activate(microphone: false)
            sound.prepareToPlay()
            player = sound
            if timed {
                waiting = true
                note = "听到短音立即点击下方按钮"
                work = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(Int.random(in: 900...2600))) } catch { return }
                    guard let self, self.waiting else { return }
                    self.start = ProcessInfo.processInfo.systemUptime
                    if sound.play() { self.finish(after: 3) }
                    else { self.stop(); self.note = "无法播放" }
                }
            } else {
                guard sound.play() else { throw CocoaError(.fileReadUnknown) }
                note = "输出 · " + (session.currentRoute.outputs.first?.portName ?? "系统默认")
                finish(after: sound.duration + 0.4)
            }
        } catch { stop(); note = "无法播放，请检查音频输出。" }
    }
    func tap() {
        let delta = start.map { Int((ProcessInfo.processInfo.systemUptime - $0) * 1000) }
        stop()
        guard let delta else { note = "点击过早，请重试。"; return }
        trials = Array((trials + [delta]).suffix(5))
        note = "本次 \(delta) 毫秒，包含人的反应时间。"
    }
    func record() {
        erase()
        note = "正在申请麦克风权限…"
        work = Task { [weak self] in
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard !Task.isCancelled, let self else { return }
            guard allowed else { self.note = "未获麦克风权限，请在系统设置中开启。"; return }
            do {
                try self.activate(microphone: true)
                if let input = self.session.availableInputs?.first(where: { $0.portType == .bluetoothHFP }) {
                    self.previousInput = self.session.preferredInput
                    self.selectedInput = true
                    try? self.session.setPreferredInput(input)
                }
                let mic = try AVAudioRecorder(url: self.clip, settings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1
                ])
                guard mic.record(forDuration: 8) else { throw CocoaError(.fileWriteUnknown) }
                self.mic = mic; self.recording = true
                self.note = "正在录音 · " + (self.session.currentRoute.inputs.first?.portName ?? "系统默认输入")
                self.finish(after: 8)
            } catch { self.stop(); self.note = "录音失败，请检查输入设备。" }
        }
    }
}

struct AudioTools: View {
    @StateObject private var bench = AudioBench()
    @Environment(\.scenePhase) private var phase
    var body: some View {
        List {
            Section {
                Text(bench.note).foregroundStyle(Theme.accent2)
                Button("停止测试") { bench.stop() }
            } footer: { Text("使用系统当前音频路由，可能暂停其他音频。单声道或声道平衡设置会影响结果。") }
            Section("左右声道") {
                HStack {
                    Button("左耳 ◀") { bench.play(-1) }
                    Spacer()
                    Button("▶ 右耳") { bench.play(1) }
                }.buttonStyle(.bordered).disabled(bench.recording)
            }
            Section {
                Button(bench.recording ? "停止录音" : "录音 8 秒") {
                    if bench.recording { bench.stop() } else { bench.record() }
                }
                if bench.hasClip {
                    Button("回放录音") { bench.play() }
                    Button("删除录音", role: .destructive) { bench.erase() }
                }
            } header: { Text("麦克风") } footer: {
                Text("优先选择蓝牙通话麦克风，请核对显示的输入名。重新录制或离开此页会删除临时录音。")
            }
            Section {
                Button(bench.waiting ? "听到了" : "开始反应测试") {
                    if bench.waiting { bench.tap() } else { bench.play(0, timed: true) }
                }.buttonStyle(.borderedProminent).disabled(bench.recording)
                if !bench.trials.isEmpty {
                    Text("最近 \(bench.trials.count) 次平均 \(bench.trials.reduce(0,+) / bench.trials.count) 毫秒")
                    Button("清空结果") { bench.trials = [] }
                }
            } header: { Text("音频延迟体验") } footer: {
                Text("随机播放短音，听见后立即点击。结果包括输出缓冲、无线传输和个人反应时间，不能单独测出蓝牙延迟。")
            }
        }.navigationTitle("声音测试")
        .onDisappear { bench.erase() }
        .onChange(of: phase) { _, state in if state == .background { bench.erase() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification).receive(on: RunLoop.main)) { _ in bench.stop() }
    }
}
