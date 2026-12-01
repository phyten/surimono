import Testing

@testable import SurimonoFormats

struct PGFInverseAngleTests {
    @Test("atan2はPGFと同じ引数順・象限で度を返す")
    func arcTangentQuadrants() throws {
        for (expression, angle) in [
            ("atan2(1,-1)", 135.0), ("atan2(-1,-1)", -135.0),
            ("atan2(0,-1)", 180.0), ("atan2(-0,-1)", 180.0),
            ("atan2(0,0)", 90.0), ("atan2(-1,0)", -90.0), ("atan2(0,1)", 0.0),
        ] {
            #expect(abs(try PGFMath.evaluate(expression) - angle) < 0.0000001)
        }
        #expect(throws: TikZError.self) { try PGFMath.evaluate("atan2(1)") }
    }

    @Test("asinとacosは定義域の両端を含め度で返し、範囲外を拒む")
    func inverseSineAndCosine() throws {
        for (expression, angle) in [
            ("asin(-1)", -90.0), ("asin(0)", 0.0), ("asin(.5)", 30.0), ("asin(1)", 90.0),
            ("acos(-1)", 180.0), ("acos(0)", 90.0), ("acos(.5)", 60.0), ("acos(1)", 0.0),
        ] {
            #expect(abs(try PGFMath.evaluate(expression) - angle) < 0.0000001)
        }
        #expect(throws: TikZError.self) { try PGFMath.evaluate("asin(1.001)") }
        #expect(throws: TikZError.self) { try PGFMath.evaluate("acos(-1.001)") }
        #expect(throws: TikZError.self) { try PGFMath.evaluate("acos(0,1)") }
    }
}
