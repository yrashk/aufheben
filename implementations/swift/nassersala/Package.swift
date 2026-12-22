// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Hegel",
    products: [.library(name: "Hegel", targets: ["Hegel"])],
    dependencies: [.package(name: "Aufheben",path: "..")],
    targets: [
        .target(name: "Hegel", dependencies: [.product(name: "Aufheben",package: "Aufheben")]),
        .executableTarget(name: "Check", dependencies: [
            "Hegel",.product(name: "Aufheben",package: "Aufheben"),.product(name: "Conformance",package: "Aufheben")
        ]),
        .testTarget(name: "HegelTests", dependencies: ["Hegel"])
    ])
