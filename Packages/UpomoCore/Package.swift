// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UpomoCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "UpomoCore", targets: ["UpomoCore"]),
    ],
    targets: [
        .target(name: "UpomoCore"),
        .testTarget(name: "UpomoCoreTests", dependencies: ["UpomoCore"]),
    ]
)
