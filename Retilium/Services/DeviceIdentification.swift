import Foundation
import Darwin

/// Resolves human-friendly device model names ("Identification").
///
/// Apple devices publish their model identifier (for example `Mac16,10`) in mDNS TXT records
/// (`_airplay._tcp`, `_device-info._tcp`, `_raop._tcp`, …). Those identifiers are mapped through
/// a bundled offline table (`apple-models.json`) to marketing names such as
/// "Mac mini (M4, 2024)". Other devices fall back to the model strings they advertise
/// (`md`, `ty`, `usb_MDL`, `product`).
enum DeviceIdentification {
    private static let appleModels: [String: String] = {
        guard let url = Bundle.main.url(forResource: "apple-models", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([String: String].self, from: data),
              !raw.isEmpty else {
            return [:]
        }
        return raw
    }()

    static var appleModelCount: Int { appleModels.count }

    /// Maps an Apple model identifier to its marketing name, when known.
    static func marketingName(forModelIdentifier raw: String) -> String? {
        let identifier = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty else { return nil }
        if let exact = appleModels[identifier] { return exact }
        for (key, value) in appleModels where key.caseInsensitiveCompare(identifier) == .orderedSame {
            return value
        }
        switch identifier.lowercased() {
        case "timecapsule": return "AirPort Time Capsule"
        case "airport": return "AirPort Extreme"
        case "appletv": return "Apple TV"
        default: return nil
        }
    }

    /// Marketing name for known Apple identifiers, otherwise the raw model string.
    static func displayName(forRawModel raw: String) -> String {
        marketingName(forModelIdentifier: raw) ?? raw
    }

    private static let typePriority = [
        "_device-info._tcp", "_airplay._tcp", "_raop._tcp", "_googlecast._tcp",
        "_hap._tcp", "_matter._tcp", "_ipp._tcp", "_ipps._tcp",
        "_printer._tcp", "_pdl-datastream._tcp", "_scanner._tcp", "_homekit._tcp"
    ]

    private static let keyPriority = ["model", "md", "ty", "product", "usb_MDL", "am"]

    /// Extracts a device model hint from the Bonjour services advertised by a device.
    static func identification(from services: [BonjourService]) -> String? {
        guard !services.isEmpty else { return nil }
        let ordered = services.sorted { lhs, rhs in
            let l = typePriority.firstIndex(of: lhs.type.lowercased()) ?? typePriority.count
            let r = typePriority.firstIndex(of: rhs.type.lowercased()) ?? typePriority.count
            return l < r
        }
        for key in keyPriority {
            for service in ordered {
                guard let rawValue = service.txt.first(where: { $0.key.caseInsensitiveCompare(key) == .orderedSame })?.value else { continue }
                let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty, raw.count <= 80, !raw.contains("@") else { continue }
                if let mapped = marketingName(forModelIdentifier: raw) { return mapped }
                switch key {
                case "model", "md", "ty", "product", "usb_MDL":
                    return raw
                default:
                    continue // `am` is only useful when it maps to a known Apple identifier.
                }
            }
        }
        return nil
    }

    /// This Mac's own model name from `hw.model` (e.g. "Mac mini (M4, 2024)").
    static func localMachineIdentification() -> String? {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return nil }
        let raw = String(cBuffer: buffer)
        guard !raw.isEmpty else { return nil }
        return displayName(forRawModel: raw)
    }
}
