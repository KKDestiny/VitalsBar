import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox(label: Text("菜单栏显示").font(Theme.font(12, weight: .semibold))) {
                    VStack(spacing: 8) {
                        metricToggle(.cpu, "CPU 使用率", isOn: $settings.showCPU)
                        metricToggle(.memory, "内存使用量", isOn: $settings.showMemory)
                        metricToggle(.disk, "磁盘容量", isOn: $settings.showDisk)
                        metricToggle(.network, "网络上下行速度", isOn: $settings.showNetwork)
                        Divider()
                        HStack {
                            Image(systemName: "percent")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            Text("显示百分比数字")
                            Spacer()
                            Toggle("", isOn: $settings.showPercent).labelsHidden().toggleStyle(.switch)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                }
                GroupBox(label: Text("历史趋势图").font(Theme.font(12, weight: .semibold))) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "clock")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            Text("X 轴标签")
                            Spacer()
                            Picker("", selection: $settings.axisClock) {
                                Text("时间").tag(true)
                                Text("距现在的时长").tag(false)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 168)
                        }
                        Text("悬停图表可查看具体时间与数值")
                            .font(Theme.font(10))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 26)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                }
                GroupBox(label: Text("刷新间隔").font(Theme.font(12, weight: .semibold))) {
                    Picker("", selection: $settings.refreshInterval) {
                        ForEach(Settings.intervalOptions, id: \.self) { interval in
                            Text("\(Int(interval)) 秒").tag(interval)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                }
                GroupBox(label: Text("通用").font(Theme.font(12, weight: .semibold))) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: "power")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            Text("开机自动启动")
                            Spacer()
                            Toggle("", isOn: $settings.launchAtLogin).labelsHidden().toggleStyle(.switch)
                        }
                        if let error = settings.launchAtLoginError {
                            Text("无法设置：\(error)。请确认 VitalsBar.app 位于“应用程序”文件夹。")
                                .font(Theme.font(10))
                                .foregroundStyle(Theme.critical)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                }
                HStack {
                    Text("VitalsBar \(settings.version)")
                        .font(Theme.font(11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("退出 VitalsBar") { NSApp.terminate(nil) }
                }
            }
            .padding(14)
        }
    }

    private func metricToggle(_ metric: Metric, _ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Image(systemName: metric.icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(metric.color)
                .frame(width: 18)
            Text(title)
            Spacer()
            Toggle("", isOn: isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}
