# Changelog

All notable changes to Floe are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

The `release.yml` workflow reads the section matching the release tag
(`## [tag]`) and uses it as the release notes for both the GitHub Release
and the Sparkle appcast, unless overridden with the `release_notes` input.

Each release's sections go in this order:

1. `### New`
2. `### Changed`
3. `### Fixed`
4. `### Known issues`

Leave out a section that would be empty. If one runs long, split it by area
with `####` headings, such as `#### Search`. Do not put the area in the
section's name.

Anything else goes before the first section, or in its own section after
these four.

## [Unreleased]

## [0.9.0] - 2027-01-02

**macOS 26 and later · Build 18**

### New

- **Script commands with arguments can ask for them in a form**: press Tab on a selected script, type its alias followed by a space, or run it with a hotkey. Required arguments are checked before the script runs, and skipped optional arguments keep later arguments in their positions ([#168](https://github.com/thaw-app/Floe/issues/168)). By @poife in [#189](https://github.com/thaw-app/Floe/pull/189).
- **Script command arguments support `password`, `dropdown`, and `percentEncoded`**: password fields mask what you type, dropdowns pick from declared choices, and percent-encoded arguments are URL-encoded before they reach the script ([#169](https://github.com/thaw-app/Floe/issues/169)). By @poife in [#190](https://github.com/thaw-app/Floe/pull/190).
- **Switch to Previous Sound Output** goes back to the speakers or headphones you used before, and back again, from the search or with a hotkey.
- **`port` on its own lists every TCP port your apps and servers listen on**, with the folder each one runs in.
- **Toggle Microphone Mute** turns the microphone in use off and back on, from the search or with a hotkey.
- **Keep Awake can end by itself**: type `awake 2h`, `awake until 18:30`, or `awake until` and the name of a running process. `caffeinate` works in place of `awake`, and `awake off` ends it.
- **A cup in the menu bar shows while your Mac is kept awake**, with the time left. Its menu adds time, stops it, or lets the display sleep.
- **Show What's Using It** in the Actions menu of a file or a folder lists the apps that have it open, and `using` with a path does too, so you can quit the one in the way.
- **Eject All Disks names the apps that keep a disk busy** when it can't eject one.
- **Change more text from the search**, typed or copied: `camelcase`, `slug`, `sortlines`, `cleanpdf`, `formatjson`, `unixtime` and others that `keywords` lists.
- **Copy Text Under Pointer** copies the text of the button, label or error message under the pointer, even where it can't be selected, from the search or with a hotkey.
- **Search Files shows what is in a folder**: how many items it holds, the first of them and its size.
- **A bookmark opens in the browser profile it is saved in** when Chrome, Brave, Edge, Vivaldi, Helium or Chromium has more than one, and its row shows the profile's name.
- **Hyper key on the Keyboard page in Settings** makes Caps Lock or a right-hand modifier count as ⌃⌥⇧⌘ while you hold it.
- **Placeholders in snippets and quicklinks do more:** `{clipboard | trim | uppercase}` changes a value, `{date format="yyyy-MM-dd" offset="+1d"}` writes a date your way, `{clipboard offset=1}` is an earlier copy and `{snippet name="…"}` is another snippet.
- **Import snippets from Alfred and from the text replacements in System Settings** on the Snippets page in Settings.
- **Paste Sequentially** pastes your newest copy, then the next older one each time you run it, from the search or with a hotkey.
- **Back up automatically on the Sync page in Settings** saves your settings to a file every day, week or month and keeps the newest five.
- **Edit a picture from its Actions menu (⌘K):** make it smaller, convert it, resize it or remove its background, each as a new file beside the original, or copy the text in it.
- **Make a PDF smaller or copy its text from its Actions menu (⌘K).** The smaller PDF is a new file beside the original.
- **Make a video smaller, save its sound or turn it into a GIF from its Actions menu (⌘K)**, each as a new file beside the original.
- **Old screenshots move to the Trash after 7, 30 or 90 days** once you choose a time in Settings › Commands, except the ones you pin in Search Screenshots (⇧⌘P).
- **Move to Folder… in a file's Actions menu (⌘K):** type part of a folder's name and press Return, with the folder that kind of file last went to first. Its receipt puts the file back.
- **Auto Quit on the Applications page in Settings** quits the apps you choose once they have been in the background for 1 to 15 minutes, and waits while they play sound or the microphone or camera is in use.
- **Drag the launcher by an empty part of it to move it.** It opens where you left it from then on, and goes back to its usual place once you drag it near there ([#178](https://github.com/thaw-app/Floe/issues/178)).

### Changed

- **Updates are about half the size on a Mac with Apple silicon**, starting with the one after this version.
- **Your input source comes back when Floe closes**, when Floe switched to an ASCII-capable one as it opened.
- **Import from Raycast keeps quicklinks with dates, earlier copies and modifiers**, which it left out before.

### Fixed

- **Floe opens on macOS 26.0 to 26.3.** It used a logging call those versions lack, which stops an app as it starts.
- **Floe stays hidden when launched at login**, instead of opening the search bar on startup. By @poife in [#193](https://github.com/thaw-app/Floe/pull/193).
- **A file you move to the Trash from Search Files or the screenshot search has a receipt**, so Floe can put it back.
- **From macOS 27.3, Floe asks for System & App Protection Override instead of Accessibility** and says how to add it in System Settings.
- **An app you quit from `kill` or `port` leaves the list once it has closed**, without changing the search.
- **The Extension Store opens even when GitHub does not answer**, with the list it had last time, and says when to try again if there is none yet ([#177](https://github.com/thaw-app/Floe/issues/177)).
- **Return on a `define` result shows the definition.** Its window, which a script's output and a checkpoint's details use too, stayed hidden while another app was active. By @sienkus in [#185](https://github.com/thaw-app/Floe/pull/185).
- **A search for windows or menu items shows them as soon as you allow access**, without typing it again.
- **Snippets, quicklinks, checkpoints and other saved lists are no longer overwritten when Floe can't read their file.** The file is kept next to the new one, with `unreadable` in its name.
- **Snippets and quicklinks stay on your other Macs when one Mac can't read its file**, and come back on that Mac once you add or change one there.
- **An extension, script or shortcut that can't start says why**, instead of showing an error number.
- **A command line that uses a program you just installed is recognized within a minute**, without restarting Floe.
- **A program you just installed is suggested as you type a command within a minute**, without restarting Floe.
- **An extension is no longer offered an update when GitHub didn't say there is one.**

### Contributors

- @poife asked for and added the form for script command arguments and their `password`, `dropdown` and `percentEncoded` kinds ([#168](https://github.com/thaw-app/Floe/issues/168), [#189](https://github.com/thaw-app/Floe/pull/189), [#169](https://github.com/thaw-app/Floe/issues/169), [#190](https://github.com/thaw-app/Floe/pull/190)), and fixed the launcher opening at login ([#193](https://github.com/thaw-app/Floe/pull/193)).
- @sienkus reported and fixed Return on a `define` result showing nothing ([#184](https://github.com/thaw-app/Floe/issues/184), [#185](https://github.com/thaw-app/Floe/pull/185)).
- @halidaee asked for dragging the launcher ([#178](https://github.com/thaw-app/Floe/issues/178)).
- @z76k reported that the Extension Store did not load ([#177](https://github.com/thaw-app/Floe/issues/177)).

## [0.8.0] - 2026-12-26

### New

- **Typing a path, such as `~/Desk`, completes it**, and Tab fills in the selected file or folder. By @milch in [#148](https://github.com/thaw-app/Floe/pull/148).
- **Run any of the first nine results with ⌘1 to ⌘9** in the search, Clipboard History, Search Files and the menu bar search, or with keys of your own on the Keyboard page in Settings. By @milch in [#146](https://github.com/thaw-app/Floe/pull/146).
- **Move Window to Next Display** and **Move Window to Previous Display** send the window in front to another display, where a tiled window keeps its tile. By @unsecretised in [#144](https://github.com/thaw-app/Floe/pull/144).
- **Switch to an ASCII-capable input source when opening Floe** via an optional setting on the Keyboard page in Settings. By @poife in [#158](https://github.com/thaw-app/Floe/pull/158).
- **Text size on the General page in Settings** draws the whole app in Small, Default, Large or Extra Large, and the launcher grows with larger text.
- **VoiceOver reads the row the arrows are on** in the launcher, its searches, extensions and Settings, and says toasts, errors and questions as they appear.
- **About says when Floe stays on a test release** until the chosen update channel has a newer version, with a button to download the latest stable one.
- **The calculator converts an amount of money on its own**, such as `500 yen` or `$20`, to your region's currency when exchange rates are on in Settings > Privacy.
- **A calculator answer has actions:** paste it into the app in front (⌘↩), copy its number without the unit, copy the whole calculation, put the answer in the search field, or swap the units of a conversion.
- **The calculator reads sums in words**, such as `2 plus 2`, `square root of 625`, `20% off 80` and `5 as % of 20`.
- **The calculator answers questions about dates**, such as `days until 25 dec`, `35 days ago`, `monday in 3 weeks` and `10pm to 2am`.
- **More calculator functions and units**, such as `round(2.345, 2)`, `max`, `gcd`, `3.3 to nearest quarter`, `2rem in px` and `100 months in years and months`.
- **`5pm ldn in sf` takes a time of day from one place to another**, and `time in 4 hours` and `time diff paris` answer too.
- **`calc` and a space lists the calculations you copied an answer from**, kept for a month unless Remember searches is off in Settings › Privacy.
- **Results you pick come first next time:** a result you open a few times from the same letters leads them, such as Safari for `s`, unless Remember searches is off in Settings › Privacy.
- **Reset Ranking in a result's Actions menu** clears how often you opened it, so the search ranks it as new.
- **⌘↑ and ⌘↓ move through the search a section at a time.**
- **Paste as Plain Text in Clipboard History**, with ⇧↵, pastes a copied text without its formatting.
- **Show Package Contents in an app's Actions menu** opens the folder inside the app in Finder.
- **A calendar event with a meeting has Copy Address in its Actions menu**, which copies the meeting's link.
- **Move Up in Favorites and Move Down in Favorites**, with ⌥⌘↑ and ⌥⌘↓, put your favorites in the order you want when the search is empty.
- **Restore Window** puts the window in front back where it was, at the size it had, before Floe tiled or moved it.
- **Get Info in the Actions menu of a file, a folder or an app** opens Finder's info window for it.
- **⌘⇧. shows hidden files while you type a path**, and hides them again.
- **⌘+ and ⌘− make the thumbnails in Search Screenshots larger or smaller**, and ⌘0 puts them back to the size they start at.
- **Search Screenshots takes `name:`, `text:` and `date:`**, such as `date:yesterday text:error`, to look only in names, only in the text read, or only at a day, a week or a month.
- **⌘⇧S sorts the folder of a typed path** by what you use, by name, by date modified or by date created, and Floe keeps the order you chose.
- **Duplicate in a snippet's or a quicklink's editor in Settings** starts a new one from it.
- **A fallback's Actions menu has Move Up in Fallbacks, Move Down in Fallbacks and Remove from Fallbacks**, and a search quicklink or a command that takes text has Add to Fallbacks.
- **Clipboard History has a filter for Text, Links, Images and Files** beside its search, and ⌘P goes through them.
- **Set Alias and Hotkey in a result's Actions menu** opens a small form for both in the launcher.
- **Save as Snippet in Clipboard History**, with ⌘S, keeps a copied text as a snippet named after its first line.
- **Up Next shows the meeting about to start** above the empty search, once Floe has calendar access.
- **Set Alias on an emoji** gives it words of your own to find it by.
- **Clipboard History leaves out the apps you exclude** in Settings › Applications, or with Stop Saving Copies in the Actions menu of a copy found in the search.
- **Translate Selection** translates the text selected in the app in front, and takes a hotkey in Settings › Commands.
- **See what Floe can reach** on the Privacy page in Settings and in the welcome window opens a web page with the permissions Floe asks for, the addresses it contacts and the risks that remain.

### Changed

- **Browse Notes finds notes by the words in them**, listed after the notes named like your search.
- **The search finds a snippet by the words in its text**, from three letters on.
- **Rows and small buttons highlight under the pointer** in the Extension Store, Clipboard History and notes, and rows that a setting brings in settle into place.
- **A toast shows a tick or a cross under Differentiate Without Color**, where only its color told success from failure.
- **Recording a shortcut shows the keys you hold as key caps**, and the control shakes when a key needs a modifier.

### Fixed

- **When using a symbol as an alias, search works as expected.** A symbol can go right before the name, like `'fire`, or with a space, like alphanumeric aliases. By @milch in [#161](https://github.com/thaw-app/Floe/pull/161).
- **Extensions that draw images are now displayed correctly**, such as the gauges in Speedtest. Before, they would incorrectly show an empty grey box. By @milch in [#152](https://github.com/thaw-app/Floe/pull/152).
- **Progress icons that extensions draw in their lists no longer flash** as they update, such as Speedtest's. By @milch in [#152](https://github.com/thaw-app/Floe/pull/152).
- **⌘C copies the selected item in Clipboard History** and closes the launcher. By @milch in [#153](https://github.com/thaw-app/Floe/pull/153).
- **Shift-Delete removes the selected item in Clipboard History** and keeps your search text. Delete only edits the search field. By @milch in [#160](https://github.com/thaw-app/Floe/pull/160).
- **A password copied in a password manager is no longer saved** when you switch to another app right after copying it.
- **Pressing Return, Escape, or navigation keys while composing with an input method (IME) no longer triggers launcher actions** in the main window; the input method handles them instead. By @poife in [#157](https://github.com/thaw-app/Floe/pull/157).
- **The search answers the letters an input method is still composing**, so `safari` typed in Chinese Pinyin finds Safari before you press Return.
- **`1,5 + 2` is 3.5 where your region writes decimals with a comma.** Before, the calculator dropped the comma and answered 17.
- **`100 + 5 * 10%` is 100.5.** Before, the calculator took the percentage of the whole sum and answered 10.5.
- **The calculator draws the root of a decimal number whole:** `2.5^0.5` reads √2.5. Before, it read 2.√5.
- **A conversion that cannot be done calls `km/h` and `m/s` a speed.** Before, the calculator called them a time.
- **⌘Q in Settings quits Floe.** Before, it could close Settings alone and leave Floe running.
- **Confirmation messages show their whole text** instead of cutting off the end.

## [0.7.0] - 2026-12-10

**macOS 26 and later · Build 16**

### New

- **Search Screenshots finds your screenshots by name or by the text in them**, and pastes one into the app you were using. Show them as a grid or a list ([#126](https://github.com/thaw-app/Floe/issues/126)).
- **Paste Latest Screenshot** pastes your newest screenshot without opening the launcher.
- **Choose where macOS saves screenshots** in Settings › Commands, and add the folders apps like CleanShot or Shottr save to.
- **Snippets can use `{cursor}`**, as in Raycast, to put the cursor there once the snippet is pasted ([#124](https://github.com/thaw-app/Floe/issues/124)).
- **Clipboard History finds an image by the text in it**, shows that text under the preview, and copies it with Copy Text.
- **Emoji search knows the words people use**, so "lol" finds 😂, and it now finds flags, families and every other emoji made of several characters. The names and words come from the Unicode CLDR and Google's emoji-metadata.
- **Quick Look in Clipboard History**: press ⌘Y, or Space after moving with the arrow keys, to preview copied files.
- **Move the selection with keys of your own**, such as ⌃J and ⌃K, beside the arrow keys or in their place, on the new Keyboard page in Settings. By @milch in [#139](https://github.com/thaw-app/Floe/pull/139).
- **Search finds apps in folders of your own**, added in Settings › Applications ([#125](https://github.com/thaw-app/Floe/issues/125)). By @pedro-correia-tech in [#138](https://github.com/thaw-app/Floe/pull/138).
- **A Raycast link from a web page or another app runs its command in Floe** when Raycast isn't installed, once you agree.

### Changed

- **Searching Clipboard History and long extension lists is faster** as you type.
- **Apps you use often rank higher in search**, also when you open them from the Dock or the Finder rather than from Floe.

### Fixed

- **Searching an extension's actions with ⌘K ignores accents**, as Floe's own Actions menu does.
- **Pasting a snippet, an emoji or an AI answer waits for the app you came from**, so the paste no longer goes missing on a busy Mac.
- **A Raycast link that leaves out a value its command needs asks for it**, instead of starting the command without it.

### Contributors

- @milch added keys of your own to move the selection ([#139](https://github.com/thaw-app/Floe/pull/139)).
- @pedro-correia-tech asked for and added folders of your own for apps ([#125](https://github.com/thaw-app/Floe/issues/125), [#138](https://github.com/thaw-app/Floe/pull/138)).
- @johnborell asked for searching screenshots ([#126](https://github.com/thaw-app/Floe/issues/126)), as did @Nxt3 ([#104](https://github.com/thaw-app/Floe/discussions/104)).
- @Nosuchthing24 asked for a `{cursor}` placeholder in snippets ([#124](https://github.com/thaw-app/Floe/issues/124)).

## [0.6.1] - 2026-12-03

**macOS 26 and later · Build 15**

### Fixed

- **Screenshots copied from CleanShot show as images in Clipboard History**, with their preview, instead of as a file.
- **Ask AI works with opencode 2**, which stopped with "Unrecognized flag: --dir".

## [0.6.0] - 2026-11-29

**macOS 26 and later · Build 14**

### New

- **The Extension Store shows extensions as a list or as icons.** The list also shows each extension's author, how many commands it has, and whether it needs setup.
- **The Extension Store can show only installed extensions, or only those with an update**, and Update All updates them in one go.
- **Switch AI off** in Settings › AI. Ask AI leaves the search, and extensions that ask AI are told it's off.
- **Switch off any built-in command** in Settings › Commands, such as File Search or Clipboard History, and it leaves the search with its keyword and hotkey. Clipboard History off also stops recording what you copy, and File Search off stops the file index and deletes its list of file names.

### Changed

- **Updates come from a new address.** Floe now asks updates.thaw.run, an address the Thaw project runs, whether a newer version exists. That address sends Floe on to the same signed files on GitHub. Settings › Privacy names it.

## [0.5.0] - 2026-11-28

**macOS 26 and later · Build 13**

### New

- **Show or hide Punkto's apps from the launcher.** Type “punkto” to show the menu bar apps it hides or hide them again. With Thaw installed too, choose Punkto in Settings › Commands.
- **Apps answer to a typo or two**: `slakc` finds Slack and `chorme` finds Chrome, ranked below results with no typo ([#112](https://github.com/thaw-app/Floe/issues/112)).
- **Apps answer to their names in your Mac's language**, to Spotlight's other names such as Settings for System Settings, and to a Latin spelling such as `weixin` for 微信 ([#109](https://github.com/thaw-app/Floe/issues/109)).

### Changed

- **A shorter welcome**: one list of permissions, each with its own Grant Access button, then a last page with your shortcut, Launch at Login and the Raycast import.
- **Esc takes you back to the view you came from**, such as your file search after you open Clipboard History over it by its shortcut.

### Fixed

#### Launcher and search

- **Clicking outside the launcher closes it**, also when you click the app you were using ([#108](https://github.com/thaw-app/Floe/issues/108)).
- **Control-Option-Space no longer opens Floe** when its shortcut is Control-Space or Option-Space ([#100](https://github.com/thaw-app/Floe/issues/100)).
- **A web address with a slash in it**, such as `https://youtube.com`, offers to open it again instead of showing a calculator result. By @unsecretised in [#110](https://github.com/thaw-app/Floe/pull/110).
- **Emptying the file search shows your recent files**, not what you searched for before.
- **File search asks Spotlight when Floe's index can't follow changes on disk**, instead of showing files as they were.
- **Searches no longer stall while a folder with thousands of files changes.**
- **The file search opens by its shortcut** even while the menu bar search or Clipboard History is on screen.

#### Extensions and passwords

- **Remove Passwords from iCloud Keychain no longer deletes a password this Mac has no copy of**, and with sync off it keeps the passwords as you changed or deleted them on this Mac.
- **A password you type as a command's argument no longer shows in the list of running processes.**
- **Two commands of one extension running at once no longer erase each other's cached data.**
- **Extensions open their stored data faster.**

#### Everywhere else

- **Clipboard history keeps two different images that start alike**, each with its own pin.
- **A permission in the welcome no longer stays on “Waiting…” when you decline its prompt after a few minutes.**

### Contributors

- @unsecretised fixed web addresses with a slash in them ([#110](https://github.com/thaw-app/Floe/pull/110)).
- @gamedevCloudy asked for finding apps despite a typo ([#112](https://github.com/thaw-app/Floe/issues/112)).
- @nightsu asked for finding apps by their names in the Mac's language and by Pinyin ([#109](https://github.com/thaw-app/Floe/issues/109)).
- @naiyerasif reported that clicking outside the launcher didn't close it ([#108](https://github.com/thaw-app/Floe/issues/108)).
- @lucein1774 reported that Control-Option-Space opened Floe ([#100](https://github.com/thaw-app/Floe/issues/100)).

## [0.4.0] - 2026-11-22

**macOS 26 and later · Build 12**

This collects the 0.4.0 betas and release candidates for anyone updating from 0.3.0.

### New

#### Actions

- **Choose what Return does on a result**, and which rows the Actions menu (⌘K) shows, in what order and on which keys, in Settings › Actions ([#40](https://github.com/thaw-app/Floe/issues/40)). By @MintCollector in [#68](https://github.com/thaw-app/Floe/pull/68) and [#105](https://github.com/thaw-app/Floe/pull/105).
- **An app's hotkey runs its Primary Action**, set in Settings › Actions ([#40](https://github.com/thaw-app/Floe/issues/40)). By @MintCollector in [#81](https://github.com/thaw-app/Floe/pull/81).
- **Scripts can act on a result:** add `# @floe.subjects file, folder` or `# @floe.subjects text` and the script shows in that result's Actions menu ([INTERFACES.md](docs/INTERFACES.md#actions-on-results)).

#### Quicklinks

- **Import your Raycast quicklinks** from Settings › Quicklinks or the welcome window ([#74](https://github.com/thaw-app/Floe/issues/74)).
- **Quicklinks can use `{selection}` and `{clipboard}`** as in Raycast, and the selection needs Accessibility access ([#43](https://github.com/thaw-app/Floe/issues/43)).
- **A quicklink can open in an app of its own**, chosen under Open with.

#### Windows

- **Tile the window in front from the search** with Tile Window Left, Right, Top and Bottom, Maximize Window and Center Window (needs Accessibility access). By @unsecretised in [#67](https://github.com/thaw-app/Floe/pull/67).
- **Raycast extensions such as Window Layouts can move your windows** once Floe has Accessibility access.

#### Checkpoints and Settings

- **A checkpoint can clear your desk:** type `pause` and a name, press ⌘K, and choose Save and Hide Apps or Save and Quit Apps.
- **Choose a theme for Settings** in Settings › General: Match System, Light, Dark, or Black for OLED displays.
- **Hide Floe's icon in the menu bar** with Show in Menu Bar in Settings › General ([#71](https://github.com/thaw-app/Floe/issues/71)). By @unsecretised in [#72](https://github.com/thaw-app/Floe/pull/72).

### Changed

- **Extensions get only the shell variables tools need**, such as `PATH` and `HOME`, so turn on "Pass on everything your shell exports" on an extension's page in Settings if it read a token from your `.zshrc`.
- **⌘K opens the Actions menu inside the launcher**, with a search field and the keys that run each row. By @MintCollector in [#64](https://github.com/thaw-app/Floe/pull/64) and [#82](https://github.com/thaw-app/Floe/pull/82).
- **`define` lists matching words and shows the whole entry in Floe**; the Dictionary app moved to ⌘K, and Settings › Commands can rename `define` ([#57](https://github.com/thaw-app/Floe/issues/57)).
- **Extensions show more of their interface**, such as light and dark colors, section subtitles, icons on confirmations and shortcuts in menu bar commands.
- **Extensions build long lists in about half the time.**
- **An extension's command with no subtitle shows the extension's name at the right of its row**, so two commands with the same name can be told apart.
- **Floe does less work and holds less memory**: fast typing runs fewer searches, and calendar and emoji data load the first time you need them.
- **Floe leaves the keyboard and clipboard alone** when you have no snippets and clipboard history is off.
- **Updates download only what changed** when they can, a few megabytes instead of about 80.
- **Paths and links use a monospaced font.**
- **Lists fade out at the bottom edge** instead of cutting the last row off.
- **A command's status messages crossfade with its title** in the bottom bar.
- **Clipboard history has an Open Settings button when it's off.**
- **A command whose view Floe can't show yet says how to tell us**, with Report a Bug in Settings › About.
- **Tabs and pickers in Settings use the system's tabs control on macOS 27** and a glass selection on macOS 26.

### Fixed

#### Launcher

- **What's New opens at the version you have**, not the newest release.
- **The search shows your changes as soon as you close Settings**, including an extension you just installed.
- **Apps in a folder you deleted and recreated show up** without restarting Floe.
- **A command opened by its hotkey or a link while another search is open gets your typing**, so Return runs the command instead of pasting.
- **⌘Return, ⌥Return and ⇧Return work on a shell command in the search.** By @MintCollector in [#63](https://github.com/thaw-app/Floe/pull/63).
- **A larger system text size reaches more of Floe**, so file names, AI answer headings and list rows stop staying small or getting cut off.
- **The Actions menu opens at once.**
- **Ask AI and the search bar show one steady spinner** while they wait.
- **The file preview no longer wraps its key hints.**
- **The calculator groups large numbers the way your region writes them** and puts no comma after a minus sign.
- **Floe frees memory after you close it**, even when a command or dialog was still open.
- **Floe keeps running when the disk fills up while diagnostic logging is on**, and stops logging.

#### Commands

- **Commands that run without opening anything finish** and say when they fail.
- **Background commands keep running after they close the launcher**, as in Raycast.
- **A command still running after you go back to the search can't close the launcher or paste into the app in front.**
- **Signing in to an extension in the browser keeps working** when another of its commands refreshes or ends.
- **1Password's My Passwords and My Vaults bring the launcher back after you approve sign-in**, and the 1Password CLI gets its settings from your shell ([#91](https://github.com/thaw-app/Floe/issues/91)).
- **Changing an extension's settings keeps the rest of them.**
- **Restart, Shut Down, Log Out, Empty Trash, Toggle Appearance and Toggle Bluetooth say when they fail.**
- **Reading text or a QR code from the screen keeps going past two minutes**, and a script that runs too long says so.
- **Reminders finds your lists after you allow Floe in System Settings**, without restarting Floe.

#### Snippets

- **Snippet keywords stay put after a click or an app switch**, and Backspace corrects a keyword as you type it.
- **Expanding a snippet leaves your clipboard as it was** and stays out of clipboard history.

#### Settings and sync

- **Buttons and tabs in Settings line up**, and switching tabs no longer leaks memory.
- **The quicklink editor says why it won't save.**
- **Empty lists in Settings say they're empty.**
- **The Settings search finds more**, under the names the pages use.
- **Clearing an extension's setting on one Mac clears it on your other Macs.**
- **iCloud sync stops resending a change that keeps conflicting** and reads iCloud's copy instead.

#### Privacy

- **Clipboard history and extensions' saved data are encrypted** with a key in your keychain and stay out of Time Machine.
- **Extension passwords stay hidden from other apps while a command runs.**

#### Security

These come from a code review of Floe on 2026-11-15.

- **Each extension's saved data has a key of its own**, so one extension can't read another's or your clipboard history.
- **Clipboard images an extension read are deleted when Floe quits.**
- **Importing a settings file can't switch on features you turned off**, such as clipboard history, extensions, shell commands or the diagnostic log.
- **A password saved before Floe was renamed survives** when the keychain refuses its new copy.
- **An AI model name can't add options to the AI tool's command**, so a settings file can't send your questions to a server it names.
- **Extension text fields that look like a token, key, secret or password stay on this Mac** and leave iCloud at the next sync, once each of your Macs runs 0.4.0.

### Contributors

- @MintCollector added choosing what Return does and the order of the Actions menu, made app hotkeys run the Primary Action, brought the Actions menu into the launcher with its keys, and fixed Return on shell commands ([#40](https://github.com/thaw-app/Floe/issues/40), [#63](https://github.com/thaw-app/Floe/pull/63), [#64](https://github.com/thaw-app/Floe/pull/64), [#68](https://github.com/thaw-app/Floe/pull/68), [#81](https://github.com/thaw-app/Floe/pull/81), [#82](https://github.com/thaw-app/Floe/pull/82), [#105](https://github.com/thaw-app/Floe/pull/105)).
- @unsecretised added the window tiling commands and hiding the menu bar icon ([#67](https://github.com/thaw-app/Floe/pull/67), [#72](https://github.com/thaw-app/Floe/pull/72)).
- @KingMob asked for the Raycast quicklinks import ([#74](https://github.com/thaw-app/Floe/issues/74)).
- @nuTTeLLo asked for acting on the selected text ([#43](https://github.com/thaw-app/Floe/issues/43)).
- @christian90875-bit reported that the 1Password CLI didn't work in Floe ([#91](https://github.com/thaw-app/Floe/issues/91)).
- @raumzeit77 asked for window management ([#52](https://github.com/thaw-app/Floe/issues/52)).
- @Evolinox asked for hiding the menu bar icon ([#71](https://github.com/thaw-app/Floe/issues/71)).
- @dotvhs asked for a better dictionary ([#57](https://github.com/thaw-app/Floe/issues/57)).

## [0.4.0-rc.3] - 2026-11-16

**macOS 26 and later · Build 11**

### New

- **Import your Raycast quicklinks** from Settings › Quicklinks or the welcome window. Floe reads a Quicklinks export or a full Raycast backup, gives each link a keyword, and lists any it couldn't bring over ([#74](https://github.com/thaw-app/Floe/issues/74)).
- **Quicklinks can use `{selection}` and `{clipboard}`**, as in Raycast. The selection needs Accessibility access ([#43](https://github.com/thaw-app/Floe/issues/43)).
- **A quicklink can open in an app of its own**, such as a second browser for work links. Choose it under Open with.

### Changed

- **Extensions no longer get your whole shell environment**, only what tools need, such as `PATH` and `HOME`. If an extension relied on a token from your `.zshrc`, turn on "Pass on everything your shell exports" on its page in Settings.
- **An app's hotkey runs its Primary Action**, set in Settings › Actions ([#40](https://github.com/thaw-app/Floe/issues/40)).
- **⌘K opens the Actions menu inside the launcher**, with a search field, as it does in extensions.
- **Actions has its own page in Settings.**
- **Extensions show more of their interface:** light and dark colors, section subtitles in lists, icons on confirmations, sections in form dropdowns, and shortcuts in menu bar commands.
- **Updating from any of the last three releases downloads only what changed**, a few megabytes instead of about 80.

### Fixed

- **What's New opens at the version you have**, not the newest release.
- **Buttons and tabs in Settings line up**, and switching tabs no longer leaks memory.
- **Clipboard history and what extensions keep in their storage are encrypted**, with a key kept in your keychain, so another app can't read what you copied or a token an extension saved. What was there before is encrypted the next time Floe or the extension opens it.
- **Extension passwords can't be read by other apps while a command runs.** Floe used to hand them to the extension in a way any program running as you could see.
- **1Password's My Passwords and My Vaults bring the launcher back after you approve sign-in** instead of leaving it closed, and the 1Password CLI's settings from your shell, such as `OP_BIOMETRIC_UNLOCK_ENABLED`, now reach it ([#91](https://github.com/thaw-app/Floe/issues/91)).
- **Snippet keywords no longer expand after a click or an app switch**, so finishing a keyword in another field doesn't delete text there.
- **Expanding a snippet leaves your clipboard as it was**, and the snippet no longer shows up in clipboard history.
- **Backspace corrects a snippet keyword as you type it**, so a keyword fixed mid-word still expands.
- **Clipboard history and the commands you run stay out of Time Machine**, and only your account can read them. Extensions' data folders are private to your account too.
- **Commands that run without opening anything now finish** instead of stopping when the launcher goes back to its main search, and they say when they fail.
- **Background commands keep running after they close the launcher**, as they do in Raycast.
- **A command still running after you go back to the search can't close the launcher or paste into the app in front.** What it copies stays on the clipboard for you to paste.
- **Signing in to an extension in the browser no longer fails when another of its commands refreshes or ends.**
- **A command opened by its hotkey or a link while clipboard history or another search is open now gets your typing**, so Return runs the command's action instead of pasting the clipboard item behind it.
- **The search shows your changes as soon as you close Settings**, including an extension you installed just before.
- **Apps in a folder you deleted and recreated show up** without restarting Floe.
- **Changing an extension's settings no longer erases the rest** when Floe can't read the settings file or a save is cut short.
- **Clearing an extension's setting on one Mac clears it on your other Macs**, instead of the old value staying there.
- **iCloud sync stops resending a change that keeps conflicting** and reads iCloud's copy instead.
- **Toggle Bluetooth says when macOS didn't let it change** instead of claiming it is on or off.
- **Restart, Shut Down, Log Out, Empty Trash and Toggle Appearance show a message when they fail** instead of doing nothing.
- **Reading text or a QR code from the screen no longer stops after two minutes**, and a shell command or script that runs past its time limit says it took too long.
- **Floe no longer quits when the disk is full while diagnostic logging is on**; logging stops instead.
- **Reminders finds your lists after you allow Floe in System Settings**, without restarting Floe.

#### Security
These come from a code review of Floe on 2026-11-15.
- **Each extension's saved data is encrypted with a key of its own**, so one extension can't read what another saved or your clipboard history.
- **Clipboard images an extension read are deleted when Floe quits.**
- **Importing a settings file can't switch on clipboard history, extensions or commands you turned off, menu bar commands, receipts, search history, the diagnostic log, extension settings sync or shell commands without the prefix**, even when the file's shell settings are damaged.
- **A password saved before Floe was renamed is no longer lost when the keychain refuses its new copy.**
- **An AI model name, typed or imported, can't add options to the AI tool's command**, so a settings file can't send your questions to a server it names.
- **Extension text fields that look like a token, key, secret or password stay on this Mac** and are taken out of iCloud the next time Floe syncs. Update Floe on each of your Macs, since an older version still sends them.

### Contributors

- @KingMob asked for the Raycast quicklinks import ([#74](https://github.com/thaw-app/Floe/issues/74)).
- @nuTTeLLo asked for acting on the selected text ([#43](https://github.com/thaw-app/Floe/issues/43)).
- @christian90875-bit reported that the 1Password CLI didn't work in Floe ([#91](https://github.com/thaw-app/Floe/issues/91)).
- @MintCollector made app hotkeys run the Primary Action and brought the Actions menu into the launcher ([#81](https://github.com/thaw-app/Floe/pull/81), [#82](https://github.com/thaw-app/Floe/pull/82)).

## [0.4.0-rc.2] - 2026-11-09

**macOS 26 and later · Build 10**

### Changed

- **Extensions draw faster.** Installed extensions now run on React's production build, which builds a list of several thousand rows in about half the time.
- **Floe does less in the background.** It no longer listens to the keyboard when there are no snippets to expand, or checks the clipboard when its history is off.
- **Typing in the launcher does less work.** Each key draws the results once, where it used to draw them twice, and rows that can't match are dropped sooner.
- **Settings does less while it is open.** It looks for your commands once when it opens, the AI page asks the Keychain for your key once, and moving between pages no longer makes the launcher search again.
- **Tabs and pickers in Settings look different.** On macOS 27 they are the system's own tabs control, whose glass selection follows a press and a drag. On macOS 26 the selection is drawn as a glass lens.

## [0.4.0-rc.1] - 2026-11-08

**macOS 26 and later · Build 9**

### New

- **Run your scripts on a result.** Add a `@floe.subjects` line to a script command, such as `# @floe.subjects file, folder`, and it shows at the end of the Actions menu (⌘K) of apps, files, folders or links instead of in the search. In Settings › Commands › Actions it can be what Return does, have its own keys, or be left out of the menu. The script is told what it acts on in environment variables, such as `FLOE_PATH` and `FLOE_NAME`. [INTERFACES.md](docs/INTERFACES.md#actions-on-results) lists them all.
- **Scripts can act on text.** A script command with `# @floe.subjects text` is listed in the Actions menu (⌘K) of clipboard entries and snippets, and gets the text in `FLOE_TEXT`.

### Changed

- **Floe uses less memory until you search for an emoji.** The emoji and symbol table is built the first time you type `:` and let go when Floe frees memory after you close it.

### Fixed

- **Large numbers are grouped the way your region writes them.** With the Mac set to India, the calculator shows 10,00,002, not 1,000,002.
- **A negative answer no longer has a comma after its minus sign.** `0K to °F` was drawn as -,459.67 °F.

## [0.4.0-beta.3] - 2026-11-05

**macOS 26 and later · Build 8**

### New

- **Choose a theme for Settings.** Settings › General has Match System, Light, Dark and Black. Match System, the default, follows macOS as before. Black puts Settings on pure black, for OLED displays. The welcome window follows your choice too, showing Black as Dark.
- **Hide Floe's icon in the menu bar.** Settings › General has Show in Menu Bar. With it off, the hotkey, the Dock or opening Floe again still brings up the launcher ([#71](https://github.com/thaw-app/Floe/issues/71)). By @unsecretised in [#72](https://github.com/thaw-app/Floe/pull/72).

### Changed

- **Fast typing runs fewer searches.** Letters typed in quick succession now share one search, instead of each letter running the search for the one before it.
- **Floe uses less memory until you need your calendar.** Calendar's data is loaded the first time you search for events, not when Floe starts.

### Fixed

- **Floe frees memory after you close it, even if something was still open.** Floe frees memory five minutes after the launcher closes. If a command, form or dialog was still open then, it didn't try again until you next closed the launcher.
- **The quicklink editor says why it won't save.** Save was greyed out with no reason given. It now says what's missing or wrong, such as a keyword that's already used.
- **Empty lists say they're empty.** Settings › Quicklinks with no quicklinks, and the Menu Bar tab in Settings › Commands with no menu bar commands, now say so instead of showing nothing.
- **The Settings search finds more, under the names the pages use.** It now finds the welcome window and Separate light and dark tints. The glass and tint results are called Effect, Color and Opacity, as on the Appearance page.

### Contributors

- @Evolinox asked for hiding the menu bar icon ([#71](https://github.com/thaw-app/Floe/issues/71)).
- @unsecretised added it ([#72](https://github.com/thaw-app/Floe/pull/72)).

## [0.4.0-beta.2] - 2026-11-03

**macOS 26 and later · Build 7**

### New

- **Choose what Return does on a result.** A new Actions tab in Settings › Commands sets, for apps, files, folders and links, what Return does, which of Floe's rows the Actions menu shows, and the keys that run them. Until you choose, everything works as before ([#40](https://github.com/thaw-app/Floe/issues/40)). By @MintCollector in [#68](https://github.com/thaw-app/Floe/pull/68).
- **Tile the window in front from the search.** Tile Window Left, Right, Top and Bottom move it to that half of its screen, Maximize Window fills the screen without going full screen, and Center Window moves it to the middle of its screen at the size it has, shrunk to fit if it's larger than the screen. Floe needs Accessibility access to move another app's window. By @unsecretised in [#67](https://github.com/thaw-app/Floe/pull/67).
- **Raycast extensions can manage windows.** An extension that lays out, saves or restores your windows, such as Window Layouts, can list the windows on the screen you're using and move them. Floe needs Accessibility access for it.

### Contributors

- @raumzeit77 asked for window management ([#52](https://github.com/thaw-app/Floe/issues/52)).
- @unsecretised added the window tiling commands ([#67](https://github.com/thaw-app/Floe/pull/67)).
- @MintCollector asked for choosing what Return does, and added it ([#40](https://github.com/thaw-app/Floe/issues/40), [#68](https://github.com/thaw-app/Floe/pull/68)).

## [0.4.0-beta.1] - 2026-11-01

**macOS 26 and later · Build 6**

### New

- **A checkpoint can clear your desk.** Type `pause` and a name, press ⌘K, and choose Save and Hide Apps or Save and Quit Apps. Resuming brings those apps back along with the checkpoint's files and tabs, without opening a tab twice. Pressing Return saves files and tabs alone, as before. An app you quit decides for itself which windows it reopens.

### Changed

- **`define` lists matching words and shows the whole entry.** It lists the words that start with what you type, and Return shows the entry in Floe instead of opening the Dictionary app, which moved to ⌘K. In Settings, under Commands, you can change the word `define` to one of your own ([#57](https://github.com/thaw-app/Floe/issues/57)).
- **The Actions menu shows the keys that run its rows.** In the search, ⌘Return on an app, file or folder now shows it in Finder, and ⌘⇧C copies its path, as in Search Files ([#64](https://github.com/thaw-app/Floe/pull/64)).

### Fixed

- **Return with a key held reaches a shell command in the search.** ⌘Return runs it in your terminal, ⌥Return shows the whole output, and ⇧Return runs it in Finder's folder ([#63](https://github.com/thaw-app/Floe/pull/63)).

### Contributors

- @dotvhs asked for a better dictionary ([#57](https://github.com/thaw-app/Floe/issues/57)).
- @MintCollector added the keys in the Actions menu and fixed Return on shell commands ([#63](https://github.com/thaw-app/Floe/pull/63), [#64](https://github.com/thaw-app/Floe/pull/64)).

## [0.3.0] - 2026-10-31

**macOS 26 and later · Build 5**

> [!NOTE]
> **Contributing is easier now**
>
> [AGENTS.md](https://github.com/thaw-app/Floe/blob/development/AGENTS.md) tells AI coding agents, and the people using them, how to contribute to Floe. [CODING_STANDARDS.md](https://github.com/thaw-app/Floe/blob/development/docs/CODING_STANDARDS.md) says how code and text are written here. Read both before you open a pull request, whether you write the change yourself or with an agent.
>
> If an AI helps with your change, see the [AI-assisted contributions](https://github.com/thaw-app/.github/blob/main/.github/CONTRIBUTING.md#ai-assisted-contributions) section of our contribution guidelines first: you stay responsible for the change and must be able to explain it, and the tool's terms have to let you contribute its output.

Floe's Settings now share their controls and pages with Thaw through [ThawUI](https://github.com/thaw-app/ThawUI), so the two apps look and behave more alike.

### New
- **File search finds what's in iCloud Drive**, and shows it under that name. With Fast file search on, macOS may ask once for access to iCloud Drive ([#59](https://github.com/thaw-app/Floe/issues/59)).

### Changed
- **A slider sets the search field's corners**, from square to fully round, in place of the three shapes. The shape you had stays as it was, and an older Floe syncing from another Mac keeps working.
- **More text follows your Mac's text size**, in the calculator, files, clipboard, Ask AI, Markdown and extension views. Some corners in these views and the note editor's toolbar icons change by a point or two to match the rest of the app.
- **The toolbar names each Settings page**, in place of the large title at the top, as in Thaw. Each group of search results has a heading like the sidebar's.
- **About sits in the middle of its page**, and its menu leaves out any link a build doesn't have.
- **A keyboard shortcut macOS already uses keeps the recording going**, so you can type another one straight away.
- **The sidebar scrolls to the current page when Settings opens**, and with Differentiate Without Color on, the selected row gets a ring.
- **Numbered steps in the release notes keep their numbers.**

### Fixed
- **What's New shows the latest releases.** It was reading an older copy of the changelog that stopped at 0.1.0.
- **A link in the release notes opens only if it is https**, and a page that isn't the changelog, such as a Wi-Fi sign-in page, no longer replaces the saved notes.
- **A saved keyboard shortcut with an impossible key is dropped** when settings load, so registering it can't cause a crash.

### Contributors

- @matthrz asked to search iCloud Drive ([#59](https://github.com/thaw-app/Floe/issues/59)).

## [0.2.1] - 2026-10-29

**macOS 26 and later · Build 4**

### Changed
- **Each AI service keeps its own API key.** When you switch service, the key field is empty until you enter that service's key, and switching back brings the earlier one back. The key you already saved stays with the service you use now.
- **Updates come as a full download**, with no smaller update built from an earlier version.
- **A calculation over 1,024 characters, or a shift by anything but a plain number up to 65,536, says it took too long** instead of holding up the calculator.
- **Your file index is built once more** after this update.

### Fixed

#### Security
These come from [CodeRabbit](https://www.coderabbit.ai)'s security scan of 0.2.0 ([#53](https://github.com/thaw-app/Floe/pull/53)).
- **An extension can't take another's sign-in by using its name.** Only one extension of a name runs, and its sign-in tokens are given only to the folder that saved them.
- **Your API key goes only to the AI service it was saved for**, never to one you switch to or import.
- **An AI service can't send your question elsewhere with a redirect.**
- **Codex answers with its image reading, web search and other tools turned off**, and never asks to run a command.
- **Importing settings keeps what you allowed on this Mac**, such as the sign-ins you lend to extensions, whether iCloud sync is on and whether shell commands run.
- **Names completed or opened in Terminal stay text**, inside quotes too and with accented letters.
- **Text you type into a quicklink can't add fields to it**, such as more recipients for an email.
- **A file whose name has a line break is saved in a checkpoint as one file.**
- **Put Back and daily notes don't follow a folder that has been swapped for a link**, and Put Back never writes over a file.
- **Clipboard history leaves out what you copied while recording was off**, and restoring an entry reads only Floe's own files.
- **Undo does only what its receipt says**, so an edited receipt can't delete a reminder.
- **The file index doesn't follow links out of the folders it covers**, and saving it can't write over another file.
- **Long lines in notes, very tall or wide pictures, long searches and long calculations can't stall Floe.**
- **Log lines can't be faked** by text an AI service sends back.

## [0.2.0] - 2026-10-28

**macOS 26 and later · Build 3**

### New
- **Floe runs on Intel Macs, extensions included** ([#46](https://github.com/thaw-app/Floe/issues/46)).
- **Choose the screen the launcher opens on**, in Settings > Appearance > Layout. Until you pick one, and whenever the one you picked is not connected, it opens on the screen with the pointer ([#41](https://github.com/thaw-app/Floe/discussions/41)).

### Changed
- **Ask AI with Codex needs Codex 0.157.1 or later.** Older versions can start their MCP servers even when Floe turns them off.

### Fixed
- **Extensions that use `ws`'s server or streams load again.** A named import such as `WebSocketServer` failed in 0.1.1.
- **Shell path completion keeps going inside a folder whose name has a space or brackets**, such as `~/Photos\ \(2024\)/`.
- **Floe stays open when Settings closes as it starts.** It could quit without a word.

#### Security
- **An extension's encrypted database is refused however its schema is named.** A name with a space or an accent got past the check, and the data was written unencrypted.

### Contributors

- @BYIIHub asked for Intel support ([#46](https://github.com/thaw-app/Floe/issues/46)).
- @Dent13 asked to choose the screen the launcher opens on ([#41](https://github.com/thaw-app/Floe/discussions/41)).

## [0.1.1] - 2026-10-27

**macOS 26 and later · Build 2**

### Changed
- **An AI service on another machine needs an `https://` address.** Your API key is never sent over plain `http://`. A service on this Mac still takes `http://`.
- **Pictures in Ask AI answers show as links.** They open only when you click them, so an answer can't send your conversation to an address of its own.

### Fixed
- **Quit works from the menu bar menu and from the Dock.** Floe could stay open when a notes app didn't answer while Floe was saving a note ([#39](https://github.com/thaw-app/Floe/issues/39)).
- **The beam runs round the search field's border** instead of lighting one half and then the other.
- **The search field's glass stays clear while you type.**
- **A menu item that is turned off stays off** when its menu updates.

#### Security
These come from [CodeRabbit](https://www.coderabbit.ai)'s deep scan of 0.1.0 ([#45](https://github.com/thaw-app/Floe/pull/45)).
- **Names completed into shell commands are text.** An app, file or command whose name holds `$`, a backtick or `;` no longer runs anything when you complete it or open its manual.
- **Settings and the launcher sign the messages they send each other**, so another app on your Mac can't send one, such as Remove from iCloud.
- **An extension can't use a name that reaches outside its own folder or Floe's own secrets**, and its sign-in tokens stay on this Mac.
- **A server on this Mac never gets the key you saved for another AI service.**
- **Codex answers without its shell tools**, in an empty folder of its own.
- **An extension's certificate pinning is kept, and an encrypted database it asks for is refused** rather than written in the clear.
- **A daily note always lands inside its vault.**

### Contributors

- @matthrz reported that Quit stayed greyed out ([#39](https://github.com/thaw-app/Floe/issues/39)).

## [0.1.0] - 2026-10-22

**macOS 26 and later · Build 1**

Floe is a launcher for macOS. It runs Raycast extensions unmodified and opens things in the apps you already use. This is the first release, and it is early.

After you install:

1. Press ⌃⌥Space to open the search. Settings > General changes the hotkey.
2. Open the Extension Store from the search to install extensions.
3. Look at Settings > Privacy. Files, browser tabs, Shortcuts, Fast file search and currency rates are off until you turn them on.
4. If something looks wrong, [open an issue](https://github.com/thaw-app/Floe/issues).

### New

#### Search
- **One hotkey opens the search.** It finds applications, extension commands, script commands, quicklinks and System Settings panes, ranked by how often and how recently you use each.
- **Web apps, Finder and the apps in macOS's CoreServices folder are found too**, such as Archive Utility. Two apps with the same name each get their own row.
- **Scattered letters match**, and the letters that matched show in a stronger weight.
- **Aliases, hotkeys and favorites.** Give an application or a command an alias or a hotkey. Emoji, Clipboard History, File Search, Search Menu Bar Items, Search Menu Items, Floating Note and the system commands take an alias and a hotkey too, in Settings > Commands. Favorites stay at the top.
- **Scopes narrow a search to one place:** `files invoice`, `menu wifi`, `tabs invoice`.
- **A web address or a path typed in full leads the results.** `github.com/thaw-app` opens in the browser. `~/Downloads` is the folder itself, with the file actions. A `file://` address opens its file or folder too.
- **`keywords` or `?` lists every word the search answers to**, each with an example and what it does: `remind call mom tomorrow at 5pm`, `timer 10 minutes tea`. Type more to narrow the list. Return puts the keyword in the search for you to finish. What is switched off is left out.

#### Results and actions
- **An Actions menu (⌘K)** on applications and files: hide, quit, restart, force quit, show in Finder, open with, copy, move to Trash.
- **Hide from Search** takes an application or a command out of the search. Settings > Commands lists what is hidden and brings it back.
- **The Up arrow brings back earlier searches:** the last 50 that opened something. Settings > Privacy turns this off and forgets them.
- **Optional search sources.** Files and open browser tabs (Safari, Dia, Helium) add up to three rows to a search. Both are off until you turn them on in Privacy.
- **`Floe --pick` lends the search panel to a script.** It reads lines on standard input and prints the one you choose. A tab splits a line into a title and what is shown beside it.

#### Shell commands
- **Type `>` and a command to run it.** Return runs it in the background and shows the first line of output. Your shell aliases work. Settings > Commands changes the prefix to `$` or `!`, or turns this off.
- **Other ways to run it.** ⌘Return opens it in your terminal, ⌥Return shows everything it printed, and ⇧Return runs it in the Finder folder in front.
- **Suggestions while you type:** earlier commands from your shell history, programs, paths, application names after `open -a` and hosts after `ssh`. Tab finishes the selected one.
- **A command works without the prefix** when it starts with a program on your Mac and has a flag, a path or a pipe in it. It is offered under the other results.
- **Save a command under a name** and the search finds it afterwards. `man` and a program's name opens its manual.
- **Script commands.** Scripts written for Raycast, put in Floe's Scripts folder, are in the search and take up to three arguments.

#### Checkpoints
- **`pause` and a name saves what you were doing:** the files and folders selected in Finder, the tabs of the browser window in front, and a note after a colon. `pause website redesign: fix the nav next`.
- **Search for the name to resume it.** Text and code files open in the editor you chose in Settings, other files in their own apps, folders in Finder and the tabs in your browser. Floe shows your note.
- **Floe says what is missing** when a file has moved or gone, and lists it. What is still there opens.
- **Pausing again under the same name** replaces the checkpoint with what is open now.

#### Receipts
- **Floe keeps a receipt of what it changed:** commands it ran, files it moved to the Trash, processes it quit and extensions it removed. Type `receipts` to see them.
- **Return puts a file back** from the Trash to where it was. If something newer is there now, Floe leaves both alone and says so.
- **A command or a quit process cannot be undone**, and the receipt says that. Settings > Privacy turns receipts off and forgets them.
- **Notes and checkpoints leave receipts too.** A note written to your folder goes to the Trash from its receipt if you have not changed it, and a checkpoint's receipt deletes it. A line added to the day's note cannot be undone.

#### Reminders and events
- **`remind` and a sentence adds a reminder to Apple Reminders.** `remind call mom tomorrow at 5pm` is due tomorrow at five, and the row shows the date before you press Return. Without a date in it, the reminder has none.
- **Its receipt deletes it again.** macOS asks once whether Floe may use Reminders.
- **End the sentence with a list's name to put it there.** `remind call mom tomorrow at 5pm in Work`, or `list Work`. The row shows the list.
- **`event` and a sentence adds an event to Apple Calendar.** `event lunch with Ana Thursday noon` lasts an hour from Thursday at twelve, and a day with no time makes an all-day event. Its receipt deletes it again.

#### Timers, people and controls
- **`timer 10 minutes` starts a countdown.** `timer 25m`, `timer 1h 30m` and `timer 5 min tea` work too, and a notification with a sound says when it ends. `timers` lists the ones running, and Return stops one. Timers end when Floe quits.
- **`contact ana` finds people in your Contacts** by name, with a phone number or an email address beside each. Return opens the card, and the Actions menu calls, starts FaceTime, writes a message or an email, or copies the number or the address. macOS asks once whether Floe may read Contacts.
- **`mail` and `message` open a draft.** `mail toni@example.com the build is ready` opens a new email to Toni in your mail app, and `message +15551234567 running late` a new message in Messages. Without an address or a number first, the draft has no recipient. Nothing is sent until you send it.
- **Play/Pause, Next Track, Previous Track and Now Playing** control Spotify or Music, whichever is open. Search for `pause`, `skip`, `previous` or `what's playing`. Now Playing shows the track and its artist. macOS asks once whether Floe may control the app.
- **Toggle Focus, `focus 1 hour` and `focus off`** run a Shortcut you name in Settings > Commands. macOS gives apps no switch for Focus, so the Shortcut sets it: Floe hands it the minutes, or the word `off` or `toggle`. Until you name one, the row says so and Return opens Shortcuts.

#### Processes and ports
- **`kill` and a name lists the running processes that match**, with the memory each one holds. Return asks one to quit. Force Quit asks first.
- **`port` and a number lists what is listening there.**

#### Extensions
- **Raycast extensions run unmodified** inside the app, including the ones Raycast already installed.
- **An Extension Store page** browses, installs and updates extensions. By @OwenCope in [#6](https://github.com/thaw-app/Floe/pull/6), with its look reworked by @unsecretised in [#16](https://github.com/thaw-app/Floe/pull/16).
- **An extension's page in the store** shows its screenshots, its categories, how many commands it has and whether it needs setup before it runs. Each command is listed with how it runs and the arguments it takes. Click a screenshot to see it larger.
- **Lists, grids, details, forms, preferences and arguments work**, and so do toasts, confirmation dialogs, and background and interval commands. Grids draw as tiles, and the arrow keys move through them. Passwords go in the Keychain.
- **You add menu bar commands by hand**, from the search or from Settings. None starts on its own at launch. A fresh install offers to add ready menu bar commands that are not already enabled. Commands needing preferences show setup guidance instead.
- **When a command throws, crashes or hangs**, Floe shows the log and lets you run it again.
- **An extension that holds more than 1 GB of memory is stopped.** Floe says so, and how much it held.
- **A command can start another**, with `launchCommand` or with a `raycast://extensions/…` link the extension opens. A link passes its arguments along.
- **Extension actions include Open With, Quick Look, Create Snippet, Create Quicklink and Pick Date.**
- **Extensions read the browser tab in front** in Safari, Dia, Helium, Chrome, Brave, Edge and Vivaldi, with no browser extension to install.
- **An extension with a Swift helper takes a few minutes the first time**, while Floe builds the helper. Extensions with Rust helpers do not run on macOS, as in Raycast.
- **Extensions that read your clipboard history read Floe's.**
- **[Raycast API compatibility](docs/COMPAT.md) lists what works as in Raycast**, what works with a difference and what does not yet. In a test of 1,850 store extensions, 6,035 of their 6,052 commands built.
- **An extension you are writing runs again when you save it.** While one of its commands is open, a save under `src` or `assets`, or of `package.json`, runs the command again with the same arguments. A change that fails to build or load leaves the last working view up, with a toast that says why.

#### Extension settings and sign-in
- **Turn off an extension, or one of its commands**, on its page in Settings. Floe leaves what is off out of the search, and a hotkey, the menu bar or Shortcuts will not run it.
- **Each extension's page has one line per command**, with its alias, hotkey and switch. You can give the extension an icon of your own, or remove an extension, whether Floe or Raycast installed it.
- **Each extension's page shows what it has reached:** the hosts it contacted, the folders it read and changed, and the programs it started, as far as Floe's runtime sees them. It records what the extension did and stops none of it. Settings > Privacy switches the record off and forgets it.
- **GitHub and GitLab extensions sign in with the GitHub CLI and the GitLab CLI.** If `gh` or `glab` is signed in on your Mac, Floe asks once per extension whether it may use that sign-in. For GitHub it lists what the sign-in may do. The extension's page in Settings takes it back.
- **Other extensions sign in in the browser.** If the browser's answer cannot reach Floe, Floe asks for the extension's token instead and runs the command again. Known issues says whose sign-in service this uses for now.

#### Built in
- **Snippets with text expansion, and quicklinks** with fallback searches. By @OwenCope in [#6](https://github.com/thaw-app/Floe/pull/6).
- **Settings > Fallbacks chooses what is offered under every search, and in what order.** Running the text as a shell command, Search Files, Ask AI, any quicklink that searches, and any extension command that takes text can be added, moved and removed. A command gets what you typed in its first argument and as `fallbackText`. Return opens the first fallback when nothing else matches.
- **A calculator with unit conversion.** It converts money with the European Central Bank's daily rates once you turn that on in Settings > Privacy, and shows the day the rates are from. Powers are drawn as real superscripts, and `pi` is π. By @lylythechosenone in [#7](https://github.com/thaw-app/Floe/pull/7).
- **The calculator reads sums the way people type them.** `200 + 10%` is 220, `100 f to c` converts a temperature, `5 ft 10 in to cm` is 177.8 cm and `today + 3 days` is a date. `today` on its own shows the date.
- **`define tide` shows what the dictionary says about a word.** The answer comes from the dictionaries on your Mac, the ones switched on in the Dictionary app, so nothing is sent anywhere. Return opens the word in Dictionary, and the Actions menu copies the definition.
- **`windows` lists your open windows**, and text after it narrows them by title or app. Return switches to one, out of the Dock if it is minimized. The Actions menu minimizes or closes it. It shows titles, not thumbnails, and needs Accessibility.
- **Tab on an application lists the recently used files that open in it**, and so does `recent preview`. Spotlight says which files you used in the last 30 days, and macOS says which app opens each. It is not the app's own Open Recent list, which Floe may not read.
- **`bookmarks invoice` finds a bookmark** of Chrome, Brave, Edge, Arc, Vivaldi, Dia or Helium. Floe reads the browser's own file when you type the word, and nothing leaves your Mac. Safari is not covered.
- **`time in tokyo` shows the time there**, and how far it is from yours. `time 5pm in berlin` takes a time of day here to there.
- **`uuid`, `password 24` and `lorem 3` make something to paste.** A password is copied so that clipboard managers leave it out.
- **`translate hola mundo` translates a text.** It goes to your first language the text is not already in, or to the one you name: `translate to german good morning`. The word alone translates the clipboard. The translation is Apple's, made on this Mac, and the row says so and that it can be rough. A pair of languages macOS has not downloaded says so, and Return opens the settings that download it.
- **Pick Color from Screen** shows the system's eyedropper and copies the color under it as hex, such as `#A1B2C3`.
- **Copy Text from Screen** reads the text in the part of the screen you drag over and copies it. A QR code or a barcode there is read, and what it says is copied. The reading is done on this Mac, and macOS asks for Screen Recording the first time.
- **`qr https://example.com` makes a QR code.** Return copies the picture, and the actions show it in Quick Look or save it to Downloads.
- **`maps coffee in lisbon` finds a place.** The places come from Apple Maps, so the text after `maps` is sent to Apple; Floe asks for no location and sends nothing for any other search. Return shows the place in Maps, and the actions open the way there or copy the address. Settings > Privacy lists it under Network Access.
- **`output airpods` and `input macbook` choose where sound goes.** `output` or `input` alone lists every device, the one in use first, and Return makes the selected one the default. AirPods show the battery of each bud and of the case. The devices are read with Audio Priority Bar's sources, by Camille Guillory and originally by tobi.
- **`battery`, `disk`, `memory` and `ip` show a fact about this Mac.** The battery's charge, time left, cycles and health, with the battery of each connected mouse, keyboard or headphones that reports one, the room on the startup disk, the memory in use and the local address. They sit under the other results, so `disk` and Return still open Disk Utility. The battery, memory and address are read with Barometer's system sources, by mackid1993.
- **`brew ripgrep` finds a Homebrew package.** Return installs it in your terminal, or upgrades one you have, and the actions uninstall it. `brew` alone lists what is installed. The names come from the lists Homebrew keeps on disk, so `brew` is not started until you choose.
- **`base64 hello` changes a text**, and so do `unbase64`, `urlencode`, `urldecode`, `uppercase`, `lowercase`, `titlecase` and `sha256`. With nothing after the word, it works on the clipboard.
- **Command-Y shows a file in Quick Look** from the search, and a file's Actions menu has Quick Look.
- **Emoji and symbols.** Hands and people use the skin tone you choose in Settings > Commands. By @OwenCope in [#6](https://github.com/thaw-app/Floe/pull/6).
- **File search, calendar events and menu bar item search.** File search asks Spotlight. Menu bar search lists the menu bar's items and opens their menus from the keyboard. By @OwenCope in [#6](https://github.com/thaw-app/Floe/pull/6).
- **Fast file search** keeps the names of the files in your home folder on this Mac and answers as you type, with files you opened lately first. Switch it on in Settings > Privacy, and macOS asks whether Floe may read your Desktop, Documents and Downloads folders. Switching it off deletes the names it kept.
- **Search Menu Items lists the commands in the menus of the app in front**, submenus included, with the menus each one is in and its shortcut. Type part of a name to narrow them, and Return runs the command in that app. Commands that are greyed out are left out. `menus export` does the same from the search. It needs Accessibility. The menus are read with CMD-Z's menu scanner, by Toni Förster.
- **System commands:** sleep, lock, empty Trash, volume up and down, eject all disks, and toggles for Wi-Fi, Bluetooth, mute and keeping the Mac awake. System Settings panes open from the search too. By @OwenCope in [#6](https://github.com/thaw-app/Floe/pull/6). Quit Floe is one of them. By @unsecretised in [#19](https://github.com/thaw-app/Floe/pull/19).

#### Your own apps
- **Preferred apps:** a terminal, an editor, a browser and a notes app. Files, folders and the Finder selection open in them, and web links open in the browser you choose. The editor can be one that runs in your terminal: Helix, Neovim, Vim, Emacs and others on your Mac are offered by name. Open With sends one link to another browser.
- **Clipboard history.** Floe keeps the text, links, images and files you copy, up to 300 of them, and text keeps its formatting. Return pastes one, and pinned copies survive Clear. A copy a password manager marks private is left out. Choose Off for Clipboard in Settings > Applications to stop saving copies.
- **Browse Notes lists your notes in the panel**, beside the one you pick: Floe's folder in Apple Notes, or a folder of Markdown notes such as an Obsidian or Octarine vault. It takes a hotkey in Settings > Commands.
- **A note reads as a document**, with the Markdown marks hidden and tasks you tick with a click. A formatting bar shows while you write. Command-B, Command-I, Command-E and Command-K format the selection, and Option-Command-1 to 6 turn a line into a heading or a list.
- **Return starts writing and Escape ends it.** Command-N makes a note named by what you typed, and Command-O opens the note in its app.
- **Floe keeps no copy of your notes.** It reads and writes them where they are and picks up what another app writes. A note changed elsewhere while you wrote is not overwritten: yours is saved beside it.
- **Floating Note keeps one note above other apps**, on every Space and beside full-screen apps, and stays when the launcher closes. It takes an alias and a hotkey in Settings > Commands.
- **It writes where your notes are:** the files of a notes folder, or a folder named Floe in Apple Notes, as plain text. Command-[ and Command-] step through your notes, and Command-N makes one.
- **It saves after a pause in typing**, and when you switch notes or close it. If a save fails, your text stays in the window and Floe says why. With Antinote or another app, it holds one scratch note until Send hands it over.
- **A preferred clipboard app.** Choose a clipboard manager and Clipboard History opens it. Floe then saves no copies.
- **SSH hosts.** The hosts in `~/.ssh/config` are in the search, and `ssh` and a space lists them. Return connects in your terminal. Floe reads the names and keeps nothing.
- **Apple Shortcuts**, once turned on in Settings > Privacy. Return runs one in the background. If it fails, Floe shows the reason Shortcuts gave.

#### Notes
- **`note` and some text** goes to Apple Notes, Antinote, any app with a URL scheme, or a folder of Markdown files, which is what Obsidian and Octarine read. With a folder, `append` adds a line to the day's note.
- **In an Obsidian vault, the day's note is the one Obsidian opens.** Floe follows the folder and the date format set under Daily notes, such as `YYYY/MM/DD` or `dddd, MMMM Do YYYY`, with English month and day names. A format it cannot read falls back to `YYYY-MM-DD`.
- **`todo` and `log` write to the day's note.** `todo renew passport` adds a checkbox, `- [ ] renew passport`, and `log shipped the build` adds the line with the time in front, `- 14:05 shipped the build`. `append` alone opens the day's note.

#### AI
- **Ask AI.** Type `ask` and a question, or pick the Ask AI row under any search. The answer shows in the launcher, with who answered and whether it stayed on your Mac.
- **Follow-up questions** keep the earlier ones as context. The conversation ends when the view closes, and no history is kept.
- **Three kinds of source:** a command line tool you are already signed in to (`claude`, `codex`, `opencode` or `pi`), Apple Intelligence, or an OpenAI-compatible API (OpenAI, OpenRouter, Z.ai, Ollama, LM Studio).
- **A switch keeps all AI on your Mac.** One extension can have a source of its own. No source falls back to another.

#### With Thaw
- **Thaw 3's actions are in the search** when Thaw is installed: the hidden sections, swap, Zen Mode, the Thaw Bar, the layout and the application menus.
- **The launcher can follow Thaw's menu bar appearance:** its tint, glass, border and shadow.

#### Appearance and settings
- **Glass styles, a tint, a border and a shadow** for the launcher, with a preview that changes as you choose.
- **A compact layout** shows only the search bar until you type.
- **The search field is rounded, a capsule or square.** It can also float as its own piece of glass, with the results in a second piece below it.
- **A beam of light runs around the search field**, with a soft glow just inside it. Settings > Appearance picks Colorful, Mono, Ocean or Sunset, or turns it off, and sets its frame rate, from 15 to 120.
- **A Privacy page** lists the permissions and their reasons, the search sources, and everything Floe contacts over the network.
- **A welcome at first launch** gives a short tour, then shows each permission on a card: what it switches on and whether you have granted it.
- **A permission asks only when you press its button**, and all of them can wait: Accessibility, Screen Recording, your Desktop, Documents and Downloads folders, notifications, Calendar, Reminders and Contacts. If a later version needs one you have not answered, that step comes back.
- **The Settings sidebar groups the pages.** General, Appearance and Privacy come first. Search holds Commands, Applications, Quicklinks and Snippets, and Connections holds AI, Sync and the Extension Store. Each extension has a page of its own, and About comes last.
- **Search the settings** from the top of the Settings window's sidebar.
- **Export your settings to one file** and import them on another Mac.
- **Launch at login, and updates.** Floe asks once whether it may check for updates, and whether to install them by itself. Settings chooses between the Stable and the Beta channel.
- **What's New and detailed logging.** What's New, in About, shows these notes in the app. Detailed logging, in Settings > Privacy, is off by default and writes to `~/Library/Logs/Floe`. It never logs what you type or ask.

#### Shortcuts and Siri
- **Three actions in Apple's Shortcuts app:** Open Floe, Run Command and Search Menu Bar Items. Siri runs them too.

#### Sync
- **Settings sync with iCloud**, off until you switch it on in Settings > Sync. Aliases, hotkeys, favorites, hidden results, appearance, snippets, quicklinks and extension settings are the same on your Macs, and the newest change wins.
- **Passwords through iCloud Keychain**, a second switch that is off until you choose it. Extension passwords and API keys become iCloud Keychain items; off copies them back to this Mac and leaves them in iCloud Keychain.
- **Some things stay on each Mac:** folders, permissions, AI settings, an extension's files, folders and chosen apps, sign-ins and receipts. Remove Settings from iCloud deletes iCloud's copy and switches sync off on every Mac.

### Known issues
- **Extension sign-in uses Raycast's sign-in service for now.** The browser returns through raycast.com, and some extensions get their token from Raycast's servers. Floe says so before the first sign-in. It may stop working before Floe's own service replaces it. GitHub and GitLab extensions sign in with their command line tools instead.
- **AI tools and window management for extensions are not built yet.** A `raycast://extensions/…` link opened from a browser or another app goes to Raycast. [Limitations](docs/LIMITATIONS.md) lists the rest.
- **The record of what an extension reaches misses some file access.** It sees hosts and programs more reliably than files.
- **Timers end when Floe quits.** They are held in memory.
- **Fast file search leaves out iCloud Drive**, which macOS keeps inside Library.
- **Floe is in English only.** Its text can be translated on [Crowdin](https://crowdin.com/project/floe).

### Contributors

- @OwenCope wrote the Extension Store page, snippets, quicklinks, emoji, file search, calendar events, menu bar item search and the system commands ([#6](https://github.com/thaw-app/Floe/pull/6)).
- @lylythechosenone wrote the calculator ([#7](https://github.com/thaw-app/Floe/pull/7)) and its superscripts, tested Floe and suggested features.
- HiroMike on Discord tested Floe and sent feedback.
- dor4a on Discord tested Floe and asked whether commands could have a key of their own, such as ⌘E for emoji or ⇧⌘V for the clipboard. Emoji, Clipboard History, File Search and the system commands take a hotkey.
- @unsecretised reported the first bugs, in the Settings window ([#3](https://github.com/thaw-app/Floe/issues/3)), reworked the Extension Store page ([#16](https://github.com/thaw-app/Floe/pull/16)) and added Quit Floe to the search ([#19](https://github.com/thaw-app/Floe/pull/19)).

### Acknowledgements

- [fend](https://github.com/printfn/fend) by printfn is the calculator's engine. Exchange rates are the European Central Bank's euro foreign exchange reference rates.
- Code from [Droppy Code](https://getdroppycode.app) by Jordy Spruit is used with his permission.
- Extensions are written for the [Raycast extensions](https://github.com/raycast/extensions) API. Raycast is a trademark of Raycast Technologies Inc.; Floe is not affiliated with Raycast.
- [Credits](https://github.com/thaw-app/Floe/blob/main/CREDITS.md) lists every package Floe ships with.
