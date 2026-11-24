import Foundation

/// Upstream wxShot sends anonymous "still in use" pings to its author's server. FeishuShot sends nothing; this
/// stub only keeps the call sites compiling.
final class SurvivalReporter {
    static let shared = SurvivalReporter()

    private init() {}

    func start() {}

    func count(_ feature: String) {}

    /// Install-age checkpoint logic kept for the unit tests.
    static func dueCheckpoint(ageDays: Int, lastSent: Int) -> Int? {
        let checkpoints = [0, 1, 2, 3, 7, 14, 30]
        let due = ageDays <= 30 ? checkpoints.last(where: { $0 <= ageDays }) : (ageDays / 30) * 30
        guard let due, due > lastSent else { return nil }
        return due
    }
}
