// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "dongbinShell",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "dongbinShell", targets: ["Harbor"])],
    dependencies: [.package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.99.4")],
    targets: [
        .target(name: "RemoteCore"),
        .executableTarget(name: "SSHAskPass", dependencies: ["RemoteCore"]),
        .executableTarget(name: "Harbor", dependencies: ["RemoteCore", "SwiftTerm"])
    ],
    swiftLanguageModes: [.v5]
)
