import FoxkeeperCore
import SwiftUI

struct StylingPage: View {
    @Environment(AppModel.self) private var model
    let snapshot: Snapshot

    private var isShared: Bool { !snapshot.sharedStyling.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if isShared {
                Text("These files change how Firefox looks in every profile that uses them. After you edit one, Foxkeeper offers to apply it.").foregroundStyle(Theme.dusk)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(snapshot.sharedStyling.files.keys.sorted().prefix(12), id: \.self) { Text($0).font(.system(size: 12.5, design: .monospaced)).textSelection(.enabled) }
                    let more = snapshot.sharedStyling.files.count - 12
                    if more > 0 { Text("and \(more) more").foregroundStyle(Theme.dusk) }
                }
                Button("Open the Folder") { NSWorkspace.shared.open(model.paths.sharedStyling) }.help(model.paths.sharedStyling.path)
            } else if snapshot.profiles.contains(where: { !$0.stylingFiles.isEmpty }) {
                Text("Every profile has its own styling. Pick one whose styling everyone should use.").foregroundStyle(Theme.dusk)
            } else {
                Text("None of your profiles has custom styling. If you put a userChrome.css file in a profile's chrome folder, you can share it from here.").foregroundStyle(Theme.dusk)
            }
            Divider()
            ForEach(snapshot.profiles) { p in
                HStack {
                    Avatar(look: model.look(p.id), size: 22)
                    Text(p.profile.name).frame(width: 160, alignment: .leading)
                    if let t = note(p) { Text(t).foregroundStyle(Theme.dusk).fixedSize(horizontal: false, vertical: true) }
                    Spacer()
                    if !p.stylingFiles.isEmpty, [.notManaged, .own, .different].contains(p.styling) {
                        Button("Share with Everyone") { model.perform { try $0.importStyling(from: p.profile) } }
                    }
                    if isShared { source(p) }
                }
            }
            if isShared { Text("Switching is safe: Foxkeeper keeps a profile's own styling, so you can go back to it.").font(.system(size: 12.5)).foregroundStyle(Theme.dusk) }
        }
        .fixedSize(horizontal: false, vertical: true).font(.system(size: 13.5)).buttonStyle(PillStyle())
    }

    private func source(_ p: ProfileSnapshot) -> some View {
        let now: Styling.Choice = [.own, .different].contains(p.styling) ? .own : p.stylingChoice ?? .shared
        return Picker("Styling for \(p.profile.name)", selection: Binding(get: { now }, set: { c in model.perform { try $0.useStyling(c, in: p.profile) } })) {
            Text("Same as everyone").tag(Styling.Choice.shared)
            if now == .own || p.hasSavedStyling { Text("Its own").tag(Styling.Choice.own) }
            Text("None").tag(Styling.Choice.none)
        }
        .labelsHidden().pickerStyle(.menu).fixedSize()
    }

    /// Only what the menu doesn't say.
    private func note(_ p: ProfileSnapshot) -> String? {
        switch p.styling {
        case .notManaged: return p.stylingFiles.isEmpty ? "No styling" : "Has its own styling"
        case .notApplied: return "Not applied yet"
        case .waiting: return "After a restart"
        case .different where p.stylingChoice == .shared: return "Edited in this profile"
        default: return !p.stylingFiles.isEmpty && !p.loadsStyling ? "Turned off in its settings" : nil
        }
    }
}
