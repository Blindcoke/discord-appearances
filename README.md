# Discord Appearances

Turn on your camera in Discord and arrive like Itachi: 3D crows swarm in under a blood moon, form your silhouette, then burst apart to reveal you, dressed as Itachi: Sharingan, scratched Leaf headband, long bangs and Akatsuki cloak.

![The burst](docs/burst.png)

![The look](docs/look.png)

![Whole entrance](docs/preview.png)

## Powers

![Fireball, Amaterasu, Tsukuyomi and Sharingan](docs/powers.png)

| Do this | What happens |
|---|---|
| Hold **two fingers up, together**, near your face (about half a second) | You scatter into crows, then return |
| Hold an **open palm** still, facing the camera | A fireball grows in your hand and follows it. Close or lower your hand to put it out |
| Say **"Amaterasu"** (macOS 26 or later) | Black flames for 8 seconds |
| Say **"Tsukuyomi"** (macOS 26 or later) | Your room becomes the red moon world for 9 seconds |
| Say **"Sharingan"** (macOS 26 or later) | The camera rushes into your eyes, which turn into the Mangekyo |

A peace sign, pointing, a fist or a wave does nothing. One power plays at a time. All except the fireball are also in the menu.

## All gestures in one picture

![Gestures](docs/gestures.png)

## Second look: Ken Kaneki

![Kaneki with his Rinkaku kagune](docs/kaneki.png)

Switch into **Ken Kaneki** by doing his **knuckle-crack hand gesture** (press your thumb against your bent index finger while keeping the other fingers open, or press your other hand's index knuckle), in front of your chest or beside your face, not on it, saying **"Я гуль"** / **"Токийский гуль"** / **"Канеки"** (macOS 26 or later), or picking **Become Kaneki** in the menu. An anime impact flash & crimson fracture shatters the screen, revealing Kaneki with sleek sweeping white hair, a sculpted black leather zipper mask & eyepatch, a glowing crimson Kakugan eye, and a black battle suit.

Switch back to **Itachi** by holding **two fingers up together**, saying **"Итачи"** / **"Itachi"**, or picking **Return to Itachi** in the menu. Repeating a character's gesture while already in that mode plays their signature animation instead of toggling back. Every new entrance starts as Itachi.

| Do this as Kaneki | What happens |
|---|---|
| **Knuckle-crack gesture**, or say **"1000 минус 7"** / **"Ошиете йо"** / **"Oshiete yo"** | The camera rushes into your glowing Kakugan eye in stark black-and-white noir with crimson veins |
| Hold **three fingers up** (index, middle, ring), or say **"Кагуне"** / **"Ринкаку"** | Four animated crimson Rinkaku kagune tentacles erupt behind you for 9 seconds |
| Hold an **open palm** still, facing the camera | A crimson Rinkaku kagune claw rises over your hand and leans with it |
| Hold **two fingers up, together**, or say **"Итачи"** | 3D crows swarm in and burst apart to return you to Itachi |

The Itachi powers are off while Kaneki is here.

## Third look: Chud

![Chud](docs/chud.png)

**Cry**: put a fist on each eye, both at once, and rub like a crying baby. You can also say **"Nothing ever happens"** or **"Billions must die"** (macOS 26 or later), or pick **Become Chud** in the menu. The picture is scribbled over, and you come back as a pen drawing that turns and talks with you, crying. His black-dot eyes open, blink and look around with yours. Your body and hands become a live sketch of what is really there.

| Do this as Chud | What happens |
|---|---|
| Say **"Nothing ever happens"**, or **cry** again | Your room becomes a notebook page with a perfectly flat chart for 9 seconds |
| Say **"Billions must die"** | A big red button pops up and waits 20 seconds for you to **press it with your hand**. Then: red alert, a falling bomb, and... nothing ever happens |
| Hold **two fingers up, together**, or say **"Itachi"** | Crows return you to Itachi |
| **Knuckle-crack gesture**, or say **"Канеки"** | You become Kaneki |

The other looks' powers, and the fireball, are off while Chud is here.

## Fourth look: the teacher

![The teacher](docs/teacher.png)

Say **"Hypergamy"** (macOS 26 or later), or pick **Explain Hypergamy** in the menu. You become a small Chud standing at a whiteboard, with the hypergamy chart on it. Your room is not shown. His face copies yours, and he leans when you move.

| Do this as the teacher | What happens |
|---|---|
| **Move a hand**, either one, anywhere in the picture | You hold the stick. It moves with your hand like a cursor on a trackpad, and stays where you leave it. It never moves by itself |
| Say **"Nothing ever happens"** | The board says so too |
| Say **"Hypergamy"** again | The chart comes back |
| **Cry** (two fists on your eyes), or say **"Billions must die"** | You become Chud |
| **Two fingers up, together**, or the **knuckle crack** | You become Itachi or Kaneki |

A macOS menu bar app. It passes your webcam through the effect and into the OBS Virtual Camera, which Discord uses as its camera. All processing is local.

## Setup

You need a Mac with Apple silicon (M1 or newer), macOS 14 or later, and Xcode from the App Store (open it once so it finishes installing). Spoken phrases need macOS 26 or later.

1. Install [OBS](https://obsproject.com) (or `brew install --cask obs`), open it once and click **Start Virtual Camera**. Approve the camera extension in System Settings > General > Login Items & Extensions > Camera Extensions. Then **quit OBS**: it only needs to be installed, not running.
2. In Terminal, download, build and open the app:

        git clone https://github.com/Blindcoke/discord-appearances.git
        cd discord-appearances
        ./build.sh
        open "build/Discord Appearances.app"

3. Allow camera and microphone access. The microphone is only for the spoken powers; you can say no.
4. Restart Discord and pick **OBS Virtual Camera** in Settings > Voice & Video.

Keep the app open and turn on your camera in Discord. You start as Itachi. To change:

| To become | Do this | Or say |
|---|---|---|
| **Chud** | Two fists on your eyes, like crying | "Nothing ever happens" |
| **The teacher** | No gesture | "Hypergamy" |
| **Kaneki** | Thumb pressed on your bent index finger, other fingers open | "Kaneki" |
| **Itachi** | Two fingers up, together | "Itachi" |

You can also switch in the bird menu.

## Menu (bird icon)

- **Photograph Empty Room**: step out of view within 8 seconds. You then appear in your real room instead of in front of the red moon. Retake it if the camera moves.
- **Itachi Look**: turns the costume on or off. It follows your head, turns with it, and blinks with you.
- **Hand Signs** and **Voice Spells**: turn each one on or off.
- **Replay Entrance**, camera choice, **Start at Login**.

## Notes

- With the costume on, video is one frame (33 ms) behind, so the costume always lines up with your face.
- The app must be running for the effect to play. Any app that uses OBS Virtual Camera triggers it, including Discord's camera preview.
- Discord shows a preview before a call's camera goes live. The app follows Discord's local call log (`discord-webrtc_0`) so the entrance plays again when the call itself starts, and so your camera switches off promptly. Other apps fall back to a check every 30 seconds.
- Builds are signed ad hoc, so macOS may ask for camera access again after a rebuild.

- The microphone is open only while your camera is being watched, and works even if you are muted in Discord. Speech is recognised on this Mac by Apple's models and is not recorded. The Japanese model is downloaded once from Apple.
- Words can be missed with some accents (Tsukuyomi most often), and close sound-alikes ("camera to Syria") can set it off.

## Working on it

1. Create a branch: `git switch -c my-change`.
2. Edit the code. For Xcode, open `Package.swift`.
3. Format it: `swift format -i -r Sources`.
4. Quit the app from its bird menu, run `./build.sh` and open it again.
5. Run the [tests](#tests), then open a pull request. Without write access, fork the repo first.

| File in `Sources/` | What it does |
|---|---|
| `Effect.swift` | The engine: current look, powers, timing and drawing |
| `Chud.swift`, `Teacher.swift` | Drawings and animations of those looks |
| `Costume.swift` | Face tracking and the costume |
| `Hands.swift` | Hand gestures and the teacher's stick |
| `Voice.swift` | Spoken phrases |
| `Shaders.swift` | Shared graphics code |
| `VirtualCamera.swift` | Sending video to OBS's camera |
| `main.swift` | The menu, camera and command-line options |
| `Preview.swift`, `SelfTest.swift` | Preview pictures and tests |

To add a character, start from `Teacher.swift`, the smallest one. Then add its look in `Effect.swift`, its phrase in `Voice.swift` and its menu item in `main.swift`.

## Design notes

- `Hands.swift` turns Vision's 21 hand points into signs, which must be held and released. The same points keep your real hand in front of the wig and cloak.
- `Chud.swift` holds the third look: ink layers at different depths, traced by hand as strokes, and the shaders that draw them.
- `Voice.swift` runs English, Japanese and Russian dictation side by side, so Russian Kaneki phrases and Japanese/English anime words are caught locally.

- While nobody is watching, the app sleeps until the camera driver reports that it was opened.
- Video uses the camera's native 420v format, and App Nap is held off only while video is live. If the Mac gets hot, video drops to 15 fps.
- If the camera is unplugged or stalls, the app shows the opening scene and reconnects, to another camera if needed.
- It borrows OBS's camera driver because shipping its own camera extension needs a signing identity. Shaders compile at launch (about 0.3 s) so that building doesn't need Xcode's separate Metal Toolchain.
- Logs: `/usr/bin/log stream --predicate 'subsystem == "local.discord-appearances"'`

## Tests

    B="build/Discord Appearances.app/Contents/MacOS/DiscordAppearances"
    "$B" --selftest logic    # on/off detection, with a fake driver
    "$B" --selftest frames   # rendered output
    "$B" --selftest speed    # frame time and memory
    "$B" --selftest voice    # synthetic voices through the real recogniser
    "$B" --render DIR        # preview sheets
    "$B" --powers DIR        # hand signs and powers
    "$B" --kaneki DIR        # the second look (Ken Kaneki)
    "$B" --selftest speed-kaneki  # frame time of the second look
    "$B" --chud DIR          # the third look (Chud)
    "$B" --teacher DIR       # the fourth look (the teacher)
    "$B" --gestures FILE.png # the gesture guide; fails if a drawn gesture is not recognised
    "$B" --selftest speed-chud    # frame time of the third look
    "$B" --status            # is the virtual camera installed?
