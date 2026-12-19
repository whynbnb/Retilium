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
        let portLabel = input.portsPrivileged
            ? L("\(listeningCount)（含系统进程）", "\(listeningCount) (incl. system processes)")
            : "\(listeningCount)"
        let reportTitle = L("Retilium 网络诊断报告", "Retilium Network Diagnostics Report")

        var html = """
        <!DOCTYPE html>
        <html lang="\(L10n.isChinese ? "zh-CN" : "en")">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(reportTitle)</title>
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
          <div class="brand"><div class="logo">◎</div><div><h1>\(reportTitle)</h1><div class="sub">\(escape(system?.software.computerName ?? network?.hostName ?? L("本机", "This Mac"))) · \(L("生成于 \(escape(TimestampFormatter.dateTime(input.generatedAt)))", "Generated \(escape(TimestampFormatter.dateTime(input.generatedAt)))"))</div></div></div>
          <div class="pill">Retilium \(escape(system?.software.appVersion ?? "1.0.0"))</div>
        </header>
        """

        let wifiValue: String = {
            guard let wifi = input.wifiCurrent, wifi.isPowerOn, wifi.isAssociated else {
                return L("未连接 / 已关闭", "Disconnected / Off")
            }
            return wifi.ssid ?? L("Wi-Fi 已连接", "Wi-Fi Connected")
        }()
        let wifiNote: String = {
            guard let wifi = input.wifiCurrent, wifi.isPowerOn, wifi.isAssociated else {
                return L("当前没有无线连接", "No wireless connection")
            }
            return signalLabel(wifi.rssi) + (wifi.channelNumber.map { L(" · 信道 \($0)", " · Ch \($0)") } ?? "")
        }()
        html += """
        <div class="cards">
          <div class="stat"><div class="k">\(L("本机地址", "Local Address"))</div><div class="v mono">\(escape(primary?.primaryIPv4?.addressString ?? "—"))</div><div class="n">\(escape(primary.map { "\($0.kindLabel) · \($0.name)" } ?? L("未检测到网络接口", "No network interface detected")))</div></div>
          <div class="stat"><div class="k">\(L("局域网设备", "LAN Devices"))</div><div class="v">\(L("\(deviceCount) 台", "\(deviceCount)"))</div><div class="n">\(escape(input.lanSubnet.map { L("子网 \($0)", "Subnet \($0)") } ?? L("尚未扫描", "Not scanned")))</div></div>
          <div class="stat"><div class="k">\(L("本机监听端口", "Local Listening Ports"))</div><div class="v">\(portLabel)</div><div class="n">\(L("TCP 监听与 UDP 绑定", "TCP listeners and UDP binds"))</div></div>
          <div class="stat"><div class="k">\(L("Wi-Fi 信号", "Wi-Fi Signal"))</div><div class="v" style="font-size:16px">\(escape(wifiValue))</div><div class="n">\(escape(wifiNote))</div></div>
        </div>
        """

        // Network overview
        html += "<section><h2><span class=\"dot\"></span>\(L("网络概览", "Network Overview"))</h2>"
        if let network {
            html += "<div class=\"grid2\"><div><h3>\(L("连接信息", "Connection"))</h3><dl>"
            html += "<dt>\(L("主机名", "Host Name"))</dt><dd class=\"mono\">\(escape(network.hostName))</dd>"
            html += "<dt>\(L("默认网关", "Default Gateway"))</dt><dd class=\"mono\">\(escape(network.defaultGateway ?? "—"))</dd>"
            html += "<dt>\(L("DNS 服务器", "DNS Servers"))</dt><dd class=\"mono\">\(network.dnsServers.isEmpty ? "—" : escape(network.dnsServers.joined(separator: ", ")))</dd>"
            html += "<dt>\(L("搜索域", "Search Domains"))</dt><dd>\(network.searchDomains.isEmpty ? "—" : escape(network.searchDomains.joined(separator: ", ")))</dd>"
            html += "<dt>\(L("主要接口", "Primary Interface"))</dt><dd>\(escape(primary.map { "\($0.kindLabel) (\($0.name))" } ?? "—"))</dd>"
            html += "</dl></div><div><h3>\(L("网络接口", "Interfaces"))</h3><table><thead><tr><th>\(L("接口", "Interface"))</th><th>\(L("类型", "Type"))</th><th>IPv4</th><th>MAC</th></tr></thead><tbody>"
            for iface in network.interfaces where iface.isUp {
                let ipv4 = iface.ipv4.map(\.cidr).joined(separator: "<br>")
                html += "<tr><td class=\"mono\">\(escape(iface.name))</td><td>\(escape(iface.kindLabel))</td><td class=\"mono\">\(escape(ipv4.isEmpty ? "—" : ipv4))</td><td class=\"mono\">\(escape(iface.macAddress ?? "—"))</td></tr>"
            }
            html += "</tbody></table></div></div>"
        } else {
            html += "<div class=\"empty\">\(L("系统信息尚未加载。", "System information has not been loaded yet."))</div>"
        }
        html += "</section>"

        // LAN devices
        html += "<section><h2><span class=\"dot\"></span>\(L("局域网设备", "LAN Devices"))"
        if let scannedAt = input.lanScannedAt {
            let durationText = input.lanDuration.map {
                L(" · 耗时 \(String(format: "%.1f", $0)) 秒", " · took \(String(format: "%.1f", $0)) s")
            } ?? ""
            html += " <span class=\"pill\" style=\"margin-left:6px;font-weight:500\">\(escape(TimestampFormatter.dateTime(scannedAt)))\(durationText)</span>"
        }
        html += "</h2>"
        if input.lanDevices.isEmpty {
            html += "<div class=\"empty\">\(L("尚未执行局域网扫描，或本次扫描未发现设备。", "No LAN scan has been run, or no devices were found."))</div>"
        } else {
            html += "<table><thead><tr><th>\(L("设备", "Device"))</th><th>\(L("IP 地址", "IP Address"))</th><th>\(L("MAC / 厂商", "MAC / Vendor"))</th><th>\(L("类型", "Type"))</th><th>\(L("延迟", "Latency"))</th><th>\(L("开放端口", "Open Ports"))</th><th>\(L("发现方式", "Discovered Via"))</th></tr></thead><tbody>"
            for device in input.lanDevices {
                let ports = device.sortedPorts.map { "<span class=\"tag teal\">\($0.port) \(escape($0.displayService))</span>" }.joined()
                let methods = device.discoveryMethods.map { "<span class=\"tag\">\($0.rawValue)</span>" }.joined()
                let mac = device.macAddress.map { "<span class=\"mono\">\(escape($0))</span>" } ?? "—"
                let vendor = device.vendor.map { "<br><span style=\"color:#61738a;font-size:11.5px\">\(escape($0))</span>" } ?? ""
                let latency = device.latencyMS.map { String(format: "%.1f ms", $0) } ?? "—"
                var metaLines: [String] = []
                if let identification = device.identification { metaLines.append(escape(identification)) }
                if let dnsName = device.dnsName { metaLines.append("DNS: \(escape(dnsName))") }
                if let mdnsName = device.mdnsName, mdnsName != device.hostname { metaLines.append("mDNS: \(escape(mdnsName))") }
                if let smbName = device.smbName {
                    let domain = device.smbDomain.map { " / \(escape($0))" } ?? ""
                    metaLines.append("SMB: \(escape(smbName))\(domain)")
                }
                if let firstV6 = device.ipv6Global.first {
                    let more = device.ipv6Global.count > 1 ? " (+\(device.ipv6Global.count - 1))" : ""
                    metaLines.append("IPv6: \(escape(firstV6))\(more)")
                } else if let firstV6 = device.ipv6LinkLocal.first {
                    let more = device.ipv6LinkLocal.count > 1 ? " (+\(device.ipv6LinkLocal.count - 1))" : ""
                    metaLines.append("IPv6: \(escape(firstV6))\(more)")
                }
                let meta = metaLines.map { "<br><span style=\"color:#61738a;font-size:11.5px\">\($0)</span>" }.joined()
                html += "<tr><td><strong>\(escape(device.displayName))</strong>" + (device.isLocal ? " <span class=\"tag teal\">\(L("本机", "This Mac"))</span>" : "") + (device.isGateway ? " <span class=\"tag amber\">\(L("网关", "Gateway"))</span>" : "") + (device.hostname.map { "<br><span class=\"mono\" style=\"color:#61738a\">\(escape($0))</span>" } ?? "") + meta + "</td><td class=\"mono\">\(escape(device.ip))</td><td>\(mac)\(vendor)</td><td>\(escape(device.kind.label))</td><td>\(latency)</td><td>\(ports.isEmpty ? "—" : ports)</td><td>\(methods)</td></tr>"
            }
            html += "</tbody></table>"
        }
        html += "</section>"

        // Local ports
        let portScope = input.portsPrivileged ? L("管理员模式", "Administrator Mode") : L("当前用户可见", "Visible to Current User")
        html += "<section><h2><span class=\"dot\"></span>\(L("本机端口占用", "Local Port Ownership")) <span class=\"pill\" style=\"margin-left:6px;font-weight:500\">\(escape(portScope))</span></h2>"
        if input.localPorts.isEmpty {
            html += "<div class=\"empty\">\(L("尚未扫描本机端口。", "Local ports have not been scanned yet."))</div>"
        } else {
            html += "<table><thead><tr><th>\(L("端口", "Port"))</th><th>\(L("协议", "Proto"))</th><th>\(L("进程", "Process"))</th><th>PID</th><th>\(L("用户", "User"))</th><th>\(L("绑定地址", "Bind Address"))</th><th>\(L("服务", "Service"))</th></tr></thead><tbody>"
            for entry in input.localPorts {
                html += "<tr><td class=\"mono\"><strong>\(entry.port)</strong></td><td><span class=\"tag \(entry.transport == .tcp ? "teal" : "amber")\">\(entry.transport.rawValue)</span></td><td>\(escape(entry.processName))</td><td class=\"mono\">\(entry.pid)</td><td>\(escape(entry.user))</td><td class=\"mono\">\(escape(entry.addresses.joined(separator: ", ")))</td><td>\(escape(entry.service.isEmpty ? "—" : entry.service))</td></tr>"
            }
            html += "</tbody></table>"
        }
        html += "</section>"

        // Wireless
        html += "<section><h2><span class=\"dot\"></span>\(L("无线信号", "Wireless Signals"))</h2><div class=\"grid2\"><div><h3>\(L("当前 Wi-Fi", "Current Wi-Fi"))</h3>"
        if let wifi = input.wifiCurrent, wifi.isPowerOn {
            html += "<dl>"
            html += "<dt>\(L("网络名称", "Network Name"))</dt><dd>\(escape(wifi.ssid ?? L("需位置权限", "Location access required")))</dd>"
            html += "<dt>\(L("信号强度", "Signal Strength"))</dt><dd>\(wifi.isAssociated ? escape(signalLabel(wifi.rssi)) : L("未连接", "Disconnected"))</dd>"
            let channelText = [wifi.channelNumber.map { L("信道 \($0)", "Ch \($0)") }, wifi.band, wifi.channelWidth].compactMap { $0 }.joined(separator: " · ")
            html += "<dt>\(L("信道 / 频段", "Channel / Band"))</dt><dd>\(escape(channelText.ifEmpty("—")))</dd>"
            html += "<dt>\(L("协议模式", "PHY Mode"))</dt><dd>\(escape(wifi.phyMode ?? "—"))</dd>"
            html += "<dt>\(L("协商速率", "Link Rate"))</dt><dd>\(wifi.transmitRate > 0 ? String(format: "%.0f Mbps", wifi.transmitRate) : "—")</dd>"
            html += "<dt>\(L("安全性", "Security"))</dt><dd>\(escape(wifi.security))</dd>"
            html += "<dt>BSSID</dt><dd class=\"mono\">\(escape(wifi.bssid ?? "—"))</dd>"
            html += "</dl>"
        } else {
            html += "<div class=\"empty\">\(L("Wi-Fi 已关闭或未检测到无线网卡。", "Wi-Fi is off or no wireless interface was detected."))</div>"
        }
        html += "</div><div><h3>\(L("附近 Wi-Fi（\(input.wifiNetworks.count)）", "Nearby Wi-Fi (\(input.wifiNetworks.count))"))</h3>"
        if input.wifiNetworks.isEmpty {
            html += "<div class=\"empty\">\(L("尚未扫描附近网络。", "Nearby networks have not been scanned yet."))</div>"
        } else {
            html += "<table><thead><tr><th>SSID</th><th>\(L("信号", "Signal"))</th><th>\(L("信道", "Channel"))</th><th>\(L("安全", "Security"))</th></tr></thead><tbody>"
            for net in input.wifiNetworks.prefix(20) {
                html += "<tr><td>\(escape(net.ssid))" + (net.isConnected ? " <span class=\"tag teal\">\(L("已连接", "Connected"))</span>" : "") + "</td><td>\(net.rssi) dBm</td><td>\(escape(net.channelLabel))</td><td>\(escape(net.security))</td></tr>"
            }
            html += "</tbody></table>"
        }
        html += "</div></div><h3>\(L("低功耗蓝牙设备（\(input.bleDevices.count)）", "Bluetooth LE Devices (\(input.bleDevices.count))"))</h3>"
        if input.bleDevices.isEmpty {
            html += "<div class=\"empty\">\(L("尚未扫描附近 BLE 设备。", "Nearby BLE devices have not been scanned yet."))</div>"
        } else {
            html += "<table><thead><tr><th>\(L("名称", "Name"))</th><th>\(L("厂商", "Vendor"))</th><th>\(L("信号强度", "Signal"))</th><th>\(L("可连接", "Connectable"))</th><th>\(L("广播次数", "Advertisements"))</th></tr></thead><tbody>"
            for device in input.bleDevices.prefix(20) {
                html += "<tr><td>\(escape(device.displayName))</td><td>\(escape(device.companyLabel))</td><td>\(escape(signalLabel(device.rssi)))</td><td>\(device.isConnectable ? L("是", "Yes") : L("否", "No"))</td><td>\(device.advertisementCount)</td></tr>"
            }
            html += "</tbody></table>"
        }
        html += "</section>"

        // System hardware/software
        html += "<section><h2><span class=\"dot\"></span>\(L("硬件与软件", "Hardware & Software"))</h2>"
        if let system {
            let hw = system.hardware
            let sw = system.software
            html += "<div class=\"grid2\"><div><h3>\(L("硬件", "Hardware"))</h3><dl>"
            html += "<dt>\(L("机型", "Model"))</dt><dd>\(escape(hw.modelName)) · <span class=\"mono\">\(escape(hw.modelIdentifier))</span></dd>"
            html += "<dt>\(L("芯片", "Chip"))</dt><dd>\(escape(hw.chip)) · \(escape(hw.architecture))</dd>"
            html += "<dt>\(L("CPU 核心", "CPU Cores"))</dt><dd>\(L("\(hw.totalCores) 核（性能 \(hw.performanceCores) + 能效 \(hw.efficiencyCores)）", "\(hw.totalCores) cores (\(hw.performanceCores) performance + \(hw.efficiencyCores) efficiency)"))</dd>"
            if let gpu = hw.gpuCores { html += "<dt>\(L("GPU 核心", "GPU Cores"))</dt><dd>\(L("\(gpu) 核", "\(gpu) cores"))</dd>" }
            html += "<dt>\(L("内存", "Memory"))</dt><dd>\(escape(ByteFormatter.memory(hw.memoryBytes)))</dd>"
            html += "<dt>\(L("存储", "Storage"))</dt><dd>\(L("\(escape(ByteFormatter.storage(hw.storageUsedBytes))) 已用 / \(escape(ByteFormatter.storage(hw.storageTotalBytes)))", "\(escape(ByteFormatter.storage(hw.storageUsedBytes))) used / \(escape(ByteFormatter.storage(hw.storageTotalBytes)))"))</dd>"
            html += "<dt>\(L("显示器", "Displays"))</dt><dd>\(hw.displays.isEmpty ? "—" : escape(hw.displays.map { "\($0.name) \($0.resolution)" }.joined(separator: L("；", "; "))))</dd>"
            html += "</dl></div><div><h3>\(L("软件", "Software"))</h3><dl>"
            html += "<dt>\(L("操作系统", "Operating System"))</dt><dd>\(escape(sw.osName)) \(escape(sw.osVersion)) (\(escape(sw.osBuild)))</dd>"
            html += "<dt>\(L("内核", "Kernel"))</dt><dd class=\"mono\">\(escape(sw.kernelVersion))</dd>"
            html += "<dt>\(L("运行时间", "Uptime"))</dt><dd>\(escape(DurationFormatter.uptime(sw.uptime)))</dd>"
            html += "<dt>\(L("计算机名", "Computer Name"))</dt><dd>\(escape(sw.computerName))</dd>"
            html += "<dt>\(L("用户名", "User Name"))</dt><dd>\(escape(sw.userName))</dd>"
            html += "<dt>Shell</dt><dd class=\"mono\">\(escape(sw.shell))</dd>"
            html += "<dt>\(L("区域 / 时区", "Locale / Time Zone"))</dt><dd>\(escape(sw.localeIdentifier)) · \(escape(sw.timeZoneIdentifier))</dd>"
            html += "<dt>Retilium</dt><dd>\(escape(sw.appVersion))</dd>"
            html += "</dl></div></div>"
        } else {
            html += "<div class=\"empty\">\(L("系统信息尚未加载。", "System information has not been loaded yet."))</div>"
        }
        html += "</section>"
        html += "<footer>\(L("由 Retilium 在本机生成 · 所有扫描均在本机完成，报告不会上传到任何服务器", "Generated locally by Retilium · All scans run on this Mac and the report is never uploaded"))</footer>"
        html += "</div></body></html>"
        return html
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
