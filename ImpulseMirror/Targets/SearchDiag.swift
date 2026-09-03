#if DEBUG
/// Throwaway console instrumentation (0088 investigation) — NOT for commit.
/// Prints real wall-clock timing around the actual search interaction on a
/// real device, because the perf-test harness runs in a simulator process
/// and has not reproduced whatever is actually slow. Delete once the cause
/// is found.
import Foundation
enum SearchDiag {
    static var last = CFAbsoluteTimeGetCurrent()
    static func log(_ label: String) {
        let now = CFAbsoluteTimeGetCurrent()
        print(String(format: "[search-diag] %@  (+%.1fms since last)", label, (now - last) * 1000))
        last = now
    }
}
#endif
