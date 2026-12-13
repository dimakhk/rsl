import SwiftUI
import UIKit

enum Palette {
    static let paper = Color.white
    static let ink = Color(red: 18 / 255, green: 18 / 255, blue: 20 / 255)
    static let accent = Color(red: 184 / 255, green: 20 / 255, blue: 42 / 255)
    static let incoming = Color(red: 238 / 255, green: 238 / 255, blue: 241 / 255)
    static let muted = Color(red: 85 / 255, green: 85 / 255, blue: 91 / 255)
    static let grip = Color(red: 170 / 255, green: 170 / 255, blue: 177 / 255)
    static let uiInk = UIColor(red: 18 / 255, green: 18 / 255, blue: 20 / 255, alpha: 1)
}

enum MessageSize: Int, CaseIterable {
    case compact = 17
    case standard = 20
    case large = 24

    var name: String {
        switch self {
        case .compact: return "Маленький"
        case .standard: return "Средний"
        case .large: return "Большой"
        }
    }
}

enum Typeface {
    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body,
                     weight: Font.Weight = .regular) -> Font {
        let omega = weight == .bold ? "OmegaUI-Bold" : (weight == .semibold ? "OmegaUI-DemiBold" : "OmegaUI-Regular")
        if UIFont(name: omega, size: size) != nil { return .custom(omega, size: size, relativeTo: style) }
        return .custom("GolosText-Regular", size: size, relativeTo: style).weight(weight)
    }
}

enum Motion {
    static let soft = Animation.spring(response: 0.4, dampingFraction: 1)
    static let fade = Animation.easeInOut(duration: 0.15)

    static func pick(_ animation: Animation, reduce: Bool) -> Animation {
        reduce ? fade : animation
    }

    static func progress(_ ms: Double, from: Double, to: Double) -> Double {
        min(1, max(0, (ms - from) / (to - from)))
    }

    static func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    static func settle(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    static func panelRise(at ms: Double) -> CGFloat {
        switch ms {
        case 240..<421: return -16 * easeOut(progress(ms, from: 240, to: 421))
        case 421..<660: return -16 * (1 - settle(progress(ms, from: 421, to: 660)))
        case 720..<875: return -9 * easeOut(progress(ms, from: 720, to: 875))
        case 875..<1080: return -9 * (1 - settle(progress(ms, from: 875, to: 1080)))
        default: return 0
        }
    }

    static func verticalDistance(_ delta: CGSize, opening: Bool) -> CGFloat {
        let distance = opening ? -delta.height : delta.height
        guard distance > abs(delta.width) * 1.25 else { return 0 }
        return distance
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed && reduce ? 0.76 : 1)
            .scaleEffect(configuration.isPressed && !reduce ? 0.94 : 1)
            .animation(Motion.pick(Motion.soft, reduce: reduce), value: configuration.isPressed)
    }
}
