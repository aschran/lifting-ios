import Foundation

/// A moment as written in files: local time with its offset, such as "2030-01-07T18:02:11-05:00".
/// Keeping the offset means a file reads the same wherever the phone is later.
public struct Stamp: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let date: Date
    let offset: Int

    public init(_ date: Date, in zone: TimeZone = .current) {
        self.date = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        offset = zone.secondsFromGMT(for: date) / 60 * 60
    }

    public var day: CalendarDay { CalendarDay(number: Int((date.timeIntervalSince1970 + Double(offset)) / 86400)) }

    public var description: String {
        let local = Int(date.timeIntervalSince1970) + offset
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        let time = local % 86400
        let zone = abs(offset) / 60
        return "\(CalendarDay(number: local / 86400))T\(two(time / 3600)):\(two(time / 60 % 60)):\(two(time % 60))"
            + (offset < 0 ? "-" : "+") + "\(two(zone / 60)):\(two(zone % 60))"
    }

    public init?(_ text: String) {
        let parts = text.split(separator: "T", maxSplits: 1)
        guard parts.count == 2, parts[1].count == 14, let day = CalendarDay(String(parts[0])) else { return nil }
        let time = Array(parts[1])
        func number(_ i: Int) -> Int? { Int(String(time[i...(i + 1)])) }
        guard let h = number(0), let m = number(3), let s = number(6), let zh = number(9), let zm = number(12),
              time[8] == "+" || time[8] == "-" else { return nil }
        offset = (time[8] == "-" ? -1 : 1) * (zh * 3600 + zm * 60)
        date = Date(timeIntervalSince1970: Double(day.number * 86400 + h * 3600 + m * 60 + s - offset))
    }

    public static func < (a: Self, b: Self) -> Bool { a.date < b.date }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let stamp = Self(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a time: \(text)")
        }
        self = stamp
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
