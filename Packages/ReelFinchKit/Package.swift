// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ReelFinchKit",
    platforms: [.macOS("15.7")],
    products: [
        .library(name: "ReelFinchDomain", targets: ["ReelFinchDomain"]),
        .library(name: "ReelFinchProviders", targets: ["ReelFinchProviders"]),
        .library(name: "ReelFinchFileSystem", targets: ["ReelFinchFileSystem"])
    ],
    targets: [
        .target(name: "ReelFinchDomain"),
        .target(name: "ReelFinchProviders", dependencies: ["ReelFinchDomain"]),
        .target(name: "ReelFinchFileSystem", dependencies: ["ReelFinchDomain"]),
        .testTarget(name: "ReelFinchDomainTests", dependencies: ["ReelFinchDomain"]),
        .testTarget(name: "ReelFinchProvidersTests", dependencies: ["ReelFinchProviders"]),
        .testTarget(name: "ReelFinchFileSystemTests", dependencies: ["ReelFinchFileSystem"])
    ],
    swiftLanguageModes: [.v6]
)
