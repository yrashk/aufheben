import Hegel
import CHegel
import Testing
import Foundation
import Synchronization

func execute(_ req: Request, _ failed: borrowing Mutex<Bool>) throws {
    let p = req.program
    var events: [[String: Any]] = []
    var status = "pass"
    do {
        try property { tc in
            events.append(["draws": [], "verdict": "interrupted"])
            var values: [Any]
            var x = 0
            switch p.kind {
            case "boolean": values = [try tc.draw(.booleans)]
            case "weighted": values = [try tc.draw(.booleans(probability: p.p!))]
            case "integer":
                x = try tc.draw(.integers(in: p.lo!...p.hi!))
                values = [x]
            case "affine":
                let gen: Generators.Integers<Int> = .integers(in: p.lo!...p.hi!)
                x = try tc.draw(gen.map { $0 * p.scale! + p.offset! })
                values = [x]
            case "dependent":
                let gen: Generators.Integers<Int> = .integers(in: p.lo!...p.hi!)
                x = try tc.draw(gen)
                let b = try tc.draw(gen)
                let c = try tc.draw(.integers(in: min(x,b)...max(x,b)))
                values = [x,b,c]
            case "list":
                let xs: [Int] = try tc.draw(.arrays(of: .integers(in: p.lo!...p.hi!),
                                                    size: p.minimum!...p.maximum!))
                x = xs.reduce(0, +)
                values = [xs]
            default: fatalError("unknown program")
            }
            let reject = (p.even_only == true && x % 2 != 0) || x % (p.multiple_of ?? 1) != 0
            let fail = p.fail_at.map { x >= $0 && x <= (p.fail_through ?? x) } ?? false
            events[events.count-1] = ["draws":values, "verdict": reject ? "reject" : fail ? "fail" : "pass"]
            if reject { try tc.assume(false) }
            if fail { throw Counterexample() }
        }
        if failed.withLock({ $0 }) { status = "fail" }
    } catch let error as RunError {
        switch error.kind {
        case .failedHealthCheck(.filterTooMuch): status = "health_check"
        case .unsatisfiable: status = "unsatisfiable"
        default: throw error
        }
    }
    try emit(["trace": events, "status": status])
}

@Test func battery() async throws {
    let ctx = hegel_context_new()
    defer { hegel_context_free(ctx) }
    var version = hegel_string_t()
    _ = hegel_version(ctx, &version)
    try emit(["core":String(decoding: UnsafeRawBufferPointer(start: version.data, count: version.len),
                            as: UTF8.self)])
    while let line = readLine() {
        let req = try JSONDecoder().decode(Request.self, from: Data(line.utf8))
        var trait = HegelTrait.hegel.seed(req.seed).testCases(req.budget)
            .printReproduction(false).database(.disabled).derandomize(false).phases([.generate, .shrink])
            .reportMultipleFailures(false).stopOnFirstFailure().verbosity(.quiet)
            .suppressingHealthChecks(req.program.suppress_filter == true ? [.filterTooMuch] : [])
        if let blob = req.blob { trait = trait.reproducing(blob) }
        let failed = Mutex(false)
        let handler = IssueHandlingTrait.compactMapIssues { issue in
            guard issue.error is Counterexample else { return issue }
            failed.withLock { $0 = true }
            return nil
        }
        let scope = trait
        let test = Test.current!
        do {
            try await handler.provideScope(for: test, testCase: nil) {
                try await scope.provideScope(for: test, testCase: nil) {
                    try execute(req, failed)
                }
            }
        } catch {
            try emit(["error":String(describing: error)])
        }
    }
}

@main struct Main {
    static func main() async { await Testing.__swiftPMEntryPoint() as Never }
}
