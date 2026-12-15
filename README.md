# Galaxy Buds

1.2 版使用原生底部标签页，自动刷新默认每 5 分钟，支持手动刷新与 1、5、15、30 分钟。首页会标记音频路由、BLE 连接或广播发现状态，并显示读数时间。诊断页按设备归组 BLE 广播。

石墨色 Galaxy Buds FE 产品图来自 [Samsung Experience Store](https://samsungshop.com.ua/headphones/garnitura-bluetooth-samsung-galaxy-buds-fe-sm-r400-graphite-sm-r400nzaasek.html)。

适用于第一代 Samsung Galaxy Buds FE（SM-R400 / SM-R400N）的 iPhone 电量助手。使用 Swift、SwiftUI 和 CoreBluetooth。打开应用后会自动扫描，首页分别显示左耳、右耳和充电盒电量。

## 下载和安装

1. 打开 [GitHub Actions](https://github.com/xopoeo/Galaxy-Buds/actions/workflows/build.yml)，选择最新一次成功的「构建待重签 IPA」。也可以从工作流页面手动运行。
2. 登录 GitHub 后下载 `GalaxyBuds-resign`，解压得到 `GalaxyBuds-resign.ipa`。
3. 在全能签导入 IPA，使用你已有且适用于这台 iPhone 的证书和描述文件签名，然后安装。

GitHub Actions 使用 macOS 26 运行器编译真机版本。打包时使用临时签名将 App Group 权限嵌入主应用和小组件，安装前需用你的证书和描述文件重签。

## 电量和连接状态

- 优先从三星 Easy Setup 广播读取电量。这个路径支持不可连接的 BLE 广播。使用 [Pinna-Buds-FE 实测过的解码器和型号识别](https://github.com/Bilazzzz/Pinna-Buds-FE/blob/0a04d03a9d1a34d510f2b1a7e7f1f9185c063c5f/docs/BUDS-FE-IOS-TRANSPORT.md)。通过第一代型号或名称选中耳机，再使用广播中的配对标记校验后续数据。
- 耳机提供 GATT 连接时，尝试读取标准电池服务 `180F`、特征 `2A19` 和呈现格式描述符 `2904`。描述符明确标识左右耳时才把电量填入对应位置。充电盒可通过已识别左右耳时的标准主电池约定获得。型号不明确的外设可用于诊断。
- 任何缺失、越界或无法归属的电量显示「暂不可用」。系统蓝牙的音频连接和 App 的 BLE 数据连接分别存在。App 显示 BLE 未连接时，仍可能收到有效电量广播。
- 如果没收到广播，请在耳机靠近 iPhone 时重新打开盒盖，然后点「刷新电量」。

## 蓝牙诊断

1.1 版在 iOS 26 及以上使用系统液态玻璃。噪声控制沿用 Pinna 的帧格式，实验性支持主动降噪、关闭、环境音及强度。只有已识别的 FE 暴露三星 A7A473E9 服务及可写 A7A48311 特征时才启用。写入成功只表示数据传输结果。部分 FE 固件仅广播电量。

## 桌面小组件

应用内含小号和中号 WidgetKit 桌面组件。使用全能签时保留 PlugIns/BudsWidget.appex。主应用和扩展的最终签名必须能访问同一个应用组。IPA 已内嵌 group.io.github.xopoeo.galaxybuds。若签名工具通过 ALTAppGroups 写入映射，组件也会读取主应用的映射。打开应用的「桌面小组件」查看主应用的共享容器状态。组件显示上次读取时间，系统决定刷新时机。

## 导出日志

从首页右上角进入「蓝牙诊断」。重新扫描时会保存 iOS 可见的广播字段、完整厂商数据、可连接标记、RSSI，以及发现的 GATT 服务、特征、属性、描述符和读取结果。可选记录其他附近设备。每次运行保留最近 750 条，导出为文本，每行一条 JSON。记录保留在本次应用运行期间，可以随时导出或清除。

## 源码来源

项目复用 [Pinna](https://github.com/ZASAonSK/Pinna) 和 [Pinna-Buds-FE](https://github.com/Bilazzzz/Pinna-Buds-FE) 的 BLE 广播解析、Buds 型号识别和图标。复用的 FE 版本为 `0a04d03a9d1a34d510f2b1a7e7f1f9185c063c5f`，保留 MIT 许可证。
