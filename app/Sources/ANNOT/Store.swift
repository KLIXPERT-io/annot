import Foundation
import SQLite3

struct Comment: Identifiable {
    struct Reply {
        var author: String
        var text: String
        var createdAt: Date
        var remoteID: String? // Rome comment ID (ncm_… on the note in Triage); older ones: annot.reply.… metafield, "note": only in the note body
    }

    var id: String
    var tempId: String?
    var author: String
    var text: String
    var title = "" // the note's title in Triage; empty: the text's first line
    var details = "" // longer description added after posting
    var labels: [String] = [] // given in the comment box, sent with the note; Rome's own from then on
    var status: String // open | resolved
    var createdAt: Date
    var projectID: String?
    var anchor: [String: Any]
    var screenshot: String? // absolute path to a PNG
    var annotations: [[String: Any]] = [] // arrows, boxes, labels drawn on the screenshot (see Mark)
    var annotatedScreenshot: String? // the screenshot with them baked in
    var replies: [Reply] = []
    var ticket: TicketLink? // sent to Rome
    var localProject: String? // the `LocalProject` it's in, by ID; none once it's in Rome
    var remote = false // made on another Mac, mirrored from Rome: replies and Resolve sync, the rest is its author's
    let pageKey: String? // web comments only

    var isOpen: Bool { status == "open" }
    var isWeb: Bool { anchor["kind"] as? String == "web" }
    var url: String? { anchor["url"] as? String }
    func anchor(_ key: String) -> String { anchor[key].map { "\($0)" } ?? "" }
    /// What to show and hand to an agent: the annotated screenshot if there is one.
    var bestScreenshot: String? { annotatedScreenshot ?? screenshot }
    var files: [String] { [screenshot, annotatedScreenshot].compactMap { $0 } }
    /// Its project as pickers and filters name it (see `ProjectRef`): Rome's, else the local one.
    var projectRef: String? { ticket?.ref ?? localRef }
    var localRef: String? { localProject.map { ProjectRef.make($0, ProjectRef.local) } }

    /// Where it was made: "client.com/pricing" or "Slack — #general".
    var place: String {
        if isWeb, let u = url.flatMap(URL.init(string:)) { return (u.host ?? "") + u.path }
        return [anchor("app_name"), anchor("window_title")].filter { !$0.isEmpty }.joined(separator: " — ")
    }

    init(id: String, tempId: String?, author: String, text: String, status: String, createdAt: Date,
         projectID: String?, anchor: [String: Any], screenshot: String? = nil,
         annotations: [[String: Any]] = [], annotatedScreenshot: String? = nil, replies: [Reply] = [], ticket: TicketLink? = nil) {
        self.id = id
        self.tempId = tempId
        self.author = author
        self.text = text
        self.status = status
        self.createdAt = createdAt
        self.projectID = projectID
        self.anchor = anchor
        self.screenshot = screenshot
        self.annotations = annotations
        self.annotatedScreenshot = annotatedScreenshot
        self.replies = replies
        self.ticket = ticket
        pageKey = anchor["kind"] as? String == "web" ? (anchor["url"] as? String).map(CommentStore.pageKey) : nil
    }

    /// JSON shape shared with the overlay and stored in the database.
    var dict: [String: Any] {
        var d: [String: Any] = [
            "id": id, "author": author, "text": text, "status": status, "created_at": ISO.string(createdAt), "anchor": anchor,
            "replies": replies.map { r -> [String: Any] in
                var d: [String: Any] = ["author": r.author, "text": r.text, "created_at": ISO.string(r.createdAt)]
                d["remote_id"] = r.remoteID
                return d
            },
        ]
        d["tempId"] = tempId
        d["project_id"] = projectID
        d["screenshot_path"] = screenshot
        d["annotations"] = annotations.isEmpty ? nil : annotations
        d["annotated_screenshot_path"] = annotatedScreenshot
        d["ticket"] = ticket?.dict
        d["local_project"] = localProject
        d["title"] = title.isEmpty ? nil : title
        d["details"] = details.isEmpty ? nil : details
        d["labels"] = labels.isEmpty ? nil : labels
        d["remote"] = remote ? true : nil
        return d
    }

    init?(dict d: [String: Any]) {
        guard let id = d["id"] as? String, let text = d["text"] as? String else { return nil }
        let replies = (d["replies"] as? [[String: Any]] ?? []).map {
            Reply(author: $0["author"] as? String ?? "", text: $0["text"] as? String ?? "", createdAt: ISO.date($0["created_at"] as? String) ?? Date(),
                  remoteID: $0["remote_id"] as? String)
        }
        self.init(id: id, tempId: d["tempId"] as? String, author: d["author"] as? String ?? "", text: text,
                  status: d["status"] as? String ?? "open", createdAt: ISO.date(d["created_at"] as? String) ?? Date(),
                  projectID: d["project_id"] as? String, anchor: d["anchor"] as? [String: Any] ?? [:],
                  screenshot: d["screenshot_path"] as? String, annotations: d["annotations"] as? [[String: Any]] ?? [],
                  annotatedScreenshot: d["annotated_screenshot_path"] as? String, replies: replies,
                  ticket: TicketLink(dict: d["ticket"] as? [String: Any]))
        title = d["title"] as? String ?? ""
        details = d["details"] as? String ?? ""
        labels = d["labels"] as? [String] ?? []
        remote = d["remote"] as? Bool ?? false
        localProject = d["local_project"] as? String
    }
}

/// A project on this Mac only, for work that has none in Rome: it collects comments until they're copied to an agent,
/// and goes with them when it's deleted.
struct LocalProject: Identifiable, Hashable {
    static let maxLength = 60

    let id: String
    var name: String
    let createdAt: Date
    var ref: String { ProjectRef.make(id, ProjectRef.local) }

    /// A typed name on one line, at most 60 characters; nil when blank.
    static func clean(_ name: String) -> String? {
        let s = name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(maxLength).trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? nil : s
    }
}

enum ISO {
    private static let f: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func string(_ d: Date) -> String { f.string(from: d) }
    static func date(_ s: String?) -> Date? { s.flatMap { f.date(from: $0) } }
}

/// Local comment storage: SQLite in ~/Library/Application Support/ANNOT, screenshots next to it.
/// Everything is cached in memory; reads and writes are guarded by a lock, so the Chrome bridge can use it
/// from its own queue while the Comments window observes `all` on the main thread.
final class CommentStore: ObservableObject, @unchecked Sendable {
    static let shared = CommentStore()
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ANNOT", isDirectory: true)
    static let databaseURL = directory.appendingPathComponent("comments.sqlite")
    static let screenshotsURL = directory.appendingPathComponent("Screenshots", isDirectory: true)
    static func annotatedURL(_ id: String) -> URL { screenshotsURL.appendingPathComponent("\(id)-annotated.png") }

    /// All comments, newest first (main thread).
    @Published private(set) var all: [Comment] = []
    /// The local projects, newest first (main thread).
    @Published private(set) var projects: [LocalProject] = []
    /// Called with the page key of a changed web comment, so the bridge can refresh that tab.
    var onChange: ((String) -> Void)?

    private let lock = NSLock()
    private var items: [String: Comment] = [:]
    private var local: [LocalProject] = [] // newest first
    private var db: OpaquePointer?

    private init() {
        openDatabase()
        publish(nil)
    }

    // MARK: reads

    func comment(_ id: String) -> Comment? { lock.withLock { items[id] } }

    /// Current state, unlike `all`, which reaches the main thread a moment later.
    var snapshot: [Comment] { lock.withLock { Array(items.values) } }

    /// The same for `projects`.
    var localProjects: [LocalProject] { lock.withLock { local } }

    func comments(forURL url: String) -> [Comment] {
        let key = Self.pageKey(url)
        return lock.withLock { items.values.filter { $0.pageKey == key } }
    }

    // MARK: writes

    /// `project` is the comment box's pick, a `ProjectRef`: a local project keeps the comment, Rome's are for `Tickets`.
    @discardableResult
    func create(text: String, title: String = "", labels: [String] = [], anchor: [String: Any], tempId: String? = nil, project: String? = nil) -> Comment {
        let site = (anchor["url"] as? String).flatMap { URL(string: $0)?.host } ?? anchor["bundle_id"] as? String
        var c = Comment(id: Self.newID("cmt_"), tempId: tempId, author: Settings.authorName, text: text, status: "open", createdAt: Date(),
                        projectID: site, anchor: anchor)
        c.title = title
        c.labels = Array(Labels.clean(labels).prefix(Labels.maxCount))
        lock.withLock {
            c.localProject = ProjectRef.localID(project).flatMap { id in local.contains { $0.id == id } ? id : nil }
            items[c.id] = c
            save(c)
        }
        publish(c.pageKey)
        return c
    }

    /// A comment from another Mac, found in Rome. false if it's here already.
    @discardableResult
    func addRemote(_ c: Comment) -> Bool {
        let added: Bool = lock.withLock {
            guard items[c.id] == nil else { return false }
            items[c.id] = c
            save(c)
            return true
        }
        if added { publish(c.pageKey) }
        return added
    }

    func reply(_ id: String, text: String) {
        update(id) { $0.replies.append(.init(author: Settings.authorName, text: text, createdAt: Date())) }
        Tickets.changed(id)
    }

    func setDetails(_ id: String, _ details: String) {
        update(id) { $0.details = details }
        Tickets.changed(id)
    }

    func setStatus(_ id: String, _ status: String) {
        update(id) { $0.status = status }
        Tickets.changed(id)
    }

    func setTicket(_ link: TicketLink, for id: String) {
        applyRemote(id) { c in
            guard (c.ticket?.dict as NSDictionary?) != (link.dict as NSDictionary) else { return false }
            c.ticket = link
            if link.noteID != nil { c.localProject = nil } // it's in Rome's project from now on
            return true
        }
    }

    /// A change that came from Rome: saved without syncing it back. `change` returns whether anything changed.
    func applyRemote(_ id: String, _ change: (inout Comment) -> Bool) {
        let changed: Comment? = lock.withLock {
            guard var c = items[id], change(&c) else { return nil }
            items[id] = c
            save(c)
            return c
        }
        if let changed { publish(changed.pageKey) }
    }

    func attachScreenshot(_ png: Data, to id: String) {
        let file = Self.screenshotsURL.appendingPathComponent("\(id).png")
        guard (try? png.write(to: file)) != nil else { return }
        update(id) { $0.screenshot = file.path }
    }

    /// Saves the drawn marks and the screenshot with them baked in (`png` nil: all marks removed).
    func setAnnotations(_ marks: [[String: Any]], png: Data?, for id: String) {
        let file = Self.annotatedURL(id)
        try? FileManager.default.removeItem(at: file)
        let saved = png.map { (try? $0.write(to: file)) != nil } ?? false
        update(id) {
            $0.annotations = marks
            $0.annotatedScreenshot = saved ? file.path : nil
        }
    }

    func delete(_ id: String) { delete([id]) }

    func delete(_ ids: Set<String>) {
        let removed: [Comment] = lock.withLock {
            let found = ids.compactMap { items.removeValue(forKey: $0) }
            run("BEGIN")
            for c in found { run("DELETE FROM comments WHERE id = ?", [c.id]) }
            run("COMMIT")
            return found
        }
        guard !removed.isEmpty else { return }
        for path in removed.flatMap(\.files) { try? FileManager.default.removeItem(atPath: path) }
        publish(Set(removed.compactMap(\.pageKey)))
    }

    private func update(_ id: String, _ change: (inout Comment) -> Void) {
        let changed: Comment? = lock.withLock {
            guard var c = items[id] else { return nil }
            change(&c)
            items[id] = c
            save(c)
            return c
        }
        if let changed { publish(changed.pageKey) }
    }

    private func publish(_ pageKey: String?) { publish(Set([pageKey].compactMap { $0 })) }

    private func publish(_ pageKeys: Set<String>) {
        let (comments, projects) = lock.withLock { (items.values.sorted { $0.createdAt > $1.createdAt }, local) }
        DispatchQueue.main.async {
            self.all = comments
            if self.projects != projects { self.projects = projects }
        }
        for key in pageKeys { onChange?(key) }
    }

    // MARK: local projects

    /// The local project with this name, made if there's none yet: the same name twice is the same project.
    @discardableResult
    func project(named name: String) -> LocalProject {
        let p: LocalProject = lock.withLock {
            if let p = local.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return p }
            let p = LocalProject(id: Self.newID("loc_"), name: name, createdAt: Date())
            local.insert(p, at: 0)
            run("INSERT INTO projects (id, name, created_at) VALUES (?, ?, ?)", [p.id, p.name, ISO.string(p.createdAt)])
            return p
        }
        publish(nil)
        return p
    }

    /// false when another project has that name already.
    func renameProject(_ id: String, to name: String) -> Bool {
        let renamed: Bool = lock.withLock {
            guard !local.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }),
                  let i = local.firstIndex(where: { $0.id == id }) else { return false }
            local[i].name = name
            run("UPDATE projects SET name = ? WHERE id = ?", [name, id])
            return true
        }
        if renamed { publish(nil) }
        return renamed
    }

    /// The project with every comment in it, their replies and screenshots. Nothing else has them.
    func deleteProject(_ id: String) {
        lock.withLock { // first, so nothing new goes in
            local.removeAll { $0.id == id }
            run("DELETE FROM projects WHERE id = ?", [id])
        }
        delete(Set(snapshot.filter { $0.localProject == id }.map(\.id)))
        publish(nil)
        Settings.projectGone(ProjectRef.make(id, ProjectRef.local))
    }

    /// Puts comments into a local project, or with nil in none. Those in Rome stay as they are; one that couldn't be
    /// sent there yet isn't sent anymore.
    func move(_ ids: Set<String>, to project: String?) {
        for id in ids {
            update(id) { c in
                guard c.ticket?.noteID == nil else { return }
                c.localProject = project
                c.ticket = nil
            }
        }
    }

    // MARK: leftovers

    /// Screenshots whose comment is gone, e.g. from a download that finished after it was deleted.
    var leftovers: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.screenshotsURL, includingPropertiesForKeys: nil)) ?? []
        return lock.withLock {
            files.filter { f in
                guard f.pathExtension == "png", f.lastPathComponent.hasPrefix("cmt_") else { return false }
                return items[f.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-annotated", with: "")] == nil
            }
        }
    }

    /// After deleting a lot: gives the space back, and what was deleted is gone from the file too. VACUUM writes to the
    /// -wal file, so only the checkpoint after it shrinks both.
    func compact() {
        lock.withLock {
            run("VACUUM")
            run("PRAGMA wal_checkpoint(TRUNCATE)")
        }
    }

    // MARK: SQLite

    private func openDatabase() {
        let legacy = Self.adoptLegacyDirectory()
        try? FileManager.default.createDirectory(at: Self.screenshotsURL, withIntermediateDirectories: true)
        guard sqlite3_open_v2(Self.databaseURL.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK
        else { return }
        run("PRAGMA journal_mode = WAL")
        run("""
            CREATE TABLE IF NOT EXISTS comments (
              id TEXT PRIMARY KEY, page_key TEXT, status TEXT, created_at TEXT, data TEXT NOT NULL)
            """)
        run("CREATE INDEX IF NOT EXISTS comments_page ON comments(page_key)")
        run("CREATE TABLE IF NOT EXISTS projects (id TEXT PRIMARY KEY, name TEXT NOT NULL, created_at TEXT)")
        // Screenshot paths are stored absolute.
        if let legacy { run("UPDATE comments SET data = replace(data, ?, ?)", [legacy.path + "/", Self.directory.path + "/"]) }

        for row in rows("SELECT data FROM comments") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(row[0].utf8)) as? [String: Any], let c = Comment(dict: obj) else { continue }
            items[c.id] = c
        }
        local = rows("SELECT id, name, created_at FROM projects ORDER BY created_at DESC").map {
            LocalProject(id: $0[0], name: $0[1], createdAt: ISO.date($0[2]) ?? Date())
        }
    }

    /// Before ANNOT the app was "Klixpert Comments": its folder moves over on the first launch.
    /// Returns where it was, nil if there was nothing to move.
    private static func adoptLegacyDirectory() -> URL? {
        let fm = FileManager.default
        let legacy = directory.deletingLastPathComponent().appendingPathComponent("Klixpert Comments", isDirectory: true)
        guard !fm.fileExists(atPath: directory.path), fm.fileExists(atPath: legacy.path),
              (try? fm.moveItem(at: legacy, to: directory)) != nil else { return nil }
        return legacy
    }

    private func save(_ c: Comment) {
        guard let data = try? JSONSerialization.data(withJSONObject: c.dict, options: [.sortedKeys, .withoutEscapingSlashes]) else { return }
        run("INSERT OR REPLACE INTO comments (id, page_key, status, created_at, data) VALUES (?, ?, ?, ?, ?)",
            [c.id, c.pageKey, c.status, ISO.string(c.createdAt), String(decoding: data, as: UTF8.self)])
    }

    private func run(_ sql: String, _ args: [String?] = []) {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, arg) in args.enumerated() {
            if let arg { sqlite3_bind_text(stmt, Int32(i + 1), arg, -1, transient) } else { sqlite3_bind_null(stmt, Int32(i + 1)) }
        }
        sqlite3_step(stmt)
        sqlite3_finalize(stmt)
    }

    /// Every row of a query, its columns as text.
    private func rows(_ sql: String) -> [[String]] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [[String]] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append((0..<sqlite3_column_count(stmt)).map { i in sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? "" })
        }
        return out
    }

    private static func newID(_ prefix: String) -> String {
        prefix + String(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(16))
    }

    // MARK: page identity

    /// Same page, same comments: drop plain #anchors (keep #/ and #! routes), tracking params, trailing slash.
    static func pageKey(_ raw: String) -> String {
        guard var c = URLComponents(string: raw) else { return raw }
        if let f = c.fragment, !(f.hasPrefix("/") || f.hasPrefix("!")) { c.fragment = nil }
        if let q = c.queryItems {
            let kept = q.filter { !($0.name.hasPrefix("utm_") || $0.name.hasPrefix("mc_") || ["fbclid", "gclid"].contains($0.name)) }
            c.queryItems = kept.isEmpty ? nil : kept
        }
        while c.path.count > 1, c.path.hasSuffix("/") { c.path.removeLast() }
        return c.string ?? raw
    }
}
