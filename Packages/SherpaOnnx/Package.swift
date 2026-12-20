// swift-tools-version: 5.9
import PackageDescription

// Local iOS-only SwiftPM wrapper for official sherpa-onnx v2.0.4 + onnxruntime-libs v1.28.2.
// Avoids Xcode 27.3 SwiftPM archive validation failures on upstream's macOS xcframework symlinks.
let package = Package(
    name: "SherpaOnnx",
    platforms: [
        .iOS(.v15),
    ],
    products: [
        .library(name: "SherpaOnnx", targets: ["SherpaOnnx"]),
    ],
    targets: [
        .binaryTarget(
            name: "SherpaOnnxIOS",
            url: "https://github.com/k2-fsa/sherpa-onnx/releases/download/xcframework/sherpa-onnx-v2.0.4-ios-static.xcframework.zip",
            checksum: "4a4e58ea56acfb240003cb2fcf15c88117b3afbc75e779ab7fa12c7a005c8979"
        ),
        .binaryTarget(
            name: "OnnxruntimeIOS",
            url: "https://github.com/csukuangfj/onnxruntime-libs/releases/download/v1.28.2/onnxruntime-ios-static-xcframework-1.28.2.xcframework.zip",
            checksum: "2c2299acbb461d26d4bac4bc85985d40e7c7177ed6072703ae0846d88b0b4599"
        ),
        .target(
            name: "SherpaOnnx",
            dependencies: [
                "SherpaOnnxIOS",
                "OnnxruntimeIOS",
            ],
            path: "Sources/SherpaOnnx",
            sources: ["SherpaOnnx.swift"],
            linkerSettings: [
                .linkedFramework("CoreFoundation"),
                .linkedFramework("Foundation"),
                .linkedFramework("CoreML"),
                .linkedLibrary("c++"),
            ]
        ),
    ]
)
