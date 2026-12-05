import Testing
@testable import KongClipCore

struct ColorSwatchTests {
    @Test func parsesShortForm() throws {
        let swatch = try #require(ColorSwatch.parse("#F0a"))
        #expect(swatch == ColorSwatch(r: 1, g: 0, b: 170.0 / 255, a: 1))
    }

    @Test func parsesLongForm() throws {
        let swatch = try #require(ColorSwatch.parse("  #007AFF\n"))
        #expect(swatch == ColorSwatch(r: 0, g: 122.0 / 255, b: 1, a: 1))
    }

    @Test func parsesAlpha() throws {
        let swatch = try #require(ColorSwatch.parse("#00000080"))
        #expect(swatch.a == 128.0 / 255)
        #expect(swatch.r == 0)
    }

    @Test(arguments: ["", "#", "007AFF", "#12", "#1234", "#12345", "#1234567", "#GGGGGG", "#007AFF #FFFFFF", "color: #007AFF", "#007AFF;", "#００７"])
    func rejectsInvalid(_ input: String) {
        #expect(ColorSwatch.parse(input) == nil)
    }
}
