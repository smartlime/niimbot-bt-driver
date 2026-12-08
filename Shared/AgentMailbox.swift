import Foundation

enum AgentAction: String, Codable {
    case preview, print, setup, status
}

struct AgentRequest: Codable {
    let action: AgentAction
    let copies: Int
    let fileCount: Int
    let printer: String?
    let expiresAt: Date
}

struct AgentReply: Codable {
    let success: Bool
    let message: String
}

enum AgentMailbox {
    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/local.niimbot.bt-driver/Requests", isDirectory: true)
    }

    static func prepare() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }

    static func input(in job: URL, index: Int) -> URL {
        job.appendingPathComponent("input-\(index)")
    }

    static func submit(_ request: AgentRequest, files: [URL]) throws -> URL {
        try prepare()
        let job = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: job, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            for (index, file) in files.enumerated() {
                try fm.copyItem(at: file, to: input(in: job, index: index))
            }
            try JSONEncoder().encode(request).write(to: job.appendingPathComponent("ready.json"), options: .atomic)
            return job
        } catch {
            try? fm.removeItem(at: job)
            throw error
        }
    }

    static func claimNext() -> URL? {
        let fm = FileManager.default
        let paths = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])
        let jobs = (paths ?? []).filter { UUID(uuidString: $0.lastPathComponent) != nil }.sorted {
            let lhs = try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate
            let rhs = try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate
            return (lhs ?? .distantPast) < (rhs ?? .distantPast)
        }
        for job in jobs {
            do {
                try fm.moveItem(at: job.appendingPathComponent("ready.json"), to: job.appendingPathComponent("claimed.json"))
                return job
            } catch { continue }
        }
        return nil
    }

    static func cancelUnclaimed(_ job: URL) -> Bool {
        let fm = FileManager.default
        guard (try? fm.moveItem(at: job.appendingPathComponent("ready.json"),
                                to: job.appendingPathComponent("cancelled.json"))) != nil else { return false }
        try? fm.removeItem(at: job)
        return true
    }

    static func request(in job: URL) throws -> AgentRequest {
        try JSONDecoder().decode(AgentRequest.self, from: Data(contentsOf: job.appendingPathComponent("claimed.json")))
    }

    static func reply(_ reply: AgentReply, in job: URL) throws {
        try JSONEncoder().encode(reply).write(to: job.appendingPathComponent("result.json"), options: .atomic)
    }

    static func readReply(in job: URL) -> AgentReply? {
        guard let data = try? Data(contentsOf: job.appendingPathComponent("result.json")) else { return nil }
        return try? JSONDecoder().decode(AgentReply.self, from: data)
    }
}
