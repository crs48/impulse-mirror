import Foundation

#if DEBUG
/// Where a DEBUG build is allowed to be pointed somewhere else (0061).
///
/// Two base URLs are redirectable by the harnesses — the desk and OpenRouter —
/// and each is now readable from a launch argument *or* an environment
/// variable. The pair exists because the two harnesses drive the app
/// differently and only one of them can pass arguments:
///
/// | Harness | Drives the app with | Channel |
/// | --- | --- | --- |
/// | `verify-weekly-review.sh` (0056) | `simctl launch -previewProvisionedReview` | launch arguments |
/// | `verify-paid-loop.sh` (0061) | `xcodebuild test -only-testing:…/PaidLoopTests` | environment |
///
/// The second is forced: a purchase needs `SKTestSession`, `SKTestSession` needs
/// a test process, and a test process gets an environment rather than an
/// argument vector.
///
/// Factored into one type rather than duplicated at both call sites so that the
/// **precedence** — argument beats environment, both beat the shipping default —
/// is stated once and cannot drift between them.
///
/// Compiled out of Release entirely. That is the whole security property: a
/// shipping build must not be steerable to another server by anything,
/// including itself, because that would be a way to make the app send a user's
/// reflections somewhere they did not choose.
enum DebugOverride {
    static func url(argument: String, environment: String) -> URL? {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: argument), args.indices.contains(i + 1),
           let override = URL(string: args[i + 1]) {
            return override
        }
        if let raw = ProcessInfo.processInfo.environment[environment],
           !raw.isEmpty, let override = URL(string: raw) {
            return override
        }
        return nil
    }
}
#endif
