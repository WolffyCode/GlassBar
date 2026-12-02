import GlassBarCore
import SwiftUI

extension View {
    /// Tells the scroll view around this one where the pointer carrying something is, in global coordinates; nil
    /// when nothing is carried.
    func carriedPointer(_ pointer: CGPoint?) -> some View {
        preference(key: CarriedPointerKey.self, value: pointer)
    }

    /// Makes a scroll view follow what is carried inside it to its top or bottom edge, so that it can be put down
    /// out of sight.
    func scrollsWithCarriedPointer() -> some View {
        modifier(CarryAutoscroll())
    }
}

private struct CarriedPointerKey: PreferenceKey {
    static let defaultValue: CGPoint? = nil

    static func reduce(value: inout CGPoint?, nextValue: () -> CGPoint?) {
        value = value ?? nextValue()
    }
}

private struct ScrollExtent: Equatable {
    let offset: CGFloat
    /// The farthest the content scrolls.
    let limit: CGFloat
}

private struct CarryAutoscroll: ViewModifier {
    private static let edgeScroll = EdgeScroll(margin: 48, fullSpeed: 640)
    private static let stepInterval = Duration.milliseconds(16)

    @State private var position = ScrollPosition()
    @State private var extent = ScrollExtent(offset: 0, limit: 0)
    @State private var viewport = CGRect.zero
    @State private var pointer: CGPoint?

    private var speed: CGFloat {
        guard let pointer else { return 0 }
        return Self.edgeScroll.speed(for: pointer, over: viewport)
    }

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: ScrollExtent.self) { geometry in
                ScrollExtent(offset: geometry.contentOffset.y,
                             limit: max(0, geometry.contentSize.height - geometry.containerSize.height))
            } action: { _, latest in
                extent = latest
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { viewport = $0 }
            .onPreferenceChange(CarriedPointerKey.self) { pointer = $0 }
            .task(id: speed != 0) { await scrollWhileAtAnEdge() }
    }

    /// Steps by the time that passed, since a pointer resting at an edge sends nothing to go by.
    private func scrollWhileAtAnEdge() async {
        let clock = ContinuousClock()
        var offset = extent.offset
        var lastStep = clock.now
        while speed != 0 {
            do {
                try await Task.sleep(for: Self.stepInterval)
            } catch {
                // Cancelled: the pointer has left the edge, or the page is gone.
                return
            }
            let now = clock.now
            let elapsedSeconds = lastStep.duration(to: now) / .seconds(1)
            lastStep = now
            offset = min(max(offset + speed * elapsedSeconds, 0), extent.limit)
            position.scrollTo(y: offset)
        }
    }
}
