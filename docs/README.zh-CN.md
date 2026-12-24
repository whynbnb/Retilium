# Retilium 详细文档

[English](README.md) · **简体中文** · [返回 README](../README.zh-CN.md)

<p align="center">
  <img src="icon.png" width="130" alt="Retilium 应用图标">
</p>

<p align="center">
  <strong>macOS 专属的网络信息获取与局域网扫描工具</strong><br>
  Apple Silicon（arm64） · macOS 15+ · Swift 6 · SwiftUI
</p>

Retilium 把本机网络信息、局域网设备发现、端口占用排查与无线信号监测集中在一个原生、快速、视觉统一的 macOS 应用里。所有扫描都在本机完成，不上传任何数据。

- Bundle ID：`me.whynbnb.Retilium`
- 版本：`v1.0`
- 仓库地址：<https://github.com/whynbnb/Retilium>
- 开源许可：[MIT](../LICENSE)
- 发布构建：运行 `./Scripts/package_release.sh` 生成 `../dist/Retilium.app` 与 `../dist/Retilium-1.0-arm64.zip`（构建产物已加入 `.gitignore`，不随仓库提交）
- 系统要求：Apple Silicon（arm64）、macOS 15.0+、Swift 6、Xcode 16+（已在 Xcode 27.3 / Swift 6.4.4 验证）

---

## 功能

### 1. 网络概览（Dashboard）
- 本机 IP 大号展示，一键复制；默认网关、DNS、子网、Wi-Fi 状态实时呈现。
- 四张状态卡片：Wi-Fi 信号（含实时趋势）、局域网设备、本机端口占用、低功耗蓝牙设备。
- Apple Silicon 系统摘要条：机型、芯片、CPU / GPU 核心、内存、存储与运行时间。
- **实时流量**：概览顶部区域每秒采样一次非回环网卡的字节计数（`getifaddrs` / `AF_LINK`），显示当前下行 / 上行速率与最近 40 秒的双线趋势图。不需要额外权限，自动排除回环接口，并正确处理 32 位计数器回绕与网卡重置。
- **Quick Look 网络诊断报告**：生成自包含 HTML 报告（内联样式、无外部资源），通过系统 Quick Look 面板直接预览（`⇧⌘P`）；报告包含网络、设备、端口、Wi-Fi、BLE、硬件与软件信息。

### 2. 局域网扫描（核心功能）
- **多通道并发发现**，约 2–3 秒完成一个 `/24` 子网的均衡扫描：
  - **ARP 主动预热**：向子网内主机发送 UDP 数据报触发内核 ARP 解析，再读取内核邻居表（`sysctl NET_RT_FLAGS`；失败时回退到 `arp -an`，兼容新旧两种输出格式）。不响应 ICMP、没有常见端口的静默设备也能被发现，并获得 MAC 与厂商。
  - **ICMP Echo 扫描**：单个非阻塞 `SOCK_DGRAM` ICMP Socket + `poll(2)`，分窗口发送，并在超时前按节奏重发未响应主机，测量真实往返延迟。应答按 ICMP Echo 序列号 + 源地址匹配（非特权 ping 套接字的标识符会被内核重写），所有主机都回复后提前结束。
  - **TCP 端口探测**：单线程事件循环驱动数百路非阻塞 `connect()`（`poll(2)` + `SO_ERROR`），同时发现存活主机与开放端口，并将 `EINTR` / `EALREADY` / `EWOULDBLOCK` 视为仍在连接而非关闭。ARP 预热与 ICMP 扫描后，探测范围收窄到 ARP / ICMP 确认存活的主机、网关与本机地址（邻居表为空或不可用时回退到完整子网探测，并对较晚确认的主机补扫一次），避免稀疏 `/24` 网络在离线地址的每个端口上等待超时。
  - **Bonjour / mDNS 解析**：通过 DNS-SD 枚举 `_services._dns-sd._udp`，逐个浏览服务类型，并额外直接浏览常见类型（AirPlay、RAOP、Companion Link、SMB、AFP、IPP、Google Cast、HAP、Matter 等），让漏掉元查询的设备也能更快被发现；按接口解析 SRV/TXT 与 IPv4 地址，补全设备友好名称（如 `白彬的iPad`、`Homelab`、`xiaomi-gateway-hub1-8203`）、mDNS 主机名、AirPlay / SMB / 打印 / HomeKit 等服务，以及用于设备型号识别的 TXT 字段（`model=Mac16,10`、`md=…`、`ty=…`）。未解析出 A 记录的服务仍会按 SRV 主机名归属到已知设备。
  - **反向 DNS（DNS 名称）**：对每台已发现设备都通过系统解析器查询 PTR 记录，把路由器 DHCP 表中登记的设备名（如 `oneplus-pad-pro`、`nx712j`、`xiaomi-15`、`ipad`、`debian`、`desktop-ai040fc`）显示在卡片、搜索、报告与详情中；这些名称单独记录为 **DNS 名称**，当 Bonjour 与本机主机名都未提供主主机名时也会用它补全。以 IP 自身作为占位符的应答会被忽略；最多 32 个工作线程并发查询，并按扫描模式设置硬超时，因此 DNS 无响应也不会拖慢扫描或丢失设备；到期后工作线程不再领取新主机，不会把残余查询拖进下一次扫描。
  - **SMB / NetBIOS 身份**：通过一个共享 UDP 套接字向每台已发现主机发送 UDP/137 NBSTAT（节点状态）查询，并在 `poll(2)` 循环中收集应答直至所有主机回复或到达期限，解析得到 **SMB 名称**（服务器服务 0x20 或工作站 0x00）与 **SMB 域**（工作组 / 域组 0x1E）。单个套接字在一个超时窗口内覆盖全部主机，不会因为工作槽位被慢主机占用而漏查后续主机。
  - **IPv6 地址**：使用非特权 `SOCK_DGRAM` ICMPv6 套接字向全节点组播地址 `ff02::1` 以及由已知 MAC 推导的 EUI-64 链路本地地址发送 Echo 请求，再结合内核 NDP 邻居缓存（`NET_RT_FLAGS` + `RTF_LLINFO`）与系统解析器的 AAAA 应答（mDNS `.local` 名称与 DNS PTR 名称，并按扫描接口过滤作用域）。每个链路本地应答者还会收到一个单播 Echo，促使内核将其链路层地址解析进 NDP 缓存，从而让隐私 / 随机 IPv6 地址也能按 MAC 归属到设备；应答直接原地解析，不复制接收缓冲区。地址分为 **IPv6 本地链路**（`fe80::/10`）与 **IPv6 全局**（全球单播与 ULA），在详情侧边栏展示并在报告中摘要显示。
  - **设备型号识别**：将 Bonjour TXT 记录（`_airplay._tcp`、`_raop._tcp`、`_device-info._tcp` 等）中的 Apple 型号标识离线映射到内置的 600+ 条紧凑标识表（`apple-models.bin`），例如 `Mac16,10` → “Mac mini (M4, 2024)”；本机使用 `hw.model`，其他设备回退到广播的 `md` / `ty` / `product` / `usb_MDL` 字段。
- **包含本机**：这台 Mac 在当前扫描子网内的 IPv4 地址（例如以太网与 Wi-Fi 同处一个子网时会同时列出）会像其他主机一样被探测，并带有“本机”标记、接口名称（`以太网 (en0)`）、接口 MAC / 厂商与本机 Bonjour 主机名，且不会被推断为网关。带记忆的 **包含本机** 勾选项（默认勾选，持久化为 `settings.lan.includeLocal`）可即时显示或隐藏本机条目而无需重新扫描；取消勾选后列表与计数只保留远程设备。
- **离线 OUI 厂商库**：内置 IEEE MA-L 数据库（约 4 万个前缀），无需联网即可识别 MAC 厂商。
- **三种扫描模式**：极速（约 1–2 秒）/ 均衡（约 2–3 秒，推荐）/ 深度（约 3–5 秒，更多探测端口）。
- **设备卡片**：自动推断设备类型（路由器、电脑、手机、平板、打印机、电视、音箱、NAS、智能家居），显示名称、IP、厂商/MAC、延迟、开放端口、Bonjour 服务与发现方式；本机条目额外显示“本机”标记与接口名（`en0`、`en1` 等）。
- **快捷操作与网络唤醒**：在设备卡片 / 列表行右键（或使用详情侧边栏的“快捷操作”卡片）可以复制 IP、MAC 或纯文本设备摘要，打开检测到的 Web 界面（常见端口上的 `http` / `https`）或文件共享（`smb://` / `afp://`），复制 `ssh` 命令，或向设备 MAC 发送 Wake-on-LAN 魔术包（UDP 9 端口，同时发往受限广播、子网定向广播与设备单播地址）。网络唤醒仅对拥有有效 MAC 的非本机设备提供，不需要额外权限。
- **自定义名称与清除结果**：详情侧边栏标题旁的铅笔按钮可编辑设备显示名称；别名会持久化（`settings.lan.aliases`，按 MAC 或 IP 索引），在卡片、列表、概览、搜索与报告中优先于所有自动识别的名称，也可一键恢复默认名称。顶部的 **清除结果** 按钮会清空当前扫描结果与选中状态，但保留自定义名称、视图选项与“包含本机”偏好。
- **服务指纹识别（按需）**：详情侧边栏可并行探测设备的全部开放端口（16 路有界并发，并跳过 SMB / NetBIOS / 打印等非文本端口），识别主动发送横幅的协议（SSH、FTP、SMTP、VNC 等）、Web 端口上的 HTTP 状态行 / `Server` 响应头 / HTML `<title>`（覆盖 Home Assistant、Plex、Portainer、Ollama、WinRM 等常见备用端口）、摄像头 / NVR 的 RTSP 状态行与 `Server`（在 554 / 8554 上发送 `OPTIONS`）；对于 TLS 端口会读取对端证书（主体 CN、签发者 CN、到期时间），不会因自签名证书而失败（覆盖 IMAPS、SMTPS、LDAPS、Docker TLS 等常见 TLS 端口）。证书会标记为有效、30 天内到期或已过期。指纹保存在设备条目上，下次局域网扫描时重置，并包含在 JSON 导出中。
- **自动监测与本地通知**：筛选栏中的 **自动监测** 菜单可启用定时重新扫描（每 30 秒 / 每 1 分钟 / 每 5 分钟，`settings.lan.autoScan` / `settings.lan.autoScanInterval`），并可选择在新设备出现或开放端口变化时发送本地通知（`settings.lan.notifyChanges`）。通知权限只在启用监测时按需申请；正在扫描或本地网络权限被拒绝时会跳过该轮，应用启动后的第一次扫描不会触发变化通知。
- **扫描快照与对比**：通过“导出”菜单可以把当前可见的扫描结果保存为快照（JSON 文件位于 `~/Library/Application Support/Retilium/Snapshots`，最多保留最新 20 个）。“对比历史快照…”会打开对比面板，按 MAC（无 MAC 时按 IP）比较任意两次快照：汇总卡片显示新增、消失、变化与未变化的设备数量；分区列出新增 / 消失的设备及其端口，以及每台设备的具体变化（名称、IP、厂商变化与新增 / 移除的端口）；同一面板中也可以删除已保存的快照。
- **已知设备历史**：每次完成的扫描都会与本地历史记录（`settings.lan.history`，按 MAC 或 IP 索引）对比。卡片与列表会标记 **新设备** 以及缺席一次扫描后 **重新上线** 的设备；详情侧边栏新增首次 / 最近发现时间、累计发现次数与本次新增端口；同一子网内出现但本次未发现的历史设备会显示在紧凑的离线列表中，支持逐条移除或清空历史记录。
- **导出**：顶部的 **导出** 菜单可将当前筛选后的设备列表（按 IP 排序）保存为 CSV 表格（UTF-8 BOM、RFC 4180 引号转义）或 JSON 快照，包含扫描与接口元数据以及每台设备的全部字段：自定义名称、MAC / 厂商、设备类型、型号识别、主机名 / DNS / mDNS / SMB 名称、延迟、开放端口、Bonjour 服务与 TXT 记录、IPv6 地址、发现方式与最近发现时间。
- 支持搜索、仅看有开放端口的设备、按 IP / 名称 / 端口数 / 延迟排序。
- 顶部提供 **卡片 / 列表模式切换**，每个页面独立记忆选择（`settings.viewMode.lan`）。
- **设备详情侧边栏**：基本信息、Bonjour 服务与全部 TXT 记录、开放端口；支持 **端口深度扫描**。详细信息还包括 IP 类型（私有 / 链路本地 / CGNAT / 公网）、MAC 类型（全局唯一 / 本地管理随机 MAC）、OUI 前缀、设备型号、mDNS 名称、DNS（PTR）名称、SMB 名称与域、IPv6 本地链路与全局地址、扫描子网、最近发现时间，以及 ICMP Echo、TCP 握手与最佳延迟的分项测算。详情以右侧浮动侧边栏形式快速滑出（可通过窗口工具栏的侧栏按钮或点击设备卡片展开/隐藏），显示或隐藏都不会改变设备网格与操作面板的宽度：
  - 常用 64 端口、`1–1024`、`1–10000`、全部 `1–65535`、自定义（如 `80,443,8000-8100`）。
  - 可随时取消；新发现的端口合并回设备列表。
- 自动忽略回环、隧道、点对点接口以及超过 4094 台主机的超大子网（提示切换 `/20` 或更小子网）。
- 扫描过程中即可看到进度、阶段信息与实时设备数；切换接口或取消扫描都有明确反馈。

### 3. 本机端口占用
- 通过系统自带 `lsof -nP -iTCP -iUDP -sTCP:LISTEN -FpRcLPfnT` 枚举 **TCP LISTEN** 与已绑定的 **UDP** 端口；已建立连接的 TCP 会话在 `lsof` 源头即被过滤，解析器也会排除已连接（`local->remote`）的套接字。
- 显示端口、协议、进程名与图标、可执行文件路径、PID、用户、绑定地址（IPv4 / IPv6 聚合）与常见服务名。
- 支持搜索、TCP/UDP 筛选；右键可复制端口 / PID / 完整信息、在访达中显示可执行文件、打开“活动监视器”。
- **端口详情侧边栏**：点击任意一行（或工具栏侧栏按钮）打开右侧浮动侧边栏，查看进程、可执行文件路径、用户、PID、识别服务、扫描范围与全部绑定地址，并提供复制、访达显示与活动监视器等操作；还会显示套接字状态（TCP LISTEN / UDP 已绑定）、绑定范围（所有接口 / 仅本机回环 / 指定地址）、地址族（IPv4 / IPv6）、文件描述符、父进程、启动时间与 App Bundle ID，每条地址附带地址族与可达范围说明。侧边栏展开时端口表格保持原有宽度。
- 顶部提供 **卡片 / 列表模式切换**（默认列表，卡片模式以网格展示端口卡片），选择保存在 `settings.viewMode.ports`。
- **按进程分组**：筛选栏中带记忆的勾选项（`settings.ports.groupByProcess`）会把同一 PID 的所有监听 / 绑定端口合并为一张卡片，按端口数量排序，显示进程图标、路径、用户、TCP / UDP 数量与各端口行；点击任意行仍会打开详情侧边栏。
- **变化对比**：同一权限范围内的每次刷新都会按“协议 + 端口 + PID”与上一次扫描比较。可关闭的横幅会汇总新增与关闭的端口，新增的行 / 卡片带有“新增”标记；在“当前用户”和“全部进程”之间切换时会重置基线，避免产生大量无意义的变化提示。
- **两种范围**：
  - 当前用户：无需授权，覆盖当前用户可见的进程。
  - 全部进程：通过系统标准授权对话框以管理员权限运行一次 `lsof`，结束后立即退出；不安装任何后台服务或特权助手。

### 4. Wi-Fi 信号
- CoreWLAN 实时读取：SSID、BSSID、RSSI、噪声、SNR、信道、频段（2.4 / 5 / 6 GHz）、带宽（20–160 MHz）、PHY 模式（Wi-Fi 4/5/6/7）、协商速率、安全类型、地区代码。
- 每秒刷新，最近 48 个采样绘制实时 RSSI 趋势曲线。
- **扫描附近网络**：SSID、BSSID、RSSI、信道/频段/带宽、PHY、安全类型；按信号强度排序，可按频段筛选，标记当前已连接网络。
- **信道分析**：扫描附近网络后估算各信道与频段的占用情况（包含更宽信道的重叠范围：2.4 GHz 按频率重叠计算干扰，5 / 6 GHz 按标准信道块宽度计算），并为每个频段推荐最空闲信道（2.4 GHz 的 1 / 6 / 11，以及标准 5 GHz 与 6 GHz 信道），同时标记当前信道是否为推荐信道。
- **漫游记录**：监测期间每次 BSSID 变化都会记录时间、切换前后的 SSID 与 BSSID 以及 RSSI；最近记录显示在紧凑卡片中，并可一键清空。
- **网络详情侧边栏**：点击任意附近网络卡片（或工具栏侧栏按钮）打开右侧浮动侧边栏，查看 SSID、BSSID、信道、频段、带宽、PHY 模式、安全类型、连接状态，以及 RSSI、噪声、SNR 与相对信号强度条。
- 附近网络支持顶部 **卡片 / 列表模式切换**，选择保存在 `settings.viewMode.wifi`。
- 位置权限引导：未授权 / 被拒绝时给出清晰说明与系统设置入口；授权状态实时更新（代理回调 + 回到前台复查），授权前发起的扫描会在允许后自动开始，受阻的扫描会在授权后自动重扫。即使没有位置权限，RSSI、信道与速率仍可正常显示。
- 更精确的信息：当前连接面板显示网卡 MAC、发射功率（mW 与 dBm）、接口模式、支持信道数与信道中心频率；附近网络详情补充中心频率（MHz）、接入点厂商（BSSID OUI）、地区代码、信标间隔、基础结构 / IBSS 模式、噪声与 SNR。

### 5. 蓝牙信号扫描
- CoreBluetooth 持续监听附近 **低功耗蓝牙（BLE）** 广播（`AllowDuplicates` 实时刷新 RSSI）。
- 显示名称（或“未命名设备”）、厂商（Company Identifier）、厂商数据、服务 UUID（常见 16-bit 服务映射为中文名）、RSSI、信号质量条、可连接标记、广播次数、最近出现时间，以及根据 TX Power 估算的粗略距离。
- 支持隐藏未命名设备、仅看可连接设备，以及按厂商与广播服务筛选；约每 0.5 秒合并刷新一次 UI，避免密集广播造成频繁重绘。
- **单设备 RSSI 趋势**：扫描器为每台设备保留滚动信号历史（约每秒 1 个样本，最多保留最近 60 个），在详情侧边栏以曲线与最小–最大范围展示。
- **自定义设备名称**：详情标题旁的铅笔按钮可设置并记住设备名称（持久化在 `settings.bluetooth.names`，按设备 UUID 索引），在卡片、列表与侧边栏中优先于广播名称显示，也可恢复为广播名称；重命名后的设备视为已命名，不再被“隐藏未命名”过滤。
- **设备详情侧边栏**：点击任意 BLE 卡片（或工具栏侧栏按钮）打开右侧浮动侧边栏，查看实时标识符、广播本地名、厂商 / 厂商 ID、当前 / 平均 / 最低 / 最高 RSSI、信号质量、TX Power、估算距离、首次 / 最近发现时间、广播次数、平均广播速率与间隔、广播与请求服务 UUID、服务数据以及厂商数据（完整十六进制与去掉厂商 ID 后的负载数据）。
- 顶部提供 **卡片 / 列表模式切换**，选择保存在 `settings.viewMode.bluetooth`。
- 蓝牙关闭 / 未授权 / 不支持 / 正在重置等状态有独立引导页；应用回到前台时会重新同步授权状态，若已在系统设置中开启蓝牙但控制器仍停留在未授权状态，会自动重建控制器并继续扫描。
- **惰性初始化**：首次进入蓝牙页面时才创建 `CBCentralManager`，应用启动时不会提前弹出蓝牙授权框。
- macOS 公开框架只暴露 BLE 广播，经典蓝牙设备的信号强度无法读取；界面会明确说明这一点。

### 6. 网络工具
- **Ping**：调用 `/sbin/ping` 发送 1 / 4 / 10 次 Echo 请求，统计发送 / 接收包数、丢包率与最小 / 平均 / 最大 / 抖动往返延迟，并保留可复制的原始输出。
- **路由追踪**：以数字形式逐跳显示到目标主机的路径（每跳 1 次探测、等待 1 秒，可选 8 / 16 / 24 跳），并显示耗时与原始输出。
- **DNS 查询**：通过 `/usr/bin/dig` 查询 A、AAAA、PTR、MX、TXT、CNAME、NS、SRV 与 SOA 记录，可指定自定义 DNS 服务器；输入 IP 查询 PTR 时会自动使用 `dig -x` 反向解析。
- **远程 TCP 端口检测**：使用非阻塞 `NWConnection` 握手（3 秒超时），显示端口是否开放、握手延迟，或连接被拒绝、超时、被过滤。
- **IPv4 子网计算器**：支持 CIDR（`192.168.31.83/24`）或点分掩码（`192.168.31.83/255.255.255.0`）输入，实时显示网络地址、广播地址、子网掩码、通配符掩码、可用主机范围、总地址数、可用主机数与地址作用域；支持 `/0`–`/32`（包括 RFC 3021 `/31`）。
- **iperf3 吞吐测试**：提供 **客户端 / 服务端** 两种模式，使用由用户自行提供的 iperf3 可执行文件。Retilium 刻意不内置、也不下载 iperf3，请自行安装（例如 `brew install iperf3`）。在设置中可以配置要探测的环境变量名（默认 `IPERF3`）以及可选的自定义可执行文件路径。解析顺序为 **自定义路径 → 环境变量 → `PATH` 与常见安装目录**（`/opt/homebrew/bin`、`/usr/local/bin`、`/opt/local/bin`、`/usr/bin`）；自定义路径或环境变量指向的文件不可执行时会明确报错，而不是悄悄回退。工具卡片会显示解析到的路径、来源、版本以及设置入口；运行中的测试不受之后设置变更影响。
  - **典型用法预设**：表单上方提供 **典型用法** 卡片，点击标签即可一键填入基础参数并勾选对应高级选项，同时保留已填写的服务器地址、端口、IP 版本、绑定与认证信息：**快速验证**（TCP 正向、3 秒、1 并行流）、**TCP 上行**（10 秒、4 并行流、省略前 1 秒）、**TCP 下行**（反向、10 秒、4 并行流、省略前 1 秒）、**TCP 双向**（10 秒、2 并行流、省略前 1 秒）、**UDP 抖动 / 丢包**（UDP、100 Mbit/s、10 秒、64 位 UDP 计数器、省略前 1 秒）、**多线程压测**（10 秒、8 并行流、省略前 2 秒）与**长时稳定性**（60 秒、4 并行流、省略前 2 秒、每 5 秒报告）。标签下方的说明会列出已自动设置的值；修改任意场景参数会自动取消预设选中（仅修改连接信息则保持选中），**恢复默认** 会在保留连接与认证信息的前提下还原基础默认值，测试运行期间预设不可切换。服务端预设有 **标准常驻**（前台常驻、每 1 秒报告）、**单次后退出**（处理 1 个客户端后退出、空闲 60 秒超时）与 **限速限时**（带宽上限 100M/5、最大测试时长 60 秒、每 2 秒报告）。
  - **精简的高级选项**：展开 **高级参数** 后只显示常用项（客户端：报告格式 / 间隔、省略前 N 秒、IP 版本、绑定地址 / 网卡、详细输出、时间戳、获取服务端输出；服务端：报告格式 / 间隔、带宽上限、空闲超时、最大测试时长、详细输出、时间戳）。网络微调、调试输出、测试标题 / 附加数据、PID 文件、`-F` 文件传输与认证等都收进第二层默认收起的 **专家选项**，默认表单保持紧凑，同时所有参数仍然可用。
  - **客户端模式**：TCP 或 UDP；正向、反向（`-R`）或双向（`--bidir`）；按时间（`-t`）、字节数（`-n`）或数据块数（`-k`）停止；目标带宽（`-b`，支持 `/次数` 突发模式）；并行流数（`-P`）；报告格式（`-f`）与间隔（`-i`）；IPv4 / IPv6 选择；绑定地址（`-B`）与绑定网卡（`--bind-dev`）；缓冲区长度（`-l`）、套接字缓冲区（`-w`）、MSS（`-M`）、TCP_NODELAY（`-N`）、零拷贝（`-Z`）、TOS（`-S`）、DSCP；客户端端口（`--cport`）、连接超时、接收超时、Pacing 定时器、`--get-server-output`、省略前 N 秒（`-O`）、详细输出（`-V`）、调试级别（`-d` / `--debug=n`）、时间戳（支持自定义 strftime 格式）、不分片、测试标题（`-T`）、附加数据、PID 文件（`-I`）、UDP 64 位计数器 / 重复负载 / 跳过接收复制、`-F` 文件发送（仅 TCP），以及 RSA 密钥认证：用户名、密码与 RSA 公钥。密码通过 `IPERF3_PASSWORD` 环境变量传给 iperf3，不会出现在命令行或进程列表中，且只保存在当前会话。
  - **服务端模式**：由 Retilium 托管在前台运行的 iperf3 服务端，支持启动 / 停止；端口、绑定地址 / 网卡、IPv4 / IPv6、单次测试后退出（`-1`）；报告格式 / 间隔、详细输出、调试级别、时间戳；接收超时；服务端带宽上限（`--server-bitrate-limit`，如 `100M` 或 `100M/5`）、空闲超时、最大测试时长；接收文件（`-F`）、PID 文件（`-I`）；RSA 私钥与授权用户文件、时间偏差阈值以及兼容旧版的 PKCS#1 填充。
  - **实时输出与结果汇总**：stdout / stderr 会持续流式显示在固定高度的实时输出面板中（自动滚动、复制、清空），无需等待进程结束。每次测试结束时解析汇总行，展示吞吐量、传输量、时长、重传、抖动与 UDP 丢包率；并行流会包含 `[SUM]` 合计行，双向测试会区分 `TX-C` / `RX-C` / `TX-S` / `RX-S` 角色。客户端结果取客户端自身的汇总块（即使 `--get-server-output` 在末尾附带了服务端输出）；服务端结果始终保留最近一次测试，并继续监听下一位客户端。停止时先发送 SIGTERM，1.5 秒后仍未退出则发送 SIGKILL；用户主动停止不会被当作错误显示；退出 Retilium 或视图模型释放时，仍在前台运行的 iperf3 客户端 / 服务端都会被终止。
  - **由应用托管或有意排除的选项**：`--daemon` 不由界面暴露，因为进程由 Retilium 在前台托管；JSON / 日志输出模式（`-J`、`--json-stream`、`--logfile`）不暴露，因为界面需要实时流式读取并解析纯文本输出（应用始终附加 `--forceflush`）；CPU 亲和性、`--fq-rate`、`--gsro` 等平台专属选项在 macOS 上不提供。认证功能要求 iperf3 在构建时启用 OpenSSL，否则 iperf3 会在实时输出中报告缺少该能力。
- 所有输入在启动工具前都会校验（拒绝空值、空白字符与类似选项的参数），这些工具均不需要管理员权限。iperf3 是唯一需要用户自行提供的外部可执行文件。

### 7. 系统信息
- 硬件：机型名称与型号标识、芯片、架构、CPU 核心（性能 + 能效）、GPU 核心、统一内存、内置存储使用情况、启动固件、系统加载器、显示器型号与分辨率。
- 软件：macOS 版本与构建号、Darwin 内核版本、运行时间、计算机名、主机名、用户名、默认 Shell、区域设置、时区、Retilium 版本。
- 网络接口：默认网关、DNS（IPv4 优先排序，降权链路本地 IPv6 解析器）、搜索域、接口列表（IPv4 CIDR、IPv6、MAC、主接口标记）。
- 支持一键刷新或使用 `⇧⌘R`。

### 8. 设置（`⌘,`）
- **语言**：跟随系统（使用 macOS 首选语言）、简体中文或 English。切换后整个界面、自定义菜单与生成的 HTML 报告立即更新，无需重启。
- **外观**：跟随系统、浅色或深色。立即应用到所有窗口，并在下次启动时保留。
- **菜单栏**：**在菜单栏显示实时流量** 开关（默认开启）与菜单栏样式（并排显示、上下叠加、仅图标），并提供实时预览。关闭开关会隐藏菜单栏项并停止采样；隐藏后关闭最后一个窗口会直接退出 Retilium。样式细节见第 9 节。
- **iperf3 可执行文件**：环境变量名（默认 `IPERF3`，留空同样使用默认值）与可选的自定义可执行文件路径（带文件选择与清除按钮）。设置页会实时显示解析结果：解析到的路径及其来源（自定义路径、环境变量或 PATH / 常见安装目录），或具体的失败原因。图形界面应用只能继承启动时的环境变量，因此修改 shell 配置后需要重新启动 Retilium，或直接填写自定义路径。
- 保存在 `UserDefaults`（`settings.language`、`settings.theme`、`settings.menuBar.show`、`settings.menuBar.style`、`settings.iperf3.environmentVariable`、`settings.iperf3.customPath`），也可以点击侧边栏底部的齿轮按钮或 iperf3 工具卡片上的 **设置…** 按钮打开。
- **关于窗口**：应用菜单中的 **关于 Retilium** 会打开自定义关于窗口，展示应用图标、版本 `v1.0`、简短介绍、可点击的 [GitHub 仓库](https://github.com/whynbnb/Retilium) 链接与 [MIT 许可证](https://github.com/whynbnb/Retilium/blob/main/LICENSE) 链接。窗口跟随应用内语言与外观设置，应用菜单中只保留一个“关于”条目。

### 9. 菜单栏实时状态
- 菜单栏项启用期间，macOS 菜单栏直接显示实时下行 / 上行速率（每秒从非回环网卡计数采样一次），关闭主窗口后仍持续运行。可在 **设置 → 菜单栏 → 在菜单栏显示实时流量** 中关闭（默认开启），关闭后采样任务也会停止。
- **三种样式**：**并排显示**（`↓ 43.9 KB/s  ↑ 12.8 MB/s`，默认）、**上下叠加**（下行在上、上行在下，两行紧凑排列）与 **仅图标**（一对箭头，用颜色表示数据传输：青色为下载、蓝色为上传，空闲时跟随系统菜单栏颜色；单个方向达到 1 KB/s 即点亮）。设置中可实时预览所选样式。
- **宽度稳定**：菜单栏标题不再使用宽度可变的 SwiftUI `Text`，而是按预先测量的固定列宽绘制成固定尺寸图像（等宽数字、数字右对齐、单位占固定单元格），因此数值与单位变化不会改变状态栏项的宽度。并排显示与上下叠加使用单色模板图像；仅图标只在有数据传输时切换为彩色图像。
- 点击菜单栏项弹出紧凑面板：下行 / 上行速率、滚动流量曲线、本机 IP、默认网关与 Wi-Fi 状态（有位置权限时显示 SSID 与 RSSI），以及 **打开 Retilium** 和 **退出** 操作。
- 菜单栏项可见时，关闭最后一个窗口后应用会继续驻留在菜单栏；需要退出时请点击面板中的 **退出**。隐藏菜单栏项后，关闭最后一个窗口会直接退出应用，不再留下无法找回的后台进程。

### 10. 快捷指令与聚焦（App Intents）
- **Scan Local Network（扫描局域网）**：在后台对第一个受支持的局域网接口执行“极速”配置扫描（不打开窗口），并以对话框返回子网、远程设备数量、本机地址数量、开放端口数量与最多 5 个设备名称。
- **Get Network Status（查看网络状态）**：返回主 IPv4 地址与接口、默认网关以及 Wi-Fi 状态（有位置权限时包含 SSID 与 RSSI）。
- 两个操作通过 `AppShortcutsProvider` 暴露给“快捷指令”与聚焦，标题为英文，并同时提供中英文短语（例如 “Scan my network with Retilium” 与 “用 Retilium 扫描局域网”）；返回文本跟随应用内语言。构建过程会自动生成 App Intents 元数据并打包到 `Metadata.appintents`。
- App Intents 调用的仍是与界面相同的纯本地服务，不需要额外权限或后台助手。

---

## 快速开始

> 以下命令均在仓库根目录执行。

### 构建并运行
请先构建并打包 Release 应用（生成 `dist/Retilium.app` 与 `dist/Retilium-1.0-arm64.zip`；`dist/` 是本地构建产物，不随仓库提交）：
```bash
./Scripts/package_release.sh
open dist/Retilium.app
```
应用为本地 ad-hoc 签名、未做公证。如果从网络下载后被 Gatekeeper 拦截，请右键应用选择“打开”，或执行：
```bash
xattr -dr com.apple.quarantine dist/Retilium.app
```

### 从源码构建
```bash
# 如修改了 project.yml 或新增/删除源文件
xcodegen generate

# Debug 构建
xcodebuild -project Retilium.xcodeproj -scheme Retilium \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData build

# Release 构建与打包（生成 dist/Retilium.app 与 zip）
./Scripts/package_release.sh
```
也可以直接用 Xcode 打开 `../Retilium.xcodeproj`，选择 `Retilium` scheme 运行（仅 arm64）。

### 运行测试
```bash
xcodebuild -project Retilium.xcodeproj -scheme Retilium \
  -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath build/DerivedData test
```

当前共 **121 个测试**，全部通过，覆盖：

- IPv4 / 子网 / 主机范围计算；端口列表解析（列表、范围、中文分隔符、非法输入）；接口名与地址字符串所用的 NUL 终止 C 字符缓冲区解码；`PortTarget` 按需格式化地址而不保存逐目标字符串；`CompactStringMap` 查询、大小写敏感性与损坏 / 截断数据的拒绝；ICMP Echo 请求序列号 / 校验和布局与带 / 不带 IPv4 头的应答解析。
- `lsof -F` 与 `arp -an`（经典格式与新版表格格式）解析、MAC 归一化。
- OUI 厂商库（40,000+ 前缀）、Bonjour 类型/TXT 解析、设备命名与类型推断。
- 局域网多通道合并逻辑（ICMP + ARP + TCP + Bonjour + 反向 DNS + NetBIOS + IPv6；过滤本机 / 错误接口 / 错误子网；网关推断；PTR 主机名去尾点与占位符过滤；DNS 名称 / mDNS 名称 / SMB 名称与域 / 设备型号的独立记录；IPv6 分类；未解析出 IP 的 Bonjour 服务按 SRV 主机名归属；TCP 探测按 ARP / ICMP 收窄及完整子网 / 空确认回退；可选的本机条目合并（含接口信息、“本机”标记、不推断为网关）；默认开启且带记忆的“包含本机”选项；持久化自定义别名与清除结果）。
- 信息补全解析与辅助函数：真实抓取的 NBSTAT 应答样本（SMB 名称与工作组）、EUI-64 链路本地地址推导、IPv6 分类、按 EUI-64 / NDP MAC / 接口 / 主机名 AAAA 归属 IPv6、内置 Apple 型号标识表与 Bonjour TXT 提取。
- **真实本机探测**：回环 TCP 监听发现、4096 端口扫描速度、取消响应、ICMP 回环与多主机 ICMP 扫描序列号匹配、真实 `lsof` 扫描当前进程监听端口、真实网络接口与系统快照、Bonjour 运行。
- **本地化与设置**：模型、BLE / Bonjour 目录与 HTML 报告的中英文切换；`AppSettings` 对语言与主题的持久化；Wi-Fi 位置授权状态映射与本地网络 `PolicyDenied` 错误识别。
- **关于信息**：`AppInfo` 暴露的仓库 / 许可证地址、版权信息与两位版本号（`1.0`）与构建产物的 `CFBundleShortVersionString` 一致。
- **菜单栏**：设置的默认值与持久化（菜单栏项默认显示、样式持久化）、始终适配固定列的速率格式化、各样式在不同数值范围下渲染图像尺寸恒定、相同格式化数值复用缓存图像，以及“仅图标”样式在 1 KB/s 活动阈值两侧的模板 / 彩色状态切换。
- **扫描快照**：快照设备键与字段映射、差异对比（新增 / 消失 / 变化、重命名主机、新增 / 移除端口、同一 MAC 更换 IP、完全相同的快照）、JSON 存储往返、按最新 N 个文件裁剪、损坏文件容错，以及视图模型的保存 / 加载 / 删除持久化。
- **快捷操作 / App Intents**：本地化的状态与扫描对话框文本（已连接 / 隐藏 SSID、错误、设备名截断、中英文）以及实时网络状态摘要。
- **端口增强**：按 PID 分组与排序、组内排序，扫描差异对比（新增 / 关闭条目、同端口不同 PID 处理、排序），以及分组视图与新增标记在视图模型中的筛选联动。
- **蓝牙增强**：自定义 BLE 名称覆盖广播名（包括未命名设备）、筛选匹配（未命名 / 可连接 / 厂商 / 服务 UUID）、别名持久化与清除，以及 RSSI 历史节流、无效值过滤与 60 样本上限。
- **无线分析**：信道宽度解析、占用分组、2.4 GHz 频率重叠与 5 / 6 GHz 信道块重叠、推荐信道选择（含当前信道标记）、6 GHz 处理、空信道过滤与漫游事件摘要。
- **服务指纹**：HTTP 状态行 / Server / 标题解析与实体解码、RTSP 状态行 / Server 解析、被动横幅清洗（SSH / FTP / VNC、拒绝二进制握手）、摘要与 TLS 到期天数计算，以及本机回环 HTTP、RTSP 与被动横幅实时探测。
- **网络工具**：主机 / 服务器校验、Ping 统计解析（成功、重复包、全部丢包）、Ping / 路由追踪参数、DNS 参数与应答去重、子网计算（`/0`、`/24`、`/31`、`/32`、点分掩码与非法输入）以及本机回环 TCP 实时探测。
- **iperf3**：二进制解析优先级（自定义路径、目录形式自定义路径、自定义 / 默认环境变量、PATH 与回退目录、损坏路径、非法变量名、不可执行文件）、版本号解析、设置默认值与持久化（含环境变量名留空回退）、典型用法预设（各客户端 / 服务端预设的字段填充、旧选项清理、连接 / 认证上下文保留、生成参数、视图模型的选中跟踪 / 恢复默认 / 运行中禁用）、完整的客户端与服务端参数生成（全部支持选项、TCP / UDP 专属参数过滤、认证密码改由 `IPERF3_PASSWORD` 传递）、输入校验错误、输出解析（TCP、UDP、字节每秒报告格式、并行流 `[SUM]` 合计行、双向角色行、时间戳 / 标题前缀、`--get-server-output`、服务端多次测试输出、错误提取）、流式进程输出与环境变量传递、视图模型的缺失二进制 / 版本获取 / 校验路径，以及在本机回环上真实启动客户端与常驻服务端的联调测试（未安装 iperf3 时自动跳过）。
- **自动监测**：扫描间隔映射与持久化、变化摘要过滤（新出现设备、已有设备的新端口、忽略本机条目、无基线不提醒）以及带可注入通知授权请求的监测设置持久化。
- **设备历史**：新设备 / 重新上线 / 已知设备判定、新增端口检测、按子网限定的离线列表、历史上限裁剪、移除记录与 `UserDefaults` 往返持久化。
- **局域网导出**：RFC 4180 CSV 转义、BOM / 表头布局、IP 排序、JSON 快照字段与 ISO-8601 往返解码。
- **实时流量**：32 位计数器回绕 / 重置处理、多网卡速率聚合，以及 `NetworkThroughputMonitor` 的基线建立、历史长度上限与暂停后重新取基线行为；字节速率格式化。
- **设备快捷操作**：Wake-on-LAN 魔术包构造与 MAC 规范化（冒号、短横线、点分与纯十六进制；拒绝组播与全零地址）、广播目标选择、Web / 文件共享地址选择与摘要生成。

---

## 权限说明

Retilium 不使用 App Sandbox（网络诊断工具需要原始套接字、非阻塞连接与读取 ARP 邻居表），所有权限均由系统在需要时提示：

| 权限 | 触发时机 | 用途 |
| --- | --- | --- |
| 本地网络 | 首次局域网扫描 / Bonjour 浏览 | 发现局域网设备、开放端口与 Bonjour 服务（`NSLocalNetworkUsageDescription`） |
| 蓝牙 | 首次进入“蓝牙扫描”页面 | BLE 广播扫描与 RSSI（`NSBluetoothAlwaysUsageDescription`） |
| 位置 | 首次进入“Wi-Fi 信号”页面 | 读取 SSID / BSSID 与扫描附近网络名称（`NSLocationWhenInUseUsageDescription`） |
| 管理员授权 | 点击“全部进程”时 | 仅以 root 运行一次 `/usr/sbin/lsof` 读取系统守护进程端口，不安装任何常驻组件 |

### 权限状态实时同步
系统权限只在对应页面首次需要时触发申请，但不会把第一次申请时的状态当成永久结果：

- **位置（Wi-Fi）**：`WiFiViewModel` 通过 `CLLocationManagerDelegate` 接收授权变化，并在应用每次回到前台时重新读取 `authorizationStatus`。在授权结果尚未确定时发起扫描，会等待系统弹窗并在允许后自动开始；因缺少位置权限而被隐藏名称或结果受限的扫描，会在授权后自动重新扫描，同时清除过期的“需要位置权限”提示。
- **蓝牙**：`BluetoothScanner` 在应用回到前台、进入蓝牙页面以及延迟复查时重新读取 `CBManager.authorization`。如果访问权限已在系统设置中开启，但仍停留在 `.unauthorized` 的控制器会被重建，待扫描请求会在蓝牙就绪后自动继续。
- **本地网络（局域网）**：`LocalNetworkMonitor` 维持一个轻量 `NWBrowser` 来推断 macOS 15+ 的本地网络授权结果（`.ready` 表示允许，DNS `PolicyDenied` / `EPERM` 表示拒绝）。被拒绝时局域网页面会显示权限横幅，提供“打开系统设置”和“重新检测”；从系统设置返回后会自动复查，并在授权后自动重跑之前受阻的扫描。
- **回到前台统一复查**：`RootView` 监听 `NSApplication.didBecomeActiveNotification`，每次回到前台都会重新同步位置、蓝牙与本地网络三个权限模型，在系统设置中修改授权后无需重启即可生效。
- **权限弹窗本地化**：权限用途说明提供 `en.lproj/InfoPlist.strings` 与 `zh-Hans.lproj/InfoPlist.strings` 本地化，系统授权弹窗跟随 macOS 语言显示。

### Bonjour 服务类型白名单
macOS 15+ 会按 `Info.plist` 中的 `NSBonjourServices` 校验 DNS-SD 浏览请求。Retilium 已内置 110+ 个常见服务类型（AirPlay、RAOP、Companion Link、HomeKit、Matter、Miot、SMB、AFP、IPP、AirPrint、Google Cast、Spotify Connect、Sonos、Plex、打印机、NAS、智能家居、远程桌面等），并包含系统元查询所需的 `_services._dns-sd._udp` 与 `_dns-sd._udp`。

如果遇到白名单之外的私有服务类型，可将其加入 `../Retilium/Resources/Info.plist` 的 `NSBonjourServices` 数组后重新构建。未在白名单中的类型会被系统拒绝，应用会安静跳过，不影响 ICMP / ARP / TCP 等其它发现通道。

> **开发提示**：macOS 的 `mDNSResponder` 会按应用路径/签名缓存 `NSBonjourServices` 信任信息。修改 `Info.plist` 后若 Bonjour 仍未生效，请把应用复制到新的路径或更换 Bundle ID 再测试；正常运行安装到 `/Applications` 后不会遇到此问题。

---

## 隐私

- **纯本地**：没有统计、遥测、崩溃上报或云服务。Retilium 不会联网查询你的公网 IP，也不提供在线测速；实时流量完全根据本机网卡字节计数计算。
- **离线数据库**：OUI 厂商库（`oui.bin`）与 Apple 型号标识表（`apple-models.bin`）都随应用内置。两者都是由 `Scripts/` 下 JSON 源文件本地生成的紧凑只读映射表，无需联网查询，也不在运行时解析 JSON。
- **网络活动均由你触发**：只有在你主动发起诊断时才会产生网络流量——局域网探测（ICMP、TCP、Bonjour、反向 DNS、NetBIOS、IPv6）、Ping / 路由追踪 / DNS / TCP 检测、手动启动的 iperf3 测试，或在关于窗口中打开仓库 / 许可证链接。
- **无后台特权组件**：可选的“全部进程”端口扫描通过系统授权框执行一次性 `lsof` 请求，不安装任何助手工具、启动代理或守护进程；退出 Retilium 后不会继续运行任何后台任务。

---

## 架构

```
Retilium/
├── App/
│   ├── RetiliumApp.swift          # @main、主窗口与设置场景、应用 / 网络菜单命令、FD 上限提升
│   ├── AboutWindowController.swift # 自定义关于窗口的呈现（单窗口、应用菜单入口）
│   ├── AppSection.swift           # 侧边栏导航定义
│   ├── AppSettings.swift          # 语言 / 外观 / 菜单栏 / iperf3 偏好与 AppKit 外观应用
│   ├── Localization.swift         # 运行时 L(zh, en) 与语言解析
│   ├── MenuBarStatus.swift        # 菜单栏实时流量、采样开关、网络摘要与打开 / 退出操作
│   ├── MenuBarLabelRenderer.swift # 固定尺寸菜单栏标题绘制（并排显示 / 上下叠加 / 仅图标）
│   ├── RetiliumIntents.swift      # 面向快捷指令 / 聚焦的 App Intents 与 AppShortcutsProvider
│   └── RootView.swift             # NavigationSplitView、全局模型、Quick Look 报告
├── Models/
│   ├── NetworkModels.swift        # IPv4 工具、接口/子网、设备、Bonjour 服务、设备类型推断
│   ├── PortModels.swift           # 端口目录、本机端口条目、端口扫描预设与列表解析
│   ├── WirelessModels.swift       # Wi-Fi、BLE 设备、信号质量、蓝牙目录
│   └── SystemModels.swift         # 硬件/软件快照、格式化工具
├── Services/
│   ├── NetworkInfoService.swift   # getifaddrs / SystemConfiguration / route / scutil
│   ├── ICMPPinger.swift           # 非特权 ICMP Datagram 批量 Ping
│   ├── ARPService.swift           # 内核邻居表读取 + UDP ARP 预热
│   ├── PortScanner.swift          # 单线程 poll 事件循环非阻塞端口扫描
│   ├── BonjourDiscovery.swift     # DNS-SD 元查询 → 浏览 → 解析 → 地址解析
│   ├── OUIStore.swift             # 离线 OUI 厂商库
│   ├── DeviceHistory.swift        # 已知设备历史、变化标记、离线列表与持久化
│   ├── LANChangeNotifier.swift    # 自动监测间隔、变化摘要与本地通知        # 已知设备历史、变化标记、离线列表与持久化
│   ├── LANExporter.swift          # 局域网结果 CSV / JSON 导出文档
│   ├── ScanSnapshotStore.swift    # 已保存的扫描快照（JSON 文件）与快照差异对比
│   ├── LANScanner.swift           # 多通道编排、进度聚合、结果合并
│   ├── ReverseDNSService.swift    # 并发 PTR 主机名解析（有界工作线程 + 超时）
│   ├── NetBIOSService.swift       # UDP/137 NBSTAT 查询（SMB 名称与工作组）
│   ├── IPv6Discovery.swift        # ICMPv6 探测、NDP 缓存读取、AAAA 解析与 IPv6 归属
│   ├── DeviceIdentification.swift # Apple 型号标识 → 市场名称、Bonjour TXT 型号提示
│   ├── DeviceActions.swift        # 设备快捷操作链接与 Wake-on-LAN 魔术包发送
│   ├── NetworkThroughput.swift    # getifaddrs 网卡计数与实时流量监控
│   ├── NetworkToolsService.swift  # Ping / 路由追踪 / DNS 解析、TCP 端口探测与子网计算
│   ├── Iperf3Service.swift        # iperf3 二进制解析、客户端 / 服务端参数构建与输出解析
│   ├── Iperf3Presets.swift        # 客户端 / 服务端典型用法预设（自动填入参数并勾选高级选项）
│   ├── ServiceFingerprintService.swift # 开放端口横幅 / HTTP / TLS 证书指纹识别
│   ├── WirelessAnalysis.swift     # Wi-Fi 信道占用 / 推荐与漫游事件
│   ├── LocalPortService.swift     # lsof 解析（普通 / 管理员）
│   ├── PortChanges.swift          # 按进程分组 + 刷新前后端口对比
│   ├── QuickActionsService.swift  # 面向 App Intents 的无界面网络状态与快速局域网扫描
│   ├── WiFiService.swift          # CoreWLAN 封装
│   ├── BluetoothScanner.swift     # CoreBluetooth BLE 实时扫描（惰性初始化、权限状态实时同步）
│   ├── LocalNetworkPermission.swift # 基于 NWBrowser 的本地网络授权监控
│   ├── SystemInfoService.swift    # system_profiler + sysctl + 网络信息
│   ├── ReportBuilder.swift        # 自包含 HTML 诊断报告
│   └── ProcessRunner.swift        # 异步与流式子进程执行、sysctl、文件描述符上限
├── ViewModels/
│   ├── LANScannerViewModel.swift  # 扫描生命周期、筛选排序、设备深度端口扫描
│   ├── LocalPortsViewModel.swift  # 端口列表、范围切换、筛选
│   ├── WiFiViewModel.swift        # 当前连接轮询、历史采样、附近网络扫描
│   ├── NetworkToolsViewModel.swift # 诊断工具状态与执行
│   ├── Iperf3ViewModel.swift      # iperf3 客户端 / 服务端生命周期、实时输出与结果汇总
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
│   ├── Iperf3ToolView.swift       # iperf3 客户端 / 服务端表单、高级参数、结果汇总与实时输出
│   ├── SnapshotCompareView.swift  # 两次快照对比面板
│   ├── SystemInfoView.swift
│   ├── SettingsView.swift         # 设置窗口（语言、外观与 iperf3 路径）
│   ├── AboutView.swift            # 关于窗口：图标、版本、仓库与 MIT 许可证链接
│   └── Components/                # 主题、卡片、按钮、信号仪表、雷达动画、RSSI 曲线
└── Resources/
    ├── Assets.xcassets            # App 图标与强调色
    ├── Info.plist                 # 权限说明、Bonjour 白名单、最低系统版本
    ├── en.lproj/InfoPlist.strings # 英文权限用途说明
    ├── zh-Hans.lproj/InfoPlist.strings # 中文权限用途说明
    ├── oui.bin                    # IEEE MA-L 离线厂商库（约 4 万条），只读内存映射
    └── apple-models.bin           # Apple 型号标识 → 市场名称（SOFA 数据，600+ 条），只读内存映射
RetiliumTests/
├── RetiliumCoreTests.swift        # 解析、模型、报告等单元测试
├── RetiliumIntegrationTests.swift # 真实套接字/系统探测 + 合并逻辑测试
├── NetworkToolsTests.swift        # 工具解析器、子网计算、实时 TCP 探测
├── ServiceFingerprintTests.swift  # 指纹解析器 + 实时 HTTP / 横幅探测
├── WirelessAnalysisTests.swift    # 信道分析与漫游事件测试
├── BluetoothEnhancementTests.swift # BLE 别名、筛选与 RSSI 历史
├── PortEnhancementTests.swift     # 按进程分组与端口差异测试
├── QuickActionsTests.swift        # App Intent 对话框文本与实时状态测试
├── SnapshotTests.swift            # 快照存储、差异对比与视图模型持久化测试
└── Iperf3Tests.swift              # iperf3 解析、参数构建、输出解析、设置与实时联调测试
Scripts/
├── make_icon.swift                # 以 CoreGraphics 渲染 1024px 应用图标
├── make_offline_dbs.py            # 由下方 JSON 源文件生成 oui.bin / apple-models.bin
├── oui.json                       # 可编辑的 IEEE MA-L 源数据（make_offline_dbs.py 的输入）
├── apple-models.json              # 可编辑的 Apple 型号标识源数据（make_offline_dbs.py 的输入）
└── package_release.sh             # Release 构建、签名校验与 dist 打包
```

### 并发模型（Swift 6）
- UI 与 ViewModel 均为 `@MainActor @Observable`。
- 所有阻塞式系统探测（子进程、ICMP `poll` 循环、端口扫描事件循环、DNS-SD 队列）都离开主线程与协作线程池执行。
- 端口扫描使用 `ScanCancellation` 线程安全令牌，取消时事件循环在约 20 ms 内关闭全部在途套接字。
- 蓝牙回调函数标记 `nonisolated`，在确认主队列上下文后通过 `MainActor.assumeIsolated` 同步进入主 Actor，满足 Objective-C 协议的同时保持严格并发检查。
- 启动时调用 `setrlimit(RLIMIT_NOFILE)` 将软限制提升到硬限制以内（最高 65,536），以支撑数百路并发连接。
- 侧边栏使用原生 `List`（`.sidebar` 样式）并配合 `safeAreaInset` 固定底部状态卡；所有详情页通过 `pinnedToAvailableSize()`（`GeometryReader`）锁定在可用高度内，避免顶部面板把分栏布局撑出可视窗口。

---

## 设计说明

- 克制、原生的界面表面：卡片使用不透明纯色背景与 1px 细描边，不使用实时背景材质模糊、阴影或页面背景渐变。顶部状态面板为纯色并随外观自适应：深色模式下为深板岩色，浅色模式下为柔和的浅薄荷色面板配深色文字，不再在浅色页面中呈现为一块黑色。滚动更流畅，视觉更克制。
- 布局：每个页面顶部保留固定的操作面板（标题、主要操作与筛选；局域网页面同时把汇总数字合并进控制行），内容在下方独立滚动。列表筛选控件（局域网 / 本机端口搜索栏、Wi-Fi 频段筛选、蓝牙筛选开关）在滚动时保持固定可见。局域网、本机端口、Wi-Fi 与蓝牙页面共用覆盖在右侧的浮动详情侧边栏（0.16 秒快速滑入，可通过窗口工具栏侧栏按钮或点击条目展开/隐藏，点击面板外的空白区域也可收起），不会挤压主内容区宽度。
- 定时轮询与蓝牙列表刷新会合并并去重：数据未变化时不触发视图更新，蓝牙广播计数只在合并刷新时发布，进程图标等逐行查询带缓存（上限 128 条）。
- 在不改变功能的前提下尽量降低内存：约 4 万条的 OUI 厂商库与 Apple 型号表改为只读内存映射的紧凑二进制表并原地二分查找，不再解码成 Swift 字典；局域网扫描目标只保存数值地址，仅对开放端口分配地址字符串；菜单栏标题按渲染值缓存；并发的网络信息读取会合并，`/sbin/route` 与 `/usr/sbin/scutil` 只运行一次；Wi‑Fi 与吞吐的周期更新在数值不变时跳过发布。
- 扫描准确度与速度：TCP 探测按 ARP / ICMP 确认结果收窄（带安全回退），避免在离线主机的每个端口上等待超时；ICMP/TCP 与 Bonjour 并行，反向 DNS、NetBIOS 与 ICMPv6 补全与剩余的 Bonjour 时间重叠；NetBIOS 用单个 UDP 套接字覆盖全部主机；ICMP 扫描正确匹配序列号、全部回复后提前结束并按节奏重发未响应主机；IPv6 应答原地解析并触发 NDP 解析；DNS 工作线程到期即停止领取新任务；服务指纹以 16 路并发探测并支持 RTSP。
- 所有信号、端口、进程等数据均使用等宽数字，避免刷新时跳动；端口号与 PID 使用 `Text(verbatim:)` 禁止千分位分隔。
- 扫描进行中展示轻量雷达动画与阶段式进度（ICMP / ARP / TCP / Bonjour / 信息补全：反向 DNS、SMB、IPv6）；雷达仅在实际扫描时渲染，完成后展示可交互设备网格与明确的空状态。
- 关键操作均带 `.help` 提示与快捷键（`⌘R` 重新扫描 / 刷新，`⇧⌘P` Quick Look 报告，`⇧⌘R` 刷新系统信息）。
- 蓝牙与位置权限只在对应页面首次需要时触发；应用启动阶段不会请求蓝牙或位置权限。权限状态会在应用回到前台时实时同步，在系统设置中完成的授权无需重启即可生效，受阻的扫描会自动继续或重扫。

---

## 已知边界

- **仅支持 Apple Silicon**：`ARCHS = arm64`，未提供 x86_64 构建。
- **蓝牙**：仅 BLE；经典蓝牙（如旧款耳机）不会出现在列表中，也无法读取其 RSSI。
- **Wi-Fi**：SSID / BSSID / 附近网络名称依赖“位置”权限；被拒绝时仍能读取 RSSI、噪声、信道与速率，并给出引导。在系统设置中开启授权后，应用回到前台会自动识别并继续附近网络扫描。
- **本地网络**：macOS 没有直接查询本地网络授权的公开 API，Retilium 通过 `NWBrowser` 状态推断拒绝并在应用回到前台时复查。如果扫描在系统弹窗尚未作答时就已结束，授权后会自动重新扫描。
- **本机端口**：普通模式只覆盖当前用户可见的进程；系统守护进程需要管理员模式。管理员模式每次刷新都会重新弹出系统授权框。
- **局域网**：
  - 单个子网超过 4094 台主机（大于 `/20`）时会被拒绝并提示切换接口。
  - 对端防火墙丢弃全部探测包时，全端口（65,535）扫描会等待超时，可随时取消。
  - ARP 缓存中的历史条目在过期前可能仍显示为在线；重新扫描可减少误报。
  - 厂商字段来自离线 IEEE OUI；随机化 MAC 或未注册前缀会显示“未知”。
- **Bonjour**：受 `NSBonjourServices` 白名单限制，白名单外的私有服务类型会被系统拒绝并安静跳过。
- **iperf3**：
  - iperf3 是第三方软件（BSD 许可），Retilium **不会内置、下载或更新**它。未安装时工具卡片会说明如何提供可执行文件并禁用启动按钮；需要它的自动化测试会自动跳过。
  - 二进制只在进入工具页或设置变更时解析一次，因此应用启动后再修改 shell 环境变量需要重新启动 Retilium（或改用自定义路径）。从图形界面启动的应用通常不会继承 Homebrew 的 shell 环境，所以提供了 PATH 与常见安装目录的回退探测。
  - 结果汇总解析的是 iperf3 标准文本输出，未来 iperf3 若改变输出格式可能需要同步更新解析器；JSON / 日志输出模式与实时文本流冲突，因此有意不提供。
  - 认证功能需要启用了 OpenSSL 的 iperf3 构建；密码在会话期间只保存在内存中，并通过 `IPERF3_PASSWORD` 传递（不支持认证参数的旧版 iperf3 会在输出面板中报错）。
  - 服务端模式依赖 macOS 防火墙设置与网络可达性，其他设备需要能访问所选端口；服务端仅以前台方式运行，退出 Retilium 或页面模型释放时会自动终止。
- **应用内语言**：只影响 Retilium 自身界面、自定义菜单与 HTML 报告；系统权限弹窗与系统自带菜单跟随 macOS 系统语言。
- **签名**：本地构建使用 ad-hoc 签名，不做公证；正式分发请配置 Developer ID 并进行 notarization。

---

© 2026 0x574859 · 以 [MIT 许可证](../LICENSE) 开源。
