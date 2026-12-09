// swift-tools-version: 6.0
import PackageDescription

/// O libpq vem do postgresql@18 do Homebrew, o mesmo que o app usa como servidor.
let libpq = "/opt/homebrew/opt/postgresql@18/lib/postgresql"

let package = Package(
    name: "SQLAFundo",
    platforms: [.macOS("26.0")],
    targets: [
        .systemLibrary(name: "CLibPQ", path: "Sources/CLibPQ"),
        .target(
            name: "SQLCore",
            dependencies: ["CLibPQ"],
            linkerSettings: [.unsafeFlags(["-L\(libpq)", "-Xlinker", "-rpath", "-Xlinker", libpq])]
        ),
        .executableTarget(name: "SQLAFundo", dependencies: ["SQLCore"]),
        .testTarget(name: "SQLCoreTests", dependencies: ["SQLCore"]),
    ]
)
