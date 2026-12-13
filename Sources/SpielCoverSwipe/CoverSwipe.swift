// Copyright 2026 Ian Spielman
// SPDX-License-Identifier: Apache-2.0
// Licensed under the Apache License, Version 2.0. See LICENSE and NOTICE in the package root.
//
// SpielCoverSwipe: a drop-in carousel with a Cover Flow-style interface for SwiftUI (macOS 14 / iOS 17).
//
//     import SpielCoverSwipe
//
//     CoverSwipe(items, selection: $selectedID, itemSize: CGSize(width: 150, height: 150)) { item in
//         MyTile(item)   // read @Environment(\.isCoverSwipeCentred) to style the centred item
//     }
//     .accessibilityLabel("Album")
//
// Works with any `RandomAccessCollection` of `Identifiable` items and binds the centred item's ID.
// It does not use a scroll view: one scroll offset (in items) drives a per-item 3D transform, and
// taps are hit-tested against those same projected shapes, so tilted side items are clickable.
// It handles tap to centre, drag, fling deceleration, snapping, rubber-band edges, arrow keys,
// VoiceOver adjustment and Reduce Motion, and on the Mac trackpad swipes and the mouse wheel.
// Mostly-vertical swipes are left to any enclosing scroll view. See README.md.
//
// Nick Lockwood's iCarousel (https://github.com/nicklockwood/iCarousel) was referenced when writing
// this. Comments naming iCarousel methods point to the matching part of that code.

import SwiftUI
#if os(macOS)
import AppKit
#endif

// MARK: Public API

/// Appearance and feel. Defaults suit items around 150 pt wide.
public struct CoverSwipeStyle: Sendable {
    /// How far side items turn, as a fraction of 90° (0...1).
    public var tilt: Double
    /// Gap between side items, in item widths (0 or more).
    public var spacing: Double
    /// Viewer distance in points for the perspective. Keep it well above the item width; values
    /// below 1 are treated as 1.
    public var eyeDistance: Double
    /// Item widths moved per item width dragged. Greater than 0.
    public var dragMultiplier: Double
    /// Items further than this from the centre fade out over `fadeRange` items.
    public var visibleRange: Double
    /// Items fade over this many items beyond `visibleRange`; 0 or less cuts them off sharply.
    public var fadeRange: Double
    /// A ring drawn around the centred item, or nil for none.
    public var selectionIndicator: CoverSwipeSelectionIndicator?

    public init(tilt: Double = 0.6, spacing: Double = 0.3, eyeDistance: Double = 500,
                dragMultiplier: Double = 2, visibleRange: Double = 3, fadeRange: Double = 1,
                selectionIndicator: CoverSwipeSelectionIndicator? = nil) {
        self.tilt = tilt
        self.spacing = spacing
        self.eyeDistance = eyeDistance
        self.dragMultiplier = dragMultiplier
        self.visibleRange = visibleRange
        self.fadeRange = fadeRange
        self.selectionIndicator = selectionIndicator
    }
}

/// A ring around the centred item. The gap between the item and the ring is filled, so neighbouring
/// items stacked behind do not show through it. The ring fades in as an item reaches the centre and
/// does not change layout or hit testing.
public struct CoverSwipeSelectionIndicator: Sendable {
    let ring: AnyShape       // the ring's centre line
    let outline: AnyShape    // the ring's outer edge; the gap fill reaches it
    let ringStyle: AnyShapeStyle
    let gapStyle: AnyShapeStyle
    let lineWidth: CGFloat
    let extent: CGFloat      // how far the ring reaches past the item's edge

    /// - Parameters:
    ///   - shape: the item's outline in its frame, for example
    ///     `RoundedRectangle(cornerRadius: 33, style: .continuous)`. The ring follows it outward, so
    ///     its corners stay concentric with the item's.
    ///   - ring: the ring's colour or style. The default is the tint colour.
    ///   - lineWidth: the ring's width, in points.
    ///   - gap: the space between the item's edge and the ring, in points.
    ///   - gapFill: what fills the gap and lies under the ring. Pass the colour behind the carousel;
    ///     the default is the current background style. `Color.clear` leaves the gap transparent.
    public init<Ring: ShapeStyle, Fill: ShapeStyle>(
        shape: some InsettableShape, ring: Ring = TintShapeStyle(), lineWidth: CGFloat = 2,
        gap: CGFloat = 4, gapFill: Fill = BackgroundStyle()
    ) {
        let lineWidth = max(lineWidth, 0), gap = max(gap, 0)
        self.ring = AnyShape(shape.inset(by: -(gap + lineWidth / 2)))
        self.outline = AnyShape(shape.inset(by: -(gap + lineWidth)))
        self.ringStyle = AnyShapeStyle(ring)
        self.gapStyle = AnyShapeStyle(gapFill)
        self.lineWidth = lineWidth
        self.extent = gap + lineWidth
    }

    /// 1 for the centred item, falling to 0 one item away.
    static func opacity(offset: Double) -> Double { max(0, 1 - abs(offset)) }
}

private struct CoverSwipeCentredKey: EnvironmentKey { static let defaultValue = false }

public extension EnvironmentValues {
    /// True inside the item that is (or is about to be) centred in a `CoverSwipe`.
    var isCoverSwipeCentred: Bool {
        get { self[CoverSwipeCentredKey.self] }
        set { self[CoverSwipeCentredKey.self] = newValue }
    }
}

public struct CoverSwipe<Data: RandomAccessCollection, Content: View>: View where Data.Element: Identifiable {
    public typealias Item = Data.Element

    private let items: [Item]
    @Binding private var selection: Item.ID?
    private let itemSize: CGSize
    private let style: CoverSwipeStyle
    private let itemTitle: ((Item) -> String)?
    private let content: (Item) -> Content

    @State private var physics: CoverSwipePhysics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focused: Bool
    #if os(macOS)
    @State private var wheel = WheelTracking()
    #endif

    /// - Parameters:
    ///   - selection: the centred item's ID. Changing it from outside scrolls to that item.
    ///     When nil, the first item is centred and the binding is left nil until the user moves.
    ///     If the selected item is removed from `data`, the next item takes its place and the binding moves to it.
    ///   - itemSize: the size each item is laid out at before it is tilted (at least 1 × 1 pt).
    ///   - accessibilityItemTitle: spoken as the control's value, e.g. "Paper Moons". Without it,
    ///     VoiceOver hears the position, e.g. "3 of 5".
    public init(_ data: Data, selection: Binding<Item.ID?>, itemSize: CGSize,
                style: CoverSwipeStyle = CoverSwipeStyle(),
                accessibilityItemTitle: ((Item) -> String)? = nil,
                @ViewBuilder content: @escaping (Item) -> Content) {
        let items = Array(data)
        self.items = items
        self._selection = selection
        self.itemSize = CGSize(width: max(itemSize.width, 1), height: max(itemSize.height, 1))
        self.style = style
        self.itemTitle = accessibilityItemTitle
        self.content = content
        let start = items.firstIndex { $0.id == selection.wrappedValue } ?? 0
        _physics = State(initialValue: CoverSwipePhysics(count: items.count, offset: Double(start)))
    }

    public var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: physics.motion == nil)) { _ in
                stage(offset: physics.offset(at: CoverSwipePhysics.now), size: geometry.size)
            }
            .contentShape(Rectangle())
            // Taps and drags are separate so that vertical swipes can reach an enclosing scroll view.
            .simultaneousGesture(SpatialTapGesture().onEnded { value in
                focused = true
                tap(at: value.location, size: geometry.size, now: CoverSwipePhysics.now)
            })
            .modifier(CoverSwipeDragInput(changed: dragChanged, ended: dragEnded))
            #if os(macOS)
            .background(ScrollWheelReader { event, inside in handleScroll(event, inside: inside) })
            #endif
        }
        .frame(height: itemSize.height + 24)
        .task(id: physics.motion?.id) {
            guard let m = physics.motion else { return }
            let remaining = m.start + m.duration - CoverSwipePhysics.now
            if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
            guard !Task.isCancelled else { return }
            physics.finish(m.id)
        }
        .focusable(interactions: .edit)
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { step(-1); return .handled }
        .onKeyPress(.rightArrow) { step(1); return .handled }
        .onChange(of: selection) { _, value in
            // Follow selection changes made outside the carousel.
            if let index = items.firstIndex(where: { $0.id == value }),
               index != physics.targetIndex, !physics.dragging {
                scroll(to: index)
            }
        }
        .onChange(of: items.map(\.id)) { _, ids in
            let target = physics.targetIndex  // where a running animation was heading
            physics.count = ids.count
            physics.settle(at: CoverSwipePhysics.now)
            if let index = ids.firstIndex(where: { $0 == selection }) {
                physics.scroll(toIndex: index, at: CoverSwipePhysics.now, duration: 0)
            } else {
                // The selected item is gone: its neighbour takes its place, and the binding follows.
                physics.scroll(toIndex: target, at: CoverSwipePhysics.now, duration: 0)
                if selection != nil { selection = ids.isEmpty ? nil : ids[physics.targetIndex] }
            }
        }
        // End a gesture cut off by leaving the app.
        .onChange(of: scenePhase) { _, phase in if phase != .active { cancelGestures() } }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            cancelGestures()
        }
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityValue(accessibilityValueText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
    }

    private var currentItem: Item? {
        items.indices.contains(physics.targetIndex) ? items[physics.targetIndex] : nil
    }

    private var accessibilityValueText: String {
        guard let item = currentItem else { return "" }
        return itemTitle?(item) ?? "\(physics.targetIndex + 1) of \(items.count)"
    }

    // MARK: Layout

    private func stage(offset: Double, size: CGSize) -> some View {
        let centred = physics.targetIndex
        return ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let n = Double(index) - offset
                content(item)
                    .environment(\.isCoverSwipeCentred, index == centred)
                    .frame(width: itemSize.width, height: itemSize.height)
                    .background { indicatorFill(offset: n) }
                    .overlay { indicatorRing(offset: n) }
                    .projectionEffect(style.projection(offset: n, size: itemSize))
                    .opacity(style.alpha(offset: n))
                    .zIndex(-abs(n))
                    .position(x: size.width / 2, y: size.height / 2)
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)  // the container hit-tests against the projected shapes
    }

    // Drawn outside the item's frame, as part of the item, so it is tilted and stacked with it.
    @ViewBuilder private func indicatorFill(offset n: Double) -> some View {
        if let indicator = style.selectionIndicator, CoverSwipeSelectionIndicator.opacity(offset: n) > 0 {
            indicator.outline.fill(indicator.gapStyle)
                .opacity(CoverSwipeSelectionIndicator.opacity(offset: n))
        }
    }

    @ViewBuilder private func indicatorRing(offset n: Double) -> some View {
        if let indicator = style.selectionIndicator, CoverSwipeSelectionIndicator.opacity(offset: n) > 0 {
            indicator.ring.stroke(indicator.ringStyle, lineWidth: indicator.lineWidth)
                .opacity(CoverSwipeSelectionIndicator.opacity(offset: n))
        }
    }

    // MARK: Input

    /// `horizontal` is true when the input has already rejected mostly-vertical swipes (the iOS pan
    /// recogniser); otherwise the first movement decides.
    private func dragChanged(translation: CGSize, velocity: CGSize, horizontal: Bool) {
        let now = CoverSwipePhysics.now
        if !physics.inGesture {
            physics.beginGesture(horizontal: horizontal || abs(translation.width) >= abs(translation.height),
                                 at: now)
        }
        guard physics.dragging else { return }
        focused = true
        physics.drag(translation: translation.width, velocity: velocity.width,
                     itemWidth: itemSize.width, multiplier: style.dragMultiplier)
        publishSelection(physics.currentIndex(at: now))
    }

    private func dragEnded() {
        if physics.endGesture(at: CoverSwipePhysics.now, reduceMotion: reduceMotion) {
            publishSelection(physics.targetIndex)
        }
    }

    private func cancelGestures() {
        dragEnded()
        #if os(macOS)
        wheel = WheelTracking()
        #endif
    }

    /// Centres and selects the tapped item.
    private func tap(at point: CGPoint, size: CGSize, now: TimeInterval) {
        let offset = physics.offset(at: now)
        if let index = style.itemIndex(at: point, container: size, item: itemSize,
                                       count: items.count, scrollOffset: offset) {
            scroll(to: index)
        } else {
            scroll(to: physics.currentIndex(at: now))
        }
    }

    private func step(_ delta: Int) { scroll(to: physics.targetIndex + delta) }

    private func scroll(to index: Int) {
        physics.scroll(toIndex: index, at: CoverSwipePhysics.now,
                       duration: reduceMotion ? 0 : CoverSwipeTuning.scrollDuration)
        publishSelection(physics.targetIndex)
    }

    private func publishSelection(_ index: Int) {
        guard items.indices.contains(index), selection != items[index].id else { return }
        selection = items[index].id
    }

    #if os(macOS)
    /// Trackpad and mouse-wheel scrolling. A horizontal trackpad swipe is treated as a drag and released
    /// through the fling logic; the system's momentum events are swallowed so they do not fight it.
    /// Vertical swipes pass through to any enclosing scroll view.
    private func handleScroll(_ event: NSEvent, inside: Bool) -> Bool {
        let now = CoverSwipePhysics.now
        let dx = Double(event.scrollingDeltaX), dy = Double(event.scrollingDeltaY)

        if !event.hasPreciseScrollingDeltas {  // mouse wheel: one item per notch
            // Only horizontal wheel input (Shift-scroll or a tilt wheel); vertical passes through.
            guard inside, abs(dx) > abs(dy) else { return false }
            step(dx > 0 ? -1 : 1)
            return true
        }

        if event.phase.isEmpty && event.momentumPhase.isEmpty {
            // Smooth-scrolling mice send precise deltas with no gesture phases, so no end ever
            // arrives: step through items instead of starting a drag.
            guard inside, abs(dx) > abs(dy) else { return false }
            let steps = wheel.steps(forLooseDelta: dx, at: event.timestamp, threshold: itemSize.width / 2)
            if steps != 0 { step(-steps) }
            return true
        }

        if !event.momentumPhase.isEmpty {
            let owned = wheel.phase == .owned
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                wheel.phase = .idle
            }
            return owned
        }

        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            if wheel.phase == .owned { dragEnded() }  // the previous swipe's end was lost
            wheel = WheelTracking()
            if event.phase.contains(.mayBegin) { return false }
        }

        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            guard wheel.phase == .owned else { wheel.phase = .idle; return false }
            if event.timestamp - wheel.lastTime > 0.08 { physics.velocity = 0 }  // rested before lifting
            dragEnded()
            return true  // stay owned until momentum ends
        }

        if wheel.phase == .idle {
            guard inside, dx != 0 || dy != 0 else { return false }
            wheel.phase = abs(dx) >= abs(dy) ? .owned : .passed
            if wheel.phase == .owned {
                physics.beginGesture(horizontal: true, at: now)
                wheel.lastTime = event.timestamp
            }
        }
        guard wheel.phase == .owned else { return false }
        let dt = max(event.timestamp - wheel.lastTime, 1.0 / 120)
        wheel.lastTime = event.timestamp
        wheel.translation += dx
        wheel.velocity = 0.5 * wheel.velocity + 0.5 * (dx / dt)
        physics.drag(translation: wheel.translation, velocity: wheel.velocity,
                     itemWidth: itemSize.width, multiplier: style.dragMultiplier)
        publishSelection(physics.currentIndex(at: now))
        return true
    }
    #endif
}

// MARK: Drag input

/// Chooses the drag input. On iOS 18 and later a SwiftUI drag gesture inside a scroll view stops the
/// scroll view from scrolling, so a UIKit pan recogniser is used instead; it refuses to begin on
/// mostly-vertical swipes. iOS 17 and the Mac use a SwiftUI drag gesture.
private struct CoverSwipeDragInput: ViewModifier {
    var changed: (_ translation: CGSize, _ velocity: CGSize, _ horizontal: Bool) -> Void
    var ended: () -> Void
    @GestureState private var dragActive = false

    func body(content: Content) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *) {
            content.gesture(HorizontalPan(
                changed: { t, v in changed(CGSize(width: t, height: 0), CGSize(width: v, height: 0), true) },
                ended: ended))
        } else {
            withSwiftUIDrag(content)
        }
        #else
        withSwiftUIDrag(content)
        #endif
    }

    private func withSwiftUIDrag(_ content: Content) -> some View {
        content
            .simultaneousGesture(DragGesture(minimumDistance: CoverSwipeTuning.dragThreshold)
                .updating($dragActive) { _, active, _ in active = true }
                .onChanged { changed($0.translation, $0.velocity, false) }
                .onEnded { _ in ended() })
            // A cancelled drag never calls onEnded, but its gesture state still resets.
            .onChange(of: dragActive) { _, active in if !active { ended() } }
    }
}

#if os(iOS)
import UIKit

/// A pan recogniser that ignores mostly-vertical swipes.
@available(iOS 18.0, *)
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    var changed: (_ translation: CGFloat, _ velocity: CGFloat) -> Void
    var ended: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed:
            changed(pan.translation(in: pan.view).x, pan.velocity(in: pan.view).x)
        case .ended, .cancelled, .failed:
            ended()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let t = pan.translation(in: pan.view)
            if t != .zero { return abs(t.x) > abs(t.y) }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }
    }
}
#endif

// MARK: Geometry

/// Timing and threshold constants.
enum CoverSwipeTuning {
    static let scrollDuration = 0.4            // seconds
    static let decelerationRate = 0.95
    static let decelerationMultiplier = 30.0
    static let scrollSpeedThreshold = 2.0      // items per second
    static let decelerateThreshold = 0.1       // items
    static let scrollDistanceThreshold = 0.1   // items
    static let bounceDistance = 1.0            // items
    static let dragThreshold = 8.0             // points moved before a press becomes a drag
}

extension CoverSwipeStyle {
    /// iCarousel `transformForItemViewWithOffset:` (Cover Flow mode): the transform for an item `n`
    /// places from the centre, reduced to the 2D projective matrix SwiftUI draws with (item coordinates,
    /// origin top-left). The same matrix is used for hit testing, so what is drawn is exactly what is
    /// clickable.
    func projection(offset n: Double, size: CGSize) -> ProjectionTransform {
        let w = size.width, h = size.height, d = max(eyeDistance, 1)
        let c = max(-1, min(1, n))
        let angle = -c * tilt * .pi / 2              // side items face the centre (outer edge nearer)
        let s = sin(angle), co = cos(angle)
        let tx = (c * 0.5 * tilt + n * spacing) * w
        let tz = -abs(c) * w * 0.5                   // side items are pushed back
        // Rotate about the item's centre (Y axis), translate, then perspective-divide.
        let k = (w / 2) * s + tz
        var t = ProjectionTransform()
        t.m11 = co + (w / 2) * s / d; t.m12 = (h / 2) * s / d; t.m13 = s / d
        t.m21 = 0;                    t.m22 = 1;               t.m23 = 0
        t.m31 = tx - (w / 2) * co + (w / 2) * (1 - k / d)
        t.m32 = -(h / 2) * k / d
        t.m33 = 1 - k / d
        return t
    }

    /// iCarousel `alphaForItemWithOffset:` with symmetric fade limits.
    func alpha(offset: Double) -> Double {
        let factor = max(0, abs(offset) - visibleRange)
        guard fadeRange > 0 else { return factor > 0 ? 0 : 1 }
        return 1 - min(factor, fadeRange) / fadeRange
    }

    /// iCarousel `itemViewAtPoint:`: the frontmost item whose projected outline contains `point`.
    func itemIndex(at point: CGPoint, container: CGSize, item: CGSize, count: Int, scrollOffset: Double) -> Int? {
        let origin = CGPoint(x: (container.width - item.width) / 2, y: (container.height - item.height) / 2)
        let local = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        let frontToBack = (0..<count).sorted { abs(Double($0) - scrollOffset) < abs(Double($1) - scrollOffset) }
        for index in frontToBack {
            let n = Double(index) - scrollOffset
            guard alpha(offset: n) > 0.05 else { continue }
            // A visible selection indicator hides what is behind it, so it counts as part of its item.
            let m = selectionIndicator.map { CoverSwipeSelectionIndicator.opacity(offset: n) > 0 ? $0.extent : 0 } ?? 0
            let corners = [CGPoint(x: -m, y: -m), CGPoint(x: item.width + m, y: -m),
                           CGPoint(x: item.width + m, y: item.height + m), CGPoint(x: -m, y: item.height + m)]
            let t = projection(offset: n, size: item)
            if Self.convexQuad(corners.map(t.apply), contains: local) { return index }
        }
        return nil
    }

    private static func convexQuad(_ quad: [CGPoint], contains p: CGPoint) -> Bool {
        var sign = 0.0
        for i in quad.indices {
            let a = quad[i], b = quad[(i + 1) % quad.count]
            let cross = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            if cross == 0 { continue }
            if sign == 0 { sign = cross } else if (cross > 0) != (sign > 0) { return false }
        }
        return true
    }
}

extension ProjectionTransform {
    func apply(_ p: CGPoint) -> CGPoint {
        let w = p.x * m13 + p.y * m23 + m33
        return CGPoint(x: (p.x * m11 + p.y * m21 + m31) / w, y: (p.x * m12 + p.y * m22 + m32) / w)
    }
}

// MARK: Physics

struct CoverSwipePhysics {
    struct Motion: Equatable {
        enum Curve { case easeInOut, decelerate }
        var from: Double, to: Double, start: TimeInterval, duration: TimeInterval, curve: Curve
        var id = UUID()
    }

    var count: Int
    var offset: Double            // scroll offset in items while no motion runs
    var motion: Motion?
    var dragging = false          // a horizontal drag owns the current gesture
    var ignoringGesture = false   // a mostly-vertical swipe, left to the enclosing view
    var dragStart = 0.0           // offset when the drag began
    var velocity = 0.0            // items per second

    var inGesture: Bool { dragging || ignoringGesture }

    /// Monotonic, so clock adjustments cannot stall or skip a motion.
    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    var maxIndex: Double { Double(max(count - 1, 0)) }
    func clampedIndex(_ i: Int) -> Int { min(max(0, i), max(0, count - 1)) }
    func clampedOffset(_ o: Double) -> Double { min(max(0, o), maxIndex) }

    /// iCarousel `step`: the offset at time `t`.
    func offset(at t: TimeInterval) -> Double {
        guard let m = motion else { return offset }
        let u = m.duration > 0 ? min(1, max(0, (t - m.start) / m.duration)) : 1
        let p: Double
        switch m.curve {
        case .easeInOut: p = u < 0.5 ? 0.5 * pow(u * 2, 3) : 0.5 * pow(u * 2 - 2, 3) + 1
        case .decelerate: p = 2 * u - u * u  // constant deceleration
        }
        return m.from + (m.to - m.from) * p
    }

    func currentIndex(at t: TimeInterval) -> Int { clampedIndex(Int(offset(at: t).rounded())) }
    /// The item that is, or will be once the running motion ends, in the centre.
    var targetIndex: Int { clampedIndex(Int((motion?.to ?? offset).rounded())) }

    mutating func settle(at t: TimeInterval) { offset = offset(at: t); motion = nil }
    mutating func finish(_ id: UUID) {
        if let m = motion, m.id == id { offset = m.to; motion = nil }
    }

    /// iCarousel `scrollToItemAtIndex:duration:`.
    mutating func scroll(toIndex index: Int, at t: TimeInterval, duration: TimeInterval) {
        let from = offset(at: t), to = Double(clampedIndex(index))
        motion = nil
        offset = from
        guard duration > 0, abs(to - from) > 1e-6 else { offset = to; return }
        motion = Motion(from: from, to: to, start: t, duration: duration, curve: .easeInOut)
    }

    /// The start of a pan or swipe. A horizontal one stops any motion and takes over; a mostly-vertical
    /// one changes nothing, so a running animation carries on.
    mutating func beginGesture(horizontal: Bool, at t: TimeInterval) {
        if horizontal { beginDrag(at: t) } else { ignoringGesture = true }
    }

    /// The end of a pan or swipe. Returns true if it was a drag, which may have moved the selection.
    mutating func endGesture(at t: TimeInterval, reduceMotion: Bool) -> Bool {
        ignoringGesture = false
        guard dragging else { return false }
        release(at: t, reduceMotion: reduceMotion)
        return true
    }

    mutating func beginDrag(at t: TimeInterval) {
        settle(at: t)
        dragging = true; ignoringGesture = false; dragStart = offset; velocity = 0
    }

    /// iCarousel `didPan:` (changed). `translation` is cumulative, in points.
    /// Past either end the movement is damped toward, but never reaches, `bounceDistance`.
    mutating func drag(translation: Double, velocity v: Double, itemWidth: Double, multiplier: Double) {
        let width = max(itemWidth, 1)
        let raw = dragStart - translation * multiplier / width
        let over = abs(raw - clampedOffset(raw))
        let bounce = CoverSwipeTuning.bounceDistance
        let damped = bounce * over / (over + bounce)          // rubber band
        offset = raw < 0 ? -damped : raw > maxIndex ? maxIndex + damped : raw
        let factor = pow(bounce / (over + bounce), 2)          // slope of the rubber band
        velocity = -v * factor / width
    }

    /// iCarousel `didPan:` (ended): fling, or snap to an item.
    mutating func release(at t: TimeInterval, reduceMotion: Bool) {
        dragging = false
        let v = velocity
        let acceleration = -v * CoverSwipeTuning.decelerationMultiplier * (1 - CoverSwipeTuning.decelerationRate)
        let distance = v == 0 ? 0 : -(v * v) / (2 * acceleration)
        if !reduceMotion, abs(v) > CoverSwipeTuning.scrollSpeedThreshold,
           abs(distance) > CoverSwipeTuning.decelerateThreshold {
            // Decelerate to an item boundary, stopping at the first or last item.
            var end = offset + distance
            end = distance > 0 ? ceil(end) : floor(end)
            end = clampedOffset(end)
            let delta = end - offset
            if delta * v > 0 {
                motion = Motion(from: offset, to: end, start: t, duration: abs(delta) / abs(0.5 * v),
                                curve: .decelerate)
                return
            }
        }
        let duration = reduceMotion ? 0 : CoverSwipeTuning.scrollDuration
        let current = currentIndex(at: t)
        if abs(v) > CoverSwipeTuning.scrollSpeedThreshold,
           abs(offset - Double(current)) > CoverSwipeTuning.scrollDistanceThreshold {
            scroll(toIndex: current + (v > 0 ? 1 : -1), at: t, duration: duration)
        } else {
            scroll(toIndex: current, at: t, duration: duration)
        }
    }
}

// MARK: Mac scroll-wheel input

#if os(macOS)
struct WheelTracking {
    enum Phase { case idle, owned, passed }
    var phase = Phase.idle
    var translation = 0.0
    var lastTime: TimeInterval = 0
    var velocity = 0.0
    var looseDelta = 0.0
    var looseTime: TimeInterval = 0

    /// Whole items to move for scroll deltas that carry no gesture phases. A pause starts afresh.
    mutating func steps(forLooseDelta dx: Double, at t: TimeInterval, threshold: Double) -> Int {
        if t - looseTime > 0.3 { looseDelta = 0 }
        looseTime = t
        looseDelta += dx
        let n = Int(looseDelta / max(threshold, 1))
        looseDelta -= Double(n) * max(threshold, 1)
        return n
    }
}

/// Delivers scroll-wheel events over this view's area without taking part in click hit testing.
struct ScrollWheelReader: NSViewRepresentable {
    var onScroll: (NSEvent, _ inside: Bool) -> Bool

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.onScroll = onScroll
        return view
    }
    func updateNSView(_ view: MonitorView, context: Context) { view.onScroll = onScroll }
    static func dismantleNSView(_ view: MonitorView, coordinator: ()) { view.stop() }

    final class MonitorView: NSView {
        var onScroll: ((NSEvent, Bool) -> Bool)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === self.window else { return event }
                return self.onScroll?(event, self.receives(event)) == true ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// True if the pointer is over the visible part of this view and no other AppKit view, such as
        /// a toolbar or an overlay, is drawn on top there.
        private func receives(_ event: NSEvent) -> Bool {
            // Both checks: SwiftUI can report a visible rect larger than the view itself.
            let local = convert(event.locationInWindow, from: nil)
            guard !isHiddenOrHasHiddenAncestor, bounds.contains(local), visibleRect.contains(local),
                  let root = window?.contentView?.superview ?? window?.contentView else { return false }
            let point = root.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
            guard let hit = root.hitTest(point) else { return false }
            return isDescendant(of: hit)
        }
    }
}
#endif
