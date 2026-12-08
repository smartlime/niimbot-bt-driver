import AppKit

enum SkillInstallation {
    static func install(bundle: Bundle, home: URL) throws -> URL {
        let fm = FileManager.default
        let skills = home.appendingPathComponent("skills", isDirectory: true)
        let destination = skills.appendingPathComponent("niimbot-print", isDirectory: true)
        let helper = bundle.bundleURL.appendingPathComponent("Contents/Helpers/niimbot-print")
        guard let resources = bundle.resourceURL?.appendingPathComponent("AgentSkill", isDirectory: true),
              fm.isExecutableFile(atPath: helper.path) else {
            throw PrintFailure("The bundled skill or print helper is missing.")
        }
        let manifest = resources.appendingPathComponent("SKILL.md")
        let policy = resources.appendingPathComponent("agents/openai.yaml")
        let expected = try Data(contentsOf: manifest)
        let expectedPolicy = try Data(contentsOf: policy)
        let launcher = "scripts/niimbot-print"
        if fm.fileExists(atPath: destination.path) {
            let existing = (try? Data(contentsOf: destination.appendingPathComponent("SKILL.md"))) == expected
            let existingPolicy = (try? Data(contentsOf: destination.appendingPathComponent("agents/openai.yaml"))) == expectedPolicy
            let existingHelper = try? fm.destinationOfSymbolicLink(atPath: destination.appendingPathComponent(launcher).path)
            guard existing, existingPolicy, existingHelper == helper.path else {
                throw PrintFailure("A different niimbot-print skill is already installed at \(destination.path).")
            }
            return destination
        }

        try fm.createDirectory(at: skills, withIntermediateDirectories: true)
        let staging = skills.appendingPathComponent(".niimbot-print-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        try fm.createDirectory(at: staging.appendingPathComponent("agents"), withIntermediateDirectories: false)
        try fm.createDirectory(at: staging.appendingPathComponent("scripts"), withIntermediateDirectories: false)
        try fm.copyItem(at: manifest, to: staging.appendingPathComponent("SKILL.md"))
        try fm.copyItem(at: policy, to: staging.appendingPathComponent("agents/openai.yaml"))
        try fm.createSymbolicLink(at: staging.appendingPathComponent(launcher), withDestinationURL: helper)
        try fm.moveItem(at: staging, to: destination)
        return destination
    }

    @MainActor static func showInstaller() {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
        let alert = NSAlert()
        do {
            _ = try install(bundle: .main, home: home)
            alert.messageText = "Skill installed"
            alert.informativeText = "Use $niimbot-print in Codex to print from any project."
        } catch {
            alert.alertStyle = .warning
            alert.messageText = "Could not install skill"
            alert.informativeText = error.localizedDescription
        }
        alert.runModal()
    }
}
