import Foundation

struct BrowserTabDescriptor: Equatable {
    var index: Int
    var title: String
    var isSelected: Bool
    var hasCloseButton: Bool
}

enum InitialTabCleanupDecision: Equatable {
    case closeTab(index: Int, isSelected: Bool, viaCloseButton: Bool)
    case waitForDeliveredTab
    case keepAllTabs
}

enum BrowserInitialTabCleanupPolicy {
    static let cleanupTimeout: TimeInterval = 0.65
    static let cleanupPollInterval: TimeInterval = 0.03

    private static let knownBlankTabTitles: Set<String> = [
        "",
        "new tab",
        "neuer tab",
        "nouvel onglet",
        "nueva pestaña",
        "nuova scheda",
        "novo separador",
        "nova aba",
        "nowa karta",
        "nieuwe tab",
        "ny flik",
        "ny fane",
        "uusi välilehti",
        "新しいタブ",
        "새 탭",
        "新标签页",
        "新分頁",
        "start page",
        "startseite",
        "page de démarrage",
        "página de inicio",
        "pagina iniziale",
        "スタートページ",
        "firefox home",
        "firefox-startseite",
        "untitled",
        "unbenannt",
        "sans titre",
        "about:newtab",
        "about:blank",
        "about:home",
        "chrome://newtab",
        "edge://newtab",
        "mozilla firefox",
        "firefox",
        "safari",
        "google chrome",
        "brave",
        "microsoft edge",
        "vivaldi",
        "zen",
        "librewolf",
        "waterfox",
        "orion",
        "arc"
    ]

    private static let closeButtonKeywords: [String] = [
        "close",
        "schließen",
        "schliessen",
        "fermer",
        "cerrar",
        "chiudi",
        "fechar",
        "zamknij",
        "sluiten",
        "stäng",
        "閉じる",
        "닫기",
        "关闭",
        "關閉"
    ]

    private static let excludedTabButtonKeywords: [String] = [
        "mute",
        "unmute",
        "audio",
        "sound",
        "play",
        "stumm",
        "ton",
        "ミュート",
        "音声",
        "pin",
        "anheften"
    ]

    private static let exactCloseTabMenuTitles: Set<String> = [
        "close tab",
        "tab schließen",
        "fermer l’onglet",
        "fermer l'onglet",
        "cerrar pestaña",
        "chiudi pannello",
        "chiudi scheda",
        "タブを閉じる"
    ]

    private static let excludedCloseTabMenuKeywords: [String] = [
        "window",
        "fenster",
        "fenêtre",
        "ventana",
        "finestra",
        "ウインドウ",
        "ウィンドウ",
        "all",
        "alle",
        "other",
        "andere",
        "duplicate",
        "doppelte",
        "multiple",
        "mehrere"
    ]

    static func decision(
        tabs: [BrowserTabDescriptor],
        initialTabTitle: String?,
        deliveredURLs: [URL]
    ) -> InitialTabCleanupDecision {
        guard !tabs.isEmpty else {
            return .waitForDeliveredTab
        }

        let firstTab = tabs[0]
        let firstIsBlank = isBlankNewTab(
            title: firstTab.title,
            initialTabTitle: initialTabTitle,
            deliveredURLs: deliveredURLs
        )

        if tabs.count == 1 {
            return firstIsBlank ? .waitForDeliveredTab : .keepAllTabs
        }

        guard firstIsBlank else {
            return .keepAllTabs
        }

        // Whether Tab 0 stayed selected (e.g. Firefox loadDivertedInBackground) or
        // became unselected (link tab active), closing the untouched blank Tab 0 when
        // >= 2 tabs exist removes the empty New Tab and activates the link tab.
        return .closeTab(
            index: firstTab.index,
            isSelected: firstTab.isSelected,
            viaCloseButton: firstTab.hasCloseButton
        )
    }

    static func isBlankNewTab(
        title: String,
        initialTabTitle: String?,
        deliveredURLs: [URL]
    ) -> Bool {
        let normalized = normalize(title)
        if knownBlankTabTitles.contains(normalized) {
            return true
        }
        guard let initialTabTitle else {
            return false
        }
        let normalizedInitial = normalize(initialTabTitle)
        guard !normalizedInitial.isEmpty, normalized == normalizedInitial else {
            return false
        }
        // Guard against custom-homepage collision with a delivered URL's own host.
        let deliveredHosts = deliveredURLs.compactMap { $0.host?.lowercased() }
        if deliveredHosts.contains(where: { host in
            !host.isEmpty && normalized.contains(host)
        }) {
            return false
        }
        return true
    }

    static func isCloseTabButton(
        title: String?,
        description: String?,
        subrole: String?,
        isOnlyButtonInTab: Bool
    ) -> Bool {
        if subrole == "AXCloseButton" {
            return true
        }
        let combined = "\(normalize(title ?? "")) \(normalize(description ?? ""))"
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if excludedTabButtonKeywords.contains(where: { combined.contains($0) }) {
            return false
        }
        if closeButtonKeywords.contains(where: { combined.contains($0) }) {
            return true
        }
        return isOnlyButtonInTab && combined.isEmpty
    }

    static func isCloseTabMenuItem(
        title: String?,
        commandChar: String?,
        commandModifiers: Int?,
        enabled: Bool?
    ) -> Bool {
        if enabled == false {
            return false
        }
        let normalizedTitle = normalize(title ?? "")
            .replacingOccurrences(of: "…", with: "")
            .replacingOccurrences(of: "...", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if excludedCloseTabMenuKeywords.contains(where: { normalizedTitle.contains($0) }) {
            return false
        }
        if let commandChar,
           commandChar.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "W" {
            let modifiers = commandModifiers ?? ApplicationMenuCommandPolicy.menuNoModifiers
            if modifiers == ApplicationMenuCommandPolicy.menuNoModifiers {
                return true
            }
        }
        return exactCloseTabMenuTitles.contains(normalizedTitle)
    }

    private static func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
