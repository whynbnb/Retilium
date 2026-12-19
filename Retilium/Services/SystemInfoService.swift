import Foundation

/// Collects hardware, software and network details. Hardware facts come from sysctl plus a single
/// `system_profiler -json` call; network details are gathered concurrently.
enum SystemInfoService {
    static func load() async -> SystemSnapshot {
        async let profilerTask = loadSystemProfiler()
        async let networkTask = NetworkInfoService.load()
        let profiler = await profilerTask
        let network = await networkTask
        let hardware = buildHardware(from: profiler)
        let software = buildSoftware()
        return SystemSnapshot(hardware: hardware, software: software, network: network, loadedAt: Date())
    }

    // MARK: system_profiler

    private struct ProfilerPayload: Sendable {
        var modelName: String?
        var modelIdentifier: String?
        var chip: String?
        var physicalMemory: String?
        var processorDescription: String?
        var bootROMVersion: String?
        var osLoaderVersion: String?
        var gpuCores: Int?
        var displays: [DisplayInfo] = []
    }

    private static func loadSystemProfiler() async -> ProfilerPayload {
        var payload = ProfilerPayload()
        guard let result = try? await ProcessRunner.run(
            executable: "/usr/sbin/system_profiler",
            arguments: ["SPHardwareDataType", "SPDisplaysDataType", "-json"],
            timeout: 8
        ), result.exitCode == 0,
              let data = result.stdout.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return payload
        }

        if let hardware = (json["SPHardwareDataType"] as? [[String: Any]])?.first {
            payload.modelName = hardware["machine_name"] as? String
            payload.modelIdentifier = hardware["machine_model"] as? String
            payload.chip = hardware["chip_type"] as? String
            payload.physicalMemory = hardware["physical_memory"] as? String
            payload.processorDescription = hardware["number_processors"] as? String
            payload.bootROMVersion = hardware["boot_rom_version"] as? String
            payload.osLoaderVersion = hardware["os_loader_version"] as? String
        }

        if let displayChips = json["SPDisplaysDataType"] as? [[String: Any]] {
            for chip in displayChips {
                if payload.gpuCores == nil, let coresText = chip["sppci_cores"] as? String {
                    payload.gpuCores = Int(coresText)
                }
                guard let screens = chip["spdisplays_ndrvs"] as? [[String: Any]] else { continue }
                for screen in screens {
                    let name = screen["_name"] as? String ?? L("显示器", "Display")
                    let pixels = screen["_spdisplays_pixels"] as? String
                    let resolution = screen["_spdisplays_resolution"] as? String ?? screen["spdisplays_resolution"] as? String
                    let combined: String
                    if let pixels, let resolution {
                        let hz = resolution.split(separator: "@").last?.trimmingCharacters(in: .whitespaces)
                        combined = hz.map { "\(pixels) · \($0)" } ?? pixels
                    } else {
                        combined = pixels ?? resolution ?? L("分辨率未知", "Unknown resolution")
                    }
                    let isMain = (screen["spdisplays_main"] as? String) == "spdisplays_yes"
                    let isOnline = (screen["spdisplays_online"] as? String) != "spdisplays_no"
                    payload.displays.append(DisplayInfo(name: name, resolution: combined, isMain: isMain, isOnline: isOnline))
                }
            }
        }
        payload.displays.sort { lhs, rhs in
            if lhs.isMain != rhs.isMain { return lhs.isMain }
            return lhs.name < rhs.name
        }
        return payload
    }

    // MARK: Hardware

    private static func buildHardware(from profiler: ProfilerPayload) -> HardwareInfo {
        let memoryBytes = Sysctl.uint64("hw.memsize") ?? parseMemoryString(profiler.physicalMemory) ?? 0
        let cpuCount = Int(Sysctl.int32("hw.ncpu") ?? 0)
        var performanceCores = Int(Sysctl.int32("hw.perflevel0.physicalcpu") ?? 0)
        var efficiencyCores = Int(Sysctl.int32("hw.perflevel1.physicalcpu") ?? 0)
        var totalCores = cpuCount

        if performanceCores == 0, efficiencyCores == 0, let description = profiler.processorDescription {
            // Example: "proc 10:0:4:6" → total 10, performance 4, efficiency 6.
            let parts = description.split(separator: ":").compactMap { Int($0) }
            if parts.count >= 4 {
                performanceCores = parts[2]
                efficiencyCores = parts[3]
                if totalCores == 0 { totalCores = parts[1] }
            }
        }
        if totalCores == 0 { totalCores = performanceCores + efficiencyCores }
        if performanceCores == 0, efficiencyCores == 0, totalCores > 0 { performanceCores = totalCores }

        var storageTotal: Int64 = 0
        var storageFree: Int64 = 0
        if let attributes = try? FileManager.default.attributesOfFileSystem(forPath: "/") {
            storageTotal = (attributes[.systemSize] as? NSNumber)?.int64Value ?? 0
            storageFree = (attributes[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        }

        return HardwareInfo(
            modelName: profiler.modelName ?? "Mac",
            modelIdentifier: profiler.modelIdentifier ?? Sysctl.string("hw.model") ?? "—",
            chip: profiler.chip ?? Sysctl.string("machdep.cpu.brand_string") ?? "Apple Silicon",
            totalCores: totalCores,
            performanceCores: performanceCores,
            efficiencyCores: efficiencyCores,
            gpuCores: profiler.gpuCores,
            memoryBytes: memoryBytes,
            storageTotalBytes: storageTotal,
            storageFreeBytes: storageFree,
            bootROMVersion: profiler.bootROMVersion,
            osLoaderVersion: profiler.osLoaderVersion,
            displays: profiler.displays,
            architecture: architectureName
        )
    }

    private static func parseMemoryString(_ text: String?) -> UInt64? {
        guard let text else { return nil }
        let parts = text.split(separator: " ")
        guard let first = parts.first, let value = Double(first) else { return nil }
        let unit = parts.dropFirst().first?.lowercased() ?? "gb"
        switch unit {
        case "gb": return UInt64(value * 1_073_741_824.0)
        case "mb": return UInt64(value * 1_048_576.0)
        case "tb": return UInt64(value * 1_099_511_627_776.0)
        default: return UInt64(value)
        }
    }

    // MARK: Software

    private static var architectureName: String {
        #if arch(arm64)
        "arm64"
        #elseif arch(x86_64)
        "x86_64"
        #else
        "unknown"
        #endif
    }

    private static func buildSoftware() -> SoftwareInfo {
        let osVersion = Sysctl.string("kern.osproductversion") ?? {
            let v = ProcessInfo.processInfo.operatingSystemVersion
            return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        }()
        let osBuild = Sysctl.string("kern.osversion") ?? "—"
        let osRelease = Sysctl.string("kern.osrelease") ?? "—"
        let bootDate = Sysctl.bootDate()
        let uptime = bootDate.map { Date().timeIntervalSince($0) } ?? ProcessInfo.processInfo.systemUptime
        let hostName = ProcessInfo.processInfo.hostName
        let computerName = Host.current().localizedName ?? hostName
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"

        return SoftwareInfo(
            osName: marketingName(for: osVersion),
            osVersion: osVersion,
            osBuild: osBuild,
            kernelVersion: "Darwin \(osRelease)",
            uptime: uptime,
            hostName: hostName,
            computerName: computerName,
            userName: NSUserName(),
            shell: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh",
            localeIdentifier: Locale.current.identifier,
            timeZoneIdentifier: TimeZone.current.identifier,
            architecture: architectureName,
            appVersion: "\(version) (\(build))"
        )
    }

    private static func marketingName(for version: String) -> String {
        let major = Int(version.split(separator: ".").first ?? "") ?? 0
        switch major {
        case 15: return "macOS Sequoia"
        case 26: return "macOS Tahoe"
        default: return "macOS"
        }
    }
}
