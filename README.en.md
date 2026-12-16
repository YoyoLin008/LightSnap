<p align="center">
  <img src="docs/images/icon.png" width="112" alt="LightSnap app icon">
</p>
<h1 align="center">LightSnap</h1>
<p align="center">Capture a whole page, mark up the important steps, and keep a screenshot in view while you work.</p>
<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="https://github.com/YoyoLin008/LightSnap/releases/latest">Download for Apple silicon</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="LICENSE">MIT license</a>
</p>

LightSnap is a native menu bar app for **macOS 15 or later**. The app interface is in Simplified Chinese.

![LightSnap stitching a three-day travel journal, with a 3,000-pixel preview beside the selected area](docs/images/scrolling.png)

[View the full scrolling capture](docs/images/stitched.png) · The demo pages are original illustrations. LightSnap stitched the journal and drew the annotations below.

## Get started

1. On a Mac with Apple silicon, download `LightSnap-1.4.1-arm64.zip` from [Releases](https://github.com/YoyoLin008/LightSnap/releases/latest). Unzip it, move **LightSnap.app** to **Applications**, and open it. The app has a local ad hoc signature and has not been notarized by Apple. If macOS blocks it, you can [build it locally](#build-from-source).
2. Enable LightSnap in **System Settings → Privacy & Security → Screen & System Audio Recording**. Reopen the app if prompted.
3. Press **⌘⇧3** or click **开始截图** (Start capture). On any display, drag to select a region or click the blue outline of a window, the menu bar, or the Dock. Click an empty part of the desktop to select the whole display.
4. Press **Return** to copy, **Space** to save, or **Esc** to cancel.

If **⌘⇧3** is taken, reopen LightSnap from Spotlight. Under **快捷键** (Shortcuts), click the blue key combination beside **开始截图** and press a new combination. The shortcut stays active when you close Settings. [See the shortcut settings](docs/images/shortcuts.png).

## Capture a long page

Select the scrolling area and press **S**. Scroll slowly inside the selection and watch the side preview grow. Leave some overlap between frames and keep fixed headers outside the selection. Press **E** to edit the result, **Return** to copy it, or **Space** to save it.

For automatic scrolling, press **S** again and grant Accessibility access if prompted. Manual scrolling works without that permission.

## Explain a sequence

After selecting, press **N** and click to place a number. Type a caption and press **Return**, or click away to keep just the number. You can move the number and caption together. Add arrows, shapes, highlights, or freehand notes.

![Two numbered captions and arrows point to the PNG option and the Export button in an example dialog](docs/images/annotations.png)

## More tools

| Task | How to use it |
| --- | --- |
| Keep a reference visible | Select a region and press **P**. Drag the pin to move it or scroll to zoom. Hover to reveal the [close button and opacity slider](docs/images/pin.png). |
| Sample a color | Hover over a pixel before selecting. Press **H** for HEX, **R** for RGB, or **Z** for your custom format. |
| Extract text | Select an area and press **O** to read Chinese or English text, QR codes, and barcodes. Translation may require a language download from macOS. |
| Record video or audio | Click the camera in the selection toolbar to record a region. Use the menu bar for full-screen video (MP4) or audio alone (M4A). Enable Microphone access if you want to record your voice. |

LightSnap processes captures locally and has no built-in upload or analytics service. Each selection stays on one display. To switch displays after selecting, right-click to clear the selection, then move the pointer.

## Build from source

Use Xcode or the Command Line Tools with the macOS 15 SDK or newer. Quit any running copy of LightSnap before launching a new build.

```sh
git clone https://github.com/YoyoLin008/LightSnap.git
cd LightSnap
./build.sh
open build/LightSnap.app
```

The script builds for your Mac, applies and verifies a local signature, then runs regression tests. macOS may ask for screen recording permission again after a rebuild.

## Contributing

[Open an issue](https://github.com/YoyoLin008/LightSnap/issues) with your macOS version and the steps to reproduce the problem. Please remove private information from any screenshots. For code changes, run `./build.sh` before opening a pull request.

Released under the [MIT license](LICENSE).
