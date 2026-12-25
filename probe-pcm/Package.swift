// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "bench", platforms: [.macOS(.v14)], targets: [.target(name: "Old"), .target(name: "New"), .executableTarget(name: "bench", dependencies: ["Old", "New"])])
