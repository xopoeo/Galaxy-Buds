import SwiftUI
import WidgetKit

struct WidgetOptions: View {
    @AppStorage("widgetLayout19") private var layout = "电量"
    @AppStorage("widgetStyle19") private var style = "彩色"
    var body: some View {
        Form {
            Section("桌面小组件") {
                Picker("显示内容", selection: $layout) {
                    ForEach(["电量","续航","使用时长"], id: \.self) { Text($0).tag($0) }
                }
                Picker("背景", selection: $style) {
                    ForEach(["彩色","通透","纯黑"], id: \.self) { Text($0).tag($0) }
                }
                Text("应用到全部桌面组件。通透模式使用半透明底色，最终效果取决于系统渲染。").font(.caption)
                if Reading.defaults == nil { Text("未检测到可共享的 App Group，请检查重签配置。").foregroundStyle(Theme.warning) }
            }
            Section("Siri 与快捷指令") {
                Text("查询 Galaxy Buds 预计续航")
                Text("查询 Galaxy Buds 今日使用时长")
                Text("使用最近存储的记录，今日时长指已记录的音频连接时间。").font(.caption)
            }
            Section("连接后打开应用") {
                Text("在快捷指令中添加个人自动化，选「蓝牙」和你的耳机，触发条件选「已连接」。添加「打开 URL」操作并填入下方地址，按需选择立即运行。")
                Text("xopoeo-buds://home").textSelection(.enabled)
            }
        }.navigationTitle("小组件与自动化")
        .onChange(of: layout) { _, value in WidgetMetrics.publish(WidgetMetrics.layout, value: value); WidgetCenter.shared.reloadAllTimelines() }
        .onChange(of: style) { _, value in WidgetMetrics.publish(WidgetMetrics.style, value: value); WidgetCenter.shared.reloadAllTimelines() }
    }
}
