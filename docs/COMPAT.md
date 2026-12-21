# Raycast API compatibility

What Floe's runtime does with each part of Raycast's API. [What Floe does not do yet](LIMITATIONS.md) lists the gaps, and [Tested against real extensions](#tested-against-real-extensions) has what happened when Floe built and ran Raycast's own.

Supported works as in Raycast. Partial works, with the difference in Notes. Not yet does nothing, or fails with a message.

## Views

| API | Status | Notes |
| --- | --- | --- |
| `List` | Partial | A controlled `searchText` and `throttle` are ignored. The list's own filtering matches each typed word as text in the title, subtitle or keywords. |
| `List.Item`, `List.Item.Detail`, `List.Section` | Supported | |
| `List.EmptyView` | Partial | Its icon is not shown. |
| `List.Dropdown`, `Grid.Dropdown` | Supported | |
| `Grid` | Partial | As `List`. |
| `Detail` | Supported | |
| `Form` | Partial | `enableDrafts`, `storeValue` on fields, `onFocus`, `onBlur` and a field ref's `focus()` do nothing. `Form.LinkAccessory` is not shown. |
| Form fields | Partial | `Form.DatePicker` ignores `min` and `max`. `Form.Dropdown` shows no item icons. `info` shows only on `Form.TextField`. |
| `MenuBarExtra` | Partial | An item's `alternate` is not shown. |
| `ActionPanel`, sections and submenus | Supported | |
| `Action`, `Action.Style` | Supported | |
| `Action.OpenInBrowser`, `Open`, `OpenWith`, `CopyToClipboard`, `Paste`, `Push`, `ShowInFinder`, `SubmitForm`, `ToggleQuickLook`, `PickDate`, `CreateSnippet`, `CreateQuicklink` | Supported | |
| `Action.Trash` | Partial | As `trash`. |
| `Action.InstallMCPServer` | Not yet | Shows a toast that Floe can't install MCP servers. |
| `useNavigation` | Supported | |

## Feedback and the window

| API | Status | Notes |
| --- | --- | --- |
| `showToast`, `Toast` | Supported | |
| `showHUD` | Partial | `clearRootSearch` and `popToRootType` are ignored. |
| `confirmAlert` | Supported | |
| `closeMainWindow` | Partial | `popToRootType` is followed: `Suspended` keeps the command until the launcher shows again, `Immediate` ends a command with a view, and `Default` follows the pop-to-root setting. `clearRootSearch` is ignored. In a background run it does nothing, and the run goes on. |
| `popToRoot` | Partial | `clearSearchBar` is ignored. |
| `clearSearchBar` | Partial | `forceScrollToTop` is ignored. |

## System

| API | Status | Notes |
| --- | --- | --- |
| `open`, `showInFinder` | Supported | |
| `trash` | Partial | Floe moves items into `~/.Trash` itself, so Finder's Put Back does not work for them. |
| `getApplications`, `getDefaultApplication`, `getFrontmostApplication` | Supported | |
| `getSelectedText`, `getSelectedFinderItems` | Supported | |
| `Clipboard.copy`, `Clipboard.clear` | Supported | |
| `Clipboard.paste` | Partial | From a menu bar or background command it only copies, and a HUD says to press ⌘V. |
| `Clipboard.read`, `Clipboard.readText` | Partial | `offset` reads Floe's clipboard history, so it finds nothing while that history is off. |
| `captureException` | Partial | The error goes to the command's log. Nothing is reported. |

## Storage, preferences and arguments

| API | Status | Notes |
| --- | --- | --- |
| `LocalStorage` | Supported | Each value is encrypted with AES-256-GCM under a key for that extension, derived from one Floe keeps in the login keychain, as Raycast encrypts its own. |
| `Cache` | Supported | |
| `getPreferenceValues`, every preference type | Supported | |
| `openExtensionPreferences` | Supported | |
| `openCommandPreferences` | Partial | Opens the extension's page in Settings, as `openExtensionPreferences` does. |
| Arguments | Partial | Asked for in a form before the command runs, not in the search bar. |
| `launchType`, `launchContext`, `fallbackText` | Supported | |

## Environment and commands

| API | Status | Notes |
| --- | --- | --- |
| `environment` | Partial | `textSize` is always `medium` and `raycastVersion` always `1.100.0`. `appearance` is read once, when the command starts. |
| `process.env` | Partial | An extension gets the variables your shell exports that tools need, such as `PATH`, `HOME`, the locale and proxy settings, and not the rest; `Sources/Floe/Extensions/ExtensionEnvironment.swift` lists them. An extension that reads a token from your shell finds it only after you switch on "Pass on everything your shell exports" on its page in Settings. `RAYCAST_SCHEME` is not set, so an extension builds `raycast://` links, which is what Floe runs. |
| `launchCommand` | Supported | |
| `updateCommandMetadata` | Supported | |
| Deeplinks | Partial | A `raycast://extensions/…` link that an extension opens runs the command in Floe, with its `arguments`, when that command is installed and enabled (a link that leaves out a required argument opens the command's form, filled in with the rest) (and its owner matches, when the extension names one). A menu bar command already in the menu bar is left as it is. `launchContext` and `fallbackText` in the link are ignored. A bare `raycast://`, which an extension opens to bring the window back after a prompt, shows the launcher with the command still open. Any other link goes to the system. The same link opened from a browser or another app goes to Raycast; when Raycast is not installed, Floe asks before it runs the command, and only for a command that is installed and enabled. |

## AI, sign-in, browser and windows

| API | Status | Notes |
| --- | --- | --- |
| `AI.ask` | Partial | Needs an AI source in Settings. `creativity` is ignored, and `model` only guides which model the source uses. |
| AI tools (`tools` in the manifest) | Not yet | |
| `OAuth.PKCEClient` | Partial | Sign-in goes through Raycast's redirect service for now. GitHub, Linear and Notion sign-ins addressed to Raycast's servers go to Floe's own service. GitHub and GitLab use `gh` and `glab`. `providerIcon` and `description` are not shown. |
| `BrowserExtension` | Partial | Read through AppleScript from Safari, Dia, Helium, Chrome, Brave, Edge and Vivaldi. Other browsers are not read. Tabs have no favicon. |
| `WindowManagement` | Partial | Needs Accessibility access, and `environment.canAccess` says no without it. A desktop is a screen and the Space it shows now: other Spaces are not listed, and a window can't be moved to one. A window's position is measured from the top left of its desktop, below the menu bar. A full-screen window can't be given a frame until it leaves full screen. |

## Icons, images, colors and keyboard

| API | Status | Notes |
| --- | --- | --- |
| `Icon` | Partial | Drawn as SF Symbols. An icon with no close symbol shows a dashed square. |
| `Image` | Partial | `fallback` is ignored, and the only mask drawn is the circle. |
| `Color` | Partial | Raycast's named colors, hex values and dynamic colors (`{ light, dark }`) work, and a dynamic color follows a change of appearance. `adjustContrast` is ignored. |
| `Keyboard.Shortcut`, `Keyboard.Shortcut.Common` | Supported | |
| API 1.x names and `render()` | Supported | |

## `@raycast/utils`

Floe runs the copy the extension installed, against the API above. A helper works as far as the API it calls does.

| API | Status | Notes |
| --- | --- | --- |
| `usePromise`, `useCachedPromise`, `useFetch`, `useCachedState`, `useLocalStorage`, `useFrecencySorting`, `useStreamJSON` | Supported | |
| `useExec`, `runAppleScript`, `useSQL`, `executeSQL` | Supported | |
| `showFailureToast`, `getFavicon`, `getAvatarIcon` | Supported | |
| `useForm` | Partial | Errors show, but the first invalid field is not focused. |
| `useAI` | Partial | As `AI.ask`. |
| `withAccessToken`, `OAuthService` | Partial | As `OAuth.PKCEClient`. |
| `createDeeplink` | Partial | As deeplinks. |

## Command modes

| API | Status | Notes |
| --- | --- | --- |
| `view` | Supported | |
| `no-view` | Supported | Runs until it finishes. After the launcher goes back to the root search, it gets up to a minute more. |
| `menu-bar` | Partial | You add each one by hand. None starts at launch. |
| `interval` | Supported | |

## Node and npm

| API | Status | Notes |
| --- | --- | --- |
| `node-fetch`, `undici`, `ws` | Supported | |
| `.wasm` imports | Supported | |
| `react-dom` | Partial | Only `unstable_batchedUpdates` and `flushSync` do anything. `createPortal` throws. |
| `react-dom/server` | Not yet | |
| `better-sqlite3` | Partial | Runs on Bun's SQLite. Encrypted databases do not open. |
| Other V8 native addons | Not yet | Bun cannot load them. |
| Install scripts | Not yet | Floe installs extensions with scripts off. |
| `swift:` helpers | Partial | Built on the first call, which takes a few minutes and needs Apple's Swift tools. |
| `rust:` helpers | Not yet | Every call fails, as in Raycast on macOS. |

## Tested against real extensions

On 2026-10-18, 1,850 of the 3,443 extensions in Raycast's extensions repository were installed with install scripts off and built with Floe's runtime. The view commands that could run without the app were run.

- **Built:** 6,035 of 6,052 macOS commands. The 17 that failed are in 6 extensions.
- **Ran:** up to two view commands per extension, for 10 seconds each, with no app to answer requests such as the clipboard or the browser. Of the 1,077 view commands that ran, 677 showed content, 192 showed a form, 62 showed an empty view, 9 showed nothing, 97 failed and 40 stopped at sign-in.
- **Not run:** 626 view commands that need preferences first and 38 that need arguments. 588 extensions whose code runs AppleScript or shell commands, moves files to the Trash or calls Swift or Rust. 90 extensions with no view command.
- **Not covered:** no-view and menu bar commands, commands that need preferences, arguments or sign-in, extensions that run AppleScript or shell commands, and how a command looks.

The build failures, by cause:

| Cause | Commands | Extensions |
| --- | --- | --- |
| A JSX entity escape Bun does not read | 1 | 1 |
| An import that only a package's CommonJS build has | 12 | 2 |
| An import of something not installed, in code that does not run | 2 | 2 |
| A Git dependency that its install script builds | 2 | 1 |

Built again on 2026-10-21, every command in the first three causes built. The 2 with the Git dependency still fail.
