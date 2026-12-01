#if DEBUG
import SwiftUI

/// App Store screenshot gallery, rendered by the app itself.
///
/// Each panel is one full screen on an iPhone 17 Pro Max simulator (1320 × 2868 px, the App Store's 6.9-inch size),
/// captured with `Tools/screenshot-tour.py --scenes store-central-park-gallery-1,…`. Because the panels embed live
/// copies of the real screens, Liquid Glass is the system's own and always matches the current app: change the app,
/// re-run the capture, and the gallery follows.
///
/// Building blocks (all below): `GalleryBackground`, `GalleryHeader`, `GalleryCaption`, `GalleryPhone`,
/// `LiveCutout` (a region of a live screen, enlarged) and `.galleryFloating` (shadow and glass backing).
struct StoreGalleryView: View {
    let panel: Int

    /// The panel number for a tour scene like `store-central-park-gallery-2`, or nil for other scenes.
    static func panel(for scene: String) -> Int? {
        guard scene.hasPrefix("store-central-park-gallery-") else { return nil }
        return Int(scene.split(separator: "-").last ?? "")
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            GalleryBackground(panel: panel)
            switch panel {
            case 1: mapPanel
            case 2: peoplePanel
            case 3: privacyPanel
            default: calibrationPanel
            }
        }
        .ignoresSafeArea()
        .statusBarHidden()
    }

    // MARK: Panels

    private var mapPanel: some View {
        ZStack(alignment: .topLeading) {
            GalleryHeader(title: "See where\neveryone is", subtitle: "One private map for the people you trust.")
            // The real map with the bar hidden: the enlarged bar below stands in for it. The pin button moves up so
            // it isn't tucked behind the enlarged bar.
            GalleryPhone(width: 287) {
                LiveScreen(options: .init(scene: "store-central-park-gallery-1", showsBar: false, bottomControlsLift: 125))
            }
            .position(x: 220, y: 263 + 318 - 16)
            LiveCutout(options: .init(scene: "store-central-park-gallery-1", showsMap: false, showsBottomControls: false),
                       region: CGRect(x: 12.3, y: 675.3, width: 254.3, height: 94.3), cornerRadius: 18.7, width: 367)
                .galleryFloating(cornerRadius: 18.7 * 367 / 254.3)
                // Ends just above where the phone's bottom corners begin, so the bottom of the iPhone shows below it.
                .position(x: 220, y: 758)
        }
    }

    private var peoplePanel: some View {
        let scale = 367 / 350.3
        return ZStack(alignment: .topLeading) {
            GalleryHeader(title: "Your people,\nat a glance", subtitle: "Folders and friend details, one tap away.")
            GalleryCaption("Sort friends into folders").offset(x: 36.7, y: 238)
            // The open folder and the bar, at their real distance apart.
            let folder = MainView.GalleryOptions(scene: "store-central-park-gallery-2-folder", showsMap: false, showsBottomControls: false)
            LiveCutout(options: folder, region: CGRect(x: 12.3, y: 496, width: 194, height: 167.3), cornerRadius: 28, width: 194 * scale)
                .galleryFloating(cornerRadius: 28 * scale)
                .offset(x: 36.7, y: 284)
            LiveCutout(options: folder, region: CGRect(x: 12.3, y: 675.3, width: 350.3, height: 95), cornerRadius: 18.7, width: 367)
                .galleryFloating(cornerRadius: 18.7 * scale)
                .offset(x: 36.7, y: 284 + (675.3 - 496) * scale)
            GalleryCaption("Check in, on iPhone or Android").offset(x: 36.7, y: 607)
            LiveCutout(options: .init(scene: "store-central-park-gallery-2-android", showsMap: false, showsBar: false, showsBottomControls: false),
                       region: CGRect(x: 12.3, y: 443.7, width: 350.3, height: 220), cornerRadius: 22.3, width: 367)
                .galleryFloating(cornerRadius: 22.3 * scale)
                .offset(x: 36.7, y: 653)
        }
    }

    private var privacyPanel: some View {
        ZStack(alignment: .topLeading) {
            GalleryHeader(title: "Choose who\ncan see you", subtitle: "You decide who sees you, and for how long.")
            GalleryCaption("Approve, deny, or block requests").offset(x: 36.7, y: 238)
            LiveCutout(content: RequestsView().environment(\.galleryGlass, true), region: Self.requestCard, cornerRadius: 16.7, width: 367)
                .galleryFloating(cornerRadius: 16.7 * 367 / Self.requestCard.width)
                .offset(x: 36.7, y: 284)
            GalleryCaption("Share for just this trip").offset(x: 36.7, y: 284 + Self.requestCard.height * 367 / Self.requestCard.width + 37)
            // The tile itself is a glass panel (in the app it's the sheet), with the controls' own cards in glass too.
            LiveCutout(content: TimedShareView().environment(\.galleryGlass, true), region: Self.timedControls, cornerRadius: 26, width: 333)
                .background(Color.clear.floatingSurface(in: RoundedRectangle(cornerRadius: 26 * 333 / Self.timedControls.width, style: .continuous)))
                .galleryFloating(cornerRadius: 26 * 333 / Self.timedControls.width)
                .offset(x: 53.7, y: 284 + Self.requestCard.height * 367 / Self.requestCard.width + 37 + 46)
        }
    }

    /// Where the request card and the timed-share controls sit inside their screens (points, 375 × 812 canvas).
    static let requestCard = CGRect(x: 20, y: 145, width: 335, height: 122)
    static let timedControls = CGRect(x: 7, y: 142, width: 361, height: 334)

    /// Not shipped in the gallery: shows the sheet screens whole with a 50 pt grid, to measure the regions above.
    private var calibrationPanel: some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(0..<2) { i in
                Group { if i == 0 { RequestsView() } else { TimedShareView() } }
                    .frame(width: 375, height: 812)
                    .overlay { CalibrationGrid() }
                    .scaleEffect(0.55, anchor: .topLeading)
                    .frame(width: 375 * 0.55, height: 812 * 0.55, alignment: .topLeading)
            }
        }
        .padding(.top, 40).padding(.leading, 8)
    }
}

// MARK: - Building blocks

/// Colours shared by every panel (Amidst's sky, navy and map greens).
enum GalleryColors {
    static let navy = Color(red: 0x12 / 255, green: 0x32 / 255, blue: 0x4F / 255)
    static let blue = Color(red: 0x2C / 255, green: 0x6C / 255, blue: 0x9C / 255)
    static let accent = Color(red: 0x5C / 255, green: 0xAE / 255, blue: 0xF1 / 255)
    static let shadow = navy.opacity(0.16)
}

/// One landscape across the whole gallery: sky to mint, rolling hills, cute trees, and a winding path along the bottom.
///
/// Everything is laid out in gallery-wide coordinates (each panel is 440 pt wide, plus a 24 pt allowance for the gap
/// the App Store shows between screenshots), so hills, trees and the path carry on from one panel into the next.
/// The path stays in the open strip below every tile (y ≈ 905–950) so it's never hidden; trees may sit behind tiles.
struct GalleryBackground: View {
    let panel: Int
    static let panelWidth: CGFloat = 440
    static let gap: CGFloat = 24
    private var originX: CGFloat { CGFloat(max(panel, 1) - 1) * (Self.panelWidth + Self.gap) }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(red: 0.90, green: 0.95, blue: 0.99), Color(red: 0.94, green: 0.97, blue: 0.95),
                                        Color(red: 0.87, green: 0.94, blue: 0.89)], startPoint: .top, endPoint: .bottom)
                hill(base: 772, amplitude: 22, wavelength: 520, phase: 0.4, height: h)
                    .fill(Color(red: 0.81, green: 0.92, blue: 0.79).opacity(0.8))
                ForEach(Array(Self.farTrees.enumerated()), id: \.offset) { _, t in tree(t, far: true) }
                hill(base: 832, amplitude: 16, wavelength: 410, phase: 1.9, height: h)
                    .fill(Color(red: 0.73, green: 0.88, blue: 0.67))
                ForEach(Array(Self.nearTrees.enumerated()), id: \.offset) { _, t in tree(t, far: false) }
                ForEach(Array(Self.fences.enumerated()), id: \.offset) { _, f in fence(from: f.0, to: f.1) }
                ForEach(Array(Self.benches.enumerated()), id: \.offset) { _, x in bench(at: x) }
                // The path: a soft edge, then the beige surface.
                path().stroke(Color(red: 0.86, green: 0.80, blue: 0.62).opacity(0.7), style: StrokeStyle(lineWidth: 17, lineCap: .round, lineJoin: .round))
                path().stroke(Color(red: 0.98, green: 0.93, blue: 0.79), style: StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round))
                ForEach(Array(Self.flowers.enumerated()), id: \.offset) { _, f in
                    Circle().fill(f.color).frame(width: 5, height: 5).position(x: f.x - originX, y: f.y)
                }
            }
        }
    }

    /// The path's centre line, winding gently: two waves of different lengths so it never looks mechanical.
    static func pathY(_ gx: CGFloat) -> CGFloat {
        928 + 5 * sin(2 * .pi * gx / 360 + 0.6) + 2 * sin(2 * .pi * gx / 170)
    }

    private func path() -> Path {
        Path { p in
            var x: CGFloat = -10
            p.move(to: CGPoint(x: x, y: Self.pathY(originX + x)))
            while x <= Self.panelWidth + 10 { x += 4; p.addLine(to: CGPoint(x: x, y: Self.pathY(originX + x))) }
        }
    }

    private func hill(base: CGFloat, amplitude: CGFloat, wavelength: CGFloat, phase: CGFloat, height: CGFloat) -> Path {
        Path { p in
            var x: CGFloat = -10
            func y(_ x: CGFloat) -> CGFloat { base + amplitude * sin(2 * .pi * (originX + x) / wavelength + phase) }
            p.move(to: CGPoint(x: x, y: y(x)))
            while x <= Self.panelWidth + 10 { x += 6; p.addLine(to: CGPoint(x: x, y: y(x))) }
            p.addLine(to: CGPoint(x: x, y: height)); p.addLine(to: CGPoint(x: -10, y: height)); p.closeSubpath()
        }
    }

    // MARK: Trees

    enum Kind { case round, pine, bush }
    struct Tree { let x: CGFloat; let y: CGFloat; let size: CGFloat; let kind: Kind }
    struct Flower { let x: CGFloat; let y: CGFloat; let color: Color }

    /// Far trees on the back hill (paler); near trees and bushes on the front hill, some straddling the seams.
    static let farTrees: [Tree] = [
        .init(x: 18, y: 770, size: 34, kind: .pine), .init(x: 120, y: 765, size: 28, kind: .round),
        .init(x: 300, y: 778, size: 30, kind: .round), .init(x: 395, y: 772, size: 36, kind: .pine),
        .init(x: 470, y: 760, size: 30, kind: .round), .init(x: 610, y: 782, size: 32, kind: .pine),
        .init(x: 760, y: 770, size: 28, kind: .round), .init(x: 905, y: 766, size: 34, kind: .pine),
        .init(x: 1010, y: 778, size: 30, kind: .round), .init(x: 1180, y: 770, size: 32, kind: .pine),
        .init(x: 1300, y: 762, size: 30, kind: .round),
    ]
    static let nearTrees: [Tree] = [
        .init(x: 14, y: 872, size: 52, kind: .round), .init(x: 418, y: 866, size: 56, kind: .pine),
        .init(x: 452, y: 884, size: 30, kind: .bush), .init(x: 488, y: 868, size: 48, kind: .round),
        .init(x: 862, y: 874, size: 52, kind: .round), .init(x: 916, y: 870, size: 58, kind: .pine),
        .init(x: 950, y: 888, size: 28, kind: .bush), .init(x: 1340, y: 872, size: 50, kind: .round),
        .init(x: 700, y: 896, size: 26, kind: .bush), .init(x: 1150, y: 896, size: 26, kind: .bush),
    ]
    /// Wooden fence runs (start and end x) and benches (x), just above the path in the open strip under the tiles.
    /// Panel 1: fence left, bench right. Panel 2: bench left, fence right. Panel 3: fence, bench, fence.
    static let fences: [(CGFloat, CGFloat)] = [(34, 124), (712, 840), (980, 1060), (1250, 1346)]
    static let benches: [CGFloat] = [300, 552, 1160]
    static let flowers: [Flower] = stride(from: CGFloat(8), to: 1368, by: 37).enumerated().map { i, x in
        let colors = [Color(red: 1, green: 0.78, blue: 0.35), Color(red: 1, green: 0.62, blue: 0.62), Color.white]
        return Flower(x: x, y: pathY(x) + (i % 2 == 0 ? 16 : -16) + CGFloat(i % 3) * 2, color: colors[i % 3])
    }

    private static let wood = Color(red: 0.60, green: 0.42, blue: 0.27)
    private static let woodLight = Color(red: 0.74, green: 0.55, blue: 0.36)

    /// A rail fence following the path's curve: evenly spaced posts (so the rails always stop on a post), two rails,
    /// and a slanted brace at each end, "/" on the left and "\\" on the right.
    @ViewBuilder private func fence(from start: CGFloat, to end: CGFloat) -> some View {
        let lift: CGFloat = 12            // how far above the path's centre line the fence stands
        let count = max(1, Int(((end - start) / 16).rounded()))
        let spacing = (end - start) / CGFloat(count)
        let posts = (0...count).map { start + CGFloat($0) * spacing }
        let ground: (CGFloat) -> CGFloat = { Self.pathY($0) - lift + 1 }
        let rail: (CGFloat, Int) -> CGFloat = { Self.pathY($0) - lift - 6 - CGFloat($1) * 7 }
        ZStack(alignment: .topLeading) {
            ForEach(0..<2) { r in
                Path { p in
                    var x = start
                    p.move(to: CGPoint(x: x - originX, y: rail(x, r)))
                    while x < end { x = min(end, x + 4); p.addLine(to: CGPoint(x: x - originX, y: rail(x, r))) }
                }
                .stroke(Self.woodLight, style: StrokeStyle(lineWidth: 2.6, lineCap: .butt))
            }
            // End braces: from the top rail at the end post down to the ground just outside it.
            Path { p in
                p.move(to: CGPoint(x: start - 9 - originX, y: ground(start - 9)))
                p.addLine(to: CGPoint(x: start - originX, y: rail(start, 1)))
                p.move(to: CGPoint(x: end + 9 - originX, y: ground(end + 9)))
                p.addLine(to: CGPoint(x: end - originX, y: rail(end, 1)))
            }
            .stroke(Self.wood, style: StrokeStyle(lineWidth: 3, lineCap: .round))
            ForEach(Array(posts.enumerated()), id: \.offset) { _, x in
                RoundedRectangle(cornerRadius: 1.2).fill(Self.wood)
                    .frame(width: 3.4, height: 18)
                    .position(x: x - originX, y: Self.pathY(x) - lift - 8)
            }
        }
    }

    /// A little park bench beside the path.
    @ViewBuilder private func bench(at x: CGFloat) -> some View {
        let y = Self.pathY(x) - 14
        ZStack {
            RoundedRectangle(cornerRadius: 1.5).fill(Self.woodLight).frame(width: 30, height: 4).offset(y: -9)   // backrest
            RoundedRectangle(cornerRadius: 1.5).fill(Self.wood).frame(width: 34, height: 4).offset(y: -1)        // seat
            HStack(spacing: 22) {
                Rectangle().fill(Self.wood).frame(width: 3, height: 9)
                Rectangle().fill(Self.wood).frame(width: 3, height: 9)
            }
            .offset(y: 5)
            HStack(spacing: 24) {   // back supports
                Rectangle().fill(Self.wood).frame(width: 2.4, height: 9)
                Rectangle().fill(Self.wood).frame(width: 2.4, height: 9)
            }
            .offset(y: -6)
        }
        .position(x: x - originX, y: y)
    }

    @ViewBuilder private func tree(_ t: Tree, far: Bool) -> some View {
        let leaf = far ? Color(red: 0.62, green: 0.82, blue: 0.58) : Color(red: 0.42, green: 0.72, blue: 0.40)
        let light = far ? Color(red: 0.72, green: 0.88, blue: 0.66) : Color(red: 0.56, green: 0.82, blue: 0.48)
        let trunk = Color(red: 0.62, green: 0.46, blue: 0.32).opacity(far ? 0.6 : 1)
        let s = t.size
        ZStack(alignment: .bottom) {
            switch t.kind {
            case .round:
                RoundedRectangle(cornerRadius: s * 0.04).fill(trunk).frame(width: s * 0.14, height: s * 0.42)
                ZStack {
                    Circle().fill(leaf).frame(width: s * 0.62).offset(x: -s * 0.17, y: s * 0.06)
                    Circle().fill(leaf).frame(width: s * 0.62).offset(x: s * 0.17, y: s * 0.06)
                    Circle().fill(leaf).frame(width: s * 0.72).offset(y: -s * 0.12)
                    Circle().fill(light).frame(width: s * 0.26).offset(x: -s * 0.12, y: -s * 0.2)
                }
                .offset(y: -s * 0.42)
            case .pine:
                RoundedRectangle(cornerRadius: s * 0.04).fill(trunk).frame(width: s * 0.12, height: s * 0.22)
                ForEach(0..<3) { k in
                    Triangle().fill(k == 0 ? light : leaf)
                        .frame(width: s * (0.42 + 0.16 * CGFloat(2 - k)), height: s * 0.36)
                        .offset(y: -s * (0.16 + 0.22 * CGFloat(2 - k)))
                }
            case .bush:
                ZStack {
                    Circle().fill(leaf).frame(width: s * 0.7).offset(x: -s * 0.3)
                    Circle().fill(leaf).frame(width: s * 0.9)
                    Circle().fill(leaf).frame(width: s * 0.7).offset(x: s * 0.3)
                    Circle().fill(light).frame(width: s * 0.25).offset(x: -s * 0.12, y: -s * 0.18)
                }
            }
        }
        .frame(width: s * 1.6, height: s * 1.6, alignment: .bottom)
        .position(x: t.x - originX, y: t.y - s * 0.8)
    }
}

private struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath() }
    }
}

/// The panel's headline, accent line and one-line subtitle.
struct GalleryHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 41, weight: .heavy, design: .rounded))
                .lineSpacing(-2)
                .foregroundStyle(GalleryColors.navy)
            Capsule().fill(GalleryColors.accent).frame(width: 43, height: 4.7).padding(.top, 11)
            Text(subtitle)
                .font(.system(size: 18.7, weight: .semibold, design: .rounded))
                .foregroundStyle(GalleryColors.blue)
                .padding(.top, 11)
        }
        .padding(.leading, 36.7)
        .padding(.top, 63)
    }
}

/// A subheader over a floating element.
struct GalleryCaption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 22, weight: .bold, design: .rounded))
            .foregroundStyle(GalleryColors.navy)
    }
}

/// A straight-on iPhone: a live screen at 375 × 812 points, scaled to `width`, in a dark bezel with a Dynamic Island
/// and a 9:41 status bar.
struct GalleryPhone<Screen: View>: View {
    let width: CGFloat
    @ViewBuilder var screen: Screen
    var body: some View {
        let scale = width / 375, height = 812 * scale, radius = 55 * scale
        ZStack(alignment: .top) {
            screen
                .frame(width: 375, height: 812)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: width, height: height, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            // Like a real iPhone: the time centred in the left "ear" beside the Dynamic Island, the icons in the right one,
            // both level with the island.
            HStack(spacing: 0) {
                Text("9:41").font(.system(size: 17 * scale, weight: .semibold))
                    .frame(maxWidth: .infinity)
                Color.clear.frame(width: 125 * scale)
                HStack(spacing: 5 * scale) {
                    Image(systemName: "wifi").font(.system(size: 15 * scale, weight: .semibold))
                    Image(systemName: "battery.100").font(.system(size: 17 * scale))
                }
                .frame(maxWidth: .infinity)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 12 * scale)
            .frame(height: 37 * scale)
            .padding(.top, 11 * scale)
            Capsule().fill(.black).frame(width: 125 * scale, height: 37 * scale).padding(.top, 11 * scale)
        }
        .frame(width: width, height: height)
        .padding(7)
        .background(RoundedRectangle(cornerRadius: radius + 7, style: .continuous).fill(Color(white: 0.11)))
        .overlay(RoundedRectangle(cornerRadius: radius + 7, style: .continuous).strokeBorder(Color(white: 0.45), lineWidth: 1.3))
        .background(ShadowOnly(cornerRadius: radius + 7))
    }
}

/// A live copy of the main screen laid out like a 375 × 812 point iPhone (same safe areas), for gallery panels.
struct LiveScreen: View {
    let options: MainView.GalleryOptions
    var body: some View {
        if #available(iOS 17, *) {
            MainView(gallery: options)
                .safeAreaPadding(EdgeInsets(top: 44, leading: 0, bottom: 34, trailing: 0))
        } else {
            MainView(gallery: options)
        }
    }
}

/// One region of a live screen, enlarged to `width`. With the map hidden, the region's Liquid Glass samples whatever is
/// behind it in the gallery.
struct LiveCutout<Content: View>: View {
    let content: Content
    let region: CGRect
    let cornerRadius: CGFloat
    let width: CGFloat

    init(content: Content, region: CGRect, cornerRadius: CGFloat, width: CGFloat) {
        self.content = content; self.region = region; self.cornerRadius = cornerRadius; self.width = width
    }

    var body: some View {
        let scale = width / region.width
        content
            .frame(width: 375, height: 812)
            .offset(x: -region.minX, y: -region.minY)
            .frame(width: region.width, height: region.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: width, height: region.height * scale, alignment: .topLeading)
            .allowsHitTesting(false)
    }
}

extension LiveCutout where Content == LiveScreen {
    init(options: MainView.GalleryOptions, region: CGRect, cornerRadius: CGFloat, width: CGFloat) {
        self.init(content: LiveScreen(options: options), region: region, cornerRadius: cornerRadius, width: width)
    }
}

/// A soft shadow outside a rounded rectangle only, so it never covers what glass inside should show through.
struct ShadowOnly: View {
    let cornerRadius: CGFloat
    var body: some View {
        GeometryReader { geo in
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            shape.fill(.black)
                .shadow(color: GalleryColors.shadow, radius: 14, y: 6)
                .mask {
                    Path { p in
                        p.addRect(CGRect(x: -100, y: -100, width: geo.size.width + 200, height: geo.size.height + 200))
                        p.addPath(shape.path(in: CGRect(origin: .zero, size: geo.size)))
                    }
                    .fill(style: FillStyle(eoFill: true))
                }
        }
    }
}

/// How much a floating glass element lets the gallery show through: a light veil under the glass (0 = clear glass,
/// 1 = solid white). The middle setting keeps the colours behind visible without hurting legibility.
let galleryGlassBacking: Double = 0.35

extension View {
    /// Floats an element over the gallery: a soft shadow, and a light veil under its glass.
    func galleryFloating(cornerRadius: CGFloat) -> some View {
        background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(.white.opacity(galleryGlassBacking)))
            .background(ShadowOnly(cornerRadius: cornerRadius))
    }
}

private struct CalibrationGrid: View {
    var body: some View {
        Canvas { ctx, size in
            for x in stride(from: 0, through: size.width, by: 50) {
                ctx.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) }, with: .color(.red.opacity(0.5)))
                ctx.draw(Text("\(Int(x))").font(.system(size: 14, weight: .bold)).foregroundColor(.red), at: CGPoint(x: x + 12, y: 10))
            }
            for y in stride(from: 0, through: size.height, by: 50) {
                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: .color(.blue.opacity(0.5)))
                ctx.draw(Text("\(Int(y))").font(.system(size: 14, weight: .bold)).foregroundColor(.blue), at: CGPoint(x: 16, y: y + 8))
            }
        }
        .allowsHitTesting(false)
    }
}
#endif
