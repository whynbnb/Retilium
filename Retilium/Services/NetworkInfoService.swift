import Foundation
import SystemConfiguration

enum NetworkInfoService {
    struct DefaultRoute: Sendable {
        var interfaceName: String?
        var gateway: String?
    }

    /// Coalesces overlapping loads (at launch the menu bar, LAN scanner and system page all ask
    /// for the snapshot at the same moment) so `/sbin/route` and `/usr/sbin/scutil` run once
    /// instead of once per caller. A completed load is not cached; the next call reads fresh data.
    static func load() async -> NetworkSnapshot {
        await loadCoordinator.snapshot()
    }

    private static func loadFresh() async -> NetworkSnapshot {
        async let routeTask = defaultRoute()
        async let dnsTask = dnsConfiguration()
        let interfaces = readInterfaces()
        let route = await routeTask
        let dns = await dnsTask
        return NetworkSnapshot(
            hostName: ProcessInfo.processInfo.hostName,
            interfaces: interfaces,
            primaryInterfaceName: route.interfaceName,
            defaultGateway: route.gateway,
            dnsServers: dns.servers,
            searchDomains: dns.searchDomains
        )
    }

    private static let loadCoordinator = SnapshotLoadCoordinator()

    private actor SnapshotLoadCoordinator {
        private var inFlight: (id: UUID, task: Task<NetworkSnapshot, Never>)?

        func snapshot() async -> NetworkSnapshot {
            if let inFlight { return await inFlight.task.value }
            let id = UUID()
            let task = Task { await NetworkInfoService.loadFresh() }
            inFlight = (id, task)
            let snapshot = await task.value
            if inFlight?.id == id { inFlight = nil }
            return snapshot
        }
    }

    /// This Mac's Bonjour hostname (e.g. `Mac-mini.local`), used when the Mac itself is included
    /// in LAN scan results. Falls back to the system host name if the local host name is unset.
    static func localBonjourHostName() -> String {
        if let name = SCDynamicStoreCopyLocalHostName(nil) as String?, !name.isEmpty {
            return name.hasSuffix(".local") ? name : "\(name).local"
        }
        return ProcessInfo.processInfo.hostName
    }

    // MARK: Interfaces via getifaddrs

    static func readInterfaces() -> [NetworkInterfaceInfo] {
        var displayNames: [String: String] = [:]
        if let all = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
            for iface in all {
                if let bsdName = SCNetworkInterfaceGetBSDName(iface) as String?,
                   let display = SCNetworkInterfaceGetLocalizedDisplayName(iface) as String? {
                    displayNames[bsdName] = canonicalDisplayName(display)
                }
            }
        }
        displayNames["en0"] = displayNames["en0"] ?? "Ethernet"
        displayNames["lo0"] = "Loopback"

        var firstFlags: [String: UInt32] = [:]
        var ipv4ByInterface: [String: [IPv4Network]] = [:]
        var ipv6ByInterface: [String: [String]] = [:]
        var macByInterface: [String: String] = [:]
        var order: [String] = []

        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let pointer = cursor {
            defer { cursor = pointer.pointee.ifa_next }
            let ifa = pointer.pointee
            guard let addr = ifa.ifa_addr else { continue }
            let name = String(cString: ifa.ifa_name)
            if firstFlags[name] == nil {
                firstFlags[name] = ifa.ifa_flags
                order.append(name)
            }

            switch Int32(addr.pointee.sa_family) {
            case AF_INET:
                guard let maskPtr = ifa.ifa_netmask else { break }
                let sin = UnsafeRawPointer(addr).assumingMemoryBound(to: sockaddr_in.self)
                let maskSin = UnsafeRawPointer(maskPtr).assumingMemoryBound(to: sockaddr_in.self)
                let ip = UInt32(bigEndian: sin.pointee.sin_addr.s_addr)
                let mask = UInt32(bigEndian: maskSin.pointee.sin_addr.s_addr)
                let prefix = IPv4.prefix(forMask: mask)
                let net = IPv4Network(address: ip, netmask: mask, prefixLength: prefix)
                var list = ipv4ByInterface[name] ?? []
                if !list.contains(net) { list.append(net) }
                ipv4ByInterface[name] = list

            case AF_INET6:
                let sin6 = UnsafeRawPointer(addr).assumingMemoryBound(to: sockaddr_in6.self)
                var address = sin6.pointee.sin6_addr
                var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                if inet_ntop(AF_INET6, &address, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil {
                    let text = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
                    // Link-local addresses are noisy and rarely useful in an overview.
                    if !text.lowercased().hasPrefix("fe80") {
                        var list = ipv6ByInterface[name] ?? []
                        if !list.contains(text) { list.append(text) }
                        ipv6ByInterface[name] = list
                    }
                }

            case AF_LINK:
                let sdl = UnsafeRawPointer(addr).assumingMemoryBound(to: sockaddr_dl.self)
                let alen = Int(sdl.pointee.sdl_alen)
                let nlen = Int(sdl.pointee.sdl_nlen)
                if alen == 6 {
                    let offset = MemoryLayout<sockaddr_dl>.offset(of: \sockaddr_dl.sdl_data) ?? 8
                    let bytes = UnsafeRawBufferPointer(
                        start: UnsafeRawPointer(sdl).advanced(by: offset + nlen),
                        count: alen
                    )
                    let mac = bytes.map { String(format: "%02X", $0) }.joined(separator: ":")
                    if mac != "00:00:00:00:00:00" {
                        macByInterface[name] = mac
                    }
                }

            default:
                break
            }
        }

        var interfaces: [NetworkInterfaceInfo] = []
        for name in order {
            let flags = firstFlags[name] ?? 0
            let isLoopback = (flags & UInt32(IFF_LOOPBACK)) != 0
            if isLoopback { continue }
            let ipv4 = ipv4ByInterface[name] ?? []
            let ipv6 = ipv6ByInterface[name] ?? []
            // Keep interfaces that have an address or are recognizable physical/virtual links.
            guard !ipv4.isEmpty || !ipv6.isEmpty else { continue }
            if name.hasPrefix("anpi") || name.hasPrefix("awdl") || name.hasPrefix("llw") || name.hasPrefix("gif") || name.hasPrefix("stf") {
                continue
            }
            let display = displayNames[name] ?? fallbackDisplayName(name)
            interfaces.append(NetworkInterfaceInfo(
                name: name,
                displayName: display,
                isUp: (flags & UInt32(IFF_UP)) != 0,
                isRunning: (flags & UInt32(IFF_RUNNING)) != 0,
                isLoopback: isLoopback,
                isPointToPoint: (flags & UInt32(IFF_POINTOPOINT)) != 0,
                macAddress: macByInterface[name],
                ipv4: ipv4,
                ipv6: ipv6,
                index: if_nametoindex(name)
            ))
        }

        // Physical / primary-looking interfaces first, tunnel interfaces last.
        return interfaces.sorted { lhs, rhs in
            let lhsRank = interfaceRank(lhs.name)
            let rhsRank = interfaceRank(rhs.name)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// SCNetworkInterface returns names localized to the system language. Store a canonical name
    /// and localize it at display time so language switches apply to cached snapshots too.
    private static func canonicalDisplayName(_ name: String) -> String {
        guard !name.isEmpty else { return name }
        let known: [String: String] = [
            "以太网": "Ethernet",
            "无线网络": "Wi-Fi",
            "Wi-Fi": "Wi-Fi",
            "回环": "Loopback",
            "雷雳以太网": "Thunderbolt Ethernet",
            "蓝牙 PAN": "Bluetooth PAN",
            "网桥": "Bridge"
        ]
        if let exact = known[name] { return exact }
        if name.contains("以太网") {
            return name.replacingOccurrences(of: "以太网", with: "Ethernet")
        }
        if name.contains("无线") { return "Wi-Fi" }
        return name
    }

    private static func fallbackDisplayName(_ name: String) -> String {
        if name.hasPrefix("en") { return "Ethernet / Network" }
        if name.hasPrefix("bridge") { return "Bridge Network" }
        if name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") { return "VPN Tunnel" }
        return name
    }

    private static func interfaceRank(_ name: String) -> Int {
        if name.hasPrefix("en") { return 0 }
        if name.hasPrefix("bridge") { return 1 }
        if name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") { return 3 }
        return 2
    }

    // MARK: Default route

    static func defaultRoute() async -> DefaultRoute {
        var result = DefaultRoute()
        guard let output = try? await ProcessRunner.run(executable: "/sbin/route", arguments: ["-n", "get", "default"], timeout: 4).stdout else {
            return result
        }
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            if parts[0] == "interface" { result.interfaceName = parts[1] }
            if parts[0] == "gateway", IPv4.parse(parts[1]) != nil { result.gateway = parts[1] }
        }
        return result
    }

    // MARK: DNS

    struct DNSConfiguration: Sendable {
        var servers: [String] = []
        var searchDomains: [String] = []
    }

    static func dnsConfiguration() async -> DNSConfiguration {
        var result = DNSConfiguration()
        if let output = try? await ProcessRunner.run(executable: "/usr/sbin/scutil", arguments: ["--dns"], timeout: 4).stdout {
            var seenServers = Set<String>()
            var seenDomains = Set<String>()
            for rawLine in output.split(separator: "\n") {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("nameserver["), let colon = line.firstIndex(of: ":") {
                    let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty, seenServers.insert(value).inserted {
                        result.servers.append(value)
                    }
                } else if line.hasPrefix("search domain["), let colon = line.firstIndex(of: ":") {
                    let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty, seenDomains.insert(value).inserted {
                        result.searchDomains.append(value)
                    }
                }
            }
        }
        // Prefer IPv4 resolvers for display; link-local IPv6 resolvers (fe80::...%en0) are valid for
        // scoped queries but noisy and rarely what the user wants to see first.
        result.servers.sort { lhs, rhs in
            let lhsRank = dnsRank(lhs)
            let rhsRank = dnsRank(rhs)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return lhs < rhs
        }
        if result.servers.isEmpty, let text = try? String(contentsOfFile: "/etc/resolv.conf", encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
                if parts.count >= 2, parts[0] == "nameserver" {
                    let value = String(parts[1])
                    if !result.servers.contains(value) { result.servers.append(value) }
                }
            }
        }
        return result
    }

    private static func dnsRank(_ server: String) -> Int {
        if IPv4.parse(server) != nil { return 0 }
        if server.lowercased().hasPrefix("fe80") { return 2 }
        return 1
    }
}
