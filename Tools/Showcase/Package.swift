// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SurimonoShowcase", platforms: [.macOS(.v15)],
    products: [.executable(name: "surimono-showcase", targets: ["Showcase"])],
    targets: [
        .executableTarget(name: "Showcase"),
        .testTarget(name: "ShowcaseTests", dependencies: ["Showcase"]),
    ]
)
