import Foundation

enum TextFillMode: String, Codable, Sendable, CaseIterable {
    case color
    case footage
    case footageReveal
    case inverted

    static let defaultFootageMatteColor = TextStyle.RGBA(r: 0, g: 0, b: 0, a: 1)

    var usesFootage: Bool {
        self == .footage || self == .footageReveal
    }

    var displayName: String {
        switch self {
        case .color: L10n.key("Color")
        case .footage: L10n.key("Footage")
        case .footageReveal: L10n.key("Footage Reveal")
        case .inverted: L10n.key("Inverted")
        }
    }
}

extension Clip {
    mutating func setTextFillMode(
        _ mode: TextFillMode,
        footageMatteColor: TextStyle.RGBA? = nil
    ) {
        if mode.usesFootage, textFillMode?.usesFootage != true {
            var style = textStyle ?? TextStyle()
            style.color = footageMatteColor ?? TextFillMode.defaultFootageMatteColor
            textStyle = style
        }
        textFillMode = mode == .color ? nil : mode
    }
}
