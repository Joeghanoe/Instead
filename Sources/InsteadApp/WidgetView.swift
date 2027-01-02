import AppKit
import ServiceManagement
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
            if let error = state.lastBrowserError {
                VStack(alignment: .leading, spacing: 4) {
                    Text(error)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Automation Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary)
                }
                .padding(.bottom, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                ForEach($state.notes) { $item in
                    noteRow(item: $item)
                }

                if state.canAddNote {
                    addNoteRow
                }
            }

            if state.isNudging {
                HStack {
                    Spacer()
                    Button("Dismiss") {
                        onDismissNudge()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(LiquidGlassCardModifier(cornerRadius: 20))
        .environment(\.controlActiveState, .active)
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
        return HStack(alignment: .center, spacing: 8) {
            Text("•")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 12, alignment: .center)

            TextField("", text: item.text)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .focused($focusedField, equals: .note(id))
                .onSubmit {
                    if let nextID = state.insertEmptyNote(after: id) {
                        focusedField = .note(nextID)
                    } else {
                        focusedField = nil
                    }
                }

            Button {
                state.deleteNote(id: id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .opacity(hoveredNoteID == id ? 1 : 0)
            .allowsHitTesting(hoveredNoteID == id)
        }
        .frame(minHeight: 20)
        .padding(.vertical, 1)
        .onHover { isHovering in
            hoveredNoteID = isHovering ? id : (hoveredNoteID == id ? nil : hoveredNoteID)
        }
    }

    private var addNoteRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                let trimmed = newNoteText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    state.addNote(trimmed)
                    newNoteText = ""
                }
                focusedField = .addRow
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 12, height: 16, alignment: .center)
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
                    }
                    focusedField = .addRow
                }

            Color.clear
                .frame(width: 16, height: 16)
        }
        .frame(minHeight: 20)
        .padding(.vertical, 1)
    }
}

struct SettingsView: View {
    @Bindable var state: AppState
    @Bindable var updater: UpdateManager
    let statsStore: DismissStatsStore
    let onResetPosition: () -> Void
    let onOpenUpdateDialog: () -> Void

    @State private var selectedTab: SettingsTab = .general
    @State private var newSiteText = ""
    @State private var newSiteSchedule: TriggerSchedule = .always
    @State private var newAppSchedule: TriggerSchedule = .outsideWorktime
    @State private var customHolidayDate = Date()
    @State private var showingDatePickerPopover = false
    @State private var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String? = nil
    @State private var statsSummary: DailyDismissSummary? = nil

    enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case worktime = "Worktime"
        case rules = "Triggers"
        case stats = "Stats"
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
                .frame(width: 280)
            }
            .padding(.top, 36)

            Divider().opacity(0.25)

            ScrollView {
                switch selectedTab {
                case .rules:
                    rulesTab
                case .worktime:
                    worktimeTab
                case .general:
                    generalTab
                case .stats:
                    statsTab
                }
            }
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
        .frame(width: 490, height: 470)
        .modifier(LiquidGlassCardModifier(cornerRadius: 20))
        .ignoresSafeArea()
        .onAppear {
            statsSummary = statsStore.summary()
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == .stats {
                statsSummary = statsStore.summary()
            }
        }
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

                Text("Set to \"Off-hours\" to allow opening during worktime, and nudge on evenings, weekends & holidays. Browser web apps (PWAs) can also be added here.")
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
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Start")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        timePicker(for: \.startMinutes)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("End")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        timePicker(for: \.endMinutes)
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

                    HStack(spacing: 12) {
                        Button {
                            showingDatePickerPopover.toggle()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "calendar")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Text(Self.displayDateString(from: customHolidayDate))
                                    .font(.system(size: 12.5))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showingDatePickerPopover, arrowEdge: .bottom) {
                            DatePicker("", selection: $customHolidayDate, displayedComponents: .date)
                                .datePickerStyle(.graphical)
                                .labelsHidden()
                                .padding(12)
                        }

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
            Toggle("Launch at login", isOn: Binding(
                get: { launchAtLogin },
                set: { enabled in
                    do {
                        if enabled {
                            try SMAppService.mainApp.register()
                        } else {
                            try SMAppService.mainApp.unregister()
                        }
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                        launchAtLoginError = nil
                    } catch {
                        launchAtLogin = SMAppService.mainApp.status == .enabled
                        launchAtLoginError = error.localizedDescription
                    }
                }
            ))
            if let launchAtLoginError {
                Text(launchAtLoginError)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Toggle("Stick to desktop when idle", isOn: $state.stickToDesktop)
            Toggle("Lock widget position", isOn: $state.lockPosition)
            Toggle("Hide when an app is full-screen", isOn: $state.hideDuringFullscreen)

            HStack {
                Text("Dismiss cooldown")
                    .font(.system(size: 13))
                Spacer()
                Picker("", selection: $state.dismissCooldownMinutes) {
                    Text("Until I leave").tag(0)
                    Text("5 minutes").tag(5)
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                }
                .labelsHidden()
                .frame(width: 130)
            }

            Text("Unlock position temporarily if you want to drag the widget to a different spot on your desktop.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Reset Position") {
                onResetPosition()
            }
            .buttonStyle(.bordered)

            Divider().opacity(0.25)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Updates")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("v\(updater.currentVersion)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                updateStatusLine

                HStack(spacing: 8) {
                    Button("Check for Updates") {
                        Task { await updater.checkForUpdates(userInitiated: true) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(updater.status == .checking || updater.status == .installing)

                    if updater.availableRelease != nil {
                        Button("Update…") {
                            onOpenUpdateDialog()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var updateStatusLine: some View {
        switch updater.status {
        case .idle:
            Text("Checks GitHub Releases automatically once a day.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking for updates…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .upToDate:
            Text("You're up to date.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .updateAvailable(let release):
            Text("Update available: v\(release.version)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
        case .installing:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Downloading & installing update…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    private func timePicker(for keyPath: WritableKeyPath<WorkSchedule, Int>) -> some View {
        let totalMinutes = state.workSchedule[keyPath: keyPath]
        let hourBinding = Binding<Int>(
            get: { totalMinutes / 60 },
            set: { newHour in
                let m = state.workSchedule[keyPath: keyPath] % 60
                state.workSchedule[keyPath: keyPath] = newHour * 60 + m
            }
        )
        let minuteBinding = Binding<Int>(
            get: { (totalMinutes % 60) - ((totalMinutes % 60) % 5) },
            set: { newMinute in
                let h = state.workSchedule[keyPath: keyPath] / 60
                state.workSchedule[keyPath: keyPath] = h * 60 + newMinute
            }
        )

        return HStack(spacing: 4) {
            Picker("", selection: hourBinding) {
                ForEach(0..<24, id: \.self) { h in
                    Text(String(format: "%02d", h)).tag(h)
                }
            }
            .labelsHidden()
            .frame(width: 58)

            Text(":")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)

            Picker("", selection: minuteBinding) {
                ForEach(stride(from: 0, to: 60, by: 5).map { $0 }, id: \.self) { m in
                    Text(String(format: "%02d", m)).tag(m)
                }
            }
            .labelsHidden()
            .frame(width: 58)
        }
    }

    // MARK: - Stats Tab

    private var statsTab: some View {
        let summary = statsSummary ?? statsStore.summary()
        let maxHourCount = max(1, summary.byHour.map(\.count).max() ?? 1)

        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(summary.totalToday)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text("Dismisses today (\(summary.dateDay))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(summary.totalAllTime)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text("All time")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(width: 120, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("By Hour (Today)")
                    .font(.system(size: 13, weight: .semibold))

                if summary.byHour.isEmpty {
                    Text("No dismisses logged today yet.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 5) {
                        ForEach(summary.byHour) { entry in
                            HStack(spacing: 8) {
                                Text(String(format: "%02d:00", entry.hour))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 42, alignment: .leading)

                                GeometryReader { geo in
                                    let ratio = CGFloat(entry.count) / CGFloat(maxHourCount)
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(Color.accentColor.opacity(0.75))
                                        .frame(width: max(6, geo.size.width * ratio), height: 10)
                                        .frame(maxHeight: .infinity, alignment: .center)
                                }
                                .frame(height: 14)

                                Text("\(entry.count)")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .frame(width: 28, alignment: .trailing)
                            }
                        }
                    }
                }
            }

            Divider().opacity(0.25)

            VStack(alignment: .leading, spacing: 6) {
                Text("By App & Website (Today)")
                    .font(.system(size: 13, weight: .semibold))

                if summary.byTarget.isEmpty {
                    Text("Nothing recorded yet.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 4)
                } else {
                    VStack(spacing: 4) {
                        ForEach(summary.byTarget) { item in
                            HStack {
                                Text(item.displayLabel)
                                    .font(.system(size: 12.5))
                                    .lineLimit(1)
                                Spacer()
                                Text("\(item.count)")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button("Refresh") {
                    statsSummary = statsStore.summary()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Reveal SQLite DB") {
                    NSWorkspace.shared.activateFileViewerSelecting([statsStore.databaseURL])
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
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

    private static func isoDateString(from date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2027, comps.month ?? 1, comps.day ?? 1)
    }

    private static func displayDateString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

struct UpdateDialogView: View {
    @Bindable var updater: UpdateManager
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Update Instead?")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))

                if let release = updater.availableRelease {
                    Text("v\(updater.currentVersion) → v\(release.version)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 32)

            Divider().opacity(0.25)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let release = updater.availableRelease {
                        Text(release.notes.isEmpty ? "A new release of Instead is ready to install." : release.notes)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary.opacity(0.9))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if case .failed(let message) = updater.status {
                        Text(message)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.orange)
                    } else {
                        Text("You're running the latest version (v\(updater.currentVersion)).")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)

            Divider().opacity(0.25)

            HStack(spacing: 10) {
                if case .installing = updater.status {
                    ProgressView().controlSize(.small)
                    Text("Installing & restarting…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") {
                    onClose()
                }
                .buttonStyle(.bordered)
                .disabled(updater.status == .installing)

                if updater.availableRelease != nil {
                    Button("Update") {
                        Task { await updater.installAvailableUpdate() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(updater.status == .installing)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
        .frame(width: 400, height: 340)
        .modifier(LiquidGlassCardModifier(cornerRadius: 20))
        .ignoresSafeArea()
    }
}

private struct LiquidGlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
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
        #else
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay(
                shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
            )
        #endif
    }
}
