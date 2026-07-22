// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MecoSerialMCP",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(name: "MecoSerialBridgeProtocol", targets: ["MecoSerialBridgeProtocol"]),
        .executable(name: "meco-serial-mcp", targets: ["meco-serial-mcp"]),
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "0.11.0"),
    ],
    targets: [
        .target(
            name: "MecoSerialBridgeProtocol",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "meco-serial-mcp",
            dependencies: [
                "MecoSerialBridgeProtocol",
                .product(name: "MCP", package: "swift-sdk"),
            ]
        ),
    ]
)
