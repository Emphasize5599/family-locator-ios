import SwiftUI

/// Timed sharing, like george's TimedShareFragment: switch it on to get a link anyone can open in a browser to
/// follow your location until the timer runs out. Adjust the time with − / +, copy or share the link.
struct TimedShareView: View {
    @EnvironmentObject private var model: AppModel

    @State private var showingShareSheet = false
    @State private var copied = false
    @State private var errorMessage: String?
    @State private var confirmingStop = false
    @State private var editingEnd: Bool
    private let initialPickerMode: ShareEndPicker.Mode

    private var isRunning: Bool { model.timedShare != nil }

    init(showsPicker: Bool = false, pickerMode: ShareEndPicker.Mode = .endTime) {
        _editingEnd = State(initialValue: showsPicker)
        initialPickerMode = pickerMode
    }

    var body: some View {
        // Shared sheet chrome (title, Done, measured height), like Pending Requests.
        ContentFittedSheet(title: "Timed Sharing", showsFilledDoneButton: true) {
                VStack(spacing: Spacing.xLarge) {
                    VStack(spacing: Spacing.small) {
                        Text("Temporarily share your location with someone that doesn't have the app by sending them a link.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    Toggle(isOn: runningBinding) {
                        Label("Share my location", systemImage: "location.fill")
                            .font(.headline)
                    }
                    .tint(.zoodGreen)
                    .padding(Spacing.large)
                    .cardSurface(in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(spacing: Spacing.small) {
                        countdown
                        if editingEnd, let share = model.timedShare {
                            ShareEndPicker(end: share.expiresAt, mode: initialPickerMode, allowsDuration: true,
                                           onCancel: closeEndPicker) { end, _ in
                                model.setTimedShareEnd(end)
                                closeEndPicker()
                            }
                            .sharePickerCallout(pointerOffset: 32)
                        }
                    }

                    if !editingEnd || !isRunning {
                        HStack(spacing: Spacing.medium) {
                            Button {
                                copyLink()
                            } label: {
                                Label(copied ? "Copied" : "Copy Link", systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .tint(.zoodBlueDark)

                            Button {
                                showingShareSheet = true
                            } label: {
                                Label("Share Link", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .prominentActionStyle(tint: .zoodBlue)
                        }
                        .controlSize(.large)
                        .disabled(!isRunning)

                        footer
                    }
                }
                .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $showingShareSheet) {
            if let url = model.timedShareURL { ActivityView(items: [url]) }
        }
        .compatOnChange(of: isRunning) { running in
            if !running { editingEnd = false }
        }
        .alert("Stop timed sharing?", isPresented: $confirmingStop) {
            Button("Cancel", role: .cancel) {}
            Button("Stop Sharing", role: .destructive) { model.stopTimedShare() }
        } message: {
            Text("People with the link stop seeing your location. Turning it back on makes a new link.")
        }
    }

    // MARK: Countdown

    /// − / ring with time left / +. The ring empties as time runs out and refills when the time is changed.
    private var countdown: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let share = model.timedShare
            let remaining = share?.remaining(at: context.date) ?? 0
            let fraction = share?.fractionRemaining(at: context.date) ?? 0
            HStack(spacing: Spacing.xLarge) {
                adjustButton("minus", label: "Less time") { model.adjustTimedShare(longer: false) }
                ZStack {
                    Circle()
                        .stroke(Color.secondary.opacity(0.2), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(Color.zoodBlue, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: fraction)
                    VStack(spacing: 0) {
                        HStack(spacing: 2) {
                            Text(TimedShare.shortLabel(remaining))
                                .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .accessibilityLabel(share == nil ? Text("Timed sharing is off")
                                                               : Text("\(TimedShare.shortLabel(remaining)) left"))
                            if share != nil { endTimeButton }
                        }
                        if let share {
                            Text("Ends \(share.expiresAt.formatted(date: .omitted, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 150, height: 150)
                adjustButton("plus", label: "More time") { model.adjustTimedShare(longer: true) }
            }
            .opacity(isRunning ? 1 : 0.45)
        }
    }

    private var endTimeButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.22)) { editingEnd.toggle() }
        } label: {
            Path { path in
                path.move(to: CGPoint(x: 1, y: 1))
                path.addLine(to: CGPoint(x: 6, y: 6))
                path.addLine(to: CGPoint(x: 11, y: 1))
            }
                .stroke(Color.zoodBlueDark, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 12, height: 7)
                .rotationEffect(.degrees(editingEnd ? 180 : 0))
                .frame(width: 26, height: 26)
                .background(.quaternary, in: Circle())
                .frame(width: 42, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Edit timed sharing")
        .accessibilityValue(editingEnd ? Text("Expanded") : Text("Collapsed"))
    }

    private func closeEndPicker() {
        withAnimation(.easeInOut(duration: 0.22)) { editingEnd = false }
    }

    private func adjustButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .frame(width: 52, height: 52)
                .floatingSurface(in: Circle(), interactive: true)
                .foregroundStyle(Color.floatingAccent)
        }
        .buttonStyle(.plain)
        .disabled(!isRunning)
        .accessibilityLabel(Text(label))
    }

    @ViewBuilder
    private var footer: some View {
        if let errorMessage {
            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(Color.zoodRed)
        } else if !model.location.hasAnyPermission && !(ScreenshotTour.isStoreScene && isRunning) {
            Label("Timed sharing needs location access.", systemImage: "location.slash")
                .font(.footnote)
                .foregroundStyle(Color.zoodOrange)
        } else {
            Text("Anyone with the link can view your shared location. The timer stops new updates; the last location may remain visible. Your location is end-to-end encrypted, with the key in the link.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: Actions

    private var runningBinding: Binding<Bool> {
        Binding(
            get: { model.timedShare != nil },
            set: { on in
                errorMessage = nil
                if on {
                    guard model.location.hasAnyPermission else {
                        model.location.requestPermission()
                        errorMessage = String(localized: "Allow location access to start timed sharing.")
                        return
                    }
                    do {
                        try model.startTimedShare()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                } else {
                    // Stopping ends the link for everyone who has it; starting again makes a new one. Ask first.
                    confirmingStop = true
                }
            }
        )
    }

    private func copyLink() {
        guard let url = model.timedShareURL else { return }
        UIPasteboard.general.url = url
        withAnimation { copied = true }
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            withAnimation { copied = false }
        }
    }
}

struct TemporaryFriendShareEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let friend: Friend

    @State private var end: Date?
    @State private var retentionUntil: Date
    @State private var choosingEnd = false
    @State private var duration: TimeInterval?
    @State private var error: String?
    @State private var isSending = false

    init(friend: Friend, initialEnd: Date? = nil) {
        self.friend = friend
        _end = State(initialValue: initialEnd)
        _retentionUntil = State(initialValue: (initialEnd ?? .now).addingTimeInterval(86_400))
    }

    var body: some View {
        ContentFittedSheet(title: "Share Temporarily", showsFilledDoneButton: false) {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text("Share live location with \(friend.displayName).")
                    .font(.subheadline)
                HStack {
                    Text("Live updates until")
                    Spacer(minLength: Spacing.small)
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) { choosingEnd.toggle() }
                    } label: {
                        if let duration {
                            Text(TimedShare.shortLabel(duration))
                        } else if let end {
                            Text(end, format: .dateTime.month(.abbreviated).day().hour().minute())
                        } else {
                            Text("Choose")
                        }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Choose when live updates end")
                }
                if choosingEnd {
                    ShareEndPicker(end: duration.map { Date().addingTimeInterval($0) } ?? end ?? Date().addingTimeInterval(1800),
                                   mode: duration == nil && end != nil ? .endTime : .duration, allowsDuration: true,
                                   onCancel: { choosingEnd = false }) { newEnd, newDuration in
                        let retention = end.map { max(0, retentionUntil.timeIntervalSince($0)) } ?? 86_400
                        withAnimation(.easeInOut(duration: 0.22)) {
                            end = newEnd
                            duration = newDuration
                            retentionUntil = newEnd.addingTimeInterval(retention)
                            choosingEnd = false
                        }
                    }
                    .sharePickerCallout(pointerOffset: 0, alignment: .topTrailing)
                }
                if let end, !choosingEnd {
                    DatePicker(duration == nil ? "Last location visible until" : "Last location visible until (estimated)", selection: $retentionUntil, in: end...,
                               displayedComponents: [.date, .hourAndMinute])
                }
                if let error { Text(error).foregroundStyle(Color.zoodRed) }
                Button {
                    guard let end else { return }
                    let shareEnd = duration.map { Date().addingTimeInterval($0) } ?? end
                    let retention = retentionUntil.timeIntervalSince(end)
                    isSending = true
                    Task {
                        defer { isSending = false }
                        do {
                            try await model.startTemporaryShare(with: friend, until: shareEnd, retainFor: retention)
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                } label: {
                    Text("Start Temporary Share")
                        .frame(maxWidth: .infinity)
                }
                .prominentActionStyle(tint: .zoodGreen)
                .disabled(isSending || choosingEnd || end.map { (duration == nil && $0 <= Date()) || retentionUntil < $0 } != false)
            }
        }
    }
}

/// The wheels edit a draft. Live sharing changes only after Save.
struct ShareEndPicker: View {
    enum Mode: Hashable { case endTime, duration }

    @State private var mode: Mode
    @State private var end: Date
    @State private var hours: Int
    @State private var minutes: Int
    private let earliest: Date
    private let allowsDuration: Bool
    let onCancel: () -> Void
    let onSave: (Date, TimeInterval?) -> Void

    init(end: Date, mode: Mode = .endTime, allowsDuration: Bool,
         onCancel: @escaping () -> Void, onSave: @escaping (Date, TimeInterval?) -> Void) {
        let now = Date()
        let earliest = Date(timeIntervalSince1970: (floor(now.timeIntervalSince1970 / 60) + 1) * 60)
        self.earliest = earliest
        self.allowsDuration = allowsDuration
        self.onCancel = onCancel
        _mode = State(initialValue: mode)
        _end = State(initialValue: max(end, earliest))
        let durationMinutes = max(1, Int(ceil(end.timeIntervalSince(now) / 60)))
        _hours = State(initialValue: durationMinutes / 60)
        _minutes = State(initialValue: durationMinutes % 60)
        self.onSave = onSave
    }

    private var duration: TimeInterval { TimeInterval(hours * 3600 + minutes * 60) }

    var body: some View {
        VStack(spacing: Spacing.medium) {
            if allowsDuration {
                Picker("Adjust sharing time", selection: $mode) {
                    Text("End Time").tag(Mode.endTime)
                    Text("Duration").tag(Mode.duration)
                }
                .pickerStyle(.segmented)
                .compatOnChange(of: mode) { newMode in
                    if newMode == .endTime {
                        end = max(earliest, Date().addingTimeInterval(duration))
                    } else {
                        let total = max(1, Int(ceil(end.timeIntervalSinceNow / 60)))
                        hours = total / 60
                        minutes = total % 60
                    }
                }
            }
            Group {
                if mode == .endTime {
                    DatePicker("Share until", selection: $end, in: earliest..., displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .accessibilityLabel("Share until")
                } else {
                    HStack(spacing: 0) {
                        Picker("Hours", selection: $hours) {
                            ForEach(0...max(24, hours), id: \.self) { Text("\($0) hr").tag($0) }
                        }
                        Picker("Minutes", selection: $minutes) {
                            ForEach(0..<60, id: \.self) { Text("\($0) min").tag($0) }
                        }
                    }
                    .pickerStyle(.wheel)
                }
            }
            .frame(height: 172)
            .clipped()

            HStack(spacing: Spacing.medium) {
                Button(action: onCancel) {
                    Text("Cancel")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.zoodBlueDark)

                Button {
                    onSave(mode == .endTime ? end : Date().addingTimeInterval(duration), mode == .duration ? duration : nil)
                } label: {
                    Text("Save")
                        .frame(maxWidth: .infinity)
                }
                .prominentActionStyle(tint: .zoodGreen)
                .disabled(mode == .endTime ? end <= Date() : duration == 0)
            }
            .controlSize(.large)
        }
        .padding(Spacing.large)
        .frame(maxWidth: 420)
    }
}

private extension View {
    func sharePickerCallout(pointerOffset: CGFloat, alignment: Alignment = .top) -> some View {
        let background = Color(.secondarySystemGroupedBackground)
        return self
            .background(background, in: RoundedRectangle(cornerRadius: 22))
            .overlay(alignment: alignment) {
                Image(systemName: "triangle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(background)
                    .padding(.trailing, alignment == .topTrailing ? 24 : 0)
                    .offset(x: pointerOffset, y: -10)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
            .padding(.top, 7)
    }
}

/// Shown above the friend bar while a timed share runs (Android's "peeking" sheet). Tap to open the controls.
struct TimedSharePeekBar: View {
    @EnvironmentObject private var model: AppModel
    let onTap: () -> Void

    var body: some View {
        if let share = model.timedShare {
            Button(action: onTap) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: Spacing.medium) {
                        ZStack {
                            Circle().stroke(Color.secondary.opacity(0.25), lineWidth: 4)
                            Circle()
                                .trim(from: 0, to: share.fractionRemaining(at: context.date))
                                .stroke(Color.zoodBlue, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: Spacing.hairline) {
                            Text("Timed sharing is on").font(.subheadline.weight(.semibold))
                            Text("\(TimedShare.shortLabel(share.remaining(at: context.date))) left")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.up").foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, Spacing.large)
                    .padding(.vertical, Spacing.medium)
                }
                .floatingSurface(in: RoundedRectangle(cornerRadius: 20, style: .continuous), interactive: true)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Spacing.medium)
            .accessibilityLabel(Text("Timed sharing is on. Open timed sharing controls."))
        }
    }
}
