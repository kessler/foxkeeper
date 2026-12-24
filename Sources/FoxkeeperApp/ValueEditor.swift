import FoxkeeperCore
import SwiftUI

/// Edits a value of a known type, or picks the type for a new one.
struct ValueEditor: View {
    enum Kind: String, CaseIterable, Identifiable {
        case bool = "true/false", int = "number", string = "text"
        var id: Self { self }
        init(_ v: PrefValue) {
            switch v { case .bool: self = .bool; case .int: self = .int; case .string: self = .string }
        }
    }
    struct Draft: Equatable {
        var kind = Kind.bool
        var bool = true
        var text = ""
        init() {}
        init(_ v: PrefValue?) {
            guard let v else { return }
            kind = Kind(v)
            switch v { case .bool(let b): bool = b; case .int(let i): text = String(i); case .string(let s): text = s }
        }
        /// nil while a number isn't valid yet.
        var value: PrefValue? {
            switch kind {
            case .bool: return .bool(bool)
            case .int: return Int32(text.trimmingCharacters(in: .whitespaces)).map(PrefValue.int)
            case .string: return .string(text)
            }
        }
    }

    @Binding var draft: Draft
    var fixedKind = false

    var body: some View {
        if !fixedKind { Picker("Type", selection: $draft.kind) { ForEach(Kind.allCases) { Text($0.rawValue).tag($0) } } }
        switch draft.kind {
        case .bool: Picker("Value", selection: $draft.bool) { Text("true").tag(true); Text("false").tag(false) }.pickerStyle(.segmented)
        case .int, .string: TextField("Value", text: $draft.text)
        }
        if draft.value == nil { Text("Enter a whole number.").font(.caption).foregroundStyle(.red) }
    }
}

