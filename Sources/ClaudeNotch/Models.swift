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
    var pid: Int32?
    var job: String?  // set for background sessions; what `claude attach` takes
}

struct Limit: Equatable {
    let usedPercent: Double  // 0...100
    let resetsAt: Date?

    /// The number on screen; warnings follow it, not the raw value.
    var shown: Int { Int(min(max(usedPercent, 0), 100).rounded()) }
    /// 0 is fine, 1 from 75%, 2 from 90%.
    var level: Int { shown >= 90 ? 2 : shown >= 75 ? 1 : 0 }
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
        case limitHigh(Int)  // percent used
        case limitReset
    }

    let id = UUID()
    let sessionID: String
    let sessionName: String
    let kind: Kind
    let date: Date
}
