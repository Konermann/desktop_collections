import Foundation

enum OnboardingPolicy {
    static let currentVersion = 1

    static func requiresOnboarding(settings: AppSettings) -> Bool {
        (settings.onboardingVersion ?? 0) < currentVersion
    }
}

struct OnboardingChoices {
    var requestAccessibility = true
    var startAtLogin = true
    /// Web links and links to editors.
    var routeLinks = true
    var storeUsageStatistics = true
    var installUpdates = false
}
