# Retilium

**English** · [简体中文](README.zh-CN.md)

<p align="center">
  <img src="docs/icon.png" width="120" alt="Retilium app icon">
</p>

<p align="center">
  <strong>A native, Apple Silicon-only macOS network toolkit</strong><br>
  Apple Silicon (arm64) · macOS 15+ · Swift 6 · SwiftUI
</p>

Retilium brings local network details, LAN discovery, port ownership, Wi-Fi and Bluetooth signals, system information and diagnostics into one calm, native macOS app. Everything runs locally; nothing is uploaded.

## Features

- **Dashboard & report** — local IP, gateway, DNS, subnet, Wi-Fi state, live throughput, LAN devices, ports, BLE devices and Apple Silicon specs at a glance; open a Quick Look diagnostics report with `⇧⌘P`.
- **LAN scanner** — ARP priming, ICMP/ICMPv6 sweeps, non-blocking TCP probes, Bonjour, reverse DNS, NetBIOS and IPv6 in parallel (a `/24` typically finishes in 4–5 s). Device inspector, service fingerprints, custom names, quick actions and Wake-on-LAN, with optional inclusion of this Mac.
- **Watch, history & export** — scheduled rescans with local notifications, known-device history, CSV/JSON export, saved snapshots and snapshot comparison.
- **Local ports** — TCP listeners and bound UDP sockets via `lsof` with process details; optional one-shot admin scan, grouping by process and refresh-to-refresh diff.
- **Wi-Fi & Bluetooth LE** — live RSSI/SNR, channel occupancy analysis, roaming history and nearby-network scan; BLE advertisements with RSSI trends, filters, aliases and details.
- **Network tools** — ping, traceroute, DNS lookups, TCP port checks, an IPv4 subnet calculator and **iperf3** client/server throughput tests with one-click scenario presets.
- **System info & integrations** — Apple Silicon hardware/software details, live throughput in the menu bar, and App Intents for Shortcuts and Spotlight.
- **Settings & About** — language (System / 简体中文 / English), appearance (System / Light / Dark), the menu bar item (on/off, Side by Side / Stacked / Icon Only, fixed-width so it never jumps) and iperf3 binary configuration apply immediately; the About window shows v1.0, the repository and the MIT license.
- **Privacy-first** — no analytics, no cloud calls and no resident privileged helpers; permissions are requested lazily and synchronized live.

## Quick Start

Requirements: Apple Silicon (arm64), macOS 15+, Swift 6 or Xcode 16+. Release artifacts are not committed; build them locally:

```bash
./Scripts/package_release.sh    # build, ad-hoc sign and package into dist/
open dist/Retilium.app
```

> Retilium does not bundle or download iperf3. Install it yourself (for example `brew install iperf3`) and point Retilium at it via the `IPERF3` environment variable or a custom path in Settings.

## Documentation

- [Detailed guide (English)](docs/README.md) · [详细文档（中文）](docs/README.zh-CN.md) — permissions, building from source, tests, architecture, design notes and known limitations.
- [GitHub repository](https://github.com/whynbnb/Retilium)

---

© 2026 0x574859 · Released under the [MIT License](LICENSE) · v1.0
