import AppKit
import FoxkeeperCore
import SwiftUI

/// The icon's colours: a night-blue den and warm white. Strong colour only ever marks a profile, or something that
/// needs attention.
enum Theme {
    static let den = pair(0xF8F9FB, 0x17212F)
    static let burrow = pair(0xEAEEF3, 0x202C3D)
    static let ledge = pair(0xD9E0E9, 0x2B394D)
    static let panel = pair(0xF1F4F7, 0x1B2636)
    static let ink = pair(0x17212F, 0xF4EFE3)
    static let dusk = pair(0x58677B, 0x93A1B5)
    static let rose = pair(0xB92843, 0xF0768A)
    static let line = Color.primary.opacity(0.1)

    static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? ns(dark) : ns(light) })
    }
    private static func ns(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 0xff) / 255, green: CGFloat(v >> 8 & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
}

/// How a profile looks in Foxkeeper. Firefox's avatars and theme colours can be the same in several profiles.
struct ProfileLook: Equatable {
    var letter: String
    var fill: Color
    /// Readable as text on the window's background.
    var text: Color

    init(name: String, index: Int) {
        let colors: [(UInt32, UInt32)] = [(0x9A5B00, 0xF2A33C), (0x0F766C, 0x62BDB2), (0x6B46C1, 0xB9A0F0), (0x1D63B8, 0x7FB4F2), (0x55700F, 0xB5CE6B), (0x8A5A34, 0xD9B79A)]
        let c = colors[index % colors.count]
        letter = String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
        fill = Theme.pair(c.0, c.1)
        text = fill
    }
}

struct Avatar: View {
    let look: ProfileLook
    var size: CGFloat = 26
    /// Dashed: the profile hasn't started with the current settings yet.
    var isWaiting = false

    var body: some View {
        Text(look.letter).font(.system(size: size * 0.48, weight: .bold)).foregroundStyle(isWaiting ? look.fill : Theme.den)
            .frame(width: size, height: size)
            .background { if isWaiting { Circle().inset(by: 0.75).stroke(look.fill, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5])) } else { Circle().fill(look.fill) } }
            .accessibilityHidden(true)
    }
}

struct SwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(configuration.isOn ? Theme.ink : Theme.ledge).frame(width: 36, height: 21)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) { Circle().fill(configuration.isOn ? Theme.den : Theme.dusk).padding(3) }
                .animation(.easeOut(duration: 0.12), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct PillStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: prominent ? .semibold : .medium)).foregroundStyle(prominent ? Theme.den : Theme.ink)
            .padding(.horizontal, 12).padding(.vertical, 6).background(prominent ? Theme.ink : Theme.ledge, in: .capsule)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1).contentShape(.capsule)
    }
}
