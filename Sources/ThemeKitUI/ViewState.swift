import SwiftUI

/// SwiftUI's `@State`, spelled so that it builds without Xcode. Write `@ViewState` in place
/// of `@State` in a module that a Homebrew formula builds:
///
///     @ViewState private var hovered = false
///
/// In the macOS 27 SDK the attribute `@State` is a macro, and its plugin (`SwiftUIMacros`)
/// comes with Xcode only. A formula builds from source on a Mac that may have CommandLineTools
/// alone, where `@State` stops the build. An alias names the property wrapper, which is still
/// in the SDK and needs no plugin. The alias cannot be called `State`: the macro wins the name.
///
/// The two differ in when they evaluate the initial value (measured with Xcode 27.2). The
/// wrapper does it in every `init` of the view and keeps the first result, as `@State` does on
/// the older SDKs. The macro does it once, when SwiftUI first shows the view. So an initial
/// value must be cheap and have no side effect, and `Date()` is the time of the `init`.
public typealias ViewState = SwiftUI.State
