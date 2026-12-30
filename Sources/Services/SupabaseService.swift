import Combine
import Foundation
import Network

/// REST sync against a `messages` table. Replace the two constants, then in Supabase run:
///
/// create table public.messages (
///   id uuid primary key,
///   text text not null,
///   latitude double precision,
///   longitude double precision, 
///   sender_id text,
///   sender_name text,
///   created_at timestamptz default now()
/// );
/// alter table public.messages enable row level security;
/// create policy "read messages" on public.messages for select using (true);
/// create policy "insert messages" on public.messages for insert with check (true);
enum SupabaseConfig {
    static let SUPABASE_URL = "https://tmfynhavjhttxcalpjzx.supabase.co/rest/v1/"
    static let SUPABASE_ANON_KEY = "sb_publishable_BxYGIROHETtYGHdfRnphwA_OnJjsNw8"

    static var isConfigured: Bool {
        let url = SUPABASE_URL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = SUPABASE_ANON_KEY.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: url), parsed.scheme == "https", parsed.host != nil else {
            return false
        }
        if url.contains("YOUR_PROJECT") || key.hasPrefix("YOUR_") || key.isEmpty {
            return false
        }
        return true
    }

    static var messagesURL: URL? {
        guard isConfigured else { return nil }
        let root = SUPABASE_URL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return URL(string: root + "/rest/v1/messages")
    }
}

struct SupabaseRow: Codable {
    var id: String
    var text: String
    var latitude: Double?
    var longitude: Double?
    var sender_id: String
    var sender_name: String
    var created_at: String
}

final class SupabaseService: ObservableObject {
    @Published private(set) var isOnline = false
    @Published private(set) var supabaseReachable = false
    @Published var lastError: String?

    private let log: ChatLog
    private let compass: CompassManager
    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "horizonchat.network")
    private var pollTask: Task<Void, Never>?
    private var didStart = false

    init(log: ChatLog, compass: CompassManager) {
        self.log = log
        self.compass = compass
    }

    var isConfigured: Bool {
        SupabaseConfig.isConfigured
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            DispatchQueue.main.async {
                guard let self else { return }
                self.isOnline = online
                if !online {
                    self.supabaseReachable = false
                } else {
                    Task { await self.refresh() }
                }
            }
        }
        monitor.start(queue: monitorQueue)
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 12_000_000_000)
            }
        }
    }

    func send(text: String, latitude: Double?, longitude: Double?) async {
        let message = log.makeMine(text: text, latitude: latitude, longitude: longitude)
        DispatchQueue.main.async { [weak self] in
            self?.log.append(message)
        }

        guard SupabaseConfig.isConfigured else {
            publishError("Add SUPABASE_URL and SUPABASE_ANON_KEY in SupabaseService.swift")
            return
        }
        guard readOnline() else {
            publishError("No internet connection")
            return
        }

        do {
            try await post(message)
            DispatchQueue.main.async { [weak self] in
                self?.lastError = nil
                self?.supabaseReachable = true
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.lastError = error.localizedDescription
                self?.supabaseReachable = false
            }
        }
    }

    func refresh() async {
        guard SupabaseConfig.isConfigured, readOnline(), let url = SupabaseConfig.messagesURL else { return }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "select", value: "id,text,latitude,longitude,sender_id,sender_name,created_at"),
            URLQueryItem(name: "order", value: "created_at.asc")
        ]
        guard let getURL = components?.url else { return }

        var request = URLRequest(url: getURL)
        request.httpMethod = "GET"
        applyHeaders(to: &request, jsonBody: false)

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                DispatchQueue.main.async { [weak self] in
                    self?.supabaseReachable = false
                }
                return
            }
            let rows = try JSONDecoder().decode([SupabaseRow].self, from: data)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.supabaseReachable = true
                for row in rows {
                    self.ingest(row)
                }
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.supabaseReachable = false
            }
        }
    }

    private func post(_ message: ChatMessage) async throws {
        guard let url = SupabaseConfig.messagesURL else {
            throw URLError(.badURL)
        }
        let row = SupabaseRow(
            id: message.id,
            text: message.text,
            latitude: message.latitude,
            longitude: message.longitude,
            sender_id: message.senderID,
            sender_name: message.senderName,
            created_at: Wire.stamp(message.timestamp)
        )
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request, jsonBody: true)
        request.setValue("return=minimal", forHTTPHeaderField: "Prefer")
        request.httpBody = try JSONEncoder().encode(row)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            let body = String(data: data, encoding: .utf8) ?? ""
            let trimmed = body.replacingOccurrences(of: "\n", with: " ")
            throw SupabaseError.http(code: code, body: String(trimmed.prefix(160)))
        }
    }

    private func ingest(_ row: SupabaseRow) {
        guard !log.contains(row.id) else { return }
        let mine = row.sender_id == DeviceIdentity.senderID
        if let latitude = row.latitude, let longitude = row.longitude, !mine {
            compass.track(name: row.sender_name, latitude: latitude, longitude: longitude)
        }
        log.append(
            ChatMessage(
                id: row.id,
                text: row.text,
                latitude: row.latitude,
                longitude: row.longitude,
                timestamp: Wire.date(from: row.created_at),
                senderID: row.sender_id,
                senderName: row.sender_name,
                isMine: mine
            )
        )
    }

    private func applyHeaders(to request: inout URLRequest, jsonBody: Bool) {
        request.setValue(SupabaseConfig.SUPABASE_ANON_KEY, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(SupabaseConfig.SUPABASE_ANON_KEY)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if jsonBody {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
    }

    private func readOnline() -> Bool {
        if Thread.isMainThread {
            return isOnline
        }
        return DispatchQueue.main.sync { isOnline }
    }

    private func publishError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.lastError = message
        }
    }

    deinit {
        pollTask?.cancel()
        monitor.cancel()
    }
}

private enum SupabaseError: LocalizedError {
    case http(code: Int, body: String)

    var errorDescription: String? {
        switch self {
        case let .http(code, body):
            if body.isEmpty {
                return "Supabase returned \(code)"
            }
            return "Supabase returned \(code): \(body)"
        }
    }
}
