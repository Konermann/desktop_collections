import AppKit
import CoreServices
import Foundation

final class DefaultURLHandlerService {
    private let schemes: [String]
    private let verificationDelay: TimeInterval = 0.2

    init(schemes: [String]) {
        self.schemes = schemes
    }

    func register(_ applicationURL: URL) {
        let status = LSRegisterURL(applicationURL.standardizedFileURL as CFURL, true)
        guard status != noErr else {
            return
        }
        desktopCollectionsDebugLog(
            "Launch Services registration failed path=\(applicationURL.path) status=\(status)",
            category: "Links"
        )
    }

    func defaultApplicationURL(for scheme: String) -> URL? {
        URL(string: "\(scheme)://desktopcollections.invalid").flatMap {
            NSWorkspace.shared.urlForApplication(toOpen: $0)
        }
    }

    func defaultBundleIdentifier(for scheme: String) -> String? {
        if let applicationURL = defaultApplicationURL(for: scheme),
           let identifier = Bundle(url: applicationURL)?.bundleIdentifier {
            return identifier
        }

        // This fallback can still identify a stale handler whose app bundle no longer exists.
        return LSCopyDefaultHandlerForURLScheme(scheme as CFString)?
            .takeRetainedValue() as String?
    }

    func isDefaultHandler(_ applicationURL: URL, for scheme: String) -> Bool {
        guard let targetIdentifier = Bundle(url: applicationURL)?.bundleIdentifier else {
            return false
        }
        return defaultBundleIdentifier(for: scheme) == targetIdentifier
    }

    func setDefaultHandlers(
        to applicationURL: URL,
        completion: @escaping (Error?) -> Void
    ) {
        let applicationURL = applicationURL.standardizedFileURL
        guard let targetIdentifier = Bundle(url: applicationURL)?.bundleIdentifier else {
            completion(DefaultURLHandlerError.missingBundleIdentifier(applicationURL))
            return
        }

        register(applicationURL)
        applyNextScheme(
            schemes[...],
            applicationURL: applicationURL,
            targetIdentifier: targetIdentifier,
            firstError: nil,
            completion: completion
        )
    }

    private func applyNextScheme(
        _ remainingSchemes: ArraySlice<String>,
        applicationURL: URL,
        targetIdentifier: String,
        firstError: Error?,
        completion: @escaping (Error?) -> Void
    ) {
        if handlersMatch(targetIdentifier) {
            completionOnMain(nil, completion: completion)
            return
        }

        let currentIdentifiers = Dictionary(uniqueKeysWithValues: schemes.compactMap { scheme in
            defaultBundleIdentifier(for: scheme).map { (scheme, $0) }
        })
        guard let scheme = LinkRoutingPolicy.nextDefaultHandlerScheme(
            in: Array(remainingSchemes),
            targetBundleIdentifier: targetIdentifier,
            currentBundleIdentifiers: currentIdentifiers
        ) else {
            let error = firstError ?? DefaultURLHandlerError.associationDidNotChange(targetIdentifier)
            completionOnMain(error, completion: completion)
            return
        }

        let nextSchemes = remainingSchemes.drop { $0 != scheme }.dropFirst()

        NSWorkspace.shared.setDefaultApplication(
            at: applicationURL,
            toOpenURLsWithScheme: scheme
        ) { [weak self] error in
            guard let self else {
                return
            }
            if let error {
                self.logAssociationError(error, scheme: scheme, targetIdentifier: targetIdentifier)
            }

            // One web-scheme request can update both associations. Verify state before
            // issuing another request, because a redundant request can report permErr.
            DispatchQueue.main.asyncAfter(deadline: .now() + self.verificationDelay) {
                self.applyNextScheme(
                    nextSchemes,
                    applicationURL: applicationURL,
                    targetIdentifier: targetIdentifier,
                    firstError: firstError ?? error,
                    completion: completion
                )
            }
        }
    }

    private func handlersMatch(_ targetIdentifier: String) -> Bool {
        schemes.allSatisfy { defaultBundleIdentifier(for: $0) == targetIdentifier }
    }

    private func completionOnMain(
        _ error: Error?,
        completion: @escaping (Error?) -> Void
    ) {
        if Thread.isMainThread {
            completion(error)
        } else {
            DispatchQueue.main.async {
                completion(error)
            }
        }
    }

    private func logAssociationError(
        _ error: Error,
        scheme: String,
        targetIdentifier: String
    ) {
        let error = error as NSError
        let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        desktopCollectionsDebugLog(
            "default handler request scheme=\(scheme) target=\(targetIdentifier) " +
                "error=\(error.domain):\(error.code) underlying=" +
                "\(underlying?.domain ?? "none"):\(underlying?.code ?? 0)",
            category: "Links"
        )
    }
}

private enum DefaultURLHandlerError: LocalizedError {
    case missingBundleIdentifier(URL)
    case associationDidNotChange(String)

    var errorDescription: String? {
        switch self {
        case .missingBundleIdentifier(let applicationURL):
            return "\(applicationURL.lastPathComponent) has no bundle identifier."
        case .associationDidNotChange(let bundleIdentifier):
            return "macOS did not assign web links to \(bundleIdentifier)."
        }
    }
}
