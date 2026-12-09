import SwiftUI

/// One version in What's New.
struct Release: Identifiable {
    enum Kind: String {
        case new = "New", fixed = "Fixed", design = "Design", build = "Build"

        var color: Color {
            switch self {
            case .new: return .blue
            case .fixed: return .orange
            case .design: return .purple
            case .build: return .gray
            }
        }
    }

    let version: String
    let date: String
    let changes: [(Kind, String)]
    var id: String { version }
}

/// What changed in each version: features, fixes, design and build changes.
/// Newest first. Add an entry here with every release.
enum ReleaseNotes {
    static let all: [Release] = [
        Release(version: "2.5.3", date: "2026-12-09", changes: [
            (.design, "Sidebar icons redrawn at a higher resolution, sharp at any size."),
            (.new, "Preferences › Appearance › Sidebar icons: a new Blue style shows every mark in the same blue."),
            (.new, "Gmail, Music, WhatsApp and X get their own marks in the sidebar, and so do Safari and Chrome in the Browser section.")
        ]),
        Release(version: "2.5.2", date: "2026-12-08", changes: [
            (.fixed, "Files: the toolbar no longer goes blank and stops responding after you pick another place in the sidebar."),
            (.design, "Ad Blocker: the filter lists are checked for updates the first time you open the app each day, instead of once a week.")
        ]),
        Release(version: "2.1.13", date: "2026-12-08", changes: [
            (.fixed, "The Keychain no longer asks for your password for \"iMax IA WebCrypto Master Key\": the app keeps that key in its own Keychain item, which it reads without asking. WhatsApp stays signed in."),
            (.new, "Files: Rename Files renames several files at once — replace text, add text, number them or change their case, with a preview."),
            (.new, "Files: Finder colour tags — see them next to each name and set them from the right-click menu."),
            (.new, "Files: folders show their size in the list view (Settings › Files › Calculate folder sizes)."),
            (.new, "Files: right-click › Compress makes a ZIP; right-click a ZIP › Extract opens it."),
            (.new, "Files: right-click an image › Convert Image… saves a JPEG, PNG or HEIC copy, at the original size or smaller."),
            (.new, "Files: tabs, as in the Finder — ⌘T, the New Tab button or right-click a folder › Open in New Tab."),
            (.new, "Files: Recents in the sidebar, with the files you opened in the last 30 days."),
            (.new, "Ad Blocker: EasyList, EasyPrivacy and AdGuard Base, updated once a week, on top of the built-in rules."),
            (.new, "Ad Blocker: cookie notices are hidden and rejected automatically."),
            (.new, "Ad Blocker: right-click › Hide This Element removes anything from a site for good; bring it back in Settings › Ad Blocker."),
            (.new, "Ad Blocker: tracking is taken out of links you open (utm, fbclid, gclid…)."),
            (.new, "Ad Blocker: block any site of your own in Settings › Ad Blocker › Blocked sites.")
        ]),
        Release(version: "2.1.12", date: "2026-12-08", changes: [
            (.design, "The file bar is now a small floating panel, translucent like macOS, centred at the bottom of the window: the file's name, one click to each assistant, Preview and Show in Finder. The same panel everywhere — Files, downloads in Clouds and Social, files opened in Social and the PDF viewer. Esc or ✕ hides it.")
        ]),
        Release(version: "2.1.11", date: "2026-12-08", changes: [
            (.design, "Settings: Background and WhatsApp have their own tabs instead of sitting inside General."),
            (.design, "Settings › General › Memory: Pages kept loaded goes in steps of two, from 2 to 12.")
        ]),
        Release(version: "2.1.10", date: "2026-12-08", changes: [
            (.fixed, "Assistants you opened stay alive in the background: switching to another section no longer unloads or reloads them, and the page limit, the idle timer and memory pressure leave them alone. Unload one yourself from its right-click menu."),
            (.fixed, "Music keeps playing when you switch to another tab or section, and stays loaded once opened."),
            (.fixed, "WhatsApp keeps playing voice messages and videos when you leave it.")
        ]),
        Release(version: "2.1.9", date: "2026-12-06", changes: [
            (.new, "Send Selected Text in every tab: in the Share button, in the right-click menu when text is selected, and in the menu bar (View › Send Selected Text to). It types only the selected text into a new chat, unsent."),
            (.new, "Send to AI everywhere: the Share button is now in the assistants' toolbar too, and right-click › Send to AI on a photo, video or file link works in every tab, not only Social.")
        ]),
        Release(version: "2.1.8", date: "2026-12-06", changes: [
            (.design, "WhatsApp: the chat list has no visible scroll bar; it still scrolls with the trackpad or mouse wheel.")
        ]),
        Release(version: "2.1.7", date: "2026-12-06", changes: [
            (.fixed, "WhatsApp: the grey lines through the chat list and the open chat are gone."),
            (.fixed, "WhatsApp: Calls, Status, Channels, Communities and your profile open exactly over the chat list, no longer shifted to the right, without a second scroll bar showing beside them, and the button column on the right stays visible.")
        ]),
        Release(version: "2.1.6", date: "2026-12-06", changes: [
            (.new, "Send to AI › Send Page Text sends the text you selected, typed into a new chat's message box, unsent. With nothing selected it still attaches the whole page as a .txt file.")
        ]),
        Release(version: "2.1.4", date: "2026-12-06", changes: [
            (.new, "Sidebar: right-click any item and choose Remove from Sidebar; put it back from the section title's right-click menu (Show in Sidebar) or in Settings › Sidebar. Works in every section, Desktop, Home and Documents included."),
            (.new, "Sidebar: drag a section title onto another to move the whole section."),
            (.new, "Clouds: Add Drive adds any cloud drive by its address. Social: Add.. adds any site."),
            (.new, "Social: Music, for Apple Music."),
            (.design, "iMax AI's: the Add button is now Add IA."),
            (.design, "Files: iCloud Drive is called iCloud in the sidebar, and its window and path bar say iCloud Drive instead of com~apple~CloudDocs.")
        ]),
        Release(version: "2.1.3", date: "2026-12-06", changes: [
            (.new, "What's New: this window, opened from About iMax IA."),
            (.new, "WhatsApp ghost mode: hide blue ticks, online status, last seen, typing and recording — each with its own switch in Settings › General › WhatsApp."),
            (.new, "WhatsApp statuses: view them without appearing in the viewers list, and every status photo or video is saved to the WhatsApp Archive."),
            (.new, "WhatsApp edited messages: the original text stays readable under the edited message."),
            (.fixed, "Deleted WhatsApp messages are now kept the moment they arrive, even before they are decrypted on screen."),
            (.fixed, "WhatsApp: Calls, Status, Channels and Communities no longer open over the chat list now that the button column is on the right."),
            (.fixed, "WhatsApp: the grey scroll bars and borders are now thin and discreet."),
            (.fixed, "Browser: switching between Safari and Chrome no longer makes the toolbar disappear."),
            (.design, "About: the trademarks box was replaced by the What's New button.")
        ]),
        Release(version: "2.1.2", date: "2026-12-06", changes: [
            (.fixed, "Sending files to an assistant rewritten: it waits until the chat page is really ready, then tries the page's upload field, a real ⌘V paste and a drop, and checks the attachment arrived."),
            (.fixed, "WhatsApp button column moved to the right with a second method when the first doesn't take."),
            (.build, "Every step of sending and of the WhatsApp additions is written to ~/Library/Logs/iMax IA.")
        ]),
        Release(version: "2.1.1", date: "2026-12-06", changes: [
            (.build, "Build fix: the Browser tab of Settings was missing.")
        ]),
        Release(version: "2.1.0", date: "2026-12-06", changes: [
            (.new, "Seven languages: English (US and UK), German, French, Spanish, Italian and Portuguese (Brazil)."),
            (.new, "Open iMax IA when you log in (Settings › General › Startup)."),
            (.new, "Ad blocker for every web tab, with allowed sites and YouTube video ads skipped."),
            (.new, "WhatsApp keeps every message that arrives, with photos, videos, voice notes and documents."),
            (.new, "Instagram and X: complete videos, with sound."),
            (.fixed, "Safari favorites appear as soon as Full Disk Access is allowed."),
            (.design, "Settings › Sidebar redesigned in the macOS style.")
        ]),
        Release(version: "2.0.0", date: "2026-12-06", changes: [
            (.new, "+ Add: any AI that works in a browser, by its address."),
            (.new, "Drag to reorder the items of every sidebar section, as in the Finder."),
            (.new, "Browser section with two browsers: Safari and Chrome (Windows identity)."),
            (.new, "Favorites under the address field, including Safari's own."),
            (.new, "Files: customizable toolbar and Search field; Clouds: Send to AI and Send Next Download To."),
            (.new, "WhatsApp: button column on the right and deleted messages kept; Instagram and X: Download to Mac; Gmail added."),
            (.fixed, "Hidden files button works, with a new icon."),
            (.design, "Locations renamed Files, Cloud renamed Clouds; bookmarks bar removed; new Google Drive icons."),
            (.design, "Settings: Files tab of its own; Compatibility inside General.")
        ]),
        Release(version: "1.3.9", date: "2026-12-05", changes: [
            (.new, "PDFs, photos and videos open inside WhatsApp, over the chat."),
            (.fixed, "Every file sent to an assistant opens in a new chat.")
        ]),
        Release(version: "1.3.8", date: "2026-12-05", changes: [
            (.design, "Bigger download bar, also in Files and Cloud.")
        ]),
        Release(version: "1.3.7", date: "2026-12-05", changes: [
            (.design, "Extra Locations bar removed; hidden-files button; Browser section; official site name in the title.")
        ]),
        Release(version: "1.3.6", date: "2026-12-05", changes: [
            (.design, "Aliases show the original file's icon.")
        ]),
        Release(version: "1.3.5", date: "2026-12-05", changes: [
            (.new, "Send to an AI at the top of the menu; ⌃1 to ⌃4 shortcuts.")
        ]),
        Release(version: "1.3.4", date: "2026-12-05", changes: [
            (.fixed, "File name and extension fixed; WhatsApp always on; cache up to 1 GB.")
        ]),
        Release(version: "1.3.3", date: "2026-12-05", changes: [
            (.fixed, "Stable signing (no more password prompt); PDFs in Social; Browser with ⌘F, zoom and ⌘L.")
        ]),
        Release(version: "1.3.2", date: "2026-12-05", changes: [
            (.new, "Right-click downloads; Send to AI for Social photos and videos; download bar.")
        ]),
        Release(version: "1.3.1", date: "2026-12-05", changes: [
            (.build, "Build fix (10-item limit in the Browser toolbar).")
        ]),
        Release(version: "1.3.0", date: "2026-12-05", changes: [
            (.new, "Reliable sending with a notice; Send to AI in Browser, Cloud and Social; downloads in tabs.")
        ]),
        Release(version: "1.2.9", date: "2026-12-05", changes: [
            (.fixed, "Quick Look with a log; path bar at the bottom; automatic iCloud download.")
        ]),
        Release(version: "1.2.8", date: "2026-12-05", changes: [
            (.design, "New Google Drive and Instagram icons.")
        ]),
        Release(version: "1.2.7", date: "2026-12-04", changes: [
            (.new, "Unified Browser toolbar, rearrangeable by macOS.")
        ]),
        Release(version: "1.2.6", date: "2026-12-04", changes: [
            (.fixed, "Icon-only buttons again; assistants' back and forward restored.")
        ]),
        Release(version: "1.2.5", date: "2026-12-04", changes: [
            (.design, "Labels next to the assistant toolbar icons (undone in 1.2.6).")
        ]),
        Release(version: "1.2.4", date: "2026-12-04", changes: [
            (.new, "Sends the actual file to the assistants; aliases as folders; iCloud Drive in Locations.")
        ]),
        Release(version: "1.2.3", date: "2026-12-04", changes: [
            (.fixed, "Space bar fixed; back and forward in Locations; bookmarks with favicons.")
        ]),
        Release(version: "1.2.2", date: "2026-12-04", changes: [
            (.new, "Quick Look with the Space bar.")
        ]),
        Release(version: "1.2.1", date: "2026-12-04", changes: [
            (.fixed, "Native Quick Look; Google Drive icons; at most 2 pages loaded to save memory.")
        ]),
        Release(version: "1.2.0", date: "2026-12-04", changes: [
            (.new, "Switching accounts without a new window; bookmarks with import and export.")
        ]),
        Release(version: "1.1.4", date: "2026-12-04", changes: [
            (.fixed, "OneDrive opens straight on its sign-in page.")
        ]),
        Release(version: "1.1.3", date: "2026-12-04", changes: [
            (.new, "The Finder's four views; Spotlight no longer freezes; Dropbox, OneDrive and MEGA icons.")
        ]),
        Release(version: "1.1.2", date: "2026-12-04", changes: [
            (.build, "Build fix (file error type, Spotlight scope).")
        ]),
        Release(version: "1.1.1", date: "2026-12-04", changes: [
            (.build, "Build fix (String + Substring, Quick Look).")
        ]),
        Release(version: "1.1.0", date: "2026-12-04", changes: [
            (.new, "Locations with Finder actions, Quick Look and Spotlight; Browser tabs (⌘T/⌘W); Dropbox; tabbed Settings.")
        ]),
        Release(version: "1.0.9", date: "2026-12-04", changes: [
            (.fixed, "Chrome identity and the option to open Gemini in the browser.")
        ]),
        Release(version: "1.0.8", date: "2026-12-04", changes: [
            (.fixed, "Firefox identity for Gemini and detection of Google's block page.")
        ]),
        Release(version: "1.0.7", date: "2026-12-04", changes: [
            (.fixed, "Sign-in pop-up crash fixed; passwords in the Keychain (⌥⌘P); error log.")
        ]),
        Release(version: "1.0.6", date: "2026-12-04", changes: [
            (.design, "Official app icon and logo.")
        ]),
        Release(version: "1.0.5", date: "2026-12-04", changes: [
            (.new, "Locations, Cloud, Browser and Social; section order; drag and drop.")
        ]),
        Release(version: "1.0.4", date: "2026-12-04", changes: [
            (.new, "Sidebar with iMax AI's, Pin (⌘D), Locations and Cloud.")
        ]),
        Release(version: "1.0.3", date: "2026-12-04", changes: [
            (.design, "Trademark notice in About and Help.")
        ]),
        Release(version: "1.0.2", date: "2026-12-04", changes: [
            (.design, "Assistant icons in light, dark and color.")
        ]),
        Release(version: "1.0.1", date: "2026-12-04", changes: [
            (.new, "Named iMax IA; dark mode; About and Help; error panel.")
        ]),
        Release(version: "1.0", date: "2026-12-02", changes: [
            (.new, "First version: ChatGPT, Claude, Gemini and Grok in one window.")
        ])
    ]
}

struct WhatsNewView: View {
    @State private var selection: String? = ReleaseNotes.all.first?.version

    private var current: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    var body: some View {
        NavigationSplitView {
            List(ReleaseNotes.all, selection: $selection) { release in
                HStack {
                    Text(release.version)
                        .font(.body.monospacedDigit())
                    Spacer()
                    if release.version == current {
                        Text("Installed")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tag(release.version)
            }
            .navigationSplitViewColumnWidth(min: 130, ideal: 150, max: 190)
        } detail: {
            if let release = ReleaseNotes.all.first(where: { $0.version == selection }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Version %@", release.version))
                                .font(.title2.weight(.semibold))
                            Text(release.date)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Array(release.changes.enumerated()), id: \.offset) { _, change in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(L(change.0.rawValue))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(change.0.color)
                                    .frame(width: 60, alignment: .leading)
                                Text(L(change.1))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                }
            }
        }
        .frame(width: 680, height: 460)
    }
}
