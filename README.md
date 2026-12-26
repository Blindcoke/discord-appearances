# Discord Appearances

Turn on your camera in Discord and arrive like Itachi: crows swarm in, form your silhouette, then burst apart to reveal you.

![Preview](docs/preview.png)

A macOS menu bar app. It passes your webcam through the effect and into the OBS Virtual Camera, which Discord uses as its camera. All processing is local.

## Setup (macOS 14+, Apple silicon, Xcode)

1. `brew install --cask obs`, open OBS once and click **Start Virtual Camera**. Approve the camera extension in System Settings > General > Login Items & Extensions > Camera Extensions. Then **quit OBS**: it only needs to be installed, not running.
2. `./build.sh`, then `open "build/Discord Appearances.app"` and allow camera access.
3. Restart Discord and pick **OBS Virtual Camera** in Settings > Voice & Video.

## Menu (bird icon)

- **Photograph Empty Room**: step out of view within 8 seconds. You then appear in your real room instead of in front of the red moon. Retake it if the camera moves.
- **Replay Entrance**, camera choice, **Start at Login**.

## Notes

- The app must be running for the effect to play. Any app that uses OBS Virtual Camera triggers it, including Discord's camera preview.
- Discord shows a preview before a call's camera goes live. The app follows Discord's local call log (`discord-webrtc_0`) so the entrance plays again when the call itself starts, and so your camera switches off promptly. Other apps fall back to a check every 30 seconds.
- Builds are signed ad hoc, so macOS may ask for camera access again after a rebuild.

## Tests

    B="build/Discord Appearances.app/Contents/MacOS/DiscordAppearances"
    "$B" --selftest logic    # on/off detection, with a fake driver
    "$B" --selftest frames   # rendered output
    "$B" --selftest speed    # frame time and memory
    "$B" --render DIR        # preview sheets
    "$B" --status            # is the virtual camera installed?
