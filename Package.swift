// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Dockfold",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Dockfold", targets: ["Dockfold"])],
    targets: [
        .executableTarget(name: "Dockfold"),
        .testTarget(name: "DockfoldTests", dependencies: ["Dockfold"])
    ]
)
