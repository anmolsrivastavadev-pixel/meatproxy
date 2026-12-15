# Native panels for meatproxy

This experimental extension uses the component-driven approach demonstrated by [OpenUI](https://www.openui.com/). The native renderer accepts a small meatproxy-specific JSON format. It does not consume OpenUI Lang.

## Try it

Build with `bash build.sh` and open `dist/meatproxy.app` after quitting any other copy. Use Control–Space and type one of these phrases.

| Request | Behaviour |
| --- | --- |
| Show me my Mac's performance | Samples CPU every two seconds, estimates RAM usage from active, wired and compressed pages, and lists free space, battery charge and running apps |
| Control my Mac | System output volume, mute and Settings links |
| Create a timer for 25 minutes | Countdown with local notifications if permitted. Follow with “pause”, “add 5 minutes”, “resume” or “reset” |
| Build me a calculator | Immediate-operation arithmetic keypad. “Open Calculator” still launches the installed app |
| Explain quantum computing | Review a Codex prompt and choose Generate |
| UI show a bar chart for Mon 3, Tue 7 and Wed 4 | Review the request, generate the chart, then say “make it a donut chart” |

Bare subjects such as “calculator” and “Mac performance” and requests like “Show me calculator” use desktop planning and can send a screenshot to Codex. For local panels say “Build me a calculator” or “Show me my Mac’s performance”.

The prefix `UI ` always selects text-only panel review, even for prompts mentioning a timer or Mac performance. Use it to request a panel without a screenshot. Requests about visible tabs, windows, or a screen, such as “Explain this screen”, can use visual control and send screenshots to Codex. Searches and typing commands containing panel names stay on the desktop command path. Other recognised prompts include “compare”, “explain” and “make a checklist”. Other requests retain normal desktop automation behaviour, which can act automatically and share screenshots. Use synthetic examples during testing.

## Contributor guide

1. `Flow` routes local and generated requests before desktop automation. A single board lives for the session. Pin keeps a board across unrelated desktop commands. Replacing a panel with another, dismissing it or ending the session clears its state, including any timer.
2. `Board` dispatches typed local intents. The generated branch asks before sending text and previous generated content to its provider. Local form edits are never included in follow-ups. No widget cache is written to disk.
3. The `PanelProvider` implementation in Agent.swift starts a separate ephemeral Codex thread. It streams assistant text deltas keyed by turn ID. The provider receives no desktop image or desktop action interface in this path. Each newline commits a complete validated tile. The final response is validated again. A request identifier prevents stale results after cancellation.
4. `Tile.Kind` and the exhaustive SwiftUI switch in `TileView` form the registry. Extend both and add a validation case and rendering test. Generated data cannot select local controls, URLs, executables or external actions. App-authorised controls are separate from the generated schema.

Each line contains one object. A group may contain other validated tiles.

```json
{"kind":"group","title":"Release","children":[{"kind":"checklist","items":["Run tests","Review changes"]},{"kind":"progress","items":["Review"],"values":[0.5]}]}
{"kind":"bar","title":"Sample counts","items":["Mon","Tue","Wed"],"values":[3,7,4]}
```

Limits are 64 KiB per response, 12 top-level objects, 16 KiB and 24 nodes per object, four levels including the root, and 64 items per node. Charts require one finite value per label. Table cells use a pipe separator. Text and code render literally. Generated form and choice state is local to the view. Unknown objects fail validation.

Run `swift test -c release --filter PanelTests` for isolated tests or omit the filter for the full suite. No account is required for the panel tests.

## Scope

This preview supports one expandable panel at a time. It does not implement detachable windows, persistent dashboards, scheduling, file reorganisation, live travel/weather/GitHub providers, media transport, maps, galleries, syntax highlighting or direct display brightness control. Generated answers have no live data feed. The existing desktop operator is a separate subsystem. Its actions are not subject to the panel validator.

For an opt-in text-only integration test, sign into Codex and run `MEATPROXY_LIVE_PANELS=1 swift test -c release --filter PanelTests.testLiveCodexPanels`. This consumes account quota and checks streaming deltas and numeric values using synthetic data.
