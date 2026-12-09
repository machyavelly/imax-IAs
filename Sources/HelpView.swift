import SwiftUI

private struct HelpTopic: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let body: [String]
}

struct HelpView: View {
    @State private var selection: UUID?

    private let topics: [HelpTopic] = [
        HelpTopic(
            title: "Getting started",
            icon: "sparkles",
            body: [
                "Pick an assistant in the sidebar. The first time you open one, iMax IA loads its web app and asks you to sign in, exactly like a browser tab would.",
                "Sign-ins are stored on this Mac, so you stay logged in between launches. Sign-in pop-ups from Google, Apple or OpenAI open in a small window inside the app.",
                "Switch assistants with ⌘1 through ⌘9. ⌘R reloads the current one.",
                "To have iMax IA open when you log in to your Mac, turn on Preferences › General › Startup.",
                "iMax IA follows your Mac's language: English (US and UK), German, French, Spanish, Italian and Portuguese (Brazil). To change only this app, use System Settings › General › Language & Region › Applications.",
                "+ Add, under the assistants, adds any other AI that works in a browser: give it a name and its address. It opens in its own tab and receives files like the others. Right-click it to remove it.",
                "Drag items inside any sidebar section to reorder them, as in the Finder. Right-click a section title to move the whole section."
            ]
        ),
        HelpTopic(
            title: "Keyboard shortcuts",
            icon: "command",
            body: [
                "⌘1 – ⌘9 — switch between the assistants, in sidebar order.",
                "⌘D — pin or unpin the chat you're in.",
                "⌘R — reload the current assistant.",
                "⇧⌘W — unload the current assistant and free its memory.",
                "⌘T / ⌘W — new and close tab in Safari or Chrome.",
                "⌥⌘T — show or hide the toolbar.",
                "⌃1 – ⌃9 — in Files, send the selected file straight to an assistant, in sidebar order.",
                "⌥⌘P — fill the saved password.",
                "⌘, — Preferences.",
                "⌘? — this Help window.",
                "⌘+ / ⌘− — the page's own zoom, handled by each web app."
            ]
        ),
        HelpTopic(
            title: "Pinned chats",
            icon: "pin",
            body: [
                "Open a conversation in any assistant and press ⌘D, or click the pin in the toolbar, to keep it in the Pin section of the sidebar.",
                "Clicking a pinned chat opens that exact conversation in its assistant. Right-click one to rename it, copy its link or unpin it.",
                "Pins are stored in ~/Library/Application Support/iMax IA/pins.json — Preferences › Sessions has a Show in Finder button for that folder.",
                "A pin is a link to a conversation on the assistant's own site. If you delete the conversation there, the pin stops working."
            ]
        ),
        HelpTopic(
            title: "Files",
            icon: "folder",
            body: [
                "Files starts at Computer — the root of this Mac, mounted disks first — then iCloud Drive, Home, Desktop, Documents, Downloads, Pictures and any folder you add with Add Folder…",
                "Folders open inside iMax IA, and so do aliases and symbolic links that point to folders; apps open as apps, as in the Finder. Double-click to go in; the back and forward arrows in the toolbar (⌘[ and ⌘]) retrace your steps as in the Finder, ⌘↑ goes to the enclosing folder, and the path bar at the bottom of the window jumps several levels at once; and the dashed-square button shows or hides hidden files. The toolbar switches between the four Finder views: Icons, List, Columns and Gallery.",
                "Right-click an item for the usual Finder actions: Open, Quick Look, Rename, Duplicate, Copy, Move to Bin, Reveal in Finder and Copy Path. Right-click empty space for New Folder and Paste; the Paste button also appears at the bottom whenever files are on the clipboard.",
                "Files in iCloud Drive that live only in the cloud show a small cloud. Opening, previewing or sending one downloads it first, with progress in the status bar. Right-click › Download Now fetches it ahead of time; Remove Download frees the space and keeps it in iCloud.",
                "Quick Look opens the system's own Quick Look panel — the Space bar, as in the Finder, or the eye in the toolbar, ⌘Y and Quick Look in the right-click menu. Space again closes it. The arrow keys step through the other files, as in the Finder. Double-clicking a file opens it in its usual app, as in the Finder.",
                "The Search field runs a Spotlight query, the same index the Finder searches. Switch between This folder and This Mac while results are showing.",
                "The toolbar can be rearranged: hold ⌘ and drag a button, or right-click the toolbar › Customize Toolbar…",
                "Send to — in the toolbar or the right-click menu — attaches the file itself to the assistant's message box, exactly as its own attach button would; dragging a file onto an assistant in the sidebar does the same. Aliases send the original. Files up to 100 MB."
            ]
        ),
        HelpTopic(
            title: "Clouds",
            icon: "icloud",
            body: [
                "Google Drive, OneDrive, MEGA and Dropbox open as web tabs with their own sign-ins kept on this Mac.",
                "Downloads and uploads work as they do in a browser; the macOS open panel handles file pickers.",
                "To send a file from a drive to an assistant: Share › Send Next Download To › pick the assistant, then download the file — it goes straight to a new chat. Any download also shows a bar at the bottom with one click to each assistant, and right-click › Send to AI works on photos and file links.",
                "To show a service's own logo in the sidebar, drop PNGs named <id>_light.png, <id>_dark.png, <id>_color.png and <id>_blue.png into Resources/icons before building — gdrive, onedrive, mega, dropbox, whatsapp, instagram, x, gmail, applemusic, safari and chrome. Without them the app draws a plain symbol."
            ]
        ),
        HelpTopic(
            title: "Browser",
            icon: "safari",
            body: [
                "It behaves like Safari: links that open a new window open a new tab, ⌘-click opens one in the background, ⌘F finds on the page (⌘G and ⇧⌘G step through), ⌘+ ⌘− and ⌘0 zoom, and ⌘L jumps to the address field. A thin line under the toolbar shows a page loading. Links you follow from an assistant, Clouds or Social tab open here too. The window title shows the site's own name — Google, YouTube — rather than the page title.",
                "The Browser section has two browsers, each with its own tabs: Safari, and Chrome — the same WebKit engine presenting itself to sites as Chrome on Windows, for sites that only work there. Both run inside iMax IA and have no access to the real browsers' history or passwords.",
                "⌘T opens a tab, ⌘W closes the one you're in, and the tab strip sits above the toolbar. Type an address to go there, or words to search.",
                "Click the address field and your favorites appear underneath, as in Safari; typing narrows them down. They include the Favorites of Safari on this Mac, read again every time, so what you add in Safari shows up here — this needs iMax IA turned on in System Settings › Privacy & Security › Full Disk Access (Preferences › Browser has a button); the favorites appear the moment you allow it. The star bookmarks the page you're on; the book button opens the bookmarks window, where you can rename, reorder, remove, and import or export. Export writes the same bookmarks HTML file Safari and Chrome read; .json keeps every field for this app.",
                "The toolbar can be rearranged: hold ⌘ and drag a button, or right-click the toolbar › Customize Toolbar…",
                "The ••• menu can allow ads on the site you're on, or block them again."
            ]
        ),
        HelpTopic(
            title: "Sending pages and downloads",
            icon: "paperplane",
            body: [
                "The Share button (the square with an arrow) in the toolbar of every web tab — assistants, Browser, Clouds and Social — sends what you're looking at to an assistant.",
                "Send Link types the page's title and address into the assistant's message box, unsent, so you can add your question.",
                "Send Page Text types the text you selected into the message box of a new chat, unsent. With nothing selected, it attaches the page's readable text as a .txt file — the way to share a signed-in page, a private document or a post the assistant can't open by itself.",
                "Send Selected Text — in the Share button, in the right-click menu and in the menu bar under View — types only the text you selected, in any tab, into the message box of a new chat, unsent. Right-click › Send to AI on a photo, video or file link also works in every tab.",
                "Downloads work in every tab — assistants, Safari, Chrome, Clouds and Social — and land in your Downloads folder, including Download Image and Download Linked File in the right-click menu. In Clouds and Social a bar at the bottom then offers the file to each assistant with one click; the paper plane lists the last five.",
                "In WhatsApp, Instagram, X and Gmail, right-click a photo or video and choose Send to AI to hand it straight to an assistant, or Quick Look to view it. In Instagram and X, Download to Mac saves it to your Downloads folder. Documents someone sent you open in Quick Look when you click them, and the Share button in those tabs lists them to send on. Social tabs send files and selected text — not links or page text.",
                "Every file goes into a new chat of the assistant you pick, never into the conversation that was open.",
                "Every send waits for the assistant to finish loading, then confirms the attachment; a notice at the bottom of the window says how it went."
            ]
        ),
        HelpTopic(
            title: "Social",
            icon: "bubble.left.and.bubble.right",
            body: [
                "WhatsApp, Instagram, X and Gmail open as web tabs with their own sessions. WhatsApp Web asks you to scan the QR code with your phone the first time.",
                "In WhatsApp the column of buttons — Chats, Calls, Status, Channels, Communities, Meta AI, Media, Profile — sits on the right of the window.",
                "WhatsApp keeps deleted messages: every message that arrives while iMax IA is open — in any chat, on screen or not — is saved on this Mac with its photo, video, voice note or document. When someone deletes one, a notice says so, its text shows up again under the deleted notice, and it is added to Deleted Messages.txt in the archive. Right-click WhatsApp in the sidebar › Show WhatsApp Archive, or Preferences › General › WhatsApp to turn it off.",
                "In Instagram and X, Download to Mac and Send to AI take the complete video, with sound, from the post's own data.",
                "These tabs follow the same idle unloading as everything else; reopening one signs you straight back in."
            ]
        ),
        HelpTopic(
            title: "Ad Blocker",
            icon: "hand.raised",
            body: [
                "iMax IA blocks ads and trackers in every web tab — Safari, Chrome, Clouds and Social — the way AdGuard does in Safari: requests to ad networks and trackers are stopped before they leave your Mac, the empty spaces they leave are hidden, and YouTube video ads are skipped.",
                "Sign-in pages and the assistants themselves are never filtered, so nothing stops working there.",
                "If a site misbehaves, choose Allow Ads on This Site in the Browser's ••• menu, or add it under Preferences › Ad Blocker › Allowed sites. The same tab turns the blocker off."
            ]
        ),
        HelpTopic(
            title: "Memory use",
            icon: "memorychip",
            body: [
                "Every site you open runs in its own WebKit process — that is how WebKit keeps sites apart, and it is why Activity Monitor lists chatgpt.com, claude.ai and the rest separately.",
                "iMax IA keeps at most two pages loaded by default. Opening a third drops the one you used longest ago; it reloads, still signed in, when you come back. Preferences › General › Memory changes the number.",
                "WhatsApp is always on: it loads when the app opens and keeps running while you use other sections, so messages keep arriving. It doesn't count towards the page limit. Preferences › General › Background turns this on or off for each Social tab.",
                "Caches are kept under 1 GB (Preferences › General › Cache): when they grow past it, the app empties the caches of sites you aren't using first, then the rest. Cookies and signed-in site data are never cleared, so nothing signs you out.",
                "Pages you leave alone are also dropped after an idle period, five minutes by default, and when macOS reports memory pressure everything but the page in front is dropped at once.",
                "A page that leaves the screen pauses its audio and video, and WebKit throttles pages that aren't visible, so background tabs cost little CPU.",
                "The heaviest part is each site's own code — a long ChatGPT conversation or a busy Gemini page is the main thing that grows. Reloading an assistant (⌘R) gives that memory back."
            ]
        ),
        HelpTopic(
            title: "Appearance",
            icon: "circle.lefthalf.filled",
            body: [
                "Preferences › Appearance switches the app between Light, Dark and Match system.",
                "Preferences › Appearance › Sidebar icons chooses between Match system — the dark mark on light backgrounds, the light mark on dark ones — Colorful, each service's full-color mark, and Blue, every mark in the same blue.",
                "Each assistant's page follows its own theme setting. If a web app looks light inside a dark window, change the theme inside that assistant's settings."
            ]
        ),
        HelpTopic(
            title: "A page didn't load",
            icon: "exclamationmark.triangle",
            body: [
                "The web area shows an error panel with Reload, Open sign-in page and Open in browser.",
                "Google is the usual culprit: \"This browser or app may not be secure\" means it decided the page is inside an app rather than a browser. The error panel has a User agent switch: Firefox is the identity that gets through most often, because Firefox and WebKit expose the same set of browser features — claiming to be Chrome is what gives the game away. Gemini ships set to Firefox.",
                "If Gemini still refuses, click Open sign-in page to go through accounts.google.com first, then reload the assistant.",
                "Preferences › Sessions › Sign out / clear data wipes one assistant's cookies if a session got stuck.",
                "Still stuck? Open in browser confirms whether the problem is the app or the service itself."
            ]
        ),
        HelpTopic(
            title: "Passkeys and Google",
            icon: "person.badge.key",
            body: [
                "Passkeys — Touch ID sign-in — do not work in any third-party app's web view. Apple limits that to browsers holding an entitlement it grants only to approved browser apps, so no amount of settings here can enable it.",
                "The Passwords app's own autofill is restricted the same way. iMax IA's Passwords tab works around this by keeping its own entries in the login Keychain and typing them into the form.",
                "Google also refuses sign-ins it believes are running inside an app. Firefox as the browser identity gets past it most of the time; the Chrome identity now also carries the matching browser APIs, so it is worth trying if Firefox fails.",
                "When a site keeps refusing, switch it to \"Always open in my browser\" — in the error panel or Preferences › General › Compatibility. The assistant then opens in your real browser, with passkeys and autofill working, and the rest of iMax IA keeps working as before."
            ]
        ),
        HelpTopic(
            title: "Passwords",
            icon: "key",
            body: [
                "Preferences › Passwords stores a user name and password per tab in this Mac's login Keychain — the same Keychain Safari uses, under this app's own entries.",
                "⌥⌘P fills the saved sign-in into whatever tab you're looking at. Turn on \"Fill automatically\" to have it typed in as soon as a sign-in page appears, and \"Ask for Touch ID\" to require your fingerprint or Mac password first.",
                "iMax IA fills the form but never submits it, so you always press the sign-in button yourself and can still complete two-factor steps.",
                "Passwords already saved in Safari live in the Passwords app, which third-party apps cannot read. Open Passwords from the same Preferences tab to copy one across.",
                "The app's Keychain entries are signed to this build. If you rebuild the app, macOS may ask once more for permission to read them — click Always Allow."
            ]
        ),
        HelpTopic(
            title: "If the app quits unexpectedly",
            icon: "bandage",
            body: [
                "Uncaught errors are written to ~/Library/Logs/iMax IA/exceptions.log. macOS also keeps its own report in Console › Crash Reports.",
                "A crash on opening an assistant used to come from sign-in pop-up windows being released twice; that is fixed in 1.0.7.",
                "If something still quits, reopen the app, note which tab you were on, and check the log — the first lines name the error."
            ]
        ),
        HelpTopic(
            title: "Trademarks",
            icon: "c.circle",
            body: [
                "ChatGPT, Claude, Gemini and Grok, and their respective logos, are trademarks of OpenAI, Anthropic, Google and xAI.",
                "Their logos appear in this app only to identify each service in the sidebar. No endorsement is implied.",
                "iMax IA is an independent client by Machyavelly Inc. It is not affiliated with, endorsed by or sponsored by any of these companies, and it has no access to their systems beyond the public web apps you sign in to yourself."
            ]
        ),
        HelpTopic(
            title: "Privacy",
            icon: "lock",
            body: [
                "iMax IA has no server of its own. Each assistant talks straight to its own site.",
                "Cookies and site data live in this app's own container on this Mac and are not shared with Safari or Chrome.",
                "Preferences › Sessions clears data per assistant or all at once — that is also how you sign out.",
                "File uploads use the standard macOS open panel, so the app only ever sees the files you pick."
            ]
        )
    ]

    var body: some View {
        NavigationSplitView {
            List(topics, selection: $selection) { topic in
                Label(L(topic.title), systemImage: topic.icon).tag(topic.id)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            if let topic = topics.first(where: { $0.id == selection }) ?? topics.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(L(topic.title))
                            .font(.title2.weight(.semibold))
                        ForEach(Array(topic.body.enumerated()), id: \.offset) { _, line in
                            Text(L(line))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(26)
                }
            }
        }
        .frame(width: 720, height: 460)
    }
}
