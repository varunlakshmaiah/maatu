import AppKit
import SwiftUI

/// The inland letter card: letter-blue paper, printed navy ink, one postage red for the live microphone.
/// Colours resolve per appearance at draw time, so light and dark follow the system without an asset catalog.
enum Ink {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        func color(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? color(dark) : color(light)
        })
    }

    /// Window ground: the card's pale blue paper, or postal-ink navy at night.
    static let paper = dynamic(0xDCE7F2, 0x0F1A2B)
    /// Grouped sections and rows sit on a lighter sheet of the same paper.
    static let sheet = dynamic(0xEDF3F9, 0x18263D)
    /// Sidebar and toolbar layer, one step darker than the ground.
    static let rail = dynamic(0xCFDDEB, 0x0B1422)
    /// Printed rules and separators.
    static let rule = dynamic(0xB4C6DA, 0x2A3D5A)

    /// Primary text.
    static let text = dynamic(0x14243D, 0xE1EAF5)
    /// Secondary text: 5:1 or better on paper and sheet in both appearances.
    static let secondary = dynamic(0x45597A, 0x9FB3CD)

    /// Every control's tint: the stationery's printed blue.
    static let tint = dynamic(0x1F4E9C, 0x8EB4F2)
    /// The live microphone, and nothing else.
    static let live = dynamic(0xC41E2E, 0xFF5A62)
    /// A delivery that failed and is waiting to be retried or discarded.
    static let held = dynamic(0x9A5512, 0xE7A55A)
    /// Postmark ink.
    static let stamp = dynamic(0x24396E, 0xA9C2EC)

    /// The floating indicator is the same in both appearances: it sits over any app, so it is always printed ink.
    static let pill = Color(red: 0x12 / 255, green: 0x1F / 255, blue: 0x35 / 255)
    static let pillText = Color(red: 0xE6 / 255, green: 0xEE / 255, blue: 0xF8 / 255)
    static let pillSecondary = Color(red: 0xA6 / 255, green: 0xB9 / 255, blue: 0xD3 / 255)
    static let pillLive = Color(red: 0xF0 / 255, green: 0x3E / 255, blue: 0x4A / 255)
    static let pillHeld = Color(red: 0xE7 / 255, green: 0xA5 / 255, blue: 0x5A / 255)
}

/// ಮಾತು Maatu. The Kannada word is the name; the Latin spelling is how it is said.
struct Wordmark: View {
    var size: CGFloat = 17

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.35) {
            Text("ಮಾತು").font(.system(size: size * 1.18, weight: .semibold))
            Text("Maatu").font(.system(size: size, weight: .semibold))
        }
        .foregroundStyle(Ink.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Maatu")
    }
}

/// The signature: a double-ring postmark with the destination on the upper arc and the time in the middle.
/// Stamped when a dictation is delivered, and printed on every history row.
/// Below 50 pt the arcs would be unreadable, so a small postmark carries only the rings and the time.
struct Postmark: View {
    let destination: String
    let date: Date
    var size: CGFloat = 40
    var color: Color = Ink.stamp
    /// The lower arc: the language, or the date when nothing better is known.
    var caption: String?
    /// Rings only: the empty slot where a postmark will be, before anything has been delivered.
    var blank = false

    private var showsArcs: Bool { size >= 50 }
    private var time: String { date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
    private var lower: String { (caption ?? date.formatted(.dateTime.day().month(.abbreviated))).uppercased() }

    var body: some View {
        ZStack {
            Circle().strokeBorder(color, lineWidth: max(1.2, size * 0.032))
            Circle().inset(by: size * (showsArcs ? 0.2 : 0.12)).stroke(color, lineWidth: max(0.7, size * 0.014))
            if showsArcs && !blank {
                ArcText(text: String(destination.uppercased().prefix(16)), radius: size * 0.39, fontSize: size * 0.12, color: color, top: true)
                ArcText(text: String(lower.prefix(16)), radius: size * 0.39, fontSize: size * 0.11, color: color, top: false)
            }
            if !blank {
                Text(time)
                    .font(.system(size: size * (showsArcs ? 0.19 : 0.27), weight: .bold).width(.condensed).monospacedDigit())
                    .foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-7))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(blank ? "" : "Delivered to \(destination) at \(time)")
        .accessibilityHidden(blank)
    }
}

/// Text set around part of a circle, one character at a time, reading left to right on both arcs.
private struct ArcText: View {
    let text: String
    let radius: CGFloat
    let fontSize: CGFloat
    let color: Color
    let top: Bool

    var body: some View {
        let characters = Array(text)
        // Advance per character from its rough width (condensed caps ~0.62 em), capped so long names fit in 160 degrees.
        let natural = Double(fontSize * 0.68 / radius) * 180 / .pi
        let step = min(natural, 160.0 / Double(max(1, characters.count)))
        ZStack {
            ForEach(characters.indices, id: \.self) { index in
                // Measured from the arc's centre: negative is left of it, on both arcs.
                let offset = (Double(index) - Double(characters.count - 1) / 2) * step
                Text(String(characters[index]))
                    .font(.system(size: fontSize, weight: .semibold).width(.condensed))
                    .foregroundStyle(color)
                    .offset(y: top ? -radius : radius)
                    // Over the top a clockwise turn moves right; under the bottom it moves left, so the lower arc turns the other way.
                    .rotationEffect(.degrees(top ? offset : -offset))
            }
        }
        .frame(width: radius * 2, height: radius * 2)
    }
}

/// Paper ground for a window or panel, with the system's own controls drawn over it.
struct PaperBackground: ViewModifier {
    func body(content: Content) -> some View {
        content.background(Ink.paper).tint(Ink.tint)
    }
}

extension View {
    func paper() -> some View { modifier(PaperBackground()) }
}

/// A grouped Form drawn on paper: native rows, the window's ground showing between sections.
struct PaperForm<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .paper()
    }
}

/// Small print below a control: what it does, in the product's own words.
struct Note: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        // No fixedSize here: inside a split view's detail column it reports a one-word-wide height and inflates the window.
        Text(text).font(.callout).foregroundStyle(Ink.secondary)
    }
}

/// Status line with a small coloured dot: ready, needs setup, held.
struct StatusLine: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(text).font(.callout).foregroundStyle(Ink.secondary)
        }
    }
}

/// What a dictation key is called on the keyboard, for hints.
extension HotKey {
    var symbol: String {
        switch self {
        case .none: ""
        case .rightOption: "Right ⌥"
        case .rightCommand: "Right ⌘"
        case .rightShift: "Right ⇧"
        case .fn: "fn"
        }
    }

    static var dictate: HotKey { HotKey(rawValue: UserDefaults.standard.integer(forKey: "dictateKey")) ?? .rightOption }
    static var command: HotKey { HotKey(rawValue: UserDefaults.standard.integer(forKey: "commandKey")) ?? .none }
}
