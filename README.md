# iMax IA

Native macOS app (SwiftUI + WKWebView) with ChatGPT, Claude, Gemini and Grok in a
single window, an English interface, light/dark mode and logins that stay saved.

Machyavelly Inc. 2026 — Version 2.1.9

## Download

Get the latest version from the [Releases page](https://github.com/machyavelly/imax-IAs/releases/latest):
download `iMax-IA.zip`, unzip it and move `iMax IA.app` to Applications. It runs on Apple Silicon
and Intel Macs with macOS 13 or newer. The app isn't notarized, so the first time you open it,
right-click the app and choose **Open**.

## Version 2.1.9

- **Send Selected Text** in every tab: in the Share button, in the right-click menu when text is
  selected, and in the menu bar (View › Send Selected Text to). It types only the selected text
  into a new chat, unsent.
- **Send to AI everywhere**: the Share button is now in the assistants' toolbar too, and
  right-click › Send to AI on a photo, video or file link works in every tab, not only Social.

## Versions 2.1.4 – 2.1.8

- **Customizable sidebar**: right-click any item › Remove from Sidebar; bring it back from the
  section title's right-click menu (Show in Sidebar) or in Settings › Sidebar. Drag a section
  title onto another to move the whole section.
- **Add IA, Add Drive, Add..**: add any AI, cloud drive (Clouds) or site (Social) by its address.
- **Music**: Apple Music in Social.
- **iCloud**: iCloud Drive is called iCloud in the sidebar, and its window and path bar say
  iCloud Drive instead of com~apple~CloudDocs.
- **Send Page Text** sends the selected text into a new chat; with nothing selected it still
  attaches the whole page as a .txt file.
- **WhatsApp fixes**: no more grey lines; Calls, Status, Channels, Communities and your profile
  open exactly over the chat list, with the button column on the right always visible; the chat
  list has no visible scroll bar.

## Version 2.1.3

- **What's New** window, opened from About iMax IA.
- **WhatsApp**: ghost mode (hide blue ticks, online, last seen, typing and recording, each with its
  own switch), view statuses without appearing and save them, original text of edited messages,
  deleted messages kept as soon as they arrive.
- **Browser**: switching between Safari and Chrome no longer makes the toolbar disappear.

## Version 2.1.0

- **Languages**: `Resources/*.lproj` folders with English (US), English (UK), German,
  French, Spanish, Italian and Portuguese (Brazil) — interface, menus, alerts and Help.
  The app follows the Mac's language; to change it for iMax IA only: System Settings › General ›
  Language & Region › Apps. To add strings, edit each folder's `Localizable.strings`.
- **Open at login**: Preferences › General › Startup (uses `SMAppService`).
- **AdGuard-style ad blocker** in every web tab (WebKit content rules + hiding empty
  spaces + skipping YouTube video ads), with an allowed-sites list and
  "Allow Ads on This Site" in the browser's ••• menu. Logins and AIs are never
  filtered.
- **Preferences › Sidebar** redesigned to the macOS standard.
- **WhatsApp**: saves every message that arrives while the app is open (any chat, open or
  not), with photos, videos, audio and documents downloaded and decrypted; shows when someone
  deletes a message and keeps `Deleted Messages.txt` in the archive.
- **Instagram and X**: full video, with sound, from the post's own data.
- **Safari Favorites**: appear as soon as Full Disk Access is granted, without
  reopening the app.
- **Gmail**: uses the same Google login as Gemini and has its own sign-in page.

## Version 2.0.0

- **Preferences**: Files got its own tab; Compatibility became a submenu inside General.
- **Sidebar**: **+ Add** button to add any AI by its address (generic SF Symbols
  icon, works like the others and receives files; right-click › Remove);
  items in every section can be dragged like in the Finder; Locations is now **Files** and
  Cloud is now **Clouds**.
- **Browser**: two browsers, **Safari** and **Chrome** (Chrome on Windows user agent),
  each with its own tabs. Favorites bar removed; favorites appear when you click
  the address bar, including the real Safari Favorites (needs
  **Full Disk Access** for iMax IA; always up to date, one way only: Safari → app).
- **Files**: customizable toolbar (⌘-drag or Customize Toolbar…), gray macOS send bar,
  hidden-files button fixed with a new icon, "Search" field.
- **Clouds**: Send to AI on right-click and Share › Send Next Download To; new
  Google Drive icons.
- **Social**: WhatsApp with the button column on the right and deleted messages saved
  (`~/Library/Application Support/iMax IA/WhatsApp Archive`); Instagram and X with
  Download to Mac and Send to AI on photos and videos; **Gmail** added.
- Window menu no longer has "About iMax IA" and "iMax IA Help".

## Signing (so the Keychain stops asking for your password)

Run `./make-signing-identity.sh` **once**. It creates the personal certificate
"iMax IA Signing" in your Keychain, and `build.sh` then always signs with it.
On the first launch after that, macOS asks one last time — enter your password and
click **Always Allow**. Without it, every build has a new signature and macOS asks
for the password again (WhatsApp, saved passwords).

## How to build

```bash
cd "iMax IA"
chmod +x build.sh
./build.sh                # or ./build.sh --universal
open "iMax IA.app"
```

If the build fails, send the first lines of the error:

```bash
./build.sh 2>&1 | head -40
```

Requirements: macOS 13 or newer and the Command Line Tools (`xcode-select --install`).
The script compiles, generates the `.icns` icon and assembles the `.app` — no Xcode project needed.

On the first launch macOS may warn that the app is from an unidentified
developer (ad-hoc signature): right-click the app → **Open**, or System
Settings → Privacy & Security → **Open Anyway**.

## What's new in this version

- Name **iMax IA**, its own icon, dedicated About and Help (menus ⌘? and iMax IA › About).
- **Dark mode**: Preferences › Appearance → Light / Dark / Match system.
- **AI icons in the sidebar**: 128 px PNGs built into the app (`Resources/icons`),
  in three variants per service — light, dark and color. Nothing is downloaded at
  runtime. Preferences › Appearance › Sidebar icons switches between "Match system"
  (automatic light/dark) and "Colorful".
- **Trademarks** in About and Help: each assistant with the company that owns the mark, plus
  a notice that the logos are registered trademarks used only to identify the services
  and that iMax IA is an independent client, not affiliated with those companies.
- **Error panel** over the web area when a page doesn't load, with Reload,
  Open sign-in page, Open in browser and user agent switching.
- **Preferences › Compatibility**: choose the browser identity per service.

## Gemini wasn't loading — what changed

Google refuses sign-in when the webview identifies itself as embedded Safari
(`disallowed_useragent`), and the page stays blank without any message. Now:

1. Gemini uses the **Chrome** user agent by default; the others stay on Safari.
2. Every loading failure shows on screen, with WebKit's real message, instead
   of a blank page.
3. The **Open sign-in page** button goes to `accounts.google.com` and returns to
   Gemini — sometimes Google only accepts signing in there first.
4. If it still gets stuck: Preferences › Sessions › "Sign out / clear data" for Gemini and
   try again; or switch the user agent in the error panel itself.

If none of the options work, let me know — then the way forward is to do the Google sign-in through
`ASWebAuthenticationSession` (the system browser) and hand the session back to the app.

## Sidebar

Six sections; the order changes in Preferences › Sidebar (drag) or by right-clicking the
section title (Move Section Up/Down):

- **iMax AI's** — ChatGPT, Claude, Gemini, Grok. Drop a file on one to send it.
- **Pin** — pinned conversations (⌘D), draggable, in
  `~/Library/Application Support/iMax IA/pins.json`.
- **Locations** — starts at **Computer** (root, disks first). White background like the
  Finder, four views like the Finder (Icons / List / Columns / Gallery), clickable breadcrumb, **Quick Look**,
  **Spotlight search** (current folder or the whole Mac) and the Finder actions: New
  Folder, Rename, Duplicate, Copy, Paste, Move to Bin, Reveal in Finder, Copy Path.
- **Cloud** — Google Drive, OneDrive, MEGA and Dropbox as web tabs (iCloud removed).
- **Browser** — tabbed browser (⌘T / ⌘W) below the address bar, bookmarks
  (star, ⌥⌘B for the bar, management window with import/export as HTML or
  JSON) and a toolbar you reorder by dragging one button over another.
- **Social** — WhatsApp, Instagram and X.

### Cloud and Social icons

The app uses PNGs in `Resources/icons` when they exist, with the same scheme as the AIs:
`<id>_light.png`, `<id>_dark.png`, `<id>_color.png`. Ids: `gdrive`, `onedrive`,
`mega`, `dropbox`, `whatsapp`, `instagram`, `x`. Without the file, it draws a system
symbol (X uses the letter 𝕏). Send me the PNGs and I'll build them in, as I did with the AIs.

## Gemini / Google and passkeys

Google refuses sign-ins it thinks are inside an app. In order of what to try:

1. **Firefox** as the browser identity (Gemini's default) — the one that gets through most,
   because Firefox and WebKit expose the same set of APIs.
2. **Chrome**, which now comes with `navigator.userAgentData` and `window.chrome`
   injected to match the advertised string.
3. **"Always open in my browser"** (error panel or Preferences › Compatibility):
   the tab opens in the default browser, where passkeys and the Passwords app work.

Passkeys (Touch ID) **don't work in any app's webview** unless it's a browser:
Apple requires an entitlement granted only to approved browsers. The same applies to
Passwords app autofill. That's why iMax IA has its own Keychain storage.

## Passwords (Keychain)

Preferences › Passwords stores a username and password per tab in this Mac's **login Keychain**
(via the Security framework, entries `com.machyavelly.imaxia.<tab>`). ⌥⌘P fills the
current tab; there's an option to fill automatically when a login page appears and to require
Touch ID first. The app fills the form but **never submits** — you click sign in.

Passwords saved in Safari live in the Passwords app, which third-party apps can't read; that's
why there's an "Open Passwords" button to copy from there.

## Sending pages and downloads to the AIs

The paper plane in the Browser, Cloud and Social bars has:
- **Send Link** — the page's title and address in the AI's message field (not sent).
- **Send Page Text** — the page's text attached as a .txt (good for signed-in pages,
  private documents, posts).
- **Send Download** — the last file downloaded in that tab (Drive, OneDrive, Dropbox,
  MEGA). Downloads go to the Downloads folder.

## Shortcuts

| Shortcut | Action |
|---|---|
| ⌘1 … ⌘4 | ChatGPT / Claude / Gemini / Grok |
| ⌘R | Reload |
| ⇧⌘W | Unload the current assistant (frees RAM) |
| ⌘D | Pin / unpin the current conversation |
| ⌥⌘P | Fill the saved password |
| ⌘T / ⌘W | New tab / close tab in the Browser |
| ⌥⌘T | Show or hide the toolbar |
| ⌃1 … ⌃4 | Locations: sends the selected file to ChatGPT / Claude / Gemini / Grok |
| ⌘, | Preferences |
| ⌘? | Help |

## How it saves memory

- **WhatsApp always on**: opens with the app and is never unloaded, so
  messages keep arriving; it doesn't count toward the page limit.
- **Cache up to 1 GB** (500 MB / 1 GB / 2 GB in Preferences): clears the cache of
  sites you're not using first. Cookies and login data are never deleted.

- **At most 2 pages loaded** (configurable in Preferences › General › Memory):
  opening a third unloads the least recently used one.
- **macOS memory pressure**: at the system's first warning, everything except the front
  page is unloaded.
- A page that leaves the screen pauses audio and video.


- Each service's webview is only created when you open that service.
- An idle assistant is unloaded automatically (default: 5 min, configurable);
  the web content process ends and the RAM comes back. The login stays saved.
- A single `WKProcessPool` and a single `WKWebsiteDataStore` for all of them.
- Audio/video only plays after a user click.

## Structure

```
Sources/AIService.swift     the 4 services (URL, icons, user agent, domains)
Sources/IconStore.swift     icon style + loading of the local PNGs
Sources/WebViewPool.swift   webviews, login pop-ups, errors, link policies
Sources/ServiceStore.swift  current selection, theme, unload timer
Sources/ContentView.swift   sidebar + web area + error panel
Sources/SettingsView.swift  Preferences (appearance, memory, compatibility, sessions)
Sources/AboutView.swift     About window
Sources/HelpView.swift      Help window
Sources/SidebarModel.swift  sidebar items, pins (JSON), locations, clouds
Sources/WebTarget.swift     web targets (assistants, cloud, social, browser)
Sources/BrowserView.swift   Browser tab and site tabs (cloud/social)
Sources/FileBrowserView.swift  file browser (Icons/List/Details) + Send to
Sources/KeychainStore.swift Keychain passwords + fill script
Sources/PasswordsView.swift Passwords tab in Preferences
Sources/AppLog.swift        exception log in ~/Library/Logs/iMax IA
Sources/iMaxIAApp.swift     app entry point, menus and shortcuts
Resources/AppIcon.icns      app icon (used directly in the bundle)
Resources/AppIcon.png       same art as a 1024 PNG (build fallback)
Resources/logo-imax.png     512 px "M" logo, copied into the bundle
Resources/icons/*.png       assistant icons (light / dark / color)
build.sh                    compiles and assembles the .app
```

To add another AI (Perplexity, DeepSeek, Mistral…), just add a new item to
`AIService.all`.
