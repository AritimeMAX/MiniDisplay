// swift-tools-version: 5.9
import PackageDescription

let package = Package(
  name: "MiniDisplay",
  platforms: [
    .macOS(.v13)
  ],
  products: [
    .executable(name: "MiniDisplay", targets: ["MiniDisplay"])
  ],
  targets: [
    .executableTarget(
      name: "MiniDisplay",
      linkerSettings: [
        .linkedFramework("AppKit"),
        .linkedFramework("Carbon"),
        .linkedFramework("CoreGraphics"),
        .linkedFramework("CoreAudio"),
        .linkedFramework("AudioToolbox"),
        .linkedFramework("IOKit"),
        .linkedFramework("SwiftUI"),
      ]
    )
  ]
)
