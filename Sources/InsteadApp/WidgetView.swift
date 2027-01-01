import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WidgetView: View {
    @Bindable var state: AppState
    let onDismissNudge: () -> Void
    let onOpenSettings: () -> Void

    private enum FocusField: Hashable {
        case note(UUID)
        case addRow
    }

    @State private var newNoteText = ""
    @State private var hoveredNoteID: UUID? = nil
    @FocusState private var focusedField: FocusField?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if state.isNudging && !state.nudgeHeadline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(state.nudgeHeadline)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Dismiss") {
                        onDismissNudge()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)
            }

            if let error = state.lastBrowserError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 2)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach($state.notes) { $item in
                        noteRow(item: $item)
                    }

                    if !state.isNudging {
                        addNoteRow
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(LiquidGlassCardModifier(cornerRadius: 20))
        .contextMenu {
            Button("Settings…") {
                onOpenSettings()
            }
            if state.isNudging {
                Button("Dismiss") {
                    onDismissNudge()
                }
            }
        }
    }

    private func noteRow(item: Binding<NoteItem>) -> some View {
        let id = item.wrappedValue.id
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)

            TextField("", text: item.text)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .focused($focusedField, equals: .note(id))
                .onSubmit {
                    guard !state.isNudging else { return }
                    let nextID = state.insertEmptyNote(after: id)
                    focusedField = .note(nextID)
                }

            if hoveredNoteID == id && !state.isNudging {
                Button {
                    state.deleteNote(id: id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
        .onHover { isHovering in
            hoveredNoteID = isHovering ? id : (hoveredNoteID == id ? nil : hoveredNoteID)
        }
    }

    private var addNoteRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                let trimmed = newNoteText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    state.addNote(trimmed)
                    newNoteText = ""
                    focusedField = .addRow
                } else {
                    let nextID = state.insertEmptyNote(after: state.notes.last?.id)
                    focusedField = .note(nextID)
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            TextField("Add…", text: $newNoteText)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(.primary)
                .focused($focusedField, equals: .addRow)
                .onSubmit {
                    let trimmed = newNoteText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        state.addNote(trimmed)
                        newNoteText = ""
                        focusedField = .addRow
                    } else {
                        let nextID = state.insertEmptyNote(after: state.notes.last?.id)
                        focusedField = .note(nextID)
                    }
                }
        }
        .padding(.vertical, 2)
    }
}

struct SettingsView: View {
    @Bindable var state: AppState
    let onResetPosition: () -> Void

    @State private var selectedTab: SettingsTab = .rules
    @State private var newSiteText = ""
    @State private var newSiteSchedule: TriggerSchedule = .always
    @State private var newAppSchedule: TriggerSchedule = .outsideWorktime
    @State private var customHolidayDate = Date()

    enum SettingsTab: String, CaseIterable, Identifiable {
        case rules = "Triggers"
        case worktime = "Worktime"
        case general = "General"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Instead Settings")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                Spacer()
                Picker("", selection: $selectedTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 230)
            }
            .padding(.top, 26)

            Divider().opacity(0.25)

            ScrollView {
                switch selectedTab {
                case .rules:
                    rulesTab
                case .worktime:
                    worktimeTab
                case .general:
                    generalTab
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
        .frame(width: 460, height: 470)
        .modifier(LiquidGlassCardModifier(cornerRadius: 20))
    }

    // MARK: - Triggers Tab (Websites + Apps)

    private var rulesTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Websites")
                    .font(.system(size: 13, weight: .semibold))
                Text("Exact host match (youtube.com won't match music.youtube.com). Use *.site.com for all subdomains.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    TextField("e.g. youtube.com", text: $newSiteText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5, design: .monospaced))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .onSubmit { submitNewSite() }

                    Picker("", selection: $newSiteSchedule) {
                        ForEach(TriggerSchedule.allCases, id: \.self) { sched in
                            Text(sched.label).tag(sched)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 100)

                    Button("Add") { submitNewSite() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }

                VStack(spacing: 4) {
                    ForEach($state.siteRules) { $rule in
                        HStack(spacing: 8) {
                            Text(rule.pattern)
                                .font(.system(size: 12.5, design: .monospaced))
                            Spacer()
                            Picker("", selection: $rule.schedule) {
                                ForEach(TriggerSchedule.allCases, id: \.self) { sched in
                                    Text(sched.label).tag(sched)
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 96)

                            Button {
                                state.removeSiteRule(id: rule.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            Divider().opacity(0.25)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Desktop Apps")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Picker("", selection: $newAppSchedule) {
                        ForEach(TriggerSchedule.allCases, id: \.self) { sched in
                            Text(sched.label).tag(sched)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 96)

                    Button("Add App…") {
                        pickApp()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Text("Set to \"Off-hours\" to allow opening during worktime, and nudge on evenings, weekends & holidays.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if state.appRules.isEmpty {
                    Text("No apps added yet.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: 4) {
                        ForEach($state.appRules) { $rule in
                            HStack(spacing: 8) {
                                Text(rule.name)
                                    .font(.system(size: 12.5))
                                Spacer()
                                Picker("", selection: $rule.schedule) {
                                    ForEach(TriggerSchedule.allCases, id: \.self) { sched in
                                        Text(sched.label).tag(sched)
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(width: 96)

                                Button {
                                    state.removeAppRule(id: rule.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Worktime & Holidays Tab

    private var worktimeTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle("Enable worktime schedule", isOn: $state.workSchedule.enabled)
                .font(.system(size: 13, weight: .medium))

            Text(state.workSchedule.statusSummary())
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            Group {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Start")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        DatePicker(
                            "",
                            selection: minutesBinding(for: \.startMinutes),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("End")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        DatePicker(
                            "",
                            selection: minutesBinding(for: \.endMinutes),
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Workdays")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        ForEach([(2, "M"), (3, "T"), (4, "W"), (5, "T"), (6, "F"), (7, "S"), (1, "S")], id: \.0) { day, label in
                            let selected = state.workSchedule.workdays.contains(day)
                            Button {
                                if selected {
                                    state.workSchedule.workdays.remove(day)
                                } else {
                                    state.workSchedule.workdays.insert(day)
                                }
                            } label: {
                                Text(label)
                                    .font(.system(size: 12, weight: .semibold))
                                    .frame(width: 30, height: 28)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                    .foregroundStyle(selected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().opacity(0.25)

                VStack(alignment: .leading, spacing: 8) {
                    Text("National Holidays")
                        .font(.system(size: 13, weight: .semibold))
                    Text("National holidays are automatically treated as off-hours.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Picker("Country", selection: $state.workSchedule.holidayCountryCode) {
                        ForEach(HolidayCalendar.supportedCountries) { country in
                            Text(country.name).tag(country.code)
                        }
                    }
                    .frame(maxWidth: 260)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Extra Days Off")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        DatePicker("", selection: $customHolidayDate, displayedComponents: .date)
                            .labelsHidden()
                        Button("Add Day Off") {
                            let iso = Self.isoDateString(from: customHolidayDate)
                            if !state.workSchedule.customHolidays.contains(iso) {
                                state.workSchedule.customHolidays.append(iso)
                                state.workSchedule.customHolidays.sort()
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    if !state.workSchedule.customHolidays.isEmpty {
                        VStack(spacing: 4) {
                            ForEach(state.workSchedule.customHolidays, id: \.self) { iso in
                                HStack {
                                    Text(iso)
                                        .font(.system(size: 12, design: .monospaced))
                                    Spacer()
                                    Button {
                                        state.workSchedule.customHolidays.removeAll { $0 == iso }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                    }
                }
            }
            .disabled(!state.workSchedule.enabled)
            .opacity(state.workSchedule.enabled ? 1.0 : 0.5)
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Pop-over message")
                    .font(.system(size: 13, weight: .semibold))
                TextField("Hey! You're about to \"doomscroll\" again.", text: $state.nudgeHeadline)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Toggle("Stick to desktop when idle", isOn: $state.stickToDesktop)
            Toggle("Lock widget position", isOn: $state.lockPosition)

            Text("Unlock position temporarily if you want to drag the widget to a different spot on your desktop.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Reset Position") {
                onResetPosition()
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - Helpers

    private func submitNewSite() {
        if state.addSiteRule(newSiteText, schedule: newSiteSchedule) {
            newSiteText = ""
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url {
            let bundle = Bundle(url: url)
            let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            let bundleID = bundle?.bundleIdentifier
            state.addAppRule(name: name, bundleIdentifier: bundleID, schedule: newAppSchedule)
        }
    }

    private func minutesBinding(for keyPath: WritableKeyPath<WorkSchedule, Int>) -> Binding<Date> {
        Binding<Date>(
            get: {
                let mins = state.workSchedule[keyPath: keyPath]
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = mins / 60
                comps.minute = mins % 60
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { newDate in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                let h = comps.hour ?? 0
                let m = comps.minute ?? 0
                state.workSchedule[keyPath: keyPath] = h * 60 + m
            }
        )
    }

    private static func isoDateString(from date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2027, comps.month ?? 1, comps.day ?? 1)
    }
}

private struct LiquidGlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                )
        }
    }
}
