import Aufheben

/// Native extension for signed bounds outside the fixed-width API.
public typealias WideInteger = Aufheben.WideInteger

extension Gen where Value == WideInteger {
    public static func wideInteger(in range: ClosedRange<WideInteger>) -> Gen {
        Gen { tc in try tc.source.wideInteger(range) }
    }
}
