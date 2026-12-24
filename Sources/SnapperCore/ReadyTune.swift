import Foundation

/// How long the READY tune's notes last. The BBC counts a SOUND's length in twentieths of a second.
extension SnapperAssets {
    public static let readyTuneUnit = 0.05
    public static let readyTuneLength = readyTuneNotes.reduce(0.0) { $0 + ($1 & 0x02 != 0 ? 2 : 1) * readyTuneUnit }
}
