# Retilium — Detailed Guide

**English** · [简体中文](README.zh-CN.md) · [Back to README](../README.md)

<p align="center">
  <img src="icon.png" width="130" alt="Retilium app icon">
</p>

<p align="center">
  <strong>A native macOS network information and LAN scanning toolkit</strong><br>
  Apple Silicon (arm64) · macOS 15+ · Swift 6 · SwiftUI
</p>

Retilium brings local network details, LAN device discovery, port ownership inspection and wireless signal monitoring into one fast, native macOS app. Every scan runs locally; no data leaves your Mac.

- **Bundle ID:** `me.whynbnb.Retilium`
- **Version:** `v1.0`
- **Repository:** <https://github.com/whynbnb/Retilium>
- **License:** [MIT](../LICENSE)
- **Release build:** run `./Scripts/package_release.sh` to create `../dist/Retilium.app` and `../dist/Retilium-1.0-arm64.zip` (build artifacts are git-ignored)
- **Requirements:** Apple Silicon (arm64), macOS 15.0+, Swift 6, Xcode 16+ (verified with Xcode 27.3 / Swift 6.4.4)

---

## Features

### 1. Dashboard
- Large local IP address with one-click copy; gateway, DNS, subnet and Wi-Fi state at a glance.
- Four status cards: Wi-Fi signal with live sparkline, LAN devices, local port ownership and BLE devices.
- Apple Silicon summary strip: model, chip, CPU/GPU cores, memory, storage and uptime.
- **Live throughput:** the overview hero samples non-loopback interface byte counters (`getifaddrs` / `AF_LINK`) once per second and shows current download and upload rates plus a rolling 40-second dual sparkline. It needs no extra permissions, excludes loopback interfaces, and handles 32-bit counter wraps and interface resets.
- **Quick Look diagnostics report:** builds a self-contained HTML report (inline CSS, no external assets) and opens it in the system Quick Look panel (`⇧⌘P`). The report covers network, devices, ports, Wi-Fi, BLE, hardware and software.

### 2. LAN Scanner (core feature)
- **Multi-channel concurrent discovery** — a balanced `/24` scan typically finishes in about 2–3 seconds:
  - **Active ARP priming:** sends a UDP datagram to every address so the kernel resolves link-layer addresses, then reads the kernel neighbour table (`sysctl NET_RT_FLAGS`, with an `arp -an` fallback that parses both the classic and newer tabular formats). Silent devices that ignore ICMP and expose no probed ports are still discovered with MAC and vendor.
  - **ICMP echo sweep:** one non-blocking `SOCK_DGRAM` ICMP socket driven by `poll(2)`, sent in short windows with a paced retry for unanswered hosts, measuring real round-trip latency. Replies are matched by ICMP echo sequence + source address (the kernel rewrites the identifier for unprivileged ping sockets), and the sweep exits early once every host has replied.
  - **TCP probes:** a single-thread event loop drives hundreds of non-blocking `connect()` calls (`poll(2)` + `SO_ERROR`) to find live hosts and open ports at the same time, treating `EINTR` / `EALREADY` / `EWOULDBLOCK` as in-progress rather than closed. After ARP priming and the ICMP sweep, probes are restricted to ARP/ICMP-confirmed hosts, the gateway and included local addresses (with a full-subnet fallback when the neighbour table is empty/unavailable and a supplemental pass for hosts confirmed late) so sparse `/24` scans do not wait out every port of offline addresses.
  - **Bonjour / mDNS:** enumerates `_services._dns-sd._udp` through DNS-SD, browses each service type and additionally browses common types directly (AirPlay, RAOP, Companion Link, SMB, AFP, IPP, Google Cast, HAP, Matter and more) so devices that miss the meta query are still found sooner, resolves SRV/TXT records and IPv4 addresses per interface, and fills in friendly names (e.g. an iPad, `Homelab`, `xiaomi-gateway-hub1-8203`), the mDNS hostname, services such as AirPlay, SMB, printing and HomeKit, and model hints (`model=Mac16,10`, `md=…`, `ty=…`) for device identification. Services whose A record did not resolve are still attached to a known device by SRV hostname.
  - **Reverse DNS (DNS Name):** looks up PTR records for every discovered host through the system resolver, so names registered in the router's DHCP table (e.g. `oneplus-pad-pro`, `nx712j`, `xiaomi-15`, `ipad`, `debian`, `desktop-ai040fc`) appear on cards, in search, in the report and in details instead of “Unknown Device”. They are stored separately as **DNS Name**; when neither Bonjour nor the local host name provided a primary hostname they also fill it. Numeric placeholder answers are ignored, up to 32 worker threads run concurrently, and a short hard deadline per profile guarantees an unresponsive DNS server can never delay or drop a device; workers stop taking new hosts at the deadline so nothing lingers into the next scan.
  - **SMB / NetBIOS identity:** sends a UDP/137 NBSTAT (node status) query to every discovered host from one shared UDP socket and collects replies in a `poll(2)` loop until all hosts answered or the deadline expires, parsing the answer for the **SMB Name** (server service 0x20 or workstation 0x00) and **SMB Domain** (workgroup / domain group 0x1E). A single socket covers the whole host list within one timeout window instead of starving hosts behind worker slots.
  - **IPv6 addresses:** an unprivileged `SOCK_DGRAM` ICMPv6 probe sends echo requests to the all-nodes multicast address `ff02::1` and to the EUI-64 link-local address derived from each known MAC, then completes the picture from the kernel NDP neighbour cache (`NET_RT_FLAGS` + `RTF_LLINFO`) and AAAA answers resolved through the system resolver (mDNS `.local` names and DNS PTR names, scope-filtered to the scanned interface). Each link-local echo responder also receives a unicast echo to force the kernel to resolve its link-layer address into the NDP cache, so privacy / random IPv6 addresses can be matched back to a device by MAC too; replies are parsed in place without copying the receive buffer. Addresses are split into **IPv6 Link-Local** (`fe80::/10`) and **IPv6 Global** (global unicast and ULA), shown in the inspector and summarised in the report.
  - **Device identification:** Apple model identifiers published in Bonjour TXT records (`_airplay._tcp`, `_raop._tcp`, `_device-info._tcp`, …) are mapped offline through a bundled compact table of 600+ identifiers (`apple-models.bin`), e.g. `Mac16,10` → “Mac mini (M4, 2024)”; the local Mac uses `hw.model`, and other devices fall back to advertised `md` / `ty` / `product` / `usb_MDL` strings.
- **Include This Mac:** this Mac's own IPv4 addresses inside the scanned subnet (for example Ethernet and Wi-Fi when both share the same subnet) are probed like any other host and shown with a “This Mac” badge, their interface (`Ethernet (en0)`), interface MAC/vendor and local Bonjour hostname, and are never inferred as the gateway. A remembered checkbox **Include This Mac** (on by default, persisted as `settings.lan.includeLocal`) shows or hides these entries instantly without rescanning; turning it off returns the list and counts to remote devices only.
- **Offline OUI vendor database:** bundles the IEEE MA-L registry (~40k prefixes); no network lookup is needed.
- **Three profiles:** Quick (~1–2 s), Balanced (~2–3 s, recommended) and Deep (~3–5 s, more probe ports).
- **Device cards:** inferred device kind (router, computer, phone, tablet, printer, TV, speaker, NAS, smart-home, unknown), name, IP, vendor/MAC, latency, open ports, Bonjour services and discovery methods. Local entries add a “This Mac” badge and their interface name (`en0`, `en1`, …) next to the IP.
- **Quick actions & Wake on LAN:** right-click a card or list row (or use the Quick Actions card in the inspector) to copy the IP, MAC or a plain-text device summary, open a detected web interface (`http`/`https` on common ports) or file share (`smb://` / `afp://`), copy an `ssh` command, or send a Wake-on-LAN magic packet (UDP port 9; limited broadcast, directed subnet broadcast and the device's unicast address). Wake-on-LAN is offered for non-local devices with a valid MAC and needs no extra privileges.
- **Custom names & Clear Results:** the pencil button in the inspector header edits a device's display name; aliases are persisted (`settings.lan.aliases`, keyed by MAC or IP), override every discovered name on cards, lists, dashboard, search and reports, and can be reset to the default name. The **Clear Results** button in the header drops the current scan results and selection while keeping custom names, view options and the “Include This Mac” preference.
- **Snapshots & comparison:** the Export menu can save the currently visible scan as a snapshot (JSON files under `~/Library/Application Support/Retilium/Snapshots`, newest 20 kept). **Compare Snapshots…** opens a sheet where any two saved snapshots are compared by MAC (or IP when no MAC is known): summary tiles count added, removed, changed and unchanged devices; sections list added/removed devices with ports plus per-device changes (name, IP and vendor changes, added and removed ports); saved snapshots can be deleted from the same sheet.
- **Known-device history:** every finished scan is compared against a local history (`settings.lan.history`, keyed by MAC or IP). Cards and rows tag **New** devices and devices that are **Back** after missing a scan; the inspector adds first/last seen, cumulative sightings and newly opened ports; devices known on the same subnet but absent from the current scan appear in a compact offline list with per-device removal and a Clear History action.
- **Service fingerprinting (on demand):** the inspector can probe every open port of a device in parallel (16-wide bounded concurrency, skipping non-text ports such as SMB/NetBIOS/printing). It reports server-speaks-first banners (SSH, FTP, SMTP, VNC, …), HTTP status line / `Server` header / HTML `<title>` on web ports (including common alternative ports such as Home Assistant, Plex, Portainer, Ollama and WinRM), RTSP status / `Server` for cameras and NVRs (`OPTIONS` on 554 / 8554), and for TLS ports reads the peer certificate (subject CN, issuer CN, expiry date) without rejecting self-signed certificates (covering IMAPS, SMTPS, LDAPS, Docker TLS and other common TLS ports); certificate rows are tagged valid, expiring within 30 days or expired. Fingerprints are stored on the device, reset on the next LAN scan and included in JSON exports.
- **Watch mode & notifications:** the **Watch** menu in the filter bar enables periodic rescans (every 30 seconds, 1 minute or 5 minutes, `settings.lan.autoScan` / `settings.lan.autoScanInterval`) and optional local notifications for newly appeared devices or newly opened ports (`settings.lan.notifyChanges`). Notification permission is requested lazily when watch mode is enabled; ticks are skipped while a scan is running or Local Network access is denied, and the first scan after launch never fires a change notification.
- **Export:** the header **Export** menu saves the currently filtered device list (sorted by IP) as a CSV spreadsheet (UTF-8 BOM, RFC 4180 quoting) or a JSON snapshot containing scan/interface metadata and every device field: custom name, MAC/vendor, kind, identification, host/DNS/mDNS/SMB names, latencies, open ports, Bonjour services with TXT records, IPv6 addresses, discovery methods and last-seen timestamps.
- Search, “only with open ports” filter, and sorting by IP, name, port count or latency.
- **Card / list view toggle** in the header; the preference is remembered per screen (`settings.viewMode.lan`).
- **Device inspector:** identity, Bonjour services and all TXT records, open ports, and **deep TCP port scans**. Detailed rows also include IP scope (private / link-local / CGNAT / public), MAC type (universally administered vs. randomized locally administered), OUI prefix, device identification (model), mDNS name, DNS (PTR) name, SMB name and domain, IPv6 link-local and global addresses, scanned subnet, last-seen time and a latency breakdown (ICMP Echo, TCP handshake, best latency). It opens as a fast floating overlay sidebar on the right, toggled from the native toolbar button (with the standard circular glass appearance) or by selecting a device card, so showing or hiding it never resizes the device grid or operation panel:
  - Common 64 ports, `1–1024`, `1–10000`, all `1–65535`, or custom input such as `80,443,8000-8100`.
  - Cancellable at any time; newly discovered ports are merged into the device list.
- Ignores loopback, tunnel, point-to-point interfaces and subnets larger than 4094 hosts (suggests a `/20` or smaller subnet instead).
- Live progress, phase messages and running device counts; interface changes and cancellation give clear feedback.

### 3. Local Port Ownership
- Uses the built-in `lsof -nP -iTCP -iUDP -sTCP:LISTEN -FpRcLPfnT` to list **TCP LISTEN** sockets and bound **UDP** sockets; established TCP connections are filtered by `lsof` at the source and connected (`local->remote`) sockets are excluded by the parser.
- Displays port, protocol, process name and icon, executable path, PID, user, bound addresses (aggregated IPv4/IPv6) and a common service label.
- Search, TCP/UDP filter, and a context menu for copying the port / PID / full row, revealing the executable in Finder, or opening Activity Monitor.
- **Port details sidebar:** click any row (or the toolbar sidebar button) to open a floating right sidebar with the process, executable path, user, PID, service, scan scope and every bound address, plus copy and Finder / Activity Monitor actions. It also reports the socket state (TCP LISTEN / UDP bound), bind scope (all interfaces / loopback only / specific), address family (IPv4 / IPv6), file descriptors, parent process, process start time and the app bundle identifier. Per-address rows show family and reachability. The table keeps its full width while the sidebar is open.
- **Card / list view toggle** in the header (default list; card mode shows a grid of port cards); the preference is stored in `settings.viewMode.ports`.
- **Group by process:** a remembered filter-bar toggle (`settings.ports.groupByProcess`) merges all listening / bound ports of the same PID into one card, ordered by port count, showing process icon, path, user, TCP/UDP counts and each port row; selecting any row opens the usual inspector.
- **Change detection:** each refresh in the same privilege scope is compared with the previous scan by transport + port + PID. A dismissible banner summarises newly opened and closed ports, and new rows/cards carry a “New” tag; switching between Current User and All Processes resets the baseline instead of reporting noisy changes.
- **Two scopes:**
  - Current user: no authorization needed; covers processes visible to the current user.
  - All processes: runs a single `lsof` pass as root through the standard macOS authorization dialog and exits immediately; no helper tool or background daemon is installed.

### 4. Wi-Fi Signals
- CoreWLAN live values: SSID, BSSID, RSSI, noise, SNR, channel, band (2.4 / 5 / 6 GHz), width (20–160 MHz), PHY mode (Wi-Fi 4/5/6/7), link rate, security and country code.
- Refreshes every second; keeps the last 48 samples for a live RSSI trend curve.
- **Nearby network scan:** SSID, BSSID, RSSI, channel/band/width, PHY and security; sorted by signal strength, filterable by band, and marks the currently connected network.
- **Channel analysis:** after a nearby scan, estimates occupancy per channel and band (including overlapping wider channels, with 2.4 GHz interference computed by frequency overlap and 5/6 GHz by standard channel-block widths) and recommends the least congested channel per band (1 / 6 / 11 on 2.4 GHz, standard 5 GHz and 6 GHz channels), highlighting whether the current channel is the recommendation.
- **Roaming history:** every BSSID change detected while monitoring records time, old/new SSID and BSSID, and RSSI before/after; the latest events appear in a compact card and can be cleared.
- **Network details sidebar:** click any nearby network card (or the toolbar sidebar button) to open a floating right sidebar with SSID, BSSID, channel, band, width, PHY mode, security, connection status plus RSSI, noise, SNR and a relative signal meter.
- **Card / list view toggle** in the header for nearby networks; the preference is stored in `settings.viewMode.wifi`.
- Location-permission guidance: clear explanation and a System Settings shortcut when undetermined or denied. Permission status updates live (delegate + app-activation re-check); a scan requested before authorization starts as soon as the prompt is allowed, and blocked scans re-run automatically after access is granted. RSSI, channel and link rate still work without Location access.
- Extra precision: current-connection panel shows adapter MAC, transmit power (mW and dBm), interface mode, supported channel count and channel center frequency; nearby network details add center frequency in MHz, AP vendor (from BSSID OUI), country code, beacon interval, infrastructure / IBSS mode, noise and SNR.

### 5. Bluetooth LE Scanner
- CoreBluetooth scans nearby **Bluetooth Low Energy** advertisements continuously (`AllowDuplicates` for live RSSI updates).
- Shows name (or “Unnamed device”), manufacturer (Company Identifier), manufacturer data, service UUIDs (common 16-bit services mapped to readable names), RSSI, signal-quality bars, connectable flag, advertisement count, last-seen time and a rough distance estimate from TX power.
- Filters to hide unnamed devices, show only connectable devices, or narrow the list by manufacturer and advertised service; UI updates are coalesced to roughly every 0.5 seconds to avoid constant re-rendering in busy radio environments.
- **Per-device RSSI trend:** the scanner keeps a rolling signal history per device (about one sample per second, latest 60 kept) shown as a sparkline with min–max range in the details sidebar.
- **Custom device names:** the pencil button in the details header assigns a remembered name (persisted in `settings.bluetooth.names`, keyed by device UUID) that overrides the broadcast name across cards, lists and the inspector and can be reset to the broadcast name; renamed devices count as named for filtering.
- **Device details sidebar:** click any BLE card (or the toolbar sidebar button) to open a floating right sidebar with the live identifier, advertised local name, vendor / company ID, current / average / min / max RSSI, signal quality, TX power, estimated distance, first / last seen times, advertisement count, average advertisement rate and interval, advertised and solicited service UUIDs, service data and manufacturer data (raw hex plus payload after the Company ID).
- **Card / list view toggle** in the header; the preference is stored in `settings.viewMode.bluetooth`.
- Dedicated status screens for Bluetooth off, unauthorized, unsupported and resetting states; authorization is re-synced with the system on app activation and a previously unauthorized manager is recreated after access is granted in System Settings.
- **Lazy initialization:** `CBCentralManager` is created only when the Bluetooth page is opened, so launch never triggers the Bluetooth permission prompt early.
- macOS public frameworks expose BLE advertisements only; classic Bluetooth signal strength cannot be read, and the UI states this explicitly.

### 6. Network Tools
- **Ping:** runs `/sbin/ping` for 1, 4 or 10 echo requests and reports sent/received packets, packet loss and min/avg/max/stddev round-trip time, plus the raw output with a copy action.
- **Traceroute:** hop-by-hop path to a host using numeric output (one probe per hop, 8/16/24 hops, one-second wait per hop) with elapsed time and raw output.
- **DNS lookup:** A, AAAA, PTR, MX, TXT, CNAME, NS, SRV and SOA records via `/usr/bin/dig`, with an optional custom DNS server; PTR queries with an IP address use `dig -x` automatically.
- **Remote TCP port check:** performs a non-blocking `NWConnection` handshake with a 3-second timeout and reports whether the port is open, the handshake latency, or that the connection was refused, timed out or filtered.
- **IPv4 subnet calculator:** live CIDR (`192.168.31.83/24`) or dotted-netmask (`192.168.31.83/255.255.255.0`) parsing showing network/broadcast addresses, netmask, wildcard, usable host range, total and usable address counts and address scope; supports `/0`–`/32` including RFC 3021 `/31`.
- **iperf3 throughput tests:** a **Client / Server** tool backed by a user-provided iperf3 binary. Retilium deliberately neither bundles nor downloads iperf3; install it yourself (e.g. `brew install iperf3`). In Settings you can set the environment variable name to inspect (default `IPERF3`) and an optional custom executable path. Resolution order is **custom path → environment variable → `PATH` plus common install folders** (`/opt/homebrew/bin`, `/usr/local/bin`, `/opt/local/bin`, `/usr/bin`); a broken custom or environment path is reported explicitly instead of silently falling back. The tool card shows the resolved path, its source, the detected version and a Settings shortcut; already-running tests are unaffected by later settings changes.
  - **Typical scenario presets:** a **Typical Scenarios** card sits above the form. Selecting a chip fills the basic fields and checks the matching advanced options in one click while preserving the server address, port, IP version, bind settings and authentication context: **Quick Check** (TCP forward, 3 s, 1 stream), **TCP Upload** (10 s, 4 streams, omit 1 s), **TCP Download** (reverse, 10 s, 4 streams, omit 1 s), **TCP Bidirectional** (10 s, 2 streams, omit 1 s), **UDP Jitter / Loss** (UDP, 100 Mbit/s, 10 s, 64-bit UDP counters, omit 1 s), **Multi-Stream** (10 s, 8 streams, omit 2 s) and **Stability** (60 s, 4 streams, omit 2 s, report every 5 s). The footnote spells out exactly what was applied; editing any scenario field deselects the preset (editing connection context keeps it selected), **Reset** restores the default base options while keeping connection/auth context, and preset chips are disabled while a test is running. Server presets are **Standard** (foreground resident, 1 s reports), **One-Off** (exit after one client, 60 s idle timeout) and **Limited** (100M/5 bitrate limit, 60 s max duration, 2 s reports).
  - **Simplified advanced options:** expanding **Advanced Options** shows only common settings (client: report format/interval, omit seconds, IP version, bind address/device, verbose, timestamps, get-server-output; server: report format/interval, bitrate limit, idle timeout, max test duration, verbose, timestamps). Network tuning, debug level, title/extra data, PID files, `-F` file transfer and authentication are grouped inside a second, collapsed **Expert Options** disclosure, so the default form stays compact while every parameter remains available.
  - **Client mode:** TCP or UDP; forward, reverse (`-R`) or bidirectional (`--bidir`); stop after time (`-t`), bytes (`-n`) or blocks (`-k`); target bitrate (`-b`, including burst `/count`); parallel streams (`-P`); report format (`-f`) and interval (`-i`); IPv4/IPv6 selection; bind address (`-B`) and interface (`--bind-dev`); buffer length (`-l`), socket buffer (`-w`), MSS (`-M`), TCP no-delay (`-N`), zero-copy (`-Z`), TOS (`-S`), DSCP; client port (`--cport`), connect and receive timeouts, pacing timer, `--get-server-output`, omit seconds (`-O`), verbose (`-V`), debug level (`-d` / `--debug=n`), timestamps including a custom strftime format, don't-fragment, title (`-T`), extra data, PID file (`-I`), UDP 64-bit counters / repeating payload / skip-rx-copy, `-F` file sending (TCP only), and RSA-key authentication: username, password and RSA public key. The password is passed to iperf3 through the `IPERF3_PASSWORD` environment variable, never argv, and stays only in the current session.
  - **Server mode:** managed foreground server with Start/Stop; port, bind address/interface, IPv4/IPv6, one-off mode (`-1`); report format/interval, verbose, debug level, timestamps; receive timeout; server bitrate limit (`--server-bitrate-limit`, e.g. `100M` or `100M/5`), idle timeout, maximum test duration; receive-to-file (`-F`), PID file (`-I`); RSA private key and authorized-users files, time-skew threshold and legacy PKCS#1 padding.
  - **Live output and results:** stdout/stderr stream incrementally into a bounded live-output panel (auto-scroll, copy, clear) instead of waiting for the process to exit. Completed summary rows are parsed into bitrate, transfer size, duration, retransmits, jitter and UDP loss, including `[SUM]` rows for parallel streams and `TX-C`/`RX-C`/`TX-S`/`RX-S` rows for bidirectional tests. Client results show the client's own summary block (even when `--get-server-output` appends server output); server results track the most recent test and keep running for the next client. Stop sends SIGTERM and escalates to SIGKILL after 1.5 seconds; a user-requested stop is not shown as an error, and any running iperf3 server/client is terminated when Retilium quits or its view is released.
  - **Managed and excluded flags:** `--daemon` is intentionally omitted because Retilium owns the foreground process; JSON/logfile modes (`-J`, `--json-stream`, `--logfile`) are omitted because the UI streams and parses plain output (the app always adds `--forceflush`); platform-specific options (CPU affinity, `--fq-rate`, `--gsro`) are omitted on macOS. Authentication requires an iperf3 build with OpenSSL support; otherwise iperf3 itself reports the missing capability in the live output.
- Every input is validated before a tool is launched (rejecting empty values, whitespace and option-looking arguments), and none of these tools require administrator rights. The iperf3 binary is the only external executable the user must supply.

### 7. System Information
- Hardware: model name and identifier, chip, architecture, CPU cores (performance + efficiency), GPU cores, unified memory, internal storage usage, boot firmware, OS loader, displays and resolutions.
- Software: macOS version and build, Darwin kernel, uptime, computer name, host name, user, default shell, locale, time zone and Retilium version.
- Network interfaces: default gateway, DNS (IPv4 resolvers ordered first; link-local IPv6 resolvers deprioritized), search domains and interface rows (IPv4 CIDR, IPv6, MAC, primary-interface marker).
- One-click refresh, or `⇧⌘R`.

### 8. Settings (`⌘,`)
- **Language:** System (follows the macOS preferred language), 简体中文 or English. Applies immediately to the whole interface, menus and the generated HTML report; no restart required.
- **Appearance:** System, Light or Dark. Applies immediately to every window and is persisted across launches.
- **Menu bar:** a **Show Live Throughput in Menu Bar** switch (on by default) and the item style (Side by Side, Stacked, Icon Only) with a live preview. Hiding the item removes it from the menu bar and stops its sampling; with the item hidden, closing the last window quits Retilium. See section 9 for style details.
- **iperf3 binary:** environment variable name (default `IPERF3`; blank also means the default) and an optional custom executable path with a file chooser and clear button. A live resolution preview shows the resolved path and source (custom path, environment variable, or PATH/common install folders) or the precise failure. Because a GUI app only sees environment variables inherited at launch, changing shell configuration requires relaunching Retilium or setting a custom path.
- Stored in `UserDefaults` (`settings.language`, `settings.theme`, `settings.menuBar.show`, `settings.menuBar.style`, `settings.iperf3.environmentVariable`, `settings.iperf3.customPath`). Also reachable from the gear button in the sidebar footer and the **Settings…** button on the iperf3 tool card.
- **About window:** **About Retilium** in the app menu opens a custom About window showing the app icon, version `v1.0`, a short description, a clickable [GitHub repository](https://github.com/whynbnb/Retilium) link and the [MIT License](https://github.com/whynbnb/Retilium/blob/main/LICENSE). The window follows the in-app language and appearance, and the app menu keeps a single About item.

### 9. Menu bar extra
- The macOS menu bar shows live download and upload rates (sampled once per second from non-loopback interface counters) while the item is enabled, even when the main window is closed. Turn it off with **Settings → Menu Bar → Show Live Throughput in Menu Bar** (on by default); disabling also stops the sampling task.
- **Styles:** **Side by Side** (`↓ 43.9 KB/s  ↑ 12.8 MB/s`, default), **Stacked** (download above upload in two compact rows) and **Icon Only** (a pair of arrows whose color signals traffic: teal for downloads, blue for uploads, system menu bar color when idle; each direction lights up from 1 KB/s). The selected style can be previewed in Settings.
- **Stable width:** the title is drawn as a fixed-size image with pre-measured columns (monospaced digits, right-aligned numbers, fixed unit cells) instead of a variable SwiftUI `Text`, so changing numbers and units never change the status item width. Side by Side and Stacked render as monochrome template images; Icon Only switches to colored artwork only while traffic is active.
- Clicking the item opens a compact popover with rate tiles, a rolling throughput sparkline, local IP, default gateway and Wi-Fi state (SSID and RSSI when Location access is available), plus **Open Retilium** and **Quit** actions.
- Closing the last window keeps the app alive in the menu bar while the item is visible; use **Quit** from the popover to exit. When the menu bar item is hidden, closing the last window quits instead of leaving an unreachable background app.

### 10. Shortcuts & Spotlight (App Intents)
- **Scan Local Network** (`ScanLANIntent`): runs a Quick-profile scan on the first supported LAN interface in the background (no window opened) and returns a dialog with the subnet, remote device count, local address count, open-port count and up to five device names.
- **Get Network Status** (`GetNetworkStatusIntent`): returns the primary IPv4 address and interface, default gateway and Wi-Fi state (SSID and RSSI when Location access is available).
- Both actions are exposed through `AppShortcutsProvider` with English titles and bilingual phrases (for example “Scan my network with Retilium” and “用 Retilium 扫描局域网”), and their result text follows the in-app language. App Intents metadata is generated by the build and bundled in `Metadata.appintents`.
- App Intents run the same local-only services as the UI; they need no additional permissions or background helpers.

---

## Quick Start

> All commands below are run from the repository root.

### Build and run the app
Build and package the release app first (creates `dist/Retilium.app` and `dist/Retilium-1.0-arm64.zip`; `dist/` is a local build artifact and is not committed):
```bash
./Scripts/package_release.sh
open dist/Retilium.app
```
The app is ad-hoc signed and not notarized. If Gatekeeper blocks a downloaded copy, right-click it and choose **Open**, or run:
```bash
xattr -dr com.apple.quarantine dist/Retilium.app
```

### Build from source
```bash
# Only needed after changing project.yml or adding/removing source files
xcodegen generate

# Debug build
xcodebuild -project Retilium.xcodeproj -scheme Retilium \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build

# Release build + packaging (creates dist/Retilium.app and the zip)
./Scripts/package_release.sh
```
You can also open `../Retilium.xcodeproj` in Xcode, select the `Retilium` scheme and run (arm64 only).

### Run the tests
```bash
xcodebuild -project Retilium.xcodeproj -scheme Retilium \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData test
```

There are currently **121 tests**, all passing:

- IPv4 / subnet / host-range math; port-list parsing (lists, ranges, Chinese separators, invalid input); NUL-terminated C buffer decoding for interface names and address strings; `PortTarget` address formatting without stored per-target strings; `CompactStringMap` lookup, case sensitivity and corrupt/truncated payload rejection; ICMP echo request sequence/checksum layout and echo reply parsing with and without an IPv4 header.
- `lsof -F` and `arp -an` parsing (classic and newer tabular layouts), MAC normalization.
- Offline OUI vendor database (40,000+ prefixes), Bonjour type/TXT parsing, device naming and kind inference.
- LAN multi-channel merge logic (ICMP + ARP + TCP + Bonjour + reverse DNS + NetBIOS + IPv6; filtering local host, wrong interfaces and wrong subnets; gateway inference; PTR hostname trimming and placeholder rejection; separate DNS name / mDNS name / SMB name & domain / identification; IPv6 bucketing; unresolved-Bonjour service attribution by SRV hostname; TCP probe gating by ARP/ICMP with full-subnet and empty-confirmation fallbacks; optional local host inclusion with interface identity, “This Mac” flag and no gateway inference; remembered “Include This Mac” option defaulting to on; persisted custom aliases and Clear Results).
- Enrichment parsers and helpers: captured NBSTAT response fixtures (SMB name and workgroup), EUI-64 link-local derivation, IPv6 classification, IPv6 attribution by EUI-64 / NDP MAC / interface / hostname AAAA, and the bundled Apple model identifier table with Bonjour TXT extraction.
- **Live local probes:** loopback listener discovery, 4096-port scan speed, cancellation responsiveness, ICMP loopback and multi-host ICMP sweep sequence matching, real `lsof` discovery of a listener owned by the test process, live network interfaces and system snapshot, Bonjour execution.
- **Localization and settings:** Chinese/English switching for models, BLE/Bonjour catalogs and the HTML report; `AppSettings` persistence of language and theme; WiFi authorization-status mapping and Local Network `PolicyDenied` error classification.
- **About metadata:** repository/license URLs, copyright and the two-component version (`1.0`) exposed by `AppInfo` match the built bundle's `CFBundleShortVersionString`.
- **Menu bar:** settings defaults and persistence (item visible by default, style persistence), rate formatting that always fits the fixed columns, constant rendered image size per style across value ranges, cached image reuse for identical formatted values, and icon-only template vs. colored states around the 1 KB/s activity threshold.
- **Snapshots:** snapshot device keys and payload mapping, diffing (added/removed/changed, renamed hosts, added/removed ports, MAC moving to a new IP, identical snapshots), JSON store round-trip, retention pruning to the newest N files, corrupt-file tolerance, and view-model save/load/delete persistence.
- **Quick actions / App Intents:** localized status and scan dialog formatting (connected/hidden SSID, errors, device-name truncation, English/Chinese) and a live network-status summary.
- **Port enhancements:** grouping by PID with ordering and in-group sorting, scan diffing (added/closed entries, same-port/different-PID handling, ordering) and view-model visibility filters for grouped entries and change markers.
- **Bluetooth enhancements:** custom BLE names overriding broadcast names (including unnamed devices), filter matching (unnamed, connectable, vendor, service UUID), alias persistence/clearing, and RSSI history throttling, sentinel rejection and 60-sample cap.
- **Wireless analysis:** channel width parsing, occupancy grouping, 2.4 GHz frequency-overlap and 5/6 GHz channel-block overlap, recommendation selection (including current-channel marking), 6 GHz handling, nil-channel filtering and roaming event summaries.
- **Service fingerprints:** HTTP status/Server/title parsing with entity decoding, RTSP status/Server parsing, passive banner sanitization (SSH/FTP/VNC, binary rejection), summary and TLS expiry-day math, and live loopback HTTP, RTSP and passive-banner probes.
- **Network tools:** host/server validation, ping statistics parsing (success, duplicates, total loss), ping/traceroute arguments, DNS arguments and answer deduplication, subnet calculations (`/0`, `/24`, `/31`, `/32`, dotted masks and invalid input) and a live loopback TCP probe.
- **iperf3:** binary resolution order (custom path, directory custom path, custom/default environment variable, PATH and fallback folders, broken paths, invalid variable names, non-executable files), version parsing, settings defaults/persistence and blank-variable fallback, typical scenario presets (every client/server preset's field changes, stale-option reset, preserved connection/auth context, argument output, view-model selection tracking, reset and disabled-while-running behavior), complete client and server argument generation (every supported flag, TCP/UDP-specific gating, authentication password routed through `IPERF3_PASSWORD`), input validation errors, output parsing (TCP, UDP, byte-per-second report formats, parallel `[SUM]` rows, bidirectional role rows, timestamps/title prefixes, `--get-server-output`, multi-test server output, error extraction), streaming-process output and environment delivery, view-model missing-binary/version/validation paths, and a live loopback client + persistent server test that is skipped when iperf3 is not installed.
- **Watch mode:** interval mapping/persistence, change-summary filtering (appeared devices, new ports on previously seen devices, local Mac ignored, no baseline → no alerts) and watch settings persistence with injectable notification authorization.
- **Device history:** new/returning/known classification, added-port detection, subnet-scoped offline list, history-size cap, forgetting records and `UserDefaults` round-trip.
- **LAN export:** RFC 4180 CSV escaping, BOM/header layout, IP ordering, JSON snapshot fields and ISO-8601 round-trip decoding.
- **Throughput:** 32-bit counter wrap/reset handling, multi-interface rate aggregation and `NetworkThroughputMonitor` baseline, history-limit and pause re-baselining behaviour; byte-rate formatting.
- **Device actions:** Wake-on-LAN magic-packet construction and MAC normalization (colon, dash, dotted and bare hex; rejecting multicast/all-zero addresses), broadcast target selection, web/file-share URL selection and summary generation.

---

## Permissions

Retilium does not use App Sandbox because network diagnostics need raw sockets, non-blocking connections and ARP neighbour visibility. macOS prompts only when a feature requires access:

| Permission | Trigger | Purpose |
| --- | --- | --- |
| Local Network | First LAN scan / Bonjour browse | Discover LAN devices, ports and Bonjour services (`NSLocalNetworkUsageDescription`) |
| Bluetooth | First visit to the Bluetooth page | BLE advertisement scanning and RSSI (`NSBluetoothAlwaysUsageDescription`) |
| Location | First visit to the Wi-Fi page | Read SSID/BSSID and nearby network names (`NSLocationWhenInUseUsageDescription`) |
| Administrator | Clicking “All Processes” on the Ports page | Run `/usr/sbin/lsof` once as root for system daemons; no resident component is installed |

### Live permission synchronization
System permissions are requested lazily on the page that needs them, but their state is never cached from that first attempt:

- **Location (Wi-Fi):** `WiFiViewModel` uses a `CLLocationManagerDelegate` and also re-reads `authorizationStatus` whenever the app becomes active. A scan requested while authorization is undecided waits for the prompt and starts automatically once allowed; a scan blocked by missing Location access is re-run automatically after access is granted, and stale permission notices are cleared.
- **Bluetooth:** `BluetoothScanner` re-reads `CBManager.authorization` on app activation, when the Bluetooth page appears, and on delayed rechecks. A manager stuck in `.unauthorized` after access was granted in System Settings is recreated, and a pending scan resumes once the controller is powered on.
- **Local Network (LAN):** `LocalNetworkMonitor` keeps a lightweight `NWBrowser` alive to infer the macOS 15+ decision (`.ready` = allowed, DNS `PolicyDenied` / `EPERM` = denied). The LAN page shows a permission banner with Open System Settings and Re-check actions when denied; returning from System Settings re-checks automatically and re-runs a blocked scan after access is granted.
- **Activation hook:** `RootView` listens for `NSApplication.didBecomeActiveNotification` and resynchronizes all three permission-backed models, so changes made in System Settings apply immediately without relaunching.
- **Localized prompts:** usage descriptions are localized in `en.lproj/InfoPlist.strings` and `zh-Hans.lproj/InfoPlist.strings`, so system permission prompts follow the macOS language.

### Bonjour service allowlist
macOS 15+ validates DNS-SD browse requests against `NSBonjourServices` in `Info.plist`. Retilium ships with 110+ common service types (AirPlay, RAOP, Companion Link, HomeKit, Matter, Miot, SMB, AFP, IPP, AirPrint, Google Cast, Spotify Connect, Sonos, Plex, printers, NAS, smart home, remote desktop and more), plus `_services._dns-sd._udp` and `_dns-sd._udp`, which the meta-query path requires on current macOS releases.

If you encounter a private service type outside the list, add it to the `NSBonjourServices` array in `../Retilium/Resources/Info.plist` and rebuild. Types not on the allowlist are rejected by the system and skipped silently; ICMP/ARP/TCP discovery is unaffected.

> **Developer note:** macOS `mDNSResponder` caches `NSBonjourServices` trust information per app path/signature. If Bonjour still appears blocked after editing `Info.plist`, copy the app to a new path or change the Bundle ID for testing. Normal installations in `/Applications` are not affected.

---

## Privacy

- **Local only:** no analytics, telemetry, crash reporting or cloud services. Retilium never looks up your public IP address and has no online speed test; live throughput is calculated solely from local interface byte counters.
- **Offline databases:** the OUI vendor registry (`oui.bin`) and Apple model identifier table (`apple-models.bin`) are bundled with the app. Both are compact, read-only mapped tables generated locally from the JSON sources under `Scripts/`; no network lookup or runtime JSON parse is needed.
- **Network activity is user-initiated:** traffic only happens when you run a diagnostic — LAN probes (ICMP, TCP, Bonjour, reverse DNS, NetBIOS, IPv6), ping/traceroute/DNS/TCP checks, an iperf3 test you start, or opening the repository/license links from the About window.
- **No background privilege:** the optional Administrator port scan runs a single `lsof` request through the system authorization dialog. No helper tool, launch agent or daemon is installed, and Retilium does not keep anything running after you quit.

---

## Architecture

```
Retilium/
├── App/
│   ├── RetiliumApp.swift          # @main, window + Settings scenes, app/network menu commands, FD limit boost
│   ├── AboutWindowController.swift # Custom About window presenter (single window, app-menu entry)
│   ├── AppSection.swift           # Sidebar navigation definition
│   ├── AppSettings.swift          # Language / appearance / menu bar / iperf3 preferences and AppKit appearance
│   ├── Localization.swift         # Runtime `L(zh, en)` helper and language resolution
│   ├── MenuBarStatus.swift        # Menu bar extra: live rates, sampling toggle, network summary, open/quit actions
│   ├── MenuBarLabelRenderer.swift # Fixed-size menu bar label drawing (side by side / stacked / icon only)
│   ├── RetiliumIntents.swift      # App Intents + AppShortcutsProvider for Shortcuts / Spotlight
│   └── RootView.swift             # NavigationSplitView, shared models, Quick Look preview
├── Models/
│   ├── NetworkModels.swift        # IPv4 helpers, interfaces/subnets, devices, Bonjour, kind inference
│   ├── PortModels.swift           # Port catalog, local port entries, scan presets, list parser
│   ├── WirelessModels.swift       # Wi-Fi, BLE devices, signal quality, Bluetooth catalog
│   └── SystemModels.swift         # Hardware/software snapshots and formatters
├── Services/
│   ├── NetworkInfoService.swift   # getifaddrs / SystemConfiguration / route / scutil
│   ├── ICMPPinger.swift           # Unprivileged datagram ICMP sweep
│   ├── ARPService.swift           # Kernel neighbour table + UDP ARP priming
│   ├── PortScanner.swift          # Single-thread poll event-loop non-blocking scanner
│   ├── BonjourDiscovery.swift     # DNS-SD meta-query → browse → resolve → address lookup
│   ├── OUIStore.swift             # Offline OUI vendor lookup
│   ├── DeviceHistory.swift        # Known-device history, change markers, offline list and persistence
│   ├── LANChangeNotifier.swift    # Watch-mode intervals, change summaries and local notifications
│   ├── LANExporter.swift          # CSV / JSON export documents for LAN results
│   ├── ScanSnapshotStore.swift    # Saved LAN scan snapshots (JSON files) + snapshot diffing
│   ├── LANScanner.swift           # Multi-channel orchestration, progress, merging
│   ├── ReverseDNSService.swift    # Concurrent PTR hostname lookups (bounded worker pool + deadline)
│   ├── NetBIOSService.swift       # UDP/137 NBSTAT queries for SMB name & workgroup
│   ├── IPv6Discovery.swift        # ICMPv6 probe, NDP cache read, AAAA lookup, IPv6 attribution
│   ├── DeviceIdentification.swift # Apple model identifier → marketing name, Bonjour TXT model hints
│   ├── DeviceActions.swift        # Device quick-action links + Wake-on-LAN magic packet sender
│   ├── NetworkThroughput.swift    # getifaddrs interface counters + live throughput monitor
│   ├── NetworkToolsService.swift  # Ping/traceroute/DNS parsers, TCP port probe, subnet calculator
│   ├── Iperf3Service.swift        # iperf3 binary resolver, client/server command builder, output parser
│   ├── Iperf3Presets.swift        # Typical client/server scenario presets (fills fields + advanced options)
│   ├── ServiceFingerprintService.swift # Banner/HTTP/TLS certificate fingerprinting for open ports
│   ├── WirelessAnalysis.swift     # Wi-Fi channel occupancy/recommendations + roaming events
│   ├── LocalPortService.swift     # lsof parsing (user / admin)
│   ├── PortChanges.swift          # Process grouping + before/after port diff
│   ├── QuickActionsService.swift  # Headless network status + quick LAN scan for App Intents
│   ├── WiFiService.swift          # CoreWLAN wrapper
│   ├── BluetoothScanner.swift     # CoreBluetooth BLE scanner (lazy central, live authorization sync)
│   ├── LocalNetworkPermission.swift # NWBrowser-based Local Network authorization monitor
│   ├── SystemInfoService.swift    # system_profiler + sysctl + network info
│   ├── ReportBuilder.swift        # Self-contained HTML diagnostics report
│   └── ProcessRunner.swift        # Async + streaming subprocess runner, sysctl, FD limit helpers
├── ViewModels/
│   ├── LANScannerViewModel.swift  # Scan lifecycle, filtering/sorting, deep port scans
│   ├── LocalPortsViewModel.swift  # Port list, scope switch, filters
│   ├── WiFiViewModel.swift        # Polling, RSSI history, nearby scan
│   ├── NetworkToolsViewModel.swift # Diagnostic tools state and runners
│   ├── Iperf3ViewModel.swift      # Managed iperf3 client/server lifecycle, live output and summaries
│   └── SystemInfoViewModel.swift
├── Views/
│   ├── SidebarView.swift
│   ├── DashboardView.swift
│   ├── LANScannerView.swift
│   ├── DeviceInspectorView.swift
│   ├── LocalPortsView.swift
│   ├── WiFiView.swift
│   ├── BluetoothView.swift
│   ├── NetworkToolsView.swift
│   ├── Iperf3ToolView.swift       # iperf3 client/server forms, advanced options, summary and live output
│   ├── SnapshotCompareView.swift  # Sheet for comparing two saved snapshots
│   ├── SystemInfoView.swift
│   ├── SettingsView.swift         # Settings window (language, appearance, iperf3 binary path)
│   ├── AboutView.swift            # About window: icon, version, repository and MIT license links
│   └── Components/                # Theme, cards, buttons, signal gauges, radar, sparkline
└── Resources/
    ├── Assets.xcassets            # App icon and accent color
    ├── Info.plist                 # Usage descriptions, Bonjour allowlist, minimum OS
    ├── en.lproj/InfoPlist.strings # English permission usage descriptions
    ├── zh-Hans.lproj/InfoPlist.strings # Chinese permission usage descriptions
    ├── oui.bin                    # IEEE MA-L vendor database (~40k prefixes), memory-mapped
    └── apple-models.bin           # Apple model identifiers → marketing names (SOFA data, 600+ entries), memory-mapped
RetiliumTests/
├── RetiliumCoreTests.swift        # Parsers, models, report generation
├── RetiliumIntegrationTests.swift # Live socket/system probes + merge logic
├── NetworkToolsTests.swift        # Tool parsers, subnet calculator, live TCP probe
├── ServiceFingerprintTests.swift  # Fingerprint parsers + live HTTP/banner probes
├── WirelessAnalysisTests.swift    # Channel analysis + roaming event tests
├── BluetoothEnhancementTests.swift # BLE aliases, filters, RSSI history
├── PortEnhancementTests.swift     # Process grouping + port diff tests
├── QuickActionsTests.swift        # App Intent dialog formatting + live status
├── SnapshotTests.swift            # Snapshot store + diff + view-model persistence
└── Iperf3Tests.swift              # iperf3 resolver, commands, parser, settings, live client/server
Scripts/
├── make_icon.swift                # CoreGraphics-rendered 1024px app icon
├── make_offline_dbs.py            # Builds oui.bin / apple-models.bin from the JSON sources below
├── oui.json                       # Editable IEEE MA-L source data (input to make_offline_dbs.py)
├── apple-models.json              # Editable Apple model identifier source data (input to make_offline_dbs.py)
└── package_release.sh             # Release build, signature check and dist packaging
```

### Concurrency model (Swift 6)
- UI and view models are `@MainActor @Observable`.
- All blocking probes (subprocesses, the ICMP `poll` loop, the port-scan event loop, the DNS-SD queue) run off the main thread and off the cooperative thread pool.
- Port scanning uses a thread-safe `ScanCancellation` token; cancellation closes all in-flight sockets within roughly 20 ms.
- CoreBluetooth delegate callbacks are `nonisolated` and hop synchronously onto the main actor with `MainActor.assumeIsolated` after confirming the main-queue context, satisfying the Objective-C protocols under strict concurrency checking.
- On launch, `setrlimit(RLIMIT_NOFILE)` raises the soft descriptor limit up to the hard limit (capped at 65,536) to support hundreds of concurrent connections.
- The sidebar uses a native `List` (`.sidebar` style) with `safeAreaInset` for the pinned status card; every detail screen is pinned to the available height with `pinnedToAvailableSize()` (`GeometryReader`) so tall panels cannot push the split-view layout beyond the visible window.

---

## Design Notes

- Calm, native surfaces: opaque card backgrounds with hairline borders, no backdrop materials, shadows or background gradients. Status hero panels are solid and appearance-aware: deep slate in dark mode, and a soft mint-tinted light panel with dark text in light mode, so they no longer read as a black block on a light page. This keeps scrolling smooth and avoids a flashy look.
- Layout: every screen keeps a fixed operation panel at the top (title, primary actions, filters; the LAN page also folds its summary counts into the control row) with the content scrolling beneath it. List filters (LAN/Local Ports search bars, Wi-Fi band filter, Bluetooth toggles) stay pinned while the list scrolls. The LAN, Local Ports, Wi-Fi and Bluetooth screens share a floating overlay details sidebar over the trailing edge (fast 0.16 s slide, toggled from the native toolbar sidebar button or by selecting an item, dismissed by clicking blank space outside the panel) that leaves the main column width untouched.
- Periodic polling and BLE flushes are deduplicated: unchanged readings are not published, the raw advertisement counter is only published on flush, and per-row lookups such as process icons are cached (bounded to 128 entries).
- Memory is kept lean without changing features: the ~40k-entry OUI registry and Apple model table are memory-mapped binary tables searched in place instead of decoded Swift dictionaries; LAN scan targets keep only numeric addresses and allocate text strings only for open ports; menu bar titles are cached per rendered value; overlapping network-info loads are coalesced so `/sbin/route` and `/usr/sbin/scutil` run once; and periodic Wi-Fi / throughput updates skip identical values.
- Scan accuracy & speed: ARP/ICMP-gated TCP targeting avoids probing every port of offline hosts (with safe fallbacks); Bonjour runs in parallel with ICMP/TCP while reverse DNS, NetBIOS and ICMPv6 enrichment overlap the remaining Bonjour window; NetBIOS uses one UDP socket for all hosts; ICMP sweeps match sequences correctly, exit early when all hosts reply and resend unanswered hosts with pacing; IPv6 replies are parsed in place and trigger NDP resolution; DNS workers stop at their deadline; and service fingerprints probe 16 ports at a time with RTSP support.
- Signal, port and PID values use monospaced digits to avoid layout jitter; port numbers and PIDs are rendered with `Text(verbatim:)` to avoid thousands separators.
- Scanning shows a lightweight radar sweep and phased progress (ICMP / ARP / TCP / Bonjour / enrichment: reverse DNS, SMB, IPv6); the radar is rendered only while a scan is actually running. Completed scans show an interactive device grid, with clear empty states and next actions when no data is available.
- Key actions have `.help` tooltips and shortcuts (`⌘R` rescan/refresh, `⇧⌘P` Quick Look report, `⇧⌘R` refresh system info).
- Bluetooth and Location permissions are requested only on their respective pages; launch does not prompt for Bluetooth or Location. Permission state is synchronized live on app activation so approvals made in System Settings take effect immediately, and permission-blocked scans resume or re-run automatically.

---

## Known Limitations

- **Apple Silicon only:** `ARCHS = arm64`; no x86_64 build.
- **Bluetooth:** BLE only; classic Bluetooth devices (such as older headphones) do not appear and their RSSI cannot be read.
- **Wi-Fi:** SSID/BSSID and nearby names depend on Location access. Without it, RSSI, noise, channel and rate remain available with guidance in the UI. Granting access in System Settings is picked up when the app becomes active and the nearby scan resumes automatically.
- **Local Network:** macOS does not expose a direct authorization query; Retilium infers denial from `NWBrowser` state and re-checks on app activation. If a scan runs before the system prompt is answered, it re-runs automatically once access is granted.
- **Local ports:** the default scope covers only processes visible to the current user. System daemons require the admin mode, which prompts for authorization again on each refresh.
- **LAN scanning:**
  - Subnets with more than 4094 hosts (larger than `/20`) are rejected with a prompt to choose another interface.
  - If a target firewall drops every probe, an all-ports (65,535) scan waits for timeouts; it can be cancelled at any time.
  - Historical ARP entries can appear online until they expire; rescanning reduces stale results.
  - Vendor names come from the offline IEEE OUI registry; randomized MACs and unregistered prefixes show as unknown.
- **Bonjour:** restricted by the `NSBonjourServices` allowlist; private service types outside the list are rejected by the system and skipped silently.
- **iperf3:**
  - iperf3 is third-party software (BSD license) and is **not bundled, downloaded, or updated** by Retilium. Without an installed binary the tool card explains how to provide one and disables the Start buttons; tests that need the binary are skipped automatically.
  - Resolution only runs when the tool page appears or its settings change, so shell environment changes made after launch require relaunching Retilium (or using a custom path). A GUI-launched app usually does not inherit Homebrew's shell environment, which is why PATH/common-folder probing is included.
  - Summary parsing reads standard iperf3 text output; future iperf3 output-format changes may require parser updates. JSON/logfile output modes are intentionally not exposed because they conflict with the live plain-text stream.
  - Authentication needs an OpenSSL-enabled iperf3 build; the password is held in memory for the session and passed via `IPERF3_PASSWORD` (older iperf3 builds without authentication flags will report an error in the output panel).
  - Server mode depends on macOS firewall settings and network reachability; other devices must be able to reach the selected port. The server is foreground-only and stops when Retilium quits or the page's model is released.
- **In-app language:** affects Retilium's own UI, custom menus and HTML report. System-provided permission prompts and standard AppKit menus follow the macOS system language.
- **Signing:** local builds are ad-hoc signed and not notarized; use a Developer ID and notarization for public distribution.

---

© 2026 0x574859 · Released under the [MIT License](../LICENSE).
