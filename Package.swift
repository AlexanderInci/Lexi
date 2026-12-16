// swift-tools-version:6.0
import PackageDescription

let infoPlist = Context.packageDirectory + "/Support/Info.plist"
// sherpa-onnx v1.13.8 (Apache 2.0): kör Piper-röster lokalt. Statiska bibliotek, byggs in i programmet.
let sherpaLib = Context.packageDirectory + "/Vendor/sherpa-onnx/lib"

let package = Package(
    name: "SAI",
    platforms: [.macOS("27.0")],
    dependencies: [
        // MLX: kör och tränar modeller lokalt på Apple Silicon. Byggs in i programmet.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", .upToNextMinor(from: "3.33.0")),
        .package(url: "https://github.com/huggingface/swift-huggingface", from: "0.9.0"),
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.3.0"),
    ],
    targets: [
        .target(
            name: "CSherpaOnnx",
            path: "Vendor/sherpa-onnx",
            exclude: ["lib"],
            sources: ["shim.c"],
            publicHeadersPath: "include",
            linkerSettings: [
                .unsafeFlags(["-L", sherpaLib]),
                .linkedLibrary("sherpa-onnx-c-api"), .linkedLibrary("sherpa-onnx-core"),
                .linkedLibrary("sherpa-onnx-fstfar"), .linkedLibrary("sherpa-onnx-fst"),
                .linkedLibrary("sherpa-onnx-kaldifst-core"), .linkedLibrary("kaldi-decoder-core"),
                .linkedLibrary("kaldi-native-fbank-core"), .linkedLibrary("piper_phonemize"),
                .linkedLibrary("espeak-ng"), .linkedLibrary("ucd"), .linkedLibrary("onnxruntime"),
                .linkedLibrary("ssentencepiece_core"), .linkedLibrary("kissfft-float"),
                .linkedLibrary("c++"),
            ]
        ),
        .executableTarget(
            name: "SAI",
            dependencies: [
                "CSherpaOnnx",
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXFoundationModels", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ],
            path: "Sources/SAI",
            // Piper-rösten (modell, uttalsdata) följer med i appen.
            resources: [.copy("Resources/piper")],
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                // Bäddar in Info.plist i programfilen så att macOS kan fråga om mikrofon och taligenkänning.
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                              "-Xlinker", "__info_plist", "-Xlinker", infoPlist])
            ]
        )
    ]
)
