// Copyright 2026 Ian Spielman
// SPDX-License-Identifier: Apache-2.0
// Licensed under the Apache License, Version 2.0. See LICENSE and NOTICE in the package root.
//
// A macOS demo of CoverSwipe. The page scrolls vertically, so you can check that vertical swipes over
// a carousel scroll the page and horizontal ones move the carousel. The album covers are fictional and
// drawn in code.

import AppKit
import SpielCoverSwipe
import SwiftUI

// MARK: Data

struct Album: Identifiable {
    enum Motif: CaseIterable { case sun, stripes, peaks, rings, grid, wave }
    let id: Int
    let title: String
    let artist: String
    let hue: Double
    let motif: Motif
}

let sampleAlbums: [Album] = [
    ("Paper Moons", "The Lanterns"), ("Night Drive", "Coastline"), ("Slow Orbit", "Mira Vale"),
    ("Glass Garden", "North Rooms"), ("Low Tide", "Harbour Lights"), ("Field Notes", "Ada & the Pines"),
    ("Static Bloom", "Kite Club"), ("Second Spring", "Juniper Hall"), ("Neon Atlas", "Small Hours"),
    ("Quiet Engine", "Telegraph"), ("Copper Sky", "The Wanderers"), ("Long Weekend", "Sunday Club"),
].enumerated().map { index, entry in
    Album(id: index, title: entry.0, artist: entry.1, hue: Double(index) / 12,
          motif: Album.Motif.allCases[index % Album.Motif.allCases.count])
}

struct Card: Identifiable {
    let id: Int
}

// MARK: Tiles

struct AlbumCover: View {
    let album: Album

    var body: some View {
        let base = Color(hue: album.hue, saturation: 0.55, brightness: 0.75)
        let dark = Color(hue: album.hue, saturation: 0.7, brightness: 0.35)
        RoundedRectangle(cornerRadius: 10)
            .fill(LinearGradient(colors: [base, dark], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay { MotifShape(motif: album.motif).padding(22).foregroundStyle(.white.opacity(0.85)) }
            .overlay(alignment: .bottomLeading) {
                Text(album.title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(10)
            }
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
    }
}

struct MotifShape: View {
    let motif: Album.Motif

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            switch motif {
            case .sun:
                Circle().frame(width: s * 0.55).position(x: g.size.width / 2, y: g.size.height / 2)
            case .stripes:
                VStack(spacing: s * 0.08) { ForEach(0..<5, id: \.self) { _ in Capsule().frame(height: s * 0.08) } }
                    .frame(maxHeight: .infinity)
            case .peaks:
                Path { p in
                    p.move(to: CGPoint(x: 0, y: g.size.height * 0.8))
                    p.addLine(to: CGPoint(x: g.size.width * 0.35, y: g.size.height * 0.25))
                    p.addLine(to: CGPoint(x: g.size.width * 0.55, y: g.size.height * 0.55))
                    p.addLine(to: CGPoint(x: g.size.width * 0.75, y: g.size.height * 0.35))
                    p.addLine(to: CGPoint(x: g.size.width, y: g.size.height * 0.8))
                    p.closeSubpath()
                }
            case .rings:
                ZStack { ForEach(1..<5, id: \.self) { i in Circle().stroke(lineWidth: 3).frame(width: s * Double(i) / 4.5) } }
                    .frame(width: g.size.width, height: g.size.height)
            case .grid:
                Grid(horizontalSpacing: s * 0.08, verticalSpacing: s * 0.08) {
                    ForEach(0..<3, id: \.self) { _ in
                        GridRow { ForEach(0..<3, id: \.self) { _ in RoundedRectangle(cornerRadius: 3) } }
                    }
                }
            case .wave:
                Path { p in
                    for row in 0..<3 {
                        let y = g.size.height * (0.3 + 0.2 * Double(row))
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addCurve(to: CGPoint(x: g.size.width, y: y),
                                   control1: CGPoint(x: g.size.width * 0.33, y: y - s * 0.15),
                                   control2: CGPoint(x: g.size.width * 0.66, y: y + s * 0.15))
                    }
                }
                .stroke(style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
        }
    }
}

struct NumberCard: View {
    let card: Card
    @Environment(\.isCoverSwipeCentred) private var centred

    var body: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(centred ? Color.accentColor : Color.gray.opacity(0.35))
            .overlay { Text("\(card.id + 1)").font(.system(size: 40, weight: .bold, design: .rounded)) }
            .foregroundStyle(.white)
    }
}

// MARK: Page

struct DemoPage: View {
    @State private var albums = sampleAlbums
    @State private var albumID: Album.ID?
    @State private var cardID: Card.ID?
    @State private var style = CoverSwipeStyle()
    @State private var tileSize = 150.0
    @State private var showsIndicator = true
    private let cards = (0..<50).map(Card.init)

    private var centredAlbum: Album? { albums.first { $0.id == albumID } ?? albums.first }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                section("Albums", note: "Click a side cover, drag, flick, use ← and →, or swipe sideways on a trackpad.") {
                    CoverSwipe(albums, selection: $albumID,
                               itemSize: CGSize(width: tileSize, height: tileSize), style: albumStyle,
                               accessibilityItemTitle: { "\($0.title) by \($0.artist)" }) { album in
                        AlbumCover(album: album)
                    }
                    .accessibilityLabel("Album")
                    VStack(spacing: 2) {
                        Text(centredAlbum?.title ?? "No albums").font(.headline)
                        Text(centredAlbum?.artist ?? " ").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    HStack {
                        Button("First") { albumID = albums.first?.id }
                        Button("Random") { albumID = albums.randomElement()?.id }
                        Button("Last") { albumID = albums.last?.id }
                        Divider().frame(height: 16)
                        Button("Remove centred") { albums.removeAll { $0.id == (centredAlbum?.id) } }
                            .disabled(albums.isEmpty)
                        Button("Restore all") { albums = sampleAlbums }
                    }
                    .frame(maxWidth: .infinity)
                }

                section("Style", note: "CoverSwipeStyle and the item size, applied live to the albums.") {
                    Grid(alignment: .leading, verticalSpacing: 8) {
                        slider("Tilt", $style.tilt, 0...1)
                        slider("Spacing", $style.spacing, 0...0.8)
                        slider("Eye distance", $style.eyeDistance, 200...1500, digits: 0)
                        slider("Drag multiplier", $style.dragMultiplier, 0.5...4)
                        slider("Visible range", $style.visibleRange, 1...6)
                        slider("Fade range", $style.fadeRange, 0...3)
                        slider("Item size", $tileSize, 80...240, digits: 0)
                    }
                    Toggle("Selection indicator", isOn: $showsIndicator)
                    Button("Reset style") { style = CoverSwipeStyle(); tileSize = 150; showsIndicator = true }
                }

                section("Fifty cards", note: "Many items, and the selection set from outside: \(cardID.map { "card \($0 + 1)" } ?? "none yet").") {
                    CoverSwipe(cards, selection: $cardID, itemSize: CGSize(width: 110, height: 110),
                               style: CoverSwipeStyle(tilt: 0.5, spacing: 0.25)) { card in
                        NumberCard(card: card)
                    }
                    .accessibilityLabel("Card")
                    Stepper("Card \((cardID ?? 0) + 1)",
                            onIncrement: { cardID = min((cardID ?? 0) + 1, cards.count - 1) },
                            onDecrement: { cardID = max((cardID ?? 0) - 1, 0) })
                        .frame(maxWidth: .infinity)
                }

                Text("Scroll down over either carousel: the page should scroll, not the carousel.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 400, alignment: .top)
            }
            .padding(24)
        }
        .frame(minWidth: 760, minHeight: 600)
    }

    private var albumStyle: CoverSwipeStyle {
        var style = style
        if showsIndicator {
            style.selectionIndicator = CoverSwipeSelectionIndicator(
                shape: RoundedRectangle(cornerRadius: 10), ring: Color.white,
                gapFill: Color(nsColor: .windowBackgroundColor))
        }
        return style
    }

    private func section(_ title: String, note: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold())
            Text(note).foregroundStyle(.secondary)
            content()
        }
    }

    private func slider(_ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>,
                        digits: Int = 2) -> some View {
        GridRow {
            Text(name)
            Slider(value: value, in: range).frame(width: 280)
            Text(value.wrappedValue, format: .number.precision(.fractionLength(digits))).monospacedDigit()
        }
    }
}

@main
struct CoverSwipeDemoApp: App {
    init() {
        // `swift run` starts a bare executable; make it a regular app with a Dock icon and menu bar.
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApplication.shared.activate() }
    }

    var body: some Scene {
        WindowGroup("CoverSwipe demo") { DemoPage() }
    }
}
