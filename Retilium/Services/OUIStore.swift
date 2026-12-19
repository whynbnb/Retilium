import Foundation

/// Offline IEEE MA-L (OUI) vendor lookup. The bundled database contains ~40k 24-bit prefixes,
/// so no network request is needed while identifying LAN devices.
enum OUIStore {
    private static let fallback: [String: String] = [
        "D011E5": "Apple", "F01898": "Apple", "3C22FB": "Apple", "001B63": "Apple",
        "001A11": "Google", "3C5AB4": "Google", "F4F5D8": "Google",
        "001DD8": "Microsoft", "7C1E52": "Microsoft", "C83F26": "Microsoft",
        "001E58": "D-Link", "1CBDB9": "D-Link", "F07D68": "TP-Link", "B0BE76": "TP-Link",
        "6C5AB0": "TP-Link", "EC086B": "TP-Link", "001D0F": "TP-Link", "50D4F7": "TP-Link",
        "001E10": "Huawei", "F4C714": "Huawei", "2C58E8": "Huawei", "E0247F": "Huawei",
        "F8D111": "TP-Link", "9C9C1F": "Espressif", "240AC4": "Espressif", "30AEA4": "Espressif",
        "B827EB": "Raspberry Pi Foundation", "DCA632": "Raspberry Pi Trading", "E45F01": "Raspberry Pi Trading",
        "001132": "Synology", "0011D8": "ASUSTek", "2C56DC": "ASUSTek", "F832E4": "ASUSTek",
        "001E8C": "ASUSTek", "24B2DE": "ASUSTek", "9C5C8E": "ASUSTek",
        "00155D": "Microsoft Hyper-V", "080027": "Oracle VirtualBox", "525400": "QEMU Virtual NIC"
    ]

    private static let map: [String: String] = {
        guard let url = Bundle.main.url(forResource: "oui", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let raw = try? JSONDecoder().decode([String: String].self, from: data),
              !raw.isEmpty else {
            return fallback
        }
        var cleaned: [String: String] = [:]
        cleaned.reserveCapacity(raw.count)
        for (key, value) in raw {
            cleaned[key.uppercased()] = shorten(value)
        }
        return cleaned
    }()

    static var prefixCount: Int { map.count }

    static func vendor(forMAC mac: String) -> String? {
        let hex = mac.uppercased().filter { $0.isHexDigit }
        guard hex.count >= 6 else { return nil }
        let prefix = String(hex.prefix(6))
        return map[prefix]
    }

    static func vendor(prefix: String) -> String? {
        map[prefix.uppercased()]
    }

    private static func shorten(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let exact: [String: String] = [
            "Apple, Inc.": "Apple",
            "Apple Inc.": "Apple",
            "Google, Inc.": "Google",
            "Google LLC": "Google",
            "Microsoft Corporation": "Microsoft",
            "Hewlett Packard": "HP",
            "Hewlett-Packard Company": "HP",
            "Intel Corporate": "Intel",
            "Samsung Electronics Co.,Ltd": "Samsung",
            "Samsung Electronics Co., Ltd.": "Samsung",
            "Xiaomi Communications Co Ltd": "Xiaomi",
            "HUAWEI TECHNOLOGIES CO.,LTD": "Huawei",
            "Hangzhou Hikvision Digital Technology Co.,Ltd.": "Hikvision",
            "Espressif Inc.": "Espressif"
        ]
        if let short = exact[name] { return short }
        let suffixes = [
            ", Inc.", " Inc.", ", LLC", " LLC", " Corporation", " Corp.", " Co., Ltd.", " Co.,Ltd.",
            " Co., Ltd", " Co.,Ltd", " LTD.", " Ltd.", " Limited", " GmbH", " S.A.", " S.p.A.",
            " Technologies Co., Ltd.", " Technology Co., Ltd."
        ]
        for suffix in suffixes where name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
            break
        }
        if name.count > 42 {
            name = String(name.prefix(40)) + "…"
        }
        return name
    }
}
