// prism — the LIVE line-pet sprite bench (a CONSUMER of ThemeKitUI).
//
// PixelArt is pure pixel geometry (`PixelSprite`, `pacManCells`) and Effects
// owns the blitter (`drawPixelSprite` / `drawPacMan`). The live hosts are the
// public `ThemeKitUI` views:
//   • `PixelSpriteView`   — one (optionally animated) sprite;
//   • `LinePetsView`      — pets lapping the border.
// prism drives those public views (drift-zero, the #16 pattern). What stays
// in-tree here is only `PacManView`, a large specimen of the `drawPacMan`
// blitter that `drawLinePets` uses.
//
// The colours are INTRINSIC to the sprites (always arcade yellow / red / blue),
// so the card reads identically across every theme. `PRISM_PET_T` (absolute
// seconds) freezes a deterministic frame (passed to each view's `frozen` seam).

import SwiftUI
import AppKit
import PaletteKit   // ResolvedPalette
import PixelArt     // mouthHalfRad, chompMouthFrames/Hz
import Motion       // ThemedTransition.frameStep — the discrete sprite-swap sampler
import Effects      // CanonicalSprite, drawPacMan, chompPetCells, GhostLook
import ThemeKitUI   // PixelSpriteView, LinePetsView

/// `PRISM_PET_T` (absolute seconds) freezes every live view at one clock value
/// for a deterministic screenshot; absent it, the bench runs live.
private let petFreezeNow: Double? =
    ProcessInfo.processInfo.environment["PRISM_PET_T"].flatMap(Double.init)
private let petFreeze: FrozenFrame? = petFreezeNow.map(FrozenFrame.seconds)

// MARK: - The Pac-Man face (prism-local specimen)

/// Blits the Pac-Man face with its live flapping mouth, straight from
/// `drawPacMan`. `isFlipped` so row 0 draws at the TOP.
final class PacManNSView: NSView {
    var previewNow: Double?
    private let clockStart = CACurrentMediaTime()
    private var timer: Timer?

    override var isFlipped: Bool { true }

    private let cell: CGFloat = 6 * uiScale
    private let pad: CGFloat = 14 * uiScale

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { timer?.invalidate(); timer = nil; return }
        guard previewNow == nil, timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        NSColor(white: 0.04, alpha: 1).setFill()
        bounds.fill()

        let now = previewNow ?? (CACurrentMediaTime() - clockStart)
        let mouth = mouthHalfRad(phase: ThemedTransition.frameStep(
            now: now, hz: chompMouthHz, frames: chompMouthFrames))
        drawPacMan(diameterCells: chompPetCells, mouthHalfRad: mouth, cell: cell,
                   at: CGPoint(x: pad, y: pad))
    }
}

struct PacManView: NSViewRepresentable {
    func makeNSView(context: Context) -> PacManNSView {
        let v = PacManNSView()
        v.previewNow = petFreezeNow
        return v
    }
    func updateNSView(_ v: PacManNSView, context: Context) { v.needsDisplay = true }
}

// MARK: - The showcase mock (wired into Gallery's `.particles` family)

/// The PixelArt specimen for one theme card: the public sprite/pet views, driven
/// live (mouth flapping + ghost waddling), plus the in-tree Pac-Man face.
/// Theme-invariant by design.
struct MockPixelArt: View {
    let p: ResolvedPalette
    /// Bumped by the `↺ replay` button — re-identifies the live cards so they
    /// rebuild and restart their animation clocks from t=0.
    @ViewState private var replay = 0

    /// One black arcade panel wrapping a live view (the sprites read on near-black
    /// regardless of the card's theme).
    private func panel<V: View>(_ height: CGFloat, @ViewBuilder _ content: () -> V) -> some View {
        content()
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 7)
                .fill(Color(nsColor: NSColor(white: 0.04, alpha: 1))))
            .overlay(RoundedRectangle(cornerRadius: 7)
                .stroke(Color(nsColor: p.border), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 7))
    }

    private func caption(_ s: String) -> some View {
        Text(s)
            .font(sysFont(7.5, design: .monospaced))
            .foregroundColor(Color(nsColor: p.muted))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                liveDot
                Spacer(minLength: 6)
                replayButton
            }

            Text("PixelArt + Effects · line-pet sprites — pacManCells wedge + 14×14 ghost; mouth flaps 5 Hz, ghost waddles (Motion.frameStep)")
                .font(sysFont(9, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.muted))

            cards.id(replay)   // ↺ replay rebuilds every live card → clocks reset to t=0
        }
        .showcasePanel(p, stroke: p.border)
    }

    @ViewBuilder private var cards: some View {
        VStack(alignment: .leading, spacing: 9) {
            caption("PixelSpriteView (ThemeKitUI) — one crisp-cell sprite: the ghost's two skirt poses, live (Motion.frameStep):")
            panel(112 * uiScale) {
                HStack(alignment: .top, spacing: 20 * uiScale) {
                    PixelSpriteView(frames: CanonicalSprite.waddleFrames,
                                    hz: CanonicalSprite.waddleHz, cell: 6 * uiScale,
                                    frozen: petFreeze)
                }
                .padding(14 * uiScale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            caption("PixelSpriteView · directional — the four UPRIGHT Blinky gazes (up · right · down · left), each WADDLING live; only the pupils swivel toward travel (GhostLook):")
            panel(90 * uiScale) {
                HStack(alignment: .top, spacing: 20 * uiScale) {
                    ForEach([GhostLook.up, .right, .down, .left], id: \.self) { look in
                        PixelSpriteView(frames: CanonicalSprite.ghostFrames(look: look),
                                        hz: CanonicalSprite.waddleHz, cell: 3 * uiScale,
                                        frozen: petFreeze)
                    }
                }
                .padding(14 * uiScale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            caption("drawPacMan — the pac face (pacManCells) · intrinsic arcade palette · clock injected (PRISM_PET_T freezes):")
            panel(106 * uiScale) { PacManView() }

            caption("LinePetsView (ThemeKitUI) — chomp + ghost lap the border at a small scale:")
            panel(96 * uiScale) {
                LinePetsView(pets: [.chomp, .ghost], inset: 18 * uiScale,
                             scale: 1.6 * uiScale, speed: 70 * uiScale, frozen: petFreeze)
            }

            caption("LinePetsView · chaseGap — the same pets, twice as far apart (default 24 × scale):")
            panel(96 * uiScale) { spacedPets }
        }
    }

    private var spacedPets: LinePetsView {
        var pets = LinePetsView(pets: [.chomp, .ghost], inset: 18 * uiScale,
                                scale: 1.6 * uiScale, speed: 70 * uiScale, frozen: petFreeze)
        pets.chaseGap = 48 * 1.6 * uiScale
        return pets
    }

    private var replayButton: some View {
        Button { replay += 1 } label: {
            Text("↺ replay")
                .font(sysFont(9, weight: .bold, design: .monospaced))
                .foregroundColor(Color(nsColor: p.primary))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(nsColor: p.primary), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("最初から再生")
    }

    private var liveDot: some View {
        let accent = Color(nsColor: p.primary)
        return HStack(spacing: 3) {
            Circle().fill(accent).frame(width: 6 * uiScale, height: 6 * uiScale)
                .shadow(color: accent, radius: 3)
            Text("live").font(sysFont(8, weight: .bold, design: .monospaced))
                .foregroundColor(accent.opacity(0.9))
        }
    }
}
