import Foundation

/// Rows of cells below a name, as round as possible, and the disc around them.
struct DiscRows {
    private(set) var radius = 0.0
    private(set) var titleY = 0.0
    /// The middle of each cell, seen from the middle of the disc.
    private(set) var places: [CGPoint] = []

    init(cells: Int, cell: CGSize, title: CGSize, padding: Double) {
        var inner = max(title.width / 2, min(cell.width, cell.height) / 2)
        while true {
            if let rows = Self.rows(cells: cells, cell: cell, title: title, inner: inner) {
                radius = inner + padding
                place(rows, cell: cell, title: title)
                return
            }
            inner += 1
        }
    }

    /// How many cells each row gets, or nothing if a disc of this size is too small.
    private static func rows(cells: Int, cell: CGSize, title: CGSize, inner: Double) -> [Int]? {
        var best: [Int]?
        var bestCount = 0
        for count in 0...max(cells, 1) {
            let top = -(title.height + Double(count) * cell.height) / 2
            guard top > -inner, title.width == 0 || width(at: top, in: inner) >= title.width else {
                break
            }
            let rows = (0..<count).map { row in
                let start = top + title.height + Double(row) * cell.height
                // The corners of a cell are empty.
                let far = max(abs(start + cell.height * 0.12), abs(start + cell.height * 0.88))
                return far < inner ? Int((width(at: far, in: inner) + cell.width * 0.2) / cell.width) : 0
            }
            let total = rows.reduce(0, +)
            if total >= cells, !rows.contains(0), best == nil || total > bestCount {
                best = rows
                bestCount = total
            }
        }
        return best.map { shortened($0, to: cells) }
    }

    private static func width(at y: Double, in inner: Double) -> Double {
        2 * max(inner * inner - y * y, 0).squareRoot()
    }

    /// Takes away places that nobody needs, always from the longest row.
    private static func shortened(_ rows: [Int], to cells: Int) -> [Int] {
        var rows = rows
        while rows.reduce(0, +) > cells, let longest = rows.max(), let index = rows.lastIndex(of: longest) {
            rows[index] -= 1
        }
        return rows
    }

    private mutating func place(_ rows: [Int], cell: CGSize, title: CGSize) {
        let top = -(title.height + Double(rows.count) * cell.height) / 2
        titleY = top + title.height / 2
        for (row, count) in rows.enumerated() {
            for column in 0..<count {
                places.append(CGPoint(
                    x: (Double(column) - Double(count - 1) / 2) * cell.width,
                    y: top + title.height + (Double(row) + 0.5) * cell.height
                ))
            }
        }
    }
}
