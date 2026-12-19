<h1 align="center">LightSnap</h1>
<p align="center">Capture a whole page, mark up the important steps, and keep a screenshot in view while you work.</p>
<p align="center">
  <a href="README.md">简体中文</a> ·
  <a href="https://github.com/YoyoLin008/LightSnap/releases/latest">Download for Apple silicon</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="LICENSE">MIT license</a>
</p>

LightSnap is a native menu bar app for **macOS 15 or later**. The interface is available in English and Simplified Chinese.

![LightSnap 1.5 editing a screenshot of its own shortcut settings, with two numbered captions, arrows and the editing toolbar](docs/images/editor-en.png)

<p align="center">Use <kbd>N</kbd> for numbered captions and <kbd>A</kbd> for arrows. This screenshot shows the editor explaining how to change the capture shortcut.</p>

## Get started

**Choose your language** in the menu next to the globe at the bottom left of Settings. Choose **System Default**, **简体中文**, or **English**. LightSnap switches immediately and remembers your choice.

1. On a Mac with Apple silicon, download the Apple silicon ZIP from [Releases](https://github.com/YoyoLin008/LightSnap/releases/latest). Unzip it, move **LightSnap.app** to **Applications**, and open it. The app has a local ad hoc signature and has not been notarized by Apple. If macOS blocks it, you can [build it locally](#build-from-source).
2. Enable LightSnap in **System Settings → Privacy & Security → Screen & System Audio Recording**. Reopen the app if prompted.
3. Press **⌘⇧3** or click **Start Capture**. On any display, drag to select a region or click the blue outline of a window, the menu bar, or the Dock. Click an empty part of the desktop to select the whole display.
4. Click the blue **✓ Copy** button or press **Return** to copy. Press **Space** to save or **Esc** to cancel.

If **⌘⇧3** is taken, reopen LightSnap from Spotlight. Under **Shortcuts**, click the blue key combination beside **Start Capture** and press a new combination. The shortcut stays active when you close Settings. [See the shortcut settings](docs/images/shortcut-settings-en.png).

## Explain a sequence

To try the steps shown above, select a region or open an existing screenshot with **Edit Image…**.

1. Press **N**, click to place a number, and type a caption. Press **Return** or click away to confirm. Leave the caption blank to keep just the number.
2. Click to add the next number. Press **A** and drag toward the control you want to highlight.
3. Press **V** to move a number and its caption together. Press **Return** to copy the result or **P** to pin it.

## Keep a reference visible

Press **P** or click the pin icon. The selection stays in place and a brief outline confirms it’s pinned. Dragging a pin to another display never enlarges it beyond its original size. Oversized pins shrink to fit and return to their original size when dragged back.

Scroll to zoom. Hover to reveal the close button and opacity slider. Right-click for opacity presets, a copy of the original, or **Edit a Copy**.

<p align="center"><img src="docs/images/pin-menu.png" width="764" alt="The annotated shortcut settings pinned on screen with the context menu open at 100% opacity"></p>

## Capture a long page

Select the scrolling area and press **S**. Scroll a little less than half a screen at a time. Wait for the height in the side preview to increase before continuing. Press **E** to edit the result, **Return** to copy it, or **Space** to save it.

[View the long capture of the guide (584 × 1872)](docs/images/guide-capture.png). This example uses [LightSnap’s stitching code](Sources/Stitch.swift) to join 12 window captures taken while scrolling through the guide in macOS TextEdit.

<details>
<summary>What if the preview stops growing?</summary>

In this capture the preview is still at 378 pixels. The orange message asks you to scroll more slowly. Scroll back until some of the previous text is visible, then continue in smaller steps.

![LightSnap showing the selected text, scroll controls, side preview and overlap warning](docs/images/scroll-overlap.png)

</details>

For automatic scrolling, press **S** again and grant Accessibility access if prompted. Manual scrolling works without that permission.

## More tools

| Task | How to use it |
| --- | --- |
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
