import Foundation

/// Offline IEEE MA-L (OUI) vendor lookup. The bundled database contains ~40k 24-bit prefixes,
/// so no network request is needed while identifying LAN devices.
///
/// The registry is shipped as a compact, memory-mapped binary table (`oui.bin`, generated from
/// `Scripts/oui.json` by `Scripts/make_offline_dbs.py`) instead of a decoded Swift dictionary: it adds
/// no heap objects, needs no JSON parse at launch and only faults in the pages a lookup touches.
enum OUIStore {
    /// Minimal list used only if the bundled database is missing or unreadable.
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

    private static let database: CompactStringMap? = {
        guard let url = Bundle.main.url(forResource: "oui", withExtension: "bin"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return nil
        }
        return CompactStringMap(data: data)
    }()

    static var prefixCount: Int { database?.count ?? fallback.count }

    static func vendor(forMAC mac: String) -> String? {
        let hex = mac.uppercased().filter { $0.isHexDigit }
        guard hex.count >= 6 else { return nil }
        return vendor(prefix: String(hex.prefix(6)))
    }

    static func vendor(prefix: String) -> String? {
        let key = prefix.uppercased()
        if let value = database?.value(forKey: key) { return value }
        return fallback[key]
    }
}
