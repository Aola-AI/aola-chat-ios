// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AolaChat",
    platforms: [.iOS(.v14)],
    products: [
        .library(name: "AolaChat", targets: ["AolaChat"]),
    ],
    targets: [
        .target(
            name: "AolaChat",
            resources: [.copy("PrivacyInfo.xcprivacy")]
        ),
        .testTarget(name: "AolaChatTests", dependencies: ["AolaChat"]),
    ]
)
