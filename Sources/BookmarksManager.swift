import AppKit
import SwiftUI

/// Edit, reorder, import and export the Safari section's bookmarks.
struct BookmarksManager: View {
    var open: (URL) -> Void

    @ObservedObject private var store = BookmarkStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selection: UUID?
    @State private var renameText = ""
    @State private var renaming: Bookmark?
    @State private var note = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Bookmarks").font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)

            Divider()

            if store.items.isEmpty {
                Text("Nothing saved yet. The star in the toolbar bookmarks the page you're on.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(30)
            } else {
                List(selection: $selection) {
                    ForEach(Array(store.items.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 10) {
                            Image(systemName: "globe").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).lineLimit(1)
                                Text(item.url.absoluteString)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button { store.move(item.id, by: -1) } label: { Image(systemName: "chevron.up") }
                                .buttonStyle(.borderless)
                                .disabled(index == 0)
                            Button { store.move(item.id, by: 1) } label: { Image(systemName: "chevron.down") }
                                .buttonStyle(.borderless)
                                .disabled(index == store.items.count - 1)
                        }
                        .padding(.vertical, 2)
                        .tag(item.id)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { open(item.url) }
                        .contextMenu {
                            Button("Open") { open(item.url) }
                            Button("Rename…") { renameText = item.title; renaming = item }
                            Button("Copy Link") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.url.absoluteString, forType: .string)
                            }
                            Divider()
                            Button("Remove") { store.remove(id: item.id) }
                        }
                    }
                    .onMove { store.move(from: $0, to: $1) }
                }
                .listStyle(.inset)
            }

            Divider()

            HStack(spacing: 10) {
                Button("Import…") { store.importWithPanel { note = $0 } }
                Button("Export…") { store.exportWithPanel { note = $0 } }
                Button("Remove") {
                    if let selection { store.remove(id: selection) }
                }
                .disabled(selection == nil)
                Spacer()
                Text(note.isEmpty ? L("%lld bookmarks", store.items.count) : note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(12)
        }
        .frame(width: 580, height: 420)
        .sheet(item: $renaming) { item in
            VStack(alignment: .leading, spacing: 14) {
                Text("Rename bookmark").font(.headline)
                TextField("Title", text: $renameText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 320)
                HStack {
                    Spacer()
                    Button("Cancel") { renaming = nil }
                    Button("Save") {
                        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { store.rename(id: item.id, to: trimmed) }
                        renaming = nil
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
    }
}
