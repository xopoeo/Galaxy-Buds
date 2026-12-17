import SwiftUI

struct ModelPicker: View {
    @ObservedObject var bluetooth: BluetoothMonitor

    var body: some View {
        List {
            Section {
                row(nil)
            } footer: {
                Text("手动选择后，所有耳机都按所选型号显示名称和图片。自定义昵称优先显示。蓝牙控制仍使用自动识别的型号。")
            }
            Section("手动选择") {
                ForEach(BudsModel.all) { model in
                    row(model)
                }
            }
        }
        .navigationTitle("耳机型号")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ choice: BudsModel?) -> some View {
        let model = choice ?? bluetooth.model
        let selected = choice == bluetooth.manualModel
        return Button {
            bluetooth.selectDisplayModel(choice)
        } label: {
            HStack(spacing: 12) {
                BudsImage(model: model, height: 36)
                    .frame(width: 66).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(choice == nil ? "自动识别" : model.name).font(.body.weight(.medium))
                    Text(choice == nil ? (model == .unknown ? "暂未识别" : model.name)
                         : model.modelNumbers.joined(separator: " / "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                }
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
