import Foundation

struct Session: Identifiable, Equatable {
    enum State: Equatable {
        case working
        case needsYou(String)  // reason, e.g. "permission prompt"
        case idle
    }

    let id: String
    let name: String
    let folder: String
    let state: State
    let startedAt: Date
}

struct Limit: Equatable {
    let usedPercent: Double  // 0...100
    let resetsAt: Date?
}

struct Usage: Equatable {
    let fiveHour: Limit?
    let sevenDay: Limit?
    let updatedAt: Date
}

struct Alert: Identifiable, Equatable {
    enum Kind: Equatable {
        case needsYou(String)
        case done
    }

    let id = UUID()
    let sessionID: String
    let sessionName: String
    let kind: Kind
    let date: Date
}
