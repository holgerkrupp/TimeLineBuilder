// swift-tools-version: 6.3
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "TimeLineBuilder",
    platforms: [
        // Canvas / GraphicsContext require macOS 13+. The model and layout layers are
        // platform-neutral; only the rendering layer needs this floor.
        .macOS(.v13),
        .iOS(.v17)
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "TimeLineBuilder",
            targets: ["TimeLineBuilder"]
        ),
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "TimeLineBuilder"
        ),
        .testTarget(
            name: "TimeLineBuilderTests",
            dependencies: ["TimeLineBuilder"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
