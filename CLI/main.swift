import Foundation

let usage = """
Usage:
  niimbot-print [--preview | --print] [--copies N] [--printer NAME] FILE [...]
  niimbot-print --setup [--printer NAME]
  niimbot-print --status

The default is --preview. Use --print only to send a physical print job.
Supported files: PDF, PNG, JPEG, TIFF, HEIC, and other ImageIO formats.
"""

struct CLIError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func execute(_ arguments: [String]) throws -> AgentReply {
    var action: AgentAction?
    var files: [URL] = []
    var printer: String?
    var copies = 1
    var useOptions = true
    var remaining = arguments[...]
    while let argument = remaining.popFirst() {
        if useOptions && argument == "--" { useOptions = false; continue }
        if useOptions, argument.hasPrefix("--"),
           let value = AgentAction(rawValue: String(argument.dropFirst(2))) {
            guard action == nil else { throw CLIError("Choose only one action.") }
            action = value
        } else if useOptions && argument == "--printer" {
            guard let name = remaining.popFirst(), !name.isEmpty else { throw CLIError("--printer requires a device name.") }
            printer = name
        } else if useOptions && argument == "--copies" {
            guard let value = remaining.popFirst(), let count = Int(value), (1...10).contains(count) else {
                throw CLIError("--copies requires a number from 1 to 10.")
            }
            copies = count
        } else {
            guard !useOptions || !argument.hasPrefix("-") else { throw CLIError("Unknown option: \(argument)") }
            let file = URL(fileURLWithPath: argument)
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                throw CLIError("File not found or not a regular file: \(argument)")
            }
            files.append(file)
        }
    }

    let mode = action ?? .preview
    switch mode {
    case .setup, .status:
        guard files.isEmpty, copies == 1, mode == .setup || printer == nil else {
            throw CLIError("--setup and --status do not accept files or copies. Use --printer with --setup or a file.")
        }
    case .preview, .print:
        guard (1...30).contains(files.count) else { throw CLIError("Provide 1 to 30 files.") }
    }

    let helper = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    let app = helper.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    guard app.pathExtension == "app" else { throw CLIError("Run the helper inside the Niimbot BT Driver app bundle.") }
    let timeout: TimeInterval = mode == .print ? 300 : 90
    let request = AgentRequest(action: mode, copies: copies, fileCount: files.count, printer: printer,
                               expiresAt: Date().addingTimeInterval(timeout))
    let job = try AgentMailbox.submit(request, files: files)
    let launch = Process()
    launch.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    launch.arguments = ["-a", app.path]
    do {
        try launch.run()
        launch.waitUntilExit()
        guard launch.terminationStatus == 0 else { throw CLIError("Could not open Niimbot BT Driver.") }
    } catch {
        _ = AgentMailbox.cancelUnclaimed(job)
        throw error
    }

    let deadline = ProcessInfo.processInfo.systemUptime + timeout
    repeat {
        if let result = AgentMailbox.readReply(in: job) {
            try? FileManager.default.removeItem(at: job)
            return result
        }
        Thread.sleep(forTimeInterval: 0.2)
    } while ProcessInfo.processInfo.systemUptime < deadline

    if AgentMailbox.cancelUnclaimed(job) { throw CLIError("The app did not accept the request. The request was cancelled.") }
    if let result = AgentMailbox.readReply(in: job) {
        try? FileManager.default.removeItem(at: job)
        return result
    }
    throw CLIError(mode == .print
        ? "The app accepted the job, but the result is unknown. Check the printer before retrying."
        : "The app accepted the request. Check the app for its current state.")
}

if CommandLine.arguments.count == 1 || CommandLine.arguments.dropFirst().first == "--help" {
    print(usage)
} else {
    do {
        let reply = try execute(Array(CommandLine.arguments.dropFirst()))
        let stream = reply.success ? FileHandle.standardOutput : FileHandle.standardError
        stream.write(Data((reply.message + "\n").utf8))
        exit(reply.success ? 0 : 1)
    } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
    }
}
