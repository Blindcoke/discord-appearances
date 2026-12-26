# Discord Appearances

Turn on your camera in Discord and arrive like Itachi: 3D crows swarm in under a blood moon, form your silhouette, then burst apart to reveal you, dressed as Itachi: Sharingan, scratched Leaf headband, long bangs and Akatsuki cloak.

![The burst](docs/burst.png)

![The look](docs/look.png)

![Whole entrance](docs/preview.png)

A macOS menu bar app. It passes your webcam through the effect and into the OBS Virtual Camera, which Discord uses as its camera. All processing is local.

## Setup (macOS 14+, Apple silicon, Xcode)

1. `brew install --cask obs`, open OBS once and click **Start Virtual Camera**. Approve the camera extension in System Settings > General > Login Items & Extensions > Camera Extensions. Then **quit OBS**: it only needs to be installed, not running.
2. `./build.sh`, then `open "build/Discord Appearances.app"` and allow camera access.
3. Restart Discord and pick **OBS Virtual Camera** in Settings > Voice & Video.

## Menu (bird icon)

- **Photograph Empty Room**: step out of view within 8 seconds. You then appear in your real room instead of in front of the red moon. Retake it if the camera moves.
- **Itachi Look**: turns the costume on or off. It follows your head, turns with it, and blinks with you.
- **Replay Entrance**, camera choice, **Start at Login**.

## Notes

- With the costume on, video is one frame (33 ms) behind, so the costume always lines up with your face.
- The app must be running for the effect to play. Any app that uses OBS Virtual Camera triggers it, including Discord's camera preview.
- Discord shows a preview before a call's camera goes live. The app follows Discord's local call log (`discord-webrtc_0`) so the entrance plays again when the call itself starts, and so your camera switches off promptly. Other apps fall back to a check every 30 seconds.
- Builds are signed ad hoc, so macOS may ask for camera access again after a rebuild.

## Design notes

- While nobody is watching, the app sleeps until the camera driver reports that it was opened.
- Video uses the camera's native 420v format, and App Nap is held off only while video is live. If the Mac gets hot, video drops to 15 fps.
- If the camera is unplugged or stalls, the app shows the opening scene and reconnects, to another camera if needed.
- It borrows OBS's camera driver because shipping its own camera extension needs a signing identity. Shaders compile at launch (about 0.3 s) so that building doesn't need Xcode's separate Metal Toolchain.
- Logs: `/usr/bin/log stream --predicate 'subsystem == "local.discord-appearances"'`
- To work on it in Xcode, open `Package.swift`. Format with `swift format -i -r Sources`.

## Tests

    B="build/Discord Appearances.app/Contents/MacOS/DiscordAppearances"
    "$B" --selftest logic    # on/off detection, with a fake driver
    "$B" --selftest frames   # rendered output
    "$B" --selftest speed    # frame time and memory
    "$B" --render DIR        # preview sheets
    "$B" --status            # is the virtual camera installed?
