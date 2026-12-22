/// Optional inclusive or exclusive endpoints for generated values.
///
/// Swift's closed, half-open, lower-bounded, and upper-bounded range types
/// all conform. An integer represents one exact value.
public protocol RangeBounds<Bound> {
    associatedtype Bound: Comparable

    var lowerEndpoint: (value: Bound, isInclusive: Bool)? { get }
    var upperEndpoint: (value: Bound, isInclusive: Bool)? { get }
}

extension Int: RangeBounds {
    public var lowerEndpoint: (value: Int, isInclusive: Bool)? {
        (self, true)
    }

    public var upperEndpoint: (value: Int, isInclusive: Bool)? {
        (self, true)
    }
}

extension ClosedRange: RangeBounds {
    public var lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        (lowerBound, true)
    }

    public var upperEndpoint: (value: Bound, isInclusive: Bool)? {
        (upperBound, true)
    }
}

extension Range: RangeBounds {
    public var lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        (lowerBound, true)
    }

    public var upperEndpoint: (value: Bound, isInclusive: Bool)? {
        precondition(!isEmpty)
        return (upperBound, false)
    }
}

extension PartialRangeFrom: RangeBounds {
    public var lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        (lowerBound, true)
    }

    public var upperEndpoint: (value: Bound, isInclusive: Bool)? {
        nil
    }
}

extension PartialRangeThrough: RangeBounds {
    public var lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        nil
    }

    public var upperEndpoint: (value: Bound, isInclusive: Bool)? {
        (upperBound, true)
    }
}

extension PartialRangeUpTo: RangeBounds {
    public var lowerEndpoint: (value: Bound, isInclusive: Bool)? {
        nil
    }

    public var upperEndpoint: (value: Bound, isInclusive: Bool)? {
        (upperBound, false)
    }
}

func inclusiveLowerBound<Bound: FixedWidthInteger>(
    _ endpoint: (value: Bound, isInclusive: Bool)?,
    default defaultValue: Bound,
) -> Bound {
    guard let endpoint else {
        return defaultValue
    }
    guard !endpoint.isInclusive else {
        return endpoint.value
    }
    let (value, overflow) = endpoint.value.addingReportingOverflow(1)
    precondition(!overflow)
    return value
}

func inclusiveUpperBound<Bound: FixedWidthInteger>(
    _ endpoint: (value: Bound, isInclusive: Bool)?
) -> Bound? {
    guard let endpoint else {
        return nil
    }
    guard !endpoint.isInclusive else {
        return endpoint.value
    }
    let (value, overflow) = endpoint.value.subtractingReportingOverflow(1)
    precondition(!overflow)
    return value
}
