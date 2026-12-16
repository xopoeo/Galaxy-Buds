import MapKit
import SwiftUI
import UIKit

struct FinderView: View {
    @ObservedObject var bluetooth: BluetoothMonitor
    @ObservedObject var finder: FinderModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    signalCard
                    placeCard
                }
                .padding(.horizontal, 18).padding(.bottom, 28)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .screen()
            .navigationTitle("查找耳机")
            .onDisappear { bluetooth.stopFinding() }
        }
    }

    // MARK: 信号

    private var signalCard: some View {
        VStack(spacing: 18) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let live = isLive(now: context.date)
                VStack(spacing: 14) {
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.08), lineWidth: 10)
                        if live, let signal = finder.signal {
                            Circle().trim(from: 0, to: CGFloat(FinderModel.Proximity(rssi: signal).bars) / 4)
                                .stroke(Theme.gradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.smooth, value: signal)
                        }
                        VStack(spacing: 4) {
                            Text(live ? (finder.signal.map { FinderModel.Proximity(rssi: $0).title } ?? "--") : "--")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                            if live, let signal = finder.signal {
                                Text("\(signal) dBm").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    .frame(width: 190, height: 190)
                    Text(hint(live: live)).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            Button {
                if finder.finding { bluetooth.stopFinding() } else { bluetooth.startFinding() }
            } label: {
                Text(finder.finding ? "停止查找" : "开始查找").frame(maxWidth: .infinity)
            }
            .buttonStyle(PillButtonStyle(prominent: !finder.finding))
            .disabled(bluetooth.state != .poweredOn)
        }
        .card()
    }

    /// 最近 6 秒内收到过广播才算有信号。
    private func isLive(now: Date) -> Bool {
        guard finder.finding, let date = finder.signalDate else { return false }
        return now.timeIntervalSince(date) < 6
    }

    private func hint(live: Bool) -> String {
        if !finder.finding { return "点「开始查找」后拿着手机四处走动，信号越强，耳机越近。" }
        if live { return "边走边看，数值越大（越接近 0）表示越近。" }
        return "没有收到耳机广播。请打开充电盒盖，或把耳机从盒里拿出来。盒盖合上时耳机不广播，无法定位。"
    }

    // MARK: 最后出现

    private var placeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("最后一次发现").font(.headline)
            if let seen = finder.lastSeen {
                Label(seen.formatted(.relative(presentation: .named)) + "（" + seen.formatted(.dateTime.month().day().hour().minute()) + "）",
                      systemImage: "clock")
                    .font(.subheadline)
            } else {
                Text("还没有发现过耳机。").font(.subheadline).foregroundStyle(.secondary)
            }

            if let place = finder.place {
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: place.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)))) {
                    MapCircle(center: place.coordinate, radius: place.accuracy)
                        .foregroundStyle(Theme.accent.opacity(0.18))
                    Marker("耳机最后出现的地点", systemImage: "earbuds", coordinate: place.coordinate)
                        .tint(Theme.accent)
                }
                .id(place.date)
                .frame(height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                HStack {
                    Text("记录于 " + place.date.formatted(.dateTime.month().day().hour().minute()))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("在地图中打开") { open(place) }.buttonStyle(PillButtonStyle())
                }
            } else if finder.recordLocation {
                Text("还没有位置记录。应用运行并收到耳机广播时，会记下当时手机所在的位置。")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Toggle("记录发现耳机时的位置", isOn: $finder.recordLocation).tint(Theme.accent)
            if finder.locationDenied {
                VStack(alignment: .leading, spacing: 8) {
                    Text("没有定位权限，无法记录位置。").font(.footnote).foregroundStyle(Theme.warning)
                    Button("打开系统设置") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }.buttonStyle(PillButtonStyle())
                }
            }
            Text("位置是收到耳机广播时手机所在的位置，只在应用运行时记录，只保存在本机。")
                .font(.caption).foregroundStyle(.secondary)
            if finder.place != nil {
                Button("清除位置记录", role: .destructive) { finder.clearPlace() }.font(.footnote)
            }
        }
        .card()
    }

    private func open(_ place: SeenPlace) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
        item.name = "耳机最后出现的地点"
        item.openInMaps()
    }
}
