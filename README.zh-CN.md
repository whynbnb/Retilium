# Retilium

[English](README.md) · **简体中文**

<p align="center">
  <img src="docs/icon.png" width="120" alt="Retilium 应用图标">
</p>

<p align="center">
  <strong>原生 Apple 芯片 macOS 网络工具箱</strong><br>
  Apple Silicon（arm64） · macOS 15+ · Swift 6 · SwiftUI
</p>

Retilium 把本机网络信息、局域网发现、端口占用、Wi-Fi 与蓝牙信号、系统信息和网络诊断集中在一个克制、原生的 macOS 应用里。所有操作都在本机完成，不上传任何数据。

## 功能

- **网络概览与报告** —— 本机 IP、网关、DNS、子网、Wi-Fi 状态、实时流量、局域网设备、本机端口、BLE 设备与 Apple Silicon 信息一目了然；按 `⇧⌘P` 打开 Quick Look 诊断报告。
- **局域网扫描** —— 并行执行 ARP 预热、ICMP / ICMPv6、非阻塞 TCP 探测、Bonjour、反向 DNS、NetBIOS 与 IPv6（`/24` 通常 4–5 秒完成）。提供设备详情、服务指纹、自定义名称、快捷操作与网络唤醒，可选包含本机。
- **监测、历史与导出** —— 定时重扫与本地通知、已知设备历史、CSV / JSON 导出、扫描快照与快照对比。
- **本机端口** —— 通过 `lsof` 枚举 TCP 监听与绑定的 UDP 端口及进程信息；可选的一次性管理员扫描、按进程分组与刷新前后变化对比。
- **Wi-Fi 与低功耗蓝牙** —— 实时 RSSI / SNR、信道占用分析、漫游记录与附近网络扫描；BLE 广播扫描、RSSI 趋势、筛选、别名与详情。
- **网络工具** —— Ping、路由追踪、DNS 查询、TCP 端口检测、IPv4 子网计算器，以及带一键典型预设的 **iperf3** 客户端 / 服务端吞吐测试。
- **系统信息与系统集成** —— Apple Silicon 软硬件详情、菜单栏实时流量，以及面向快捷指令与聚焦的 App Intents。
- **设置与关于** —— 语言（跟随系统 / 简体中文 / English）、外观（跟随系统 / 浅色 / 深色）、菜单栏项（显示开关，并排显示 / 上下叠加 / 仅图标，固定宽度不跳动）与 iperf3 可执行文件配置即时生效；关于窗口展示 v1.0、仓库地址与 MIT 许可证。
- **隐私优先** —— 无统计、无云端调用、无常驻特权助手；权限按需申请并实时同步。

## 快速开始

系统要求：Apple Silicon（arm64）、macOS 15+、Swift 6 或 Xcode 16+。

```bash
open dist/Retilium.app          # 运行预构建应用（ad-hoc 签名）
./Scripts/package_release.sh    # 重新构建并打包到 dist/
```

> Retilium 不内置也不下载 iperf3。请自行安装（例如 `brew install iperf3`），并在设置中通过 `IPERF3` 环境变量或自定义路径指向它。

## 文档

- [详细文档（中文）](docs/README.zh-CN.md) · [Detailed guide (English)](docs/README.md) —— 权限说明、源码构建、测试、架构、设计说明与已知边界。
- [GitHub 仓库](https://github.com/whynbnb/Retilium)

---

© 2026 0x574859 · 以 [MIT 许可证](LICENSE) 开源 · v1.0
