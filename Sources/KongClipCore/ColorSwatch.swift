import Foundation

/// An sRGB colour parsed from a single hex token such as `#RGB`, `#RRGGBB` or `#RRGGBBAA`.
public struct ColorSwatch: Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public static func parse(_ string: String) -> ColorSwatch? {
        let token = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.hasPrefix("#") else { return nil }
        let hex = Array(token.dropFirst())
        guard [3, 6, 8].contains(hex.count), hex.allSatisfy(\.isHexDigit) else { return nil }
        let pairs: [String]
        if hex.count == 3 {
            pairs = hex.map { String([$0, $0]) }
        } else {
            pairs = stride(from: 0, to: hex.count, by: 2).map { String(hex[$0..<$0 + 2]) }
        }
        let values = pairs.compactMap { UInt8($0, radix: 16) }.map { Double($0) / 255 }
        guard values.count == pairs.count else { return nil }
        return ColorSwatch(r: values[0], g: values[1], b: values[2], a: values.count == 4 ? values[3] : 1)
    }
}
