# Hawa (هوا)

Draw in the air with your fingertip, slice fruit with it, write Arabic letters in the air
and get text back, or see your whole body as a skeleton with a few observations about how
you are standing. The camera stays on the phone: Flutter and MediaPipe, Android, nothing
uploaded.

Who it is for: someone who wants to play with hand tracking on a phone without ARCore, a
headset or an account, and who would rather the app say what it sees than guess.

<img src="docs/shots/hawa-body-mode.png" width="340" alt="The app, browser build">

*The browser build in `docs/`, with a still photo standing in for the camera. The mode
bar, the colour palette and the status panel are the real interface; the phone build
uses the live camera.*

## Download

1. Open <https://github.com/samygamalelshaeir-lab/hawa/releases/latest>
2. Download `hawa-0.3.2-arm64.apk` from the Assets section.
3. Open it on the phone and allow installing from this source when Android asks.

Android, arm64. It is not on Google Play. The first run asks for the camera; if you
refuse, the app explains the refusal in Arabic and offers the system settings page.

## The four modes

**Draw.** Pinch thumb and index to draw. The number of fingers you hold up changes the
colour (1 to 4), and a wider pinch gives a thicker brush. Open your palm for about a
second to clear the canvas. Point with one finger to drag a stroke you already drew.
Hold a fist for about a second to turn the cut-out on or off, which keeps only your
silhouette in front of the camera.

**Play.** A fruit slicer, played with the fingertip: fruit flies up, you cut it with the
tip of your index finger, and you have three lives. No controller, no touch.

**Write.** Pinch to write in the air; lift your hand and the stroke is recognised after
a moment. The text appears in a bar you can copy. Built in: the digits 0 to 9 and their
Arabic-Indic forms ٠ to ٩, plus eight Arabic words in `assets/templates.json`. Anything
else you teach it: write the word once, name it, and it becomes one more template.

**Body.** 33 pose points drawn as a skeleton over the whole body, with observations
about what the camera sees: shoulders, trunk, head and neck. They are descriptions of a
picture, not a diagnosis.

## Why the drawing stays where you drew it

This is the part that took the work. There is no ARCore here and no depth sensor, so the
app estimates how the camera moved between two frames: it finds corners in the previous
grey frame, matches each patch in the current frame, keeps only the pairs that are
clearly the best match, fits a similarity transform (pan, roll, a little zoom) with
RANSAC, and moves every stroke by that transform. `test/anchor_test.dart` drives exactly
the code the app runs, so the anchoring is measured and not just eyeballed.

## Recognition without a model file

Handwriting recognition is dynamic time warping against plain point lists: strokes are
normalised to a unit box, resampled by arc length, and compared with every template in
both directions. No network, no model download, and a word you add is one more entry in
a JSON file.

## Browser build

The same Flutter code builds for the browser, and `docs/` is that build, served at
<https://samygamalelshaeir-lab.github.io/hawa/>. It has scenarios for each part, picked
with a query string: `?s=camera`, `?s=body`, `?s=track`, `?s=fingers`, `?s=draw`,
`?s=anchor`, `?s=write`. The camera scenario uses the real camera of the machine; the
others use still photos from `assets/` so the behaviour can be checked without one.

## Build and run

Android, with a phone connected:

```bash
flutter pub get
flutter run
```

Release APK:

```bash
flutter build apk --release --target-platform android-arm64
```

The result is `build/app/outputs/flutter-apk/app-release.apk`. The camera and the
MediaPipe tasks live on the Kotlin side (`android/app/src/main/kotlin/com/samygamal/hawa/`):
CameraX for the frames, then HandLandmarker, PoseLandmarker and ImageSegmenter from the
MediaPipe Tasks library, streamed to Dart over an event channel.

Browser build: `lib/web_main.dart` is the entry point, built with the base path `/hawa/`
so it serves from a GitHub Pages project site, and the copy in `docs/` is that build. The
web side talks to MediaPipe through `web/mp.js`.

## Tests

```bash
flutter test
```

- `test/anchor_test.dart` runs the motion estimator and the transform it produces, on
  synthetic camera motion.
- `test/posture_test.dart` runs the posture observations on pose data.
- `test/recognizer_test.dart` runs the template recogniser.

`tools/gen_templates.py` and `tools/gen_samples.py` generated the built-in handwriting
templates and the sample strokes.

## Stack

Flutter and Dart for the app and the drawing, Kotlin for the camera and the models,
MediaPipe Tasks (HandLandmarker, PoseLandmarker, SelfieSegmenter) on the device, and
MediaPipe Tasks for the web in the browser build. No backend, no analytics, no network
calls at all.

## Known limits

- **The release build has not been tried on a real phone yet.** `INSTALL-CHECK.md` lists
  the four things to check on the first run, in order. The frame rate and the model time
  on a phone's GPU are not measured; the numbers in the reports come from a browser on a
  CPU, so they are not evidence of how a phone performs.
- **Anchoring needs texture and light.** It follows corners, so a blank wall, a dark room
  or a fast whip of the camera will drift. The stroke follows the scene only as well as
  the estimate does.
- **One hand at a time.** The gesture engine reads the first hand MediaPipe reports, so a
  second hand in frame is ignored.
- **Writing recognises digits and the words you taught it.** It is not a general Arabic
  handwriting recogniser; a word it has never seen comes back as the nearest template.
- **Body observations are not a diagnosis.** They describe what the camera sees, and
  nothing about bones, injuries or causes.
- **Android arm64 only**, no store listing, and the interface is in Arabic.
- **The browser build is a demo**, with still photos instead of a camera in most
  scenarios.

## Privacy

- The camera frames are used on the device and never uploaded. There is no server and no
  analytics.
- The three models (`hand_landmarker`, `pose_landmarker_full`, `selfie_segmenter`) travel
  inside the app and run locally.
- Nothing is saved to disk: no photos, no strokes, no history. The browser build runs
  entirely in the page and sends nothing.

## Licence

MIT, see [LICENSE](LICENSE). © 2026 Samy Gamal. The MediaPipe models inside `assets/` and
`web/models/` are Apache 2.0.

## How to reach me

Any question, problem or suggestion: open an issue in this repository, or reach me on
GitHub at [@samygamalelshaeir-lab](https://github.com/samygamalelshaeir-lab) or on
[LinkedIn](https://www.linkedin.com/in/samy-gamal-elshaeir-181b48357).

## About me

I am Samy Gamal, a computer science student at King Salman International University,
third year, graduating 2028. I build small apps end to end, from the idea to the version
people download, and I work in Python and Flutter.

I am looking for an internship in Flutter, web or security, remote or in Egypt.
