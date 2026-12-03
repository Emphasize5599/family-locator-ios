import CoreLocation
import MapKit
import SwiftUI

struct FriendStatusAvatar: View {
    let friend: Friend
    let size: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            AvatarView(username: friend.avatarName, imageData: friend.displayAvatar, size: size)
                .overlay(alignment: .topLeading) {
                    if friend.reportsLocationDisabled {
                        badge("location.slash.fill", label: "Location services disabled", color: .zoodOrange)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if friend.reportsLowBattery, friend.location?.isRecent(at: context.date) == true {
                        badge("battery.0", label: "Low battery", color: .zoodRed)
                    }
                }
        }
    }

    private func badge(_ symbol: String, label: LocalizedStringKey, color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.18, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size * 0.32, height: size * 0.32)
            .background(color, in: Circle())
            .overlay(Circle().strokeBorder(Color(uiColor: .systemBackground), lineWidth: 1.5))
            .accessibilityLabel(Text(label))
    }
}

/// An in-progress edit of a friend's name. The card previews the draft live, and nothing is saved until the user
/// confirms, so a tap elsewhere can cancel cleanly.
struct FriendNicknameDraft {
    let original: String
    var text: String

    init(_ original: String) {
        self.original = original
        self.text = original
    }

    func preview(for friend: Friend) -> Friend {
        guard text != original else { return friend }
        var preview = friend
        preview.nickname = Nickname.normalized(text)
        return preview
    }
}

/// Card for one friend, shown above the friend bar like george's InfoPanel: who/where/when, a Refresh (request
/// update) button and the "share my location" switch.
struct FriendPanel: View {
    @EnvironmentObject private var model: AppModel
    let friendID: Data
    @Binding var nicknameDraft: FriendNicknameDraft?
    var maxHeight: CGFloat = .infinity
    var onClose: () -> Void = {}

    @State private var address: String?
    @State private var explanation: Explanation?
    @State private var confirmingRemove = false
    @State private var removeError: String?
    @State private var confirmingBlock = false
    @State private var blockError: String?
    @State private var showingSafetyNumber = false
    @State private var showingTemporaryShare = false
    @State private var temporaryShareToStop: TemporaryFriendShare?
    @State private var endingLiveShare = false
    @State private var linkingContact = false
    @State private var managingPhoto = false
    @State private var dragOffset: CGFloat = 0
    @State private var contentHeight: CGFloat = 320

    /// Which "why?" tile is expanded.
    private enum Explanation: Equatable {
        case unsupported
        case noResponse
    }

    var body: some View {
        if let friend = model.local.friends[friendID]?.forDisplay() {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.medium) {
                    if nicknameDraft != nil {
                        header(friend)
                    } else {
                        header(friend).gesture(closeGesture)
                    }
                    // iOS 16.4+ shows these as popovers from the (?); earlier versions open them inline here.
                    if let explanation, !Self.usesPopovers {
                        explanationTile(explanation, friend: friend)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        temporarySharing(friend)
                        actions(friend)
                    }
                }
                .padding(Spacing.large)
                // Measure the content so the card can hug it. A PreferenceKey never got the measurement
                // out of the ScrollView (the card stayed at its 320-point default with blank space below),
                // so read the size directly and store it.
                .background(GeometryReader { geometry in
                    Color.clear
                        .onAppear { contentHeight = geometry.size.height }
                        .compatOnChange(of: geometry.size.height) { contentHeight = $0 }
                })
            }
            // Keep the friend bar and warnings reachable on short screens and at accessibility sizes.
            // A flexible height lets the surrounding stack give the card only the space that remains.
            .frame(minHeight: 0, idealHeight: min(contentHeight, maxHeight), maxHeight: min(contentHeight, maxHeight))
            .floatingSurface(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .padding(.horizontal, Spacing.medium)
            // Swipe down to close, like dismissing a sheet.
            .offset(y: max(0, dragOffset))
            .task(id: friend.location) { await lookUpAddress(friend.location) }
            // Re-check a cached "can't answer requests" before showing Unsupported (it may be out of date).
            .task(id: friendID) { await model.refreshDeviceStatusIfNeeded(friend) }
            #if DEBUG
            .onAppear {
                if ["friend-nickname", "friend-nickname-scroll"].contains(ScreenshotTour.scene ?? "") {
                    beginNicknameEdit(friend)
                }
            }
            #endif
            .sheet(isPresented: $showingTemporaryShare) {
                TemporaryFriendShareEditor(friend: friend)
            }
            .alert(endingLiveShare ? "End temporary sharing?" : "Hide the last location?",
                isPresented: Binding(get: { temporaryShareToStop != nil },
                                     set: { if !$0 { temporaryShareToStop = nil } }),
                presenting: temporaryShareToStop
            ) { share in
                Button("Cancel", role: .cancel) {}
                Button(endingLiveShare ? "End Temporary Share" : "Hide Last Location", role: .destructive) {
                    let live = endingLiveShare
                    Task { await model.stopTemporaryShare(with: friend, matching: share, live: live) }
                }
            } message: { _ in
                Text("\(friend.displayName) will stop seeing your temporary location.")
            }
            .compatOnChange(of: friend.outgoingTemporaryShare?.isLive()) { _ in temporaryShareToStop = nil }
            .compatOnChange(of: friend.outgoingTemporaryShare?.canShow()) { _ in temporaryShareToStop = nil }
            .sheet(isPresented: $linkingContact) {
                ContactLinkView(friendID: friend.id).environmentObject(model)
            }
            .sheet(isPresented: $managingPhoto) {
                FriendPhotoView(friendID: friend.id).environmentObject(model)
            }
            .sheet(isPresented: $showingSafetyNumber) {
                SafetyNumberView(friend: friend).environmentObject(model)
            }
            .alert("Could Not Block User", isPresented: Binding(get: { blockError != nil }, set: { if !$0 { blockError = nil } })) {
                Button("OK") { blockError = nil }
            } message: { Text(blockError ?? "") }
            .alert("Remove & Block \(friend.displayName)?", isPresented: $confirmingBlock) {
                Button("Cancel", role: .cancel) {}
                Button("Remove & Block", role: .destructive) {
                    Task {
                        do { try await model.blockUser(friend.user); onClose() }
                        catch { blockError = error.localizedDescription }
                    }
                }
            } message: {
                Text("Stops sharing and blocks their requests in Amidst. The block is saved in your encrypted backup. You can unblock them in Settings.")
            }
            .alert("Remove \(friend.displayName)?", isPresented: $confirmingRemove) {
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) {
                    Task {
                        do { try await model.removeFriend(friend); onClose() }
                        catch { removeError = error.localizedDescription }
                    }
                }
            } message: {
                Text("You’ll be removed from each other’s maps. Either of you can send a new request later.")
            }
            .alert("Could Not Remove Friend", isPresented: Binding(get: { removeError != nil }, set: { if !$0 { removeError = nil } })) {
                Button("OK") { removeError = nil }
            } message: { Text(removeError ?? "") }
        }
    }

    private var closeGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { dragOffset = $0.translation.height }
            .onEnded { value in
                if value.translation.height > 60 { onClose() }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { dragOffset = 0 }
            }
    }

    // MARK: Header

    private func header(_ friend: Friend) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            nameAndControls(friend)
            // Battery, address and status: the same even gap between every line.
            if let loc = friend.location {
                batteryAndActivity(loc)
                addressLink(friend, loc)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                unifiedStatus(friend, now: context.date)
            }
        }
    }

    /// Move a long name below the header controls without replacing the focused text field.
    private func nameAndControls(_ friend: Friend) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            if #available(iOS 16, *) {
                FriendHeaderLayout(singleLineName: nicknameDraft == nil && friend.displaysUsername) {
                    avatar(friend)
                    nameContent(friend)
                    headerControls(friend)
                    Text(nicknameDraft?.text ?? friend.displayName).font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden().accessibilityHidden(true)
                    Text("M\nM").font(.title2.bold())
                        .fixedSize().hidden().accessibilityHidden(true)
                }
            } else {
                HStack {
                    avatar(friend)
                    Spacer(minLength: 0)
                    headerControls(friend)
                }
                nameContent(friend)
            }
            if nicknameDraft != nil {
                InlineNameActions(onSave: { saveNickname(friend) }, onCancel: { nicknameDraft = nil })
            }
        }
    }

    @ViewBuilder private func nameContent(_ friend: Friend) -> some View {
        if nicknameDraft != nil {
            InlineNameField(label: String(localized: "Friend nickname"),
                            text: Binding(get: { nicknameDraft?.text ?? "" }, set: { nicknameDraft?.text = $0 }),
                            style: .title2, onSave: { saveNickname(friend) }, onCancel: { nicknameDraft = nil })
        } else {
            editableName(friend).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func editableName(_ friend: Friend) -> some View {
        Button { beginNicknameEdit(friend) } label: {
            Text(friend.displayName)
                .font(.title2.bold())
                .lineLimit(friend.displaysUsername ? 1 : nil)
                .truncationMode(.tail)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Edit friend’s nickname")
    }

    private func saveNickname(_ friend: Friend) {
        if let nicknameDraft, nicknameDraft.text != nicknameDraft.original {
            model.setFriendNickname(nicknameDraft.text, for: friend.id)
        }
        nicknameDraft = nil
    }

    private func beginNicknameEdit(_ friend: Friend) {
        if nicknameDraft == nil { nicknameDraft = FriendNicknameDraft(friend.displayName) }
    }

    private func avatar(_ friend: Friend) -> some View {
        Button { managingPhoto = true } label: {
            FriendStatusAvatar(friend: friend, size: 56)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Manage Friend Photo")
    }

    /// Platform logo, ✎, ⋯ and ✕, all the same size.
    private func headerControls(_ friend: Friend) -> some View {
        HStack(spacing: Spacing.tight) {
            if let platform = friend.device?.platform { PlatformBadge(platform: platform) }
            // Drawn by UIKit with the same symbol configuration as ⋯ and ✕, so all three match.
            PanelIconButton(systemName: "pencil.circle", tint: UIColor(Color.zoodBlueDark),
                            accessibilityLabel: String(localized: "Edit friend's nickname")) {
                beginNicknameEdit(friend)
            }
            .frame(width: 44, height: 44)
            FriendMenu(linked: friend.linkedContact != nil,
                       username: friend.user.username,
                       linkContact: { linkingContact = true },
                       managePhoto: { managingPhoto = true },
                       viewSafetyNumber: { showingSafetyNumber = true },
                       remove: { confirmingRemove = true },
                       block: { confirmingBlock = true })
                .frame(width: 44, height: 44)
            CloseButton(action: onClose).frame(width: 44, height: 44)
        }
    }

    /// Battery, then the same activity icons the Android app shows: how they're moving (car, bike or on foot,
    /// from the activity their phone reports) and an arrow pointing the way they're heading (when their
    /// location includes a bearing, i.e. while moving). Nothing is shown when they're still or it's unknown.
    private func batteryAndActivity(_ loc: FriendLocation) -> some View {
        HStack(spacing: Spacing.small) {
            if let level = loc.batteryLevel {
                Label("\(level)%", systemImage: batterySymbol(level: level, charging: loc.batteryCharging == true))
            }
            if let activity = Self.activity(for: loc.movement) {
                Image(systemName: activity.symbol)
                    .accessibilityLabel(Text(activity.label))
            }
            if let bearing = loc.bearing {
                Image(systemName: "location.north.fill")
                    .rotationEffect(.degrees(bearing))
                    .accessibilityLabel(Text("Heading \(Self.compassPoint(bearing))"))
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.cardSecondary)
    }

    /// Mirrors Android's InfoPanel: vehicle → car, bicycle → bike, on foot / walking / running → walking figure.
    private static func activity(for movement: String?) -> (symbol: String, label: LocalizedStringKey)? {
        switch movement {
        case "vehicle": return ("car.fill", "Driving")
        case "bicycle": return ("bicycle", "Cycling")
        case "on_foot", "walking": return ("figure.walk", "Walking")
        case "running": return ("figure.run", "Running")
        default: return nil  // stationary, tilting, unknown
        }
    }

    private static func compassPoint(_ bearing: Double) -> String {
        let points = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let index = Int((bearing.truncatingRemainder(dividingBy: 360) + 360 + 22.5) / 45) % 8
        return points[index]
    }

    private func addressLink(_ friend: Friend, _ loc: FriendLocation) -> some View {
        Button { openInMaps(friend) } label: {
            // An inline glyph consumes space on the first line only; wrapped lines use the whole card.
            (Text(Image(systemName: "map.fill")) + Text(" ") + Text(address ?? "\(loc.latitude), \(loc.longitude)").underline())
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Open in Apple Maps")
        // The underline eats into the gap below the address, so the even 4-point gap to the status line
        // looked tighter here than between the other lines. A little extra space evens it out visually.
        .padding(.bottom, 3)
    }

    /// One line, always below the address, for everything "freshness" related: requesting, the green
    /// Updated check, no response, and finally the plain "Updated …" time. Keeping it in one place means the
    /// card doesn't jump around while a request is in progress.
    @ViewBuilder
    private func unifiedStatus(_ friend: Friend, now: Date) -> some View {
        let capability = model.requestCapability(for: friend)
        let status = model.requestStatuses[friend.id].flatMap { $0.isStale ? nil : $0 }

        // The green check is a brief confirmation; after a few seconds it fades into the regular time.
        let showingSuccess: Bool = {
            if case .responded(.finished, let time) = status { return now.timeIntervalSince(time) < 3 }
            return false
        }()

        // Both lines stay in the layout and cross-fade with opacity. Swapping views with a transition
        // inside this once-a-second TimelineView could leave the "Updated …" time invisible after the
        // check faded (seen on iOS 17), so nothing is inserted or removed here.
        ZStack(alignment: .leading) {
            regularStatus(friend, status: status, capability: capability)
                .opacity(showingSuccess ? 0 : 1)
            Label("Updated", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.zoodGreen)
                .opacity(showingSuccess ? 1 : 0)
                .accessibilityHidden(!showingSuccess)
        }
        .font(.footnote)
        .foregroundStyle(Color.cardSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.easeInOut(duration: 0.35), value: showingSuccess)
    }

    /// A relative time ("5 min. ago") reads best today; an older update gets a date so "Updated 2 days ago"
    /// can't be mistaken for something more recent.
    private func updatedText(_ loc: FriendLocation) -> Text {
        if loc.isRecent() { return Text("Updated \(loc.time.relativeDescription)") }
        if Calendar.current.isDateInToday(loc.time) { return Text("Last known · \(loc.time.relativeDescription)") }
        return Text("Last known · \(loc.time.formatted(Date.FormatStyle.amidstDateTime))")
    }

    /// The status line when no green check is showing: request progress if there is any, otherwise how
    /// fresh their location is.
    @ViewBuilder
    private func regularStatus(_ friend: Friend, status: UpdateRequestStatus?, capability: RequestCapability) -> some View {
        if let share = friend.incomingTemporaryShare, share.canShow(),
           friend.receivingBoxID == nil, friend.location == nil {
            Text("Waiting for their first location…")
        } else if friend.reportsLocationDisabled {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text("Location services disabled")
                if let loc = friend.location {
                    Text("Last known · \(loc.time.relativeDescription)")
                }
            }
        } else if let status, showsRequestStatus(status) {
            statusLine(status, friend: friend)
        } else if case .unsupported = capability {
            // Keep the update time; the unsupported note goes underneath it.
            VStack(alignment: .leading, spacing: Spacing.tight) {
                if let loc = friend.location { updatedText(loc) }
                HStack(spacing: Spacing.tight) { Text("Temporarily unavailable"); infoButton(for: .unsupported, friend: friend) }
            }
        } else if let loc = friend.location {
            if let share = friend.incomingTemporaryShare, share.canShow(), !share.isLive(),
               friend.receivingBoxID == nil {
                Text("Last known · \(loc.time.relativeDescription)")
            } else {
                updatedText(loc)
            }
        } else {
            Text(friend.theyShare ? "Waiting for their first location…" : "Not sharing their location with you")
        }
    }

    /// Request results that should replace the "Updated …" time until they go stale.
    /// A finished request is handled separately (the timed green check).
    private func showsRequestStatus(_ status: UpdateRequestStatus) -> Bool {
        switch status {
        case .sent, .responded(.starting, _), .responded(.tooSoon, _), .noResponse:
            return true
        case .responded(.finished, _):
            return false
        }
    }

    // MARK: Actions

    @ViewBuilder
    private func temporarySharing(_ friend: Friend) -> some View {
        if let incoming = friend.incomingTemporaryShare, incoming.canShow(),
           incoming.isLive() || friend.temporaryLocation != nil {
            temporaryStatus(incoming, outgoing: false)
        }
        if let outgoing = friend.outgoingTemporaryShare, outgoing.canShow() {
            temporaryStatus(outgoing, outgoing: true)
        } else if !friend.weShare, !ScreenshotTour.isStoreScene {
            Button {
                showingTemporaryShare = true
            } label: {
                Label("Share Temporarily", systemImage: "clock")
            }
            .prominentActionStyle(tint: .blue)
            .padding(.top, Spacing.tight)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func temporaryStatus(_ share: TemporaryFriendShare, outgoing: Bool) -> some View {
        let end = share.endsAt.formatted(Date.FormatStyle.amidstDateTime)
        let visible = share.visibleUntil.formatted(Date.FormatStyle.amidstDateTime)
        return VStack(alignment: .leading, spacing: Spacing.hairline) {
            Text(outgoing ? "Your location" : "Their location")
                .fontWeight(.semibold)
                .underline()
            if share.isLive() {
                Text("Sharing temporarily until \(end)")
            }
            if share.visibleUntil > share.endsAt {
                Text("Last location visible until \(visible)")
            }
        }
        .font(.footnote)
        .foregroundStyle(Color.cardSecondary)
        .accessibilityElement(children: .combine)
    }

    private func actions(_ friend: Friend) -> some View {
        HStack(spacing: Spacing.medium) {
            if friend.theyShare || friend.outgoingTemporaryShare?.canShow() != true {
                refreshColumn(friend)
            }
            Spacer(minLength: Spacing.small)
            if let outgoing = friend.outgoingTemporaryShare, outgoing.canShow() {
                Button {
                    endingLiveShare = outgoing.isLive()
                    temporaryShareToStop = outgoing
                } label: {
                    Label(outgoing.isLive() ? "End Temporary Share" : "Hide Last Location",
                          systemImage: "location.slash")
                }
                .prominentActionStyle(tint: .red)
            } else {
                Toggle(isOn: sharingBinding(friend)) {
                    Text("Share my location")
                        .font(.subheadline)
                        .foregroundStyle(Color.cardSecondary)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .tint(.zoodGreen)
            }
        }
    }

    private func refreshColumn(_ friend: Friend) -> some View {
        let status = model.requestStatuses[friend.id].flatMap { $0.isStale ? nil : $0 }
        return refreshButton(friend, status: status)
    }

    private func refreshButton(_ friend: Friend, status: UpdateRequestStatus?) -> some View {
        Button {
            withAnimation { explanation = nil }
            Task { await model.requestLocationUpdate(from: friend) }
        } label: {
            // Drawn exactly like the bottom bar's Add and Requests buttons: a 52-point filled circle.
            Image(systemName: "arrow.clockwise")
                .font(.title2.weight(.semibold))
                .frame(width: 52, height: 52)
                .background(Color.zoodBlueFill, in: Circle())
                .foregroundStyle(Color.zoodBlueButtonForeground)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Refresh location")
        .disabled(!friend.theyShare || isInFlight(status))
        .opacity(!friend.theyShare || isInFlight(status) ? 0.4 : 1)
    }

    @ViewBuilder
    private func statusLine(_ status: UpdateRequestStatus, friend: Friend) -> some View {
        switch status {
        case .sent:
            Label("Requesting…", systemImage: "antenna.radiowaves.left.and.right").font(.footnote).foregroundStyle(Color.cardSecondary)
        case .responded(.starting, _):
            HStack(spacing: Spacing.tight) {
                ProgressView().controlSize(.mini)
                Text("Getting their location…").font(.footnote).foregroundStyle(Color.cardSecondary)
            }
        case .responded(.finished, _):
            Label("Updated", systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(Color.zoodGreen)
        case .responded(.tooSoon, _):
            Text("They updated moments ago").font(.footnote).foregroundStyle(Color.cardSecondary)
        case .noResponse:
            VStack(alignment: .leading, spacing: Spacing.tight) {
                HStack(spacing: Spacing.tight) {
                    Text("No new location").font(.footnote.weight(.medium)).foregroundStyle(Color.zoodOrange)
                    infoButton(for: .noResponse, friend: friend)
                }
                if let loc = friend.location { updatedText(loc) }
            }
        }
    }

    /// Popovers that stay popovers on iPhone need iOS 16.4 (`presentationCompactAdaptation`).
    static var usesPopovers: Bool {
        if #available(iOS 16.4, *) { return true }
        return false
    }

    /// The (?) next to a status. On iOS 16.4+ it opens a small popover anchored to itself, the way Apple uses
    /// popovers for brief, optional help: tap outside to dismiss, no buttons. Earlier iOS opens it inline.
    @ViewBuilder
    private func infoButton(for kind: Explanation, friend: Friend) -> some View {
        let button = Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { explanation = explanation == kind ? nil : kind }
        } label: {
            // The tap area reaches 8 points past the icon without adding to the layout, so the (?) sits
            // right after its text and doesn't push the line apart.
            Image(systemName: explanation == kind ? "questionmark.circle.fill" : "questionmark.circle")
                .foregroundStyle(Color.zoodBlueDark)
                .padding(8)
                .contentShape(Rectangle())
                .padding(-8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind == .unsupported ? "Why is on-demand refresh unsupported?" : "Why no response?")
        if #available(iOS 16.4, *) {
            button.popover(isPresented: Binding(get: { explanation == kind }, set: { if !$0 { explanation = nil } }),
                           arrowEdge: .bottom) {
                explanationText(kind, friend: friend)
                    .padding(Spacing.large)
                    .frame(idealWidth: 320)
                    .fixedSize(horizontal: false, vertical: true)
                    .presentationCompactAdaptation(.popover)
            }
        } else {
            button
        }
    }

    /// The explanation itself, shared by the popover and the inline fallback.
    private func explanationText(_ kind: Explanation, friend: Friend) -> some View {
        let name = friend.displayName
        return VStack(alignment: .leading, spacing: Spacing.small) {
            Text(kind == .unsupported ? "Why is on-demand refresh unsupported?" : "Why didn't they respond?")
                .font(.headline)
            Group {
                switch kind {
                case .unsupported where friend.device?.platform != .ios:
                    Text("\(name)’s phone reported that it can’t answer on-demand requests right now. They can open Amidst and check Live Requests and location access.")
                    Text("The map can still show their last published location.")
                case .unsupported:
                    Text("\(name)’s iPhone can’t answer a Refresh right now. Location access may not be Always. An older version of Amidst may also have Live Requests turned off, or Delivery set to Private.")
                    Text("Their location still updates when they move. Amidst does not have to stay open. Refresh works again once those settings are on.")
                case .noResponse:
                    Text("\(name)’s iPhone didn’t answer. It may be offline, in Low Power Mode, or out of reach of the network.")
                    Text("Their location still updates the next time they move or open Amidst.")
                }
            }
            .font(.subheadline)
            // Primary text: secondary gray is too faint on a translucent popover.
        }
    }

    /// iOS 15–16.3: the explanation opens inline under the actions, with its own close button.
    private func explanationTile(_ kind: Explanation, friend: Friend) -> some View {
        explanationText(kind, friend: friend)
            .overlay(alignment: .topTrailing) {
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { explanation = nil }
                } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Color.cardSecondary)
                        .frame(minWidth: 30, minHeight: 30)
                }
                .accessibilityLabel("Close")
            }
            .padding(Spacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.zoodBlue.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.zoodBlue.opacity(0.35)))
    }

    // MARK: Helpers

    private func isInFlight(_ status: UpdateRequestStatus?) -> Bool {
        switch status {
        case .sent, .responded(.starting, _): return true
        default: return false
        }
    }

    private func sharingBinding(_ friend: Friend) -> Binding<Bool> {
        Binding(
            get: { model.local.friends[friend.id]?.weShare ?? false },
            set: { share in
                Task {
                    if share {
                        try? await model.startSharing(with: friend.user)
                    } else {
                        await model.stopSharing(with: friend)
                    }
                }
            }
        )
    }

    /// Same as Android's "Open in Maps": hand the friend's last location to the Maps app, pinned with their name.
    private func openInMaps(_ friend: Friend) {
        guard let loc = friend.location else { return }
        let coordinate = CLLocationCoordinate2D(latitude: loc.latitude, longitude: loc.longitude)
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = friend.displayName
        item.openInMaps(launchOptions: [MKLaunchOptionsMapCenterKey: NSValue(mkCoordinate: coordinate)])
    }

    private func batterySymbol(level: Int, charging: Bool) -> String {
        if charging { return "battery.100.bolt" }
        switch level {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    private func lookUpAddress(_ location: FriendLocation?) async {
        #if DEBUG
        if let scene = ScreenshotTour.scene, StoreTourScene(scene: scene)?.bridgeProgress != nil {
            address = scene.hasPrefix("store-highway-") ? "US 101, Golden Gate Bridge" : "Golden Gate Bridge"
            return
        }
        // Store gallery captures: a fixed address, so a slow reverse lookup never leaves raw coordinates on the card.
        if let scene = ScreenshotTour.scene, StoreTourScene(scene: scene) == .centralPark {
            address = "Central Park, New York"
            return
        }
        #endif
        guard let location else { address = nil; return }
        let placemarks = try? await CLGeocoder().reverseGeocodeLocation(
            CLLocation(latitude: location.latitude, longitude: location.longitude))
        guard let p = placemarks?.first else { return }
        address = [p.name, p.locality].compactMap { $0 }.removingDuplicates().joined(separator: ", ")
    }
}

/// The username expands in place, keeping the other friend actions available.
/// The ⋯ menu as a UIKit button + UIMenu: the system menu, with its Liquid Glass look and placement. SwiftUI's `Menu`
/// refreshes its open popup whenever the surrounding view updates (new location, reconnect, …), which made items
/// flash; a UIMenu only changes when we replace it, which we do only when its items change.
private struct FriendMenu: UIViewRepresentable {
    let linked: Bool
    let username: String
    let linkContact: () -> Void
    let managePhoto: () -> Void
    let viewSafetyNumber: () -> Void
    let remove: () -> Void
    let block: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "ellipsis.circle", withConfiguration: panelIconConfig), for: .normal)
        button.tintColor = UIColor(Color.zoodBlueDark)
        button.showsMenuAsPrimaryAction = true
        if #available(iOS 16, *) { button.preferredMenuElementOrder = .fixed }
        button.accessibilityLabel = String(localized: "More")
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentHuggingPriority(.required, for: .vertical)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        let coordinator = context.coordinator
        coordinator.linkContact = linkContact
        coordinator.managePhoto = managePhoto
        coordinator.viewSafetyNumber = viewSafetyNumber
        coordinator.remove = remove
        coordinator.block = block

        // Rebuild only when something shown changes, so an open menu never flashes.
        let signature = "\(linked)|\(username)"
        guard coordinator.builtFor != signature else { return }
        coordinator.builtFor = signature

        var items: [UIMenuElement] = []
        items.append(UIAction(title: String(localized: "Remove & Block"), image: UIImage(systemName: "hand.raised"), attributes: .destructive) { [weak coordinator] _ in
            coordinator?.block?()
        })
        items.append(UIAction(title: String(localized: "Remove Friend"), image: UIImage(systemName: "person.crop.circle.badge.minus"), attributes: .destructive) { [weak coordinator] _ in
            coordinator?.remove?()
        })
        items.append(UIAction(title: String(localized: "View Safety Number"), image: UIImage(systemName: "lock.shield")) { [weak coordinator] _ in
            coordinator?.viewSafetyNumber?()
        })
        // A submenu that expands to the @username (tap to copy). UIKit draws its chevron on the leading side.
        let handle = "@\(username)"
        items.append(UIMenu(title: String(localized: "View Username"), image: UIImage(systemName: "at"), children: [
            UIAction(title: handle, image: UIImage(systemName: "doc.on.doc")) { _ in
                UIPasteboard.general.string = handle
            }
        ]))
        items.append(UIAction(title: String(localized: linked ? "Manage Linked Contact" : "Link Contact"),
                              image: UIImage(systemName: "person.crop.circle.badge.plus")) { [weak coordinator] _ in
            coordinator?.linkContact?()
        })
        items.append(UIAction(title: String(localized: "Manage Friend Photo"), image: UIImage(systemName: "photo")) { [weak coordinator] _ in
            coordinator?.managePhoto?()
        })
        // iOS 16+ keeps this order (`.fixed`); iOS 15 lists a menu from the button outward, so reverse it there.
        if #unavailable(iOS 16) { items.reverse() }
        button.menu = UIMenu(children: items)
    }

    final class Coordinator {
        var builtFor: String?
        var linkContact: (() -> Void)?
        var managePhoto: (() -> Void)?
        var viewSafetyNumber: (() -> Void)?
        var remove: (() -> Void)?
        var block: (() -> Void)?
    }
}

private extension Array where Element: Hashable {
    func removingDuplicates() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

/// Lays out the avatar, name and controls without moving the name into a different view hierarchy.
@available(iOS 16, *)
private struct FriendHeaderLayout: Layout {
    let singleLineName: Bool
    private let gap = Spacing.small

    private func sizes(width: CGFloat, subviews: Subviews) -> (avatar: CGSize, name: CGSize, controls: CGSize, below: Bool) {
        let avatar = subviews[0].sizeThatFits(.unspecified)
        let controls = subviews[2].sizeThatFits(.unspecified)
        let inlineWidth = max(0, width - avatar.width - controls.width - 2 * gap)
        let fitsInline: Bool
        if singleLineName {
            fitsInline = subviews[3].sizeThatFits(.unspecified).width <= inlineWidth
        } else {
            let inlineName = subviews[3].sizeThatFits(ProposedViewSize(width: inlineWidth, height: nil))
            fitsInline = inlineName.height <= subviews[4].sizeThatFits(.unspecified).height
        }
        let below = inlineWidth < 44 || !fitsInline
        let name = subviews[1].sizeThatFits(ProposedViewSize(width: below ? width : inlineWidth, height: nil))
        return (avatar, name, controls, below)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews[0].sizeThatFits(.unspecified).width
            + subviews[2].sizeThatFits(.unspecified).width + subviews[3].sizeThatFits(.unspecified).width + 2 * gap
        let (avatar, name, controls, below) = sizes(width: width, subviews: subviews)
        let headerHeight = max(avatar.height, controls.height)
        return CGSize(width: width, height: below ? headerHeight + gap + name.height : max(headerHeight, name.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (avatar, name, controls, below) = sizes(width: bounds.width, subviews: subviews)
        let headerHeight = below ? max(avatar.height, controls.height) : bounds.height
        let centerY = bounds.minY + headerHeight / 2
        subviews[0].place(at: CGPoint(x: bounds.minX, y: centerY), anchor: .leading, proposal: ProposedViewSize(avatar))
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: centerY), anchor: .trailing, proposal: ProposedViewSize(controls))
        let nameWidth = below ? bounds.width : max(0, bounds.width - avatar.width - controls.width - 2 * gap)
        let namePosition = below ? CGPoint(x: bounds.minX, y: bounds.minY + headerHeight + gap + name.height / 2)
            : CGPoint(x: bounds.minX + avatar.width + gap, y: centerY)
        subviews[1].place(at: namePosition, anchor: .leading, proposal: ProposedViewSize(width: nameWidth, height: name.height))
    }
}
