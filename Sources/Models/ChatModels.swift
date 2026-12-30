import Combine
import Foundation
import UIKit

enum PinStore {
    static let key = "horizonchat.pin"
    static let defaultPIN = "1234"
}

enum DeviceIdentity {
    private static let idKey = "horizonchat.senderID"

    static var senderID: String {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: idKey), !existing.isEmpty {
            return existing
        }
        let created = UUID().uuidString
        defaults.set(created, forKey: idKey)
        return created
    }

    static var senderName: String {
        let name = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            return "Horizon"
        }
        return String(name.prefix(63))
    }
}

struct ChatMessage: Identifiable, Equatable {
    let id: String
    let text: String
    let latitude: Double?
    let longitude: Double?
    let timestamp: Date
    let senderID: String
    let senderName: String
    let isMine: Bool
}

struct WireMessage: Codable {
    var id: String
    var text: String
    var latitude: Double?
    var longitude: Double?
    var timestamp: String
    var senderID: String
    var senderName: String
}

enum Wire {
    static func stamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func date(from string: String) -> Date {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) {
            return date
        }
        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        return basic.date(from: string) ?? Date()
    }
}

enum LinkMode: String, CaseIterable {
    case auto
    case internet
    case bluetooth
}

final class ChatLog: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    private var ids = Set<String>()

    func contains(_ id: String) -> Bool {
        ids.contains(id)
    }

    func append(_ message: ChatMessage) {
        guard ids.insert(message.id).inserted else { return }
        messages.append(message)
        messages.sort { $0.timestamp < $1.timestamp }
    }

    func makeMine(text: String, latitude: Double?, longitude: Double?) -> ChatMessage {
        ChatMessage(
            id: UUID().uuidString,
            text: text,
            latitude: latitude,
            longitude: longitude,
            timestamp: Date(),
            senderID: DeviceIdentity.senderID,
            senderName: DeviceIdentity.senderName,
            isMine: true
        )
    }
}
