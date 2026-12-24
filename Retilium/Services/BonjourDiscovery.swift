import Foundation
import dnssd

struct BonjourRecord: Hashable, Sendable {
    let ip: String?
    let serviceName: String
    let type: String
    let port: Int
    let hostname: String?
    let txt: [String: String]

    var asService: BonjourService {
        BonjourService(name: serviceName, type: type, port: port, hostname: hostname, txt: txt)
    }
}

/// Collects mDNS / Bonjour services using the DNS-SD C API on a private dispatch queue.
///
/// Phase 1 browses `_services._dns-sd._udp` to enumerate every service type advertised on the link.
/// Phase 2 browses each type, resolves instances (SRV + TXT) and resolves their hostnames to IPv4
/// addresses. This reveals devices that ignore ICMP and expose no ports from our probe list.
final class BonjourDiscovery: @unchecked Sendable {
    private struct ResolvedService {
        let name: String
        let type: String
        let port: Int
        let hostname: String?
        let txt: [String: String]
    }

    private final class ResolveContext {
        let discovery: BonjourDiscovery
        let name: String
        let type: String
        init(discovery: BonjourDiscovery, name: String, type: String) {
            self.discovery = discovery
            self.name = name
            self.type = type
        }
    }

    private let queue = DispatchQueue(label: "me.whynbnb.retilium.bonjour", qos: .userInitiated)
    private var refs: [DNSServiceRef] = []
    private var contexts: [AnyObject] = []
    private var seenTypes = Set<String>()
    private var seenInstances = Set<String>()
    private var seenResolved = Set<String>()
    private var seenAddressHosts = Set<String>()
    private var services: [String: ResolvedService] = [:]
    private var hostIPs: [String: Set<String>] = [:]

    /// Runs discovery for the given duration and returns every resolved service endpoint.
    func run(duration: TimeInterval) async -> [BonjourRecord] {
        start()
        do {
            try await Task.sleep(for: .seconds(max(0.2, duration)))
        } catch {
            // Cancelled early: still tear everything down cleanly below.
        }
        return finish()
    }

    /// Service types browsed proactively alongside the `_services._dns-sd._udp` meta query.
    /// Some devices answer a direct type query more reliably than the meta listing, and starting
    /// these in parallel resolves their instances sooner.
    static let commonServiceTypes: [String] = [
        "_airplay._tcp", "_raop._tcp", "_companion-link._tcp", "_device-info._tcp",
        "_workstation._tcp", "_smb._tcp", "_afpovertcp._tcp", "_ipp._tcp",
        "_googlecast._tcp", "_hap._tcp", "_matter._tcp", "_touch-able._tcp",
        "_apple-mobdev2._tcp"
    ]

    func start() {
        queue.sync {
            guard refs.isEmpty else { return }
            browseMeta()
            for type in Self.commonServiceTypes {
                startBrowsing(type: type)
            }
        }
    }

    func finish() -> [BonjourRecord] {
        queue.sync {
            for ref in refs {
                DNSServiceRefDeallocate(ref)
            }
            refs.removeAll()
            contexts.removeAll()

            var records: [BonjourRecord] = []
            for service in services.values {
                var hostKey = (service.hostname ?? "").lowercased()
                while hostKey.hasSuffix(".") { hostKey.removeLast() }
                let ips = hostIPs[hostKey] ?? []
                if ips.isEmpty {
                    records.append(BonjourRecord(
                        ip: nil, serviceName: service.name, type: service.type, port: service.port,
                        hostname: service.hostname, txt: service.txt
                    ))
                } else {
                    for ip in ips.sorted() {
                        records.append(BonjourRecord(
                            ip: ip, serviceName: service.name, type: service.type, port: service.port,
                            hostname: service.hostname, txt: service.txt
                        ))
                    }
                }
            }
            return records
        }
    }

    // MARK: DNS-SD plumbing (always called on `queue`)

    private func addReference(_ ref: DNSServiceRef?) {
        guard let ref else { return }
        let error = DNSServiceSetDispatchQueue(ref, queue)
        if error == kDNSServiceErr_NoError {
            refs.append(ref)
        } else {
            DNSServiceRefDeallocate(ref)
        }
    }

    private func browseMeta() {
        var ref: DNSServiceRef?
        let context = Unmanaged.passUnretained(self).toOpaque()
        let error = DNSServiceBrowse(&ref, 0, 0, "_services._dns-sd._udp", "local.", { _, flags, _, errorCode, name, regtype, _, context in
            guard errorCode == kDNSServiceErr_NoError, flags & kDNSServiceFlagsAdd != 0,
                  let name, let regtype, let context else { return }
            let discovery = Unmanaged<BonjourDiscovery>.fromOpaque(context).takeUnretainedValue()
            let typeName = String(cString: name)
            let reg = String(cString: regtype)
            let proto = reg.split(separator: ".").first.map(String.init) ?? "_tcp"
            discovery.startBrowsing(type: "\(typeName).\(proto)")
        }, context)
        if error == kDNSServiceErr_NoError { addReference(ref) } 
    }

    private func startBrowsing(type: String) {
        guard seenTypes.insert(type).inserted else { return }
        var ref: DNSServiceRef?
        let context = Unmanaged.passUnretained(self).toOpaque()
        let error = DNSServiceBrowse(&ref, 0, 0, type, "local.", { _, flags, interfaceIndex, errorCode, name, regtype, domain, context in
            guard errorCode == kDNSServiceErr_NoError, flags & kDNSServiceFlagsAdd != 0,
                  let name, let regtype, let domain, let context else { return }
            let discovery = Unmanaged<BonjourDiscovery>.fromOpaque(context).takeUnretainedValue()
            let instance = String(cString: name)
            let serviceType = String(cString: regtype)
            let replyDomain = String(cString: domain)
            let key = "\(interfaceIndex)|\(instance)|\(serviceType)|\(replyDomain)"
            guard discovery.seenInstances.insert(key).inserted else { return }
            discovery.resolve(name: instance, type: serviceType, domain: replyDomain, interfaceIndex: interfaceIndex)
        }, context)
        if error == kDNSServiceErr_NoError { addReference(ref) } 
    }

    private func resolve(name: String, type: String, domain: String, interfaceIndex: UInt32) {
        var ref: DNSServiceRef?
        let box = ResolveContext(discovery: self, name: name, type: type)
        contexts.append(box)
        let context = Unmanaged.passUnretained(box).toOpaque()
        let error = DNSServiceResolve(&ref, 0, interfaceIndex, name, type, domain, { _, _, interfaceIndex, errorCode, fullname, hosttarget, port, txtLength, txtRecord, context in
            guard errorCode == kDNSServiceErr_NoError, let fullname, let hosttarget, let context else { return }
            let box = Unmanaged<ResolveContext>.fromOpaque(context).takeUnretainedValue()
            let discovery = box.discovery
            let full = String(cString: fullname)
            let host = String(cString: hosttarget)
            let cleanedHost = host.hasSuffix(".") ? String(host.dropLast()) : host
            let portNumber = Int(UInt16(bigEndian: port))
            let txt = BonjourDiscovery.parseTXT(txtRecord, length: Int(txtLength))
            let serviceType = BonjourDiscovery.normalizeType(box.type)
            let key = "\(full)|\(portNumber)"
            if discovery.services[key] == nil {
                discovery.services[key] = ResolvedService(
                    name: box.name, type: serviceType, port: portNumber, hostname: cleanedHost, txt: txt
                )
            }
            // Resolve even when the service was already seen on another interface: a multi-homed
            // host can have a different IPv4 address per interface, and the scanned subnet should
            // match the address on its own link.
            discovery.resolveAddress(host: host, interfaceIndex: interfaceIndex)
        }, context)
        if error == kDNSServiceErr_NoError { addReference(ref) } 
    }

    private func resolveAddress(host: String, interfaceIndex: UInt32) {
        var hostKey = host.lowercased()
        while hostKey.hasSuffix(".") { hostKey.removeLast() }
        let key = "\(hostKey)|\(interfaceIndex)"
        guard seenAddressHosts.insert(key).inserted else { return }
        var ref: DNSServiceRef?
        let context = Unmanaged.passUnretained(self).toOpaque()
        let error = DNSServiceGetAddrInfo(&ref, 0, interfaceIndex, DNSServiceProtocol(kDNSServiceProtocol_IPv4), host, { _, _, _, errorCode, hostname, address, _, context in
            guard errorCode == kDNSServiceErr_NoError, let hostname, let address, let context else { return }
            guard Int32(address.pointee.sa_family) == AF_INET else { return }
            let discovery = Unmanaged<BonjourDiscovery>.fromOpaque(context).takeUnretainedValue()
            var hostKey = String(cString: hostname).lowercased()
            // The callback may include the DNS root label ("host.local."); normalize it so it
            // matches the cleaned hostname stored with each resolved SRV record.
            while hostKey.hasSuffix(".") { hostKey.removeLast() }
            let sin = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self)
            let ip = IPv4.string(UInt32(bigEndian: sin.pointee.sin_addr.s_addr))
            discovery.hostIPs[hostKey, default: []].insert(ip)
        }, context)
        if error == kDNSServiceErr_NoError { addReference(ref) } 
    }

    // MARK: Parsing helpers

    static func normalizeType(_ raw: String) -> String {
        var value = raw
        while value.hasSuffix(".") { value.removeLast() }
        if value.hasSuffix(".local") { value.removeLast(6) }
        return value
    }

    static func parseTXT(_ record: UnsafePointer<UInt8>?, length: Int) -> [String: String] {
        guard let record, length > 0 else { return [:] }
        let bytes = UnsafeBufferPointer(start: record, count: length)
        var result: [String: String] = [:]
        var offset = 0
        while offset < length {
            let itemLength = Int(bytes[offset])
            offset += 1
            guard itemLength > 0, offset + itemLength <= length else { break }
            let item = String(decoding: bytes[offset..<(offset + itemLength)], as: UTF8.self)
            offset += itemLength
            if let equals = item.firstIndex(of: "=") {
                let key = String(item[..<equals])
                let value = String(item[item.index(after: equals)...])
                if !key.isEmpty { result[key] = value }
            } else if !item.isEmpty {
                result[item] = ""
            }
        }
        return result
    }
}
