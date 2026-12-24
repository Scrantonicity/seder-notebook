import SwiftUI

// The pictures on keys and in menus: the Solar set by 480 Design (CC BY 4.0), as symbols in
// `Assets.xcassets/Icons`, so that they grow with the words beside them. They are called by the
// names the system has for the same things. A name that is not there is the system's own picture.

extension Image {
    init(icon name: String) {
        self = UIImage(named: name) == nil ? Image(systemName: name) : Image(name)
    }
}

extension UIImage {
    static func icon(_ name: String) -> UIImage? { UIImage(named: name) ?? UIImage(systemName: name) }
}

extension Label where Title == Text, Icon == Image {
    init(_ title: some StringProtocol, icon: String) {
        self.init { Text(title) } icon: { Image(icon: icon) }
    }
}

extension Button where Label == SwiftUI.Label<Text, Image> {
    init(_ title: some StringProtocol, icon: String, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) {
        self.init(role: role, action: action) { SwiftUI.Label(title, icon: icon) }
    }
}

extension Menu where Label == SwiftUI.Label<Text, Image> {
    init(_ title: some StringProtocol, icon: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { SwiftUI.Label(title, icon: icon) }
    }
}

extension Toggle where Label == SwiftUI.Label<Text, Image> {
    init(_ title: some StringProtocol, icon: String, isOn: Binding<Bool>) {
        self.init(isOn: isOn) { SwiftUI.Label(title, icon: icon) }
    }
}

extension ContentUnavailableView where Label == SwiftUI.Label<Text, Image>, Description == Text?, Actions == EmptyView {
    init(_ title: some StringProtocol, icon: String, description: Text? = nil) {
        self.init { SwiftUI.Label(title, icon: icon) } description: { description }
    }
}
