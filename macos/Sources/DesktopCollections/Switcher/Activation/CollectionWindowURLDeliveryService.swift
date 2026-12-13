import AppKit
import Foundation

enum CollectionWindowURLDeliveryMode: Equatable {
    case browserCurrentTab
    case applicationOpenEvent
}

final class CollectionWindowURLDeliveryService {
    private let inputSender: ApplicationInputSender
    private let activationService: SwitcherActivationService

    init(
        inputSender: ApplicationInputSender,
        activationService: SwitcherActivationService
    ) {
        self.inputSender = inputSender
        self.activationService = activationService
    }

    func deliver(
        _ urls: [URL],
        to application: NSRunningApplication,
        mode: CollectionWindowURLDeliveryMode,
        completion: @escaping (Bool) -> Void
    ) {
        if mode == .applicationOpenEvent {
            completion(urls.isEmpty || activationService.openURLs(urls, in: application))
            return
        }
        guard let firstURL = urls.first else {
            completion(true)
            return
        }
        guard inputSender.postURLInCurrentTab(firstURL, to: application.processIdentifier) else {
            completion(false)
            return
        }

        let remainingURLs = Array(urls.dropFirst())
        guard !remainingURLs.isEmpty else {
            completion(true)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [activationService, application] in
            completion(activationService.openURLs(remainingURLs, in: application))
        }
    }
}
