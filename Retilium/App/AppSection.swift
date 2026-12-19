import SwiftUI

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case dashboard
    case lan
    case ports
    case wifi
    case bluetooth
    case tools
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: L("网络概览", "Overview")
        case .lan: L("局域网扫描", "LAN Scan")
        case .ports: L("本机端口", "Local Ports")
        case .wifi: L("Wi-Fi 信号", "Wi-Fi Signals")
        case .bluetooth: L("蓝牙扫描", "Bluetooth Scan")
        case .tools: L("网络工具", "Network Tools")
        case .system: L("系统信息", "System Info")
        }
    }

    var subtitle: String {
        switch self {
        case .dashboard: L("本机网络、设备与无线状态概览", "Local network, devices and wireless status at a glance")
        case .lan: L("发现局域网设备、Bonjour 服务与开放端口", "Discover LAN devices, Bonjour services and open ports")
        case .ports: L("查看本机正在监听的端口及其所属进程", "Inspect local listening ports and the processes that own them")
        case .wifi: L("实时信号强度、信道分析与附近网络扫描", "Live signal strength, channel details and nearby network scan")
        case .bluetooth: L("扫描附近低功耗蓝牙设备的广播与 RSSI", "Scan nearby Bluetooth Low Energy advertisements and RSSI")
        case .tools: L("Ping、路由追踪、DNS 查询、端口检测、子网计算与 iperf3 吞吐测试", "Ping, traceroute, DNS lookup, port check, subnet calculator and iperf3 throughput tests")
        case .system: L("Apple Silicon 硬件、macOS 与网络接口详情", "Apple Silicon hardware, macOS and network interface details")
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.67percent"
        case .lan: "point.3.connected.trianglepath.dotted"
        case .ports: "list.bullet.rectangle.portrait"
        case .wifi: "wifi"
        case .bluetooth: "dot.radiowaves.left.and.right"
        case .tools: "wrench.and.screwdriver"
        case .system: "cpu"
        }
    }

}
