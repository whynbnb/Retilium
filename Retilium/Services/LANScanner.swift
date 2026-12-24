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
/// 4. Bonjour / mDNS (friendly names, services and model identifiers),
/// 5. Enrichment: reverse DNS (PTR), NetBIOS/SMB names, ICMPv6 + NDP link-local probing, AAAA names,
///    and Apple model identification.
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
        async let pingValues = ICMPPinger.sweep(
            hosts: probeHosts,
            timeout: profile.pingTimeout,
            cancellation: cancellation
        )

        // ARP priming resolves link-layer addresses while the ICMP sweep runs. Waiting briefly for
        // that table to settle lets us restrict TCP probes to confirmed hosts, avoiding a full
        // connect timeout on every port of offline addresses; when the table stays empty
        // (unavailable / virtualized network) tcpProbeHosts falls back to probing all hosts.
        let settledARP = await ARPService.settledEntries(maxWait: min(0.25, profile.pingTimeout * 0.5))
        var arpEntries = settledARP
        let initialProbeHosts = tcpProbeHosts(
            probeHosts: probeHosts,
            includedLocalIPs: includedLocalIPs,
            ping: [:],
            arpEntries: arpEntries,
            interface: interface
        )
        let initialTargets = PortTargetMatrix(hosts: initialProbeHosts, ports: profile.discoveryPorts)
        let tcpTask = Task {
            await PortScanner.scan(
                targets: initialTargets,
                timeout: profile.connectTimeout,
                concurrency: profile.concurrency,
                cancellation: cancellation,
                progress: { done, total in
                    Task { await tracker.updateTCP(done: done, total: total) }
                }
            )
        }
        let ping = await pingValues
        await tracker.finishPing()
        if cancellation.isCancelled {
            tcpTask.cancel()
            bonjourTask.cancel()
            return cancelledResult(interface: interface, totalHosts: totalHosts, start: start)
        }

        // Pick up neighbours that answered the ICMP sweep / late ARP requests, plus any hosts
        // confirmed by ICMP, and run a small supplemental TCP pass for any host the initial
        // gate did not cover.
        arpEntries = ARPService.mergeEntries(arpEntries, ARPService.readTable())
        let desiredProbeHosts = tcpProbeHosts(
            probeHosts: probeHosts,
            includedLocalIPs: includedLocalIPs,
            ping: ping,
            arpEntries: arpEntries,
            interface: interface
        )
        let initiallyProbed = Set(initialProbeHosts)
        let lateHosts = desiredProbeHosts.filter { !initiallyProbed.contains($0) }
        let lateTCPTask: Task<[OpenPortResult], Never>? = lateHosts.isEmpty ? nil : Task {
            let lateTargets = PortTargetMatrix(hosts: lateHosts, ports: profile.discoveryPorts)
            return await PortScanner.scan(
                targets: lateTargets,
                timeout: profile.connectTimeout,
                concurrency: profile.concurrency,
                cancellation: cancellation
            )
        }
        let mainTCPResults = await tcpTask.value
        let lateTCPResults = await lateTCPTask?.value ?? []
        await tracker.finishTCP()
        let tcpResults = mainTCPResults + lateTCPResults
        if cancellation.isCancelled {
            bonjourTask.cancel()
            return cancelledResult(interface: interface, totalHosts: totalHosts, start: start)
        }

        // Merge the base host list (ping, TCP, ARP, local) while Bonjour is still collecting, so
        // PTR, NetBIOS and ICMPv6 probes overlap the remainder of the Bonjour window.
        let baseDevices = merge(
            interface: interface,
            localIPs: localIPs,
            ping: ping,
            tcpResults: tcpResults,
            arpEntries: arpEntries,
            bonjourRecords: [],
            localHosts: scopedLocalHosts
        )
        let baseIPs = baseDevices.map(\.ip)
        let baseIPSet = Set(baseIPs)
        let knownMACs = baseDevices.compactMap(\.macAddress)
        let reverseDNSTask = Task {
            await ReverseDNS.lookup(hosts: baseIPs, timeout: profile.reverseDNSTimeout)
        }
        let netbiosTask = Task {
            await NetBIOSService.scan(hosts: baseIPs, timeout: profile.netbiosTimeout)
        }
        let ipv6RepliesTask = Task {
            await IPv6Discovery.probeLinkLocal(
                interfaceIndex: interface.index,
                macs: knownMACs,
                timeout: profile.ipv6ProbeTimeout
            )
        }

        let bonjourRecords = await bonjourTask.value
        await tracker.finishBonjour()
        if cancellation.isCancelled {
            return cancelledResult(interface: interface, totalHosts: totalHosts, start: start)
        }
        await tracker.beginEnriching()

        // Devices seen only through Bonjour (rare when ARP is available) still get a short
        // supplemental lookup so no enrichment is skipped for them.
        let withBonjour = merge(
            interface: interface,
            localIPs: localIPs,
            ping: ping,
            tcpResults: tcpResults,
            arpEntries: arpEntries,
            bonjourRecords: bonjourRecords,
            localHosts: scopedLocalHosts
        )
        let bonjourOnlyIPs = withBonjour.map(\.ip).filter { !baseIPSet.contains($0) }
        var reverseDNS: [String: String]
        var netbios: [String: NetBIOSInfo]
        if bonjourOnlyIPs.isEmpty {
            reverseDNS = await reverseDNSTask.value
            netbios = await netbiosTask.value
        } else {
            async let extraDNS = ReverseDNS.lookup(hosts: bonjourOnlyIPs, timeout: min(profile.reverseDNSTimeout, 0.5))
            async let extraNetBIOS = NetBIOSService.scan(hosts: bonjourOnlyIPs, timeout: min(profile.netbiosTimeout, 0.5))
            reverseDNS = await reverseDNSTask.value
            netbios = await netbiosTask.value
            for (ip, name) in await extraDNS { reverseDNS[ip] = name }
            for (ip, info) in await extraNetBIOS { netbios[ip] = info }
        }
        let ipv6Replies = await ipv6RepliesTask.value
        let neighbors = await IPv6Discovery.readNeighborTable()
        if cancellation.isCancelled {
            return cancelledResult(interface: interface, totalHosts: totalHosts, start: start)
        }

        var nameCandidates = Set<String>()
        for device in withBonjour {
            if let hostname = device.hostname { nameCandidates.insert(hostname) }
            if let mdnsName = device.mdnsName { nameCandidates.insert(mdnsName) }
        }
        for (_, name) in reverseDNS { nameCandidates.insert(name) }
        let namedIPv6 = await IPv6Discovery.resolveNames(Array(nameCandidates), interfaceIndex: interface.index, timeout: profile.ipv6NameTimeout)

        let enriched = merge(
            interface: interface,
            localIPs: localIPs,
            ping: ping,
            tcpResults: tcpResults,
            arpEntries: arpEntries,
            bonjourRecords: bonjourRecords,
            localHosts: scopedLocalHosts,
            reverseDNS: reverseDNS,
            netbios: netbios
        )
        let ipv6Map = IPv6Discovery.attribute(
            devices: enriched,
            linkLocalReplies: ipv6Replies,
            neighbors: neighbors,
            namedAddresses: namedIPv6,
            interfaceName: interface.name
        )
        let devices = ipv6Map.isEmpty ? enriched : merge(
            interface: interface,
            localIPs: localIPs,
            ping: ping,
            tcpResults: tcpResults,
            arpEntries: arpEntries,
            bonjourRecords: bonjourRecords,
            localHosts: scopedLocalHosts,
            reverseDNS: reverseDNS,
            netbios: netbios,
            ipv6: ipv6Map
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

    private static func cancelledResult(interface: LANInterface, totalHosts: Int, start: Date) -> LANScanResult {
        LANScanResult(
            devices: [], duration: Date().timeIntervalSince(start), totalHosts: totalHosts,
            arpDeviceCount: 0, bonjourRecordCount: 0, scannedAt: Date(), interface: interface
        )
    }

    /// Chooses which hosts receive TCP port probes. When ARP entries exist on the scanned
    /// interface/subnet, live hosts are known (ARP respondents + ICMP replies + local/gateway
    /// addresses); probing only those keeps sparse /24 scans fast. An empty ARP table falls back
    /// to the full host list so environments where the neighbour table is unavailable or
    /// virtualized keep complete coverage.
    static func tcpProbeHosts(
        probeHosts: [UInt32],
        includedLocalIPs: Set<String>,
        ping: [UInt32: Double],
        arpEntries: [ARPEntry],
        interface: LANInterface
    ) -> [UInt32] {
        let network = interface.network
        let probeSet = Set(probeHosts)
        var confirmed = Set<UInt32>()
        var arpOnSubnet = 0
        for entry in arpEntries {
            if let name = entry.interfaceName, name != interface.name { continue }
            guard let value = IPv4.parse(entry.ip) else { continue }
            guard IPv4.contains(ip: value, network: network.networkAddress, prefix: network.prefixLength) else { continue }
            arpOnSubnet += 1
            if probeSet.contains(value) { confirmed.insert(value) }
        }
        guard arpOnSubnet > 0 else { return probeHosts }
        for value in ping.keys where probeSet.contains(value) {
            confirmed.insert(value)
        }
        if let gateway = interface.gateway, let value = IPv4.parse(gateway), probeSet.contains(value) {
            confirmed.insert(value)
        }
        for host in probeHosts where includedLocalIPs.contains(IPv4.string(host)) {
            confirmed.insert(host)
        }
        return confirmed.isEmpty ? probeHosts : confirmed.sorted()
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
        reverseDNS: [String: String] = [:],
        netbios: [String: NetBIOSInfo] = [:],
        ipv6: [String: [String]] = [:]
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
                if let hostname = host.hostname, !hostname.isEmpty {
                    if device.hostname == nil { device.hostname = hostname }
                    if device.mdnsName == nil { device.mdnsName = hostname }
                }
                if let identification = host.identification, !identification.isEmpty, device.identification == nil {
                    device.identification = identification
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

        // 4. Bonjour services. Records whose A record did not resolve (no IP) are attached to an
        // already-known device when their SRV hostname matches a hostname / mDNS name.
        var servicesByIP: [String: [BonjourService]] = [:]
        var unresolvedRecords: [BonjourRecord] = []
        for record in bonjourRecords {
            guard let ip = record.ip else {
                unresolvedRecords.append(record)
                continue
            }
            guard let value = IPv4.parse(ip), !isExcluded(ip),
                  IPv4.contains(ip: value, network: network.networkAddress, prefix: network.prefixLength) else { continue }
            let service = record.asService
            var list = servicesByIP[ip] ?? []
            if !list.contains(service) { list.append(service) }
            servicesByIP[ip] = list
            mutate(ip) { device in
                device.discoveryMethods.insert(.bonjour)
                if let hostname = record.hostname, !hostname.isEmpty {
                    if device.mdnsName == nil { device.mdnsName = hostname }
                    if device.hostname == nil { device.hostname = hostname }
                }
            }
        }
        if !unresolvedRecords.isEmpty {
            var hostIndex: [String: String] = [:]
            func hostKeys(_ raw: String) -> [String] {
                var key = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                while key.hasSuffix(".") { key.removeLast() }
                guard !key.isEmpty else { return [] }
                var keys = [key]
                if key.hasSuffix(".local") {
                    let bare = String(key.dropLast(6))
                    if !bare.isEmpty { keys.append(bare) }
                }
                return keys
            }
            for (ip, device) in devices {
                for raw in [device.mdnsName, device.hostname, device.dnsName] {
                    guard let raw else { continue }
                    for key in hostKeys(raw) where hostIndex[key] == nil {
                        hostIndex[key] = ip
                    }
                }
            }
            for record in unresolvedRecords {
                guard let rawHost = record.hostname,
                      let ip = hostKeys(rawHost).compactMap({ hostIndex[$0] }).first else { continue }
                let service = record.asService
                var list = servicesByIP[ip] ?? []
                if !list.contains(service) { list.append(service) }
                servicesByIP[ip] = list
                mutate(ip) { device in
                    device.discoveryMethods.insert(.bonjour)
                    if device.mdnsName == nil, let hostname = record.hostname, !hostname.isEmpty {
                        device.mdnsName = hostname
                    }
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
                if device.identification == nil {
                    device.identification = DeviceIdentification.identification(from: device.bonjourServices)
                }
            }
        }

        // 5. Reverse DNS: always recorded as the DNS name; also fills the primary hostname when
        // neither Bonjour nor the local host name provided one.
        for (ip, rawName) in reverseDNS {
            guard devices[ip] != nil, !isExcluded(ip), let name = ReverseDNS.parseHostname(rawName, ip: ip) else { continue }
            mutate(ip) { device in
                if device.dnsName == nil { device.dnsName = name }
                if device.hostname == nil { device.hostname = name }
            }
        }

        // 6. NetBIOS / SMB identity.
        for (ip, info) in netbios {
            guard devices[ip] != nil, !isExcluded(ip) else { continue }
            mutate(ip) { device in
                if let name = info.name, !name.isEmpty { device.smbName = name }
                if let domain = info.domain, !domain.isEmpty { device.smbDomain = domain }
            }
        }

        // 7. IPv6 addresses (link-local and global/ULA), split into display buckets.
        for (ip, addresses) in ipv6 {
            guard devices[ip] != nil, !isExcluded(ip) else { continue }
            var linkLocal: [String] = []
            var global: [String] = []
            for raw in addresses {
                guard let address = IPv6Discovery.canonical(raw) else { continue }
                if IPv6Discovery.isLinkLocal(address) {
                    if !linkLocal.contains(address) { linkLocal.append(address) }
                } else if IPv6Discovery.isGlobalUnicast(address) {
                    if !global.contains(address) { global.append(address) }
                }
            }
            let sortedGlobal = global.sorted { lhs, rhs in
                let left = IPv6Discovery.isUniqueLocal(lhs) ? 1 : 0
                let right = IPv6Discovery.isUniqueLocal(rhs) ? 1 : 0
                if left != right { return left < right }
                return lhs < rhs
            }
            mutate(ip) { device in
                device.ipv6LinkLocal = linkLocal.sorted()
                device.ipv6Global = sortedGlobal
            }
        }

        // displayName prefers a custom alias, then Bonjour name, hostname, SMB name and vendor.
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

    func beginEnriching() async {
        merging = true
        await publish(L("正在解析主机名、SMB 与 IPv6 信息…", "Resolving hostnames, SMB and IPv6 details…"))
    }

    func finish() async {
        finished = true
        await publish(L("扫描完成", "Scan complete"))
    }
}
