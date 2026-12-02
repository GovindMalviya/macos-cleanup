// Native macOS checkbox picker for cleanup candidates.
// Reads /tmp/macos-cleanup-candidates.tsv, writes chosen paths to
// /tmp/macos-cleanup-selected.txt. Deletes nothing itself.

import AppKit
import SwiftUI

let TSV = "/tmp/macos-cleanup-candidates.tsv"
let OUT = "/tmp/macos-cleanup-selected.txt"
let HOME = NSHomeDirectory()

struct Item: Identifiable {
    let id = UUID()
    let mb: Int
    let path: String
    let why: String
    let cls: String      // cache | orphan | ask
    let restore: String  // command that brings it back, or "-"
    let lastUsed: String // "used today" / "not used 240d" - the usage evidence
    var on: Bool
    var risky: Bool { cls == "ask" }
    var needsRestore: Bool { restore != "-" && !restore.isEmpty }
    var short: String { path.hasPrefix(HOME) ? "~" + path.dropFirst(HOME.count) : path }
    var isPkg: Bool { cls == "pkg" }
    var fate: String { cls == "pkg" ? "uninstalled" : cls == "cache" ? "deleted" : "Trash" }
    var isBundle: Bool { cls == "manifest" }
}

func human(_ mb: Int) -> String {
    mb >= 1024 ? String(format: "%.1f GB", Double(mb) / 1024.0) : "\(mb) MB"
}

func load() -> [Item] {
    guard let raw = try? String(contentsOfFile: TSV, encoding: .utf8) else { return [] }
    return raw.split(separator: "\n").compactMap { line in
        let f = line.components(separatedBy: "\t")
        guard f.count >= 4, let mb = Int(f[0]) else { return nil }
        let cls = f[3]
        // class "ask" means you may still need it - never pre-checked.
        return Item(mb: mb, path: f[1], why: f[2], cls: cls,
                    restore: f.count > 4 ? f[4] : "-",
                    lastUsed: f.count > 5 ? f[5] : "unknown",
                    // "pkg" rows are an uninstall, not a Trash move: opt-in too.
                    on: cls != "ask" && cls != "pkg")
    }.sorted { $0.mb > $1.mb }
}

final class Model: ObservableObject {
    @Published var items: [Item] = load()
    var selected: [Item] { items.filter(\.on) }
    var selMB: Int { selected.reduce(0) { $0 + $1.mb } }
    var totalMB: Int { items.reduce(0) { $0 + $1.mb } }
    // Select All never ticks a risky row; those are opt-in one at a time.
    func setAll(_ v: Bool) {
        for i in items.indices { items[i].on = v && !items[i].risky && !items[i].isPkg }
    }
    func save() {
        let body = selected.map(\.path).joined(separator: "\n")
        try? (body + (body.isEmpty ? "" : "\n")).write(toFile: OUT, atomically: true, encoding: .utf8)
        FileHandle.standardError.write("\(selected.count) selected -> \(OUT)\n".data(using: .utf8)!)
    }
}

struct ContentView: View {
    @ObservedObject var m: Model

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("macOS Cleanup").font(.system(size: 16, weight: .semibold))
                    Text("\(m.items.count) items found · \(human(m.totalMB)) total")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Caches are deleted outright. Everything else goes to the Trash, so you can put it back.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Select All") { m.setAll(true) }
                Button("None") { m.setAll(false) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)

            Divider()

            List {
                ForEach($m.items) { $it in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Toggle("", isOn: $it.on).labelsHidden()
                        Text(human(it.mb))
                            .font(.system(.body, design: .monospaced)).bold()
                            .frame(width: 72, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(it.isBundle ? "Leftovers from uninstalled apps" : it.short)
                                .font(.system(size: 12, design: it.isBundle ? .default : .monospaced))
                                .lineLimit(1).truncationMode(.middle)
                            Text(it.needsRestore ? "\(it.why) · restore: \(it.restore)" : it.why)
                                .font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.tail)
                        }
                        Spacer(minLength: 0)
                        if it.isBundle {
                            Text("\(it.why.prefix(3).trimmingCharacters(in: .whitespaces)) FILES")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.blue, in: Capsule())
                                .help("Leftovers matched by bundle identifier")
                        }
                        if it.needsRestore {
                            Text("MANUAL REINSTALL")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(Color.purple, in: Capsule())
                                .help("Does not come back on its own: \(it.restore)")
                        }
                        Text(it.lastUsed)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(it.lastUsed.hasPrefix("not used") ? .green : .orange)
                            .help("How long since anything inside changed")
                        Text(it.fate)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                        if it.risky {
                            Text("CHECK BEFORE TICKING")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.red, in: Capsule())
                        }
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                    // Risky rows require clicking the checkbox itself, so a
                    // stray click on the row cannot arm a destructive removal.
                    .onTapGesture { if !it.risky { it.on.toggle() } }
                    .listRowBackground(it.risky ? Color.orange.opacity(0.10) : Color.clear)
                }
            }

            Divider()

            HStack {
                Text(m.selected.isEmpty
                     ? "Nothing selected — closing will change nothing"
                     : "\(m.selected.count) selected · \(human(m.selMB)) to free")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(m.selected.isEmpty ? .secondary : .primary)
                Spacer()
                // ONE button, always enabled. With nothing ticked it just closes
                // cleanly — never leave the user with Cancel as their only move.
                Button(m.selected.isEmpty
                       ? "Done"
                       : "Remove \(m.selected.count) Item\(m.selected.count == 1 ? "" : "s") · \(human(m.selMB))") {
                    let risky = m.selected.filter(\.risky)
                    if !risky.isEmpty {
                        let a = NSAlert()
                        a.alertStyle = .critical
                        a.messageText = "Some of these need checking first"
                        a.informativeText = risky.map { i -> String in
                            var t = "• \(i.short)\n   \(i.why)"
                            if i.needsRestore { t += "\n   Restore with: \(i.restore)" }
                            return t
                        }.joined(separator: "\n\n")
                            + "\n\nThese go to the Trash, so they are recoverable."
                        a.addButton(withTitle: "Cancel")
                        a.addButton(withTitle: "Delete Anyway")
                        if a.runModal() != .alertSecondButtonReturn { return }
                    }
                    m.save()
                    NSApp.terminate(nil)
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .frame(minWidth: 760, minHeight: 520)
    }
}

// Quit when the window closes, so the calling shell script resumes.
final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
}

let model = Model()
if model.items.isEmpty {
    FileHandle.standardError.write("No candidates found.\n".data(using: .utf8)!)
    exit(0)
}

let app = NSApplication.shared
let delegate = Delegate()
app.delegate = delegate
app.setActivationPolicy(.regular)

let win = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 820, height: 560),
    styleMask: [.titled, .closable, .miniaturizable, .resizable],
    backing: .buffered, defer: false)
win.title = "macOS Cleanup"
win.contentView = NSHostingView(rootView: ContentView(m: model))
win.center()
win.makeKeyAndOrderFront(nil)

app.activate(ignoringOtherApps: true)
app.run()
