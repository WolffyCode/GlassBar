import CoreGraphics
import Foundation

/// Decides from window list samples, taken one after another once the drag's button is up, when a moved item
/// is in place. The menu bar reorders items when the drag ends, so the item showing where it was asked to be in
/// two samples in a row means the drop has been taken; its slide into place may still be running, which no
/// longer matters to what comes next.
public struct PlacementWatch: Sendable {
    public static let consecutiveSamples = 2

    private var placedSamples = 0

    public init() {}

    /// Feeds whether one sample shows the item in place; returns true once it counts as placed.
    public mutating func sample(isPlaced: Bool) -> Bool {
        placedSamples = isPlaced ? placedSamples + 1 : 0
        return placedSamples >= Self.consecutiveSamples
    }
}

/// Whether a status item's window is still held by a drag. Held, it sits below the top of its row, as far down
/// as the drag has taken it; at rest it sits at the top. Only windows the caller knows to be status items, and of
/// the row's height, are asked about: other windows on the status level, such as a weather app's tall hidden
/// panel, may sit anywhere.
public enum DragHold {
    private static let heightTolerance: CGFloat = 2

    public static func isHeld(_ window: CGRect, rowMinY: CGFloat, rowHeight: CGFloat) -> Bool {
        let drop = window.minY - rowMinY
        let isItemSized = abs(window.height - rowHeight) <= heightTolerance
        return isItemSized && drop > 0.5 && drop <= rowHeight + 1
    }
}

/// Decides from samples whether windows have stopped moving. The menu bar slides items in steps that can be
/// 70 ms apart near the end of a slide, so two equal samples a few milliseconds apart mean nothing; only frames
/// that have not changed for longer than any such step count as at rest.
public struct StillnessWatch: Sendable {
    public static let stillDuration: TimeInterval = 0.12

    private var lastFrames: [CGRect]?
    private var unchangedSince: TimeInterval = 0

    public init() {}

    /// Feeds one sample taken at `time`; returns whether the frames have been unchanged long enough.
    public mutating func sample(_ frames: [CGRect], at time: TimeInterval) -> Bool {
        guard frames == lastFrames else {
            lastFrames = frames
            unchangedSince = time
            return false
        }
        return time - unchangedSince >= Self.stillDuration - 1e-9
    }
}
