import MapKit
import SwiftUI

/// What the map should do next. Bumping `id` re-runs the command even if it's the same kind.
struct MapCommand: Equatable {
    enum Kind: Equatable {
        case followUser
        case northUp
        case focus(latitude: Double, longitude: Double)
        case recenter(latitude: Double, longitude: Double)
    }
    var kind: Kind
    var id = UUID()
}

/// Where on screen a selected friend should end up, in window coordinates. The camera centres them in the open map
/// area: between the map's top and the card's top, and beside the card on wide layouts.
struct MapFocusArea: Equatable {
    /// The top of the friend bar.
    var barTop: CGFloat?
    /// Top of the measured friend card, in window coordinates.
    var cardTop: CGFloat?
    var unobstructedTop: CGFloat?
    /// The friend card's right edge, on wide layouts where the card sits beside the open area. Nil centres horizontally.
    var cardTrailing: CGFloat?
}

/// MKMapView wrapper (SwiftUI's annotation-builder `Map` needs iOS 17; this app supports iOS 15).
struct FriendMapView: UIViewRepresentable {
    let friends: [Friend]
    /// The friend whose card is open; their pin is drawn above any pins it overlaps.
    var selectedID: Data? = nil
    let command: MapCommand?
    let onSelect: (Data) -> Void
    /// Tap on the map itself (not a pin), used to close the friend card.
    var onBackgroundTap: () -> Void = {}
    var onHeadingChanged: (Double) -> Void = { _ in }
    /// Where to put a selected friend on screen (see `MapFocusArea`).
    var focusArea = MapFocusArea()

    final class MapView: MKMapView {
        var onSizeChanged: (() -> Void)?
        private var lastSize = CGSize.zero

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != lastSize else { return }
            lastSize = bounds.size
            onSizeChanged?()
        }
    }

    func makeUIView(context: Context) -> MapView {
        let map = MapView()
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.showsCompass = false
        map.showsScale = true
        map.showsBuildings = true
        map.isPitchEnabled = true
        let camera = map.camera
        camera.pitch = context.coordinator.preferredPitch
        map.setCamera(camera, animated: false)
        map.pointOfInterestFilter = .excludingAll
        map.register(FriendAnnotationView.self, forAnnotationViewWithReuseIdentifier: FriendAnnotationView.reuseID)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.mapTapped(_:)))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)
        // Keep the Apple Maps logo and Legal link clear of the friend bar overlay.
        map.layoutMargins = UIEdgeInsets(top: 0, left: 8, bottom: 110, right: 8)
        return map
    }

    func updateUIView(_ map: MapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onSelect = onSelect
        coordinator.onBackgroundTap = onBackgroundTap
        coordinator.onHeadingChanged = onHeadingChanged
        coordinator.focusArea = focusArea
        coordinator.sync(friends: friends, on: map)
        coordinator.raise(selectedID, on: map)
        let command = command
        let selectedFriend = friends.first { $0.id == selectedID }
        let updateCamera = { [weak map, weak coordinator] in
            guard let map, let coordinator else { return }
            coordinator.updateCamera(on: map, command: command, selectedFriend: selectedFriend)
        }
        map.onSizeChanged = updateCamera
        updateCamera()
    }

    static func dismantleUIView(_ map: MapView, coordinator: Coordinator) {
        coordinator.stopFlight()
        map.onSizeChanged = nil
        map.delegate = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        var onSelect: (Data) -> Void
        var onBackgroundTap: () -> Void = {}
        var onHeadingChanged: (Double) -> Void = { _ in }
        private var lastHeading: Double = 0
        private var userPinRaised = false
        private var pitchBeforeGesture: CGFloat?
        private static let pitchPreference = "friendMapPitchV2"
        private var needsInitialViewport = true
        private var followsUser = true
        var preferredPitch: CGFloat {
            (UserDefaults.standard.object(forKey: Self.pitchPreference) as? NSNumber)
                .map { CGFloat($0.doubleValue) } ?? 45
        }
        var lastCommand: MapCommand?
        private var followedFriendID: Data?
        private var cameraSelectionID: Data?
        private var lastFriendPoint: MKMapPoint?
        // MapKit can render a wider rect than requested, depending on the screen and map insets.
        private var settledFriendScale: Double?
        private var flight: Flight?
        private var displayLink: CADisplayLink?
        private weak var flyingMap: MKMapView?

        // MapLibre uses a 512-point world at zoom 0. Zoom 15 is the Android app's street-level floor.
        private static let mapLibreStreetScale = 512.0 * Double(1 << 15)
        private static let globeWidth = MKMapRect.world.size.width

        private struct Flight {
            let start: MKMapPoint
            let end: MKMapPoint
            let startWidth: Double
            let endWidth: Double
            let aspect: Double
            let path: ZoomPath?
            let startedAt: CFTimeInterval
            let liftForCard: Bool
        }

        /// The van Wijk–Nuij path used for a map flight. A distant target naturally widens the view mid-flight.
        private struct ZoomPath {
            private static let rho = 1.42
            private let startWidth: Double
            private let distance: Double
            private let startR: Double
            private let endR: Double

            init?(startWidth: Double, endWidth: Double, distance: Double) {
                guard distance > max(startWidth, endWidth) * 0.001 else { return nil }
                self.startWidth = startWidth
                self.distance = distance
                let rhoSquared = Self.rho * Self.rho
                let projected = rhoSquared * distance
                let delta = endWidth * endWidth - startWidth * startWidth
                startR = -asinh((delta + projected * projected) / (2 * startWidth * projected))
                endR = -asinh((delta - projected * projected) / (2 * endWidth * projected))
            }

            func sample(_ fraction: Double) -> (along: Double, width: Double) {
                let r = startR + (endR - startR) * fraction
                let coshStart = cosh(startR)
                let width = startWidth * coshStart / cosh(r)
                let along = startWidth * (coshStart * tanh(r) - sinh(startR))
                    / (Self.rho * Self.rho * distance)
                return (min(max(along, 0), 1), width)
            }
        }

        var focusArea = MapFocusArea()
        private var lastFollowFocusArea: MapFocusArea?

        private func focusPoint(_ map: MKMapView) -> CGPoint {
            let bounds = map.bounds
            let barTop = focusArea.barTop.map { map.convert(CGPoint(x: 0, y: $0), from: nil).y } ?? bounds.maxY - 110
            let cardTop = focusArea.cardTop.map { map.convert(CGPoint(x: 0, y: $0), from: nil).y } ?? barTop
            let top = focusArea.unobstructedTop.map { map.convert(CGPoint(x: 0, y: $0), from: nil).y } ?? bounds.minY
            let visibleTop = min(bounds.maxY, max(bounds.minY, top))
            let bottom = min(bounds.maxY, max(visibleTop, min(barTop, cardTop)))
            let x = focusArea.cardTrailing.map {
                let trailing = map.convert(CGPoint(x: $0, y: 0), from: nil).x
                return (min(bounds.maxX, max(bounds.minX, trailing)) + bounds.maxX) / 2
            } ?? bounds.midX
            return CGPoint(x: x, y: (visibleTop + bottom) / 2)
        }

        func updateCamera(on map: MKMapView, command: MapCommand?, selectedFriend: Friend?) {
            guard map.bounds.width > 1, map.bounds.height > 1 else { return }
            if cameraSelectionID != selectedFriend?.id {
                // Dismissing a card leaves the camera free to finish the move already in progress.
                if selectedFriend != nil, command == nil || command == lastCommand { stopFlight() }
                cameraSelectionID = selectedFriend?.id
                followedFriendID = selectedFriend?.id
                lastFriendPoint = nil
            }

            if selectedFriend != nil {
                followsUser = false
                needsInitialViewport = false
            } else if needsInitialViewport, let location = map.userLocation.location {
                updateUserCamera(on: map, location: location, animated: false)
            }
            let loc = selectedFriend?.location
            if let command, command != lastCommand {
                if selectedFriend != nil, focusArea.cardTop == nil {
                    switch command.kind {
                    case .focus, .recenter: return
                    default: break
                    }
                }
                lastCommand = command
                switch command.kind {
                case .northUp:
                    let camera = map.camera
                    guard camera.heading != 0 else { return }
                    stopFlight()
                    camera.heading = 0
                    map.setCamera(camera, animated: !UIAccessibility.isReduceMotionEnabled)
                case .followUser:
                    userPinRaised = true
                    raiseUserPin(on: map)
                    followedFriendID = nil
                    lastFriendPoint = nil
                    stopFlight()
                    followsUser = true
                    if let location = map.userLocation.location {
                        updateUserCamera(on: map, location: location, animated: true)
                    }
                case .focus(let lat, let lng):
                    followsUser = false
                    needsInitialViewport = false
                    userPinRaised = false
                    raiseUserPin(on: map)
                    followedFriendID = selectedFriend?.id
                    let point = MKMapPoint(CLLocationCoordinate2D(latitude: lat, longitude: lng))
                    lastFriendPoint = selectedFriend == nil ? nil : point
                    lastFollowFocusArea = focusArea
                    fly(map, to: point, liftForCard: selectedFriend != nil)
                case .recenter(let lat, let lng):
                    userPinRaised = false
                    raiseUserPin(on: map)
                    followedFriendID = selectedFriend?.id
                    let point = MKMapPoint(CLLocationCoordinate2D(latitude: lat, longitude: lng))
                    lastFriendPoint = point
                    lastFollowFocusArea = focusArea
                    stopFlight()
                    recenter(map, at: point)
                }
                return
            }

            guard followedFriendID != nil, followedFriendID == selectedFriend?.id, let loc, flight == nil else { return }
            let point = MKMapPoint(CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude))
            if let previous = lastFriendPoint {
                guard previous.x != point.x || previous.y != point.y || lastFollowFocusArea != focusArea else { return }
                lastFriendPoint = point
                lastFollowFocusArea = focusArea
                recenter(map, at: point)
            } else {
                lastFriendPoint = point
                lastFollowFocusArea = focusArea
                fly(map, to: point, liftForCard: true)
            }
        }

        private func recenter(_ map: MKMapView, at point: MKMapPoint, animated: Bool = true, weight: Double = 1) {
            let desired = focusPoint(map)
            let displayed = map.convert(point.coordinate, toPointTo: map)
            guard hypot(displayed.x - desired.x, displayed.y - desired.y) > 2 else { return }
            let underTarget = map.convert(desired, toCoordinateFrom: map)
            guard CLLocationCoordinate2DIsValid(underTarget) else { return }
            let flattened = MKMapPoint(underTarget)
            let center = MKMapPoint(map.centerCoordinate)
            let x = (center.x + weight * horizontalDelta(from: flattened.x, to: point.x) + Self.globeWidth)
                .truncatingRemainder(dividingBy: Self.globeWidth)
            let y = min(Self.globeWidth, max(0, center.y + weight * (point.y - flattened.y)))
            map.setCenter(MKMapPoint(x: x, y: y).coordinate, animated: animated && !UIAccessibility.isReduceMotionEnabled)
        }

        private func fly(_ map: MKMapView, to point: MKMapPoint, liftForCard: Bool) {
            let intendedWidth = flight?.endWidth
            let rect = map.visibleMapRect
            let width = min(max(projectedWidth(of: map) ?? rect.size.width, 1), Self.globeWidth)
            let aspect = Double(map.bounds.height / map.bounds.width)
            // Match Android zoom 15 at the screen center, using MapLibre's 512-point world tile scale.
            let streetWidth = streetLevelWidth(on: map)
            // Keep a tighter manual zoom, including when a new tap interrupts the zoomed-out part of a flight.
            let endWidth = max(1, min(intendedWidth ?? width, streetWidth))
            let start = MKMapPoint(map.centerCoordinate)
            let dx = horizontalDelta(from: start.x, to: point.x)
            // MapKit fits the requested view inside the layout margins, so the zoom it settles on is set by whichever
            // side of that smaller frame is the tighter fit.
            let margins = map.layoutMarginsGuide.layoutFrame
            let settledScale = max(endWidth / Double(margins.width), endWidth * aspect / Double(margins.height))
            let target = liftForCard ? focusPoint(map) : CGPoint(x: margins.midX, y: margins.midY)
            let end = MKMapPoint(x: start.x + dx + Double(margins.midX - target.x) * settledScale,
                                 y: point.y + Double(margins.midY - target.y) * settledScale)
            let camera = map.camera
            if liftForCard, camera.heading == 0 {
                // Android retains the current zoom when already close. Allow a small screen-space
                // tolerance so rounding, or another pin at the same place, doesn't restart the flight.
                let currentCenter = flight?.end ?? start
                let currentWidth = intendedWidth ?? width
                let settledWidth = (settledFriendScale ?? 0) * Double(map.bounds.width)
                let separation = hypot(horizontalDelta(from: currentCenter.x, to: end.x), end.y - currentCenter.y)
                if currentWidth <= max(endWidth, settledWidth) * 1.02,
                   separation <= endWidth * 16 / Double(map.bounds.width) {
                    if flight == nil { recenter(map, at: point) }
                    return
                }
            }
            stopFlight()
            let distance = hypot(dx, end.y - start.y)
            if camera.heading != 0 {
                camera.heading = 0
                map.setCamera(camera, animated: false)
            }

            if UIAccessibility.isReduceMotionEnabled {
                setViewport(map, center: end, width: endWidth, aspect: aspect)
                if liftForCard {
                    settledFriendScale = map.visibleMapRect.size.width / Double(map.bounds.width)
                    recenter(map, at: point, animated: false)
                }
                return
            }

            let path = ZoomPath(startWidth: width, endWidth: endWidth, distance: distance)
            flight = Flight(start: start, end: end, startWidth: width, endWidth: endWidth, aspect: aspect,
                            path: path, startedAt: CACurrentMediaTime(), liftForCard: liftForCard)
            flyingMap = map
            let link = CADisplayLink(target: self, selector: #selector(animateFlight))
            displayLink = link
            link.add(to: .main, forMode: .common)
        }

        private func horizontalDelta(from start: Double, to end: Double) -> Double {
            let delta = (end - start).truncatingRemainder(dividingBy: Self.globeWidth)
            return abs(delta) > Self.globeWidth / 2 ? delta - copysign(Self.globeWidth, delta) : delta
        }

        static let flightDuration: CFTimeInterval = 0.4

        @objc private func animateFlight(_ link: CADisplayLink) {
            guard let flight, let map = flyingMap else { stopFlight(); return }
            // About as quick as Android's camera moves (MapLibre animates them in 300 ms).
            let fraction = min(max((link.timestamp - flight.startedAt) / Self.flightDuration, 0), 1)
            let eased = fraction * fraction * (3 - 2 * fraction)
            let frame = flight.path?.sample(eased)
            let along = frame?.along ?? eased
            let width = frame?.width ?? flight.startWidth * pow(flight.endWidth / flight.startWidth, eased)
            let point = MKMapPoint(x: flight.start.x + (flight.end.x - flight.start.x) * along,
                                   y: flight.start.y + (flight.end.y - flight.start.y) * along)
            let finished = fraction >= 1
            setViewport(map, center: finished ? flight.end : point,
                        width: finished ? flight.endWidth : width, aspect: flight.aspect)
            // Fold the projection correction into the end of the flight so there is no second camera move.
            if flight.liftForCard, followedFriendID != nil, let lastFriendPoint {
                let settling = min(max((fraction - 0.7) / 0.3, 0), 1)
                if settling > 0 {
                    let weight = settling * settling * (3 - 2 * settling)
                    recenter(map, at: lastFriendPoint, animated: false, weight: weight)
                }
            }
            if finished {
                if flight.liftForCard {
                    settledFriendScale = map.visibleMapRect.size.width / Double(map.bounds.width)
                    lastFollowFocusArea = focusArea
                }
                stopFlight()
            }
        }

        func mapView(_ mapView: MKMapView, didUpdate userLocation: MKUserLocation) {
            guard let location = userLocation.location else { return }
            updateUserCamera(on: mapView, location: location, animated: false)
        }

        private func updateUserCamera(on map: MKMapView, location: CLLocation, animated: Bool) {
            guard followsUser, map.bounds.width > 1, map.bounds.height > 1,
                  CLLocationCoordinate2DIsValid(location.coordinate) else { return }
            if needsInitialViewport {
                needsInitialViewport = false
                setViewport(map, center: MKMapPoint(location.coordinate), width: streetLevelWidth(on: map),
                            aspect: Double(map.bounds.height / map.bounds.width))
            } else {
                // Center-only changes keep the current distance, pitch, and heading.
                map.setCenter(location.coordinate, animated: animated && !UIAccessibility.isReduceMotionEnabled)
            }
        }

        private func streetLevelWidth(on map: MKMapView) -> Double {
            Self.globeWidth * Double(map.bounds.width) / Self.mapLibreStreetScale
        }

        private func projectedWidth(of map: MKMapView) -> Double? {
            let mid = CGPoint(x: map.bounds.midX, y: map.bounds.midY)
            let left = map.convert(CGPoint(x: mid.x - 20, y: mid.y), toCoordinateFrom: map)
            let right = map.convert(CGPoint(x: mid.x + 20, y: mid.y), toCoordinateFrom: map)
            guard CLLocationCoordinate2DIsValid(left), CLLocationCoordinate2DIsValid(right) else { return nil }
            let width = abs(horizontalDelta(from: MKMapPoint(left).x, to: MKMapPoint(right).x))
                * Double(map.bounds.width) / 40
            return width.isFinite && width > 0 ? width : nil
        }

        private func setViewport(_ map: MKMapView, center: MKMapPoint, width: Double, aspect: Double) {
            let worldWidth = Self.globeWidth
            let x = (center.x.truncatingRemainder(dividingBy: worldWidth) + worldWidth)
                .truncatingRemainder(dividingBy: worldWidth)
            let coordinate = MKMapPoint(x: x, y: min(max(center.y, 0), worldWidth)).coordinate
            let metersAcross = width * MKMetersPerMapPointAtLatitude(coordinate.latitude)
            // MapKit's perspective uses a vertical field of view of approximately 30°.
            let distance = max(1, metersAcross * aspect / (2 * tan(Double.pi / 12)))
            let camera = MKMapCamera(lookingAtCenter: coordinate, fromDistance: distance,
                                     pitch: preferredPitch, heading: 0)
            map.setCamera(camera, animated: false)
            if let rendered = projectedWidth(of: map), abs(rendered / width - 1) > 0.03 {
                // Account for the actual projection and available map area at this pitch.
                camera.centerCoordinateDistance *= min(2, max(0.5, width / rendered))
                map.setCamera(camera, animated: false)
            }
        }

        func stopFlight() {
            displayLink?.invalidate()
            displayLink = nil
            flyingMap = nil
            flight = nil
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            let heading = mapView.camera.heading
            guard heading != lastHeading else { return }
            lastHeading = heading
            DispatchQueue.main.async { [weak self] in
                guard let self, lastHeading == heading else { return }
                onHeadingChanged(heading)
            }
        }

        func mapView(_ mapView: MKMapView, regionWillChangeAnimated animated: Bool) {
            if mapView.subviews.first?.gestureRecognizers?.contains(where: {
                $0.state == .began || $0.state == .changed
            }) == true {
                if pitchBeforeGesture == nil { pitchBeforeGesture = mapView.camera.pitch }
                followedFriendID = nil
                followsUser = false
                needsInitialViewport = false
                stopFlight()
            }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            guard let pitchBeforeGesture else { return }
            self.pitchBeforeGesture = nil
            if abs(mapView.camera.pitch - pitchBeforeGesture) > 0.5 {
                UserDefaults.standard.set(Double(mapView.camera.pitch), forKey: Self.pitchPreference)
            }
        }

        private func raiseUserPin(on map: MKMapView) {
            guard let view = map.view(for: map.userLocation) else { return }
            view.zPriority = userPinRaised ? .max : .defaultUnselected
            if userPinRaised { view.superview?.bringSubviewToFront(view) }
        }

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            if userPinRaised { raiseUserPin(on: mapView) }
        }

        private var annotations: [Data: FriendAnnotation] = [:]
        private var circles: [Data: MKCircle] = [:]
        private var selectedID: Data?

        init(onSelect: @escaping (Data) -> Void) { self.onSelect = onSelect }

        @objc func mapTapped(_ recognizer: UITapGestureRecognizer) {
            guard let map = recognizer.view as? MKMapView else { return }
            // Ignore taps that land on a pin or the user's location; those are handled by didSelect.
            var hit = map.hitTest(recognizer.location(in: map), with: nil)
            while let view = hit {
                if view is MKAnnotationView { return }
                hit = view.superview
            }
            onBackgroundTap()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func sync(friends: [Friend], on map: MKMapView) {
            let located = friends.filter { $0.location != nil }
            let ids = Set(located.map(\.id))

            for (id, annotation) in annotations where !ids.contains(id) {
                map.removeAnnotation(annotation)
                annotations[id] = nil
            }
            for (id, circle) in circles where !ids.contains(id) {
                map.removeOverlay(circle)
                circles[id] = nil
            }

            for friend in located {
                guard let loc = friend.location else { continue }
                let coordinate = CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
                if let existing = annotations[friend.id] {
                    existing.coordinate = coordinate
                    if existing.friend != friend {
                        existing.friend = friend
                        (map.view(for: existing) as? FriendAnnotationView)?.configure(with: friend)
                    }
                } else {
                    let annotation = FriendAnnotation(friend: friend, coordinate: coordinate)
                    annotations[friend.id] = annotation
                    map.addAnnotation(annotation)
                }

                // Accuracy circle, only when it's big enough to mean something.
                if let old = circles[friend.id] {
                    map.removeOverlay(old)
                    circles[friend.id] = nil
                }
                if let accuracy = loc.accuracy, accuracy > 30 {
                    let circle = MKCircle(center: coordinate, radius: accuracy)
                    circles[friend.id] = circle
                    map.addOverlay(circle)
                }
            }
        }

        /// Brings the open friend's pin to the front. We deselect pins as soon as they're tapped (the card is
        /// our selection UI), so MapKit's own "selected pin on top" never applies; set the z-priority ourselves.
        func raise(_ id: Data?, on map: MKMapView) {
            guard id != selectedID else { return }
            let previous = selectedID
            selectedID = id
            for changed in [previous, id].compactMap({ $0 }) {
                guard let annotation = annotations[changed], let view = map.view(for: annotation) else { continue }
                view.zPriority = changed == id ? .max : .defaultUnselected
            }
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let annotation = annotation as? FriendAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: FriendAnnotationView.reuseID, for: annotation)
            (view as? FriendAnnotationView)?.configure(with: annotation.friend)
            // Reused views keep their old priority, so set it every time.
            view.zPriority = annotation.friend.id == selectedID ? .max : .defaultUnselected
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let annotation = view.annotation as? FriendAnnotation else { return }
            mapView.deselectAnnotation(annotation, animated: false)
            onSelect(annotation.friend.id)
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let circle = overlay as? MKCircle else { return MKOverlayRenderer(overlay: overlay) }
            let renderer = MKCircleRenderer(circle: circle)
            renderer.fillColor = UIColor(Color.zoodBlue).withAlphaComponent(0.15)
            renderer.strokeColor = UIColor(Color.zoodBlue).withAlphaComponent(0.5)
            renderer.lineWidth = 1
            return renderer
        }
    }
}

final class FriendAnnotation: NSObject, MKAnnotation {
    var friend: Friend
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var title: String? { friend.displayName }

    init(friend: Friend, coordinate: CLLocationCoordinate2D) {
        self.friend = friend
        self.coordinate = coordinate
    }
}

/// Round avatar pin: photo if the friend sent one, otherwise their initial.
final class FriendAnnotationView: MKAnnotationView {
    static let reuseID = "friend"
    private let size: CGFloat = 40

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: size, height: size)
        canShowCallout = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 3
        layer.shadowOffset = .zero
        displayPriority = .required
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(with friend: Friend) {
        image = Self.render(username: friend.avatarName, avatar: friend.displayAvatar, size: size)
        accessibilityLabel = friend.displayName
    }

    static func render(username: String, avatar: Data?, size: CGFloat) -> UIImage {
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        return UIGraphicsImageRenderer(size: rect.size).image { _ in
            let circle = UIBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            circle.addClip()
            if let avatar, let photo = UIImage(data: avatar) {
                // Fill and crop, never stretch: a non-square photo would otherwise be squashed into the pin.
                photo.draw(in: AvatarImage.fillRect(for: photo, in: rect))
            } else {
                UIColor(AvatarView.color(for: username)).setFill()
                circle.fill()
                let initial = String(username.prefix(1)).uppercased() as NSString
                let font = UIFont.systemFont(ofSize: size * 0.45, weight: .semibold)
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
                let textSize = initial.size(withAttributes: attrs)
                initial.draw(at: CGPoint(x: (size - textSize.width) / 2, y: (size - textSize.height) / 2), withAttributes: attrs)
            }
            UIColor.white.setStroke()
            circle.lineWidth = 2
            circle.stroke()
        }
    }
}
