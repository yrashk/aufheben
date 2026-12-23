// A single bounded array with one nonnegative integer draw per element.
// The public generator is invoked again on every proposal. In particular,
// incomplete tapes can interrupt a draw before the caller receives an array.
struct IntegerList {
    private typealias N = Int128
    private let minimum, maximum: Int
    private let cutoff: UInt64
    private let high: N
    private let initial: [N]
    private var pair: Bool { minimum == maximum }

    init?(_ size: ClosedRange<Int>?, _ nodes: [Node]) {
        guard let size, size.lowerBound < size.upperBound || size == 2...2,
              !nodes.isEmpty else { return nil }
        let fixed = size == 2...2
        var values = [N]()
        var upper: N?
        for (i,node) in nodes.enumerated() {
            if !fixed && i.isMultiple(of: 2) {
                guard case let .continuation(more,_,_) = node, more == (i+1 < nodes.count)
                    else { return nil }
            } else {
                guard case let .integer(value,range) = node, range.lowerBound == 0,
                      upper == nil || upper == range.upperBound else { return nil }
                upper = range.upperBound
                values.append(value)
            }
        }
        guard let upper, size.contains(values.count), fixed || !nodes.count.isMultiple(of: 2)
            else { return nil }
        // Reuse the generator's continuation probability when extending a tape.
        if case let .continuation(_,p,_) = nodes[0] {
            cutoff = UInt64(min(255,max(1,256*(1-p))))
        } else { cutoff = 0 } // A fixed pair cannot grow.
        initial = values
        high = upper
        minimum = size.lowerBound
        maximum = size.upperBound
    }

    private enum Mode { case reduce, inspect, probe, extend }

    private func tape(_ xs: [N]) -> [Value] {
        if pair { return xs.map(Value.integer) }
        return xs.flatMap { [Value.boolean(true), .integer($0)] } + [.boolean(false)]
    }

    // Probe steps 1...5, double until the first miss, then bisect.
    private func search(_ step: (N) throws -> Bool) rethrows {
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

    func shrink(parent: inout Root, evaluate: ([Value],Bool) throws -> Bool) throws -> [Value] {
        var best = initial, checkpoint = initial
        var changed = Set<Int>()
        var seen = [initial:true], improvements = 0

        // A failing inspection may be adopted later without another callback.
        @discardableResult
        func attempt(_ xs: [N], _ mode: Mode = .reduce) throws -> Bool {
            guard improvements < 500, xs.count >= minimum else { return false }
            let smaller = xs.count == best.count ? xs.lexicographicallyPrecedes(best) : xs.count < best.count
            guard smaller || mode != .reduce else { return false }
            let eligible = smaller && mode != .inspect
            if seen[xs] == nil || mode == .extend {
                if mode == .probe { _ = Stream(&parent) }
                seen[xs] = try evaluate(tape(xs),eligible)
            }
            guard eligible, seen[xs] == true else { return false }
            improvements += 1
            best = xs
            if best.count == checkpoint.count {
                for i in best.indices where best[i] != checkpoint[i] { changed.insert(i) }
            } else { changed.removeAll() }
            return true
        }

        @discardableResult
        func replace(_ i: Int, _ x: N, _ mode: Mode = .reduce) throws -> Bool {
            if x == best[i] { return true }
            guard x >= 0, x <= high else { return false }
            var xs = best
            xs[i] = x
            return try attempt(xs,mode)
        }

        func untilStable(_ pass: () throws -> Void) rethrows {
            while true {
                let start = improvements
                try pass()
                if improvements == start { return }
            }
        }

        func lowerOffset() throws {
            let active = changed.filter { best[$0] > 0 }
            guard active.count >= 2 else { return }
            let base = best
            let limit = active.map { base[$0] }.min()!
            try search { k in
                guard k <= limit else { return false }
                var xs = base
                for i in active { xs[i] -= k }
                return try attempt(xs)
            }
            changed.removeAll()
            checkpoint = best
        }

        func minimize(_ i: Int) throws {
            @discardableResult
            func lower(_ x: N) throws -> Bool {
                guard try replace(i,x) else { return false }
                try lowerOffset()
                return true
            }
            try lower(0)
            try lower(1)
            let first = best[i], bits = 128-first.leadingZeroBitCount
            try search { k in
                guard k < bits else { return false }
                return try lower(first & ((1 << (bits-Int(k)))-1))
            }
            let base = best[i]
            if base > 255 {
                try lower(base >> (120-base.leadingZeroBitCount))
                try lower(base & 255)
            }
            while best[i] > 0 {
                let before = best[i]
                try search { k in try lower(before >> k) }
                for d: N in [3,5,7,10] where best[i] >= d { try lower(best[i]/d) }
                var x = best[i], d: N = 2
                while d <= 1000 && d*d <= x {
                    if x%d == 0 {
                        if d > 7 { try lower(best[i]/d) }
                        while x%d == 0 { x /= d }
                    }
                    d += 1
                }
                if x > 7 { try lower(best[i]/x) }
                for radix: N in [10,2] {
                    var v = best[i]
                    while v > 0 && v%radix == 0 { v /= radix }
                    if v > 1 && v < best[i] { try lower(best[i]/v) }
                }
                for step: N in [2,1] {
                    let current = best[i]
                    try search { k in
                        guard k <= current/step else { return false }
                        return try lower(current-step*k)
                    }
                }
                if before == best[i] { break }
            }
            let distance = best[i], width = 128-distance.leadingZeroBitCount
            if width > 8 {
                var k = 2, step = 1
                while k < width {
                    if try replace(i,distance >> (width-k)) { break }
                    if k >= 8 && k.nonzeroBitCount == 1 { step = k/2 }
                    k += step
                }
            }
        }

        func binary() throws {
            try untilStable {
                for i in best.indices { try minimize(i) }
            }
        }

        func group(_ places: [Int]) throws {
            @discardableResult
            func lower(_ value: N) throws -> Bool {
                var xs = best
                for i in places { xs[i] = value }
                return try attempt(xs)
            }
            try lower(0)
            let v = best[places[0]]
            try search { k in try lower(v >> k) }
            for step: N in [2,1] {
                try search { k in
                    let x = best[places[0]]
                    guard k <= x/step else { return false }
                    return try lower(x-k*step)
                }
            }
        }

        func duplicates() throws {
            guard best.count > 1 else { return }
            try attempt([])
            try untilStable {
                let old = best
                var visited = Set<N>()
                for v in old where v > 0 && visited.insert(v).inserted {
                    let places = old.indices.filter { old[$0] == v }
                    guard places.count >= 2 else { continue }
                    try group(places)
                    if (3...8).contains(places.count) {
                        for skip in places {
                            guard places.allSatisfy({ best[$0] == v }) else { break }
                            try group(places.filter { $0 != skip })
                        }
                    }
                }
            }
        }

        var partials = Set<[Value]>()
        func number(_ v: Value) -> N {
            switch v {
            case .boolean(let b): return b ? 1 : 0
            case .integer(let x): return x
            case .clone, .wide, .string, .bytes, .floating: preconditionFailure("expected fixed-width integer list")
            }
        }

        // A cut can turn an integer into a continuation or vice versa.
        // Rebuild the consumed prefix, taking forced markers into account.
        func raw(_ slots: [Value]) throws {
            var xs = [N]()
            for (i,v) in slots.enumerated() {
                if !i.isMultiple(of: 2) { xs.append(number(v)) }
                else if xs.count >= minimum && number(v) == 0 {
                    try attempt(xs)
                    return
                }
            }
            var prefix = tape(xs)
            prefix.removeLast()
            if !slots.count.isMultiple(of: 2) { prefix.append(.boolean(true)) }
            if seen.keys.contains(where: { tape($0).starts(with: prefix) }) { return }
            // A longer incomplete path predicts shorter prefixes only.
            if partials.contains(where: { $0.count > prefix.count && $0.starts(with: prefix) }) { return }
            partials.insert(prefix)
            _ = try evaluate(prefix,false)
        }

        func deleteSpans() throws {
            try untilStable {
                var k = 0, previous = -1
                while k < 2*best.count {
                    let i = k/2
                    var xs = best
                    xs.remove(at:i)
                    if xs.count >= minimum { try attempt(xs) }
                    else if previous != i {
                        previous = i
                        try raw(tape(xs))
                    }
                    k += 1
                }
            }
        }

        func forced(_ i: Int) -> Bool {
            i.isMultiple(of: 2) && (i/2 < minimum || i/2 == maximum)
        }

        func repeatCuts(_ slots: [Value]) throws {
            var cuts = Set<Range<Int>>()
            for width in (1...4).reversed() {
                var last = [[Value]:Int]()
                for i in 0...(slots.count-width) {
                    let key = Array(slots[i..<(i+width)])
                    guard let j = last.updateValue(i,forKey:key), i-j >= 2 else { continue }
                    if (0..<width).allSatisfy({ forced(i+$0) == forced(j+$0) }) { cuts.insert(j..<i) }
                }
            }
            let ordered = cuts.sorted { a,b in
                a.lowerBound == b.lowerBound ? a.upperBound > b.upperBound : a.lowerBound > b.lowerBound
            }
            for cut in ordered {
                var live = tape(best)
                if cut.upperBound <= live.count {
                    live.removeSubrange(cut)
                    try raw(live)
                }
            }
        }

        func chunks() throws {
            var slots = tape(best)
            let n = slots.count
            for k in (1...5).reversed() {
                for i in 0...(n-k) {
                    var shorter = slots
                    shorter.removeSubrange(i..<(i+k))
                    try raw(shorter)
                }
            }
            for k in (1...min(8,n-1)).reversed() {
                for i in (0..<(n-k)).reversed() {
                    var shorter = slots
                    shorter.removeSubrange(i..<(i+k))
                    try raw(shorter)
                    if i > 0 && number(slots[i-1]) > 0 {
                        shorter[i-1] = .integer(number(slots[i-1])-1)
                        try raw(shorter)
                    }
                }
            }
            try repeatCuts(slots)
            slots = tape(best)
            var k = slots.count
            while k > 0 {
                var i = 0
                while i+k <= slots.count {
                    if number(slots[i]) == 0 { i += 1; continue }
                    let span = i..<(i+k)
                    if !span.contains(where: forced) {
                        var cleared = slots
                        for j in span { cleared[j] = j.isMultiple(of: 2) ? .boolean(false) : .integer(0) }
                        try raw(cleared)
                    }
                    i += k
                }
                k /= 2
            }
        }

        @discardableResult
        func two(_ i: Int, _ x: N, _ j: Int, _ y: N) throws -> Bool {
            var xs = best
            xs[i] = x
            xs[j] = y
            return try attempt(xs)
        }

        func transfer() throws {
            let n = best.count
            try untilStable {
                for gap in 1..<min(8,n) {
                    for i in (0..<(n-gap)).reversed() {
                        let j = i+gap, a = best[i], b = best[j]
                        if a <= high-b, try two(i,0,j,b+a) { continue }
                        var left: N = 0, right = a
                        while right-left > 1 {
                            let mid = left+(right-left)/2
                            let delta = a-mid
                            if delta <= high-b, try two(i,mid,j,b+delta) { right = mid }
                            else { left = mid }
                        }
                    }
                }
            }
        }

        func targets(_ x: N) -> [N] { x > 1 ? [0,x-1] : [0] }

        func coordinate() throws {
            let n = best.count
            for i in 0..<n {
                for j in (i+1)..<min(n,i+4) {
                    let x = best[i], y = best[j]
                    try search { k in
                        guard k <= min(x,y) else { return false }
                        return try two(i,x-k,j,y-k)
                    }
                }
            }
            if n < maximum, try attempt(Array(best.dropLast())) { return }
            // At this stage gaps count continuation slots too.
            for gap in pair ? [2] : [1,2,3] {
                for i in 0..<n {
                    if gap == 1, try attempt(Array(best.prefix(i))) { return }
                    if best[i] == 0 { continue }
                    for v in targets(best[i]) {
                        var xs = best
                        xs[i] = v
                        if gap == 2 {
                            guard i+1 < n else { continue }
                            let b = best[i+1]
                            if pair { try two(i,v,i+1,b) }
                            var improved = false
                            for k: N in [1,2,4] where k <= high-b {
                                if try two(i,v,i+1,b+k) { improved = true; break }
                            }
                            if improved { continue }
                            var k: N = 1
                            while k <= min(128,high) {
                                try two(i,v,i+1,k-1)
                                try two(i,v,i+1,k)
                                k *= 2
                            }
                            try two(i,v,i+1,high)
                        } else {
                            if gap == 1 { try attempt(xs) }
                            let size = i + (gap == 1 ? 1 : 2)
                            if size < n, try attempt(Array(xs.prefix(size))) { return }
                            if size == n && n < maximum { try interruptedTail(xs) }
                        }
                    }
                }
            }
        }

        func interruptedTail(_ xs: [N]) throws {
            var partial = tape(xs)
            partial[partial.count-1] = .boolean(true)
            for _ in 0..<3 { try raw(partial) }
        }

        func lowerTogether() throws {
            guard !best.isEmpty else { return }
            var coordinated = pair
            if best.count > 1 {
                var remaining = high
                for x in best {
                    if x > remaining { coordinated = true; break }
                    remaining -= x
                }
            }
            if coordinated { return try coordinate() }
            if best.count > 1 && best.count < maximum { try attempt(Array(best.dropLast())) }
            for k in 1..<best.count { try attempt(Array(best.prefix(k))) }
            guard let last = best.last else { return }
            for target in targets(last) {
                var lowered = best
                lowered[lowered.count-1] = target
                try attempt(lowered)
                if best.count < maximum { try interruptedTail(lowered) }
            }
        }

        func probe() throws {
            for i in best.indices {
                if best[i] < high { try replace(i,best[i]+1,.probe) }
                try replace(i,high,.probe)
            }
            if !best.isEmpty && best.count < maximum {
                let child = Stream(&parent)
                var extended = best
                while true {
                    extended.append(child.integer(0...high))
                    if extended.count == maximum || child.root.word() & 255 < cutoff {
                        try attempt(extended,.extend)
                        break
                    }
                    if extended.count == best.count+8 {
                        var partial = tape(extended)
                        partial[partial.count-1] = .boolean(true)
                        _ = try evaluate(partial,false)
                        break
                    }
                }
            }
            for i in best.indices {
                for d: N in [1,2,3,4,5] {
                    if d <= high-best[i] { try replace(i,best[i]+d,.inspect) }
                    try replace(i,best[i]-d,.inspect)
                }
            }
        }

        func simplify() throws {
            if pair {
                for i in best.indices { try replace(i,0) }
                return
            }
            if minimum > 0 { try attempt(Array(repeating:0,count:minimum)) }
            try untilStable {
                for i in best.indices { try replace(i,0) }
            }
        }

        func reorder() throws {
            guard best.count > 1 else { return }
            try attempt(best.sorted())
            if pair {
                for i in best.indices { try replace(i,0) }
                let tail = best[1]
                if improvements < 500 && !seen.keys.contains(where: { $0.first == tail }) {
                    for _ in 0..<2 { _ = try evaluate([.integer(tail)],false) }
                }
            }
        }

        func bisect() throws {
            try untilStable {
                for i in best.indices {
                    var a: N = 0, b = best[i]
                    while b-a > 1 {
                        let mid = a+(b-a)/2
                        if try replace(i,mid) { b = mid } else { a = mid }
                    }
                }
            }
        }

        for i in best.indices where best[i] <= 10 { try replace(i,0,.inspect) }
        if pair { try attempt([0,0]) }

        enum Pass: CaseIterable {
            case spans, duplicates, simplify, reorder, chunks, binary, bisect
            case offset, transfer, lowerTogether, probe
        }
        // Fixed pairs have no continuation slots for the deletion passes.
        var order = Pass.allCases.filter { !pair || ($0 != .spans && $0 != .chunks) }
        try untilStable {
            var shorter = [Pass](), improved = [Pass](), idle = [Pass]()
            for pass in order {
                let before = best
                switch pass {
                case .spans: try deleteSpans()
                case .duplicates: try duplicates()
                case .simplify: try simplify()
                case .reorder: try reorder()
                case .chunks: if best.count > 1 { try chunks() }
                case .binary: try binary()
                case .bisect: try bisect()
                case .offset: try lowerOffset()
                case .transfer: if best.count > 1 { try transfer() }
                case .lowerTogether: try lowerTogether()
                case .probe: try probe()
                }
                if best.count < before.count { shorter.append(pass) }
                else if best != before { improved.append(pass) }
                else { idle.append(pass) }
            }
            // Keep the previous order within each priority class.
            order = shorter + improved + idle
        }
        return tape(best)
    }
}
