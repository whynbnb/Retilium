import Foundation
import Network
import dnssd

/// Inferred Local Network privacy status on macOS 15+.
///
/// `unknown` means macOS has not produced a decision yet (for example the prompt is still on
/// screen, or there is no usable local network path). Callers should not treat it as a denial.
enum LocalNetworkAuthorization: Equatable, Sendable {
    case unknown
    case authorized
    case denied
}

/// macOS does not expose a public API that returns the Local Network privacy decision directly.
/// A lightweight Bonjour browse is the supported way to observe it: `NWBrowser` only reaches
/// `.ready` when local network access is allowed, and reports a DNS `PolicyDenied` error (or a
/// POSIX permission error) when the user denied access. Starting the browser is also what makes
/// macOS present the Local Network prompt the first time the feature is used.
enum LocalNetworkPermission {
    /// A service type already declared in `NSBonjourServices`; the browser becomes `.ready`
    /// whether or not any instance of this type is currently advertised.
    static let browseType = "_http._tcp"

    static func isPolicyDenied(_ error: NWError) -> Bool {
        switch error {
        case .dns(let code):
            return code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied)
        case .posix(let code):
            return code == .EPERM || code == .EACCES
        default:
            return false
        }
    }
}

/// Long-lived `NWBrowser` that reports Local Network authorization transitions on the main actor
/// through its handler. Keeping the browser alive (rather than timing out a one-shot probe)
/// means that allowing the system prompt, or granting access later in System Settings, is picked
/// up as soon as the system updates the decision.
final class LocalNetworkMonitor: @unchecked Sendable {
    typealias StatusHandler = @Sendable (LocalNetworkAuthorization) -> Void

    private let queue = DispatchQueue(label: "me.whynbnb.retilium.local-network-permission", qos: .utility)
    private let handler: StatusHandler
    private var browser: NWBrowser?
    private var generation = 0
    private var lastStatus: LocalNetworkAuthorization = .unknown
    private var retryWorkItem: DispatchWorkItem?

    init(handler: @escaping StatusHandler) {
        self.handler = handler
    }

    /// Starts watching if not already running.
    func start() {
        queue.async { [weak self] in
            guard let self, self.browser == nil else { return }
            self.startBrowser()
        }
    }

    /// Recreates the browser so the system is queried again. Used when returning from System
    /// Settings, where a previously denied browser is not guaranteed to revisit its decision.
    func restart() {
        queue.async { [weak self] in
            guard let self else { return }
            self.cancelBrowser()
            self.startBrowser()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.cancelBrowser()
        }
    }

    // MARK: Private (always on `queue`)

    private func cancelBrowser() {
        retryWorkItem?.cancel()
        retryWorkItem = nil
        generation += 1
        browser?.cancel()
        browser = nil
    }

    private func startBrowser() {
        generation += 1
        let currentGeneration = generation
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = false
        let browser = NWBrowser(
            for: .bonjour(type: LocalNetworkPermission.browseType, domain: "local."),
            using: parameters
        )
        self.browser = browser
        browser.stateUpdateHandler = { [weak self] state in
            guard let self, self.generation == currentGeneration else { return }
            self.handle(state, generation: currentGeneration)
        }
        browser.start(queue: queue)
    }

    private func handle(_ state: NWBrowser.State, generation currentGeneration: Int) {
        switch state {
        case .ready:
            publish(.authorized)
        case .waiting(let error):
            if LocalNetworkPermission.isPolicyDenied(error) {
                publish(.denied)
            }
        case .failed(let error):
            if LocalNetworkPermission.isPolicyDenied(error) {
                publish(.denied)
            } else {
                scheduleRetry(generation: currentGeneration)
            }
        case .setup, .cancelled:
            break
        @unknown default:
            break
        }
    }

    private func scheduleRetry(generation currentGeneration: Int) {
        guard retryWorkItem == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.generation == currentGeneration else { return }
            self.retryWorkItem = nil
            self.cancelBrowser()
            self.startBrowser()
        }
        retryWorkItem = item
        queue.asyncAfter(deadline: .now() + 2.0, execute: item)
    }

    private func publish(_ status: LocalNetworkAuthorization) {
        guard status != lastStatus else { return }
        lastStatus = status
        handler(status)
    }
}
