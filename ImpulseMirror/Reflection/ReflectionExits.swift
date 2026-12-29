import Foundation

/// The reflection screen's ways out (0094): the button under the question,
/// what the confirmation offers, and when walking away closes it all.
///
/// The screen has no close button, so these answers are the only thing that
/// keeps anyone from being stuck on it. They are plain values, apart from the
/// view, so that `ReflectionExitsTests` can walk every state there is.
struct ReflectionExits: Equatable {

    /// What the question is about, which decides what "out" means.
    enum Occasion: CaseIterable {
        /// They were opening an app, and we can open it for them.
        case opening
        /// They reached for something we have no way to open.
        case noAddress
        /// "Write a Reflection": they came to write, not to go anywhere.
        case journal
        /// They just left the app (0087).
        case afterClosing

        /// Whether a live reach is being asked about. The confirmation counts
        /// it, and leaving it arms the cooldown, so that slipping into the app
        /// moments later reads as this same reach. The other two have no reach
        /// to shield: arming the window for them would swallow a real one.
        var isReach: Bool { self == .opening || self == .noAddress }
    }

    var occasion: Occasion
    /// They came from this app's mirror. It is still underneath, and a link to
    /// it would push a second copy on top of the first.
    var startedFromMirror = false

    /// The answer field is up: typing, words in it, or the drawer open.
    var showsField = false
    var isRecording = false
    var isTranscribing = false
    /// The words are taking long enough that somebody is waiting for them.
    var isSlow = false
    var isSaved = false
    var openFailed = false

    /// Words in the field, or a button answered in the drawer.
    var hasAnswer = false
    /// The scene has been active since the question appeared.
    var wasSeen = false
    /// iOS is opening the app for us and has not said how that went.
    var isOpeningApp = false

    // MARK: Under the question

    /// The bottom slot. Every case stands the same height, so nothing above it
    /// moves when a recording begins.
    enum Action: Hashable {
        case skipAndOpen
        case skip
        case cancel
        /// Inert while the microphone is on, rather than gone.
        case save(enabled: Bool)
        /// The confirmation's two endings. Here they are for not waiting any
        /// longer: the words follow when they come.
        case open
        case done
        /// Nothing yet: a recording, which its own disc ends, or its words on
        /// their way.
        case blank

        func title(app: String) -> String {
            switch self {
            case .skipAndOpen: return "Skip & Open \(app)"
            case .skip:        return "Skip"
            case .cancel:      return "Cancel"
            case .save:        return "Save Reflection"
            case .open:        return "Open \(app)"
            case .done:        return "Done"
            case .blank:       return ""
            }
        }
    }

    var action: Action {
        // Not from the first moment: words normally land in a second or two,
        // and a button that came and went with them would be pressed by
        // somebody aiming for Save.
        if isTranscribing { return isSlow ? ending : .blank }
        if showsField { return .save(enabled: !isRecording) }
        if isRecording { return .blank }
        switch occasion {
        case .opening:                  return .skipAndOpen
        case .noAddress, .afterClosing: return .skip
        case .journal:                  return .cancel
        }
    }

    /// Whether a tap on the empty part of the screen starts typing.
    var typesOnTap: Bool {
        !isSaved && !showsField && !isRecording && !isTranscribing
    }

    // MARK: On the confirmation

    /// Whether the headline counts today's reaches. A reach asked about just
    /// before midnight and answered just after it is not one of them, and
    /// there may be no others.
    func counts(reachesToday: Int) -> Bool { occasion.isReach && reachesToday > 0 }

    /// The last button goes on to the app, or it is Done: there is nothing to
    /// open, they were not going there, or it just failed to open.
    var ending: Action { occasion == .opening && !openFailed ? .open : .done }

    /// The link beside it. Without that, the only way back into Impulse Mirror
    /// would be through the app they reached for.
    var offersMirror: Bool { !startedFromMirror }

    // MARK: Walking away

    /// Whether going to the background closes the screen.
    ///
    /// Swiping up is how you decide not to go on, so an untouched question
    /// must not still be standing the next time they open Impulse Mirror: its
    /// only way out would be the app they walked away from. A saved one has
    /// said all it had to. Anything they typed, spoke or chose stays.
    ///
    /// Two backgrounds are not somebody leaving. A question can appear while
    /// the scene is still coming forward, so it has to have been seen first.
    /// And opening the app backgrounds us too, when a failure still has a note
    /// to show.
    var closesOnLeaving: Bool {
        guard wasSeen, !isOpeningApp else { return false }
        return isSaved || !(hasAnswer || isRecording || isTranscribing)
    }
}
