import Foundation

/// Which reflection surface the app presents (0018). The conversational chat is the
/// new default; the original two-zone `ReflectionView` is kept for fallback /
/// side-by-side comparison and can be forced in DEBUG with `-legacyReflection`.
enum ReflectionExperience {
    case chat       // the conversational surface (default)
    case classic    // the original two-zone reflection screen

    static var current: ReflectionExperience {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-legacyReflection") { return .classic }
        #endif
        return .chat
    }
}
