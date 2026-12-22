import Hegel
import CHegel
import Foundation

// This binding runs the generator before calling the property. Instrument
// the outer generator to capture attempts interrupted by the engine.
final class Trace: @unchecked Sendable {
    // Used only by the synchronous runner, sequentially.
    var events: [[String: Any]] = []
}

func execute(_ request: Request) throws {
    let p = request.program
    let trace = Trace()
    let generator = Gen<([Any], Int)> { tc in
        trace.events.append(["draws": [], "verdict": "interrupted"])
        switch p.kind {
        case "boolean", "weighted":
            return ([try Gen<Bool>.bool(probability: p.p ?? 0.5).run(tc)], 0)
        case "integer":
            let x = try Gen<Int>.int(in: p.lo!...p.hi!).run(tc)
            return ([x], x)
        case "affine":
            let x = try Gen<Int>.int(in: p.lo!...p.hi!).map { $0 * p.scale! + p.offset! }.run(tc)
            return ([x], x)
        case "list":
            let gen = Gen<Int>.int(in: p.lo!...p.hi!)
            let xs = try array(of: gen, count: UInt64(p.minimum!)...UInt64(p.maximum!)).run(tc)
            return ([xs], xs.reduce(0,+))
        case "dependent":
            let gen = Gen<Int>.int(in: p.lo!...p.hi!)
            let a = try gen.run(tc), b = try gen.run(tc)
            let c = try Gen<Int>.int(in: min(a,b)...max(a,b)).run(tc)
            return ([a,b,c], a)
        default: fatalError("unknown program")
        }
    }
    func body(_ value: ([Any], Int)) throws {
        let (values, x) = value
        let reject = (p.even_only == true && x % 2 != 0) || x % (p.multiple_of ?? 1) != 0
        let fail = p.fail_at.map { x >= $0 && x <= (p.fail_through ?? x) } ?? false
        trace.events[trace.events.count-1] = ["draws":values, "verdict":reject ? "reject" : fail ? "fail" : "pass"]
        if reject { throw HegelError.assume }
        if fail { throw Counterexample() }
    }
    let settings = Settings(testCases: request.budget, seed: request.seed, derandomize: false,
                            database: "", phases: [.generate,.shrink], reportMultipleFailures: false,
                            verbosity: .quiet)
    var status = "pass"
    do {
        if let blob = request.blob {
            try body(replay(generator, blob: blob, settings: settings))
        } else {
            try forAll(generator, settings: settings, output: { _ in }, body)
        }
    } catch is Counterexample { status = "fail" }
    catch let error as PropertyFailure {
        if error.runError?.contains("FilterTooMuch") == true { status = "health_check" }
        else if error.failures.first?.error is Counterexample { status = "fail" }
        else { throw error }
    }
    try emit(["trace":trace.events, "status":status])
}

@main struct Main {
    static func main() throws {
        let ctx = hegel_context_new()
        defer { hegel_context_free(ctx) }
        var version: UnsafePointer<CChar>?
        _ = hegel_version(ctx, &version)
        try emit(["core":String(cString: version!), "platform":"Linux source build"])
        while let line = readLine() {
            do { try execute(JSONDecoder().decode(Request.self, from: Data(line.utf8))) }
            catch { try emit(["error":String(describing:error)]) }
        }
    }
}
