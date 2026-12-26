import SwiftUI

struct PopoverRootView: View {
    static let size = CGSize(width: 380, height: 512)

    @ObservedObject var settings: Settings
    @ObservedObject var center: MetricsCenter
    @ObservedObject var ui: PopoverState

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.50percent")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("VitalsBar")
                    .font(.system(size: 13, weight: .semibold))
            }
            Spacer()
            Picker("", selection: $ui.tab) {
                ForEach(PopoverState.Tab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 224)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        switch ui.tab {
        case .overview: OverviewView(center: center, ui: ui, settings: settings)
        case .network: NetworkView(center: center)
        case .processes: ProcessesView(center: center, ui: ui)
        case .settings: SettingsView(settings: settings)
        }
    }
}
