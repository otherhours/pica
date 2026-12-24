// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Pica",
  platforms: [
    .macOS(.v26),
  ],
  products: [
    .executable(name: "Pica", targets: ["Pica"]),
    .library(name: "PicaCore", targets: ["PicaCore"]),
  ],
  targets: [
    .target(
      name: "PicaCore",
      path: "Sources/PicaCore",
      swiftSettings: [
        .swiftLanguageMode(.v5),
      ],
      linkerSettings: [
        .linkedLibrary("sqlite3"),
      ]
    ),
    .executableTarget(
      name: "Pica",
      dependencies: ["PicaCore"],
      path: "Sources/Pica",
      swiftSettings: [
        .swiftLanguageMode(.v5),
      ]
    ),
    .testTarget(
      name: "PicaCoreTests",
      dependencies: ["PicaCore"],
      path: "Tests/PicaCoreTests",
      resources: [
        .copy("Fixtures"),
      ],
      swiftSettings: [
        .swiftLanguageMode(.v5),
      ]
    ),
  ]
)
