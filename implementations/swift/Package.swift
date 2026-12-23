// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Aufheben",
    products: [.library(name: "Conformance", targets: ["Conformance"]), .library(name: "Aufheben", targets: ["Aufheben"])],
    targets: [
        .systemLibrary(name: "CZlib"),
        .target(name: "Aufheben", dependencies: ["CZlib"]),
        .target(name: "Conformance", dependencies: ["Aufheben"]),
        .executableTarget(name: "Check", dependencies: ["Conformance"]),
        .testTarget(name: "EngineTests", dependencies: ["Aufheben", "Conformance"])
    ])
