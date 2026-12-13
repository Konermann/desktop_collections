# Desktop Collections Module Connections

This view groups the current source files by responsibility. Solid arrows show ownership or primary control flow; dashed arrows cross into macOS, private APIs, or the local filesystem.

```mermaid
flowchart TB
    MAIN["main.swift"] --> DELEGATE["AppDelegate"]
    DELEGATE -->|owns| APP["AppCoordinator<br/>composition root + lifecycle"]

    APP -->|owns| SETTINGS["SettingsService<br/>current AppSettings"]
    APP -->|owns| HOTKEYS["HotKeyCoordinator"]
    APP -->|owns| WINDOW["SettingsWindowCoordinator"]
    APP -->|owns| COLLECTIONS["Collections feature<br/>controllers + actions"]
    APP -->|owns| SWITCHER["SwitcherCoordinator"]
    APP -->|owns| LINKS["LinkRoutingController<br/>collection-aware HTTP/HTTPS routing"]
    APP -->|owns| SPACES["SpaceService"]
    APP -->|owns| SYSTEM["SystemController"]
    APP -->|owns| DIAGNOSTICS["Spaces diagnostics"]

    HOTKEYS --> COLLECTIONS
    HOTKEYS --> SWITCHER
    HOTKEYS --> WINDOW

    WINDOW --> SHELL["SwiftUI settings shell<br/>AppKit tab hosts"]
    SHELL --> COLLECTIONS
    SHELL --> SHORTCUTS["Shortcut settings"]
    SHELL --> ASSIGNMENT["Switcher assignment UI"]
    SHELL --> LINKS
    SHELL --> SYSTEM
    SHELL --> DIAGNOSTICS

    COLLECTIONS -->|select / rename / reorder| SETTINGS
    COLLECTIONS -->|apply collection| SPACE_SWITCH["SpaceSwitcher"]
    SHORTCUTS --> SETTINGS
    ASSIGNMENT --> SETTINGS
    ASSIGNMENT -->|available apps| DISCOVERY
    COLLECTIONS --> LINKS
    LINKS --> SETTINGS
    LINKS -->|browser identities| DISCOVERY
    SYSTEM --> SETTINGS
    DIAGNOSTICS --> SETTINGS

    subgraph SW["App switcher subsystem"]
        SWITCHER --> SESSION["Coordinator runtime state<br/>rows, selection, caches"]
        SWITCHER --> DISCOVERY["Discovery + identity"]
        DISCOVERY --> MODEL["SwitcherModelBuilder"]
        MODEL --> SESSION
        SESSION --> INPUT["Input + search + selection"]
        SESSION --> RENDER["Layout + rendering"]
        PLACEMENT["Placement status"] --> RENDER
        INPUT --> ACTIVATE["Activation controller/service"]
        ACTIVATE --> PLACEMENT
        ASSIGNMENT --> DISCOVERY
    end

    SPACES -->|display/desktop cache| COLLECTIONS
    SPACES -->|space IDs| PLACEMENT
    ACTIVATE -->|apply non-target displays| COLLECTIONS

    SETTINGS --> STORE["SettingsStore"]
    STORE -.-> SECURE["SecureLocalStorage<br/>settings.json"]

    subgraph MAC["macOS and private boundaries"]
        CARBON["Carbon EventHotKey"]
        WORKSPACE["NSWorkspace / running apps / launch"]
        EVENTS["CGEvent + Accessibility trust"]
        WINDOWS["CGWindowList"]
        SLS["SkyLight / SLS private APIs<br/>Mission Control AX"]
        LOGIN["SMAppService"]
        LAUNCH_SERVICES["NSWorkspace<br/>URL handlers + targeted open"]
        PARALL["Parall shortcut bundles<br/>sanitized process markers"]
    end

    HOTKEYS -.-> CARBON
    DISCOVERY -.-> WORKSPACE
    DISCOVERY -.-> PARALL
    ACTIVATE -.-> WORKSPACE
    LINKS -.-> LAUNCH_SERVICES
    LINKS -.-> PARALL
    SPACE_SWITCH -.-> EVENTS
    PLACEMENT -.-> WINDOWS
    PLACEMENT -.-> SLS
    SPACES -.-> SLS
    DIAGNOSTICS -.-> SLS
    SYSTEM -.-> LOGIN

```

## Settings And State Flow

```mermaid
flowchart LR
    UI["Settings tabs / hotkey actions"] -->|mutate| SERVICE["SettingsService.current"]
    SERVICE -->|save| STORE["SettingsStore"]
    STORE -->|secure atomic write| JSON["~/Library/Application Support/Desktop Collections/settings.json"]
    JSON -->|launch load + migration| STORE
    STORE --> SERVICE
    SERVICE -->|AppCoordinator.settings| FEATURES["Collections, switcher, spaces, system"]
    FEATURES -->|derived runtime model| SESSION["SwitcherCoordinator + SpaceService caches"]
```

## Legend

- Subgraphs group the app switcher subsystem and macOS/private boundaries.
- Solid edges show lifecycle ownership or primary control and state flow.
- Dashed edges cross operating-system, private API, external-app, or filesystem boundaries.
- Arrows describe major dependencies, not every target/action callback between individual views.

## Key Observations

- [`AppCoordinator.swift`](../../Sources/DesktopCollections/App/AppCoordinator.swift) is the composition root. [`AppDelegate.swift`](../../Sources/DesktopCollections/App/AppDelegate.swift) only forwards application lifecycle events.
- Settings UI is a SwiftUI shell hosting AppKit tab content: [`SettingsWindowCoordinator.swift`](../../Sources/DesktopCollections/Settings/SettingsWindowCoordinator.swift) routes each tab to its owning controller.
- Persistent configuration has one main path: controllers mutate [`SettingsService.swift`](../../Sources/DesktopCollections/Settings/SettingsService.swift), which delegates JSON persistence and migration to [`SettingsStore.swift`](../../Sources/DesktopCollections/Settings/SettingsStore.swift).
- [`SwitcherCoordinator.swift`](../../Sources/DesktopCollections/Switcher/State/SwitcherCoordinator.swift) directly owns switcher runtime state and the specialized discovery, input, rendering, placement, activation, search, and assignment controllers.
- [`LinkRoutingController.swift`](../../Sources/DesktopCollections/Links/LinkRoutingController.swift) receives HTTP/HTTPS URLs and delegates deterministic browser selection to [`LinkRoutingPolicy.swift`](../../Sources/DesktopCollections/Links/LinkRoutingPolicy.swift). [`LinkBrowserResolver.swift`](../../Sources/DesktopCollections/Links/LinkBrowserResolver.swift) reuses switcher identities and exact Parall bundle paths.
- Spaces are split between public/synthetic behavior in [`SpaceSwitcher.swift`](../../Sources/DesktopCollections/Spaces/SpaceSwitcher.swift) and the private SkyLight/SLS plus Mission Control Accessibility boundary in [`HammerspoonSpaces.swift`](../../Sources/DesktopCollections/Spaces/HammerspoonSpaces.swift).
- App identity starts with `NSWorkspace`, then [`SwitcherDiscoveryController.swift`](../../Sources/DesktopCollections/Switcher/Discovery/SwitcherDiscoveryController.swift) and the identity controllers reconcile bundle IDs, launch paths, running processes, and Parall shortcut metadata before [`SwitcherModelBuilder.swift`](../../Sources/DesktopCollections/Switcher/Discovery/SwitcherModelBuilder.swift) builds collection rows.
