// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "probe", platforms: [.macOS(.v14)], targets: [.target(name: "Old"), .target(name: "New"), .executableTarget(name: "fuzz", dependencies: ["Old", "New"])])
