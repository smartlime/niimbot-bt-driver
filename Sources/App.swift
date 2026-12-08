import AppKit
import CoreBluetooth
import SwiftUI

@main
struct NiimbotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        Window("Niimbot BT Driver", id: "main") {
            PrinterWindow(service: delegate.service)
                .frame(minWidth: 700, minHeight: 470)
        }
        .defaultSize(width: 800, height: 540)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Niimbot BT Driver") { AboutPanel.show() }
                Button("Install Skill") { SkillInstallation.showInstaller() }
            }
            CommandGroup(replacing: .systemServices) {}
            CommandGroup(replacing: .newItem) {
                Button("Open…") { delegate.service.choosePDF() }
                    .keyboardShortcut("o")
            }
            CommandGroup(replacing: .undoRedo) {}
            CommandGroup(replacing: .pasteboard) {
                Button("Paste") { delegate.service.pasteLabel() }
                    .keyboardShortcut("v")
            }
            CommandGroup(replacing: .textEditing) {}
            CommandGroup(replacing: .textFormatting) {}
            CommandGroup(replacing: .printItem) {}
            CommandGroup(replacing: .toolbar) {}
            CommandGroup(replacing: .sidebar) {}
            CommandGroup(replacing: .help) {}
        }
        Window("Printer Info", id: "printer-info") {
            PrinterInfoWindow(service: delegate.service)
        }
        .defaultSize(width: 510, height: 540)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let service = PrintService()
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        service.start()
        Task { @MainActor in trimMenus() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { @MainActor in trimMenus() }
    }

    private func trimMenus() {
        guard let menu = NSApp.mainMenu else { return }
        for item in menu.items {
            if ["Format", "Help"].contains(item.title),
               item.submenu?.items.allSatisfy({ $0.isHidden || $0.isSeparatorItem }) == true {
                menu.removeItem(item)
            } else if item.title == "Edit", item.submenu?.identifier?.rawValue != "NiimbotPasteMenu" {
                let edit = NSMenu(title: "Edit")
                edit.identifier = NSUserInterfaceItemIdentifier("NiimbotPasteMenu")
                let paste = NSMenuItem(title: "Paste", action: #selector(pasteFromMenu(_:)), keyEquivalent: "v")
                paste.target = self
                edit.addItem(paste)
                item.submenu = edit
                item.title = "Edit"
            }
        }
    }

    @objc private func pasteFromMenu(_ sender: Any?) { service.pasteLabel() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { service.stop() }
}

struct PrinterWindow: View {
    @ObservedObject var service: PrintService
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: AboutPanel.show) {
                    Text("Niimbot BT Driver").font(.title2.weight(.semibold))
                }
                .buttonStyle(.plain)
                .help("About Niimbot BT Driver")
                .accessibilityIdentifier("about-app")
                SwiftUI.Label(service.running ? "Print service online" : "Print service offline",
                      systemImage: service.running ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(service.running ? Color.teal : Color.secondary)
                Picker("Mode", selection: $service.simulate) {
                    Text("Emulation").tag(true)
                    Text("Bluetooth").tag(false)
                }
                .pickerStyle(.segmented)
                .disabled(service.busy)
                if !service.simulate || service.canSend {
                    HStack {
                        Picker("Printer", selection: $service.selectedPrinterID) {
                            Text("Automatic").tag(nil as UUID?)
                            ForEach(service.printerChoices) { device in
                                Text(device.name).tag(Optional(device.id))
                            }
                        }
                        .disabled(service.busy)
                        Button { service.findPrinters() } label: { Image(systemName: "arrow.clockwise") }
                            .disabled(service.busy)
                            .help("Find Bluetooth printers")
                            .accessibilityLabel("Find Bluetooth printers")
                    }
                }
                Text("50 × 30 mm label").foregroundStyle(.secondary)
                Divider()
                Button("Add System Printer") { service.installQueue() }
                    .disabled(!service.running || service.installing || service.busy)
                Button("Printer Info") {
                    openWindow(id: "printer-info")
                    service.requestPrinterInfo()
                }
                .accessibilityIdentifier("printer-info")
                Button("Open…") { service.choosePDF() }.disabled(service.busy)
                Button("Test") { service.printTestLabel() }
                    .disabled(service.busy)
                    .accessibilityIdentifier("test-label")
                Spacer()
                if !service.message.isEmpty {
                    Text(service.message).font(.callout).textSelection(.enabled)
                }
                SwiftUI.Label(service.printerStatus, systemImage: "printer")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Printer: \(service.printerStatus)")
                    .help("Status from the last printer response")
            }
            .padding(24)
            .frame(width: 290)
            Divider()
            LabelPreviewPane(service: service)
        }
        .onChange(of: service.simulate) { _, simulation in
            if !simulation && service.printerChoices.isEmpty { service.findPrinters() }
        }
    }

}

private struct LabelPreviewPane: View {
    @ObservedObject var service: PrintService
    var body: some View {
        Group {
            if service.pages.indices.contains(service.page) {
                let content = service.pages[service.page].image
                let showPages = service.pages.count > 1
                let gap: CGFloat = 12
                let pagerHeight: CGFloat = 24
                let pagerSpace = showPages ? gap + pagerHeight : 0

                VStack(spacing: 0) {
                    GeometryReader { area in
                        let imageHeight = min(
                            area.size.width * CGFloat(content.height) / CGFloat(content.width),
                            max(0, area.size.height - 2 * pagerSpace)
                        )
                        VStack(spacing: 0) {
                            Image(content, scale: 1, label: Text("Label preview"))
                                .resizable().interpolation(.none).scaledToFit()
                                .frame(height: imageHeight)
                                .background(.white)
                                .clipShape(.rect(cornerRadius: 10))
                                .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
                                .accessibilityLabel("Label preview")

                            if showPages {
                                HStack(spacing: 16) {
                                    Button { service.page -= 1 } label: { Image(systemName: "chevron.left") }
                                        .accessibilityLabel("Previous page").disabled(service.page == 0)
                                    Text("\(service.page + 1) of \(service.pages.count)").monospacedDigit()
                                    Button { service.page += 1 } label: { Image(systemName: "chevron.right") }
                                        .accessibilityLabel("Next page").disabled(service.page + 1 == service.pages.count)
                                }
                                .frame(height: pagerHeight)
                                .padding(.top, gap)
                            }
                        }
                        .padding(.top, pagerSpace)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if service.simulate && service.canSend {
                        Button("Send to Printer") { service.sendEmulatedJob() }
                            .accessibilityIdentifier("send-label")
                            .buttonStyle(PreviewActionStyle())
                            .disabled(service.busy)
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                            .padding(.top, gap)
                            .padding(.bottom, 4)
                    }
                }
            } else {
                ContentUnavailableView("No preview yet", systemImage: "tag")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

private struct PreviewActionStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let gray = colorScheme == .dark ? 0.32 : 0.91
        let fill = Color(white: gray - (configuration.isPressed ? 0.08 : 0))
        configuration.label
            .foregroundStyle(isEnabled ? Color(nsColor: .labelColor) : Color(nsColor: .disabledControlTextColor))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(fill.opacity(isEnabled ? 1 : 0.55), in: .rect(cornerRadius: 6))
    }
}

@MainActor
final class PrintService: ObservableObject {
    @Published var simulate = true
    @Published var selectedPrinterID: UUID? {
        didSet {
            guard selectedPrinterID != oldValue else { return }
            snapshot = infoPrinterID.flatMap { infoCache[$0] }
            infoError = nil
            let choice = printerChoices.first { $0.id == selectedPrinterID }
            UserDefaults.standard.set(choice?.id.uuidString, forKey: "selectedPrinterID")
            UserDefaults.standard.set(choice?.name, forKey: "selectedPrinterName")
            requestPrinterStatus()
        }
    }
    @Published private(set) var printerChoices: [PrinterChoice] = []
    @Published private(set) var printerStatus = "No printer selected"
    @Published private(set) var snapshot: PrinterSnapshot?
    @Published private(set) var infoError: String?
    @Published private(set) var infoLoading = false
    @Published private(set) var canSend = false
    @Published private(set) var running = false
    @Published private(set) var busy = false
    @Published private(set) var installing = false
    @Published private(set) var message = "Starting the print service."
    @Published private(set) var pages: [RenderedPage] = []
    @Published var page = 0

    private let uri = "ipp://localhost:18632/ipp/print"
    private let queue = "Niimbot_B1_Pro_BT"
    private var server: Process?
    private var folder: URL?
    private var timer: Timer?
    private var job: Task<Void, Never>?
    private var printer: BluetoothPrinter?
    private var emulatedCopies = 1
    private var infoCache: [UUID: PrinterSnapshot] = [:]
    private var automaticInfoID: UUID?
    private var infoRequested = false
    private var statusRequested = false
    private var jobs: URL { folder!.appending(path: "jobs") }

    init() {
        let defaults = UserDefaults.standard
        if let id = defaults.string(forKey: "selectedPrinterID").flatMap(UUID.init(uuidString:)),
           let name = defaults.string(forKey: "selectedPrinterName") {
            selectedPrinterID = id
            printerChoices = [PrinterChoice(id: id, name: name)]
            printerStatus = "Checking printer status…"
        }
    }

    func start() {
        guard server == nil else { return }
        guard let handler = Bundle.main.url(forResource: "submit", withExtension: "sh"),
              let attributes = Bundle.main.url(forResource: "printer", withExtension: "conf") else {
            message = "Print service files are missing."
            return
        }
        do {
            let directory = FileManager.default.temporaryDirectory.appending(path: "Niimbot-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            folder = directory
            try FileManager.default.createDirectory(at: jobs, withIntermediateDirectories: false)
            let log = directory.appending(path: "service.log")
            try Data().write(to: log)
            let output = try FileHandle(forWritingTo: log)
            let child = Process()
            child.executableURL = URL(filePath: "/usr/bin/ippeveprinter")
            child.arguments = ["--no-web-forms", "-r", "off", "-n", "localhost", "-p", "18632",
                               "-d", directory.path, "-a", attributes.path,
                               "-c", handler.path, "Niimbot B1 Pro Bluetooth"]
            child.environment = ProcessInfo.processInfo.environment.merging(
                ["NIIMBOT_JOBS": jobs.path, "NIIMBOT_APP_PID": String(ProcessInfo.processInfo.processIdentifier)]
            ) { _, new in new }
            child.standardError = output
            child.standardOutput = output
            try child.run()
            server = child
            child.terminationHandler = { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.server === child else { return }
                    self.running = false
                    let details = (try? String(contentsOf: log, encoding: .utf8))?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    self.message = details.isEmpty ? "The print service stopped." : details
                }
            }
            running = child.isRunning
            message = ""
            timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.checkAgentJobs()
                    self?.checkJobs()
                }
            }
            switch CBManager.authorization {
            case .allowedAlways, .notDetermined:
                if selectedPrinterID == nil { findPrinters() }
                else { requestPrinterStatus() }
            case .denied, .restricted:
                printerStatus = "Bluetooth unavailable"
            @unknown default:
                printerStatus = "Bluetooth unavailable"
            }
        } catch { message = error.localizedDescription }
    }

    func stop() {
        timer?.invalidate()
        job?.cancel()
        printer?.disconnect()
        if let server, server.isRunning { server.terminate() }
        server = nil
        if let folder { try? FileManager.default.removeItem(at: folder) }
        folder = nil
    }

    func installQueue() {
        guard !installing, !busy else { return }
        installing = true
        Task {
            defer { installing = false }
            do {
                try await registerSystemQueue()
                message = "Printer added"
            } catch { message = error.localizedDescription }
        }
    }

    private func registerSystemQueue() async throws {
        let response = try await systemCommand("/usr/sbin/lpadmin", [
            "-p", queue, "-E", "-D", "Niimbot B1 Pro Bluetooth", "-v", uri, "-m", "everywhere",
            "-o", "printer-is-shared=false", "-o", "printer-error-policy=abort-job"
        ])
        guard response.status == 0 else {
            throw PrintFailure(response.text.isEmpty ? "Could not add the system printer." : response.text)
        }
    }

    private func systemQueueInstalled() async throws -> Bool {
        let response = try await systemCommand("/usr/bin/lpstat", ["-v", queue])
        return response.status == 0 && response.text.hasSuffix(uri)
    }

    private func systemCommand(_ executable: String, _ arguments: [String]) async throws -> (status: Int32, text: String) {
        try await withCheckedThrowingContinuation { continuation in
            let child = Process()
            let output = Pipe()
            child.executableURL = URL(fileURLWithPath: executable)
            child.arguments = arguments
            child.standardError = output
            child.standardOutput = output
            child.terminationHandler = { process in
                let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                continuation.resume(returning: (process.terminationStatus, text))
            }
            do { try child.run() } catch { continuation.resume(throwing: error) }
        }
    }

    func pasteLabel() {
        guard !busy else {
            message = "Wait for the current printer operation before pasting."
            return
        }
        let clipboard = NSPasteboard.general
        do {
            let urls = clipboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
            let rendered: [RenderedPage]
            if let urls, !urls.isEmpty {
                rendered = try Raster.render(urls)
            } else if let pdf = clipboard.data(forType: .pdf) {
                rendered = try Raster.render(pdf, isPDF: true)
            } else if let image = clipboard.data(forType: .png) ?? clipboard.data(forType: .tiff) {
                rendered = try Raster.render(image, isPDF: false)
            } else {
                throw PrintFailure("Copy a PDF, an image, or their files to the clipboard first.")
            }
            stagePreview(rendered, copies: 1)
        } catch { message = error.localizedDescription }
    }

    private func stagePreview(_ rendered: [RenderedPage], copies: Int) {
        simulate = true
        display(rendered)
        emulatedCopies = copies
        canSend = true
        message = ""
    }

    func choosePDF() {
        guard !busy else { return }
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.pdf, .image]
        if picker.runModal() == .OK, let url = picker.url { preview(url) }
    }

    private func preview(_ url: URL) {
        do {
            stagePreview(try Raster.render(url), copies: 1)
        } catch { message = error.localizedDescription }
    }

    func printTestLabel() {
        guard !busy else { return }
        guard let url = Bundle.main.url(forResource: "Thermal-print-test-50x30", withExtension: "pdf") else {
            message = "The test label is missing."
            return
        }
        runJob(copies: 1) { try Raster.render(url) }
    }

    func sendEmulatedJob() {
        guard canSend, !busy else { return }
        busy = true
        let labels = pages.map(\.label)
        let copies = emulatedCopies
        let id = selectedPrinterID
        job = Task {
            defer { finishOperation() }
            do {
                try await send(labels, id: id, copies: copies)
                canSend = false
            } catch { showPrintError(error) }
        }
    }

    func requestPrinterInfo() {
        guard snapshot == nil, !infoLoading else { return }
        if let id = infoPrinterID, let saved = infoCache[id] {
            snapshot = saved
            return
        }
        infoRequested = true
        readRequestedInfo()
    }

    private var infoPrinterID: UUID? {
        selectedPrinterID ?? (printerChoices.count == 1 ? printerChoices[0].id : automaticInfoID)
    }

    private var statusPrinterID: UUID? {
        selectedPrinterID ?? (printerChoices.count == 1 ? printerChoices[0].id : nil)
    }

    private func requestPrinterStatus() {
        guard statusPrinterID != nil else {
            printerStatus = printerChoices.count > 1 ? "Select a printer" : "No printer selected"
            return
        }
        statusRequested = true
        readRequestedStatus()
    }

    private func readRequestedStatus() {
        guard statusRequested, !busy else { return }
        statusRequested = false
        guard let id = statusPrinterID else { return }
        busy = true
        printerStatus = "Checking printer status…"
        job = Task {
            defer { finishOperation() }
            do {
                let device = BluetoothPrinter()
                printer = device
                printerStatus = try await device.readReadiness(id: id) ?? "Status unavailable"
            } catch {
                printerStatus = "Printer unavailable"
            }
        }
    }

    private func readRequestedInfo() {
        guard infoRequested, !busy else { return }
        infoRequested = false
        guard snapshot == nil else { return }
        busy = true
        infoLoading = true
        infoError = nil
        let id = selectedPrinterID
        let name = printerChoices.first { $0.id == id }?.name ?? ""
        printerStatus = "Connecting to printer"
        job = Task {
            defer { infoLoading = false; finishOperation() }
            do {
                let device = BluetoothPrinter()
                printer = device
                let result = try await device.readInfo(name: name, id: id)
                infoCache[result.id] = result
                if id == nil { automaticInfoID = result.id }
                snapshot = result
                printerStatus = result.readiness ?? "Status unavailable"
            } catch {
                snapshot = nil
                infoError = error.localizedDescription
                printerStatus = "Printer unavailable"
            }
        }
    }

    func findPrinters() {
        guard !busy else { return }
        busy = true
        printerStatus = "Finding Bluetooth printers"
        job = Task {
            defer { finishOperation() }
            do {
                let scanner = BluetoothPrinter()
                printerChoices = try await scanner.discoverPrinters()
                if !printerChoices.contains(where: { $0.id == selectedPrinterID }) {
                    selectedPrinterID = printerChoices.count == 1 ? printerChoices[0].id : nil
                }
                if printerChoices.isEmpty { printerStatus = "No compatible printers found" }
                else { requestPrinterStatus() }
            } catch {
                printerStatus = "Printer search interrupted"
                message = error.localizedDescription
            }
        }
    }

    private func display(_ rendered: [RenderedPage]) {
        pages = rendered
        page = 0
    }

    private func send(_ labels: [Label], id: UUID?, copies: Int) async throws {
        message = ""
        printerStatus = "Printing"
        let device = BluetoothPrinter()
        printer = device
        let state = try await device.printLabels(labels, id: id, copies: copies)
        printerStatus = state ?? "Status unavailable"
        message = "Print completed successfully."
    }

    private func finishOperation() {
        busy = false
        printer = nil
        readRequestedInfo()
        readRequestedStatus()
    }

    private func showPrintError(_ error: Error) {
        message = error.localizedDescription
        if printer != nil {
            if statusPrinterID != nil { requestPrinterStatus() }
            else { printerStatus = "Status unavailable" }
        }
    }

    private func runJob(copies: Int, request: URL? = nil, render: @escaping () throws -> [RenderedPage]) {
        busy = true
        let simulation = simulate
        let id = selectedPrinterID
        job = Task {
            defer { finishOperation() }
            let result: String
            do {
                guard (1...10).contains(copies) else { throw PrintFailure("The job must request 1 to 10 copies.") }
                let rendered = try render()
                display(rendered)
                canSend = simulation
                if simulation {
                    emulatedCopies = copies
                    message = ""
                } else {
                    try await send(rendered.map(\.label), id: id, copies: copies)
                }
                result = "OK"
            } catch {
                showPrintError(error)
                result = "ERROR " + message
            }
            if let request {
                try? result.write(to: request.appending(path: "result"), atomically: true, encoding: .utf8)
            }
        }
    }

    private func checkAgentJobs() {
        guard !busy, !installing, let directory = AgentMailbox.claimNext() else { return }
        busy = true
        job = Task {
            defer { finishOperation() }
            let reply: AgentReply
            do {
                let request = try AgentMailbox.request(in: directory)
                guard request.expiresAt > Date() else { throw PrintFailure("The request expired before the app accepted it.") }
                reply = AgentReply(success: true, message: try await runAgentRequest(request, directory: directory))
            } catch {
                showPrintError(error)
                reply = AgentReply(success: false, message: error.localizedDescription)
            }
            do { try AgentMailbox.reply(reply, in: directory) }
            catch { showPrintError(error) }
        }
    }

    private func runAgentRequest(_ request: AgentRequest, directory: URL) async throws -> String {
        switch request.action {
        case .status:
            let installed = try await systemQueueInstalled()
            let selected = printerChoices.first { $0.id == selectedPrinterID }?.name ?? "Automatic"
            return "System queue: \(installed ? "installed" : "not installed")\nPrinter: \(selected)\nStatus: \(printerStatus)"
        case .setup:
            guard running else { throw PrintFailure("The local print service is offline.") }
            let id = try await choosePrinter(named: request.printer)
            let device = BluetoothPrinter()
            printer = device
            printerStatus = try await device.readReadiness(id: id) ?? "Status unavailable"
            statusRequested = false
            if try await systemQueueInstalled() { return "System queue already installed. Printer: \(printerStatus)." }
            try await registerSystemQueue()
            message = "Printer added"
            return "Printer added"
        case .preview, .print:
            guard (1...30).contains(request.fileCount), (1...10).contains(request.copies) else {
                throw PrintFailure("Provide 1 to 30 files and request 1 to 10 copies.")
            }
            let inputs = (0..<request.fileCount).map { AgentMailbox.input(in: directory, index: $0) }
            let rendered = try Raster.render(inputs)
            if let name = request.printer { _ = try await choosePrinter(named: name) }
            if request.action == .preview {
                stagePreview(rendered, copies: request.copies)
                return "Preview ready in Niimbot BT Driver. Use Send to Printer when ready."
            }
            let id = try await choosePrinter(named: nil)
            statusRequested = false
            display(rendered)
            canSend = false
            try await send(rendered.map(\.label), id: id, copies: request.copies)
            return "Print completed successfully."
        }
    }

    private func choosePrinter(named name: String?) async throws -> UUID {
        if name == nil, let id = selectedPrinterID { return id }
        if let name, let found = printerChoices.first(where: { $0.name == name }) {
            selectedPrinterID = found.id
            return found.id
        }
        printerStatus = "Finding Bluetooth printers"
        let scanner = BluetoothPrinter()
        printerChoices = try await scanner.discoverPrinters()
        guard !printerChoices.isEmpty else {
            printerStatus = "No compatible printers found"
            throw PrintFailure("No Niimbot B1 Pro found. Turn on the printer, keep it near this Mac, and try setup again.")
        }
        let choice: PrinterChoice?
        if let name { choice = printerChoices.first { $0.name == name } }
        else { choice = printerChoices.count == 1 ? printerChoices[0] : nil }
        guard let choice else {
            printerStatus = "Select a printer"
            let names = printerChoices.map(\.name).joined(separator: ", ")
            throw PrintFailure("Choose a printer in the app or use --printer NAME. Available: \(names).")
        }
        selectedPrinterID = choice.id
        return choice.id
    }

    private func checkJobs() {
        guard running, !busy, folder != nil,
              let folders = try? FileManager.default.contentsOfDirectory(at: jobs, includingPropertiesForKeys: nil),
              let request = folders.first(where: { FileManager.default.fileExists(atPath: $0.appending(path: "ready").path)
                && !FileManager.default.fileExists(atPath: $0.appending(path: "result").path) }) else { return }
        let copies = Int((try? String(contentsOf: request.appending(path: "copies"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 1
        runJob(copies: copies, request: request) { try Raster.renderSpool(request.appending(path: "document")) }
    }
}
