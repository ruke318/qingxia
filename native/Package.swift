// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "QingboxNative", platforms: [.macOS(.v15)],
    products: [.executable(name: "QingboxNative", targets: ["QingboxNative"])],
    targets: [
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"),
        .target(name: "QingboxCore", dependencies: ["CSQLite"]),
        .executableTarget(name: "QingboxNative", dependencies: ["QingboxCore"], resources: [.copy("Resources/PluginIcons"), .copy("Resources/SettingsIcons")]),
        .testTarget(name: "QingboxCoreTests", dependencies: ["QingboxCore"]),
        .testTarget(name: "QingboxNativeTests", dependencies: ["QingboxNative", "QingboxCore"])
    ], swiftLanguageModes: [.v5]
)
