import XCTest
import TestSupport
import SwiftUI
import AppKit
import ListCore
import Palette
import PaletteKit
@testable import ThemeKitUI

private typealias WL = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
private let wl = unsafeBitCast(dlsym(dlopen(nil, RTLD_NOW), "CGWindowListCreateImage")!, to: WL.self)

@MainActor
enum Probe {
    static let theme = resolve(Theme.dracula.spec)
    static let rows = (0 ..< 5).map { ListItem<String>(id: ["a", "b", "c", "d", "e"][$0], primary: "Row \($0)") }
    static func style(_ f: (inout ThemedListStyle) -> Void = { _ in }) -> ThemedListStyle {
        var s = ThemedListStyle(); s.density = .compact; s.selectionInk = .solidAccent; s.roundedSelection = true
        s.draggable = true; s.dragMode = .reorderBetween; s.showsScrollIndicators = false; s.highlightsDragGhost = true
        s.tiltsDragGhost = false; s.insertionLineInset = 7; s.insertionLineStaysInPointedRow = true; s.liftedRowOpacity = 0.5
        s.dragGhostInset = 0; s.dragGhostScale = 0.5; s.dragGhostOpacity = 0.9; s.holdsDragGhostWhereGrabbed = true
        f(&s); return s
    }
    static func trial(_ name: String, x: CGFloat = 280, highlight: String? = "a", refuse: Bool = false, pause: Bool = false,
                      _ f: (inout ThemedListStyle) -> Void = { _ in }) {
        var drops = 0, seen = 0
        var list = ThemedListView(items: rows, highlight: .constant(highlight), style: style(f), palette: theme, onDrop: { _, _ in drops += 1 })
        list = list.dropTargetValidator { _, _ in seen += 1; return !refuse }
        let w = OffscreenWindow(list, width: 300, height: 200)
        if pause { w.settle(); w.settle(); w.settle() }
        let before = w.picture
        DragTrace.log = []
        var shown = ""
        w.press(CGPoint(x: x, y: 13))
        for p in [CGPoint(x: x, y: 60), CGPoint(x: x + 10, y: 75)] { w.drag(to: p); shown += before.px != w.picture.px ? "L" : "-"; DragTrace.log.append("|") }
        w.settle(); shown += before.px != w.picture.px ? "L" : "-"; DragTrace.log.append("settled")
        w.release(CGPoint(x: x + 10, y: 75)); w.settle()
        print("ZP B \(name): \(shown) aimed=\(seen) drops=\(drops) \(DragTrace.log.joined(separator: " "))")
        w.close()
    }
    final class Model: ObservableObject { @Published var highlight: String? }
    struct Host: View {
        @ObservedObject var m: Model
        let items = (0 ..< 80).map { ListItem<String>(id: "\($0)", primary: "Row \($0)") }
        var body: some View { ThemedListView(items: items, highlight: $m.highlight, style: Probe.style(), palette: Probe.theme, onDrop: { _, _ in }) }
    }
    static func scrolledAway(click: Bool) {
        let m = Model(); let w = OffscreenWindow(Host(m: m), width: 300, height: 200)
        w.press(CGPoint(x: 100, y: 40)); w.drag(to: CGPoint(x: 100, y: 70)); w.settle()
        m.highlight = "60"; w.settle()
        w.drag(to: CGPoint(x: 100, y: 100)); w.release(CGPoint(x: 100, y: 100)); w.settle()
        if click { w.press(CGPoint(x: 5, y: 195)); w.release(CGPoint(x: 5, y: 195)) }
        w.close()
    }
    static func at(_ im: CGImage, _ fx: CGFloat, _ fy: CGFloat) -> String {
        let c = CGContext(data: nil, width: im.width, height: im.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(im, in: CGRect(x: 0, y: 0, width: im.width, height: im.height))
        let p = c.data!.assumingMemoryBound(to: UInt8.self) + Int(CGFloat(im.height) * fy) * c.bytesPerRow + Int(CGFloat(im.width) * fx) * 4
        return String(format: "%.2f/%.2f/%.2f", Double(p[0]) / 255, Double(p[1]) / 255, Double(p[2]) / 255)
    }
    static func colours(_ name: String, _ v: AnyView, _ size: CGSize, _ spots: [(CGFloat, CGFloat)]) {
        let w = NSWindow(contentRect: NSRect(origin: CGPoint(x: -5000, y: -5000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        let h = NSHostingView(rootView: v); w.contentView = h
        w.orderFrontRegardless(); h.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds)!; h.cacheDisplay(in: h.bounds, to: rep)
        let s = wl(.null, 8, UInt32(w.windowNumber), 1)?.takeRetainedValue()
        print("ZP A \(name): cache", spots.map { at(rep.cgImage!, $0.0, $0.1) }, "screen", spots.map { p in s.map { at($0, p.0, p.1) } ?? "none" })
        w.orderOut(nil)
    }
}

/// First in the bundle: a fresh process.
@MainActor final class AAProbeTests: XCTestCase {
    func testB() {
        Probe.trial("look"); Probe.trial("look again"); Probe.trial("look refused", refuse: true)
        Probe.trial("- liftedRowOpacity") { $0.liftedRowOpacity = nil }
        Probe.trial("- staysInPointedRow") { $0.insertionLineStaysInPointedRow = false }
        Probe.trial("- insertionLineInset") { $0.insertionLineInset = nil }
        Probe.trial("- ghostInset") { $0.dragGhostInset = 12 }
        Probe.trial("- ghostScale") { $0.dragGhostScale = 1 }
        Probe.trial("- ghostOpacity") { $0.dragGhostOpacity = 1 }
        Probe.trial("- holds") { $0.holdsDragGhostWhereGrabbed = false }
        Probe.trial("- highlightsDragGhost") { $0.highlightsDragGhost = false }
        Probe.trial("- solidAccent") { $0.selectionInk = .wash }
        Probe.trial("- rounded") { $0.roundedSelection = false }
        Probe.trial("- reorderBetween") { $0.dragMode = .both }
        Probe.trial("- focus") { $0.takesKeyboardFocus = false }
        Probe.trial("- focus, no highlight", highlight: nil) { $0.takesKeyboardFocus = false }
        func plain(_ f: (inout ThemedListStyle) -> Void = { _ in }) -> (inout ThemedListStyle) -> Void {
            var s = ThemedListStyle(); s.density = .compact; s.draggable = true; s.showsScrollIndicators = false; f(&s)
            return { $0 = s }
        }
        Probe.trial("plain", plain())
        Probe.trial("plain + reorderBetween", plain { $0.dragMode = .reorderBetween })
        Probe.trial("plain + reorderBetween + inset", plain { $0.dragMode = .reorderBetween; $0.insertionLineInset = 7 })
        Probe.trial("plain + reorderBetween + stays", plain { $0.dragMode = .reorderBetween; $0.insertionLineStaysInPointedRow = true })
        Probe.trial("plain + reorderBetween + lifted", plain { $0.dragMode = .reorderBetween; $0.liftedRowOpacity = 0.5 })
        Probe.trial("plain + lifted", plain { $0.liftedRowOpacity = 0.5 })
        Probe.trial("plain + ghostOpacity", plain { $0.dragGhostOpacity = 0.9 })
        Probe.trial("plain + ghostScale", plain { $0.dragGhostScale = 0.5 })
        Probe.trial("plain + holds", plain { $0.holdsDragGhostWhereGrabbed = true })
        func today(_ s: inout ThemedListStyle) {
            s.insertionLineStaysInPointedRow = false; s.liftedRowOpacity = nil; s.dragGhostInset = 12; s.dragGhostScale = 1
            s.dragGhostOpacity = 1; s.holdsDragGhostWhereGrabbed = false; s.showsReorderGrip = false; s.selectionMode = .none; s.takesKeyboardFocus = false
        }
        Probe.trial("wand today", today); Probe.trial("wand today, again", today)
        DragTrace.veil = 1; Probe.trial("look, static group"); Probe.trial("look, static group again")
        DragTrace.noScroll = true; Probe.trial("look, static group, no scroll"); DragTrace.veil = 0; Probe.trial("look, no scroll")
        DragTrace.noScroll = false; Probe.trial("look at the end")
    }
    func testAHosted() {
        func ghost(_ tilts: Bool, _ o: CGFloat, _ d: Density) -> AnyView {
            AnyView(ThemedListView(items: [ListItem<String>(id: "a", primary: "Title")],
                                   style: Probe.style { $0.density = d; $0.tiltsDragGhost = tilts; $0.dragGhostInset = 12; $0.dragGhostScale = 1; $0.dragGhostOpacity = o },
                                   palette: Probe.theme, preview: ListPreview(dragSource: "a")))
        }
        for tilts in [false, true] {
            for o in [1, 0.6] as [CGFloat] {
                let hosted = rasterizeHosted(ghost(tilts, o, .compact), width: 300, height: 200)
                let w = OffscreenWindow(ghost(tilts, o, .compact), width: 300, height: 200); let windowed = w.picture; w.close()
                func c(_ r: Raster) -> String { let k = CGFloat(r.w) / 300, p = r.at(Int(255 * k), Int(35 * k)); return String(format: "%.2f/%.2f/%.2f", p.r, p.g, p.b) }
                print("ZP H tilts=\(tilts) opacity=\(o): no window", c(hosted), "window", c(windowed))
            }
        }
    }
    func testA() {
        print("ZP", ProcessInfo.processInfo.operatingSystemVersionString, NSScreen.screens.map { "\($0.backingScaleFactor)x \($0.colorSpace?.localizedName ?? "")" })
        let box = Rectangle().fill(Color(red: 0, green: 0, blue: 1)).frame(width: 60, height: 40)
        func sh<V: View>(_ v: V) -> some View { v.shadow(color: .black.opacity(0.3), radius: 6, y: 2) }
        let cases: [(String, AnyView)] = [
            ("group.opacity", AnyView(box.compositingGroup().opacity(0.6))),
            ("shadow.group.opacity", AnyView(sh(box).compositingGroup().opacity(0.6))),
            ("group.shadow.group.opacity", AnyView(sh(box.compositingGroup()).compositingGroup().opacity(0.6))),
            ("shadow.group.group.opacity", AnyView(sh(box).compositingGroup().compositingGroup().opacity(0.6))),
            ("shadow.drawingGroup.opacity", AnyView(sh(box).padding(20).drawingGroup().opacity(0.6))),
            ("zstack{shadow}.group.opacity", AnyView(ZStack { Color.clear.frame(width: 90, height: 70); sh(box) }.compositingGroup().opacity(0.6))),
            ("back(shadow).group.opacity", AnyView(box.background(sh(box)).compositingGroup().opacity(0.6))),
            ("shadow.group.mask", AnyView(sh(box).padding(20).compositingGroup().mask(Color.black.opacity(0.6)))),
        ]
        for (n, v) in cases { Probe.colours(n, AnyView(ZStack { Color.white; v }), CGSize(width: 100, height: 80), [(0.5, 0.5), (0.5, 0.79)]) }
        for o in [1, 0.6] as [CGFloat] {
            for own in [true, false] {
                let s = Probe.style { $0.dragGhostInset = 12; $0.dragGhostScale = 1; $0.dragGhostOpacity = o; $0.highlightsDragGhost = own }
                Probe.colours("ghost \(o) own=\(own)", AnyView(ThemedListView(items: [ListItem(id: "a", primary: "Title")], style: s, palette: Probe.theme,
                                                               preview: ListPreview(dragSource: "a"))), CGSize(width: 300, height: 200), [(0.85, 35 / 200), (0.5, 22.5 / 200)])
            }
        }
        for own in [true, false] {
            Probe.colours("lifted row 0.5 own=\(own)", AnyView(ThemedListView(items: [ListItem(id: "a", primary: "Title")], style: Probe.style { if !own { $0.liftedRowOpacity = nil } },
                                                               palette: Probe.theme, preview: ListPreview(highlight: "a", dragSource: "a"))), CGSize(width: 300, height: 200), [(0.95, 5 / 200)])
        }
    }
}
