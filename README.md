# iPhone projects

| Project | What it does |
| --- | --- |
| [BeatFlash](#beatflash) | Follow music with the iPhone rear light |
| [SheetTwin](SheetTwin/) | Convert a photographed table into an Excel workbook |
| [PawArchive](PawArchive/) | Keep pet records and scan vaccination documents |

# BeatFlash

BeatFlash detects beats on an iPhone and can pulse the rear light in time with the music. Use the microphone for nearby speakers, import a local audio file, or try the bundled drum demo. Audio processing runs on the device.

## Try it

1. Open BeatFlash.xcodeproj in Xcode. Select your signing team and a unique bundle identifier.
2. Run on an iPhone with iOS 16 or later. Leave the rear light off.
3. Select Demo and tap Start. Watch the counter as the 12 drum hits play.
4. For live music, select Microphone and grant access. Stop playback before adjusting sensitivity.

**Flashing light warning:** Keep the rear light off around anyone sensitive to flashing lights. Never aim the light at people.

## Test the beat detector

From the repository root on a Mac, run

```sh
swiftc BeatFlash/BeatDetector.swift Tests/main.swift -o /tmp/beatflash-tests
/tmp/beatflash-tests BeatFlash/Demo.wav
```

The detector lives in BeatDetector.swift. BeatSession.swift handles audio input, playback and torch control. The app includes English and Simplified Chinese text.
