import Aufheben

public typealias ScalarDomain = Aufheben.ScalarDomain

extension Gen where Value == [UInt8] {
    public static func bytes(in size: ClosedRange<Int>) -> Gen {
        Gen { tc in try tc.source.bytes(size) }
    }
}

extension Gen where Value == String {
    /// Lengths count Unicode scalars, including each combining mark.
    public static func text(in size: ClosedRange<Int>, from domain: ScalarDomain = .unicode) -> Gen {
        Gen { tc in try tc.source.text(size,from:domain) }
    }
}

extension Gen where Value == Double {
    public static func floatingPoint(width: Int = 64, in bounds: ClosedRange<Double> = -Double.infinity...Double.infinity) -> Gen {
        Gen { tc in try tc.source.floatingPoint(width:width,in:bounds) }
    }
}
