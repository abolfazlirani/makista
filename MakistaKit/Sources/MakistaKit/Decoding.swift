import Foundation

// Settings files outlive versions. A missing field takes its default and an unreadable item is left out,
// so one unknown value never costs the user the rest of their settings.

/// Decodes to nil instead of failing.
public struct Lossy<T: Decodable>: Decodable {
    public let value: T?
    public init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

public extension KeyedDecodingContainer {
    func read<T: Decodable>(_ key: Key, _ fallback: @autoclosure () -> T) -> T { (try? decodeIfPresent(T.self, forKey: key)) ?? fallback() }
    /// The readable items of a list, or the fallback when there is no list.
    func readList<T: Decodable>(_ key: Key, _ fallback: @autoclosure () -> [T]) -> [T] {
        (try? decodeIfPresent([Lossy<T>].self, forKey: key))?.compactMap(\.value) ?? fallback()
    }
}
