// swift-tools-version:5.9
import PackageDescription

let package = Package(
  name: "TranscriptKit",
  platforms: [
    .iOS(.v16),
    .macOS(.v13)
  ],
  products: [
    .library(name: "TranscriptKit", targets: ["TranscriptKit"])
  ],
  targets: [
    .target(name: "TranscriptKit", path: "Sources/TranscriptKit"),
    .testTarget(name: "TranscriptKitTests",
                dependencies: ["TranscriptKit"],
                path: "Tests/TranscriptKitTests")
  ]
)
