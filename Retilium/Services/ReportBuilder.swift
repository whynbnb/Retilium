import Foundation

struct ReportInput: Sendable {
    var system: SystemSnapshot?
    var lanInterfaceTitle: String?
    var lanSubnet: String?
    var lanDevices: [DiscoveredDevice]
    var lanScannedAt: Date?
    var lanDuration: TimeInterval?
    var localPorts: [LocalPortEntry]
    var portsPrivileged: Bool
    var portsScannedAt: Date?
    var wifiCurrent: WiFiCurrent?
    var wifiNetworks: [WiFiNetwork]
    var wifiScannedAt: Date?
    var bleDevices: [BLEDevice]
    var generatedAt: Date = Date()
}

/// Builds a self-contained HTML report (no external assets) that renders beautifully in Quick Look
/// and any browser. `write` saves it to a temporary file so `quickLookPreview` can present it.
enum ReportBuilder {
    static func write(_ input: ReportInput) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("RetiliumReports", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let url = directory.appendingPathComponent("Retilium-Report-\(formatter.string(from: input.generatedAt)).html")
        try buildHTML(input).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func signalLabel(_ rssi: Int) -> String {
        "\(rssi) dBm · \(SignalQuality.label(forRSSI: rssi))"
    }

    static func buildHTML(_ input: ReportInput) -> String {
        let system = input.system
        let network = system?.network
        let primary = network?.primaryInterface
        let deviceCount = input.lanDevices.count
        let listeningCount = input.localPorts.count
        let portLabel = input.portsPrivileged ? "\(listeningCount)（含系统进程）" : "\(listeningCount)"

        var html = """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Retilium 网络诊断报告</title>
        <style>
        :root { --ink:#10233a; --muted:#61738a; --line:#e3eaf2; --teal:#0aa99a; --teal-soft:#e6f8f6; --blue:#2e6cf6; --card:#ffffff; --bg:#f3f7fb; }
        * { box-sizing:border-box; }
        body { margin:0; padding:36px 40px 60px; background:linear-gradient(160deg,#eef7fa 0%,#f6f8fc 45%,#eef3fb 100%); color:var(--ink); font:14px/1.6 -apple-system,BlinkMacSystemFont,"PingFang SC","Helvetica Neue",Arial,sans-serif; }
        .wrap { max-width:1080px; margin:0 auto; }
        header { display:flex; align-items:center; justify-content:space-between; gap:20px; margin-bottom:26px; }
        .brand { display:flex; align-items:center; gap:14px; }
        .logo { width:46px; height:46px; border-radius:13px; background:linear-gradient(140deg,#0b2239,#0a5f66); display:flex; align-items:center; justify-content:center; color:#7cfff0; font-size:23px; box-shadow:0 8px 20px rgba(8,60,72,.25); }
        h1 { font-size:25px; margin:0; letter-spacing:-.4px; }
        .sub { color:var(--muted); font-size:12.5px; margin-top:2px; }
        .pill { display:inline-block; padding:4px 11px; border-radius:999px; background:var(--teal-soft); color:#087f74; font-size:12px; font-weight:600; }
        .cards { display:grid; grid-template-columns:repeat(4,1fr); gap:14px; margin-bottom:26px; }
        .stat { background:var(--card); border:1px solid var(--line); border-radius:16px; padding:16px 18px; box-shadow:0 4px 14px rgba(24,52,84,.05); }
        .stat .k { color:var(--muted); font-size:12px; }
        .stat .v { font-size:21px; font-weight:700; margin-top:5px; letter-spacing:-.3px; }
        .stat .n { color:var(--muted); font-size:11.5px; margin-top:3px; }
        section { background:var(--card); border:1px solid var(--line); border-radius:18px; padding:20px 22px; margin-bottom:20px; box-shadow:0 4px 16px rgba(24,52,84,.05); break-inside:avoid; }
        h2 { font-size:16px; margin:0 0 14px; display:flex; align-items:center; gap:8px; }
        h2 .dot { width:8px; height:8px; border-radius:50%; background:var(--teal); display:inline-block; }
        h3 { font-size:13px; color:var(--muted); margin:18px 0 8px; font-weight:600; }
        table { width:100%; border-collapse:collapse; font-size:12.5px; }
        th { text-align:left; color:var(--muted); font-weight:600; padding:8px 10px; border-bottom:1px solid var(--line); white-space:nowrap; font-size:11.5px; }
        td { padding:9px 10px; border-bottom:1px solid #edf2f7; vertical-align:top; }
        tr:last-child td { border-bottom:none; }
        .mono { font-family:"SF Mono",ui-monospace,Menlo,Consolas,monospace; font-size:11.5px; }
        .tag { display:inline-block; padding:2px 7px; border-radius:6px; background:#eef3f9; color:#36526f; font-size:11px; margin:1px 3px 1px 0; white-space:nowrap; }
        .tag.teal { background:var(--teal-soft); color:#087f74; }
        .tag.amber { background:#fff4e2; color:#a36100; }
        .grid2 { display:grid; grid-template-columns:1fr 1fr; gap:22px; }
        dl { display:grid; grid-template-columns:112px 1fr; gap:7px 12px; margin:0; font-size:12.5px; }
        dt { color:var(--muted); }
        dd { margin:0; word-break:break-all; }
        .empty { color:var(--muted); font-size:12.5px; padding:12px 0 4px; }
        footer { color:var(--muted); font-size:11.5px; text-align:center; margin-top:28px; }
        @media print { body { background:#fff; padding:18px; } section,.stat { box-shadow:none; } }
        @media (max-width:760px) { .cards { grid-template-columns:repeat(2,1fr); } .grid2 { grid-template-columns:1fr; } }
        </style>
        </head>
        <body><div class="wrap">
        <header>
          <div class="brand"><div class="logo">◎</div><div><h1>Retilium 网络诊断报告</h1><div class="sub">\(escape(system?.software.computerName ?? network?.hostName ?? "本机")) · 生成于 \(escape(TimestampFormatter.dateTime(input.generatedAt)))</div></div></div>
          <div class="pill">Retilium \(escape(system?.software.appVersion ?? "1.0.0"))</div>
        </header>
        """

        let wifiValue: String = {
            guard let wifi = input.wifiCurrent, wifi.isPowerOn, wifi.isAssociated else { return "未连接 / 已关闭" }
            return wifi.ssid ?? "Wi-Fi 已连接"
        }()
        let wifiNote: String = {
            guard let wifi = input.wifiCurrent, wifi.isPowerOn, wifi.isAssociated else { return "当前没有无线连接" }
            return signalLabel(wifi.rssi) + (wifi.channelNumber.map { " · 信道 \($0)" } ?? "")
        }()
        html += """
        <div class="cards">
          <div class="stat"><div class="k">本机地址</div><div class="v mono">\(escape(primary?.primaryIPv4?.addressString ?? "—"))</div><div class="n">\(escape(primary.map { "\($0.kindLabel) · \($0.name)" } ?? "未检测到网络接口"))</div></div>
          <div class="stat"><div class="k">局域网设备</div><div class="v">\(deviceCount) 台</div><div class="n">\(escape(input.lanSubnet.map { "子网 \($0)" } ?? "尚未扫描"))</div></div>
          <div class="stat"><div class="k">本机监听端口</div><div class="v">\(portLabel)</div><div class="n">TCP 监听与 UDP 绑定</div></div>
          <div class="stat"><div class="k">Wi-Fi 信号</div><div class="v" style="font-size:16px">\(escape(wifiValue))</div><div class="n">\(escape(wifiNote))</div></div>
        </div>
        """

        // Network overview
        html += "<section><h2><span class=\"dot\"></span>网络概览</h2>"
        if let network {
            html += "<div class=\"grid2\"><div><h3>连接信息</h3><dl>"
            html += "<dt>主机名</dt><dd class=\"mono\">\(escape(network.hostName))</dd>"
            html += "<dt>默认网关</dt><dd class=\"mono\">\(escape(network.defaultGateway ?? "—"))</dd>"
            html += "<dt>DNS 服务器</dt><dd class=\"mono\">\(network.dnsServers.isEmpty ? "—" : escape(network.dnsServers.joined(separator: ", ")))</dd>"
            html += "<dt>搜索域</dt><dd>\(network.searchDomains.isEmpty ? "—" : escape(network.searchDomains.joined(separator: ", ")))</dd>"
            html += "<dt>主要接口</dt><dd>\(escape(primary.map { "\($0.kindLabel) (\($0.name))" } ?? "—"))</dd>"
            html += "</dl></div><div><h3>网络接口</h3><table><thead><tr><th>接口</th><th>类型</th><th>IPv4</th><th>MAC</th></tr></thead><tbody>"
            for iface in network.interfaces where iface.isUp {
                let ipv4 = iface.ipv4.map(\.cidr).joined(separator: "<br>")
                html += "<tr><td class=\"mono\">\(escape(iface.name))</td><td>\(escape(iface.kindLabel))</td><td class=\"mono\">\(escape(ipv4.isEmpty ? "—" : ipv4))</td><td class=\"mono\">\(escape(iface.macAddress ?? "—"))</td></tr>"
            }
            html += "</tbody></table></div></div>"
        } else {
            html += "<div class=\"empty\">系统信息尚未加载。</div>"
        }
        html += "</section>"

        // LAN devices
        html += "<section><h2><span class=\"dot\"></span>局域网设备"
        if let scannedAt = input.lanScannedAt {
            html += " <span class=\"pill\" style=\"margin-left:6px;font-weight:500\">\(escape(TimestampFormatter.dateTime(scannedAt)))" + (input.lanDuration.map { " · 耗时 \(String(format: "%.1f", $0)) 秒" } ?? "") + "</span>"
        }
        html += "</h2>"
        if input.lanDevices.isEmpty {
            html += "<div class=\"empty\">尚未执行局域网扫描，或本次扫描未发现设备。</div>"
        } else {
            html += "<table><thead><tr><th>设备</th><th>IP 地址</th><th>MAC / 厂商</th><th>类型</th><th>延迟</th><th>开放端口</th><th>发现方式</th></tr></thead><tbody>"
            for device in input.lanDevices {
                let ports = device.sortedPorts.map { "<span class=\"tag teal\">\($0.port) \(escape($0.displayService))</span>" }.joined()
                let methods = device.discoveryMethods.map { "<span class=\"tag\">\($0.rawValue)</span>" }.joined()
                let mac = device.macAddress.map { "<span class=\"mono\">\(escape($0))</span>" } ?? "—"
                let vendor = device.vendor.map { "<br><span style=\"color:#61738a;font-size:11.5px\">\(escape($0))</span>" } ?? ""
                let latency = device.latencyMS.map { String(format: "%.1f ms", $0) } ?? "—"
                html += "<tr><td><strong>\(escape(device.displayName))</strong>" + (device.isGateway ? " <span class=\"tag amber\">网关</span>" : "") + (device.hostname.map { "<br><span class=\"mono\" style=\"color:#61738a\">\(escape($0))</span>" } ?? "") + "</td><td class=\"mono\">\(escape(device.ip))</td><td>\(mac)\(vendor)</td><td>\(escape(device.kind.label))</td><td>\(latency)</td><td>\(ports.isEmpty ? "—" : ports)</td><td>\(methods)</td></tr>"
            }
            html += "</tbody></table>"
        }
        html += "</section>"

        // Local ports
        html += "<section><h2><span class=\"dot\"></span>本机端口占用 <span class=\"pill\" style=\"margin-left:6px;font-weight:500\">\(escape(input.portsPrivileged ? "管理员模式" : "当前用户可见"))</span></h2>"
        if input.localPorts.isEmpty {
            html += "<div class=\"empty\">尚未扫描本机端口。</div>"
        } else {
            html += "<table><thead><tr><th>端口</th><th>协议</th><th>进程</th><th>PID</th><th>用户</th><th>绑定地址</th><th>服务</th></tr></thead><tbody>"
            for entry in input.localPorts {
                html += "<tr><td class=\"mono\"><strong>\(entry.port)</strong></td><td><span class=\"tag \(entry.transport == .tcp ? "teal" : "amber")\">\(entry.transport.rawValue)</span></td><td>\(escape(entry.processName))</td><td class=\"mono\">\(entry.pid)</td><td>\(escape(entry.user))</td><td class=\"mono\">\(escape(entry.addresses.joined(separator: ", ")))</td><td>\(escape(entry.service.isEmpty ? "—" : entry.service))</td></tr>"
            }
            html += "</tbody></table>"
        }
        html += "</section>"

        // Wireless
        html += "<section><h2><span class=\"dot\"></span>无线信号</h2><div class=\"grid2\"><div><h3>当前 Wi-Fi</h3>"
        if let wifi = input.wifiCurrent, wifi.isPowerOn {
            html += "<dl>"
            html += "<dt>网络名称</dt><dd>\(escape(wifi.ssid ?? "需位置权限"))</dd>"
            html += "<dt>信号强度</dt><dd>\(wifi.isAssociated ? escape(signalLabel(wifi.rssi)) : "未连接")</dd>"
            html += "<dt>信道 / 频段</dt><dd>\(escape([wifi.channelNumber.map { "信道 \($0)" }, wifi.band, wifi.channelWidth].compactMap { $0 }.joined(separator: " · ").ifEmpty("—")))</dd>"
            html += "<dt>协议模式</dt><dd>\(escape(wifi.phyMode ?? "—"))</dd>"
            html += "<dt>协商速率</dt><dd>\(wifi.transmitRate > 0 ? String(format: "%.0f Mbps", wifi.transmitRate) : "—")</dd>"
            html += "<dt>安全性</dt><dd>\(escape(wifi.security))</dd>"
            html += "<dt>BSSID</dt><dd class=\"mono\">\(escape(wifi.bssid ?? "—"))</dd>"
            html += "</dl>"
        } else {
            html += "<div class=\"empty\">Wi-Fi 已关闭或未检测到无线网卡。</div>"
        }
        html += "</div><div><h3>附近 Wi-Fi（\(input.wifiNetworks.count)）</h3>"
        if input.wifiNetworks.isEmpty {
            html += "<div class=\"empty\">尚未扫描附近网络。</div>"
        } else {
            html += "<table><thead><tr><th>SSID</th><th>信号</th><th>信道</th><th>安全</th></tr></thead><tbody>"
            for net in input.wifiNetworks.prefix(20) {
                html += "<tr><td>\(escape(net.ssid))" + (net.isConnected ? " <span class=\"tag teal\">已连接</span>" : "") + "</td><td>\(net.rssi) dBm</td><td>\(escape(net.channelLabel))</td><td>\(escape(net.security))</td></tr>"
            }
            html += "</tbody></table>"
        }
        html += "</div></div><h3>低功耗蓝牙设备（\(input.bleDevices.count)）</h3>"
        if input.bleDevices.isEmpty {
            html += "<div class=\"empty\">尚未扫描附近 BLE 设备。</div>"
        } else {
            html += "<table><thead><tr><th>名称</th><th>厂商</th><th>信号强度</th><th>可连接</th><th>广播次数</th></tr></thead><tbody>"
            for device in input.bleDevices.prefix(20) {
                html += "<tr><td>\(escape(device.displayName))</td><td>\(escape(device.companyLabel))</td><td>\(escape(signalLabel(device.rssi)))</td><td>\(device.isConnectable ? "是" : "否")</td><td>\(device.advertisementCount)</td></tr>"
            }
            html += "</tbody></table>"
        }
        html += "</section>"

        // System hardware/software
        html += "<section><h2><span class=\"dot\"></span>硬件与软件</h2>"
        if let system {
            let hw = system.hardware
            let sw = system.software
            html += "<div class=\"grid2\"><div><h3>硬件</h3><dl>"
            html += "<dt>机型</dt><dd>\(escape(hw.modelName)) · <span class=\"mono\">\(escape(hw.modelIdentifier))</span></dd>"
            html += "<dt>芯片</dt><dd>\(escape(hw.chip)) · \(escape(hw.architecture))</dd>"
            html += "<dt>CPU 核心</dt><dd>\(hw.totalCores) 核（性能 \(hw.performanceCores) + 能效 \(hw.efficiencyCores)）</dd>"
            if let gpu = hw.gpuCores { html += "<dt>GPU 核心</dt><dd>\(gpu) 核</dd>" }
            html += "<dt>内存</dt><dd>\(escape(ByteFormatter.memory(hw.memoryBytes)))</dd>"
            html += "<dt>存储</dt><dd>\(escape(ByteFormatter.storage(hw.storageUsedBytes))) 已用 / \(escape(ByteFormatter.storage(hw.storageTotalBytes)))</dd>"
            html += "<dt>显示器</dt><dd>\(hw.displays.isEmpty ? "—" : escape(hw.displays.map { "\($0.name) \($0.resolution)" }.joined(separator: "；")))</dd>"
            html += "</dl></div><div><h3>软件</h3><dl>"
            html += "<dt>操作系统</dt><dd>\(escape(sw.osName)) \(escape(sw.osVersion)) (\(escape(sw.osBuild)))</dd>"
            html += "<dt>内核</dt><dd class=\"mono\">\(escape(sw.kernelVersion))</dd>"
            html += "<dt>运行时间</dt><dd>\(escape(DurationFormatter.uptime(sw.uptime)))</dd>"
            html += "<dt>计算机名</dt><dd>\(escape(sw.computerName))</dd>"
            html += "<dt>用户名</dt><dd>\(escape(sw.userName))</dd>"
            html += "<dt>Shell</dt><dd class=\"mono\">\(escape(sw.shell))</dd>"
            html += "<dt>区域 / 时区</dt><dd>\(escape(sw.localeIdentifier)) · \(escape(sw.timeZoneIdentifier))</dd>"
            html += "<dt>Retilium</dt><dd>\(escape(sw.appVersion))</dd>"
            html += "</dl></div></div>"
        } else {
            html += "<div class=\"empty\">系统信息尚未加载。</div>"
        }
        html += "</section>"
        html += "<footer>由 Retilium 在本机生成 · 所有扫描均在本机完成，报告不会上传到任何服务器</footer>"
        html += "</div></body></html>"
        return html
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
