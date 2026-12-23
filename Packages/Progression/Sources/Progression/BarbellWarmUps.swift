/// Picks two warm-up weights for a barbell lift that are quick to load on the way to the working weight.
///
/// The first is about 60% of the working weight and the second about 80%. The pair is chosen together, for
/// the fewest plates taken off and put on in total, from the empty bar to the working weight.
enum BarbellWarmUps {
    static let emptyBar = 45.0

    /// Plates on one side of the bar, from the inside out. Never a bigger plate outside a smaller one.
    private typealias Stack = [Double]

    private static let plates = [45, 25, 10, 5, 2.5]
    /// Of each plate, on each side. Exceeded only when a weight can't be loaded otherwise.
    private static let usualLimit = 3

    /// - Returns: the two weights. `nil` where the warm-up would be the empty bar again.
    static func pick(for working: Double) -> (middle: Double?, last: Double?) {
        // A weight that plates can't make is treated as the one just below it.
        let working = emptyBar + max(0, ((working - emptyBar) / 5).rounded(.down)) * 5
        let limit = max(usualLimit, Int(((working - emptyBar) / 2 / plates.reduce(0, +)).rounded(.up)))

        /// Loadable weights near a share of the working weight, each with every way to load it.
        func options(_ share: Double, within: Double) -> [(weight: Double, stacks: [Stack])] {
            let near = stride(from: emptyBar, to: working, by: 5)
                .filter { abs($0 - share * working) <= within * working + 0.001 }
                .map { ($0, stacks(for: $0, limit: limit)) }
            // Nothing is light enough, so stay with the empty bar.
            return near.isEmpty ? [(emptyBar, [[]])] : near
        }

        let middles = options(0.6, within: 0.1)
        let full = stacks(for: working, limit: limit)
        // From each way to load the last warm-up, the fewest plates handled to reach the working weight.
        let lasts = options(0.8, within: 0.05).map { last in
            (last.weight, last.stacks.map { stack in (stack, full.map { handled(from: stack, to: $0) }.min()!) })
        }

        var best: (handled: Int, distance: Double, middle: Double, last: Double)?
        for middle in middles {
            for (last, stacks) in lasts where last >= middle.weight {
                let handled = middle.stacks.map { first in
                    first.count + stacks.map { Self.handled(from: first, to: $0.0) + $0.1 }.min()!
                }.min()!
                let distance = abs(middle.weight - 0.6 * working) + abs(last - 0.8 * working)
                let pair = (handled, distance, middle.weight, last)
                if best == nil || pair < best! { best = pair }
            }
        }
        return (best.map(\.middle).flatMap(unlessEmptyBar), best.map(\.last).flatMap(unlessEmptyBar))
    }

    private static func unlessEmptyBar(_ weight: Double) -> Double? { weight > emptyBar ? weight : nil }

    /// Plates come off from the outside until what's left begins the next stack. Then the rest go on.
    private static func handled(from old: Stack, to new: Stack) -> Int {
        let kept = zip(old, new).prefix { $0 == $1 }.count
        return old.count + new.count - 2 * kept
    }

    private static func stacks(for weight: Double, limit: Int) -> [Stack] {
        func fill(_ side: Double, _ plates: ArraySlice<Double>) -> [Stack] {
            if side == 0 { return [[]] }
            guard let plate = plates.first else { return [] }
            return (0...min(limit, Int(side / plate))).flatMap { count in
                fill(side - Double(count) * plate, plates.dropFirst()).map {
                    Array(repeating: plate, count: count) + $0
                }
            }
        }
        return fill((weight - emptyBar) / 2, plates[...])
    }
}
