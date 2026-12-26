// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LumeCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "LumeCore", targets: ["LumeCore"])],
    targets: [
        .target(name: "CStbVorbis", exclude: ["stb_vorbis.c"], publicHeadersPath: "include"),
        .target(name: "LumeCore", dependencies: ["CStbVorbis"]),
        .testTarget(name: "LumeCoreTests", dependencies: ["LumeCore"], exclude: ["Fixtures"]),
    ],
    swiftLanguageModes: [.v5]
)
