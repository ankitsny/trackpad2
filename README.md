# Tracky

**Hold Right ⌘ and your Mac's trackpad becomes a control pad. Let go and it's a normal trackpad again.**

![Tracky in a browser: a Cover Flow of open tabs between brightness and volume wheels](docs/media/browser.png)

[Website](https://ankitsny.github.io/tracky/) · [Download](https://github.com/ankitsny/tracky/releases/latest) · macOS 14 or later

## What it does

While you hold **Right ⌘**, the cursor stays still and the trackpad is split into zones:

| Zone | What it does |
|---|---|
| **Left edge** | Brightness wheel. Slide up or down; you feel a click every 5%. |
| **Right edge** | Volume wheel, same as brightness. |
| **Top row** | Buttons that change with the app in front. |
| **Middle** | In a browser: your open tabs, Cover Flow style. Swipe through them, then tap or click one to switch to it. Elsewhere it's a drawing area; recognizing shapes is not built yet. |

Two-finger scrolling, pinching and swiping between desktops keep working while you hold the key. If you press another key with Right ⌘, such as Right ⌘+C, the pad gets out of the way and the shortcut works normally.

### Each app gets its own buttons

| App in front | Buttons |
|---|---|
| Safari, Chrome, Edge | Back, Forward, Reload, New Tab, Close, Reopen, plus the tab carousel |
| Music | Previous, Play/Pause, Next, Favorite, Shuffle |
| Spotify | Previous, Play/Pause, Next, Like, Shuffle, Repeat |
| Any other app | Previous, Play/Pause, Next, Mission Control, Show Desktop |

## Install

**One line** (installs or updates in `/Applications`):

```sh
curl -fsSL https://raw.githubusercontent.com/ankitsny/tracky/main/scripts/install.sh | sh
```

**Or by hand:** download `Tracky.dmg` from the [latest release](https://github.com/ankitsny/tracky/releases/latest) and drag Tracky into Applications.

### The first time you open it

Tracky is signed with its own certificate rather than an Apple Developer ID, so macOS doesn't recognize the developer. The first time only:

1. Right-click **Tracky** in Applications and choose **Open**, then click **Open** again.
   On macOS 15 and later, if there's no Open button: open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to Tracky.
   The one-line installer skips this step, because files downloaded with `curl` aren't quarantined.
2. Give Tracky permission to watch the trackpad and keyboard. In **System Settings › Privacy & Security**, turn on Tracky under:
   - **System & App Protection Override** on macOS 27.3 and later
   - **Device Control and Data Access** on macOS 27.0 to 27.2
   - **Accessibility** on macOS 14 to 26
3. Optional, for the tab carousel:
   - Click **OK** when macOS asks whether Tracky may control Safari, Chrome or Edge. That lets Tracky read and switch tabs.
   - Turn on **Screen Recording** for Tracky to see page previews on the tab cards. Without it, each card shows a coloured letter. Previews stay in memory and are never saved.

A pointing-hand icon appears in the menu bar. Quit Tracky from there.

### Updates keep your permissions

Every release is signed with the same certificate, so macOS treats each new version as the same app. Accessibility, Screen Recording and Automation stay granted when you update. To update, run the one-line installer again.

## Privacy

Tracky has no account and no analytics, and it never sends anything over the network. Touches and page previews stay in memory and are never written to disk.

## Build from source

Needs Xcode 16 or later.

```sh
swift test                 # unit tests
swift run Tracky           # run without packaging
./scripts/build-app.sh     # dist/Tracky.app, Tracky.zip, Tracky.dmg (ad-hoc signed)
./scripts/docs-media.sh    # regenerate the screenshots and videos in docs/media (needs ffmpeg)
```

A locally built app is ad-hoc signed, so macOS asks for permissions again after every rebuild. Set `SIGN_IDENTITY`, or `SIGN_P12` with `SIGN_P12_PASSWORD`, to sign with a stable certificate.

### How it works

- **Touches:** read from Apple's private `MultitouchSupport.framework`, which reports where each finger is. It's the only way to get finger positions while another app is in front. The bridge is the small C target in `Sources/MTShim`.
- **Freezing the cursor:** a `CGEventTap` catches the trigger key and blocks one-finger pointer movement and clicks while the pad is open.
- **Haptics:** the Force Touch trackpad's Taptic Engine is driven through the same framework, with `NSHapticFeedbackManager` as a fallback.
- **Tabs:** read and switched with AppleScript. Page previews come from ScreenCaptureKit.

Private frameworks can change in any macOS update. That's also why Tracky can't be on the Mac App Store.

## Releasing

Push a tag (`git tag v0.2.0 && git push --tags`), or run the **Release** workflow by hand. GitHub Actions then:

1. Runs the tests.
2. Builds a universal app and signs it with the certificate stored in the `SIGNING_CERT_P12_BASE64` and `SIGNING_CERT_PASSWORD` secrets.
3. Publishes `Tracky.zip` and `Tracky.dmg` as a GitHub release.

Keep that certificate. Signing a release with a different one makes macOS treat it as a new app, and every user has to grant permissions again.
