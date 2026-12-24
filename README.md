# Trackpad2

**Hold Right ⌘ and your Mac's trackpad becomes a control pad. Let go and it's a normal trackpad again.**

![Trackpad2 in a browser: a Cover Flow of open tabs between brightness and volume wheels](docs/media/browser.png)

[Website](https://ankitsny.github.io/trackpad2/) · [Download](https://github.com/ankitsny/trackpad2/releases/latest) · macOS 14 or later

## What it does

While you hold **Right ⌘** (or the key you choose in Settings), the cursor stays still and the trackpad is split into zones:

| Zone | What it does |
|---|---|
| **Left edge** | Brightness wheel. Slide up or down; you feel a click every 5%, and a flick keeps it rolling. External monitors that support DDC follow along. |
| **Right edge** | Volume wheel, same as brightness. |
| **Top row** | Buttons that change with the app in front. Tap one, or slide onto one and click. |
| **Middle** | In a browser: your open tabs, Cover Flow style. Swipe or flick through them, then tap or click one to switch to it. In Music and Spotify: the current song; swipe sideways to scrub, tap to play or pause. Elsewhere it's a drawing area where a still tap is a normal click; recognizing shapes is not built yet. |

Two-finger scrolling, pinching and swiping between desktops keep working while you hold the key. If you press another key with the trigger, such as Right ⌘+C, the pad gets out of the way and the shortcut works normally.

### Each app gets its own buttons

| App in front | Buttons | Middle |
|---|---|---|
| Safari, Chrome, Edge, Brave | Back, Forward, Reload, New Tab, Close, Reopen | Tab carousel |
| Music | Previous, Play/Pause, Next, Favorite, Shuffle | Now playing |
| Spotify | Previous, Play/Pause, Next, Like, Shuffle, Repeat | Now playing |
| Zoom | Mute, Video, Share, Chat, Leave | Drawing area |
| Teams | Mute, Video, Raise Hand, Leave | Drawing area |
| Slack | Back, Forward, Jump, Unreads, Threads, Mentions | Drawing area |
| VS Code | Commands, Open File, Terminal, Sidebar, Back, Forward | Drawing area |
| Xcode | Run, Stop, Build, Test, Clean, Open Quickly | Drawing area |
| Terminal | New Tab, Previous, Next, Clear, Interrupt, Close | Drawing area |
| Finder | Back, Forward, Up, New Folder, Quick Look, Info | Drawing area |
| Preview | Previous, Next, Zoom In, Zoom Out, Actual Size, Rotate | Drawing area |
| Any other app | Previous, Play/Pause, Next, Mission Control, Show Desktop | Drawing area |

![Music pad while scrubbing through a song](docs/media/scrub.png)

### Settings

Open **Settings…** from the menu bar icon.

- **Trigger key:** ⌘, ⌥, ⌃ or ⇧ on the left, right or either side, or fn, or several held together.
- **Haptics:** Off, Light, Medium or Strong.
- **Website haptics:** lets the demo on the Trackpad2 website click your trackpad (on by default). See Privacy.
- **Hints:** labels on the pad the first few times you open it.
- **Launch at login** and **automatic updates**.
- **Layouts:** change any app's buttons, add a layout for any app, and reset to the built-in ones. Buttons can send a keyboard shortcut, play/pause and track keys, type text, open an app, file, folder or link, run a shortcut from the Shortcuts app, or run AppleScript. Export layouts to a `.json` file and import them on another Mac. Before importing a file with AppleScript, app or Shortcuts buttons, Trackpad2 asks you to confirm.

![Trackpad2 settings](docs/media/settings.png)

## Install

**One line** (installs or updates in `/Applications`):

```sh
curl -fsSL https://raw.githubusercontent.com/ankitsny/trackpad2/main/scripts/install.sh | sh
```

**Or by hand:** download `Trackpad2.dmg` from the [latest release](https://github.com/ankitsny/trackpad2/releases/latest) and drag Trackpad2 into Applications.

### The first time you open it

Trackpad2 is signed with its own certificate rather than an Apple Developer ID, so macOS doesn't recognize the developer. The first time only:

1. Right-click **Trackpad2** in Applications and choose **Open**, then click **Open** again.
   On macOS 15 and later, if there's no Open button: open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to Trackpad2.
   The one-line installer skips this step, because files downloaded with `curl` aren't quarantined.
2. **Give Trackpad2 control of your Mac.** On macOS 27 this is the tricky step, so read [Control permission on macOS 27](#control-permission-on-macos-27) first. The **Welcome** window lists each permission with a live checkmark and a button that opens the right settings page. The one permission Trackpad2 needs lets it see the trigger key and the pointer in every app, and press buttons for you. Where it lives depends on your macOS version; see [Permissions](#permissions) below.
3. Optional, for tabs and now playing:
   - Automation lets Trackpad2 read and switch tabs and show the current song. You can't switch it on in System Settings, because macOS only lists an app there after it has asked. Click **Allow…** next to each app in the Welcome window, or open the pad in that app, then click **OK** when macOS asks "Trackpad2 wants to control …". If you click Don't Allow, the app then appears under **Privacy & Security › Automation**, where you can turn it back on.
   - Turn on **Screen Recording** for Trackpad2 to see page previews on the tab cards. Without it, each card shows the site's icon. Previews stay in memory and are never saved.

A pointing-hand icon appears in the menu bar, with Settings, Launch at Login, Check for Updates and Quit. You can reopen the Welcome window from there.

### Permissions

> [!IMPORTANT]
> **On macOS 27, Trackpad2 doesn't appear in the permission list by itself.** Open **System Settings › Privacy & Security › System & App Protection Override**, click **+** and add Trackpad2. Then choose **Override System Protections** and click **OK** on every row. The full walkthrough with screenshots is [below](#control-permission-on-macos-27).

Trackpad2 asks for up to three kinds of permission. Only the first is required.

| Permission | Needed? | What Trackpad2 uses it for | Without it |
|---|---|---|---|
| **Control** (named per macOS version below) | Yes | Notices the trigger key, keeps the pointer still while the pad is open, presses the pad's buttons | The pad never opens |
| **Screen Recording** | Optional | Takes a small preview of each browser tab for the tab cards. Previews stay in memory and are never saved. | Cards show the site's icon instead |
| **Automation**, one per app | Optional | Reads and switches browser tabs (Safari, Chrome, Edge, Brave), shows and seeks the current song (Music, Spotify) | No tab carousel or now playing for that app; its buttons still work |

How each one is granted, by macOS version. (There is no macOS 16 to 25: Apple went from macOS 15 straight to 26.)

| macOS | Control | Screen Recording | Automation |
|---|---|---|---|
| **27.3 and later** | Privacy & Security › **System & App Protection Override**, for all apps (steps below). Needs Trackpad2 0.1.3 or later. | macOS asks "Trackpad2 is requesting to bypass the system private window picker…". Click **Allow**. | macOS asks "Trackpad2 wants to control …" the first time, per app. Click **OK**. |
| **27.0 to 27.2** | Privacy & Security › **Device Control and Data Access**. Turn on Trackpad2. | Same as 27.3 | Same as 27.3 |
| **26** (Tahoe) | Privacy & Security › **Accessibility**. Click **Open System Settings** when asked, turn on Trackpad2. | Same prompt, or turn on Trackpad2 under **Screen & System Audio Recording** | Same as 27.3 |
| **15** (Sequoia) | Same as 26 | Same as 26. macOS may ask you to confirm again from time to time, which is Apple's rule for every app that records the screen. | Same as 27.3 |
| **14** (Sonoma) | Same as 26 | Turn on Trackpad2 under **Screen Recording**. Asked once. | Same as 27.3 |

Every permission shows up in the Welcome window with a live checkmark and a button that opens the right page. You can reopen it from the menu bar icon at any time.

### Control permission on macOS 27

macOS 27.3 asks for this permission in five steps, and most of them are easy to get wrong. Trackpad2 needs control of **all apps**, because Right ⌘ has to work whichever app is in front.

**1. Open the right page and click +.** Go to **System Settings › Privacy & Security › System & App Protection Override**. Trackpad2 usually isn't listed yet, even after it has asked, so click **+** at the bottom of the list. Pick Trackpad2 under **Recently Requested**, or choose **Choose App…** and select `/Applications/Trackpad2.app`.

<img src="docs/media/permissions/27-1-override-list.png" width="520" alt="System & App Protection Override with Trackpad2 in the list and the + button highlighted">

**2. Choose Override System Protections, not Choose Apps.** macOS highlights **Choose Apps** in blue, but that limits Trackpad2 to the apps you pick. The pad then won't open in any other app.

<img src="docs/media/permissions/27-2-override-or-choose.png" width="520" alt="Choose Apps for Trackpad2 to Control dialog, with Override System Protections highlighted">

**3. Click OK on every row.** The next window lists four things an app with this access could do. Click **OK** on each until every row shows **Undo**. Until then the **Allow System & App Protection Override** button stays grey and only **Cancel** works, so the dialog can look stuck.

<img src="docs/media/permissions/27-3-review.png" width="520" alt="Review dialog listing four abilities, with the OK buttons and the Allow button highlighted">

**4. Click Allow System & App Protection Override** and enter your password or use Touch ID.

**5. Check the list.** Trackpad2's row should read **Control your entire Mac and all apps**, as in the first screenshot. Within two seconds the menu bar icon's menu says "Hold Right ⌘ to use the pad". No relaunch is needed.

> [!NOTE]
> Apple shows these warnings for every app that asks for this access, and apps can't change or skip them. Trackpad2 doesn't read your photos, browsing history or what you type. It uses the access only to notice the trigger key, keep the pointer still while the pad is open, and press the buttons on the pad.

**Common problems on macOS 27**

| What you see | What to do |
|---|---|
| The **Accessibility** page is empty ("Accessibility apps you install will appear here") | That page is only for screen readers and similar tools. Trackpad2 never appears there. Use **System & App Protection Override**. |
| Trackpad2 isn't in the System & App Protection Override list | Click **+** and add it (step 1). |
| The dialog has only **Cancel** | Click **OK** on every row first (step 3). |
| Trackpad2 is listed but Right ⌘ does nothing | It was probably allowed for only some apps. Click **ⓘ** next to Trackpad2 and switch on **Control Your Entire Mac and All Apps**. |
| Still nothing after reinstalling or building it yourself | Select Trackpad2, click **−** to remove it, then add it again with **+**. |

<img src="docs/media/permissions/27-accessibility-not-here.png" width="520" alt="The Accessibility page on macOS 27, empty, which is not where Trackpad2 is allowed">

*Not here: on macOS 27 the Accessibility page stays empty for Trackpad2.*

**On macOS 27.0 to 27.2** there's no per-app choice yet. Turn on Trackpad2 under **Privacy & Security › Device Control and Data Access**, adding it with **+** if it isn't listed.

**On macOS 14 to 26**, macOS shows "Trackpad2 would like to control this computer". Click **Open System Settings**, turn on Trackpad2 under **Privacy & Security › Accessibility**, and enter your password. If Trackpad2 isn't listed, add it with **+**.

### Updates keep your permissions

Every release is signed with the same certificate, so macOS treats each new version as the same app. The control permission, Screen Recording and Automation stay granted when you update.

Trackpad2 checks GitHub once a day and offers new versions in the menu and in Settings. It installs an update only if the download is signed with the same certificate as the running app, then relaunches. You can also run the one-line installer again, or turn off update checks in Settings.

**Coming from 0.1.2 or earlier?** Version 0.1.3 changed the app's ID from `app.tracky.Tracky` to `app.trackpad2.Trackpad2`. Older copies can't update themselves to it. Run the one-line installer once, then allow the permissions again. macOS sees the new ID as a new app. Your settings and layouts carry over.

## Privacy

Trackpad2 has no account and no analytics. It only goes online to check GitHub for updates and to fetch site icons (`https://<site>/favicon.ico`, public sites only) for tab cards. Touches, page previews and icons stay in memory and are never written to disk. For the website demo, Trackpad2 listens on `127.0.0.1:47821`, reachable only from this Mac. It answers only pages from `https://ankitsny.github.io`. Those pages can play a haptic, and while the demo page has focus they can pause the trigger key so it works the demo. Nothing else. Turn it off in Settings → General → Feel. Settings are stored in `~/Library/Preferences/app.trackpad2.Trackpad2.plist` and layouts in `~/Library/Application Support/Trackpad2/layouts.json`.

## Build from source

Needs Xcode 16 or later.

```sh
swift test                 # unit tests
swift run Trackpad2           # run without packaging
./scripts/build-app.sh     # dist/Trackpad2.app, Trackpad2.zip, Trackpad2.dmg (ad-hoc signed)
./scripts/docs-media.sh    # regenerate the screenshots and videos in docs/media (needs ffmpeg)
swift scripts/make-icon.swift .   # redraw Resources/Trackpad2.icns
```

A locally built app is ad-hoc signed, so macOS asks for permissions again after every rebuild. Set `SIGN_IDENTITY`, or `SIGN_P12` with `SIGN_P12_PASSWORD`, to sign with a stable certificate.

### How it works

- **Touches:** read from Apple's private `MultitouchSupport.framework`, which reports where each finger is. It's the only way to get finger positions while another app is in front. The bridge is the small C target in `Sources/MTShim`.
- **Freezing the cursor:** a `CGEventTap` catches the trigger key and blocks one-finger pointer movement and clicks while the pad is open.
- **Haptics:** the Force Touch trackpad's Taptic Engine is driven through the same framework, with `NSHapticFeedbackManager` as a fallback.
- **Tabs and now playing:** read and controlled with AppleScript. Page previews come from ScreenCaptureKit.
- **External brightness:** DDC/CI over IOKit's `IOAVService`, on Apple silicon. Monitors that don't support DDC, and most docks and DisplayLink adapters, are skipped.
- **Updates:** the GitHub Releases API; downloads are checked against the app's own code-signing requirement before they replace it.

Private frameworks can change in any macOS update. That's also why Trackpad2 can't be on the Mac App Store.

## Releasing

Push a tag (`git tag v0.2.0 && git push --tags`), or run the **Release** workflow by hand. GitHub Actions then:

1. Runs the tests.
2. Builds a universal app and signs it with the certificate stored in the `SIGNING_CERT_P12_BASE64` and `SIGNING_CERT_PASSWORD` secrets.
3. Publishes `Trackpad2.zip` and `Trackpad2.dmg` as a GitHub release.

Keep that certificate. Signing a release with a different one makes macOS treat it as a new app, and every user has to grant permissions again.
