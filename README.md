<img src="Docs/icon.png" alt="" width="88" align="right">

# meatproxy

Control your Mac by voice or keyboard from a floating SwiftUI command bar. Open apps, set timers and find onscreen text locally, or ask Codex to work through a task on your main display.

**Early preview · macOS 26+ · Swift 6.2+ · [MIT](LICENSE)**

[Get started](#get-started) · [Commands](#try-it) · [Privacy](#control-and-privacy) · [Contribute](CONTRIBUTING.md) · [Security](SECURITY.md)

<img src="Docs/voice.png" width="512" alt="The command bar listening to the sample phrase Open Calculator">

> [!IMPORTANT]
> Visual control can send screenshots to Codex and act without another confirmation. By default, planning can start **during a pause in speech**, before you finish speaking. To wait for the final phrase, turn off **Preferences → More options → Plan visual tasks during speech pauses**. Press **Esc twice within one second** to end a session.

## Three ways to use the bar

| Type this after setup | What happens |
| --- | --- |
| `Open Calculator` | A local shortcut launches the macOS app. |
| `Build me a calculator` | A local keypad appears above the command bar. |
| `UI show a bar chart of miles walked Mon 2 Tue 4 Wed 3 Thu 5 Fri 4 Sat 7 Sun 6` | Review the prompt and choose **Generate**. Codex receives text and returns data for a native panel. This uses account quota. |

<details>
<summary>See a sample chart and follow-up prompt</summary>

<img src="Docs/chart.png" width="512" alt="A weekly walking chart with a draft request to switch to a line chart">

Both previews use the app’s SwiftUI views with sample data. See the [panel guide](GENERATIVE-UI.md) for follow-ups, supported components and privacy boundaries.

</details>

## Get started

Install Xcode with Swift 6.2 or later and select it as your developer directory. Setup also requires a compatible Codex app-server and ChatGPT sign-in. If you don’t have one of the bundled copies listed below, install the [Codex CLI](https://developers.openai.com/codex/cli/). Clone this repository, then build and open the app.

```sh
git clone https://github.com/anmolsrivastavadev-pixel/meatproxy.git
cd meatproxy
./build.sh
open dist/meatproxy.app
```

You can move the app to Applications before the first launch. Quit any older version first. This build is signed locally. For a consistent identity across builds, use `SIGN_AS="Apple Development: Your Name (TEAMID)" ./build.sh` with your own certificate. Rebuilding with an ad hoc signature can require fresh permissions.

If you build inside an iCloud-synced folder and see a Finder metadata warning, copy the app outside that folder before opening it. For a fresh installation, these commands create a new directory and verify the installed copy. If the directory already exists, choose a new destination first.

```sh
mkdir -p ~/Applications
mkdir ~/Applications/meatproxy &&
  cp -RX dist/meatproxy.app ~/Applications/meatproxy/ &&
  codesign --verify --strict ~/Applications/meatproxy/meatproxy.app &&
  open ~/Applications/meatproxy/meatproxy.app
```

Sign in through Codex, choose **Open meatproxy**, then press **Control–Space**. Type **Open Calculator** and press Return. You can try this before granting screen or input access.

### Choose what to enable

| Feature | Setup |
| --- | --- |
| Open common apps and websites | Connect Codex, then choose **Open meatproxy**. If the app detects that you’re signed out, it returns to setup. Recognized local shortcuts can run without screen capture. |
| Dictation | Install English (US) or Italian in System Settings → Keyboard → Dictation. Pick the same language in Preferences and allow microphone access when you press the mic. |
| Find onscreen text | Add the current app under Privacy & Security → Screen & System Audio Recording, in the screen recording list above the audio-only list. |
| Click, scroll and type | Enable the current app under Privacy & Security → Accessibility. |
| Visual tasks | Install a recent [Codex CLI](https://developers.openai.com/codex/cli/) with app-server support, sign in with ChatGPT and choose **Preferences → More options → Refresh**. You need an account with an image-capable model. Submitted visual requests can send screenshots to Codex with Screen Recording alone. Clicking, typing and scrolling require Accessibility. |

The app searches the ChatGPT and Codex bundles, Homebrew, `/usr/local/bin` and `~/.local/bin` for Codex. Settings shows the detected shortcut. If Control–Space is taken, try Control–Option–Space or the waveform icon in the menu bar. Use **Show in Finder** to distinguish builds when updating permissions. Remove stale entries, add the current app and restart.

## Try it

For a local shortcut, type the command without extra punctuation. For example, **Open YouTube** opens the site directly. A typed **Open YouTube!** or a multi-step request can instead use visual control and send a screenshot to Codex. Voice recognition ignores trailing punctuation on spoken shortcuts. For a direct Google search, type **Search Google for Northern Lights**.

| Command | How it works |
| --- | --- |
| Open Discord | Codex can launch an installed app by name even when it is off screen. |
| Open Monkeytype | Codex can navigate through a browser. Unfamiliar sites require visual access. |
| Open Notes | Launches an installed app locally. |
| Open Safari and search Google for the Northern Lights | A spoken prompt can launch Safari early and search directly. Typed multi-step prompts use visual control. |
| New tab | Sends Command–T to the focused app. Arrow commands like “right arrow” also work locally. |
| Open YouTube | Opens the website directly. |
| Search YouTube for piano lessons | Codex navigates the browser using screenshots. |
| Play the first video | Codex looks for the first visible result. Browser autoplay policies still apply. |
| Pause the video | Codex uses the visible player controls. |
| Scroll down | Scrolls under the pointer. |
| Highlight Save | Looks for one matching label with Apple Vision and draws a ring around it. |
| Click on Save | Attempts an exact local match. Use a disposable document. |
| Apri Calcolatrice | Opens Calculator using an Italian command. |
| Find the font size selector and tell me which size is selected | Sends a screenshot to Codex if no local shortcut applies. |

Video search and playback use visual control, which sends screenshots to Codex and uses quota. macOS may ask for screen capture consent even after the initial setup. Only approve it for a build you trust.

Use the chevron at the left of the bar for compact mode, preferences and session controls. During a task, press the square Stop button to cancel and keep dictation active, including in compact mode. Press the mic again to stop listening. Dictation can open an app or tab, or scroll, before you finish a compound command. Enable **Wait before opening apps, tabs or scrolling** to delay it. The timer measures time to the first action or reply. Preferences lists image-capable models and the speeds offered for each model. Automatic prefers gpt-6.2-sol when available. Fast and Ultrafast can use more quota. If the selected model no longer supports your saved speed, meatproxy saves Standard. Select a faster speed again to re-enable it. Stop dictation before switching languages.

## Control and privacy

**Watch the screen while the app works.** Moving the mouse, scrolling or typing in another app interrupts work when global input monitoring is available. If you see “You took control” immediately after Send, let trackpad scrolling settle before retrying. Press **Esc twice within one second** to end a session and stop dictation. Stopping cannot undo completed actions.

- The voice helper processes audio on this Mac. Transcribed requests can reach Codex. Apple dictation languages must be installed locally.
- **Plan visual tasks during speech pauses** is on by default. Turn it off in **Preferences → More options** to wait for the final phrase. Early planning can send an unfinished request and screenshot to Codex and use quota even if you change your mind. Visual actions wait for the matching final transcript.
- Unmatched commands can fall back to visual control. That sends the request, preferences, front app name and main-display images to Codex in an ephemeral thread. Close private windows and hide notifications first. The app does not save screenshot files. Codex manages sign-in and service usage.
- The app filters some sensitive windows, checks coordinates and focus, and caps a request at 48 rounds of up to 10 actions each. These checks can miss sensitive information. Avoid passwords, private messages, payments and irreversible tasks.
- The visual planner uses structured responses. It can misunderstand a label or click the wrong target. New actions can occur without another confirmation. A change of focus can interrupt a sequence. The app checks the new screen before continuing. It stops after 60 seconds without progress, five successive action batches with no visible effect or six consecutive wait-only batches.

## Development

```sh
swift test -c release
```

The Swift package has no external library dependencies. The default suite uses local fixtures and isolated controls. See [Contributing](CONTRIBUTING.md) for the code map, optional probes, speech replay and [roadmap](CONTRIBUTING.md#roadmap).

Speech timing tests cover 393 English and Italian inputs compared with Volo 1.2.1. Live results depend on the speech recognizer, browser, network and model. These tests do not establish full equivalence.

## Project

Inspired by [Volo](https://github.com/federicobarrosgiuffrida/Volo) and independently implemented by [Anmol Srivastava](https://github.com/anmolsrivastavadev-pixel) with AI-assisted development. Independent of OpenAI and the Volo project. Released under the [MIT licence](LICENSE).
