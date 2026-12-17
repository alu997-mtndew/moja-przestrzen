import SwiftUI
import UniformTypeIdentifiers
import UIKit

@main
struct MojaPrzestrzenApp: App {
    var body: some Scene {
        WindowGroup { HomeView() }
    }
}

struct HomeView: View {
    @StateObject private var data = LocalData()
    @AppStorage("lastSegment") private var lastSegment = Segment.title.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var pageDots
    @State private var showSettings = false
    @State private var brandVisible = false
    @State private var savedNotice = false
    @State private var savedNoticeTask: Task<Void, Never>?
    private var palette: SpacePalette { SpacePalette(settings: data.store.preferences) }
    private var shouldAnimate: Bool { !reduceMotion && palette.motion > 0 }
    private var animationFactor: Double { 0.65 + palette.motion * 0.50 }
    @State private var expanded = false
    @State private var now = Date()
    @State private var editor: EditorDraft?
    @State private var pendingDelete: Deletion?
    @State private var backup: BackupFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var pendingImport: Store?

    private var segment: Segment { Segment(rawValue: lastSegment) ?? .title }
    private var period: Period? {
        switch segment {
        case .daily: .daily
        case .weekly: .weekly
        default: nil
        }
    }
    private var noteKind: NoteKind? {
        switch segment {
        case .problems: .problem
        case .behavior: .behavior
        case .commandments: .commandment
        case .ideas: .idea
        default: nil
        }
    }
    private var pageAnimation: Animation? {
        !shouldAnimate ? nil : .interactiveSpring(response: 0.38 * animationFactor, dampingFraction: 0.94)
    }

    // Vertical reveals settle softly while horizontal paging stays responsive.
    private var panelAnimation: Animation? {
        !shouldAnimate ? nil : .spring(response: 0.46 * animationFactor, dampingFraction: 0.94)
    }

    private var entryAnimation: Animation? { !shouldAnimate ? nil : .easeInOut(duration: 0.26 * animationFactor) }

    private var panelTransition: AnyTransition {
        !shouldAnimate ? .identity : .offset(y: 24 * palette.motion).combined(with: .opacity)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(SpaceButtonStyle())
                .accessibilityLabel("Ustawienia wyglądu i kopii zapasowych")
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            if expanded {
                VStack(spacing: 0) {
                    detailsHeader
                    details
                }
                .transition(panelTransition)
            } else {
                overview.transition(!shouldAnimate ? .identity : .offset(y: -18 * palette.motion).combined(with: .opacity))
            }
            if !expanded {
                positionIndicator.padding(.bottom, 12)
            }
            // Keep the viewport height stable even while the title page is visible.
            navigation
                .opacity(segment == .title ? 0 : 1)
                .allowsHitTesting(segment != .title)
                .accessibilityHidden(segment == .title)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            AmbientBackground(segment: segment, paused: editor != nil || exporting || importing || showSettings)
                .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            if savedNotice {
                Label("Zapisano", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(palette.surface, in: Capsule())
                    .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
                    .padding(.top, 6)
                    .transition(!shouldAnimate ? .identity : .move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .tint(palette.accent)
        .onAppear { now = Date(); data.requestBackup() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { now = Date(); data.requestBackup() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in now = Date() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in now = Date() }
        .task {
            while !Task.isCancelled {
                do {
                    let boundary = Period.calendar.dateInterval(of: .day, for: Date())!.end
                    try await Task.sleep(for: .seconds(max(0.2, boundary.timeIntervalSinceNow)))
                    now = Date()
                } catch { return }
            }
        }
        .sheet(item: $editor) { draft in
            EntryEditor(draft: draft, accent: palette.tint(for: segment)) { draft in
                let success = save(draft)
                if success { notifySaved() }
                return success
            }
            .environment(\.spacePalette, palette)
            .preferredColorScheme(palette.preferredScheme)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(data: data)
        }
        .confirmationDialog("Usunąć ten wpis?", isPresented: showingDelete, titleVisibility: .visible) {
            Button("Usuń", role: .destructive) {
                if let pendingDelete { delete(pendingDelete) }
                pendingDelete = nil
            }
            Button("Anuluj", role: .cancel) { pendingDelete = nil }
        }
        .confirmationDialog("Odtworzyć kopię?", isPresented: showingImport, titleVisibility: .visible) {
            Button("Zastąp dane kopią", role: .destructive) {
                if let pendingImport { _ = data.replace(with: pendingImport) }
                pendingImport = nil
            }
            Button("Anuluj", role: .cancel) { pendingImport = nil }
        } message: {
            Text("Kopia zastąpi wszystkie obecne wpisy i archiwum. Przed odtworzeniem możesz wyeksportować obecne dane.")
        }
        .fileExporter(isPresented: $exporting, document: backup, contentType: .json,
                      defaultFilename: "MojaPrzestrzen-\(Period.dateLabel(Date(), format: "yyyy-MM-dd")).json") { result in
            backup = nil
            if case .failure(let error) = result { data.errorMessage = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json], onCompletion: readBackup)
        .alert(Segment.title.name, isPresented: Binding(
            get: { data.errorMessage != nil },
            set: { if !$0 { data.errorMessage = nil } }
        )) {
            Button("OK") { data.errorMessage = nil }
        } message: { Text(data.errorMessage ?? "") }
        .environment(\.spacePalette, palette)
        .preferredColorScheme(palette.preferredScheme)
    }

    private var showingDelete: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private var showingImport: Binding<Bool> {
        Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } })
    }

    private var pageSelection: Binding<Int> {
        Binding(
            get: { segment.rawValue },
            set: { index in
                guard let destination = Segment(rawValue: index),
                      destination != segment else { return }
                // Native paging already drives the transition and deceleration.
                // Do not start a second SwiftUI spring when the finger is released.
                lastSegment = destination.rawValue
                now = Date()
                tapFeedback()
            }
        )
    }

    private var overview: some View {
        GeometryReader { geometry in
            TabView(selection: pageSelection) {
                ForEach(Segment.allCases) { page in
                    heading(page)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .tag(page.rawValue)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .indexViewStyle(.page(backgroundDisplayMode: .never))
            .simultaneousGesture(
                DragGesture(minimumDistance: 16)
                    .onEnded { value in
                        let x = value.translation.width
                        let y = value.translation.height
                        guard abs(y) > abs(x) * 1.2 else { return }
                        if segment == .title {
                            let start = value.startLocation
                            if abs(start.x - geometry.size.width / 2) < geometry.size.width * 0.30,
                               abs(start.y - geometry.size.height / 2) < geometry.size.height * 0.24,
                               y > 48 {
                                go(to: .daily)
                            }
                        } else if y < -45 {
                            setExpanded(true)
                        }
                    }
            )
            .clipped()
        }
    }

    private func heading(_ page: Segment) -> some View {
        Button {
            if page == .title { go(to: .daily) }
            else if page == segment { setExpanded(true) }
        } label: {
            VStack(spacing: 22) {
                if page == .title {
                    Image(data.store.preferences.logo == .gaming ? "Mark" : "ClassicMark")
                        .resizable().frame(width: 108, height: 108)
                        .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
                        .shadow(color: .black.opacity(0.16), radius: 18, y: 10)
                        .scaleEffect(brandVisible || !shouldAnimate ? 1 : 0.86)
                        .opacity(brandVisible || !shouldAnimate ? 1 : 0)
                        .onAppear { withAnimation(pageAnimation) { brandVisible = true } }
                        .accessibilityHidden(true)
                } else {
                    SectionEmblem(page: page, selected: page == segment)
                }
                VStack(spacing: 9) {
                    Text(page.name)
                        .font(.system(.largeTitle, design: palette.font).weight(.semibold))
                        .foregroundStyle(palette.ink)
                        .spaceTitleGlow(for: page)
                        .fixedSize(horizontal: false, vertical: true)
                    if page == .daily || page == .weekly {
                        Text((page == .daily ? Period.daily : .weekly).label(now))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.muted)
                    }
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .padding(.vertical, 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(page == .title ? "Otwiera segment Codzienne" : "Otwiera wpisy")
    }

    private var positionIndicator: some View {
        HStack(spacing: 7) {
            ForEach(Segment.allCases) { page in
                Circle().fill(palette.muted.opacity(0.28))
                    .frame(width: 6, height: 6)
                    .overlay {
                        if segment == page {
                            Capsule().fill(palette.accent)
                                .frame(width: 16, height: 6)
                                .matchedGeometryEffect(id: "position", in: pageDots)
                        }
                    }
                    .padding(.horizontal, segment == page ? 5 : 0)
            }
        }
        .animation(!shouldAnimate ? nil : .spring(response: 0.36 * animationFactor, dampingFraction: 0.84), value: segment)
        .accessibilityHidden(true)
    }

    private var detailsHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: segment.symbol)
                .font(.headline)
                .foregroundStyle(palette.ink)
                .frame(width: 38, height: 38)
                .background(palette.tint(for: segment), in: Circle())
                .id(segment)
                .transition(!shouldAnimate ? .identity : .scale(scale: 0.82).combined(with: .opacity))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(segment.name)
                    .font(.system(.title2, design: palette.font).weight(.semibold))
                    .foregroundStyle(palette.ink)
                    .spaceTitleGlow(for: segment)
                    .accessibilityAddTraits(.isHeader)
                if let period {
                    Text(period.label(now)).font(.footnote).foregroundStyle(palette.muted)
                }
            }
            .id(segment)
            .transition(!shouldAnimate ? .identity : .opacity)
            Spacer(minLength: 0)
            if segment != .archive {
                Button {
                    now = Date()
                    if let period { editor = .newDuty(period) }
                    if let noteKind { editor = .newNote(noteKind, title: segment.name) }
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(SpaceButtonStyle(fill: palette.tint(for: segment)))
                .accessibilityLabel("Dodaj wpis")
                .disabled(!data.isAvailable)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .gesture(pageGesture(size: .zero, expanded: true))
    }

    @ViewBuilder private var details: some View {
        if let period {
            List {
                ForEach(TaskKind.allCases) { kind in
                    Section {
                        let tasks = data.store.tasks(period, kind, at: now)
                        if tasks.isEmpty { EmptyCard(title: "Brak zadań") }
                        ForEach(tasks.map { $0.0 }) { duty in
                            if let entry = duty.revision(at: period.start(now)) {
                                row(entry.text, edit: { editor = .editDuty(duty, entry, now: now) },
                                    delete: .duty(duty.id, period.start(now)))
                            }
                        }
                    } header: {
                        Text(kind.label(period)).spaceSectionTitle()
                    }
                }
            }
            .spaceList()
            .id(period)
            .transition(!shouldAnimate ? .identity : .opacity)
        } else if let noteKind {
            let notes = data.store.notes(of: noteKind)
            List {
                if notes.isEmpty {
                    EmptyCard(title: "Brak wpisów", detail: "Stuknij +, aby dodać pierwszy wpis.")
                }
                ForEach(notes) { note in
                    let index = noteKind == .commandment ? notes.firstIndex { $0.id == note.id } : nil
                    let date = Period.dateLabel(note.createdAt, format: "d MMM yyyy, HH:mm")
                    row(note.text, number: index.map { $0 + 1 },
                        subtitle: noteKind == .commandment ? nil : date,
                        priority: note.priority,
                        edit: { editor = .editNote(note, title: segment.name) }, delete: .note(note.id))
                }
            }
            .spaceList()
            .id(noteKind)
            .transition(!shouldAnimate ? .identity : .opacity)
        } else {
            ArchiveView(store: data.store, now: now, export: exportBackup, restore: { importing = true })
                .transition(!shouldAnimate ? .identity : .opacity)
        }
    }

    private func row(
        _ text: String, number: Int? = nil, subtitle: String? = nil, priority: Priority? = nil,
        edit: @escaping () -> Void, delete: Deletion
    ) -> some View {
        Button(action: edit) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let number {
                    Text("\(number).").font(.subheadline.weight(.semibold)).foregroundStyle(palette.muted)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(text)
                        .font(.body)
                        .foregroundStyle(palette.ink)
                        .multilineTextAlignment(.leading)
                        .id(text)
                        .transition(!shouldAnimate ? .identity : .opacity)
                    if let priority {
                        Text(priority.rawValue)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.ink)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(priorityTint(priority), in: Capsule())
                            .accessibilityLabel("Priorytet: \(priority.rawValue)")
                    }
                    if let subtitle {
                        Text(subtitle).font(.caption).foregroundStyle(palette.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .spaceCard()
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { pendingDelete = delete } label: { Label("Usuń", systemImage: "trash") }
                .tint(palette.destructive)
        }
        .accessibilityAction(named: Text("Usuń")) { pendingDelete = delete }
        .contextMenu { Button("Usuń", role: .destructive) { pendingDelete = delete } }
        .spaceListRow()
        .transition(!shouldAnimate ? .identity : .scale(scale: 0.97).combined(with: .opacity))
    }

    private func priorityTint(_ priority: Priority) -> Color {
        switch priority {
        case .low: palette.sage
        case .medium: palette.lavender
        case .high: palette.peach
        }
    }

    private var navigation: some View {
        HStack(spacing: 8) {
            navButton("chevron.left", "Poprzedni segment") { move(-1) }
            Spacer(minLength: 0)
            Button { setExpanded(!expanded) } label: {
                Label(expanded ? "Zwiń" : "Otwórz", systemImage: expanded ? "chevron.down" : "chevron.up")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
            }
            .buttonStyle(SpaceButtonStyle(fill: palette.tint(for: segment)))
            Spacer(minLength: 0)
            navButton("chevron.right", "Następny segment") { move(1) }
                .disabled(segment == .archive)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .gesture(pageGesture(size: .zero, expanded: expanded))
    }

    private func navButton(_ icon: String, _ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 44, height: 44) }
            .buttonStyle(SpaceButtonStyle())
            .accessibilityLabel(name)
    }

    // Only the header and bottom controls use this gesture. The native
    // pager owns horizontal movement on overview pages; List owns row gestures.
    private func pageGesture(size: CGSize, expanded isExpanded: Bool) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onEnded { value in
                let x = value.translation.width
                let y = value.translation.height
                guard segment != .title else { return }
                if abs(x) > abs(y) * 1.2 {
                    let projected = value.predictedEndTranslation.width
                    if abs(x) > 48 || (abs(x) > 26 && abs(projected) > 105) {
                        move(x < 0 ? 1 : -1)
                    }
                } else if isExpanded, y > 45, abs(y) > abs(x) {
                    setExpanded(false)
                } else if !isExpanded, y < -45, abs(y) > abs(x) {
                    setExpanded(true)
                }
            }
    }

    private func move(_ step: Int) {
        if let destination = Segment(rawValue: lastSegment + step) { go(to: destination) }
    }

    private func go(to destination: Segment) {
        if destination != segment { tapFeedback() }
        now = Date()
        withAnimation(pageAnimation) {
            lastSegment = destination.rawValue
            expanded = expanded && destination != .title
        }
    }

    private func setExpanded(_ value: Bool) {
        if value != expanded { tapFeedback() }
        now = Date()
        withAnimation(panelAnimation) { expanded = value }
    }

    private func tapFeedback() {
        if palette.settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
    }

    private func notifySaved() {
        if palette.settings.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        savedNoticeTask?.cancel()
        withAnimation(entryAnimation) { savedNotice = true }
        savedNoticeTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(1.3)) }
            catch { return }
            withAnimation(entryAnimation) { savedNotice = false }
        }
    }

    private func save(_ draft: EditorDraft) -> Bool {
        now = Date()
        switch draft.subject {
        case let .duty(period, originalStart):
            if let originalStart, originalStart != period.start(now) {
                data.errorMessage = "Ten okres się skończył. Otwórz ponownie aktualną listę, aby zmienić zadanie."
                return false
            }
            return withAnimation(entryAnimation) {
                data.update { $0.saveDuty(id: draft.entryID, period: period, kind: draft.taskKind, text: draft.cleanedText, now: now) }
            }
        case .note(let kind):
            let time = now
            return withAnimation(entryAnimation) {
                data.update { store in
                    let priority = kind == .idea ? draft.priority : nil
                    if let index = store.notes.firstIndex(where: { $0.id == draft.entryID }) {
                        store.notes[index].text = draft.cleanedText
                        store.notes[index].updatedAt = max(time, store.notes[index].createdAt)
                        store.notes[index].priority = priority
                        store.notes[index].reflections = draft.reflections.isEmpty ? nil : draft.reflections
                    } else {
                        store.notes.append(Note(kind: kind, text: draft.cleanedText, createdAt: time, updatedAt: time, priority: priority))
                    }
                }
            }
        }
    }

    private func delete(_ action: Deletion) {
        now = Date()
        withAnimation(entryAnimation) {
            switch action {
            case .duty(let id, let originalStart):
                guard let period, period.start(now) == originalStart else { return }
                data.update { $0.removeDuty(id, effective: originalStart) }
            case .note(let id): data.update { $0.notes.removeAll { $0.id == id } }
            }
        }
    }

    private func exportBackup() {
        guard data.isAvailable else { data.errorMessage = StorageError.unavailable.localizedDescription; return }
        do {
            backup = BackupFile(bytes: try data.store.encoded())
            exporting = true
        } catch { data.errorMessage = error.localizedDescription }
    }

    private func readBackup(_ result: Result<URL, Error>) {
        do {
            guard data.isAvailable else { throw StorageError.unavailable }
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            pendingImport = try Store.decode(Data(contentsOf: url))
        } catch { data.errorMessage = error.localizedDescription }
    }
}

private enum Deletion {
    case duty(UUID, Date)
    case note(UUID)
}

private struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let bytes: Data

    init(bytes: Data) { self.bytes = bytes }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw StorageError.invalidBackup }
        self.bytes = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}
