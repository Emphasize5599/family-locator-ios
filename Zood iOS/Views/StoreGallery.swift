#if DEBUG
import SwiftUI

/// Debug-only App Store artwork. The artwork contains live app views, including their native glass.
struct StoreGalleryView: View {
    @EnvironmentObject private var model: AppModel

    enum Display: String {
        case iphone, ipad
        case duoOuter = "duo-outer"
        case duoInner = "duo-inner"

        var points: CGSize {
            switch self {
            case .iphone: CGSize(width: 440, height: 956)
            case .ipad: CGSize(width: 1032, height: 1376)
            case .duoOuter: CGSize(width: 466, height: 678)
            case .duoInner: CGSize(width: 669, height: 951)
            }
        }

        var canvasWidth: CGFloat { 956 * points.width / points.height }
        var regular: Bool { self == .ipad || self == .duoInner }
        var sharingCaption: String {
            "Share from any platform, not just " + (self == .ipad ? "iPadOS" : "iOS")
        }
    }

    let panel: Int
    let display: Display

    init?(scene: String) {
        let prefix = "store-central-park-gallery-"
        guard scene.hasPrefix(prefix) else { return nil }
        let suffix = scene.dropFirst(prefix.count)
        guard let separator = suffix.lastIndex(of: "-") else {
            guard let panel = Int(suffix) else { return nil }
            self.panel = panel
            display = .iphone
            return
        }
        guard let display = Display(rawValue: String(suffix[..<separator])),
              let panel = Int(suffix[suffix.index(after: separator)...]) else { return nil }
        self.panel = panel
        self.display = display
    }

    var body: some View {
        GeometryReader { geometry in
            let width = display.canvasWidth
            let scale = min(geometry.size.width / width, geometry.size.height / 956)
            ZStack(alignment: .topLeading) {
                GalleryBackground(panel: panel, panelWidth: width)
                if display == .iphone {
                    switch panel {
                    case 1: mapPanel
                    case 2: peoplePanel
                    case 3: privacyPanel
                    default: calibrationPanel
                    }
                } else if display == .duoOuter {
                    foldedPanel
                } else {
                    widePanel
                }
            }
            .frame(width: width, height: 956, alignment: .topLeading)
            .clipped()
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: width * scale, height: 956 * scale, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .modifier(HidesGallerySystemOverlays())
    }

    // MARK: Panels

    private var mapPanel: some View {
        ZStack(alignment: .topLeading) {
            GalleryHeader(title: "See where\neveryone is", subtitle: "Your map. Even our servers\ncan't see it.")
            // The enlarged bar below stands in for the map's own bar.
            GalleryPhone(width: 287) {
                LiveScreen(options: .init(scene: "store-central-park-gallery-1", showsBar: false, showsBottomControls: false, showsTopControls: false))
            }
            .position(x: 220, y: 263 + 318 - 16 - 13)
            LiveCutout(options: .init(scene: "store-central-park-gallery-1", showsMap: false, showsBottomControls: false),
                       region: CGRect(x: 12.3, y: 675.3, width: 254.3, height: 94.3), cornerRadius: 18.7, width: 367)
                .galleryFloating(cornerRadius: 18.7 * 367 / 254.3)
                // Sits just above the phone's own bar, so the enlarged bar reads as a zoomed-in copy of it.
                .position(x: 220, y: 745)
        }
    }

    private var peoplePanel: some View {
        let scale = 367 / 350.3
        return ZStack(alignment: .topLeading) {
            GalleryHeader(title: "Your people,\nat a glance", subtitle: "Battery, place, and pace,\none tap away.")
            GalleryCaption("Sort friends into folders").offset(x: 36.7, y: 232)
            // The open folder and the bar, at their real distance apart.
            let folder = MainView.GalleryOptions(scene: "store-central-park-gallery-2-folder", showsMap: false, showsBottomControls: false)
            LiveCutout(options: folder, region: CGRect(x: 12.3, y: 496, width: 194, height: 167.3), cornerRadius: 28, width: 194 * scale)
                .galleryFloating(cornerRadius: 28 * scale)
                .offset(x: 36.7, y: 272)
            LiveCutout(options: folder, region: CGRect(x: 12.3, y: 675.3, width: 350.3, height: 95), cornerRadius: 18.7, width: 367)
                .galleryFloating(cornerRadius: 18.7 * scale)
                .offset(x: 36.7, y: 272 + (675.3 - 496) * scale)
            sharingCard(width: 367)
                .offset(x: 36.7, y: 579)
        }
    }

    private var privacyPanel: some View {
        ZStack(alignment: .topLeading) {
            GalleryHeader(title: "Choose who\ncan see you", subtitle: "Nobody sees you until you say yes.")
            GalleryCaption("Approve, deny, or block requests").offset(x: 36.7, y: 232)
            LiveCutout(content: RequestsView().environment(\.galleryGlass, true), region: Self.requestCard, cornerRadius: 16.7, width: 367)
                .galleryFloating(cornerRadius: 16.7 * 367 / Self.requestCard.width)
                .offset(x: 36.7, y: 272)
            GalleryCaption("Share for just this trip").offset(x: 36.7, y: 272 + Self.requestCard.height * 367 / Self.requestCard.width + 30)
            // The tile itself is a glass panel (in the app it's the sheet), with the controls' own cards in glass too.
            LiveCutout(content: TimedShareView().environment(\.galleryGlass, true), region: Self.timedControls, cornerRadius: 26, width: 333)
                .background(Color.clear.floatingSurface(in: RoundedRectangle(cornerRadius: 26 * 333 / Self.timedControls.width, style: .continuous)))
                .galleryFloating(cornerRadius: 26 * 333 / Self.timedControls.width)
                .offset(x: 53.7, y: 272 + Self.requestCard.height * 367 / Self.requestCard.width + 30 + 40)
        }
    }

    private var foldedPanel: some View {
        let cardWidth: CGFloat = 385
        let margin = (display.canvasWidth - cardWidth) / 2
        return ZStack(alignment: .topLeading) {
            switch panel {
            case 1:
                GalleryHeader(title: "See where\neveryone is", subtitle: "Your map. Even our servers\ncan't see it.")
                    .offset(x: margin - 36.7)
                wideMap
            case 2:
                // Two cards and the bar stack taller than panel 3, so they're a little smaller here: room under the
                // subtitle and above the fences. Left edge stays with the header.
                let stackWidth: CGFloat = 354
                GalleryHeader(title: "Your people,\nat a glance", subtitle: "Battery, place, and pace,\none tap away.")
                    .offset(x: margin - 36.7)
                VStack(alignment: .leading, spacing: 23) {
                    VStack(alignment: .leading, spacing: 12) {
                        GalleryCaption("Sort friends into folders")
                        folderCards(width: stackWidth, standaloneFolder: true)
                    }
                    // Not sharingCard(width:): that frames the caption to the card, and this one would wrap.
                    VStack(alignment: .leading, spacing: 15) {
                        GalleryCaption(display.sharingCaption)
                        friendCard(width: stackWidth)
                    }
                }
                .frame(width: cardWidth, alignment: .leading)   // captions keep the full width, so they don't wrap
                .offset(x: margin, y: 242)
            default:
                GalleryHeader(title: "Choose who\ncan see you", subtitle: "Nobody sees you until you say yes.")
                    .offset(x: margin - 36.7)
                VStack(alignment: .leading, spacing: 32) {
                    VStack(alignment: .leading, spacing: 12) {
                        GalleryCaption("Approve, deny, or block requests")
                        requestCard(width: cardWidth)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        GalleryCaption("Share for just this trip")
                        timerCard(width: cardWidth)
                    }
                }
                .frame(width: cardWidth, alignment: .leading)
                .offset(x: margin, y: 242)
            }
        }
    }

    private var widePanel: some View {
        let width = display.canvasWidth
        let column = (width - 108) / 2
        return ZStack(alignment: .topLeading) {
            switch panel {
            case 1:
                GalleryHeader(title: "See where\neveryone is", subtitle: "Your map. Even our servers\ncan't see it.")
                wideMap
            case 2:
                GalleryHeader(title: "Your people,\nat a glance", subtitle: "Battery, place, and pace,\none tap away.")
                // Like panel 3: both cards centred at the same height, each caption hanging above its card.
                let folderScale = column / 350.3
                let folderHeight = (167.3 + 12 + 95) * folderScale
                let friendHeight = Self.friendCardHeight * column / 350
                cardColumn("Sort friends into folders", width: column, height: folderHeight) {
                    folderCards(width: column)
                }
                .position(x: 44 + column / 2, y: 550)
                cardColumn(display.sharingCaption, width: column, height: friendHeight) {
                    friendCard(width: column)
                }
                .position(x: width - 44 - column / 2, y: 550)
            default:
                GalleryHeader(title: "Choose who\ncan see you", subtitle: "Nobody sees you until you say yes.")
                let requestHeight = column * Self.requestCard.height / Self.requestCard.width
                let timerHeight = column * Self.timedControls.height / Self.timedControls.width
                cardColumn("Approve, deny, or block requests", width: column, height: requestHeight) {
                    requestCard(width: column)
                }
                .position(x: 44 + column / 2, y: 550)
                cardColumn("Share for just this trip", width: column, height: timerHeight) {
                    timerCard(width: column)
                }
                .position(x: width - 44 - column / 2, y: 550)
            }
        }
    }

    private var wideMap: some View {
        let width = display.canvasWidth
        let screen = display.points
        // Keep the folded cover visibly smaller than the unfolded portrait device in the gallery.
        let folded = display == .duoOuter
        let deviceHeight: CGFloat = folded ? 465 : 575
        let deviceWidth = deviceHeight * screen.width / screen.height
        let centerX = width * 0.555
        let barWidth = deviceWidth * (folded ? 1.27 : 0.82)
        let barCenter = folded ? centerX : centerX - deviceWidth * 0.22
        return ZStack(alignment: .topLeading) {
            GalleryWideDevice(display: display, width: deviceWidth) {
                LiveScreen(options: .init(scene: "store-central-park-gallery-1", showsBar: false,
                                          showsBottomControls: false, showsTopControls: false),
                           display: display)
            }
            .position(x: centerX, y: 550)

            LiveCutout(options: .init(scene: "store-central-park-gallery-1", showsMap: false, showsBottomControls: false),
                       region: CGRect(x: 12.3, y: 675.3, width: 254.3, height: 94.3), cornerRadius: 18.7, width: barWidth)
                .galleryFloating(cornerRadius: 18.7 * barWidth / 254.3)
                .position(x: barCenter, y: folded ? 695 : 744)
        }
    }

    private func folderCards(width: CGFloat, standaloneFolder: Bool = false) -> some View {
        let scene = "store-central-park-gallery-2" + (standaloneFolder ? "" : "-folder")
        let options = MainView.GalleryOptions(scene: scene, showsMap: false, showsBottomControls: false)
        let scale = width / 350.3
        return VStack(alignment: .leading, spacing: 12 * scale) {
            if standaloneFolder {
                MainView(gallery: .init(scene: scene, showsFolderOnly: true))
                    .environment(\.horizontalSizeClass, .compact)
                    .fixedSize()
                    .galleryFloating(cornerRadius: 24)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: 200 * scale, height: 167.3 * scale, alignment: .topLeading)
            } else {
                LiveCutout(options: options, region: CGRect(x: 12.3, y: 496, width: 194, height: 167.3),
                           cornerRadius: 28, width: 194 * scale)
                    .galleryFloating(cornerRadius: 28 * scale)
            }
            LiveCutout(options: options, region: CGRect(x: 12.3, y: 675.3, width: 350.3, height: 95),
                       cornerRadius: 18.7, width: width)
                .galleryFloating(cornerRadius: 18.7 * scale)
        }
    }

    private func sharingCard(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            GalleryCaption(display.sharingCaption)
            friendCard(width: width)
        }
        .frame(width: width, alignment: .leading)
    }

    @ViewBuilder private func friendCard(width: CGFloat) -> some View {
        if let jonah = model.friends.first(where: { $0.nickname == "Jonah" }) {
            // Laid out at an iPhone card's natural width, then scaled to the column, like the other cutouts.
            // Laid out at the narrower column width instead, the header ran out of room and wrapped the name
            // under the photo.
            let natural: CGFloat = 350
            let scale = width / natural
            FriendPanel(friendID: jonah.id, nicknameDraft: .constant(nil))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, -Spacing.medium)
                .frame(width: natural)
                .environment(\.horizontalSizeClass, .compact)
                .galleryFloating(cornerRadius: 24)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: width, height: Self.friendCardHeight * scale, alignment: .topLeading)
        }
    }

    private func requestCard(width: CGFloat) -> some View {
        LiveCutout(content: RequestsView().environment(\.galleryGlass, true),
                   region: Self.requestCard, cornerRadius: 16.7, width: width)
            .galleryFloating(cornerRadius: 16.7 * width / Self.requestCard.width)
    }

    private func timerCard(width: CGFloat) -> some View {
        let radius = 26 * width / Self.timedControls.width
        return LiveCutout(content: TimedShareView().environment(\.galleryGlass, true),
                          region: Self.timedControls, cornerRadius: 26, width: width)
            .background(Color.clear.floatingSurface(in: RoundedRectangle(cornerRadius: radius, style: .continuous)))
            .galleryFloating(cornerRadius: radius)
    }

    private func cardColumn<Card: View>(_ caption: String, width: CGFloat, height: CGFloat,
                                        @ViewBuilder card: () -> Card) -> some View {
        card()
            .frame(width: width, height: height)
            .overlay(alignment: .topLeading) {
                GalleryCaption(caption)
                    .frame(width: width, alignment: .leading)
                    .alignmentGuide(.top) { $0[.bottom] + 15 }
            }
    }

    /// The friend card's height at its natural 350 pt width, used to reserve its scaled space in wide panels.
    static let friendCardHeight: CGFloat = 208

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

private struct HidesGallerySystemOverlays: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16, *) {
            content.persistentSystemOverlays(.hidden)
        } else {
            content
        }
    }
}

/// Landscape creative asset for App Store search. The capture tool crops to this canvas before export.
struct StoreSearchArtwork: View {
    static let scene = "store-central-park-search-artwork"
    static let canvas = CGSize(width: 1200, height: 800)

    var body: some View {
        GeometryReader { geometry in
            let canvas = Self.canvas
            let scale = min(geometry.size.width / canvas.width, geometry.size.height / canvas.height)
            ZStack(alignment: .topLeading) {
                SearchParkBackground()
                copy.offset(x: 271, y: 283)

                GalleryPhone(width: 132) {
                    LiveScreen(options: .init(scene: Self.scene, showsBar: false,
                                              showsBottomControls: false, showsTopControls: false))
                }
                .position(x: 678, y: 400)

                LiveCutout(options: .init(scene: Self.scene, showsMap: false, showsBottomControls: false),
                           region: CGRect(x: 12.3, y: 675.3, width: 254.3, height: 94.3),
                           cornerRadius: 18.7, width: 168)
                    .galleryFloating(cornerRadius: 12.4)
                    .position(x: 678, y: 487)

                LiveCutout(content: TimedShareView().environment(\.galleryGlass, true),
                           region: StoreGalleryView.timedControls, cornerRadius: 26, width: 157)
                    .background(Color.clear.floatingSurface(in: RoundedRectangle(cornerRadius: 11.3)))
                    .galleryFloating(cornerRadius: 11.3)
                    .environment(\.horizontalSizeClass, .compact)
                    .position(x: 852, y: 407)
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .clipped()
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: canvas.width * scale, height: canvas.height * scale, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .preferredColorScheme(.light)
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Private location\nsharing")
                .font(.system(size: 42, weight: .heavy, design: .rounded))
                .lineSpacing(-5)
                .padding(.bottom, 2)
            Capsule()
                .fill(GalleryColors.accent)
                .frame(width: 45, height: 4)
                .padding(.bottom, 2)
            Label("Request live updates", systemImage: "location.fill")
            Label("Send timed links", systemImage: "clock")
        }
        .font(.system(size: 25, weight: .semibold, design: .rounded))
        .foregroundStyle(GalleryColors.navy)
        .fixedSize(horizontal: true, vertical: true)
    }
}

private struct SearchParkBackground: View {
    var body: some View {
        Canvas { context, _ in
            let terrain = Color(red: 0.75, green: 0.86, blue: 0.64)
            context.fill(Path(CGRect(origin: .zero, size: StoreSearchArtwork.canvas)), with: .color(terrain))
            let far = trail(from: CGPoint(x: -10, y: 158), through: [
                (CGPoint(x: 355, y: 180), CGPoint(x: 120, y: 118), CGPoint(x: 160, y: 248)),
                (CGPoint(x: 1210, y: 108), CGPoint(x: 760, y: 47), CGPoint(x: 965, y: 26)),
            ])
            var field = far
            field.addLine(to: CGPoint(x: 1210, y: 0))
            field.addLine(to: .zero)
            field.closeSubpath()
            context.fill(field, with: .color(Color(red: 0.81, green: 0.89, blue: 0.70)))

            let river = trail(from: CGPoint(x: 55, y: -15), through: [
                (CGPoint(x: 255, y: 319), CGPoint(x: 80, y: 86), CGPoint(x: 210, y: 180)),
                (CGPoint(x: 170, y: 598), CGPoint(x: 300, y: 461), CGPoint(x: 125, y: 513)),
                (CGPoint(x: 385, y: 822), CGPoint(x: 200, y: 668), CGPoint(x: 344, y: 756)),
            ])
            context.stroke(river, with: .color(Color(red: 0.88, green: 0.93, blue: 0.76)), lineWidth: 85)
            context.stroke(river, with: .color(Color(red: 0.63, green: 0.82, blue: 0.86)), lineWidth: 78)
            context.stroke(river.offsetBy(dx: 12, dy: 0),
                           with: .color(Color(red: 0.73, green: 0.87, blue: 0.89)), lineWidth: 19)
            let pond = trail(from: CGPoint(x: 937, y: 161), through: [
                (CGPoint(x: 1072, y: 228), CGPoint(x: 1000, y: 109), CGPoint(x: 1090, y: 150)),
                (CGPoint(x: 950, y: 264), CGPoint(x: 1054, y: 296), CGPoint(x: 981, y: 296)),
                (CGPoint(x: 937, y: 161), CGPoint(x: 903, y: 231), CGPoint(x: 893, y: 195)),
            ])
            context.fill(pond, with: .color(Color(red: 0.65, green: 0.84, blue: 0.87)))
            context.stroke(pond, with: .color(Color(red: 0.92, green: 0.94, blue: 0.78)), lineWidth: 4)

            let paths = [
                trail(from: CGPoint(x: -10, y: 480), through: [
                    (CGPoint(x: 514, y: 447), CGPoint(x: 250, y: 353), CGPoint(x: 319, y: 502)),
                    (CGPoint(x: 1210, y: 415), CGPoint(x: 733, y: 383), CGPoint(x: 887, y: 547)),
                ]),
                trail(from: CGPoint(x: 350, y: -10), through: [
                    (CGPoint(x: 535, y: 420), CGPoint(x: 424, y: 214), CGPoint(x: 447, y: 261)),
                    (CGPoint(x: 752, y: 814), CGPoint(x: 632, y: 534), CGPoint(x: 746, y: 644)),
                ]),
                trail(from: CGPoint(x: 926, y: -10), through: [
                    (CGPoint(x: 829, y: 531), CGPoint(x: 788, y: 163), CGPoint(x: 1033, y: 290)),
                    (CGPoint(x: 457, y: 812), CGPoint(x: 714, y: 646), CGPoint(x: 509, y: 602)),
                ]),
            ]
            for path in paths {
                context.stroke(path, with: .color(Color(red: 0.69, green: 0.78, blue: 0.57)), lineWidth: 6)
                context.stroke(path, with: .color(Color(red: 0.96, green: 0.94, blue: 0.81)), lineWidth: 4)
            }

            // Small groves frame the foreground and leave space around the type.
            for grove in [CGPoint(x: 113, y: 199), CGPoint(x: 463, y: 188), CGPoint(x: 684, y: 131),
                          CGPoint(x: 1094, y: 315), CGPoint(x: 1004, y: 636), CGPoint(x: 601, y: 692),
                          CGPoint(x: 366, y: 599), CGPoint(x: 117, y: 657)] {
                for index in 0..<15 {
                    let x = grove.x + CGFloat((index * 47) % 121 - 60)
                    let y = grove.y + CGFloat((index * 61) % 107 - 54)
                    let radius = CGFloat(3 + index % 5)
                    let shadow = CGRect(x: x - radius + 2, y: y - radius * 0.2, width: radius * 2, height: radius)
                    let crown = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 1.45)
                    context.fill(Path(ellipseIn: shadow), with: .color(Color(red: 0.53, green: 0.70, blue: 0.47)))
                    context.fill(Path(ellipseIn: crown), with: .color(Color(red: 0.63, green: 0.77, blue: 0.53)))
                }
            }
        }
        .overlay {
            RadialGradient(colors: [Color(red: 0.89, green: 0.95, blue: 0.97).opacity(0.9), .clear],
                           center: UnitPoint(x: 0.34, y: 0.49), startRadius: 45, endRadius: 352)
        }
    }

    private func trail(from start: CGPoint, through curves: [(CGPoint, CGPoint, CGPoint)]) -> Path {
        Path { path in
            path.move(to: start)
            for (end, control1, control2) in curves {
                path.addCurve(to: end, control1: control1, control2: control2)
            }
        }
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
/// Hills and paths are drawn across the whole strip. On wider formats the scenery is spaced across
/// more ground while trees, benches, and path strokes keep their proportions.
/// The path stays in the open strip below every tile (y ≈ 905–950) so it's never hidden; trees may sit behind tiles.
struct GalleryBackground: View {
    let panel: Int
    let panelWidth: CGFloat
    private static let originalPanelWidth: CGFloat = 440
    static let gap: CGFloat = 24
    private var originX: CGFloat { CGFloat(max(panel, 1) - 1) * (panelWidth + Self.gap) }

    private func expandedX(_ x: CGFloat) -> CGFloat {
        let section = (x / (Self.originalPanelWidth + Self.gap)).rounded(.down)
        let local = x - section * (Self.originalPanelWidth + Self.gap)
        return section * (panelWidth + Self.gap)
            + min(local, Self.originalPanelWidth) * panelWidth / Self.originalPanelWidth
            + max(0, local - Self.originalPanelWidth)
    }

    private var backHill: Hill {
        Hill(base: panelWidth > Self.originalPanelWidth ? 742 : 772, amplitude: 26, wavelength: 520, phase: 0.4)
    }

    private var frontHill: Hill {
        Hill(base: panelWidth > Self.originalPanelWidth ? 814 : 832, amplitude: 17, wavelength: 410, phase: 1.9)
    }

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(red: 0.90, green: 0.95, blue: 0.99), Color(red: 0.94, green: 0.97, blue: 0.95),
                                        Color(red: 0.87, green: 0.94, blue: 0.89)], startPoint: .top, endPoint: .bottom)
                hill(backHill, height: h)
                    .fill(Color(red: 0.81, green: 0.92, blue: 0.79).opacity(0.8))
                ForEach(Array(Self.farTrees.enumerated()), id: \.offset) { _, t in tree(t, far: true) }
                hill(frontHill, height: h)
                    .fill(Color(red: 0.73, green: 0.88, blue: 0.67))
                meadow
                ForEach(Array(Self.nearTrees.enumerated()), id: \.offset) { _, t in tree(t, far: false) }
                ForEach(Array(Self.fences.enumerated()), id: \.offset) { _, f in fence(from: expandedX(f.0), to: expandedX(f.1)) }
                ForEach(Array(Self.benches.enumerated()), id: \.offset) { _, x in bench(at: expandedX(x)) }
                // The path: a soft edge, then the beige surface.
                path().stroke(Color(red: 0.86, green: 0.80, blue: 0.62).opacity(0.7), style: StrokeStyle(lineWidth: 17, lineCap: .round, lineJoin: .round))
                path().stroke(Color(red: 0.98, green: 0.93, blue: 0.79), style: StrokeStyle(lineWidth: 13, lineCap: .round, lineJoin: .round))
                ForEach(Array(stride(from: CGFloat(8), to: 3 * panelWidth + 2 * Self.gap, by: 37).enumerated()), id: \.offset) { i, x in
                    Circle().fill(Self.flowerColors[i % Self.flowerColors.count]).frame(width: 5, height: 5)
                        .position(x: x - originX, y: Self.pathY(x) + (i % 2 == 0 ? 16 : -16) + CGFloat(i % 3) * 2)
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
            while x <= panelWidth + 10 { x += 4; p.addLine(to: CGPoint(x: x, y: Self.pathY(originX + x))) }
        }
    }

    private struct Hill {
        let base: CGFloat
        let amplitude: CGFloat
        let wavelength: CGFloat
        let phase: CGFloat

        func y(at x: CGFloat) -> CGFloat {
            base + amplitude * sin(2 * .pi * x / wavelength + phase)
        }
    }

    private func hill(_ hill: Hill, height: CGFloat) -> Path {
        Path { p in
            var x: CGFloat = -10
            p.move(to: CGPoint(x: x, y: hill.y(at: originX + x)))
            while x <= panelWidth + 10 {
                x += 6
                p.addLine(to: CGPoint(x: x, y: hill.y(at: originX + x)))
            }
            p.addLine(to: CGPoint(x: x, y: height))
            p.addLine(to: CGPoint(x: -10, y: height))
            p.closeSubpath()
        }
    }

    private var meadow: some View {
        Canvas { context, size in
            let start = Int((originX / 33).rounded(.down))
            let end = Int(((originX + size.width) / 33).rounded(.up))
            for i in start...end {
                let x = CGFloat(i) * 33 + CGFloat((i * 7) % 13)
                let y = min(frontHill.y(at: x) + CGFloat(12 + (i * 11) % 54), Self.pathY(x) - 29)
                let localX = x - originX
                let blades = Path { path in
                    path.move(to: CGPoint(x: localX - 4, y: y - 4))
                    path.addQuadCurve(to: CGPoint(x: localX, y: y), control: CGPoint(x: localX - 1, y: y - 3))
                    path.addQuadCurve(to: CGPoint(x: localX + 5, y: y - 5), control: CGPoint(x: localX + 2, y: y - 4))
                    path.move(to: CGPoint(x: localX, y: y))
                    path.addLine(to: CGPoint(x: localX + 1, y: y - 7))
                }
                context.stroke(blades, with: .color(Color(red: 0.38, green: 0.62, blue: 0.33).opacity(0.45)),
                               style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            }
        }
    }

    // MARK: Trees

    private enum Kind { case round, pine, bush }

    private struct Tree {
        let x: CGFloat
        let depth: CGFloat
        let size: CGFloat
        let kind: Kind

        init(_ x: CGFloat, _ depth: CGFloat, _ size: CGFloat, _ kind: Kind) {
            self.x = x
            self.depth = depth
            self.size = size
            self.kind = kind
        }
    }

    private static let farTrees: [Tree] = [
        .init(18, 17, 35, .pine), .init(53, 24, 25, .round), .init(105, 16, 30, .round),
        .init(149, 31, 22, .bush), .init(229, 21, 28, .pine), .init(304, 15, 33, .round),
        .init(346, 26, 24, .bush), .init(391, 18, 35, .pine), .init(427, 16, 30, .round),
        .init(487, 22, 35, .round), .init(533, 28, 26, .bush), .init(599, 15, 32, .pine),
        .init(650, 30, 25, .round), .init(698, 18, 34, .pine), .init(756, 27, 28, .round),
        .init(799, 36, 21, .bush), .init(855, 20, 37, .round), .init(903, 15, 34, .pine),
        .init(964, 22, 31, .pine), .init(1007, 28, 29, .round), .init(1057, 35, 26, .bush),
        .init(1118, 22, 34, .round), .init(1181, 17, 33, .pine), .init(1219, 27, 26, .round),
        .init(1270, 34, 27, .bush), .init(1321, 19, 35, .round), .init(1360, 18, 31, .pine),
    ]
    private static let nearTrees: [Tree] = [
        .init(14, 48, 54, .round), .init(77, 41, 30, .bush), .init(168, 28, 42, .pine),
        .init(259, 56, 26, .bush), .init(349, 36, 44, .round), .init(418, 32, 55, .pine),
        .init(452, 63, 30, .bush), .init(487, 36, 48, .round), .init(575, 47, 34, .bush),
        .init(677, 31, 51, .pine), .init(742, 42, 28, .bush), .init(863, 43, 54, .round),
        .init(916, 36, 57, .pine), .init(954, 54, 28, .bush), .init(1031, 31, 44, .round),
        .init(1132, 60, 29, .bush), .init(1200, 32, 51, .pine), .init(1265, 49, 32, .bush),
        .init(1341, 35, 53, .round),
    ]
    /// Wooden fence runs (start and end x) and benches (x), just above the path in the open strip under the tiles.
    /// Panel 1: fence left, bench right. Panel 2: bench left, fence right. Panel 3: fence, bench, fence.
    static let fences: [(CGFloat, CGFloat)] = [(34, 124), (712, 840), (980, 1060), (1250, 1346)]
    static let benches: [CGFloat] = [300, 552, 1160]
    private static let flowerColors: [Color] = [
        Color(red: 1, green: 0.78, blue: 0.35), Color(red: 1, green: 0.62, blue: 0.62), .white,
    ]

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
        let x = expandedX(t.x)
        let hillside = far ? backHill : frontHill
        let y = min(hillside.y(at: x) + t.depth, Self.pathY(x) - 28)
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
        .background(alignment: .bottom) {
            Ellipse()
                .fill(Color(red: 0.27, green: 0.47, blue: 0.22).opacity(far ? 0.12 : 0.19))
                .frame(width: s * 0.73, height: s * 0.17)
                .offset(x: s * 0.1, y: s * 0.065)
        }
        .position(x: x - originX, y: y - s * 0.8)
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
                .lineSpacing(-6)
                .foregroundStyle(GalleryColors.navy)
            Capsule().fill(GalleryColors.accent).frame(width: 43, height: 4.7).padding(.top, 8)
            Text(subtitle)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(GalleryColors.blue)
                .lineSpacing(-1)
                .frame(maxWidth: 367, alignment: .leading)   // wraps at the right margin, not the panel edge
                .padding(.top, 11)
        }
        .padding(.leading, 36.7)
        .padding(.top, 46)
    }
}

/// A subheader over a floating element.
struct GalleryCaption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 22, weight: .bold, design: .rounded))
            .fixedSize(horizontal: false, vertical: true)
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
            // The home indicator, like a real iPhone.
            Capsule().fill(.black).frame(width: 134 * scale, height: 5 * scale)
                .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 8 * scale)
        }
        .frame(width: width, height: height)
        .padding(7)
        .background(RoundedRectangle(cornerRadius: radius + 7, style: .continuous).fill(Color(white: 0.11)))
        .overlay(RoundedRectangle(cornerRadius: radius + 7, style: .continuous).strokeBorder(Color(white: 0.45), lineWidth: 1.3))
        .background(ShadowOnly(cornerRadius: radius + 7))
    }
}

/// Device artwork uses the display's native aspect ratio. Duo's status area runs down the right edge.
private struct GalleryWideDevice<Screen: View>: View {
    let display: StoreGalleryView.Display
    let width: CGFloat
    @ViewBuilder var screen: Screen

    var body: some View {
        let size = display.points
        let scale = width / size.width
        let height = size.height * scale
        let folded = display == .duoOuter
        let radius = display == .ipad ? 15.0 : (folded ? 24.0 : 29.0)
        let screenOutline = GalleryDeviceOutline(radius: radius, folded: folded)
        let bezelOutline = GalleryDeviceOutline(radius: radius + 5, folded: folded)
        ZStack(alignment: .topTrailing) {
            screen
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: width, height: height, alignment: .topLeading)

            if display != .ipad {
                VStack(spacing: 7) {
                    if display == .duoOuter {
                        Circle().fill(.black).frame(width: 35 * scale, height: 35 * scale)
                    }
                    Text("9:41").font(.system(size: 11, weight: .semibold))
                    Image(systemName: "wifi").font(.system(size: 10, weight: .semibold))
                    Image(systemName: "battery.100").font(.system(size: 11))
                }
                .foregroundStyle(.black)
                .padding(.top, 28 * scale)
                .padding(.trailing, width * 0.045)
            }

            Capsule().fill(.black.opacity(0.82))
                .frame(width: 134 * scale, height: 5 * scale)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 8 * scale)
        }
        .frame(width: width, height: height)
        .clipShape(screenOutline)
        .padding(5)
        .padding(.leading, folded ? 6 : 0)
        .background {
            bezelOutline.fill(Color(white: 0.11))
            if folded {
                Rectangle()
                    .fill(LinearGradient(colors: [Color(white: 0.48), Color(white: 0.16)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipShape(bezelOutline)
            }
        }
        .overlay(bezelOutline.stroke(Color(white: 0.45), lineWidth: 1))
        .background(ShadowOnly(cornerRadius: radius + 5))
    }
}

/// The closed Duo has a straighter hinge edge and rounded outer corners.
private struct GalleryDeviceOutline: Shape {
    let radius: CGFloat
    let folded: Bool

    func path(in rect: CGRect) -> Path {
        guard folded else { return RoundedRectangle(cornerRadius: radius).path(in: rect) }
        let hinge: CGFloat = 4
        let left = rect.minX
        let right = rect.maxX
        let top = rect.minY
        let bottom = rect.maxY
        return Path { path in
            path.move(to: CGPoint(x: left + hinge, y: top))
            path.addLine(to: CGPoint(x: right - radius, y: top))
            path.addQuadCurve(to: CGPoint(x: right, y: top + radius), control: CGPoint(x: right, y: top))
            path.addLine(to: CGPoint(x: right, y: bottom - radius))
            path.addQuadCurve(to: CGPoint(x: right - radius, y: bottom), control: CGPoint(x: right, y: bottom))
            path.addLine(to: CGPoint(x: left + hinge, y: bottom))
            path.addQuadCurve(to: CGPoint(x: left, y: bottom - hinge), control: CGPoint(x: left, y: bottom))
            path.addLine(to: CGPoint(x: left, y: top + hinge))
            path.addQuadCurve(to: CGPoint(x: left + hinge, y: top), control: CGPoint(x: left, y: top))
            path.closeSubpath()
        }
    }
}

/// A live copy of the main screen laid out like a 375 × 812 point iPhone (same safe areas), for gallery panels.
struct LiveScreen: View {
    let options: MainView.GalleryOptions
    var display: StoreGalleryView.Display = .iphone

    var body: some View {
        if #available(iOS 17, *) {
            MainView(gallery: options)
                .environment(\.horizontalSizeClass, display.regular ? .regular : .compact)
                .safeAreaPadding(EdgeInsets(top: display == .iphone ? 44 : 24, leading: 0, bottom: 34, trailing: 0))
        } else {
            MainView(gallery: options)
                .environment(\.horizontalSizeClass, display.regular ? .regular : .compact)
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
