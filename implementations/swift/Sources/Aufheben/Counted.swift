// Count first, then that many integers. A proposal can supply a short
// tape and a bounded continuation, but reproduction never extends a tape.
struct Counted {
    let high: Int
    let sized: Bool
    func limit(_ n: Int) -> Int { sized ? high / max(1,n) : high }

    func shrink(_ initial: [Int], parent: inout Root,
                run: ([Int], Bool) throws -> Bool) throws -> [Int] {
        let n = initial[0]
        var best = initial
        func zeros(_ k: Int) -> [Int] { [k] + Array(repeating: 0, count: k) }
        @discardableResult
        func probe(_ prefix: [Int], _ extra: Int = 0, _ accept: Bool = false) throws -> [Int] {
            var xs = prefix
            if extra > 0 {
                let child = Stream(&parent)
                for _ in 0..<min(extra, prefix[0]+1-prefix.count) {
                    xs.append(Int(child.integer(0...Int128(limit(prefix[0])))))
                }
            }
            if try run(xs, accept), xs.count == xs[0]+1, xs.lexicographicallyPrecedes(best) {
                best = xs
            }
            return xs
        }
        if n > 10 {
            for i in initial.indices where (1...10).contains(initial[i]) {
                var xs = initial
                xs[i] = 0
                // The duplicate pass starts from the unmodified failure.
                _ = try run(xs, false)
            }
            var seen = Set<Int>()
            for x in initial where x != 0 && seen.insert(x).inserted && initial.filter({$0 == x}).count > 1 {
                if x == n { break }
                try probe(best.map { $0 == x ? 0 : $0 }, 0, true)
            }
        }
        if n > 0 { try probe([0], 0, n > 10) }
        if best[0] == 0 {
            for _ in 0..<(n > 10 ? 2 : 1) {
                if high > 0 { try probe([1],16) }
                if high > 1 { try probe([high],16) }
                for _ in 0..<6 {
                    for k in 2..<max(2,min(high,6)) where k != n { try probe([k]) }
                }
            }
            return best
        }
        guard high <= 10 else { return best }

        // Discover the first viable count by running the property. Each
        // unsuccessful prefix gets three independent continuations.
        var prior = [[Int]]()
        for k in 1..<n {
            prior.append(try probe([k] + initial[1...k],0,true))
            if best[0] == k { break }
            for _ in 0..<3 { prior.append(try probe([k],16)) }
            if best[0] == k { break }
        }
        let size = best[0], bound = limit(size)
        let original = best
        var known = Set<[Int]>()
        func attempt(_ xs: [Int], _ accept: Bool = false, extra: Int = 0) throws {
            if known.insert(xs).inserted { try probe(xs,extra,accept) }
        }

        if size == 1 {
            known.insert(original)
            let x = original[1]
            if x != 0 { try probe([1,0]) }
            if x > 1 && best[1] != 0 {
                if x != n {
                    for _ in 0..<2 { try probe([x]) }
                }
                try probe([1,1],0,true)
            }
        } else if size == 2 {
            let a = original[1], b = original[2]
            var seen = Set(prior.filter { $0[0] == 1 }.map { $0[1] })
            if a != 0 { try probe([2,0,b]) }
            if b != 0 { try probe([2,a,0]) }
            func shorter(_ x: Int) throws {
                if x <= bound && seen.insert(x).inserted { try probe([1,x]) }
            }
            if a == 2 { try shorter(1) }
            if a != 0 && b != 0 { try probe([2,0,0],0,true) }
            for x in [0,1,2,4,3,7,8,bound] { try shorter(x) }
            known = [[2,a,0],[2,0,b]]
        } else {
            known = Set(prior + [initial])
            for i in 1...size {
                var xs = original
                xs[i] = 0
                try attempt(xs)
            }
            // Group equal choices before reducing individual positions.
            var current = original
            while true {
                let before = current
                var seen = Set<Int>()
                for x in before where x != 0 && seen.insert(x).inserted {
                    if current.filter({$0 == x}).count < 2 { continue }
                    if x == size {
                        for k in [size/2,size-2,size-1] {
                            try attempt(current.prefix(k+1).map { $0 == size ? k : $0 })
                        }
                    }
                    if current.dropFirst().filter({$0 == x}).count >= 2 {
                        current = [size] + current.dropFirst().map { $0 == x ? 0 : $0 }
                        try attempt(current,true)
                    }
                }
                if current == before { break }
            }
            for i in 1...size {
                current[i] = 0
                try attempt(current,true)
            }

            // Skip an overrun predictable from an already completed tape.
            for i in max(1,size-8)..<size {
                let prefix = Array(zeros(size-1).prefix(i+1))
                if !known.contains(where: { $0.starts(with: prefix) }) { try attempt(prefix) }
            }
            let masked = size - (1 << (Int.bitWidth-1-size.leadingZeroBitCount))
            for k in [1,masked,size/2,size/3,size/5,size/7,size/10,size-2,size-1] where k > 0 {
                try attempt(zeros(k))
            }
            let halves = sequence(first: size/2) { max($0+1,(size+$0)/2) }.prefix { $0 < size }
            for k in halves { try attempt(zeros(k)) }
            for i in 1..<min(8,size) {
                for k in halves where i <= k && size-k <= bound {
                    var xs = zeros(k)
                    xs[i] = size-k
                    try attempt(xs)
                }
            }
            for i in 1..<min(size,4) {
                for x in [2,4,3,7,8,bound] where x <= bound {
                    var xs = zeros(size-1)
                    xs[i] = x
                    try attempt(xs)
                }
            }
        }

        func elements(_ values: [Int], extra: Int) throws {
            for i in 1...size {
                for x in values {
                    var xs = zeros(size)
                    xs[i] = x
                    try attempt(xs,extra:extra)
                }
            }
        }
        let base = best
        let start = base == [1,1] ? 2 : 1
        let changed = original != base
        for _ in 0..<(changed ? 2 : 1) {
            if size < high { try probe([size+1] + base.dropFirst(),16) }
            if size+1 < high { try probe([high] + base.dropFirst(),16) }
            try elements([start,bound].filter { $0 <= bound },extra:16)
            for _ in 0..<6 {
                for delta in 1...5 {
                    let k = size+delta
                    if k <= high {
                        if delta != 1 && k != high && (k != n || changed) {
                            try probe([k] + base.dropFirst())
                        }
                        if limit(k) != bound {
                            for _ in 0..<5 { try probe([k],size) }
                        }
                    }
                    if size >= 3 && delta < size { try attempt(zeros(size-delta)) }
                }
                try elements(Array(start..<max(start,min(start+4,bound)+1)),extra:0)
            }
        }
        return best
    }
}
