import Foundation
import SwiftUI

/// Owns open terminal sessions for the single-window sidebar layout.
@MainActor
final class SidebarSessionStore: ObservableObject {
    struct Session: Identifiable {
        let id: UUID
        let port: SerialPort
        let controller: ConnectionController
    }

    @Published private(set) var sessions: [Session] = []
    @Published var selectedSessionID: UUID?

    var selectedSession: Session? {
        guard let selectedSessionID else { return nil }
        return sessions.first { $0.id == selectedSessionID }
    }

    func isOpen(_ portID: SerialPort.ID) -> Bool {
        sessions.contains { $0.port.id == portID }
    }

    func open(_ port: SerialPort) {
        if let existing = sessions.first(where: { $0.port.id == port.id }) {
            selectedSessionID = existing.id
            return
        }

        let settings = DeviceSettingsStore.shared.settings(for: port.id)
        let controller = ConnectionController(port: port, settings: settings)
        controller.prepare()

        let session = Session(id: UUID(), port: port, controller: controller)
        sessions.append(session)
        selectedSessionID = session.id
        SessionRegistry.shared.register(id: session.id, port: port, controller: controller)
    }

    func select(_ sessionID: UUID) {
        guard sessions.contains(where: { $0.id == sessionID }) else { return }
        selectedSessionID = sessionID
    }

    func close(_ sessionID: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        let session = sessions[index]
        SessionRegistry.shared.unregister(id: session.id)
        session.controller.shutdown()
        sessions.remove(at: index)

        if selectedSessionID == sessionID {
            if sessions.indices.contains(index) {
                selectedSessionID = sessions[index].id
            } else if sessions.indices.contains(index - 1) {
                selectedSessionID = sessions[index - 1].id
            } else {
                selectedSessionID = sessions.first?.id
            }
        }
    }

    func closeAll() {
        for session in sessions {
            session.controller.shutdown()
        }
        sessions.removeAll()
        selectedSessionID = nil
    }

    /// Drop sessions whose ports disappeared, or refresh port metadata.
    func prune(availablePorts: [SerialPort]) {
        let availableIDs = Set(availablePorts.map(\.id))
        let removed = sessions.filter { !availableIDs.contains($0.port.id) }
        for session in removed {
            close(session.id)
        }
    }
}
