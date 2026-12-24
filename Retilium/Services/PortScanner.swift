import Foundation
import Darwin

/// Thread-safe cancellation token shared between a UI task and the blocking scanner loop.
final class ScanCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

/// High-throughput TCP connect scanner.
///
/// A single background thread drives hundreds of non-blocking `connect()` calls through `poll(2)`.
/// This avoids both thread-per-connection overhead and the cooperative-pool starvation that would
/// happen if blocking probes were launched as Swift concurrency tasks. Closed ports on a live host
/// answer with RST almost instantly, so discovering ports on a LAN host typically takes well under a second.
enum PortScanner {
    private struct Flight {
        let target: PortTarget
        let startedAt: Double
        let deadline: Double
    }

    static func monotonicNow() -> Double {
        var ts = timespec()
        clock_gettime(CLOCK_MONOTONIC_RAW, &ts)
        return Double(ts.tv_sec) + Double(ts.tv_nsec) / 1_000_000_000.0
    }

    static func scan<Targets: RandomAccessCollection & Sendable>(
        targets: Targets,
        timeout: TimeInterval = 0.35,
        concurrency: Int = 512,
        cancellation: ScanCancellation? = nil,
        progress: (@Sendable (Int, Int) -> Void)? = nil
    ) async -> [OpenPortResult] where Targets.Element == PortTarget, Targets.Index == Int {
        guard !targets.isEmpty else { return [] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let results = scanSync(
                    targets: targets,
                    timeout: timeout,
                    concurrency: max(16, min(concurrency, 900)),
                    cancellation: cancellation,
                    progress: progress
                )
                continuation.resume(returning: results)
            }
        }
    }

    // MARK: Blocking event loop

    private static func scanSync<Targets: RandomAccessCollection & Sendable>(
        targets: Targets,
        timeout: TimeInterval,
        concurrency: Int,
        cancellation: ScanCancellation?,
        progress: (@Sendable (Int, Int) -> Void)?
    ) -> [OpenPortResult] where Targets.Element == PortTarget, Targets.Index == Int {
        let total = targets.count
        var results: [OpenPortResult] = []
        var flights: [Int32: Flight] = [:]
        flights.reserveCapacity(concurrency)
        var nextIndex = 0
        var completed = 0
        var lastReportedPercent = -1
        var pollDescriptors: [pollfd] = []
        pollDescriptors.reserveCapacity(concurrency)

        func reportProgress(force: Bool = false) {
            guard let progress else { return }
            let percent = total > 0 ? Int(Double(completed) / Double(total) * 100) : 100
            if force || percent != lastReportedPercent {
                lastReportedPercent = percent
                progress(completed, total)
            }
        }

        func closeFlight(_ fd: Int32) {
            close(fd)
            flights.removeValue(forKey: fd)
        }

        func startConnection(_ target: PortTarget, now: Double) -> (fd: Int32, finished: Bool)? {
            let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
            guard fd >= 0 else { return nil }
            var noSignal: Int32 = 1
            _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
            let flags = fcntl(fd, F_GETFL, 0)
            if flags >= 0 {
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
            }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(target.port).bigEndian
            address.sin_addr = in_addr(s_addr: target.ipValue.bigEndian)
            let connectResult = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if connectResult == 0 {
                let elapsed = max(0, (monotonicNow() - now) * 1000)
                results.append(OpenPortResult(
                    ip: IPv4.string(target.ipValue),
                    port: target.port,
                    latencyMS: elapsed,
                    service: PortCatalog.serviceName(for: target.port)
                ))
                close(fd)
                return (fd, true)
            }
            let code = errno
            // Non-blocking connects report completion via POLLOUT + SO_ERROR. EINTR/EALREADY/
            // EWOULDBLOCK mean the handshake is still in progress and must not be treated as closed.
            if code == EINPROGRESS || code == EINTR || code == EALREADY || code == EWOULDBLOCK {
                return (fd, false)
            }
            close(fd)
            return (fd, true)
        }

        while nextIndex < total || !flights.isEmpty {
            if cancellation?.isCancelled == true { break }
            let now = monotonicNow()

            // Fill the in-flight window.
            while flights.count < concurrency, nextIndex < total {
                if cancellation?.isCancelled == true { break }
                let target = targets[nextIndex]
                nextIndex += 1
                guard let attempt = startConnection(target, now: now) else {
                    completed += 1
                    continue
                }
                if attempt.finished {
                    completed += 1
                } else {
                    flights[attempt.fd] = Flight(target: target, startedAt: now, deadline: now + timeout)
                }
                if completed % 64 == 0 { reportProgress() }
            }

            if flights.isEmpty {
                reportProgress()
                continue
            }

            // Wait for the earliest socket event or timeout.
            pollDescriptors.removeAll(keepingCapacity: true)
            var nearestDeadline = Double.greatestFiniteMagnitude
            for (fd, flight) in flights {
                pollDescriptors.append(pollfd(fd: fd, events: Int16(POLLOUT), revents: 0))
                if flight.deadline < nearestDeadline { nearestDeadline = flight.deadline }
            }
            let waitSeconds = max(0, min(0.05, nearestDeadline - monotonicNow()))
            let waitMilliseconds = Int32(max(1, waitSeconds * 1000))
            let ready = poll(&pollDescriptors, nfds_t(pollDescriptors.count), waitMilliseconds)
            let after = monotonicNow()
            if ready < 0 {
                if errno == EINTR { continue }
                break
            }

            if ready > 0 {
                for descriptor in pollDescriptors {
                    let revents = Int32(descriptor.revents)
                    guard revents & (POLLOUT | POLLERR | POLLHUP) != 0 else { continue }
                    let fd = descriptor.fd
                    guard let flight = flights[fd] else { continue }
                    var socketError: Int32 = 0
                    var errorLength = socklen_t(MemoryLayout<Int32>.size)
                    let gotError = getsockopt(fd, SOL_SOCKET, SO_ERROR, &socketError, &errorLength)
                    if gotError == 0, socketError == 0 {
                        let elapsed = max(0, (monotonicNow() - flight.startedAt) * 1000)
                        results.append(OpenPortResult(
                            ip: IPv4.string(flight.target.ipValue),
                            port: flight.target.port,
                            latencyMS: elapsed,
                            service: PortCatalog.serviceName(for: flight.target.port)
                        ))
                    }
                    closeFlight(fd)
                    completed += 1
                }
            }

            // Reap sockets that did not answer within the timeout (filtered / offline).
            // Skipping the scan when the earliest deadline has not passed avoids rebuilding an
            // array on every poll wakeup during large scans.
            if !flights.isEmpty, after >= nearestDeadline {
                var expired: [Int32] = []
                for (fd, flight) in flights where flight.deadline <= after {
                    expired.append(fd)
                }
                for fd in expired {
                    closeFlight(fd)
                    completed += 1
                }
            }
            reportProgress()
        }

        // Clean up on cancellation.
        for fd in flights.keys { close(fd) }
        flights.removeAll()
        reportProgress(force: true)

        return results.sorted { lhs, rhs in
            let left = IPv4.parse(lhs.ip) ?? 0
            let right = IPv4.parse(rhs.ip) ?? 0
            if left != right { return left < right }
            return lhs.port < rhs.port
        }
    }
}
