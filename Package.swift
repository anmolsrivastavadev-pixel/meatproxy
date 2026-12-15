// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "meatproxy",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "meatproxy", targets: ["Meat"])],
    targets: [
        .executableTarget(name: "Meat"),
        .testTarget(name: "MeatTests", dependencies: ["Meat"])
    ],
    swiftLanguageModes: [.v5]
)
