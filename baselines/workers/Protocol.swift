import Foundation

struct Program: Decodable {
    let kind: String
    let lo, hi, scale, offset, minimum, maximum, fail_at, fail_through, multiple_of: Int?
    let p: Double?
    let suppress_filter, even_only: Bool?
}
struct Request: Decodable {
    let program: Program
    let seed, budget: UInt64
    let blob: String?
}
struct Counterexample: Error {}

func emit(_ object: [String: Any]) throws {
    var data = try JSONSerialization.data(withJSONObject: object)
    data.append(10)
    FileHandle.standardOutput.write(data)
}
