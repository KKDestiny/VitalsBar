import Foundation
import SwiftUI

/// 菜单栏监控的指标类型，贯穿菜单栏、概览行和图表。
enum Metric: String, CaseIterable, Identifiable {
    case cpu, memory, disk, network

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "内存"
        case .disk: return "磁盘"
        case .network: return "网络"
        }
    }

    var icon: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .disk: return "internaldrive"
        case .network: return "arrow.up.arrow.down"
        }
    }

    var color: Color {
        switch self {
        case .cpu: return Theme.cpu
        case .memory: return Theme.memory
        case .disk: return Theme.disk
        case .network: return Theme.download
        }
    }
}

enum ChartRange: Int, CaseIterable, Identifiable {
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case oneHour = 3600

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .oneMinute: return "1分"
        case .fiveMinutes: return "5分"
        case .fifteenMinutes: return "15分"
        case .oneHour: return "1小时"
        }
    }

    var seconds: TimeInterval { Double(rawValue) }
}

enum ProcessSort: String, CaseIterable, Identifiable {
    case memory, cpu, network

    var id: String { rawValue }

    var title: String {
        switch self {
        case .memory: return "内存"
        case .cpu: return "CPU"
        case .network: return "网络"
        }
    }
}

/// 面板的 UI 状态（跨开关保留），以及菜单栏高亮状态。
final class PopoverState: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case overview, network, processes, settings

        var id: String { rawValue }

        var title: String {
            switch self {
            case .overview: return "概览"
            case .network: return "网络"
            case .processes: return "应用"
            case .settings: return "设置"
            }
        }
    }

    @Published var tab: Tab = .overview
    @Published var chartMetric: Metric = .cpu
    @Published var range: ChartRange = .fiveMinutes
    @Published var processSort: ProcessSort = .memory
    @Published var isPopoverShown = false
    var barHeight: CGFloat = NSStatusBar.system.thickness
}
