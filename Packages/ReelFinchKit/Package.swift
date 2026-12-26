// swift-tools-version: 6.0
import PackageDescription

// Linux runs offline checks only. The app, security-scoped access, APFS
// executor and live URLSession transport are macOS implementations.
#if os(Linux)
let domainDependencies: [Target.Dependency] = ["COpenSSL"]
let platformTargets: [Target] = [
    .systemLibrary(name: "COpenSSL", pkgConfig: "libcrypto", providers: [.apt(["libssl-dev"])]),
    // Only pure journal validation, history projection and planning run on Linux.
    .target(name: "ReelFinchFileSystem", dependencies: ["ReelFinchDomain"],
            exclude: ["DestinationDiscovery.swift", "Executor.swift", "FileAccess.swift", "Journal.swift",
                      "PlannedDirectories.swift", "Preflight.swift", "Recovery.swift", "RenameCoordinator.swift", "Scanner.swift"]),
    .testTarget(name: "ReelFinchFileSystemTests", dependencies: ["ReelFinchDomain", "ReelFinchFileSystem"],
                path: "Tests/ReelFinchFileSystemTests/Portable")
]
let platformProducts: [Product] = []
#else
let domainDependencies: [Target.Dependency] = []
let platformTargets: [Target] = [
    .target(name: "ReelFinchFileSystem", dependencies: ["ReelFinchDomain"]),
    .testTarget(name: "ReelFinchFileSystemTests", dependencies: ["ReelFinchDomain", "ReelFinchFileSystem"])
]
let platformProducts: [Product] = [
    .library(name: "ReelFinchFileSystem", targets: ["ReelFinchFileSystem"])
]
#endif

let package = Package(
    name: "ReelFinchKit",
    platforms: [.macOS("15.7")],
    products: [
        .library(name: "ReelFinchDomain", targets: ["ReelFinchDomain"]),
        .library(name: "ReelFinchProviders", targets: ["ReelFinchProviders"])
    ] + platformProducts,
    targets: [
        .target(name: "ReelFinchDomain", dependencies: domainDependencies),
        .target(name: "ReelFinchProviders", dependencies: ["ReelFinchDomain"]),
        .testTarget(name: "ReelFinchDomainTests", dependencies: ["ReelFinchDomain"]),
        .testTarget(name: "ReelFinchProvidersTests", dependencies: ["ReelFinchProviders"])
    ] + platformTargets,
    swiftLanguageModes: [.v6]
)
