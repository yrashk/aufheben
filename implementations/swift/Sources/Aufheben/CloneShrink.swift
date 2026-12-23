// Each child owns an independent tape. A leaf reduction always tests the
// entire property, rebuilding its enclosing scopes for every candidate.
enum CloneShrink {
    private struct Field {
        let range: ClosedRange<WideInteger>
        var x: WideInteger
        var center: WideInteger { min(range.upperBound, max(range.lowerBound, WideInteger(0))) }

        init?(_ node: Node) {
            switch node {
            case let .wide(n, r): x = n; range = r
            case let .integer(n, r):
                x = WideInteger(n)
                range = WideInteger(r.lowerBound)...WideInteger(r.upperBound)
            default: return nil
            }
        }
    }

    static func reduce(_ nodes: [Node], evaluate: ([Value], Bool) throws -> Bool) throws -> [Value] {
        let children = nodes.compactMap { node -> Field? in
            guard case let .clone(xs, _) = node, xs.count == 1 else { return nil }
            return Field(xs[0])
        }
        if nodes.count == 2 && children.count == 2 { return try siblings(children, evaluate) }
        var depth = 0, fields = nodes
        while fields.count == 1, case let .clone(xs, _) = fields[0] {
            fields = xs
            depth += 1
        }
        let data = fields.compactMap(Field.init)
        guard depth > 0, (1...2).contains(data.count), data.count == fields.count else {
            return nodes.map(\.value)
        }
        func chain(_ xs: [Value], _ level: Int) -> [Value] {
            (0..<level).reduce(xs) { tape, _ in [.clone(tape)] }
        }
        let reduced = try leaf(data, depth: depth) { items, level, eligible in
            try evaluate(chain(items, level), eligible)
        }
        return chain(reduced, depth)
    }

    private static func siblings(_ fields: [Field], _ evaluate: ([Value], Bool) throws -> Bool) throws -> [Value] {
        var best = fields.map { Value.clone([.exact($0.x)]) }
        var seen = [best: true]
        let empty = Value.clone([])
        func structural(first: Bool) throws {
            let a = best[0], b = best[1]
            var donor = b
            if first, case .clone(let values) = b, let x = values.first?.wideValue,
               !fields[0].range.contains(x) {
                var d = fields[0].center
                if x != fields[1].center {
                    d = d < fields[0].range.upperBound ? d + WideInteger(1)
                        : max(fields[0].range.lowerBound, d - WideInteger(1))
                }
                donor = .clone([.exact(d)])
            }
            if !seen.keys.contains(where: { $0[0] == donor }) {
                for _ in 0..<2 { _ = try evaluate([b], false) }
            }
            if a == b { _ = try evaluate([empty, empty], false) }
            for tape in [[empty,empty], [empty,b], [a,empty]] { _ = try evaluate(tape, false) }
        }
        func descend() throws {
            for i in fields.indices {
                var field = fields[i]
                guard case .clone(let values) = best[i], let x = values.first?.wideValue else {
                    throw EngineError.invalidTape
                }
                field.x = x
                let reduced = try leaf([field], depth: 1, sibling: true) { xs, _, eligible in
                    var pair = best
                    pair[i] = .clone(xs)
                    if xs.isEmpty { return try evaluate(pair, false) }
                    if let known = seen[pair] { return known }
                    let outcome = try evaluate(pair, eligible)
                    seen[pair] = outcome
                    return outcome
                }
                best[i] = .clone(reduced)
            }
        }
        try structural(first: true)
        let original = best
        while true {
            let before = best
            try descend()
            if before == best { break }
        }
        if original != best {
            try descend()
            try structural(first: false)
        }
        return best
    }

    private typealias N = Int128
    private enum Mode { case reduce, inspect, probe, continuation }
    private enum Pass {
        case remove, empty, descend, trivial, signs, binary, bisect, individual, shorten, mutate
        case groups, reorder, deletions, zeros, offset, transfer, together, bump
    }

    private static func leaf(_ fields: [Field], depth: Int, sibling: Bool = false,
                             probe: ([Value], Int, Bool) throws -> Bool) throws -> [Value] {
        // Translate first so a short interval can start beyond a machine word.
        // Leave room for doubled ranks, sums and neighboring proposals.
        let origin = fields[0].center, reflected = fields[0].range.upperBound < WideInteger(0)
        let initial = fields.map { Value.exact($0.x) }
        func distance(_ x: WideInteger) -> N? {
            guard let n = (reflected ? origin - x : x - origin).int128, n.magnitude <= N.max/8 else { return nil }
            return n
        }
        func restore(_ d: N) -> Value { .exact(origin + WideInteger(reflected ? -d : d)) }
        guard let low = distance(fields[0].range.lowerBound), let high = distance(fields[0].range.upperBound)
            else { return initial }
        let lo = min(low, high), hi = max(low, high)
        var upper = [N](), best = [N]()
        for field in fields {
            guard let x = distance(field.x) else { return initial }
            best.append(x)
            if field.range == fields[0].range { upper.append(hi) }
            else if fields[0].range.lowerBound == WideInteger(0), field.range.lowerBound == WideInteger(0),
                    let limit = distance(field.range.upperBound) { upper.append(limit) }
            else { return initial }
        }
        let paired = min(-lo,hi)
        func rank(_ x: N) -> N { abs(x)*2 - (x > 0 ? 1 : 0) }
        func position(_ x: N) -> N { abs(x) <= paired ? rank(x) : abs(x)+paired }
        func at(_ j: N) -> N {
            if j <= paired*2 { return j % 2 == 1 ? j/2+1 : -(j/2) }
            return hi > -lo || lo == 0 ? j-paired : paired-j
        }
        var checkpoint = best, changed = Set<Int>(), seen = [best:true]
        @discardableResult
        func attempt(_ xs: [N], _ mode: Mode = .reduce) throws -> Bool {
            guard xs.indices.allSatisfy({ (lo...upper[$0]).contains(xs[$0]) }) else { return false }
            let lower = xs.lexicographicallyPrecedes(best) { rank($0) < rank($1) }
            guard lower || mode != .reduce else { return false }
            let eligible = lower && mode != .inspect
            if seen[xs] == nil || mode == .continuation {
                seen[xs] = try probe(xs.map(restore), depth, eligible)
            }
            guard eligible && seen[xs] == true else { return false }
            best = xs
            for i in xs.indices where xs[i] != checkpoint[i] { changed.insert(i) }
            return true
        }
        @discardableResult
        func replace(_ i: Int, _ x: N, _ mode: Mode = .reduce) throws -> Bool {
            if best[i] == x { return true }
            var xs = best
            xs[i] = x
            return try attempt(xs, mode)
        }
        func stable(_ step: () throws -> Void) throws {
            while true {
                let before = best
                try step()
                if best == before { return }
            }
        }
        func neighbor(_ i: Int, _ anchor: N, _ delta: N) throws {
            let j = position(anchor) + delta
            if (0...(upper[i]-lo)).contains(j) { try replace(i,at(j),.probe) }
        }
        func offset() throws {
            guard changed.count == 2 && !best.contains(0) else { return }
            let base = best, limit = min(abs(base[0]),abs(base[1]))
            for factor: N in [1,-1] where factor > 0 || lo < 0 {
                try IntegerSearch.search { k in
                    guard k <= limit else { return false }
                    return try attempt(base.map { factor * ($0 - $0.signum()*k) })
                }
            }
            changed.removeAll()
            checkpoint = best
        }
        func bisect() throws {
            if reflected { return }
            try stable {
                for i in best.indices {
                    var a: N = 0, b = best[i]
                    while b-a > 1 {
                        let m = a+(b-a)/2
                        if try replace(i,m) { b = m } else { a = m }
                    }
                }
            }
        }
        func trivial() throws {
            try stable { for i in best.indices { try replace(i,0) } }
        }
        func apply(_ pass: Pass, _ level: Int) throws {
            let x = best[0], y = best.last!, second = upper.last!
            switch pass {
            case .remove:
                // Singleton deletion and each of eight chunk widths interrupt
                // the property separately. Do not memoize incomplete attempts.
                if level > 0 { for _ in 0..<9 { _ = try probe([], level, false) } }
            case .empty: _ = try probe([], level+1, false)
            case .descend: try stable { try visit(level+1) }
            case .trivial: try trivial()
            case .signs:
                for i in best.indices {
                    if best.count == 2 { try replace(i,0) }
                    if best[i] < 0 { try replace(i,-best[i]) }
                }
            case .binary:
                try stable {
                    for i in best.indices {
                        try IntegerSearch.minimize(current: { abs(best[i]) }, lower: { v in
                            if try replace(i,v) || (v > 0 && replace(i,-v)) {
                                try offset()
                                return true
                            }
                            return false
                        }, prefix: { try replace(i,best[i] < 0 ? -$0 : $0) })
                    }
                }
            case .bisect: try bisect()
            case .individual:
                try bisect()
                if best[0] != 0 { try replace(0,best[0]-best[0].signum(),.inspect) }
            case .shorten:
                for i in best.indices {
                    try neighbor(i,best[i],1)
                    try replace(i,at(upper[i]-lo),.probe)
                }
            case .mutate:
                for (i,anchor) in best.enumerated() {
                    for k: N in 1...5 {
                        try neighbor(i,anchor,k)
                        try neighbor(i,anchor,-k)
                    }
                }
            case .groups:
                try stable {
                    guard best[0] == best[1], best[0] != 0 else { return }
                    try attempt([0,0])
                    let n = best[0], sign: N = n < 0 ? -1 : 1
                    try IntegerSearch.search { k in
                        let v = sign * (abs(n) >> k)
                        return try attempt([v,v])
                    }
                    for step: N in [2,1] where best[0] != 0 {
                        try IntegerSearch.search { k in
                            let v = best[0]-sign*k*step
                            return try attempt([v,v])
                        }
                    }
                }
            case .reorder:
                guard rank(y) < rank(x) else { return }
                if x <= second { try attempt([y,x]) }
                else {
                    for _ in 0..<2 {
                        if try attempt([y,min(1,second)],.continuation) { break }
                    }
                }
            case .deletions:
                func cut(_ xs: [N]) throws {
                    _ = try probe(xs.map { restore($0 > hi ? min(1,hi) : $0) },depth,false)
                }
                try cut([])
                try cut([y])
                try cut([x])
                for width in (1...8).reversed() { try cut(width == 1 ? [y] : []) }
            case .zeros:
                try attempt([0,0])
                try trivial()
            case .offset: try offset()
            case .transfer:
                try stable {
                    let first = best[0], total = first+best[1]
                    guard first != 0, try !attempt([0,total]) else { return }
                    var a: N = 0, b = abs(first)
                    while b-a > 1 {
                        let m = a+(b-a)/2, v = first.signum()*m
                        if try attempt([v,total-v]) { b = m } else { a = m }
                    }
                }
            case .together:
                try IntegerSearch.search { k in
                    guard k <= abs(x) else { return false }
                    return try attempt([x-x.signum()*k,y-x.signum()*k])
                }
            case .bump:
                let j = position(x), limit = second-lo
                guard j > 0 else { return }
                if x < 0 { try attempt([-x,-y]) }
                for v: N in j == 1 ? [0] : [0,at(j-1)] {
                    try attempt([v,y])
                    try attempt([v,0])
                    var improved = false
                    for delta: N in [1,2,4] {
                        let k = position(y)+delta
                        if k <= limit, try attempt([v,at(k)]) { improved = true; break }
                    }
                    if improved { continue }
                    for k: N in [1,2,4,8,16,32,64,128] where k <= limit {
                        try attempt([v,at(k-1)])
                        try attempt([v,at(k)])
                    }
                    try attempt([v,at(limit)])
                }
            }
        }
        func visit(_ level: Int) throws {
            var passes: [Pass]
            if level < depth { passes = [.remove,.empty,.descend] }
            else if best.count == 1 {
                passes = [.trivial,.remove,.signs,.binary,.bisect,.individual,.shorten,.mutate]
            } else {
                passes = [.groups,.trivial,.reorder,.deletions,.zeros,.signs,.binary,.bisect,
                          .offset,.transfer,.together,.bump,.shorten,.mutate]
            }
            while true {
                var improved = [Pass](), idle = [Pass]()
                for pass in passes {
                    let before = best
                    try apply(pass, level)
                    if before == best { idle.append(pass) } else { improved.append(pass) }
                }
                if improved.isEmpty { return }
                passes = improved + idle
            }
        }
        try visit(sibling ? depth : 0)
        return best.map(restore)
    }
}
