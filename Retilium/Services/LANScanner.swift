import Foundation

struct LANScanProgress: Sendable {
    var fraction: Double
    var totalHosts: Int
    var message: String
}

struct LANScanResult: Sendable {
    let devices: [DiscoveredDevice]
    let duration: TimeInterval
    let totalHosts: Int
    let arpDeviceCount: Int
    let bonjourRecordCount: Int
    let scannedAt: Date
    let interface: LANInterface
}

/// Orchestrates the discovery channels used by a LAN scan:
/// 1. ARP priming + kernel neighbour table (finds silent L2 neighbours),
/// 2. ICMP echo sweep (latency and reachability),
/// 3. TCP connect probes on common ports (open services + hosts that block ICMP),
/// 4. Bonjour / mDNS (friendly names and services for devices that expose neither ICMP nor probed TCP ports),
/// 5. Reverse DNS (PTR hostnames from the router's DHCP registrations for devices without a Bonjour name).
enum LANScanner {
    static func scan(
        interface: LANInterface,
        profile: ScanProfile,
        localIPs: Set<String>,
        localHosts: [LocalHostInfo] = [],
        cancellation: ScanCancellation,
        onProgress: @escaping @Sendable (LANScanProgress) async -> Void
    ) async -> LANScanResult {
        let start = Date()
        let network = interface.network
        guard let range = IPv4.hostRange(ip: network.address, prefix: network.prefixLength) else {
            return LANScanResult(devices: [], duration: 0, totalHosts: 0, arpDeviceCount: 0, bonjourRecordCount: 0, scannedAt: start, interface: interface)
        }

        // This Mac's own addresses inside the scanned subnet are always probed so they can be
        // shown (or hidden) instantly by the "Include This Mac" option without rescanning.
        let scopedLocalHosts = localHosts.filter { host in
            guard let value = IPv4.parse(host.ip) else { return false }
            return IPv4.contains(ip: value, network: network.networkAddress, prefix: network.prefixLength)
        }
        let includedLocalIPs = Set(scopedLocalHosts.map(\.ip))
        let allHosts = Array(range)
        let probeHosts = allHosts.filter { host in
            let ip = IPv4.string(host)
            return !localIPs.contains(ip) || includedLocalIPs.contains(ip)
        }
        let totalHosts = probeHosts.count
        let tracker = LANProgressTracker(totalHosts: totalHosts, emit: onProgress)
        await tracker.begin()

        // Kick off ARP priming first so the kernel resolves link-layer addresses while we probe.
        ARPService.prime(hosts: probeHosts, interfaceIndex: interface.index)

        let bonjour = BonjourDiscovery()
        let bonjourTask = Task { await bonjour.run(duration: profile.bonjourDuration) }
        async let pingValues = ICMPPinger.sweep(hosts: probeHosts, timeout: profile.pingTimeout)

        let targets = makeTargets(hosts: probeHosts, ports: profile.discoveryPorts)
        let tcpTask = Task {
            let found = await PortScanner.scan(
                targets: targets,
                timeout: profile.connectTimeout,
                concurrency: profile.concurrency,
                cancellation: cancellation,
                progress: { done, total in
                    Task { await tracker.updateTCP(done: done, total: total) }
                }
            )
            await tracker.finishTCP()
            return found
        }

        let ping = await pingValues
        await tracker.finishPing()
        let tcpResults = await tcpTask.value
        let bonjourRecords = await bonjourTask.value
        await tracker.finishBonjour()

        if cancellation.isCancelled {
            return LANScanResult(
                devices: [], duration: Date().timeIntervalSince(start), totalHosts: totalHosts,
                arpDeviceCount: 0, bonjourRecordCount: 0, scannedAt: Date(), interface: interface
            )
        }

        await tracker.beginMerging()
        let arpEntries = await ARPService.allEntries()
        let discovered = merge(
            interface: interface,
            localIPs: localIPs,
            ping: ping,
            tcpResults: tcpResults,
            arpEntries: arpEntries,
            bonjourRecords: bonjourRecords,
            localHosts: scopedLocalHosts
        )
        // Resolve PTR hostnames only for hosts still lacking a name after Bonjour,
        // bounded by a short deadline so an unresponsive DNS server cannot delay the scan.
        let unresolvedHosts = discovered.filter { $0.hostname == nil }.map(\.ip)
        var reverseDNS: [String: String] = [:]
        if !unresolvedHosts.isEmpty {
            await tracker.beginReverseDNS()
            reverseDNS = await ReverseDNS.lookup(hosts: unresolvedHosts, timeout: profile.reverseDNSTimeout)
        }
        let devices = reverseDNS.isEmpty ? discovered : merge(
            interface: interface,
            localIPs: localIPs,
            ping: ping,
            tcpResults: tcpResults,
            arpEntries: arpEntries,
            bonjourRecords: bonjourRecords,
            localHosts: scopedLocalHosts,
            reverseDNS: reverseDNS
        )
        await tracker.finish()

        let scopedARP = scopedARPMACs(arpEntries, interface: interface, localIPs: localIPs)
        let scopedBonjour = bonjourRecords.filter { record in
            guard let ip = record.ip, let value = IPv4.parse(ip) else { return false }
            guard IPv4.contains(ip: value, network: network.networkAddress, prefix: network.prefixLength) else { return false }
            return !localIPs.contains(ip) || includedLocalIPs.contains(ip)
        }
        return LANScanResult(
            devices: devices,
            duration: Date().timeIntervalSince(start),
            totalHosts: totalHosts,
            arpDeviceCount: scopedARP.count,
            bonjourRecordCount: scopedBonjour.count,
            scannedAt: Date(),
            interface: interface
        )
    }

    static func makeTargets(hosts: [UInt32], ports: [Int]) -> [PortTarget] {
        var targets: [PortTarget] = []
        targets.reserveCapacity(hosts.count * ports.count)
        for host in hosts {
            let ip = IPv4.string(host)
            for port in ports {
                targets.append(PortTarget(ip: ip, ipValue: host, port: port))
            }
        }
        return targets
    }

    // MARK: Merging

    static func merge(
        interface: LANInterface,
        localIPs: Set<String>,
        ping: [UInt32: Double],
        tcpResults: [OpenPortResult],
        arpEntries: [ARPEntry],
        bonjourRecords: [BonjourRecord],
        localHosts: [LocalHostInfo] = [],
        reverseDNS: [String: String] = [:]
    ) -> [DiscoveredDevice] {
        let network = interface.network
        let now = Date()
        let localHostIPs = Set(localHosts.map(\.ip))
        // Local addresses of this Mac are excluded unless explicitly supplied as localHosts.
        func isExcluded(_ ip: String) -> Bool {
            localIPs.contains(ip) && !localHostIPs.contains(ip)
        }
        var devices: [String: DiscoveredDevice] = [:]

        func ensure(_ ip: String) -> DiscoveredDevice {
            if let existing = devices[ip] { return existing }
            let value = IPv4.parse(ip) ?? 0
            let isLocal = localHostIPs.contains(ip)
            let inferredGateway = !isLocal && interface.isPrimary && interface.gateway == nil && value == network.networkAddress + 1
            let created = DiscoveredDevice(
                ip: ip, macAddress: nil, vendor: nil, hostname: nil, bonjourName: nil,
                openPorts: [], bonjourServices: [], latencyMS: nil, discoveryMethods: [],
                lastSeen: now, isGateway: !isLocal && (interface.gateway == ip || inferredGateway)
            )
            devices[ip] = created
            return created
        }

        func mutate(_ ip: String, _ body: (inout DiscoveredDevice) -> Void) {
            var device = ensure(ip)
            body(&device)
            devices[ip] = device
        }

        // 0. Local host addresses on this subnet, seeded with their interface identity so they
        // appear even if local probes are filtered by firewall rules.
        for host in localHosts {
            guard localHostIPs.contains(host.ip), let value = IPv4.parse(host.ip),
                  IPv4.contains(ip: value, network: network.networkAddress, prefix: network.prefixLength) else { continue }
            mutate(host.ip) { device in
                device.isLocal = true
                device.localInterfaceName = host.interfaceName
                device.localInterfaceDisplayName = host.interfaceDisplayName
                if let hostname = host.hostname, !hostname.isEmpty, device.hostname == nil {
                    device.hostname = hostname
                }
                if device.macAddress == nil, let mac = host.macAddress, let normalized = ARPService.normalizeMAC(mac) {
                    device.macAddress = normalized
                    device.vendor = OUIStore.vendor(forMAC: normalized)
                }
            }
        }

        // 1. ICMP echo replies.
        for (hostValue, rtt) in ping {
            let ip = IPv4.string(hostValue)
            guard !isExcluded(ip), IPv4.contains(ip: hostValue, network: network.networkAddress, prefix: network.prefixLength) else { continue }
            mutate(ip) { device in
                device.discoveryMethods.insert(.icmp)
                device.icmpLatencyMS = rtt
                device.latencyMS = rtt
            }
        }

        // 2. TCP probes.
        var portsByIP: [String: [Int: OpenPort]] = [:]
        for result in tcpResults {
            let port = OpenPort(port: result.port, service: result.service, latencyMS: result.latencyMS)
            if (portsByIP[result.ip]?[result.port]?.latencyMS ?? .infinity) >= result.latencyMS {
                portsByIP[result.ip, default: [:]][result.port] = port
            }
        }
        for (ip, portMap) in portsByIP {
            guard !isExcluded(ip), let value = IPv4.parse(ip),
                  IPv4.contains(ip: value, network: network.networkAddress, prefix: network.prefixLength) else { continue }
            let sorted = portMap.values.sorted { $0.port < $1.port }
            let fastest = sorted.compactMap(\.latencyMS).min()
            mutate(ip) { device in
                device.openPorts = sorted
                device.discoveryMethods.insert(.tcp)
                device.tcpLatencyMS = fastest
                if device.latencyMS == nil { device.latencyMS = fastest }
            }
        }

        // 3. ARP neighbours (only those learned on the selected interface).
        for entry in arpEntries {
            if let entryInterface = entry.interfaceName, entryInterface != interface.name { continue }
            guard let value = IPv4.parse(entry.ip), !isExcluded(entry.ip),
                  IPv4.contains(ip: value, network: network.networkAddress, prefix: network.prefixLength) else { continue }
            mutate(entry.ip) { device in
                device.discoveryMethods.insert(.arp)
                if device.macAddress == nil {
                    device.macAddress = entry.mac
                    device.vendor = OUIStore.vendor(forMAC: entry.mac)
                }
            }
        }

        // 4. Bonjour services.
        var servicesByIP: [String: [BonjourService]] = [:]
        for record in bonjourRecords {
            guard let ip = record.ip, let value = IPv4.parse(ip), !isExcluded(ip),
                  IPv4.contains(ip: value, network: network.networkAddress, prefix: network.prefixLength) else { continue }
            let service = record.asService
            var list = servicesByIP[ip] ?? []
            if !list.contains(service) { list.append(service) }
            servicesByIP[ip] = list
            mutate(ip) { device in
                device.discoveryMethods.insert(.bonjour)
                if let hostname = record.hostname, !hostname.isEmpty {
                    if device.hostname == nil { device.hostname = hostname }
                }
            }
        }
        for (ip, services) in servicesByIP {
            mutate(ip) { device in
                device.bonjourServices = services.sorted { lhs, rhs in
                    let l = bonjourPriority(lhs.type)
                    let r = bonjourPriority(rhs.type)
                    if l != r { return l < r }
                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }
                device.bonjourName = bestBonjourName(from: device.bonjourServices)
            }
        }

        // 5. Reverse DNS hostnames for discovered hosts that Bonjour could not name.
        for (ip, rawName) in reverseDNS {
            guard let existing = devices[ip], existing.hostname == nil, !isExcluded(ip),
                  let name = ReverseDNS.parseHostname(rawName, ip: ip) else { continue }
            mutate(ip) { device in
                if device.hostname == nil { device.hostname = name }
            }
        }

        // displayName cleans ".local" from Bonjour hostnames and falls back to the reverse DNS name.
        return devices.values.sorted { lhs, rhs in
            let left = IPv4.parse(lhs.ip) ?? 0
            let right = IPv4.parse(rhs.ip) ?? 0
            return left < right
        }
    }

    /// When no explicit default route was resolved, the first usable host is conventionally the gateway.
    static func inferredGatewayIP(for interface: LANInterface) -> String? {
        if let explicit = interface.gateway { return explicit }
        guard interface.isPrimary, let network = IPv4.hostRange(ip: interface.network.address, prefix: interface.network.prefixLength) else {
            return nil
        }
        return IPv4.string(network.lowerBound)
    }

    static func scopedARPMACs(_ entries: [ARPEntry], interface: LANInterface, localIPs: Set<String>) -> [String: String] {
        var result: [String: String] = [:]
        for entry in entries {
            if let name = entry.interfaceName, name != interface.name { continue }
            guard let value = IPv4.parse(entry.ip), !localIPs.contains(entry.ip),
                  IPv4.contains(ip: value, network: interface.network.networkAddress, prefix: interface.network.prefixLength) else { continue }
            result[entry.ip] = entry.mac
        }
        return result
    }

    private static func bonjourPriority(_ type: String) -> Int {
        let lower = type.lowercased()
        let order = [
            "_companion-link._tcp", "_airplay._tcp", "_googlecast._tcp", "_smb._tcp", "_afpovertcp._tcp",
            "_workstation._tcp", "_raop._tcp", "_nut._tcp", "_device-info._tcp", "_ipp._tcp", "_printer._tcp",
            "_homekit._tcp", "_hap._tcp"
        ]
        return order.firstIndex(of: lower) ?? order.count
    }

    private static func bestBonjourName(from services: [BonjourService]) -> String? {
        let candidates = services.compactMap { service -> String? in
            let candidate = service.cleanedName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !candidate.isEmpty, !candidate.allSatisfy({ $0.isNumber }) else { return nil }
            return candidate
        }
        // Prefer mixed-case friendly names over all-caps technical instance names (e.g. "Homelab" vs "HOMELAB").
        return candidates.first(where: { $0 != $0.uppercased() }) ?? candidates.first
    }
}

/// Serializes progress updates from the concurrent probes into one monotonic fraction for the UI.
private actor LANProgressTracker {
    private let totalHosts: Int
    private let emit: @Sendable (LANScanProgress) async -> Void
    private var tcpFraction = 0.0
    private var pingFraction = 0.0
    private var bonjourFraction = 0.0
    private var merging = false
    private var lastFraction = 0.0
    private var finished = false

    init(totalHosts: Int, emit: @escaping @Sendable (LANScanProgress) async -> Void) {
        self.totalHosts = totalHosts
        self.emit = emit
    }

    private func overall() -> Double {
        if finished { return 1.0 }
        if merging { return 0.95 }
        return min(0.94, pingFraction * 0.18 + tcpFraction * 0.56 + bonjourFraction * 0.20)
    }

    private func publish(_ message: String) async {
        let fraction = max(lastFraction, overall())
        lastFraction = fraction
        await emit(LANScanProgress(fraction: fraction, totalHosts: totalHosts, message: message))
    }

    func begin() async {
        await publish(L("正在准备扫描 \(totalHosts) 台主机…", "Preparing to scan \(totalHosts) hosts…"))
    }

    func updateTCP(done: Int, total: Int) async {
        guard !finished, !merging else { return }
        tcpFraction = total > 0 ? Double(done) / Double(total) : 1
        await publish(L("正在探测主机与开放端口 · \(done)/\(total)", "Probing hosts and open ports · \(done)/\(total)"))
    }

    func finishTCP() async {
        tcpFraction = 1
        await publish(L("TCP 端口探测完成", "TCP port probing complete"))
    }

    func finishPing() async {
        pingFraction = 1
    }

    func finishBonjour() async {
        bonjourFraction = 1
        await publish(L("正在汇总 Bonjour 服务…", "Collecting Bonjour services…"))
    }

    func beginMerging() async {
        merging = true
        await publish(L("正在解析 ARP 邻居并合并结果…", "Resolving ARP neighbors and merging results…"))
    }

    func beginReverseDNS() async {
        merging = true
        await publish(L("正在解析反向 DNS 主机名…", "Resolving reverse DNS hostnames…"))
    }

    func finish() async {
        finished = true
        await publish(L("扫描完成", "Scan complete"))
    }
}
