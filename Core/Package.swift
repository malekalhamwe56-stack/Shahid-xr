// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ShahidCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "ShahidCore", targets: ["ShahidCore"])],
    targets: [
        .target(name: "ShahidCore"),
        .testTarget(name: "ShahidCoreTests", dependencies: ["ShahidCore"])
    ]
)
