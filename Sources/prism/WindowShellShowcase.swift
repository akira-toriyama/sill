// prism — WindowShell bench. The window-shell factory builds a long-lived NSPanel
// whose KEY behavior / chrome / level / click-through are knobs and whose content is
// SwiftUI (NSHostingView). A shell is a real WINDOW — it cannot sit in a static
// screencapture of prism's main window — so the per-theme card shows an INLINE MOCK
// of a shell surface (themed panel + shadow), and a row of LIVE TRIGGERS spawns the
// REAL shell in each configuration. The triggers are the single-display verification
// checklist:
//   • key-on-demand  — the "editable" shell takes keyboard focus on demand: click
//     into its field and TYPE (incl. 日本語 IME) while it floats, without the host losing key.
//   • click-through  — the overlay passes mouse clicks through to whatever is beneath.
//   • Esc / outside-click dismiss — Esc / an outside click close a demo WHILE prism is the
//     active app; the click-through overlay deactivates prism the moment you click through,
//     so it is closed by the "dismiss all" button. "dismiss all" always works.
//   • every way to close (t-cgas) — a popover (glance's shape) that also closes on a
//     click in another app, on ⌘W once it is key, and on its close button. The host is
//     asked each time: "live shells" goes back to the count from before. The variant
//     that fades out by itself after 5 s is for a display that sleeps meanwhile
//     (`pmset displaysleepnow`): the panel must be gone before the display wakes.
//   • fade + auto-size — show/hide opacity fade; the auto-size shell fits its content.
//   • every display — the click-through overlay is one shell per display, because
//     macOS draws a window on one display only; attach or detach one and they follow.
//   • overlay shape (t-srfy) — `OverlayShell` + `ChildOverlayGlue`, the three shapes
//     facet's overlays take: a shadowed preview CARD beside a spot (click through it;
//     the shadow follows the rounded card, not a rectangle), a VEIL with two spotlit
//     slots placed from SCREEN rects via `overlayLocalRect` (the upper-left slot must
//     appear upper-left — a wrong flip mirrors it), and line-pets riding a host
//     window's border (drag and resize the host: the pets stay on its edge, the
//     resize included).
//   • blurred backdrop (t-b0qv) — a clear, borderless shell whose content sits on
//     `ThemedBackdropView`: in `system` whatever is behind it reads blurred, inside
//     the rounded outline only; in a theme with its own background it is opaque.
//
// prism imports no app View: this draws the REAL ThemeKit shell so the bench can't drift.

import AppKit
import SwiftUI
import Palette
import PaletteKit
import ThemeKit
import ThemeKitUI

// MARK: - Spawned demo content (SwiftUI — the shell hosts this via NSHostingView)

private struct ShellDemoContent: View {
    let p: ResolvedPalette
    let title: String
    let note: String
    var editable = false
    @ViewState private var text = ""

    private var surface: Color { Color(nsColor: p.background ?? .windowBackgroundColor) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(sysFont(13, weight: .bold))
                .foregroundColor(Color(nsColor: p.foreground))
            Text(note)
                .font(sysFont(10, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))
                .fixedSize(horizontal: false, vertical: true)
            if editable {
                ThemedTextFieldView(palette: p, placeholder: "type here — 日本語 IME too…",
                                    text: $text, surface: p.background)
                    .frame(height: 40)
            }
            Spacer(minLength: 0)
            Text("Esc · click outside to dismiss")
                .font(sysFont(8, design: .monospaced))
                .foregroundColor(Color(nsColor: p.tertiary))
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(surface)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: p.primary), lineWidth: 1.5))
    }
}

/// Content on the theme's backdrop and nothing else, so the shell's clear window
/// shows what `ThemedBackdropView` does with what is behind it.
private struct ShellBackdropContent: View {
    let p: ResolvedPalette
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("blurred backdrop")
                .font(sysFont(13, weight: .bold))
                .foregroundColor(Color(nsColor: p.foreground))
            Text(p.vibrancyMaterial == nil
                 ? "this theme carries no material:\nthe backdrop is its own background."
                 : "this theme carries a material:\nwhat is behind the window reads blurred.")
                .font(sysFont(10, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .themedBackdrop(p, in: RoundedRectangle(cornerRadius: 24, style: .continuous),
                        bordered: true)
    }
}

private struct ShellOverlayContent: View {
    let p: ResolvedPalette
    let label: String
    var body: some View {
        ZStack {
            Color(nsColor: p.primary).opacity(0.10)
            Text(label)
                .font(sysFont(13, weight: .bold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.foreground))
                .padding(.horizontal, 18).padding(.vertical, 10)
                .background(Capsule().fill(Color(nsColor: p.background ?? .black).opacity(0.85)))
                .overlay(Capsule().stroke(Color(nsColor: p.primary), lineWidth: 1))
        }
    }
}

/// The hover-preview CARD (facet's off-screen window preview): a stand-in window
/// thumbnail, rounded, ringed in `primary`. Shown in a shadowed overlay, so the
/// window shadow must trace the rounded card.
private struct OverlayPreviewCard: View {
    let p: ResolvedPalette
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(Color(nsColor: p.muted)).frame(width: 7, height: 7)
                }
                Spacer()
            }
            .padding(8)
            .background(Color(nsColor: p.muted).opacity(0.25))
            VStack(alignment: .leading, spacing: 6) {
                ForEach([0.9, 0.7, 0.8, 0.5], id: \.self) { w in
                    Capsule().fill(Color(nsColor: p.foreground).opacity(0.35))
                        .frame(width: 220 * w, height: 6)
                }
                Text("hover preview · click through me")
                    .font(sysFont(10, weight: .semibold, design: .monospaced))
                    .foregroundColor(Color(nsColor: p.foreground))
                    .padding(.top, 4)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: p.background ?? .windowBackgroundColor))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color(nsColor: p.primary), lineWidth: 2))
    }
}

/// The DnD prediction VEIL (facet's real-window drop preview): a dark veil over the
/// overlay with the slots cut out (even-odd), the dragged slot solid `primary`, the
/// reshaped one dashed `secondary`. The slots arrive in the overlay's CONTENT space
/// (`overlayLocalRect`), so they land exactly on their screen rects.
private struct OverlayVeil: View {
    let p: ResolvedPalette
    let dragged: CGRect
    let affected: CGRect
    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                var veil = Path(CGRect(origin: .zero, size: size))
                for slot in [dragged, affected] {
                    veil.addRoundedRect(in: slot, cornerSize: CGSize(width: 4, height: 4))
                }
                ctx.fill(veil, with: .color(.black.opacity(0.5)), style: FillStyle(eoFill: true))
                ctx.stroke(Path(roundedRect: dragged, cornerRadius: 4),
                           with: .color(Color(nsColor: p.primary)), lineWidth: 2)
                ctx.stroke(Path(roundedRect: affected, cornerRadius: 4),
                           with: .color(Color(nsColor: p.secondary)),
                           style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
            Text("veil · the solid slot must sit UPPER-LEFT  (Esc while prism active · or “dismiss all”)")
                .font(sysFont(11, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .offset(x: dragged.minX, y: dragged.maxY + 8)
        }
    }
}

// MARK: - Live shell controller (owns each spawned shell + its teardown)

@MainActor private final class ShellDemo: ObservableObject {
    /// One spawned shell plus everything that must die WITH it. Bundling these (vs.
    /// parallel arrays + a panel-only `forget`) is what makes a single dismiss stop the
    /// monitor + observer too, instead of leaking live NSEvent monitors / observers
    /// until `dismissAll()`.
    @MainActor private final class Live {
        var panels: [ShellPanel]
        let monitor: ShellDismissMonitor
        let reconfig: ScreenReconfigGlue?
        /// Whatever else must live and die with the shell (an `OverlayShell` riding
        /// it, its `ChildOverlayGlue`) — torn down before the shell fades.
        let extraTeardown: (() -> Void)?
        init(_ panels: [ShellPanel], _ monitor: ShellDismissMonitor, _ reconfig: ScreenReconfigGlue? = nil,
             extraTeardown: (() -> Void)? = nil) {
            self.panels = panels; self.monitor = monitor; self.reconfig = reconfig
            self.extraTeardown = extraTeardown
        }
        func teardown() {
            monitor.stop()
            reconfig?.stop()
            extraTeardown?()
            for panel in panels { ShellFade().fadeOut(panel) }
        }
    }
    /// Published for the bench's "live shells" line: the host's own view of what is
    /// up, which a panel that closed behind its back would not change.
    @Published private var live: [Live] = []
    var liveCount: Int { live.count }

    func dismissAll() {
        for l in live { l.teardown() }
        live.removeAll()
    }

    private func dismiss(_ entry: Live) {
        entry.teardown()
        live.removeAll { $0 === entry }
    }

    /// Put `content` in `panel` at `frame`, which holds whatever size the content would
    /// like: by default a hosting view sizes its window to its content.
    private func place<C: View>(_ content: C, in panel: ShellPanel, at frame: CGRect) {
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(frame, display: true)
    }

    private func centred(_ size: CGSize) -> CGRect {
        let vf = NSScreen.main?.visibleFrame ?? CGRect(origin: .zero, size: size)
        return CGRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    /// Spawn `content` in a shell built from `spec`, centred on the main screen, faded
    /// in, dismissable (Esc / outside click while prism is active, or "dismiss all").
    @discardableResult
    private func present<C: View>(_ spec: WindowShellSpec, size: CGSize, content: C,
                                  closesEveryWay: Bool = false) -> Live {
        let panel = makeWindowShell(spec)
        place(content, in: panel, at: centred(size))
        let mon = ShellDismissMonitor()
        mon.onOtherAppClick = closesEveryWay
        mon.onCommandW = closesEveryWay
        mon.onCloseButton = true            // whatever the chrome: `live` must hear of it
        let entry = Live([panel], mon)
        mon.start(panel: panel) { [weak self, weak entry] in
            guard let self, let entry else { return }
            self.dismiss(entry)
        }
        live.append(entry)
        ShellFade().fadeIn(panel)
        return entry
    }

    // The key behaviors + chromes, plus the click-through overlay.

    func editableOnDemand(_ p: ResolvedPalette) {
        present(WindowShellSpec(keyMode: .onDemand), size: CGSize(width: 380, height: 260),
                content: ShellDemoContent(p: p, title: "key-on-demand shell",
                                          note: "borderless · .nonactivatingPanel · onDemand key.\nClick the field and TYPE — the shell takes focus only because the field needs it.",
                                          editable: true))
    }

    func borderlessResizable(_ p: ResolvedPalette) {
        var spec = WindowShellSpec(keyMode: .onDemand)
        spec.resizable = true
        present(spec, size: CGSize(width: 380, height: 200),
                content: ShellDemoContent(p: p, title: "borderless · resizable",
                                          note: "borderless · .nonactivatingPanel · spec.resizable.\nDrag any edge or corner to resize — facet's tree panel shape."))
    }

    func blurredBackdrop(_ p: ResolvedPalette) {
        var spec = WindowShellSpec(keyMode: .onDemand)
        spec.resizable = true
        present(spec, size: CGSize(width: 420, height: 200), content: ShellBackdropContent(p: p))
    }

    func titledResizable(_ p: ResolvedPalette) {
        present(WindowShellSpec(keyMode: .always, chrome: .titled(resizable: true, closable: true),
                                nonactivating: false),
                size: CGSize(width: 420, height: 240),
                content: ShellDemoContent(p: p, title: "titled · resizable",
                                          note: ".titled + .resizable + .closable.\nDrag the title bar; drag an edge to resize."))
    }

    /// glance's popover: titled, above everything, key only once its content is clicked.
    func popover(_ p: ResolvedPalette, closesAfter delay: TimeInterval? = nil) {
        let spec = WindowShellSpec(keyMode: .onDemand,
                                   chrome: .titled(resizable: true, closable: true),
                                   level: .popUpMenu,
                                   collectionBehavior: [.canJoinAllSpaces, .fullScreenAuxiliary, .transient])
        let note = delay.map { "Fades out by itself in \(Int($0)) s." }
            ?? "Closes on a click in another app too,\non ⌘W once its field has key,\nand on its close button."
        let entry = present(spec, size: CGSize(width: 380, height: 260),
                            content: ShellDemoContent(p: p, title: "popover", note: note, editable: true),
                            closesEveryWay: true)
        guard let delay else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak entry] in
            guard let self, let entry, self.live.contains(where: { $0 === entry }) else { return }
            self.dismiss(entry)
        }
    }

    func hud(_ p: ResolvedPalette) {
        present(WindowShellSpec(chrome: .hud), size: CGSize(width: 360, height: 180),
                content: ShellDemoContent(p: p, title: "HUD panel",
                                          note: ".hudWindow translucent system chrome."))
    }

    func clickThroughOverlay(_ p: ResolvedPalette) {
        // One shell per display: macOS draws a window on one display only, so a single one
        // over the union of them leaves the others bare. Clicks pass through to apps
        // beneath. It is never-key + non-activating, so a LOCAL Esc monitor only fires
        // WHILE prism is the active app — the instant you click through, prism deactivates
        // and Esc no longer reaches it, so "dismiss all" is the guaranteed exit (a real
        // overlay app would wire its own global hotkey / event tap, which the library
        // leaves to the caller). A ScreenReconfigGlue rebuilds them when the display
        // arrangement changes.
        let spec = WindowShellSpec(level: .floating,
                                   collectionBehavior: [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary],
                                   clickThrough: true)
        let content = ShellOverlayContent(
            p: p, label: "click-through · one per display  (Esc while prism active · or “dismiss all”)")
        func cover(_ screens: [NSScreen]) -> [ShellPanel] {
            screens.map { screen in
                let panel = makeWindowShell(spec)
                place(content, in: panel, at: screen.frame)
                ShellFade().fadeIn(panel)
                return panel
            }
        }
        let panels = cover(NSScreen.screens)
        guard let first = panels.first else { return }
        let reconfig = ScreenReconfigGlue()
        let mon = ShellDismissMonitor()
        let entry = Live(panels, mon, reconfig)
        reconfig.start { [weak entry] in
            guard let entry else { return }
            for panel in entry.panels { panel.orderOut(nil) }
            entry.panels = cover(NSScreen.screens)
        }
        mon.start(panel: first, onOutsideClick: false) { [weak self, weak entry] in
            guard let self, let entry else { return }
            self.dismiss(entry)
        }
        live.append(entry)
    }

    // The overlay shape (t-srfy): OverlayShell — floor-2 shell, SwiftUI content.

    /// Register a free-standing overlay: Esc while prism is active (it is
    /// click-through, so no outside click ever lands on it) or "dismiss all".
    private func track<C: View>(_ overlay: OverlayShell<C>) {
        let mon = ShellDismissMonitor()
        let entry = Live([overlay.panel], mon)
        mon.start(panel: overlay.panel, onOutsideClick: false) { [weak self, weak entry] in
            guard let self, let entry else { return }
            self.dismiss(entry)
        }
        live.append(entry)
    }

    func overlayPreviewCard(_ p: ResolvedPalette) {
        guard let vf = NSScreen.main?.visibleFrame else { return }
        let size = CGSize(width: 280, height: 170)
        let overlay = OverlayShell(level: .statusBar, hasShadow: true, rootView: OverlayPreviewCard(p: p))
        overlay.show(at: CGRect(x: vf.midX + 40, y: vf.midY - size.height / 2,
                                width: size.width, height: size.height))
        track(overlay)
    }

    func overlayVeil(_ p: ResolvedPalette) {
        guard let vf = NSScreen.main?.visibleFrame else { return }
        // Both slots are SCREEN rects (bottom-left origin). The dragged one sits in
        // the screen's upper-left quadrant, the affected one lower-right of it.
        let dragged = CGRect(x: vf.minX + vf.width * 0.10, y: vf.maxY - vf.height * 0.40,
                             width: vf.width * 0.30, height: vf.height * 0.28)
        let affected = CGRect(x: vf.minX + vf.width * 0.45, y: vf.minY + vf.height * 0.12,
                              width: vf.width * 0.40, height: vf.height * 0.35)
        let overlay = OverlayShell(level: .statusBar,
                                   rootView: OverlayVeil(p: p,
                                                         dragged: overlayLocalRect(dragged, in: vf),
                                                         affected: overlayLocalRect(affected, in: vf)))
        overlay.show(at: vf)
        track(overlay)
    }

    func overlayPetsOnHost(_ p: ResolvedPalette) {
        // The host: an ordinary titled, resizable window to drag and resize.
        let host = makeWindowShell(WindowShellSpec(keyMode: .always,
                                                   chrome: .titled(resizable: true, closable: true),
                                                   nonactivating: false))
        place(ShellDemoContent(
            p: p, title: "host window · pets ride its border",
            note: "Drag me, resize me: the click-through overlay\n(ChildOverlayGlue, outset 24) follows; one lap stays 6 s."),
              in: host, at: centred(CGSize(width: 360, height: 220)))
        // The pets: a click-through overlay 24 pt larger than the host on every
        // side, walking the host's outer edge (inset == the outset), one lap per
        // 6 s however the host is resized (`lapSeconds`).
        let pad: CGFloat = 24
        let pets = OverlayShell(rootView: LinePetsView(pets: [.chomp, .ghost], inset: pad,
                                                       scale: 0.9, lapSeconds: 6))
        let glue = ChildOverlayGlue()
        let mon = ShellDismissMonitor()
        mon.onCloseButton = true
        let entry = Live([host], mon, extraTeardown: {
            glue.detach()
            pets.hide()
        })
        mon.start(panel: host) { [weak self, weak entry] in
            guard let self, let entry else { return }
            self.dismiss(entry)
        }
        live.append(entry)
        ShellFade().fadeIn(host)
        glue.attach(pets.panel, to: host, outset: pad)
    }
}

struct MockWindowShell: View, ShowcaseBench {
    var cellSpacing: CGFloat { 6 }
    let p: ResolvedPalette
    @StateObject private var demo = ShellDemo()

    private var surface: Color { Color(nsColor: p.background ?? .underPageBackgroundColor) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ThemeKit · WindowShell — the family's ONE parameterized AppKit window shell (key-mode / chrome / level / collectionBehavior / click-through), content via NSHostingView (SwiftUI). The card shows an INLINE MOCK of a shell surface; the LIVE TRIGGERS spawn the REAL shell so you can verify single-display behavior: key-on-demand typing, a borderless shell resized from its edges, click-through, Esc/outside-click dismiss, a popover with every way to close, fade, auto-size, and the OVERLAY shape (OverlayShell — a shadowed card, a veil placed from screen rects, pets riding a host window via ChildOverlayGlue at a fixed lap time). (With a 2nd display, the click-through overlay covers both, one shell on each.)")
                .font(sysFont(9, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 24) {
                cell("inline mock · a shell surface") {
                    ShellDemoContent(p: p, title: "shell surface", note: "themed content\nhosted in the panel")
                        .frame(width: 220, height: 132)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .shadow(color: .black.opacity(0.30), radius: 10, y: 5)
                }

                cell("inline mock · an overlay card") {
                    OverlayPreviewCard(p: p)
                        .frame(width: 220, height: 132)
                        .shadow(color: .black.opacity(0.30), radius: 10, y: 5)
                }

                cell("live triggers · spawn the real shell") {
                    VStack(alignment: .leading, spacing: 8) {
                        trigger("key-on-demand + text field") { demo.editableOnDemand(p) }
                        trigger("borderless · resizable")     { demo.borderlessResizable(p) }
                        trigger("blurred backdrop")           { demo.blurredBackdrop(p) }
                        trigger("titled · resizable")         { demo.titledResizable(p) }
                        trigger("popover · every way to close") { demo.popover(p) }
                        trigger("popover · fades out after 5 s") { demo.popover(p, closesAfter: 5) }
                        trigger("HUD panel")                  { demo.hud(p) }
                        trigger("click-through · every display") { demo.clickThroughOverlay(p) }
                        trigger("overlay · preview card (shadow)") { demo.overlayPreviewCard(p) }
                        trigger("overlay · veil from screen rects") { demo.overlayVeil(p) }
                        trigger("overlay · pets ride a host")    { demo.overlayPetsOnHost(p) }
                        Button { demo.dismissAll() } label: {
                            Text("dismiss all").font(sysFont(9, weight: .semibold, design: .monospaced))
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(Color(nsColor: p.tertiary))
                        .padding(.top, 2)
                        Text("live shells: \(demo.liveCount)")
                            .font(sysFont(9, design: .monospaced))
                            .foregroundColor(Color(nsColor: p.muted))
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(surface))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(nsColor: panelStroke(p)), lineWidth: 1))
    }

    @ViewBuilder
    private func trigger(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(sysFont(10, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.onPrimary()))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: p.primary)))
        }
        .buttonStyle(.plain)
    }
}
