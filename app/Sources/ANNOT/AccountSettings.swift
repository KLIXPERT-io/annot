import AppKit
import SwiftUI

/// Settings › Account: the Rome servers, each connected with a personal token pasted once; name, projects and people
/// come from each account. Then where new comments go, among every server's projects.
struct AccountSettings: View {
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var tickets = Tickets.shared
    @ObservedObject private var store = CommentStore.shared
    @State private var entry: Entry?
    @State private var disconnecting: Tickets.Connection?

    /// The token form, for another server or for a new token on a connected one.
    private enum Entry: Equatable { case add, replace(String) }

    var body: some View {
        Form {
            if tickets.connections.isEmpty {
                TokenEntry(first: true) { entry = nil }
            } else {
                ForEach(tickets.connections) { c in
                    if entry == .replace(c.server) {
                        TokenEntry(replacing: c.server) { entry = nil }
                    } else if let account = c.account {
                        profile(c, account)
                    } else if c.rejected {
                        rejected(c)
                    } else {
                        offline(c)
                    }
                }
                if entry == .add {
                    TokenEntry { entry = nil }
                } else {
                    addServer
                }
                if tickets.isConnected { destination }
            }
        }
        .settingsPage()
        .task { await tickets.refresh() } // e.g. projects added in Rome since launch
        .confirmationDialog("Disconnect from \(disconnecting?.host ?? "Rome")?",
                            isPresented: Binding(get: { disconnecting != nil }, set: { if !$0 { disconnecting = nil } }),
                            presenting: disconnecting) { c in
            Button("Disconnect") { Task { await tickets.disconnect(c.server) } }
            if c.tokenInfo != nil {
                Button("Disconnect and Revoke Token", role: .destructive) { Task { await tickets.disconnect(c.server, revoke: true) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Comments already sent stay in Rome but stop syncing until you connect again. Revoking also stops the token from working anywhere else.")
        }
    }

    private func open(_ e: Entry) {
        tickets.dismissEntryError()
        entry = e
    }

    private func profile(_ c: Tickets.Connection, _ a: Tickets.Account) -> some View {
        Section {
            HStack(spacing: 12) {
                AccountAvatar(account: a, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.name).font(.system(size: 14, weight: .semibold))
                    Text([a.handle.isEmpty ? "" : "@" + a.handle, a.email].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                SyncState(connection: c)
                Button("Disconnect…") { disconnecting = c }
            }
            .padding(.vertical, 2)
            LabeledContent {
                Button("Replace…") { open(.replace(c.server)) }
            } label: {
                Text(tickets.maskedToken(c.server) ?? "").font(.system(size: 12, design: .monospaced))
                if let t = c.tokenInfo { details(t) }
            }
            if let error = c.error { ErrorLine(error) }
        } header: {
            Text(c.host)
        } footer: {
            Text(markdown: (a.service ? "A service account's token: comments are sent as \(a.name)."
                            : "Name and picture come from your Rome profile. [Edit profile](\(c.web("/settings/profile"))) · [Notifications](\(c.web("/settings/notifications")))")
                 + " · [Tokens](\(c.web("/settings/tokens"))) · [Open Rome](\(c.web("/")))")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// “Annot” · created 21 Oct 2026 · never expires. Orange from two weeks before it expires.
    private func details(_ t: Tickets.TokenInfo) -> some View {
        let day = Date.FormatStyle(date: .abbreviated, time: .omitted)
        let soon = t.expires.map { $0.timeIntervalSinceNow < 14 * 86_400 } ?? false
        let expiry = t.expires.map { "expires \($0.formatted(day))" + (soon ? " (\($0.formatted(.relative(presentation: .named))))" : "") }
        return Text([t.name.isEmpty ? nil : "“\(t.name)”", t.created.map { "created \($0.formatted(day))" }, expiry ?? "never expires"]
            .compactMap { $0 }.joined(separator: " · "))
            .foregroundStyle(soon ? Color.orange : Color.secondary)
    }

    /// A saved token, but the server didn't answer (offline at launch, server down).
    private func offline(_ c: Tickets.Connection) -> some View {
        Section(c.host) {
            HStack(spacing: 8) {
                if c.busy {
                    ProgressView().controlSize(.small)
                    Text("Connecting to \(c.host)…")
                } else {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(c.error ?? "Not connected")
                }
                Spacer()
                Button("Try Again") { Task { await tickets.refresh(c.server) } }.disabled(c.busy)
            }
            HStack {
                Button("Use a Different Token…") { open(.replace(c.server)) }
                Spacer()
                Button("Disconnect") { Task { await tickets.disconnect(c.server) } }
            }
        }
    }

    /// The server turned the token down: it needs a new one.
    private func rejected(_ c: Tickets.Connection) -> some View {
        Section(c.host) {
            ErrorLine(c.error ?? "Rome doesn't accept the token anymore")
            HStack {
                Button("Disconnect") { Task { await tickets.disconnect(c.server) } }
                Spacer()
                Button("Paste a New Token…") { open(.replace(c.server)) }
            }
        }
    }

    private var addServer: some View {
        Section {
            LabeledContent {
                Button("Add Server…") { open(.add) }
            } label: {
                Text("Another Rome server")
                Text("For a client or team with a Rome of its own. Comment boxes then offer the projects of every server.")
            }
        }
    }

    private var destination: some View {
        let groups = ProjectGroup.of(tickets.projects)
        return Section {
            Picker("Default project", selection: $settings.ticketsProject) {
                Text("Keep on This Mac").tag(String?.none)
                ForEach(ProjectGroup.of(store.projects.map(Tickets.Project.init) + tickets.projects)) { g in
                    if let host = g.host {
                        Section(host) { ForEach(g.projects) { Text($0.title).tag(String?.some($0.id)) } }
                    } else {
                        Divider()
                        ForEach(g.projects) { Text($0.title).tag(String?.some($0.id)) }
                    }
                }
            }
            if let p = tickets.projects.first(where: { $0.id == settings.ticketsProject }) {
                LabeledContent {
                    Link("Open Triage", destination: Rome.web(p.server, "/p/\(p.key)/triage"))
                } label: {
                    Text("\(p.name) Triage queue" + (groups.count > 1 ? " on \(p.host)" : ""))
                    Text([p.role.map { "You're \($0)" },
                          p.people.isEmpty ? "nobody else to @mention yet" : "\(p.people.count) \(p.people.count == 1 ? "person" : "people") to @mention"]
                        .compactMap { $0 }.joined(separator: " · "))
                }
            } else if tickets.projects.isEmpty, !tickets.connections.contains(where: \.busy) {
                Text("None of your projects takes notes from you yet. A project admin can give you a role.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            let mapped = tickets.projects.filter { !$0.domains.isEmpty }
            if !mapped.isEmpty {
                LabeledContent("By site") {
                    VStack(alignment: .trailing, spacing: 3) {
                        ForEach(mapped) { p in
                            Text("\(p.domains.joined(separator: ", ")) → \(p.key)" + (groups.count > 1 ? " on \(p.host)" : "")).textSelection(.enabled)
                        }
                    }
                }
            }
        } header: {
            Text("New comments")
        } footer: {
            Text("They land in the Triage queue with their screenshots, and replies and Resolve stay in sync both ways. Pages on a project's domains (set in Rome) go to that project. Elsewhere the comment box remembers your pick for each site and app; the default is for places you haven't picked one yet.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Live, connecting or off: the server's WebSocket.
private struct SyncState: View {
    let connection: Tickets.Connection

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(connection.live ? Color.green : Color.secondary.opacity(0.4)).frame(width: 7, height: 7)
            Text(connection.live ? "Live" : connection.projects.isEmpty ? "Off" : "Connecting…")
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .help(connection.live ? "Changes in Rome show up right away" : "Changes in Rome show up once it's connected")
    }
}

/// A first server, another one, or a new token for a connected one: which server, where to get a token and where to
/// paste it. Pasting a whole token connects.
private struct TokenEntry: View {
    private enum Field { case server, token }

    @ObservedObject private var tickets = Tickets.shared
    @State private var server: String
    @State private var token = ""
    @State private var reveal = false
    @FocusState private var focus: Field?
    private let fixed: String? // replacing this server's token: no address to enter
    private let first: Bool // no server yet: says what Rome is for, and can't be cancelled
    private let done: () -> Void // connected, or cancelled

    init(replacing fixed: String? = nil, first: Bool = false, done: @escaping () -> Void) {
        self.fixed = fixed
        self.first = first
        self.done = done
        _server = State(initialValue: fixed ?? (first ? Rome.legacyServer : ""))
    }

    private var trimmed: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var serverValid: Bool { Rome.isValid(server) }
    private var host: String? { serverValid ? Rome.host(Rome.normalize(server)) : nil }

    var body: some View {
        Section {
            if first {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "tray.and.arrow.down").font(.system(size: 22)).foregroundStyle(Color.annotBlue)
                        .frame(width: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Send your comments to Rome").font(.system(size: 13, weight: .semibold))
                        Text("Each one lands in a project's Triage queue with its screenshots. Replies and Resolve stay in sync both ways, and you can @mention your team.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
            if fixed == nil {
                Step(number: 1, title: "Your Rome server", detail: "The address you open Rome at in the browser.") { EmptyView() }
                TextField("Server", text: $server, prompt: Text("https://rome.example.com"))
                    .labelsHidden()
                    .textContentType(.URL)
                    .focused($focus, equals: .server)
                    .onSubmit(connect)
            }
            Step(number: fixed == nil ? 2 : 1, title: "Create a token in Rome",
                 detail: "Settings › API tokens › New token. Name it “ANNOT”, then Create token and Copy.") {
                Button("Open Rome") { NSWorkspace.shared.open(Rome.web(Rome.normalize(server), "/settings/tokens")) }
                    .disabled(!serverValid)
            }
            Step(number: fixed == nil ? 3 : 2, title: "Paste it here", detail: "It starts with rome_pat_. Rome shows it only once.") { EmptyView() }
            HStack(spacing: 6) {
                Group {
                    if reveal {
                        TextField("API token", text: $token, prompt: Text("rome_pat_…"))
                    } else {
                        SecureField("API token", text: $token, prompt: Text("rome_pat_…"))
                    }
                }
                .labelsHidden()
                .font(.system(size: 12, design: .monospaced))
                .focused($focus, equals: .token)
                .onSubmit(connect)
                Button { reveal.toggle() } label: { Image(systemName: reveal ? "eye.slash" : "eye") }
                    .buttonStyle(.borderless)
                    .help(reveal ? "Hide the token" : "Show the token")
            }
            if let error = tickets.entryError { ErrorLine(error) }
            HStack {
                Spacer()
                if !first {
                    Button("Cancel") {
                        tickets.dismissEntryError()
                        done()
                    }
                }
                Button(tickets.entryBusy ? "Connecting…" : "Connect", action: connect)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!serverValid || trimmed.isEmpty || tickets.entryBusy)
            }
        } header: {
            Text(fixed.map { "New token for \(Rome.host($0))" } ?? (first ? "Rome" : "Add a Rome server"))
        } footer: {
            Text("The token is kept in your Keychain and only sent to \(host ?? "your server").")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { focus = server.isEmpty ? .server : .token }
        .onChange(of: token) { old, new in
            // A paste brings the whole token at once; typing waits for Connect.
            if old.isEmpty, new.count >= 20, serverValid, Rome.problem(with: trimmed) == nil { connect() }
        }
    }

    private func connect() {
        let t = trimmed
        guard serverValid, !t.isEmpty, !tickets.entryBusy else { return }
        Task {
            if await tickets.connect(server: fixed ?? server, token: t) {
                token = ""
                done()
            }
        }
    }
}

private struct Step<Accessory: View>: View {
    let number: Int
    let title: String
    let detail: String
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.annotBlue))
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            accessory
        }
    }
}

/// The Rome picture, or the initials bubble comments use while it loads or when there's none.
private struct AccountAvatar: View {
    let account: Tickets.Account
    let size: CGFloat

    var body: some View {
        AsyncImage(url: account.avatar) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Avatar(name: account.service ? "agent:" + account.name : account.name, size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

private struct ErrorLine: View {
    let message: String
    init(_ message: String) { self.message = message }

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.system(size: 11))
            .foregroundStyle(.orange)
    }
}
