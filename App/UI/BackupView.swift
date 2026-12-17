import SwiftUI
import UniformTypeIdentifiers

private struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw BudsBackup.Failure.invalid }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

struct BackupView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @State private var document: BackupDocument?
    @State private var importing = false
    @State private var exporting = false
    @State private var pending: BudsBackup?
    @State private var confirm = false
    @State private var message = ""

    var body: some View {
        List {
            Section {
                LabeledContent("电量采样", value: "\(bluetooth.history.samples.count) 条")
                LabeledContent("使用记录", value: "\(bluetooth.usage.sessions.count) 段")
                Button("导出备份") {
                    do {
                        document = BackupDocument(try bluetooth.backup().encoded())
                        exporting = true
                    } catch { message = "无法生成备份，请检查记录时间或数据大小。" }
                }
                Button("选择备份文件") { importing = true }
            } footer: {
                Text("保存电量、长期摘要、使用记录、主题、提醒阈值、充满选项和刷新间隔。文件包含使用时间，请妥善保管。位置、蓝牙标识、实验日志和权限开关不在备份中。")
            }
            if let file = pending {
                Section("恢复预览") {
                    LabeledContent("备份日期", value: file.created.formatted())
                    LabeledContent("电量采样", value: "\(file.history.samples.count) 条")
                    LabeledContent("使用记录", value: "\(file.usage.sessions.count) 段")
                    LabeledContent("长期摘要", value: "\(file.endurance?.days.count ?? 0) 条")
                    LabeledContent("主题", value: file.palette)
                    Button("恢复并替换现有记录", role: .destructive) { confirm = true }
                    Button("取消预览") { pending = nil }
                }
            }
            if !message.isEmpty { Text(message).font(.footnote) }
        }
        .screen()
        .navigationTitle("备份与恢复")
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "Galaxy-Buds-\(Int(Date().timeIntervalSince1970))") { result in
            switch result {
            case .success: message = "备份已保存"
            case .failure: message = "未能保存文件"
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            pending = nil
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: BudsBackup.limit + 1) ?? Data()
                pending = try BudsBackup.read(data)
                message = ""
            } catch { message = "备份无效、版本不支持或超过 12 MB。现有数据未更改。" }
        }
        .confirmationDialog("将替换当前电量、使用记录与偏好设置。建议先导出当前数据。", isPresented: $confirm, titleVisibility: .visible) {
            Button("确认替换", role: .destructive) {
                guard let file = pending else { return }
                do {
                    try bluetooth.restore(file)
                    pending = nil
                    message = "已恢复。当前连接会重新开始计时。"
                } catch { message = "写入失败，请检查存储空间后重试。" }
            }
        }
    }
}
