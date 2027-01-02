# What Floe does not do yet

The gaps as they stand. The [roadmap](https://www.getthaw.app/floe/roadmap) says which come next, and the [changelog](../CHANGELOG.md) lists each release's known issues.

## Extensions

[Raycast API compatibility](COMPAT.md) goes through the API part by part.

- **Sign-in uses Raycast's service for now.** It is temporary and may stop working. Floe's own service is planned. GitHub and GitLab extensions use `gh` and `glab`.
- Deeplinks from outside Floe while Raycast is installed: a `raycast://extensions/…` link opened in a browser or another app goes to Raycast. Without Raycast, Floe asks before it runs the command, and only for a command that is installed and enabled. A link to any other command does nothing, and Floe doesn't offer it from the Extension Store. The same link opened by an extension runs the command in Floe, when that command is installed and enabled.
- AI tools and window management.
- An extension's Swift helper is built the first time a command calls it, which takes a few minutes and needs Apple's Swift tools (Xcode, or `xcode-select --install`). Rust helpers do not run on macOS, as in Raycast.
- `react-dom/server`, which a few extensions use to draw text.
- Dependencies that only work once their install scripts have run: Floe installs extensions with scripts off.
- Encrypted SQLite databases (`better-sqlite3-multiple-ciphers` with a key).

## Search and AI

- Searching your notes.
- AI chat.

## Files

- A picture file with several pictures in it, such as an animated GIF, is not edited.
- A PDF made smaller does not keep its outline. A PDF with a password, or with limits on copying or printing, is not edited.
- Copy Text finds nothing in a PDF of scanned pages that has no text of its own: such pages hold pictures of text.
- A GIF is made only of a video of 30 seconds or less. An edit of a video cannot be stopped once it has started, and shows no progress.
- Move to Folder moves a file within one disk. A folder on another disk is refused, since the move would be a copy.
- Old screenshots are moved to the Trash only from the folder macOS saves them to and from the other screenshot folders in Settings, not from folders inside those. The receipt of a pass lists them, and they are put back from the Trash by hand.

## Sync

- **Nothing syncs until a release is signed for iCloud.** [Development](DEVELOPMENT.md#settings-sync) has the steps.
- **Sync is off until you switch it on** in Settings > Sync.
- Script commands do not sync.
- What does sync, in the main: aliases, hotkeys, favorites, hidden results, appearance, snippets and quicklinks. Extension settings sync while "Include extension settings" is on. [Development](DEVELOPMENT.md#settings-sync) has the full list, and what stays on each Mac.
- Passwords go through iCloud Keychain, by a separate switch that is off until you choose it.
