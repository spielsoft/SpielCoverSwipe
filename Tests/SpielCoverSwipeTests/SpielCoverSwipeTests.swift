// Copyright 2026 Ian Spielman
// SPDX-License-Identifier: Apache-2.0
// Licensed under the Apache License, Version 2.0. See LICENSE and NOTICE in the package root.

import SwiftUI
import XCTest
@testable import SpielCoverSwipe

final class GeometryTests: XCTestCase {
    let style = CoverSwipeStyle()
    let item = CGSize(width: 150, height: 150)
    var corners: [CGPoint] {
        [.zero, CGPoint(x: 150, y: 0), CGPoint(x: 150, y: 150), CGPoint(x: 0, y: 150)]
    }

    func testCentredItemIsUntransformed() {
        let t = style.projection(offset: 0, size: item)
        for corner in corners {
            let p = t.apply(corner)
            XCTAssertEqual(p.x, corner.x, accuracy: 1e-9)
            XCTAssertEqual(p.y, corner.y, accuracy: 1e-9)
        }
    }

    func testSideItemsFaceTheCentre() {
        // Right-hand item: the outer (right) edge is nearer, so it projects taller than the inner edge.
        let right = corners.map(style.projection(offset: 1, size: item).apply)
        XCTAssertGreaterThan(right[2].y - right[1].y, right[3].y - right[0].y)
        // Left-hand item mirrors it.
        let left = corners.map(style.projection(offset: -1, size: item).apply)
        XCTAssertGreaterThan(left[3].y - left[0].y, left[2].y - left[1].y)
        XCTAssertEqual(left[0].x, -(right[1].x - item.width), accuracy: 1e-9)
    }

    func testSideItemsAreNarrowerThanTheCentre() {
        let right = corners.map(style.projection(offset: 1, size: item).apply)
        XCTAssertLessThan(right[1].x - right[0].x, item.width)
        XCTAssertGreaterThan(right[0].x, 0)
    }

    func testZeroTiltKeepsSideItemsRectangular() {
        // With no tilt, side items are only pushed back (smaller), never keystoned.
        let flat = CoverSwipeStyle(tilt: 0)
        let right = corners.map(flat.projection(offset: 1, size: item).apply)
        XCTAssertEqual(right[3].y - right[0].y, right[2].y - right[1].y, accuracy: 1e-9)
        XCTAssertLessThan(right[1].x - right[0].x, item.width)
    }

    func testAlphaFadesBeyondVisibleRange() {
        XCTAssertEqual(style.alpha(offset: 0), 1)
        XCTAssertEqual(style.alpha(offset: -3), 1)
        XCTAssertEqual(style.alpha(offset: 3.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(style.alpha(offset: 4), 0)
        XCTAssertEqual(style.alpha(offset: -9), 0)
    }

    func testZeroFadeRangeCutsOffSharply() {
        let sharp = CoverSwipeStyle(fadeRange: 0)
        XCTAssertEqual(sharp.alpha(offset: 0), 1)
        XCTAssertEqual(sharp.alpha(offset: 3), 1)
        XCTAssertEqual(sharp.alpha(offset: 3.01), 0)
        let box = CGSize(width: 900, height: 174)
        XCTAssertEqual(sharp.itemIndex(at: CGPoint(x: 450, y: 87), container: box, item: item,
                                       count: 4, scrollOffset: 1), 1)
    }

    func testZeroEyeDistanceStaysFinite() {
        let t = CoverSwipeStyle(eyeDistance: 0).projection(offset: 1, size: item)
        for corner in corners {
            let p = t.apply(corner)
            XCTAssertTrue(p.x.isFinite && p.y.isFinite)
        }
    }

    func testHitTestingFindsTheTileUnderThePoint() {
        let box = CGSize(width: 900, height: 174)
        func hit(_ x: Double, offset: Double = 1) -> Int? {
            style.itemIndex(at: CGPoint(x: x, y: 87), container: box, item: item, count: 4, scrollOffset: offset)
        }
        XCTAssertEqual(hit(450), 1)  // centre
        XCTAssertEqual(hit(390), 1)  // centre wins where it overlaps the left neighbour
        XCTAssertEqual(hit(340), 0)  // left neighbour
        XCTAssertEqual(hit(550), 2)  // right neighbour
        XCTAssertEqual(hit(600), 3)  // further right
        XCTAssertNil(hit(100))       // empty space
        XCTAssertNil(style.itemIndex(at: CGPoint(x: 450, y: 2), container: box, item: item,
                                     count: 4, scrollOffset: 1))  // above the tiles
    }

    func testHitTestingFollowsTheScrollOffset() {
        let box = CGSize(width: 900, height: 174)
        XCTAssertEqual(style.itemIndex(at: CGPoint(x: 450, y: 87), container: box, item: item,
                                       count: 4, scrollOffset: 3), 3)
    }
}

final class SelectionIndicatorTests: XCTestCase {
    let rect = CGRect(x: 0, y: 0, width: 100, height: 100)

    func testOffByDefault() {
        XCTAssertNil(CoverSwipeStyle().selectionIndicator)
    }

    func testRingSitsOutsideTheItemPastTheGap() {
        let indicator = CoverSwipeSelectionIndicator(shape: Rectangle(), lineWidth: 2, gap: 4)
        // The ring's centre line is gap + half the line width outside the item; the fill reaches its outer edge.
        XCTAssertEqual(indicator.ring.path(in: rect).boundingRect, rect.insetBy(dx: -5, dy: -5))
        XCTAssertEqual(indicator.outline.path(in: rect).boundingRect, rect.insetBy(dx: -6, dy: -6))
        XCTAssertEqual(indicator.lineWidth, 2)
    }

    func testRingFollowsTheItemShape() {
        let indicator = CoverSwipeSelectionIndicator(shape: Circle(), lineWidth: 2, gap: 4)
        let ring = indicator.ring.path(in: rect)
        XCTAssertTrue(ring.contains(CGPoint(x: 50, y: -4)))     // just inside the ring, above the top
        XCTAssertFalse(ring.contains(CGPoint(x: -3, y: -3)))    // a corner stays outside a round ring
    }

    func testNegativeSizesCountAsZero() {
        let indicator = CoverSwipeSelectionIndicator(shape: Rectangle(), lineWidth: -1, gap: -3)
        XCTAssertEqual(indicator.ring.path(in: rect).boundingRect, rect)
        XCTAssertEqual(indicator.lineWidth, 0)
    }

    func testTheRingIsPartOfTheCentredItemForTaps() {
        var style = CoverSwipeStyle()
        let box = CGSize(width: 900, height: 174), item = CGSize(width: 150, height: 150)
        let ring = CGPoint(x: 528, y: 87)  // 3 pt right of the centred item, over its neighbour
        XCTAssertEqual(style.itemIndex(at: ring, container: box, item: item, count: 4, scrollOffset: 1), 2)
        style.selectionIndicator = CoverSwipeSelectionIndicator(shape: Rectangle(), lineWidth: 2, gap: 4)
        XCTAssertEqual(style.itemIndex(at: ring, container: box, item: item, count: 4, scrollOffset: 1), 1)
        XCTAssertEqual(style.itemIndex(at: CGPoint(x: 550, y: 87), container: box, item: item,
                                       count: 4, scrollOffset: 1), 2)  // beyond the ring
    }

    func testFadesInAsAnItemReachesTheCentre() {
        XCTAssertEqual(CoverSwipeSelectionIndicator.opacity(offset: 0), 1)
        XCTAssertEqual(CoverSwipeSelectionIndicator.opacity(offset: 0.25), 0.75)
        XCTAssertEqual(CoverSwipeSelectionIndicator.opacity(offset: -0.5), 0.5)
        XCTAssertEqual(CoverSwipeSelectionIndicator.opacity(offset: 1), 0)
        XCTAssertEqual(CoverSwipeSelectionIndicator.opacity(offset: -2), 0)
    }
}

final class PhysicsTests: XCTestCase {
    func testScrollAnimatesAndClampsToTheItems() {
        var p = CoverSwipePhysics(count: 5, offset: 1)
        p.scroll(toIndex: 9, at: 100, duration: 0.4)
        XCTAssertEqual(p.targetIndex, 4)
        XCTAssertEqual(p.offset(at: 100), 1, accuracy: 1e-9)
        XCTAssertEqual(p.offset(at: 100.2), 2.5, accuracy: 1e-9)  // ease-in-out midpoint
        XCTAssertEqual(p.offset(at: 101), 4, accuracy: 1e-9)
        p.finish(p.motion!.id)
        XCTAssertNil(p.motion)
        XCTAssertEqual(p.offset, 4)
    }

    func testZeroDurationJumps() {
        var p = CoverSwipePhysics(count: 5, offset: 0)
        p.scroll(toIndex: 3, at: 0, duration: 0)
        XCTAssertNil(p.motion)
        XCTAssertEqual(p.offset, 3)
    }

    func testFinishIgnoresAStaleMotion() {
        var p = CoverSwipePhysics(count: 5, offset: 0)
        p.scroll(toIndex: 2, at: 0, duration: 0.4)
        let stale = p.motion!.id
        p.scroll(toIndex: 4, at: 0.1, duration: 0.4)
        p.finish(stale)
        XCTAssertNotNil(p.motion)
        XCTAssertEqual(p.targetIndex, 4)
    }

    func testDraggingLeftMovesToLaterItems() {
        var p = CoverSwipePhysics(count: 5, offset: 0)
        p.beginDrag(at: 0)
        p.drag(translation: -150, velocity: 0, itemWidth: 150, multiplier: 2)
        XCTAssertEqual(p.offset, 2, accuracy: 1e-9)
    }

    func testDragRubberBandsPastTheEnds() {
        var p = CoverSwipePhysics(count: 5, offset: 0)
        p.beginDrag(at: 0)
        p.drag(translation: 75, velocity: 0, itemWidth: 150, multiplier: 2)  // 1 item past the start
        XCTAssertEqual(p.offset, -0.5, accuracy: 1e-9)                       // damped by half
        p.drag(translation: 3000, velocity: 0, itemWidth: 150, multiplier: 2)
        XCTAssertGreaterThan(p.offset, -1)                                   // never reaches the limit
        p.offset = 4
        p.beginDrag(at: 0)
        p.drag(translation: -75, velocity: 0, itemWidth: 150, multiplier: 2)
        XCTAssertEqual(p.offset, 4.5, accuracy: 1e-9)                        // same at the far end
    }

    func testDraggingBackFromAFullStretchRespondsAtOnce() {
        var p = CoverSwipePhysics(count: 5, offset: 0)
        p.beginDrag(at: 0)
        p.drag(translation: 3000, velocity: 0, itemWidth: 150, multiplier: 2)  // stretched hard
        let stretched = p.offset
        p.drag(translation: 2900, velocity: 0, itemWidth: 150, multiplier: 2)  // back a little
        XCTAssertGreaterThan(p.offset, stretched)
        p.drag(translation: -150, velocity: 0, itemWidth: 150, multiplier: 2)  // back past the start
        XCTAssertEqual(p.offset, 2, accuracy: 1e-9)
    }

    func testAVerticalSwipeLeavesARunningMotionAlone() {
        var p = CoverSwipePhysics(count: 10, offset: 0)
        p.scroll(toIndex: 4, at: 0, duration: 0.4)
        let motion = p.motion
        p.beginGesture(horizontal: false, at: 0.1)
        XCTAssertTrue(p.inGesture)
        XCTAssertFalse(p.dragging)
        XCTAssertEqual(p.motion, motion)
        XCTAssertFalse(p.endGesture(at: 0.2, reduceMotion: false))
        XCTAssertFalse(p.inGesture)
        XCTAssertEqual(p.motion, motion)
        XCTAssertEqual(p.targetIndex, 4)
    }

    func testAHorizontalSwipeTakesOverAndReleases() {
        var p = CoverSwipePhysics(count: 10, offset: 0)
        p.scroll(toIndex: 4, at: 0, duration: 0.4)
        p.beginGesture(horizontal: true, at: 0.2)
        XCTAssertTrue(p.dragging)
        XCTAssertNil(p.motion)
        XCTAssertEqual(p.offset, 2, accuracy: 1e-9)  // stopped where it was
        XCTAssertTrue(p.endGesture(at: 0.3, reduceMotion: false))
        XCTAssertFalse(p.inGesture)
        XCTAssertEqual(p.targetIndex, 2)
    }

    func testTinyItemWidthStaysFinite() {
        var p = CoverSwipePhysics(count: 5, offset: 0)
        p.beginDrag(at: 0)
        p.drag(translation: -10, velocity: -100, itemWidth: 0, multiplier: 2)
        XCTAssertTrue(p.offset.isFinite)
        XCTAssertTrue(p.velocity.isFinite)
    }

    func testSlowReleaseSnapsToTheNearestItem() {
        var p = CoverSwipePhysics(count: 5, offset: 1.3)
        p.dragging = true
        p.velocity = 0.5
        p.release(at: 0, reduceMotion: false)
        XCTAssertEqual(p.targetIndex, 1)
        XCTAssertEqual(p.motion?.curve, .easeInOut)
    }

    func testGentleFlickDeceleratesPastTheNextBoundary() {
        // distance = v / 3 = 0.83 items, then rounded up to an item boundary.
        var p = CoverSwipePhysics(count: 5, offset: 1.3)
        p.dragging = true
        p.velocity = 2.5
        p.release(at: 0, reduceMotion: false)
        XCTAssertEqual(p.motion?.curve, .decelerate)
        XCTAssertEqual(p.targetIndex, 3)
    }

    func testFlingDeceleratesToAnItemBoundary() {
        var p = CoverSwipePhysics(count: 20, offset: 2.2)
        p.dragging = true
        p.velocity = 15  // distance = v / 3 = 5 items
        p.release(at: 0, reduceMotion: false)
        XCTAssertEqual(p.motion?.curve, .decelerate)
        XCTAssertEqual(p.motion?.to, 8)  // ceil(2.2 + 5)
        let m = p.motion!
        XCTAssertEqual(p.offset(at: m.duration), 8, accuracy: 1e-9)
    }

    func testFlingStopsAtTheLastItem() {
        var p = CoverSwipePhysics(count: 5, offset: 3.2)
        p.dragging = true
        p.velocity = 30
        p.release(at: 0, reduceMotion: false)
        XCTAssertEqual(p.targetIndex, 4)
    }

    func testReleaseFromRubberBandReturnsToTheEnd() {
        var p = CoverSwipePhysics(count: 5, offset: -0.6)
        p.dragging = true
        p.velocity = 0
        p.release(at: 0, reduceMotion: false)
        XCTAssertEqual(p.targetIndex, 0)
    }

    func testReduceMotionSettlesImmediately() {
        var p = CoverSwipePhysics(count: 5, offset: 1.4)
        p.dragging = true
        p.velocity = 15
        p.release(at: 0, reduceMotion: true)
        XCTAssertNil(p.motion)
        XCTAssertEqual(p.offset, Double(p.offset.rounded()))
    }

    func testEmptyCarouselIsSafe() {
        var p = CoverSwipePhysics(count: 0, offset: 0)
        p.scroll(toIndex: 3, at: 0, duration: 0.4)
        XCTAssertEqual(p.targetIndex, 0)
        p.beginDrag(at: 0)
        p.drag(translation: -500, velocity: -900, itemWidth: 150, multiplier: 2)
        p.release(at: 0, reduceMotion: false)
        XCTAssertEqual(p.targetIndex, 0)
    }
}

#if os(macOS)
final class WheelTests: XCTestCase {
    func testPhaselessDeltasStepWholeItems() {
        var w = WheelTracking()
        XCTAssertEqual(w.steps(forLooseDelta: 30, at: 1.00, threshold: 75), 0)
        XCTAssertEqual(w.steps(forLooseDelta: 30, at: 1.01, threshold: 75), 0)
        XCTAssertEqual(w.steps(forLooseDelta: 30, at: 1.02, threshold: 75), 1)  // 90 crosses 75
        XCTAssertEqual(w.steps(forLooseDelta: -200, at: 1.03, threshold: 75), -2)
    }

    func testAPauseStartsAfresh() {
        var w = WheelTracking()
        XCTAssertEqual(w.steps(forLooseDelta: 60, at: 1.0, threshold: 75), 0)
        XCTAssertEqual(w.steps(forLooseDelta: 60, at: 2.0, threshold: 75), 0)  // the 60 before is dropped
    }
}
#endif
