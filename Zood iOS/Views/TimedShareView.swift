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
        ContentFittedSheet(title: "Timed Sharing") {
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
                    .tint(.zoodGreenFill)
                    .padding(Spacing.large)
                    .cardSurface(in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(spacing: Spacing.small) {
                        countdown
                        if editingEnd, let share = model.timedShare {
                            ShareEndPicker(end: share.expiresAt, mode: initialPickerMode,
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
                            .prominentActionStyle(tint: .blue)

                            Button {
                                showingShareSheet = true
                            } label: {
                                Label("Share Link", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .prominentActionStyle(tint: .blue)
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
                        .stroke(Color.zoodBlueFill, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: fraction)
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
                .stroke(Color.zoodBlueFill, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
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
    @State private var duration: TimeInterval?
    @State private var retentionEnd: Date?
    @State private var retentionDuration: TimeInterval?
    @State private var editing: Field?
    @State private var retentionPickerStart: Date?
    @State private var error: String?
    @State private var isSending = false

    private enum Field { case live, retention }

    init(friend: Friend, initialEnd: Date? = nil) {
        self.friend = friend
        _end = State(initialValue: initialEnd)
    }

    private func liveEnd(at now: Date) -> Date? {
        duration.map { now.addingTimeInterval($0) } ?? end
    }

    var body: some View {
        ContentFittedSheet(title: "Share Temporarily", showsCloseButton: true) {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text("Share live location with \(friend.displayName).")
                    .font(.subheadline)
                timeRow("Live updates until", field: .live, end: end, duration: duration)
                if editing == .live {
                    ShareEndPicker(end: liveEnd(at: .now) ?? Date().addingTimeInterval(1800),
                                   mode: duration != nil || end == nil ? .duration : .endTime,
                                   onCancel: closePicker) { date, interval in
                        end = date
                        duration = interval
                        if let retentionEnd, retentionEnd < date { self.retentionEnd = nil }
                        closePicker()
                    }
                    .sharePickerCallout(pointerOffset: 0, alignment: .topTrailing)
                }
                if end != nil, editing != .live {
                    timeRow("Last location visible until", field: .retention,
                            end: retentionEnd, duration: retentionDuration)
                    if editing == .retention, let start = retentionPickerStart {
                        ShareEndPicker(end: retentionEnd ?? start.addingTimeInterval(retentionDuration ?? 0),
                                       mode: retentionEnd == nil ? .duration : .endTime, startsAt: start,
                                       onCancel: closePicker) { date, interval in
                            retentionEnd = interval == nil && date > start ? date : nil
                            retentionDuration = interval.flatMap { $0 > 0 ? $0 : nil }
                            closePicker()
                        }
                        .sharePickerCallout(pointerOffset: 0, alignment: .topTrailing)
                    } else if retentionEnd == nil && retentionDuration == nil {
                        Text("By default, the last location disappears when live sharing ends.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                if let error { Text(error).foregroundStyle(Color.zoodRed) }
                Button {
                    guard let shareEnd = liveEnd(at: .now), shareEnd > Date() else {
                        error = String(localized: "Choose a future time for live updates to end.")
                        return
                    }
                    let retention = retentionDuration ?? retentionEnd.map { $0.timeIntervalSince(shareEnd) } ?? 0
                    guard retention >= 0 else {
                        error = String(localized: "Choose a time at or after live updates end.")
                        return
                    }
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
                    Label("Start Temporary Share", systemImage: "clock")
                        .frame(maxWidth: .infinity)
                }
                .prominentActionStyle(tint: .green)
                .disabled(isSending || editing != nil || liveEnd(at: .now) == nil)
            }
        }
    }

    private func timeRow(_ title: LocalizedStringKey, field: Field, end: Date?, duration: TimeInterval?) -> some View {
        HStack(alignment: .center, spacing: Spacing.small) {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    editing = editing == field ? nil : field
                    retentionPickerStart = editing == .retention ? liveEnd(at: .now) : nil
                    error = nil
                }
            } label: {
                HStack(alignment: .center, spacing: Spacing.tight) {
                    if end != nil || duration != nil {
                        Image(systemName: "pencil.circle")
                            .accessibilityHidden(true)
                    }
                    if let duration {
                        let minutes = Int(duration) / 60
                        Text(DateComponentsFormatter.localizedString(
                            from: DateComponents(day: minutes / 1440, hour: (minutes / 60) % 24, minute: minutes % 60), unitsStyle: .abbreviated
                        ) ?? TimedShare.shortLabel(duration))
                    } else if let end {
                        dateAndTime(end)
                    } else {
                        Text("Choose…")
                    }
                }
                .multilineTextAlignment(.trailing)
            }
            .prominentActionStyle(tint: .blue)
            .controlSize(.small)
            .accessibilityLabel(Text(title))
            .accessibilityValue(end == nil && duration == nil ? Text("Choose…") :
                duration.map { Text(TimedShare.shortLabel($0)) } ??
                end.map { Text($0, format: Date.FormatStyle.amidstDateTime) } ?? Text(""))
        }
    }

    @ViewBuilder
    private func dateAndTime(_ value: Date) -> some View {
        let date = value.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
        let time = value.formatted(date: .omitted, time: .shortened)
        let stacked = VStack(alignment: .trailing, spacing: 0) {
            Text(date)
            Text("at \(time)").fixedSize(horizontal: true, vertical: false)
        }
        if #available(iOS 16, *) {
            ViewThatFits(in: .horizontal) {
                Text("\(date) at \(time)").fixedSize(horizontal: true, vertical: false)
                stacked.fixedSize(horizontal: true, vertical: false)
                stacked
            }
        } else {
            stacked
        }
    }

    private func closePicker() {
        withAnimation(.easeInOut(duration: 0.22)) { editing = nil }
    }
}

/// The wheels edit a draft. Live sharing changes only after Save.
struct ShareEndPicker: View {
    enum Mode: Hashable { case endTime, duration }

    @State private var mode: Mode
    @State private var end: Date
    @State private var days: Int
    @State private var hours: Int
    @State private var minutes: Int
    private let earliest: Date
    private let startsAt: Date?
    let onCancel: () -> Void
    let onSave: (Date, TimeInterval?) -> Void

    init(end: Date, mode: Mode = .endTime, startsAt: Date? = nil,
         onCancel: @escaping () -> Void, onSave: @escaping (Date, TimeInterval?) -> Void) {
        let now = Date()
        let earliest = startsAt ?? Date(timeIntervalSince1970: (floor(now.timeIntervalSince1970 / 60) + 1) * 60)
        self.earliest = earliest
        self.startsAt = startsAt
        self.onCancel = onCancel
        _mode = State(initialValue: mode)
        _end = State(initialValue: max(end, earliest))
        let durationMinutes = max(startsAt == nil ? 1 : 0, Int(ceil(end.timeIntervalSince(startsAt ?? now) / 60)))
        _days = State(initialValue: durationMinutes / 1440)
        _hours = State(initialValue: (durationMinutes / 60) % 24)
        _minutes = State(initialValue: durationMinutes % 60)
        self.onSave = onSave
    }

    private var duration: TimeInterval { TimeInterval(days * 86_400 + hours * 3600 + minutes * 60) }

    var body: some View {
        VStack(spacing: Spacing.medium) {
            Picker("Adjust sharing time", selection: $mode) {
                Text("End Time").tag(Mode.endTime)
                Text("Duration").tag(Mode.duration)
            }
            .pickerStyle(.segmented)
            .compatOnChange(of: mode) { newMode in
                let start = startsAt ?? .now
                if newMode == .endTime {
                    end = max(earliest, start.addingTimeInterval(duration))
                } else {
                    let total = max(startsAt == nil ? 1 : 0, Int(ceil(end.timeIntervalSince(start) / 60)))
                    days = total / 1440
                    hours = (total / 60) % 24
                    minutes = total % 60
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
                        Picker("Days", selection: $days) {
                            ForEach(0...max(30, days), id: \.self) { Text("\($0) d").tag($0) }
                        }
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .clipped()
                        Picker("Hours", selection: $hours) {
                            ForEach(0..<24, id: \.self) { Text("\($0) hr").tag($0) }
                        }
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .clipped()
                        Picker("Minutes", selection: $minutes) {
                            ForEach(0..<60, id: \.self) { Text("\($0) min").tag($0) }
                        }
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .clipped()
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
                .prominentActionStyle(tint: .yellow)

                Button {
                    onSave(mode == .endTime ? end : (startsAt ?? .now).addingTimeInterval(duration), mode == .duration ? duration : nil)
                } label: {
                    Text("Save")
                        .frame(maxWidth: .infinity)
                }
                .prominentActionStyle(tint: .green)
                .disabled(startsAt == nil && (mode == .endTime ? end <= Date() : duration == 0))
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
                                .stroke(Color.zoodBlueFill, style: StrokeStyle(lineWidth: 4, lineCap: .round))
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
