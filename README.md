# Retilium

**English** · [简体中文](docs/README.zh-CN.md)

<p align="center">
  <img src="docs/icon.png" width="120" alt="Retilium app icon">
</p>

Retilium is a native, Apple Silicon-only macOS network toolkit for inspecting local network details, discovering LAN devices and open ports, finding which local processes own listening ports, and monitoring Wi-Fi and Bluetooth Low Energy signals. Everything runs locally; nothing is uploaded.

- **Bundle ID:** `me.whynbnb.Retilium`
- **Version:** `v1.0`
- **Repository:** <https://github.com/whynbnb/Retilium>
- **License:** [MIT](LICENSE)
- **Requirements:** Apple Silicon (arm64), macOS 15+, Swift 6, Xcode 16+ (verified with Xcode 27.3 / Swift 6.4.4)

## Highlights

- **Dashboard** — Local IP, gateway, DNS, subnet, Wi-Fi state, live download/upload throughput with a 40-second trend sparkline, LAN devices, listening ports, BLE devices and Apple Silicon specs at a glance.
- **Quick Look report** — Generates a self-contained HTML diagnostics report and previews it with the system Quick Look panel (`⇧⌘P`).
- **LAN scanner** — ARP priming, kernel neighbour table, ICMP/ICMPv6 sweeps, non-blocking TCP probes, Bonjour/mDNS, reverse DNS, NetBIOS/SMB names and device-model identification in parallel; typically finishes a `/24` scan in about 4–5 seconds. An **Include This Mac** checkbox (on by default, remembered) shows or hides this Mac's own addresses on the subnet, badged “This Mac” with their interface.
- **Network tools** — Ping (loss and min/avg/max/stddev latency), traceroute, DNS lookups (A/AAAA/PTR/MX/TXT/CNAME/NS/SRV/SOA with an optional custom server), remote TCP port checks, an IPv4 subnet calculator, and **iperf3** throughput tests (client and server modes, one-click typical scenario presets, TCP/UDP, forward/reverse/bidirectional, parallel streams, file transfer, RSA-key authentication and compact advanced options with live output and parsed summaries). Retilium never bundles or downloads iperf3: install it yourself and point Retilium at it through the configurable `IPERF3` environment variable or a custom executable path in Settings.
- **Device actions** — right-click any device (or open its inspector) to copy its IP, MAC or a plain-text summary, open a detected web interface or file share, copy an `ssh` command, or send a **Wake-on-LAN** magic packet to its MAC address.
- **Device inspector** — Bonjour services and TXT records, open ports, plus deep TCP port scans (common 64, `1–1024`, `1–10000`, all `1–65535`, or custom ranges).
- **Precise details** — latency breakdown (ICMP/TCP), IP/MAC classification, OUI, IPv6 link-local/global addresses, DNS/mDNS/SMB names, SMB domain, device model (Apple identifiers mapped offline), editable custom names (remembered) and Clear Results; port socket state, bind scope, address family, file descriptors, parent process, start time and bundle ID; Wi-Fi center frequency, AP vendor, country code, beacon interval and adapter TX power; BLE average/min/max RSSI, advertisement rate/interval, service data and manufacturer payload; and on-demand service fingerprints (SSH/FTP/SMTP/VNC banners, HTTP status/Server/title, TLS certificate subject/issuer/expiry with expiry warnings).
- **Watch mode** — optionally rescans the LAN every 30 seconds, 1 minute or 5 minutes and sends a local notification when devices appear or new ports open (permission is requested only when watch mode is enabled).
- **Device history** — remembers previously seen LAN devices and marks new devices, returning devices, newly opened ports and known devices missing from the current scan; history is stored locally and can be pruned or cleared.
- **Export & snapshots** — save the currently filtered LAN device list as a CSV spreadsheet (UTF-8 BOM, RFC 4180 quoting) or a structured JSON snapshot; also save the current scan as a snapshot (latest 20 kept in Application Support) and compare any two snapshots in a sheet showing added, removed and changed devices, renamed/re-addressed hosts and added/removed ports.
- **Local ports** — TCP listeners and bound UDP sockets via `lsof`, with process name/icon, PID, user and addresses; optional one-shot admin scan for system daemons, a grouped-by-process view, and a before/after diff that highlights newly opened and closed ports on each refresh.
- **Card / list views** — LAN, Local Ports, Wi-Fi and Bluetooth each switch between card and list layouts, and each screen remembers its own choice.
- **Wi-Fi** — Live RSSI, noise, SNR, channel, band, width, PHY mode, link rate, RSSI history, nearby network scan with band filters, channel-occupancy analysis with per-band recommendations and a BSSID-roaming history.
- **Bluetooth LE** — Live advertisement scan with RSSI, per-device RSSI trend curve, company ID, service UUIDs, connectable flag, estimated distance, vendor/service filters and remembered custom device names.
- **System info** — Chip, CPU/GPU cores, unified memory, storage, displays, macOS build, kernel, uptime and network interfaces.
- **Shortcuts & Spotlight** — App Intents for **Scan Local Network** (quick LAN scan summary) and **Get Network Status** (local IP, gateway, Wi-Fi state), with English titles and bilingual spoken phrases for Shortcuts and Spotlight.
- **Menu bar extra** — live download/upload rates in the macOS menu bar; click for a throughput chart, local IP, gateway, Wi-Fi state and Open/Quit actions. Closing the main window keeps Retilium running in the menu bar.
- **Settings** — Standard Settings window (`⌘,`) for language (System / 简体中文 / English), appearance (System / Light / Dark), and the user-provided iperf3 binary (environment variable name, default `IPERF3`, plus an optional custom executable path with a live resolution preview); changes apply immediately.
- **About window** — **About Retilium** in the app menu opens a custom About window with the app icon, version `v1.0`, a short description, a one-click link to the [GitHub repository](https://github.com/whynbnb/Retilium) and the [MIT License](https://github.com/whynbnb/Retilium/blob/main/LICENSE).
- **Privacy-first** — No analytics, no cloud calls; the offline OUI vendor database is bundled in the app.

## Quick Start

Run the prebuilt app:

```bash
open dist/Retilium.app
```

Build from source:

```bash
xcodegen generate   # only needed after changing project.yml or source file layout
xcodebuild -project Retilium.xcodeproj -scheme Retilium \
  -configuration Release -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build
```

Run the test suite (108 tests):

```bash
xcodebuild -project Retilium.xcodeproj -scheme Retilium \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData test
```

Rebuild and repackage the Release app into `dist/`:

```bash
./Scripts/package_release.sh
```

The current build is ad-hoc signed. If Gatekeeper blocks the downloaded app, right-click it and choose **Open**, or run `xattr -dr com.apple.quarantine dist/Retilium.app`. For public distribution, sign with a Developer ID and notarize.

## Permissions

Retilium is not sandboxed because network diagnostics need raw sockets, ARP visibility and local process inspection. macOS prompts only when a feature needs access:

| Permission | When | Purpose |
| --- | --- | --- |
| Local Network | First LAN scan / Bonjour browse | Discover LAN devices, ports and Bonjour services |
| Bluetooth | First visit to the Bluetooth page | BLE advertisement scanning and RSSI |
| Location | First visit to the Wi-Fi page | Read SSID/BSSID and scan nearby network names |
| Administrator | Clicking “All Processes” on the Ports page | Run one `lsof` pass as root; no helper or daemon is installed |

Permission state is synchronized live rather than cached from the first scan. Location and Bluetooth update through system callbacks and are re-checked whenever Retilium becomes active, so access granted in System Settings takes effect without restarting the app: pending or permission-blocked scans resume or re-run automatically, and stale “permission required” notices are cleared. The LAN page detects Local Network denial and offers a System Settings shortcut plus a Re-check action. Permission prompts are localized for Chinese and English, and permissions are still requested lazily on the pages that need them.

Bonjour browsing follows the `NSBonjourServices` allowlist in `Info.plist` (110+ common service types plus the meta-query entries). Private service types outside the list are skipped; see the detailed guide to extend it.

## Documentation

- [Detailed guide (English)](docs/README.md)
- [详细文档（中文）](docs/README.zh-CN.md)
- [GitHub repository](https://github.com/whynbnb/Retilium)

The detailed guides cover scanning internals, the Bonjour allowlist, architecture, concurrency model, test coverage, packaging, and known limitations.

---

© 2026 0x574859 · Released under the [MIT License](LICENSE).
