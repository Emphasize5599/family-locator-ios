import SwiftUI

/// Incoming friend requests. Nothing from a stranger appears on the map until the user approves it here, which is
/// the app's main protection against unwanted location sharing.
struct RequestsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var error: String?
    @State private var busy = false
    @State private var expandedRequestID: Data?
    /// Accept Only sits under Accept & Share at exactly its width, not across the whole card.
    @State private var acceptAndShareWidth: CGFloat?
    @ScaledMetric(relativeTo: .subheadline) private var actionHeight: CGFloat = 48
    /// A Deny or Block waiting for confirmation.
    @State private var decision: RequestDecision?

    private struct RequestDecision: Identifiable {
        let request: PendingRequest
        let block: Bool
        var id: Data { request.id }
    }

    private var requests: [PendingRequest] {
        model.safety.visibleRequests.sorted { $0.user.username < $1.user.username }
    }

    var body: some View {
        ContentFittedSheet(title: "Pending Requests") {
            VStack(alignment: .leading, spacing: Spacing.large) {
                Text(model.sharesWithNewFriends ? "Accept & Share connects you and shares your location. Tap its arrow and choose Accept Only to connect without sharing yours. People aren’t notified if you deny their request or block them." : "After approving, you can choose whether to share your location back. People aren’t notified if you deny their request or block them.")
                    .font(.subheadline).foregroundStyle(.secondary)
                if requests.isEmpty {
                    Label("No pending requests", systemImage: "bell")
                        .padding(Spacing.large)
                        .frame(maxWidth: .infinity)
                }
                ForEach(requests) { request in
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        HStack(spacing: Spacing.medium) {
                            AvatarView(username: request.user.username, imageData: request.avatar).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: Spacing.hairline) {
                                Text(request.displayName).font(.headline)
                                if request.nickname != nil {
                                    Text("@\(request.user.username)").font(.subheadline).foregroundStyle(.secondary)
                                }
                                if !request.includesLocation {
                                    Text("Not sharing their location with you")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        let shareOnApproval = model.sharesWithNewFriends && request.requiresFreshOffer != true
                        HStack(spacing: Spacing.tight) {
                            if shareOnApproval {
                                acceptAndShare(request)
                                    .layoutPriority(1)
                            } else {
                                requestButton("Accept", tint: .green) { accept(request, shareBack: false) }
                            }
                            requestButton("Deny", tint: .red, role: .destructive) {
                                decision = RequestDecision(request: request, block: false)
                            }
                            requestButton("Block", tint: .red, role: .destructive) {
                                decision = RequestDecision(request: request, block: true)
                            }
                        }
                        if shareOnApproval, expandedRequestID == request.id {
                            requestButton("Accept Only", tint: .green) { accept(request, shareBack: false) }
                                .frame(width: acceptAndShareWidth)
                                .transition(.opacity)
                        }
                    }
                    .padding(Spacing.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(in: RoundedRectangle(cornerRadius: 20))
                }
                if let error { Text(error).foregroundStyle(Color.zoodRed) }
            }
            .disabled(busy)
        }
        .task { await model.refresh() }
        .alert(decision?.block == true ? "Block this person?" : "Deny this request?",
                            isPresented: Binding(get: { decision != nil }, set: { if !$0 { decision = nil } }),
                            presenting: decision) { decision in
            Button("Cancel", role: .cancel) {}
            if decision.block {
                Button("Block", role: .destructive) { perform { try await model.blockUser(decision.request.user) } }
            } else {
                Button("Deny", role: .destructive) { perform { try model.denyRequest(decision.request) } }
            }
        } message: { decision in
            Text(decision.block
                 ? "\(decision.request.displayName) will be blocked in Amidst. Your encrypted backup saves the block. You can unblock them in Settings › Account › Blocked Users."
                 : "This dismisses \(decision.request.displayName)'s request. They can send another one later.")
        }
    }

    private func requestButton(_ title: LocalizedStringKey, tint: FilledActionTint, role: ButtonRole? = nil,
                               action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, Spacing.tight)
                .frame(maxWidth: .infinity)
                .frame(height: actionHeight)
                .foregroundStyle(tint.foreground)
                .background(tint.fill, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func acceptAndShare(_ request: PendingRequest) -> some View {
        let expanded = expandedRequestID == request.id
        return HStack(spacing: 0) {
            Button {
                accept(request, shareBack: true)
            } label: {
                Text("Accept & Share")
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, Spacing.small)
                    .frame(height: actionHeight)
                    .contentShape(Rectangle())
            }
            Rectangle()
                .fill(.white.opacity(0.3))
                .frame(width: 1, height: actionHeight * 0.55)
                .accessibilityHidden(true)
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expandedRequestID = expanded ? nil : request.id
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(expanded ? 180 : 0))
                    .frame(width: 44, height: actionHeight)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More acceptance options")
            .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
        .foregroundStyle(FilledActionTint.green.foreground)
        .background(FilledActionTint.green.fill, in: RoundedRectangle(cornerRadius: 12))
        .background(GeometryReader { proxy in
            Color.clear.preference(key: AcceptAndShareWidthKey.self, value: proxy.size.width)
        })
        .onPreferenceChange(AcceptAndShareWidthKey.self) { width in
            if width > 0 { acceptAndShareWidth = width }
        }
    }

    private struct AcceptAndShareWidthKey: PreferenceKey {
        static let defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
    }

    private func accept(_ request: PendingRequest, shareBack: Bool) {
        perform { try await model.approveRequest(request, shareBack: shareBack) }
    }

    private func perform(_ action: @escaping () async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do { try await action() } catch { self.error = error.localizedDescription }
        }
    }
}

struct BlockedUsersView: View {
    @EnvironmentObject private var model: AppModel
    @State private var selected: ZoodUser?
    @State private var error: String?
    @State private var unblocking = false

    private var users: [ZoodUser] {
        model.safety.blocked.values.sorted { $0.username < $1.username }
    }

    var body: some View {
        List {
            Section {
                if users.isEmpty { Text("No blocked users").foregroundStyle(.secondary) }
                ForEach(users) { user in
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        // Blocked users are always listed by account, never by a nickname.
                        Text("@\(user.username)").font(.headline)
                        Button { selected = user } label: { Text("Unblock").frame(minHeight: 44) }
                            .prominentActionStyle(tint: .green)
                            .disabled(unblocking)
                    }
                }
            } footer: {
                Text("Amidst saves your blocks in your end-to-end encrypted account backup and restores them when you sign in. The server cannot read or enforce the list. Unblocking lets you review their request again.")
            }
            if let error { Text(error).foregroundStyle(Color.zoodRed) }
        }
        .navigationTitle("Blocked Users")
        .alert("Unblock this user?", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Unblock") {
                guard let selected else { return }
                self.selected = nil
                error = nil
                unblocking = true
                Task {
                    defer { unblocking = false }
                    do { try await model.unblockUser(selected) }
                    catch { self.error = error.localizedDescription }
                }
            }
        }
    }
}
