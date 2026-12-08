import Foundation
import SwiftUI

struct PrinterSnapshot {
    let id: UUID
    let name: String
    let signal: Int?
    let packets: [UInt8: [UInt8]]

    private func hex(_ data: some Sequence<UInt8>, separator: String = " ") -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: separator)
    }

    private func number(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.reduce(0) { ($0 << 8) | Int($1) }
    }

    private var model: Int? {
        guard let data = packets[0x48], let first = data.first else { return nil }
        return data.count == 1 ? Int(first) << 8 : number(data.prefix(2))
    }

    static func readiness(_ heartbeat: [UInt8]?) -> String? {
        guard let heartbeat, heartbeat.count >= 9 else { return nil }
        if heartbeat[4] != 0 { return "Cover open" }
        if heartbeat[5] != 0 { return "Out of paper" }
        return "Ready"
    }

    var readiness: String? { Self.readiness(packets[0xD9]) }

    var groups: [InfoGroup] {
        let status = packets[0xB5] ?? []
        let heartbeat = packets[0xD9] ?? []
        var identity = [InfoField("Bluetooth name", name)]
        if let model {
            identity.append(InfoField("Model", model == 4097 ? "B1 Pro (4097)" : String(model)))
        }
        if let signal, signal != 127 { identity.append(InfoField("Bluetooth signal", "\(signal) dBm")) }
        if status.count >= 13 {
            let code = Int(status[11]) * 100 + Int(status[12])
            let version = code >= 302 ? 5 : code >= 300 ? 4 : code >= 204 ? 3 : nil
            if let version { identity.append(InfoField("Protocol version", String(version))) }
        }
        for (code, title) in [(UInt8(0x49), "Firmware version"), (UInt8(0x4C), "Hardware version")] {
            if let data = packets[code], data.count == 2 {
                identity.append(InfoField(title, model == 4097
                    ? String(format: "%d.%02d", Int(data[0]), Int(data[1]))
                    : hex(data)))
            }
        }
        if let data = packets[0x4B], data.count >= 4 {
            let ascii = data.prefix { $0 != 0 }
            let value = !ascii.isEmpty && ascii.allSatisfy { (32...126).contains($0) }
                ? String(decoding: ascii, as: UTF8.self) : hex(data)
            identity.append(InfoField("Serial number", value))
        }
        if let data = packets[0x4D], data.count == 6 { identity.append(InfoField("MAC address", hex(data.reversed(), separator: ":"))) }

        var state: [InfoField] = []
        if heartbeat.count >= 9 {
            state += [
                InfoField("Cover", heartbeat[4] == 0 ? "Closed" : "Open"),
                InfoField("Paper", heartbeat[5] == 0 ? "Loaded" : "Missing"),
                InfoField("Roll tag", heartbeat[6] != 0 ? "Read" : "Unread"),
                InfoField("Thermal sensor (code)", String(heartbeat[3]))
            ]
        }
        if let charge = heartbeat.count >= 9 ? heartbeat[2] : packets[0x4A]?.first {
            state.insert(InfoField("Battery", model == 4097 && charge <= 100 ? "\(charge)%" : "Code \(charge)"), at: 0)
        }
        if let data = packets[0xB3], data.count >= 4 {
            state += [
                InfoField("Pages completed", String(number(data.prefix(2)))),
                InfoField("Print progress", "\(data[2])%"),
                InfoField("Paper feed", "\(data[3])%")
            ]
        }

        let settings: [(UInt8, String)] = [
            (0x41, "Density"), (0x42, "Speed (code)"), (0x43, "Label type (code)"),
            (0x46, "Language (code)"), (0x47, "Auto power-off (code)"), (0x4E, "Print mode (code)")
        ]
        let configuration = settings.compactMap { code, title in
            packets[code]?.first.map { InfoField(title, String($0)) }
        }
        return [
            InfoGroup(name: "Printer", fields: identity),
            InfoGroup(name: "Status", fields: state),
            InfoGroup(name: "Settings", fields: configuration),
            InfoGroup(name: "Label roll", fields: rollFields(packets[0x1B] ?? []))
        ].filter { !$0.fields.isEmpty }
    }

    private func rollFields(_ data: [UInt8]) -> [InfoField] {
        if data.count == 1 { return [InfoField("Tag", "Missing")] }
        guard data.count >= 8 else { return [] }
        var rest = data.dropFirst(8)
        func readText() -> String? {
            guard let count = rest.popFirst(), rest.count >= count else { return nil }
            let bytes = rest.prefix(Int(count))
            rest = rest.dropFirst(Int(count))
            return String(bytes: bytes, encoding: .ascii)
        }
        guard let barcode = readText(), let serial = readText(), [5, 7].contains(rest.count) else { return [] }
        var fields = [
            InfoField("Tag ID", hex(data.prefix(8))),
            InfoField("Barcode", barcode),
            InfoField("Serial number", serial),
            InfoField("Print limit", String(number(rest.prefix(2)))),
            InfoField("Labels used", String(number(rest.dropFirst(2).prefix(2)))),
            InfoField("Type (code)", String(rest[rest.startIndex + 4]))
        ]
        if rest.count == 7 { fields.append(InfoField("Roll capacity", String(number(rest.suffix(2))))) }
        return fields
    }

    var raw: String {
        packets.sorted { $0.key < $1.key }.map { String(format: "%02X  %@", $0.key, hex($0.value)) }
            .joined(separator: "\n")
    }
}

struct InfoField: Identifiable {
    let name: String
    let value: String
    var id: String { name }
    init(_ name: String, _ value: String) { self.name = name; self.value = value }
}

struct InfoGroup: Identifiable {
    let name: String
    let fields: [InfoField]
    var id: String { name }
}

struct PrinterInfoWindow: View {
    @ObservedObject var service: PrintService
    var body: some View {
        Group {
            if let snapshot = service.snapshot {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(snapshot.groups) { group in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(group.name).font(.headline)
                                ForEach(group.fields) { field in
                                    LabeledContent(field.name, value: field.value)
                                }
                            }
                        }
                        DisclosureGroup("Raw responses (hex)") {
                            Text(snapshot.raw).font(.system(.caption, design: .monospaced))
                        }
                    }
                    .textSelection(.enabled)
                    .padding(.trailing, 12)
                }
            } else if let error = service.infoError {
                VStack(spacing: 12) {
                    Text(error).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("Try Again") { service.requestPrinterInfo() }.disabled(service.busy)
                }
            } else {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.regular)
                    Text(service.infoLoading ? "Reading printer information…" : "Waiting for the printer…")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(22)
        .frame(minWidth: 470, maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
    }
}
