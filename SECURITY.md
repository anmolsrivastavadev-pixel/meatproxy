# Security and privacy

[Report a vulnerability privately on GitHub](https://github.com/anmolsrivastavadev-pixel/meatproxy/security/advisories/new). Use this channel for unintended screen sharing, actions after cancellation, unexpected input in another window or a generated panel that can trigger desktop actions.

Include the commit or app version, macOS version, permissions granted, typed or spoken input, and the smallest steps that reproduce the problem. Explain what you expected to stay on the Mac and what you observed. Use a disposable document and invented data. Omit tokens, account details, real screenshots and private transcripts. Please keep sensitive details out of public issues and pull requests.

## Before testing

- Close private windows and hide notifications. Screen Recording alone allows the app to share a main-display image with Codex. Denying Accessibility limits input control but does not prevent image sharing.
- Audio is transcribed on the Mac. Visual planning can send partial transcripts and screenshots during speech pauses by default. Disable **Plan visual tasks during speech pauses** under **Preferences → More options** to wait for the final transcript. Separately, **Wait before opening apps, tabs or scrolling** delays early local actions.
- To request a text-only panel, type a prompt beginning with `UI ` and review it before choosing **Generate**. Follow-ups can send previous generated content. Ordinary desktop requests can fall back to visual control.
- Supervise the session. Press Esc twice within one second to stop the session and dictation. This cannot retract data already sent or undo completed actions.

To withdraw access, quit meatproxy and remove its grants in **System Settings → Privacy & Security** under Accessibility, Screen & System Audio Recording and Microphone. Check for older copies if you have rebuilt the app.
