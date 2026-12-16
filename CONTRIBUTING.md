# Contributing to meatproxy

A useful first contribution is a command that takes an unexpected route. For example, compare typed `Open YouTube` with `Open YouTube!`. Punctuation can change whether a request runs locally or enters visual control. Test the route with a fixture before trying it on a real desktop.

For ordinary bugs, [open an issue](https://github.com/anmolsrivastavadev-pixel/meatproxy/issues/new) with the app version, macOS version, input language, exact synthetic phrase, input method and expected versus observed behaviour. For unexpected disclosure or unintended control, [report privately](SECURITY.md).

## Follow a request through the code

| Stage | Implementation | Tests to start with |
| --- | --- | --- |
| Capture a typed command or transcribe speech | [Interface](Sources/Meat/Interface.swift), [Voice](Sources/Meat/Voice.swift) | [SubmissionTests](Tests/MeatTests/SubmissionTests.swift), [VoiceTests](Tests/MeatTests/VoiceTests.swift) |
| Decide whether to run locally, open a panel or request visual help | [Flow](Sources/Meat/Flow.swift), [Shortcuts](Sources/Meat/Shortcuts.swift) | [SubmittedCommandTests](Tests/MeatTests/SubmittedCommandTests.swift), [PanelRoutingTests](Tests/MeatTests/PanelRoutingTests.swift) |
| Validate panel data and draw native controls | [PanelSpec](Sources/Meat/PanelSpec.swift), [BoardView](Sources/Meat/BoardView.swift) | [PanelTests](Tests/MeatTests/PanelTests.swift) |
| Request a visual plan and apply desktop actions | [Agent](Sources/Meat/Agent.swift), [Desktop](Sources/Meat/Desktop.swift) | [AgentTests](Tests/MeatTests/AgentTests.swift), [FocusTests](Tests/MeatTests/FocusTests.swift) |

Keep the two Codex paths separate. Generated panels use a text-only thread and a restricted [tile schema](GENERATIVE-UI.md). Visual planning uses screenshots and structured actions. If a change moves a command between these paths, describe the effect on data sharing in the pull request.

## Run checks

Follow the [build instructions](README.md#get-started). Run a focused suite while developing, then the release suite before submitting code.

```sh
swift test -c release --filter SubmittedCommandTests
swift test -c release
```

If signing fails in an iCloud-synced checkout, try `swift test -c release --scratch-path "$(mktemp -d)"`. Report the XCTest totals, including skips. A skipped live check leaves that behaviour unverified.

### Optional checks

Run each command separately. The speech replay synthesises a command with Samantha and requires installed US English dictation. It uses neither microphone input nor real desktop actions.

```sh
Scripts/check-speech.sh
```

The account probe checks a signed-in Codex CLI. The visual probe sends a synthetic red square to a model and consumes quota. Neither needs a desktop screenshot.

```sh
MEATPROXY_CHECK_CODEX=1 swift test -c release --filter testOptionalAccountProbe
MEATPROXY_CHECK_VISION=1 swift test -c release --filter testOptionalVisualProbe
```

Include a regression test with a bug fix. In the pull request, list the commands you ran and distinguish simulated results from observed behaviour on a Mac. Never commit private screen captures, account logs or recorded conversations.

## Roadmap

These are proposed contributions for the preview, with no release dates assigned.

- **Command routing** — Add paired English and Italian fixtures for corrections and punctuation. Assert whether each request needs a screenshot.
- **Browser navigation** — Compare the same synthetic browser task with and without a named browser. Check the final page as well as the submitted address.
- **Panel accessibility** — Check keyboard traversal and VoiceOver labels for generated charts, the timer and the compact command bar. Document any controls that cannot be reached.
