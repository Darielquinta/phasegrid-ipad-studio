// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Phasegrid",
    platforms: [.iOS("17.0")],
    products: [
        .iOSApplication(
            name: "Phasegrid",
            targets: ["Studio"],
            bundleIdentifier: "studio.phasegrid.ipad",
            displayVersion: "1.0",
            bundleVersion: "1",
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [.portrait, .landscapeLeft, .landscapeRight, .portraitUpsideDown],
            capabilities: [.microphone(purposeString: "Record audio into a channel in your project.")]
        )
    ],
    targets: [
        .executableTarget(name: "Studio", path: ".", resources: [.copy("Resources")])
    ]
)
