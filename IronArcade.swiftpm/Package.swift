// swift-tools-version: 5.9

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "IronArcade",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .iOSApplication(
            name: "IronArcade",
            targets: ["AppModule"],
            bundleIdentifier: "com.karun.ironarcade",
            teamIdentifier: "7B8Z8GWNQ8",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .lightningBolt),
            accentColor: .presetColor(.red),
            supportedDeviceFamilies: [
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait
            ],
            capabilities: [
                .faceID(purposeString: "Iron Arcade uses Face ID to keep your private workout log locked.")
            ],
            appCategory: .healthcareFitness
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "Sources"
        )
    ]
)
