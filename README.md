# Phasegrid Studio

A native Swift digital audio workstation for iPadOS 17 and later. The iPad interface uses SwiftUI, with trackpad gestures and Magic Keyboard controls. A Swift synthesizer and sample mixer feed AVAudioEngine. The same renderer generates stereo WAV exports.

## On iPad

Open `Phasegrid.swiftpm` in Swift Playgrounds and press Run. The bundled song **After Hours** contains eight channels and sixteen bars. Press Space to play. Click the rack to program steps. Double-click a clip to open its piano roll, drag clips or notes to move them, and drag their right edges to resize. Secondary-click a clip for more options. The keyboard icon lists shortcuts.

The project menu supports editable Phasegrid files and MIDI note imports. The sound browser supports audio import and microphone recording. Channel settings include pan, level, cutoff, delay, reverb, and arrangement automation. Export offers stereo WAV, MIDI, and an editable project including imported samples.

## Device IPA

The **Build iPad IPA** workflow runs the renderer checks on macOS, compiles the Release configuration for a physical arm64 iPad, checks the binary's platform, and uploads `Phasegrid.ipa` inside the **Phasegrid-iPad** artifact.

The Actions build produces an IPA for **local signing**. On Windows, use an iPad sideloading tool such as Sideloadly to sign it with your Apple account and install it onto your connected device. Signing credentials and device provisioning stay outside the repository.

For a development-signed build from Xcode, open `Phasegrid.xcodeproj`, select your Apple development team under Signing & Capabilities, and build for your registered iPad.
