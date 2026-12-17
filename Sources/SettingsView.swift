import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SettingsView: View {
    @ObservedObject var data: LocalData
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft: AppearanceSettings
    @State private var tab = 0
    @State private var choosingFolder = false
    @State private var restoreName: String?
    @State private var confirmKeep = false

    init(data: LocalData) {
        self.data = data
        _draft = State(initialValue: data.store.preferences)
    }

    private var palette: SpacePalette { SpacePalette(settings: draft) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Ustawienia", selection: $tab) {
                    Text("Wygląd").tag(0)
                    Text("Kopie iCloud").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20).padding(.bottom, 8)
                if tab == 0 { appearanceList }
                else { backupList }
            }
            .background(palette.background)
            .foregroundStyle(palette.ink)
            .navigationTitle("Ustawienia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(palette.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zamknij") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if tab == 0 {
                        Button("Zapisz") {
                            if data.applyAppearance(draft) {
                                if draft.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
                                dismiss()
                            }
                        }
                        .fontWeight(.semibold)
                        .disabled(!data.isAvailable)
                    }
                }
            }
            .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let folder): data.connect(folder)
                case .failure(let error): data.errorMessage = error.localizedDescription
                }
            }
            .confirmationDialog("Odtworzyć tę kopię?", isPresented: Binding(
                get: { restoreName != nil }, set: { if !$0 { restoreName = nil } }
            ), titleVisibility: .visible) {
                Button("Odtwórz", role: .destructive) {
                    if let restoreName { data.restoreCloud(restoreName) }
                    restoreName = nil
                }
                Button("Anuluj", role: .cancel) { restoreName = nil }
            } message: {
                Text("Obecne wpisy i wygląd zostaną zastąpione. Przed zmianą aplikacja zapisze istniejące dane w osobnej kopii.")
            }
            .confirmationDialog("Zachować lokalne dane?", isPresented: $confirmKeep, titleVisibility: .visible) {
                Button("Zapisz swoje dane jako nową kopię") { data.keepLocal() }
                Button("Anuluj", role: .cancel) {}
            } message: {
                Text("Wcześniejsze kopie pozostaną w folderze. Jeśli instalujesz aplikację ponownie, wybierz najpierw kopię do odtworzenia.")
            }
            .alert("NWWH", isPresented: Binding(get: { data.errorMessage != nil }, set: { if !$0 { data.errorMessage = nil } })) {
                Button("OK") { data.errorMessage = nil }
            } message: { Text(data.errorMessage ?? "") }
            .onChange(of: data.store.preferences) { value in
                draft = value
            }
        }
        .environment(\.spacePalette, palette)
        .preferredColorScheme(palette.preferredScheme)
        .tint(palette.accent)
        .interactiveDismissDisabled(data.cloudBusy || draft != data.store.preferences)
    }

    private var appearanceList: some View {
        List {
            Section {
                preview
                ForEach(VisualTheme.allCases) { theme in
                    themeRow(theme)
                }
            } header: { Text("Motyw").spaceSectionTitle() }

            if draft.theme == .custom {
                Section {
                    ColorPicker("Kolor bazowy", selection: rgbBinding(\.customBase), supportsOpacity: false)
                    ColorPicker("Kolor akcentu", selection: rgbBinding(\.customAccent), supportsOpacity: false)
                } header: { Text("Własna paleta").spaceSectionTitle() }
            }
            Section {
                ForEach(Segment.allCases) { segment in
                    HStack {
                        Image(systemName: segment.symbol)
                            .foregroundStyle(palette.ink)
                            .frame(width: 34, height: 34)
                            .background(palette.tint(for: segment), in: Circle())
                            .accessibilityHidden(true)
                        ColorPicker(segment.name, selection: segmentBinding(segment), supportsOpacity: false)
                    }
                }
                Button("Przywróć kolory motywu") { draft.segmentColors = [:] }
                    .disabled(draft.segmentColors.isEmpty)
            } header: { Text("Kolory segmentów").spaceSectionTitle() }
            Section {
                Picker("Tryb", selection: $draft.mode) {
                    ForEach(VisualMode.allCases) { Text($0.name).tag($0) }
                }
                Picker("Czcionka tytułów", selection: $draft.font) {
                    ForEach(VisualFont.allCases) { Text($0.name).tag($0) }
                }
                Picker("Logo w aplikacji", selection: $draft.logo) {
                    ForEach(LogoStyle.allCases) { Text($0.name).tag($0) }
                }
            } header: { Text("Styl").spaceSectionTitle() }
            Section {
                VStack(alignment: .leading, spacing: 5) {
                    HStack { Text("Animacje"); Spacer(); Text("\(Int(draft.motion * 100))%").monospacedDigit() }
                    Slider(value: $draft.motion, in: 0...1, step: 0.05)
                        .accessibilityLabel("Intensywność animacji")
                }
                VStack(alignment: .leading, spacing: 5) {
                    HStack { Text("Światła w tle"); Spacer(); Text("\(Int(draft.lights * 100))%").monospacedDigit() }
                    Slider(value: $draft.lights, in: 0...1, step: 0.05)
                        .accessibilityLabel("Intensywność świateł")
                }
                Toggle("Wibracje przy interakcjach", isOn: $draft.haptics)
            } header: { Text("Ruch i dotyk").spaceSectionTitle() }
            Section {
                Button("Przywróć domyślny wygląd", role: .destructive) { draft = AppearanceSettings() }
            }
        }
        .spaceList()
    }

    private var preview: some View {
        HStack(spacing: 14) {
            Image(draft.logo == .gaming ? "Mark" : "ClassicMark")
                .resizable().frame(width: 62, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 7) {
                Text("Nie wal w chuja").font(.system(.title3, design: palette.font).weight(.semibold))
                HStack(spacing: 6) {
                    ForEach(Segment.allCases.dropFirst()) { segment in
                        Circle().fill(SpacePalette.rgbColor(palette.segmentRGB(segment))).frame(width: 13, height: 13)
                    }
                }.accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .spaceCard()
        .spaceListRow()
    }

    private func themeRow(_ theme: VisualTheme) -> some View {
        var settings = draft
        settings.theme = theme
        settings.segmentColors = [:]
        let example = SpacePalette(settings: settings)
        let colors = example.colors(dark: theme != .soft)
        return Button {
            withAnimation(reduceMotion || draft.motion == 0 ? nil : .easeInOut(duration: 0.24 * draft.motion)) { draft.theme = theme }
        } label: {
            HStack(spacing: 12) {
                HStack(spacing: 3) {
                    ForEach(Array([colors.background, colors.accent, colors.segments[5]].enumerated()), id: \.offset) { _, rgb in
                        RoundedRectangle(cornerRadius: 6)
                            .fill(SpacePalette.rgbColor(rgb)).frame(width: 18, height: 34)
                    }
                }
                .accessibilityHidden(true)
                Text(theme.name).fontWeight(.medium)
                Spacer()
                if draft.theme == theme { Image(systemName: "checkmark.circle.fill").foregroundStyle(palette.accent) }
            }
            .foregroundStyle(palette.ink)
            .spaceCard(fill: draft.theme == theme ? palette.tint(for: .title) : palette.surface)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(draft.theme == theme ? .isSelected : [])
        .spaceListRow()
    }

    private func rgbBinding(_ path: WritableKeyPath<AppearanceSettings, UInt32>) -> Binding<Color> {
        Binding(get: { SpacePalette.rgbColor(draft[keyPath: path]) },
                set: { draft[keyPath: path] = rgb($0) })
    }

    private func segmentBinding(_ segment: Segment) -> Binding<Color> {
        Binding(get: { SpacePalette.rgbColor(palette.segmentRGB(segment)) },
                set: { draft.segmentColors[String(segment.rawValue)] = rgb($0) })
    }

    private func rgb(_ color: Color) -> UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 1
        guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &alpha) else { return 0x7C8488 }
        func channel(_ v: CGFloat) -> UInt32 { UInt32(min(255, max(0, (v * 255).rounded()))) }
        return channel(r) << 16 | channel(g) << 8 | channel(b)
    }

    private var backupList: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Image(systemName: data.cloudLastSaved == nil ? "externaldrive.badge.icloud" : "checkmark.icloud")
                            .font(.title2).foregroundStyle(palette.accent)
                        Text(data.cloudStatus).font(.subheadline.weight(.semibold))
                    }
                    if let saved = data.cloudLastSaved {
                        Text("Ostatni zapis pliku: \(saved.formatted(date: .abbreviated, time: .shortened))")
                            .font(.footnote).foregroundStyle(palette.muted)
                    }
                    if data.cloudBusy { ProgressView() }
                    Text("Zapis pliku nie potwierdza jeszcze przesłania do iCloud. Przed usunięciem aplikacji sprawdź folder w Plikach i upewnij się, że kopia jest zsynchronizowana.")
                        .font(.footnote).foregroundStyle(palette.muted)
                }
                .spaceCard().spaceListRow()
                if !data.cloudConnected && !data.cloudAwaitingChoice {
                    Button { choosingFolder = true } label: { Label("Wybierz folder w iCloud Drive", systemImage: "folder.badge.plus") }
                }
                if data.cloudConnected {
                    Button { data.requestBackup(force: true) } label: { Label("Zapisz kopię teraz", systemImage: "square.and.arrow.up") }
                    Button { data.refreshSnapshots() } label: { Label("Odśwież listę kopii", systemImage: "arrow.clockwise") }
                }
                if data.cloudAwaitingChoice {
                    Button { data.refreshSnapshots() } label: { Label("Odśwież listę kopii", systemImage: "arrow.clockwise") }
                    Button(data.cloudSnapshots.isEmpty ? "Utwórz pierwszą kopię" : "Zachowaj lokalne dane jako nową kopię") { confirmKeep = true }
                }
                if data.cloudConnected || data.cloudAwaitingChoice {
                    Button("Odłącz folder", role: .destructive) { data.disconnect() }
                }
            } header: { Text("Kopia zewnętrzna").spaceSectionTitle() }
            .disabled(data.cloudBusy || !data.isAvailable)
            if !data.cloudSnapshots.isEmpty {
                Section {
                    ForEach(Array(data.cloudSnapshots.prefix(200)), id: \.self) { name in
                        Button {
                            restoreName = name
                        } label: {
                            HStack {
                                Image(systemName: "doc.text")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(SnapshotName.date(name)?.formatted(date: .abbreviated, time: .standard) ?? name)
                                    if name == data.cloudSnapshots.first { Text("Najnowsza kopia").font(.caption).foregroundStyle(palette.muted) }
                                }
                                Spacer()
                                Image(systemName: "arrow.counterclockwise")
                            }.foregroundStyle(palette.ink)
                        }
                    }
                } header: { Text("Historia kopii (\(data.cloudSnapshots.count))").spaceSectionTitle() }
                .disabled(data.cloudBusy || !data.isAvailable)
            }
            Section {
                Text("W Plikach utwórz folder NWWH w głównym katalogu iCloud Drive. Wybierz go tutaj. Po reinstalacji wybierz ten sam folder i odtwórz ostatnią kopię. Dotychczasowy eksport JSON w Archiwum pozostaje dostępny.")
                    .font(.footnote).foregroundStyle(palette.muted)
            }
        }
        .spaceList()
        .onAppear { if data.cloudConnected { data.refreshSnapshots() } }
    }
}
