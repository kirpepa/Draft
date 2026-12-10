// swift-tools-version: 5.9
import PackageDescription

// The Xcode app and the portable test runner compile the same authentication code.
let package = Package(
    name: "Komanda",
    platforms: [.iOS(.v17), .macOS(.v14)],
    targets: [
        .target(name: "Komanda", path: "Komanda/Core"),
        .testTarget(name: "KomandaTests", dependencies: ["Komanda"], path: "Tests")
    ]
)
