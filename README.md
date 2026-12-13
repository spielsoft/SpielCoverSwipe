# SpielCoverSwipe

A drop-in SwiftUI carousel with a Cover Flow-style interface, for macOS 14+ and iOS 17+. The centre item faces you,
and items to each side are tilted, pushed back and stacked. Tap or click any item to bring it to the
centre, or drag, fling and scroll through them.

SpielCoverSwipe is pure SwiftUI with one small UIKit and AppKit bridge each, and it has no dependencies.

## Requirements

- macOS 14 or iOS 17 (iPhone and iPad)
- Swift 6 toolchain (Xcode 16 or later)

## Installation

Swift Package Manager. In Xcode, choose File › Add Package Dependencies, enter
`https://github.com/spielsoft/SpielCoverSwipe`, and add the `SpielCoverSwipe` library to your app
target. In a `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/spielsoft/SpielCoverSwipe.git", from: "0.1.0")
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "SpielCoverSwipe", package: "SpielCoverSwipe")
    ])
]
```

## Usage

```swift
import SpielCoverSwipe
import SwiftUI

struct Album: Identifiable {
    let id: String
    let title: String
}

struct AlbumPicker: View {
    let albums: [Album]
    @State private var selection: Album.ID?

    var body: some View {
        CoverSwipe(albums, selection: $selection, itemSize: CGSize(width: 150, height: 150),
                  accessibilityItemTitle: \.title) { album in
            AlbumCover(album: album)
        }
        .accessibilityLabel("Album")
    }
}

struct AlbumCover: View {
    let album: Album
    @Environment(\.isCoverSwipeCentred) private var centred

    var body: some View {
        RoundedRectangle(cornerRadius: 28)
            .fill(.blue)
            .overlay { Text(album.title) }
            .overlay { RoundedRectangle(cornerRadius: 28).stroke(centred ? .yellow : .clear, lineWidth: 3) }
    }
}
```

### API

```swift
CoverSwipe(_ data: some RandomAccessCollection<Item>,     // Item: Identifiable
          selection: Binding<Item.ID?>,
          itemSize: CGSize,
          style: CoverSwipeStyle = CoverSwipeStyle(),
          accessibilityItemTitle: ((Item) -> String)? = nil,
          content: @escaping (Item) -> some View)
```

- **`selection`** is the ID of the centred item. It updates as the user moves the carousel, including
  continuously during a drag. Setting it from outside scrolls the carousel to that item. If it starts as
  nil, the first item is centred and the binding stays nil until the user moves the carousel. If the
  selected item is removed from the data, the next item (or the new last one) takes its place in the
  centre and the binding moves to it, or to nil when the data is empty.
- **`itemSize`** is the size each item is laid out at before it is tilted. Items are not resized to fit.
  Sizes below 1 point are treated as 1.
- **`content`** draws one item. Inside it, `@Environment(\.isCoverSwipeCentred)` is true for the item
  that is centred, or about to be once the current animation finishes.
- **`accessibilityItemTitle`** is read by VoiceOver as the control's value, for example "Paper Moons".
  Without it, VoiceOver reads the position, for example "3 of 5". Give the carousel a label with
  `.accessibilityLabel(_:)`.
- **Layout:** the view fills the width it is offered and is `itemSize.height + 24` points tall.

### Style

```swift
CoverSwipeStyle(
    tilt: 0.6,            // how far side items turn, as a fraction of 90° (0...1)
    spacing: 0.3,         // gap between side items, in item widths (0 or more)
    eyeDistance: 500,     // perspective viewer distance in points; smaller is more dramatic.
                          // Keep it well above the item width (values below 1 count as 1)
    dragMultiplier: 2,    // item widths moved per item width dragged (more than 0)
    visibleRange: 3,      // items further than this from the centre fade out...
    fadeRange: 1,         // ...over this many items (0 or less: a sharp cut-off)
    selectionIndicator: nil  // a ring around the centred item; see below
)
```

The defaults suit items about 150 points wide. With small items or a narrow window, try a lower
`tilt` or `spacing`.

### Selection indicator

`selectionIndicator` draws a ring around the centred item. It is off (`nil`) by default.

```swift
let tile = RoundedRectangle(cornerRadius: 33, style: .continuous)
let pageBackground = Color.black  // the colour behind the carousel

CoverSwipe(albums, selection: $selection, itemSize: CGSize(width: 150, height: 150),
          style: CoverSwipeStyle(selectionIndicator: CoverSwipeSelectionIndicator(
              shape: tile,                     // the item's outline; the ring follows it outward
              ring: Color.yellow,              // default: the tint colour
              lineWidth: 2,                    // points
              gap: 4,                          // points between the item's edge and the ring
              gapFill: pageBackground))) { album in  // default: the current background style
    AlbumCover(album: album).clipShape(tile)
}
```

The gap and the area under the ring are filled with `gapFill`, so items stacked behind the centred
one do not show through. Pass the colour behind the carousel, or `Color.clear` for a transparent
gap. The ring is drawn with the item, fades in over the last item width as the item reaches the
centre. Clicking the ring or the gap selects the item it surrounds. The layout is unchanged: keep
`gap + lineWidth` under 12 points to stay inside the carousel's height. The ring follows the scroll
position, while `isCoverSwipeCentred` switches to the destination item as soon as a move starts.

## Behaviour

| Input | Result |
| --- | --- |
| Tap or click an item | Scrolls it to the centre and selects it |
| Drag | Moves the carousel; past the first and last items it stretches with growing resistance |
| Fling | Decelerates and stops on an item |
| ← and → (when focused) | Moves one item |
| VoiceOver swipe up or down | Moves one item |
| Mac trackpad horizontal swipe | Drags and flings like a touch drag |
| Mac mouse wheel, horizontal (Shift-scroll or a tilt wheel) | One item per notch |
| Mac smooth-scrolling mouse, horizontal | One item per half an item width scrolled |
| Mostly-vertical swipe or mouse wheel | Passed to any enclosing scroll view |

With Reduce Motion on, moves are instant. Clicking or dragging focuses the carousel for the arrow
keys. A vertical swipe that starts over a moving carousel leaves the animation running. If a gesture
is cut off, for example by switching apps mid-swipe, the carousel snaps to the nearest item.

## How it works

It uses no scroll view. A single scroll offset, measured in items, drives each item's 3D transform. The
transform is reduced to the 2D projective matrix SwiftUI draws with (`projectionEffect`). Taps are
hit-tested against the same matrix, front item first, so what you see is exactly what is tappable. A
`TimelineView` runs the animations. The fling and snap physics and their tuning constants follow
iCarousel.

Input handling differs by platform:

- **iOS 18 and later** uses a UIKit pan recogniser (`UIGestureRecognizerRepresentable`) that refuses
  to begin on mostly-vertical swipes. A SwiftUI drag gesture inside a scroll view there stops the
  scroll view from scrolling.
- **iOS 17 and macOS** use a SwiftUI drag gesture that locks to the first clear direction.
- **macOS trackpad and mouse wheel** events come from a local event monitor. It acts only on events
  over the visible part of the carousel that no other AppKit view, such as the toolbar, covers.
  SwiftUI views drawn over the carousel inside the same hosting view are not detected.

## Limitations

- One horizontal row of fixed-size items. There is no vertical orientation and no wrap-around.
- Every item is rendered, with no view recycling. This is fine for tens of items, not thousands.
- On iOS 17 the SwiftUI drag path has been compiled but not yet run on a device or simulator.
- Mac mouse-wheel input has only been tested with synthetic events, not a physical mouse.
- The VoiceOver position fallback ("3 of 5") is in English only.

## Demo

`Examples/CoverSwipeDemo` is a small macOS app: a scrolling page with a row of fictional album covers,
live sliders for every `CoverSwipeStyle` setting and the item size, buttons that set the selection from
outside or remove the centred item, and a row of fifty cards. Run it from the package root:

```sh
swift run --package-path Examples/CoverSwipeDemo
```

## Testing

```sh
swift test
xcodebuild test -scheme SpielCoverSwipe -destination 'platform=iOS Simulator,name=<device>'
```

The tests cover the projection geometry, hit testing, scroll physics, gesture start and end, and
the Mac phase-less scroll stepping. Touch, mouse and keyboard
input have been checked by hand on macOS and in the iOS simulator.

## Feedback and contributing

Report bugs and request features in [GitHub Issues](https://github.com/spielsoft/SpielCoverSwipe/issues).
See [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request.

## Acknowledgements

The open-source [iCarousel](https://github.com/nicklockwood/iCarousel) package by Nick Lockwood was
referenced when writing SpielCoverSwipe. Comments in the source that name iCarousel methods point to the
matching part of that code.

## Licence

Copyright 2026 Ian Spielman. Licensed under the Apache License, Version 2.0. See [LICENSE](LICENSE). If
you redistribute SpielCoverSwipe or a work based on it, include the [NOTICE](NOTICE) file as the
licence requires.

Cover Flow is a trademark of Apple Inc. SpielCoverSwipe is not affiliated with or endorsed by Apple Inc.
