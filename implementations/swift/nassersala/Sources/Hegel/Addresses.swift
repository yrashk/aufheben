import Foundation
import Aufheben

public typealias IPAddress = Aufheben.IPAddress
public typealias IPRange = Aufheben.IPRange

extension Gen where Value == IPAddress {
    public static func ipAddress(_ range: IPRange = .mixed) -> Gen {
        Gen { tc in try tc.source.ipAddress(range) }
    }
}

extension Gen where Value == UUID {
    public static func uuid(version: Int? = nil, allowNil: Bool = false) -> Gen {
        Gen { tc in try tc.source.uuid(version: version, allowNil: allowNil) }
    }
}
