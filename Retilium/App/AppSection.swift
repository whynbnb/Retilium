import Foundation

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard
    case lan
    case ports
    case wifi
    case bluetooth
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "网络概览"
        case .lan: "局域网扫描"
        case .ports: "本机端口"
        case .wifi: "Wi-Fi 信号"
        case .bluetooth: "蓝牙扫描"
        case .system: "系统信息"
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: "一眼掌握本机网络、设备与无线状态"
        case .lan: "快速发现局域网设备、Bonjour 服务与开放端口"
        case .ports: "查看本机正在监听的端口及其所属进程"
        case .wifi: "实时信号强度、信道分析与附近网络扫描"
        case .bluetooth: "扫描附近低功耗蓝牙设备的广播与 RSSI"
        case .system: "Apple Silicon 硬件、macOS 与网络接口详情"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.67percent"
        case .lan: "point.3.connected.trianglepath.dotted"
        case .ports: "list.bullet.rectangle.portrait"
        case .wifi: "wifi"
        case .bluetooth: "dot.radiowaves.left.and.right"
        case .system: "cpu"
        }
    }
}
