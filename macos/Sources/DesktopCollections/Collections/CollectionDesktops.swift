import Foundation

/// The desktops of each display, with the numbers of macOS and the Spaces behind them. macOS counts across all
/// displays, so one more desktop on the first display changes the numbers on the others.
typealias DesktopNumbers = [String: [Int: SpaceID]]

/// Decides which collection has which desktops, and keeps it that way when macOS counts differently.
enum CollectionDesktops {
    // MARK: Start

    /// On the first start, each desktop becomes a collection.
    static func collectionCount(displays: [DisplayInfo], desktops: DesktopNumbers) -> Int {
        desktops.values.map(\.count).max() ?? max(1, 9 / max(displays.count, 1))
    }

    /// The first desktop of each display goes to the first collection, and so on. If there are too few, the
    /// remaining collections share the last one.
    static func inOrder(
        collectionIndex: Int,
        collectionCount: Int,
        displays: [DisplayInfo],
        desktops: DesktopNumbers
    ) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: displays.enumerated().map { displayIndex, display in
            // Without "Displays have separate Spaces", all displays show the desktop of the first one.
            let numbers = (desktops[display.id] ?? desktops.values.first ?? [:]).keys.sorted()
            let number = numbers.isEmpty
                ? displayIndex * collectionCount + collectionIndex + 1
                : numbers[min(collectionIndex, numbers.count - 1)]
            return (display.id, number)
        })
    }

    // MARK: New numbers

    /// Every collection and every name stays with its Space.
    /// - Returns: Whether something has changed.
    static func follow(
        _ settings: inout AppSettings,
        displays: [DisplayInfo],
        from old: DesktopNumbers,
        to new: DesktopNumbers
    ) -> Bool {
        let configurations = settings.configurations
        let names = settings.desktopNames
        for (displayID, desktops) in new {
            let known = old[displayID] ?? [:]
            // A number that did not exist means that macOS had not counted all desktops yet.
            guard configurations.allSatisfy({ $0.assignments[displayID].map { known[$0] != nil } ?? true }) else {
                continue
            }
            for index in configurations.indices {
                if let number = configurations[index].assignments[displayID],
                   let newNumber = desktops.number(of: known[number]) {
                    settings.configurations[index].assignments[displayID] = newNumber
                }
            }
        }
        settings.desktopNames = names.map { moved($0, from: old, to: new) }
        fit(&settings, displays: displays, desktops: new)
        return settings.configurations != configurations || settings.desktopNames != names
    }

    private static func moved(
        _ names: [String: String],
        from old: DesktopNumbers,
        to new: DesktopNumbers
    ) -> [String: String] {
        var moved: [String: String] = [:]
        var others: [String: String] = [:]
        for (key, name) in names {
            let spaceID = Int(key).flatMap { number in old.values.lazy.compactMap { $0[number] }.first }
            if let number = new.values.lazy.compactMap({ $0.number(of: spaceID) }).first {
                moved[String(number)] = name
            } else {
                others[key] = name
            }
        }
        return moved.merging(others) { moved, _ in moved }
    }

    /// Gives new displays their numbers and corrects numbers that a display does not have. Those come from
    /// another arrangement of the displays, so all numbers of the display move until the lowest one is its first.
    static func fit(_ settings: inout AppSettings, displays: [DisplayInfo], desktops: DesktopNumbers) {
        for (displayID, spaces) in desktops {
            let numbers = settings.configurations.compactMap { $0.assignments[displayID] }
            guard let first = spaces.keys.min(), let lowest = numbers.min(),
                  numbers.contains(where: { spaces[$0] == nil }) else {
                continue
            }
            for index in settings.configurations.indices {
                settings.configurations[index].assignments[displayID]? += first - lowest
            }
        }
        let count = max(settings.configurations.count, collectionCount(displays: displays, desktops: desktops))
        for index in settings.configurations.indices {
            settings.configurations[index].assignments.merge(
                inOrder(collectionIndex: index, collectionCount: count, displays: displays, desktops: desktops)
            ) { present, _ in present }
        }
    }

    // MARK: Changes

    /// Desktops that no collection uses.
    static func unused(beside collections: [DesktopConfiguration], in desktops: DesktopNumbers) -> DesktopNumbers {
        Dictionary(uniqueKeysWithValues: desktops.map { displayID, spaces in
            let used = Set(collections.compactMap { $0.assignments[displayID] })
            return (displayID, spaces.filter { !used.contains($0.key) })
        })
    }

    /// The first desktop on each display that no collection uses.
    static func free(beside collections: [DesktopConfiguration], in desktops: DesktopNumbers) -> [String: Int] {
        unused(beside: collections, in: desktops).compactMapValues { $0.keys.min() }
    }

    /// The Spaces that no other collection uses. Each display has to keep one.
    static func own(
        of collection: DesktopConfiguration,
        beside others: [DesktopConfiguration],
        in desktops: DesktopNumbers
    ) -> [SpaceID] {
        let unused = unused(beside: others, in: desktops)
        return desktops.keys.sorted().compactMap { displayID in
            guard desktops[displayID, default: [:]].count > 1 else {
                return nil
            }
            return collection.assignments[displayID].flatMap { unused[displayID]?[$0] }
        }
    }

    /// Gives these collections a free desktop wherever they have none or share one with an earlier collection.
    /// - Returns: How many desktops each display lacks.
    static func separate(
        _ ids: Set<UUID>,
        of collections: inout [DesktopConfiguration],
        in desktops: DesktopNumbers
    ) -> [String: Int] {
        var missing: [String: Int] = [:]
        for (displayID, spaces) in desktops {
            for index in collections.indices where ids.contains(collections[index].id) {
                let number = collections[index].assignments[displayID]
                let isShared = collections[..<index].contains { $0.assignments[displayID] == number }
                if let number, spaces[number] != nil, !isShared {
                    continue
                }
                if let free = free(beside: collections, in: [displayID: spaces])[displayID] {
                    collections[index].assignments[displayID] = free
                } else {
                    missing[displayID, default: 0] += 1
                }
            }
        }
        return missing
    }
}

extension [Int: SpaceID] {
    func number(of spaceID: SpaceID?) -> Int? {
        spaceID.flatMap { spaceID in first { $0.value == spaceID }?.key }
    }
}
