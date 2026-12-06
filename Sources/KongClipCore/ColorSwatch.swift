import Foundation

/// An sRGB colour parsed from CSS hex (`#RGB`, `#RGBA`, `#RRGGBB`, `#RRGGBBAA`),
/// `rgb(...)` / `rgba(...)`, or `hsl(...)` / `hsla(...)`.
public struct ColorSwatch: Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r.isFinite ? min(max(r, 0), 1) : 0
        self.g = g.isFinite ? min(max(g, 0), 1) : 0
        self.b = b.isFinite ? min(max(b, 0), 1) : 0
        self.a = a.isFinite ? min(max(a, 0), 1) : 1
    }

    public static func parse(_ string: String) -> ColorSwatch? {
        let token = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.hasPrefix("#") {
            return parseHex(token)
        }
        let lower = token.lowercased()
        if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") {
            return parseRGB(lower)
        }
        if lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(") {
            return parseHSL(lower)
        }
        return nil
    }

    public var hexString: String {
        let ri = Int((r * 255).rounded())
        let gi = Int((g * 255).rounded())
        let bi = Int((b * 255).rounded())
        if a < 0.999 {
            let ai = Int((a * 255).rounded())
            return String(format: "#%02X%02X%02X%02X", ri, gi, bi, ai)
        }
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }

    public var rgbString: String {
        let ri = Int((r * 255).rounded())
        let gi = Int((g * 255).rounded())
        let bi = Int((b * 255).rounded())
        if a < 0.999 {
            return String(format: "rgba(%d, %d, %d, %.2f)", ri, gi, bi, a)
        }
        return "rgb(\(ri), \(gi), \(bi))"
    }

    public var hslString: String {
        let (h, s, l) = hslComponents
        let hi = Int(h.rounded()) % 360
        let si = Int((s * 100).rounded())
        let li = Int((l * 100).rounded())
        if a < 0.999 {
            return String(format: "hsla(%d, %d%%, %d%%, %.2f)", hi, si, li, a)
        }
        return "hsl(\(hi), \(si)%, \(li)%)"
    }

    public var swiftUIString: String {
        if a < 0.999 {
            return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f, opacity: %.2f)", r, g, b, a)
        }
        return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", r, g, b)
    }

    private var hslComponents: (Double, Double, Double) {
        let maxC = max(r, g, b)
        let minC = min(r, g, b)
        let delta = maxC - minC
        let l = (maxC + minC) / 2
        guard delta > 1e-6 else { return (0, 0, l) }
        let s = l > 0.5 ? delta / (2 - maxC - minC) : delta / (maxC + minC)
        var h: Double
        if maxC == r {
            h = (g - b) / delta + (g < b ? 6 : 0)
        } else if maxC == g {
            h = (b - r) / delta + 2
        } else {
            h = (r - g) / delta + 4
        }
        h *= 60
        return (h, s, l)
    }

    private static func parseHex(_ token: String) -> ColorSwatch? {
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

    private static func parseRGB(_ lower: String) -> ColorSwatch? {
        guard lower.hasSuffix(")"), let open = lower.firstIndex(of: "(") else { return nil }
        let inner = String(lower[lower.index(after: open)..<lower.index(before: lower.endIndex)])
        let normalized = inner.replacingOccurrences(of: "/", with: " ").replacingOccurrences(of: ",", with: " ")
        let parts = normalized.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        guard let rv = parseChannel(parts[0]),
              let gv = parseChannel(parts[1]),
              let bv = parseChannel(parts[2]) else { return nil }
        let av: Double
        if parts.count == 4 {
            guard let parsed = parseAlpha(parts[3]) else { return nil }
            av = parsed
        } else {
            av = 1
        }
        return ColorSwatch(r: rv, g: gv, b: bv, a: av)
    }

    private static func parseHSL(_ lower: String) -> ColorSwatch? {
        guard lower.hasSuffix(")"), let open = lower.firstIndex(of: "(") else { return nil }
        let inner = String(lower[lower.index(after: open)..<lower.index(before: lower.endIndex)])
        let normalized = inner.replacingOccurrences(of: "/", with: " ").replacingOccurrences(of: ",", with: " ")
        let parts = normalized.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        let hRaw = parts[0].hasSuffix("deg") ? String(parts[0].dropLast(3)) : parts[0]
        guard let h = Double(hRaw), h.isFinite,
              parts[1].hasSuffix("%"), let s = Double(parts[1].dropLast()), s.isFinite, (0...100).contains(s),
              parts[2].hasSuffix("%"), let l = Double(parts[2].dropLast()), l.isFinite, (0...100).contains(l) else { return nil }
        let av: Double
        if parts.count == 4 {
            guard let parsed = parseAlpha(parts[3]) else { return nil }
            av = parsed
        } else {
            av = 1
        }
        let hue = ((h.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let sat = s / 100
        let light = l / 100
        let c = (1 - abs(2 * light - 1)) * sat
        let x = c * (1 - abs((hue / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = light - c / 2
        let (rp, gp, bp): (Double, Double, Double) = switch hue {
        case 0..<60: (c, x, 0)
        case 60..<120: (x, c, 0)
        case 120..<180: (0, c, x)
        case 180..<240: (0, x, c)
        case 240..<300: (x, 0, c)
        default: (c, 0, x)
        }
        return ColorSwatch(r: rp + m, g: gp + m, b: bp + m, a: av)
    }

    private static func parseChannel(_ part: String) -> Double? {
        if part.hasSuffix("%") {
            guard let pct = Double(part.dropLast()), pct.isFinite, (0...100).contains(pct) else { return nil }
            return pct / 100
        }
        guard let value = Double(part), value.isFinite, (0...255).contains(value) else { return nil }
        return value / 255
    }

    private static func parseAlpha(_ part: String) -> Double? {
        if part.hasSuffix("%") {
            guard let pct = Double(part.dropLast()), pct.isFinite, (0...100).contains(pct) else { return nil }
            return pct / 100
        }
        guard let value = Double(part), value.isFinite, (0...1).contains(value) else { return nil }
        return value
    }
}
