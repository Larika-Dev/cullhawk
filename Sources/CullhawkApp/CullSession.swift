import AppKit
import CryptoKit
import CullhawkCore
import Observation
import SwiftUI

enum PhotoFilter: Hashable {
    case all
    case decision(Decision)
    /// Usable frames Apple's aesthetics model rates highly.
    case standouts
    case issue(Issue)
    /// Frames with one person in, by `Person.id`.
    case person(Int)
}

enum BrowserLayout: String, CaseIterable, Identifiable {
    case moments, grid
    var id: Self { self }
    var title: String { self == .moments ? "Moments" : "Grid" }
    var symbol: String { self == .moments ? "rectangle.stack" : "square.grid.3x3" }
}

/// A run of near-duplicates as shown: only the frames that pass the filter, best first.
struct Moment: Identifiable, Equatable {
    let id: Int
    let photos: [CulledPhoto.ID]
    let frameCount: Int
    let date: Date?
}

struct ExportSummary {
    var sidecars = 0
    var embedded = 0
    var skipped = 0
    var jpegs = 0
    var masks = 0
    var failures: [String] = []
    /// Photos whose own metadata was rewritten.
    var embeddedPhotos: [URL] = []
}

/// Everything about the open shoot. One per window.
@MainActor @Observable
final class CullSession {
    enum Phase: Equatable { case welcome, analyzing, culling }

    private(set) var phase: Phase = .welcome
    private(set) var folder: URL?
    var errorMessage: String?

    // MARK: Analysis progress

    private(set) var progressDone = 0
    private(set) var progressTotal = 0
    private(set) var rememberedCount = 0
    private(set) var analysisStarted = Date()
    /// The most recently finished photos, newest first, for the live mosaic.
    private(set) var recentlyFinished: [URL] = []

    // MARK: Results

    private var analyses: [PhotoAnalysis] = []
    private(set) var result: CullResult?
    private var photoIndex: [URL: Int] = [:]
    /// Everyone who appears in more than one frame, most often seen first.
    private(set) var people: [Person] = []
    /// The photographer's own calls, which win over Cullhawk's.
    private(set) var overrides: [URL: Decision] = [:]

    var settings: CullSettings {
        didSet {
            guard settings != oldValue else { return }
            Preferences.settings = settings
            withAnimation(Theme.smooth) { recull() }
        }
    }

    // MARK: View state

    var filter: PhotoFilter = .all { didSet { withAnimation(Theme.snappy) { rebuild() } } }
    /// Only show frames scoring at least this, 0...100.
    var minimumScore = 0.0 { didSet { if minimumScore != oldValue { withAnimation(Theme.snappy) { rebuild() } } } }
    /// Only show frames whose focus (0...1) is at least this.
    var minimumFocus = 0.0 { didSet { if minimumFocus != oldValue { withAnimation(Theme.snappy) { rebuild() } } } }
    var layout: BrowserLayout = .moments
    var selection: URL?
    var isLoupePresented = false
    var isSidebarPresented = true
    var isInspectorPresented = true
    var isExportPresented = false
    var isSneakPeekPresented = false
    var isImportPresented = false
    var isMaskExportPresented = false
    var isComparePresented = false
    var comparesFaces = false
    var showsCropGuide = false
    var showsFaceBoxes = false
    var zoomsToFaces = false

    private(set) var moments: [Moment] = []
    /// Visible photos in browsing order.
    private(set) var visible: [URL] = []
    private(set) var decisionCounts: [Decision: Int] = [:]
    private(set) var issueCounts: [Issue: Int] = [:]
    private(set) var standoutCount = 0

    private(set) var recentFolders: [URL] = Preferences.recentFolders

    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored private var analysisTask: Task<Void, Never>?

    init() {
        settings = Preferences.settings
    }

    // MARK: - Opening

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Cull"
        panel.message = "Choose a folder of photos to cull"
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func open(_ folder: URL) {
        let urls: [URL]
        do {
            urls = try Culler.findPhotos(in: folder, recursive: true)
        } catch {
            errorMessage = "Cullhawk couldn't read “\(folder.lastPathComponent)”. \(error.localizedDescription)"
            return
        }
        guard !urls.isEmpty else {
            errorMessage = "There are no photos in “\(folder.lastPathComponent)”."
            return
        }

        analysisTask?.cancel()
        // Decisions from the last shoot can't be undone in this one.
        undoManager?.removeAllActions()
        self.folder = folder
        addRecent(folder)
        overrides = DecisionStore.load(folder: folder)
        result = nil
        selection = nil
        filter = .all
        minimumScore = 0
        minimumFocus = 0
        isLoupePresented = false
        isComparePresented = false
        progressTotal = urls.count
        progressDone = 0
        rememberedCount = 0
        recentlyFinished = []
        analysisStarted = Date()
        withAnimation(Theme.smooth) { phase = .analyzing }

        let settings = settings
        analysisTask = Task { [weak self] in
            let cache = AnalysisCache.standard
            let remembered = await Task.detached { cache.load(folder: folder, urls: urls, settings: settings) }.value
            guard let self, !Task.isCancelled else { return }
            self.rememberedCount = remembered.count
            self.progressDone = remembered.count
            self.analysisStarted = Date()

            let pending = urls.filter { remembered[$0] == nil }
            let fresh = await Culler.analyze(pending, settings: settings) { _, _, finished in
                Task { @MainActor [weak self] in self?.didAnalyze(finished) }
            }
            guard !Task.isCancelled else { return }

            let all = urls.compactMap { remembered[$0] } + fresh
            Task.detached(priority: .utility) { try? cache.save(folder: folder, analyses: all, settings: settings) }
            self.analyses = all
            self.recull()
            self.selection = self.visible.first
            withAnimation(Theme.smooth) { self.phase = .culling }
        }
    }

    private func didAnalyze(_ analysis: PhotoAnalysis) {
        guard phase == .analyzing else { return }
        progressDone += 1
        if analysis.error == nil {
            recentlyFinished.insert(analysis.url, at: 0)
            if recentlyFinished.count > 24 { recentlyFinished.removeLast() }
        }
    }

    func cancelAnalysis() {
        analysisTask?.cancel()
        analysisTask = nil
        withAnimation(Theme.smooth) { phase = .welcome }
    }

    func closeShoot() {
        cancelAnalysis()
        undoManager?.removeAllActions()
        result = nil
        analyses = []
        folder = nil
    }

    /// Forgets the cached analysis and measures every photo again.
    func reanalyze() {
        guard let folder else { return }
        AnalysisCache.standard.remove(folder: folder)
        open(folder)
    }

    private func addRecent(_ folder: URL) {
        recentFolders.removeAll { $0.standardizedFileURL == folder.standardizedFileURL }
        recentFolders.insert(folder, at: 0)
        recentFolders = Array(recentFolders.prefix(8))
        Preferences.recentFolders = recentFolders
    }

    func forgetRecent(_ folder: URL) {
        recentFolders.removeAll { $0 == folder }
        Preferences.recentFolders = recentFolders
    }

    // MARK: - Culling

    private func recull() {
        guard !analyses.isEmpty else { return }
        // People are numbered by how often they're seen, which a re-cull can
        // reorder, so the filter follows whoever shares most frames with the one shown.
        var followed: Set<URL> = []
        if case .person(let id) = filter, let old = result, people.indices.contains(id) {
            followed = Set(people[id].photos.map { old.photos[$0].id })
        }
        let culled = Culler.cull(analyses, settings: settings)
        result = culled
        photoIndex = Dictionary(culled.photos.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        people = People.find(in: culled, settings: settings)
        if case .person = filter {
            let best = people
                .map { person in (person.id, person.photos.filter { followed.contains(culled.photos[$0].id) }.count) }
                .max { $0.1 < $1.1 }
            let next: PhotoFilter = if let best, best.1 > 0 { .person(best.0) } else { .all }
            if next != filter { filter = next }
        }
        rebuild()
    }

    /// Recomputes what's shown after the result, filter or a decision changes.
    private func rebuild() {
        guard let result else {
            moments = []
            visible = []
            return
        }
        var decisions: [Decision: Int] = [:]
        var issues: [Issue: Int] = [:]
        for photo in result.photos {
            decisions[decision(for: photo), default: 0] += 1
            for issue in photo.assessment.issues { issues[issue, default: 0] += 1 }
        }
        decisionCounts = decisions
        issueCounts = issues
        standoutCount = result.photos.filter(isStandout).count

        moments = result.groups.compactMap { group in
            let photos = group.ranked.map { result.photos[$0] }.filter(matchesFilter)
            guard !photos.isEmpty else { return nil }
            return Moment(
                id: group.index,
                photos: photos.map(\.id),
                frameCount: group.ranked.count,
                date: result.photos[group.ranked[0]].analysis.captureDate
            )
        }
        visible = moments.flatMap(\.photos)
    }

    private func matchesFilter(_ photo: CulledPhoto) -> Bool {
        guard photo.assessment.score >= minimumScore, photo.assessment.breakdown.focus >= minimumFocus else { return false }
        return switch filter {
        case .all: true
        case .decision(let d): decision(for: photo) == d
        case .standouts: isStandout(photo)
        case .issue(let issue): photo.assessment.issues.contains(issue)
        case .person(let id): photoIndex[photo.id].map { people.indices.contains(id) && people[id].photos.contains($0) } ?? false
        }
    }

    /// Whether the score or focus threshold is hiding anything.
    var hasThresholds: Bool { minimumScore > 0 || minimumFocus > 0 }

    /// The face that shows who `person` is: the photo and its face box.
    func portrait(of person: Person) -> (url: URL, box: CGRect)? {
        guard let result, result.photos.indices.contains(person.portrait.photo) else { return nil }
        let photo = result.photos[person.portrait.photo]
        return (photo.id, photo.analysis.faces[person.portrait.face].boundingBox)
    }

    /// The people in `photo`, by `Person.id`.
    func people(in photo: CulledPhoto) -> [Person] {
        guard let index = photoIndex[photo.id] else { return [] }
        return people.filter { $0.photos.contains(index) }
    }

    func photo(_ url: URL) -> CulledPhoto? {
        guard let result, let index = photoIndex[url] else { return nil }
        return result.photos[index]
    }

    var selectedPhoto: CulledPhoto? { selection.flatMap(photo) }

    func decision(for photo: CulledPhoto) -> Decision {
        overrides[photo.id] ?? photo.decision
    }

    func isOverridden(_ photo: CulledPhoto) -> Bool {
        overrides[photo.id].map { $0 != photo.decision } ?? false
    }

    /// All frames of the moment `url` belongs to, best first, ignoring the filter.
    func momentPhotos(containing url: URL) -> [CulledPhoto] {
        guard let result, let photo = photo(url) else { return [] }
        return result.groups[photo.group].ranked.map { result.photos[$0] }
    }

    var count: Int { result?.photos.count ?? 0 }

    func count(for filter: PhotoFilter) -> Int {
        switch filter {
        case .all: count
        case .decision(let d): decisionCounts[d] ?? 0
        case .standouts: standoutCount
        case .issue(let issue): issueCounts[issue] ?? 0
        case .person(let id): people.indices.contains(id) ? people[id].photos.count : 0
        }
    }

    /// The frames to compare side by side: the selected one and the best of
    /// the rest of its moment, up to four, best first.
    var comparePhotos: [CulledPhoto] {
        guard let url = selection else { return [] }
        let moment = momentPhotos(containing: url)
        var chosen = Array(moment.prefix(4))
        if !chosen.contains(where: { $0.id == url }), let selected = photo(url) {
            chosen[chosen.count - 1] = selected
        }
        return chosen
    }

    /// Sets the decision for the selected photo, undoably, then moves on if
    /// the photographer likes to work that way.
    func decide(_ decision: Decision, advance: Bool = Preferences.autoAdvance) {
        guard let url = selection else { return }
        let next = advance ? neighbour(of: url, offset: 1) : nil
        setDecisions([url: decision])
        if let next { select(next) }
    }

    /// Hands the selected photo back to Cullhawk's own call.
    func resetDecision() {
        guard let url = selection, let photo = photo(url) else { return }
        setDecisions([url: photo.decision])
    }

    private func setDecisions(_ changes: [URL: Decision]) {
        var previous: [URL: Decision] = [:]
        for (url, decision) in changes {
            guard let photo = photo(url) else { continue }
            previous[url] = self.decision(for: photo)
            overrides[url] = decision == photo.decision ? nil : decision
        }
        undoManager?.registerUndo(withTarget: self) { session in
            MainActor.assumeIsolated { session.setDecisions(previous) }
        }
        undoManager?.setActionName(changes.count == 1 ? "Decision" : "Decisions")
        withAnimation(Theme.snappy) { rebuild() }
        if let folder { DecisionStore.save(overrides, folder: folder) }
    }

    // MARK: - Navigation

    func select(_ url: URL?) {
        withAnimation(Theme.snappy) { selection = url }
    }

    private func neighbour(of url: URL, offset: Int) -> URL? {
        guard let index = visible.firstIndex(of: url) else { return nearestVisible(to: url, after: offset > 0) }
        let target = index + offset
        return visible.indices.contains(target) ? visible[target] : nil
    }

    /// When the selected photo has just dropped out of the filter, steps from
    /// where it sat in the unfiltered order rather than back to the top.
    private func nearestVisible(to url: URL, after: Bool) -> URL? {
        guard let result else { return visible.first }
        let all = result.groups.flatMap { $0.ranked.map { result.photos[$0].id } }
        guard let position = all.firstIndex(of: url) else { return visible.first }
        let shown = Set(visible)
        return after
            ? all[(position + 1)...].first(where: shown.contains)
            : all[..<position].last(where: shown.contains)
    }

    func selectNext() {
        guard let url = selection else { return select(visible.first) }
        if let next = neighbour(of: url, offset: 1) { select(next) }
    }

    func selectPrevious() {
        guard let url = selection else { return select(visible.first) }
        if let previous = neighbour(of: url, offset: -1) { select(previous) }
    }

    func selectNextMoment() { jumpMoment(by: 1) }
    func selectPreviousMoment() { jumpMoment(by: -1) }

    private func jumpMoment(by offset: Int) {
        guard let url = selection else { return select(moments.first?.photos.first) }
        guard let current = moments.firstIndex(where: { $0.photos.contains(url) }) else {
            guard let nearest = nearestVisible(to: url, after: offset > 0) else { return }
            return select(moments.first { $0.photos.contains(nearest) }?.photos.first)
        }
        let target = current + offset
        if moments.indices.contains(target) { select(moments[target].photos.first) }
    }

    // MARK: - Hand-off

    func isStandout(_ photo: CulledPhoto) -> Bool {
        decision(for: photo) != .reject && (photo.analysis.aesthetics?.overall ?? -1) >= 0.3
    }

    /// Every photo with the photographer's decisions applied.
    private var decidedPhotos: [CulledPhoto] {
        (result?.photos ?? []).filter { $0.analysis.error == nil }.map { photo in
            var decided = photo
            decided.decision = decision(for: photo)
            return decided
        }
    }

    var hasFramingSuggestions: Bool {
        result?.photos.contains { $0.assessment.framing != nil } ?? false
    }

    var hasHeadshots: Bool {
        result?.photos.contains { $0.assessment.headshot != nil } ?? false
    }

    /// Writes ratings and labels for Lightroom, Bridge, Capture One or Photo
    /// Mechanic, and whatever suggestions `options` includes.
    func exportRatings(options: MetadataWriter.Options) async -> ExportSummary {
        let photos = decidedPhotos
        let folder = folder
        return await Task.detached(priority: .userInitiated) {
            var summary = ExportSummary()
            for photo in photos {
                do {
                    switch try MetadataWriter.write(photo, options: options) {
                    case .sidecar: summary.sidecars += 1
                    case .embedded:
                        summary.embedded += 1
                        summary.embeddedPhotos.append(photo.id)
                    case .skipped: summary.skipped += 1
                    }
                } catch {
                    summary.failures.append(String(describing: error))
                }
            }
            // Only metadata changed, so the cached analyses still hold.
            if let folder, !summary.embeddedPhotos.isEmpty {
                try? AnalysisCache.standard.refresh(folder: folder, urls: summary.embeddedPhotos)
            }
            return summary
        }.value
    }

    /// Why `destination` can't take exports, or nil when it can.
    func exportProblem(_ destination: URL) -> String? {
        guard let folder, Culler.isInside(destination, folder: folder) else { return nil }
        return "Choose a folder outside “\(folder.lastPathComponent)”. Files saved inside the shoot would be counted as photos next time you open it."
    }

    /// Saves JPEGs of the picks into `folder`, reporting progress as it goes.
    func exportSneakPeeks(
        to folder: URL,
        options: JPEGExporter.Options,
        progress: @escaping @MainActor (Int, Int) -> Void
    ) async -> ExportSummary {
        let picks = decidedPhotos.filter { $0.decision == .pick }
        // A detached task doesn't inherit cancellation, so pass Stop on to it.
        let export = Task.detached(priority: .userInitiated) {
            var summary = ExportSummary()
            for (index, photo) in picks.enumerated() {
                if Task.isCancelled { break }
                do {
                    try JPEGExporter.export(photo, to: folder, options: options)
                    summary.jpegs += 1
                } catch {
                    summary.failures.append(String(describing: error))
                }
                await progress(index + 1, picks.count)
            }
            return summary
        }
        return await withTaskCancellationHandler { await export.value } onCancel: { export.cancel() }
    }

    /// Saves a subject mask PNG for each pick into `folder`.
    func exportMasks(
        to folder: URL,
        kind: SubjectMask.Kind,
        progress: @escaping @MainActor (Int, Int) -> Void
    ) async -> ExportSummary {
        let picks = decidedPhotos.filter { $0.decision == .pick }.map(\.id)
        let export = Task.detached(priority: .userInitiated) {
            var summary = ExportSummary()
            for (index, url) in picks.enumerated() {
                if Task.isCancelled { break }
                do {
                    if try SubjectMask.export(url, kind: kind, to: folder) != nil {
                        summary.masks += 1
                    } else {
                        summary.skipped += 1
                    }
                } catch {
                    summary.failures.append(String(describing: error))
                }
                await progress(index + 1, picks.count)
            }
            return summary
        }
        return await withTaskCancellationHandler { await export.value } onCancel: { export.cancel() }
    }

    /// Puts Cullhawk's styles where Lightroom Classic and Camera Raw find presets.
    func installStyles() {
        do {
            let files = try Style.installPresets()
            NSWorkspace.shared.activateFileViewerSelecting(files)
        } catch {
            errorMessage = "Cullhawk couldn’t save its styles. \(error.localizedDescription)"
        }
    }

    /// Copies every pick (and its sidecar, if any) into a folder the photographer chooses.
    func copyPicks() {
        guard let result else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Copy Picks Here"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        if let problem = exportProblem(destination) {
            errorMessage = problem
            return
        }

        let picks = result.photos.filter { decision(for: $0) == .pick }.map(\.id)
        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var failed = 0
            for url in picks {
                let sidecar = url.deletingPathExtension().appendingPathExtension("xmp")
                let targets = JPEGExporter.copyTargets(for: url, in: destination)
                for (file, target) in [(url, targets.photo), (sidecar, targets.sidecar)] where fm.fileExists(atPath: file.path) {
                    do { try fm.copyItem(at: file, to: target) } catch { failed += 1 }
                }
            }
            await MainActor.run {
                if failed > 0 {
                    self.errorMessage = "\(failed) file\(failed == 1 ? "" : "s") couldn't be copied."
                } else {
                    NSWorkspace.shared.activateFileViewerSelecting([destination])
                }
            }
        }
    }

    func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

// MARK: - Persistence

enum Preferences {
    private static var defaults: UserDefaults { .standard }

    static var settings: CullSettings {
        get { defaults.data(forKey: "settings").flatMap { try? CullSettings.load(from: $0) } ?? CullSettings() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "settings") }
    }

    static var recentFolders: [URL] {
        get {
            (defaults.stringArray(forKey: "recentFolders") ?? [])
                .map { URL(fileURLWithPath: $0, isDirectory: true) }
                .filter { FileManager.default.fileExists(atPath: $0.path) }
        }
        set { defaults.set(newValue.map(\.path), forKey: "recentFolders") }
    }

    static var autoAdvance: Bool {
        defaults.object(forKey: "autoAdvance") as? Bool ?? true
    }
}

/// The photographer's decisions, kept per shoot so they survive relaunching.
enum DecisionStore {
    private static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Cullhawk/Decisions", isDirectory: true)
    }

    private static func file(for folder: URL) -> URL {
        let digest = SHA256.hash(data: Data(folder.standardizedFileURL.path.utf8))
        return directory.appendingPathComponent(digest.prefix(16).map { String(format: "%02x", $0) }.joined() + ".json")
    }

    static func load(folder: URL) -> [URL: Decision] {
        guard
            let data = try? Data(contentsOf: file(for: folder)),
            let stored = try? JSONDecoder().decode([String: Decision].self, from: data)
        else { return [:] }
        return Dictionary(stored.map { (URL(fileURLWithPath: $0), $1) }, uniquingKeysWith: { first, _ in first })
    }

    static func save(_ overrides: [URL: Decision], folder: URL) {
        let stored = Dictionary(overrides.map { ($0.path, $1) }, uniquingKeysWith: { first, _ in first })
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(stored).write(to: file(for: folder), options: .atomic)
    }
}
