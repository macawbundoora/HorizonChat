import SwiftUI

enum HorizonColor {
    static let navy = Color(red: 0.04, green: 0.10, blue: 0.18)
    static let yellow = Color(red: 1.0, green: 0.80, blue: 0.0)
    static let bubble = Color(red: 17.0 / 255.0, green: 34.0 / 255.0, blue: 64.0 / 255.0)
    static let emerald = Color(red: 46.0 / 255.0, green: 204.0 / 255.0, blue: 113.0 / 255.0)
    static let electric = Color(red: 59.0 / 255.0, green: 130.0 / 255.0, blue: 246.0 / 255.0)
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
