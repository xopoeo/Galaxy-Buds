import MapKit
import SwiftUI
import UIKit

/// 耳机最后出现的位置。需要在“更多”里打开“记录耳机位置”。
struct FinderView: View {
    @ObservedObject var finder: FinderModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    PageTitle(text: "耳机位置")
                    placeCard
                    if finder.locationDenied { permissionCard }
                }
                .padding(.horizontal, 18).padding(.bottom, 28)
                .frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .screen()
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var placeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let seen = finder.lastSeen {
                Label(seen.formatted(.relative(presentation: .named)) + "（" + seen.formatted(.dateTime.month().day().hour().minute()) + "）",
                      systemImage: "clock")
                    .font(.subheadline)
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
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                HStack {
                    Text("记录于 " + place.date.formatted(.dateTime.month().day().hour().minute()))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("在地图中打开") { open(place) }.buttonStyle(PillButtonStyle())
                }
                Button("清除位置记录", role: .destructive) { finder.clearPlace() }.font(.footnote)
            } else {
                Text("还没有位置记录。应用运行并收到耳机广播时，会记下当时手机所在的位置。")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Text("位置是收到耳机广播时手机所在的位置，只在应用运行时记录，只保存在本机。")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card()
    }

    private var permissionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("没有定位权限，无法记录位置。").font(.footnote).foregroundStyle(Theme.warning)
            Button("打开系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }.buttonStyle(PillButtonStyle())
        }
        .card()
    }

    private func open(_ place: SeenPlace) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate))
        item.name = "耳机最后出现的地点"
        item.openInMaps()
    }
}
