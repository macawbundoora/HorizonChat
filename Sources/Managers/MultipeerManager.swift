import Combine
import Foundation
import MultipeerConnectivity
import UserNotifications

final class MultipeerManager: NSObject, ObservableObject {
    static let serviceType = "horizon-chat"

    @Published private(set) var connectedPeerCount = 0
    @Published var lastError: String?

    private let log: ChatLog
    private let compass: CompassManager
    private var peerID: MCPeerID?
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var pendingPeers = Set<String>()
    private var locationTask: Task<Void, Never>?
    private var isBackgrounded = false
    private var didStart = false

    init(log: ChatLog, compass: CompassManager) {
        self.log = log
        self.compass = compass
        super.init()
    }

    func start() {
        guard !didStart else { return }
        didStart = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }

        let peerID = MCPeerID(displayName: DeviceIdentity.senderName)
        let session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        let advertiser = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: nil, serviceType: Self.serviceType)
        advertiser.delegate = self
        let browser = MCNearbyServiceBrowser(peer: peerID, serviceType: Self.serviceType)
        browser.delegate = self

        self.peerID = peerID
        self.session = session
        self.advertiser = advertiser
        self.browser = browser

        advertiser.startAdvertisingPeer()
        browser.startBrowsingForPeers()

        locationTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.broadcastLocation()
                try? await Task.sleep(nanoseconds: 8_000_000_000)
            }
        }
    }

    func setBackgrounded(_ backgrounded: Bool) {
        isBackgrounded = backgrounded
    }

    func send(text: String, latitude: Double?, longitude: Double?) {
        let message = log.makeMine(text: text, latitude: latitude, longitude: longitude)
        DispatchQueue.main.async { [weak self] in
            self?.log.append(message)
        }
        guard let session, !session.connectedPeers.isEmpty else {
            DispatchQueue.main.async { [weak self] in
                self?.lastError = "No nearby peers"
            }
            return
        }
        let wire = wireMessage(from: message)
        do {
            try transmit(wire, to: session)
            DispatchQueue.main.async { [weak self] in
                self?.lastError = nil
            }
        } catch {
            DispatchQueue.main.async { [weak self] in
                self?.lastError = error.localizedDescription
            }
        }
    }

    private func broadcastLocation() {
        let send = {
            guard let session = self.session, !session.connectedPeers.isEmpty else { return }
            guard let latitude = self.compass.latitude, let longitude = self.compass.longitude else { return }
            let wire = WireMessage(
                id: UUID().uuidString,
                text: "",
                latitude: latitude,
                longitude: longitude,
                timestamp: Wire.stamp(Date()),
                senderID: DeviceIdentity.senderID,
                senderName: DeviceIdentity.senderName
            )
            try? self.transmit(wire, to: session)
        }
        if Thread.isMainThread {
            send()
        } else {
            DispatchQueue.main.async(execute: send)
        }
    }

    private func wireMessage(from message: ChatMessage) -> WireMessage {
        WireMessage(
            id: message.id,
            text: message.text,
            latitude: message.latitude,
            longitude: message.longitude,
            timestamp: Wire.stamp(message.timestamp),
            senderID: message.senderID,
            senderName: message.senderName
        )
    }

    private func transmit(_ wire: WireMessage, to session: MCSession) throws {
        let data = try JSONEncoder().encode(wire)
        try session.send(data, toPeers: session.connectedPeers, with: .reliable)
    }

    private func ingest(_ wire: WireMessage) {
        if let latitude = wire.latitude, let longitude = wire.longitude, wire.senderID != DeviceIdentity.senderID {
            compass.track(name: wire.senderName, latitude: latitude, longitude: longitude)
        }
        let text = wire.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard !log.contains(wire.id) else { return }
        let message = ChatMessage(
            id: wire.id,
            text: text,
            latitude: wire.latitude,
            longitude: wire.longitude,
            timestamp: Wire.date(from: wire.timestamp),
            senderID: wire.senderID,
            senderName: wire.senderName,
            isMine: wire.senderID == DeviceIdentity.senderID
        )
        log.append(message)
        if isBackgrounded && !message.isMine {
            postBanner(sender: message.senderName, body: message.text, id: message.id)
        }
    }

    private func postBanner(sender: String, body: String, id: String) {
        let content = UNMutableNotificationContent()
        content.title = sender.isEmpty ? "Horizon Chat" : sender
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    deinit {
        locationTask?.cancel()
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session?.disconnect()
    }
}

extension MultipeerManager: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if state != .connecting {
                self.pendingPeers.remove(peerID.displayName)
            }
            self.connectedPeerCount = session.connectedPeers.count
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let wire = try? JSONDecoder().decode(WireMessage.self, from: data) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.ingest(wire)
        }
    }

    func session(
        _ session: MCSession,
        didReceive stream: InputStream,
        withName streamName: String,
        fromPeer peerID: MCPeerID
    ) {}

    func session(
        _ session: MCSession,
        didStartReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        with progress: Progress
    ) {}

    func session(
        _ session: MCSession,
        didFinishReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        at localURL: URL?,
        withError error: Error?
    ) {}

    func session(
        _ session: MCSession,
        didReceiveCertificate certificate: [Any]?,
        fromPeer peerID: MCPeerID,
        certificateHandler: @escaping (Bool) -> Void
    ) {
        certificateHandler(true)
    }
}

extension MultipeerManager: MCNearbyServiceAdvertiserDelegate {
    func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        invitationHandler(true, session)
    }
}

extension MultipeerManager: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let session = self.session else { return }
            let key = peerID.displayName
            if session.connectedPeers.contains(where: { $0.displayName == key }) { return }
            if self.pendingPeers.contains(key) { return }
            self.pendingPeers.insert(key)
            browser.invitePeer(peerID, to: session, withContext: nil, timeout: 20)
        }
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        DispatchQueue.main.async { [weak self] in
            self?.pendingPeers.remove(peerID.displayName)
        }
    }
}
