import Combine
import Foundation

// The folder is explicitly selected in Files. No iCloud entitlement, account
// credentials or server are used. Every snapshot has a new name, never overwriting
// a previous good backup. FileProvider handles transfer to the selected service.
private enum CloudFiles {
    static func access<T>(_ bookmark: Data, _ work: (URL) throws -> T) throws -> T {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale, folder.startAccessingSecurityScopedResource() else { throw StorageError.unavailable }
        defer { folder.stopAccessingSecurityScopedResource() }
        return try work(folder)
    }
    static func bookmark(for folder: URL) throws -> Data {
        guard folder.startAccessingSecurityScopedResource() else { throw StorageError.unavailable }
        defer { folder.stopAccessingSecurityScopedResource() }
        return try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }
    static func list(_ bookmark: Data) throws -> [String] {
        try access(bookmark) { folder in
            var error: NSError?
            var result: Result<[String], Error>?
            NSFileCoordinator().coordinate(readingItemAt: folder, options: [], error: &error) { url in
                result = Result {
                    try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                        .map(\.lastPathComponent).filter(SnapshotName.isValid).sorted(by: >)
                }
            }
            if let error { throw error }
            guard let result else { throw StorageError.unavailable }
            return try result.get()
        }
    }
    static func read(_ name: String, from bookmark: Data) throws -> Store {
        guard SnapshotName.isValid(name) else { throw StorageError.invalidBackup }
        return try access(bookmark) { folder in
            var error: NSError?
            var result: Result<Store, Error>?
            NSFileCoordinator().coordinate(readingItemAt: folder.appendingPathComponent(name), options: [], error: &error) { url in
                result = Result { try Store.decode(Data(contentsOf: url)) }
            }
            if let error { throw error }
            guard let result else { throw StorageError.unavailable }
            return try result.get()
        }
    }
    static func write(_ bytes: Data, to bookmark: Data) throws -> String {
        _ = try Store.decode(bytes)
        return try access(bookmark) { folder in
            let name = SnapshotName.make()
            var error: NSError?
            var result: Result<Void, Error>?
            NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(name), options: [], error: &error) { url in
                result = Result {
                    guard !FileManager.default.fileExists(atPath: url.path) else { throw StorageError.unavailable }
                    try bytes.write(to: url, options: [.atomic])
                    // A provider write is not a guarantee of remote upload.
                    guard try Data(contentsOf: url) == bytes else { throw StorageError.invalidBackup }
                }
            }
            if let error { throw error }
            guard let result else { throw StorageError.unavailable }
            try result.get()
            return name
        }
    }
}

@MainActor
final class LocalData: ObservableObject {
    @Published private(set) var store = Store()
    @Published var errorMessage: String?
    @Published private(set) var isAvailable = false
    @Published private(set) var cloudBusy = false
    @Published private(set) var cloudConnected = false
    @Published private(set) var cloudAwaitingChoice = false
    @Published private(set) var cloudStatus = "Nie wybrano folderu"
    @Published private(set) var cloudLastSaved: Date?
    @Published private(set) var cloudSnapshots: [String] = []
    private var location: URL?
    private var bookmark: Data?
    private var candidate: Data?
    private var dirty = false
    private let bookmarkKey = "NWWH.backupFolder"
    private let dirtyKey = "NWWH.backupPending"

    init() {
        do {
            let folder = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask,
                appropriateFor: nil, create: true
            )
            let url = folder.appendingPathComponent("store.json")
            location = url
            var existed = true
            do {
                store = try Store.decode(Data(contentsOf: url))
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                existed = false
                store = Store()
            }
            isAvailable = true
            if existed, let saved = UserDefaults.standard.data(forKey: bookmarkKey) {
                bookmark = saved
                cloudConnected = true
                dirty = UserDefaults.standard.bool(forKey: dirtyKey)
                cloudStatus = dirty ? "Kopia oczekuje na zapis" : "Połączono folder — sprawdź kopie"
            }
        } catch {
            errorMessage = "Nie udało się odczytać danych lokalnych. Zapis został wstrzymany. \(error.localizedDescription)"
        }
    }

    @discardableResult
    func update(_ mutation: (inout Store) -> Void) -> Bool {
        var next = store
        mutation(&next)
        return replace(with: next)
    }

    func replace(with next: Store) -> Bool {
        do {
            guard isAvailable, let location else { throw StorageError.unavailable }
            let bytes = try next.encoded()
            _ = try Store.decode(bytes)
            // Persist pending before the local write: even a crash immediately
            // after it leaves a retry marker for the next launch.
            if cloudConnected {
                dirty = true
                UserDefaults.standard.set(true, forKey: dirtyKey)
            }
            try bytes.write(to: location, options: [.atomic, .completeFileProtection])
            store = next
            if cloudConnected { requestBackup() }
            return true
        } catch {
            errorMessage = "Nie udało się zapisać danych. \(error.localizedDescription)"
            return false
        }
    }

    func applyAppearance(_ settings: AppearanceSettings) -> Bool {
        guard settings.valid else { return false }
        return update { $0.appearance = settings }
    }

    func connect(_ folder: URL) {
        guard isAvailable, !cloudBusy, !cloudConnected else { return }
        cloudBusy = true
        cloudStatus = "Sprawdzanie folderu…"
        Task {
            do {
                let (data, names) = try await Task.detached(priority: .utility) {
                    let data = try CloudFiles.bookmark(for: folder)
                    return (data, try CloudFiles.list(data))
                }.value
                candidate = data
                cloudSnapshots = names
                cloudBusy = false
                // Even an apparently empty cloud folder may still be syncing.
                // Never promote a fresh installation to the newest snapshot
                // without an explicit user decision.
                cloudAwaitingChoice = true
                cloudStatus = names.isEmpty ? "Nie znaleziono kopii — potwierdź utworzenie nowej lub odśwież" : "Znaleziono kopie — wybierz, co odtworzyć"
            } catch {
                cloudBusy = false
                cloudStatus = "Nie można otworzyć folderu: \(error.localizedDescription)"
            }
        }
    }

    private func activateCandidate() {
        guard let candidate else { return }
        bookmark = candidate
        UserDefaults.standard.set(candidate, forKey: bookmarkKey)
        self.candidate = nil
        cloudConnected = true
        cloudAwaitingChoice = false
    }

    func keepLocal() {
        guard cloudAwaitingChoice, !cloudBusy else { return }
        activateCandidate()
        requestBackup(force: true)
    }

    func disconnect() {
        guard !cloudBusy else { return }
        bookmark = nil
        candidate = nil
        cloudConnected = false
        cloudAwaitingChoice = false
        cloudSnapshots = []
        cloudLastSaved = nil
        dirty = false
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: dirtyKey)
        cloudStatus = "Nie wybrano folderu"
    }

    func refreshSnapshots() {
        guard let link = candidate ?? bookmark, !cloudBusy else { return }
        cloudBusy = true
        Task {
            do {
                cloudSnapshots = try await Task.detached(priority: .utility) { try CloudFiles.list(link) }.value
                cloudStatus = cloudAwaitingChoice ? (cloudSnapshots.isEmpty ? "Nie znaleziono kopii — potwierdź lub odśwież" : "Wybierz kopię") : "Folder dostępny"
            } catch {
                cloudStatus = "Nie można odczytać kopii: \(error.localizedDescription)"
            }
            cloudBusy = false
            if dirty && cloudConnected { requestBackup() }
        }
    }

    func restoreCloud(_ name: String) {
        guard let link = candidate ?? bookmark, isAvailable, !cloudBusy else { return }
        cloudBusy = true
        cloudStatus = "Odtwarzanie kopii…"
        let current = store
        Task {
            do {
                let restored = try await Task.detached(priority: .utility) {
                    let restored = try CloudFiles.read(name, from: link)
                    // Protect any existing local data before replacing it.
                    if !current.duties.isEmpty || !current.notes.isEmpty || current.appearance != nil {
                        _ = try CloudFiles.write(current.encoded(), to: link)
                    }
                    return restored
                }.value
                // Only commit the folder connection after a successful read.
                guard replace(with: restored) else { throw StorageError.unavailable }
                if candidate != nil { activateCandidate() }
                cloudBusy = false
                requestBackup(force: true)
            } catch {
                cloudBusy = false
                cloudStatus = "Nie odtworzono kopii: \(error.localizedDescription)"
            }
        }
    }

    func requestBackup(force: Bool = false) {
        guard cloudConnected, let link = bookmark, isAvailable else { return }
        if force {
            dirty = true
            UserDefaults.standard.set(true, forKey: dirtyKey)
        }
        guard dirty, !cloudBusy else { return }
        do {
            let bytes = try store.encoded()
            dirty = false
            cloudBusy = true
            cloudStatus = "Zapisywanie kopii…"
            Task {
                do {
                    let name = try await Task.detached(priority: .utility) { try CloudFiles.write(bytes, to: link) }.value
                    cloudSnapshots.insert(name, at: 0)
                    cloudLastSaved = Date()
                    cloudStatus = dirty ? "Oczekuje kolejna zmiana" : "Zapisano plik w folderze"
                    UserDefaults.standard.set(dirty, forKey: dirtyKey)
                    cloudBusy = false
                    if dirty { requestBackup() }
                } catch {
                    dirty = true
                    UserDefaults.standard.set(true, forKey: dirtyKey)
                    cloudStatus = "Kopia oczekuje — \(error.localizedDescription)"
                    cloudBusy = false
                }
            }
        } catch {
            cloudStatus = "Nie udało się przygotować kopii"
        }
    }
}
