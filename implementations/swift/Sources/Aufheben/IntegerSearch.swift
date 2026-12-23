/// Shared magnitude searches for fixed-size integer fields and cloned streams.
enum IntegerSearch {
    typealias N = Int128

    // Probe steps 1...5, double until the first miss, then bisect.
    static func search(_ step: (N) throws -> Bool) rethrows {
        var k: N = 1
        while try step(k) {
            guard k <= N.max/2 else { return }
            k = k < 5 ? k+1 : k*2
        }
        if k <= 5 { return }
        var a = k/2
        while k-a > 1 {
            let m = a+(k-a)/2
            if try step(m) { a = m } else { k = m }
        }
    }

    static func minimize(current: () -> N, lower: (N) throws -> Bool,
                         prefix: (N) throws -> Bool) throws {
        _ = try lower(0)
        _ = try lower(1)
        let first = current(), bits = 128-first.leadingZeroBitCount
        try search { k in
            guard k < bits else { return false }
            return try lower(first & ((1 << (bits-Int(k)))-1))
        }
        let base = current()
        if base > 255 {
            _ = try lower(base >> (120-base.leadingZeroBitCount))
            _ = try lower(base & 255)
        }
        while current() > 0 {
            let before = current()
            try search { k in try lower(before >> k) }
            for d: N in [3,5,7,10] where current() >= d { _ = try lower(current()/d) }
            var x = current(), d: N = 2
            while d <= 1000 && d*d <= x {
                if x%d == 0 {
                    if d > 7 { _ = try lower(current()/d) }
                    while x%d == 0 { x /= d }
                }
                d += 1
            }
            if x > 7 { _ = try lower(current()/x) }
            for radix: N in [10,2] {
                var v = current()
                while v > 0 && v%radix == 0 { v /= radix }
                if v > 1 && v < current() { _ = try lower(current()/v) }
            }
            for step: N in [2,1] {
                let current = current()
                try search { k in
                    guard k <= current/step else { return false }
                    return try lower(current-step*k)
                }
            }
            if before == current() { break }
        }
        let distance = current(), width = 128-distance.leadingZeroBitCount
        if width > 8 {
            var k = 2, step = 1
            while k < width {
                if try prefix(distance >> (width-k)) { break }
                if k >= 8 && k.nonzeroBitCount == 1 { step = k/2 }
                k += step
            }
        }
    }
}
