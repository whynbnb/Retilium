import Foundation
import Observation

@MainActor
@Observable
final class SystemInfoViewModel {
    var snapshot: SystemSnapshot?
    var isLoading = false
    var errorMessage: String?

    @ObservationIgnored private var hasLoaded = false

    var network: NetworkSnapshot? { snapshot?.network }

    func loadIfNeeded() async {
        guard !hasLoaded, !isLoading else { return }
        await reload()
    }

    func reload() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        let fresh = await SystemInfoService.load()
        snapshot = fresh
        isLoading = false
        hasLoaded = true
    }
}
