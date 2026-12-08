import CoreBluetooth
import Foundation

struct PrintFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct Label {
    let width: Int
    let height: Int
    let bitmap: [UInt8]
}

struct PrinterChoice: Identifiable {
    let id: UUID
    let name: String
}

@MainActor
final class BluetoothPrinter: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    private let service = CBUUID(string: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2")
    private let channel = CBUUID(string: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F")
    private lazy var central = CBCentralManager(delegate: self, queue: .main)
    private var device: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private var failure: Error?
    private var replies: [UInt8: [UInt8]] = [:]
    private var buffer: [UInt8] = []
    private var writePending = false

    func printLabels(_ labels: [Label], id: UUID?, copies: Int) async throws -> String? {
        defer { disconnect() }
        try await connect(id: id)
        _ = try await request(0xA5, [1], reply: 0xB5)
        let model = try await request(0x40, [8], reply: 0x48)
        guard model.starts(with: [0x10, 0x01]) else {
            throw PrintFailure("The connected device is not a verified B1 Pro.")
        }
        for _ in 0..<copies {
            for label in labels { try await printLabel(label) }
        }
        return try? await readiness()
    }

    func readReadiness(id: UUID) async throws -> String? {
        defer { disconnect() }
        try await connect(id: id)
        return try await readiness()
    }

    private func readiness() async throws -> String? {
        let heartbeat = try await request(0xDC, [4], reply: 0xD9, seconds: 1)
        return PrinterSnapshot.readiness(heartbeat)
    }

    private func connect(id: UUID?) async throws {
        defer { central.stopScan() }
        targetID = id
        try await powerOn()
        if let id, let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(known)
        } else {
            central.scanForPeripherals(withServices: nil)
            try await wait(seconds: 9, "Printer not found. Check that it is turned on.") {
                self.device != nil || (id == nil && !self.candidates.isEmpty)
            }
        }
        if device == nil {
            try await Task.sleep(for: .seconds(1))
            guard candidates.count == 1, let found = candidates.values.first else {
                throw PrintFailure("Multiple printers found. Choose one from the list.")
            }
            deviceRSSI = found.rssi
            connect(found.peripheral)
        }
        central.stopScan()
        try await wait(seconds: 5, "Could not open the Bluetooth connection.") {
            self.characteristic?.isNotifying == true
        }
    }

    private func powerOn() async throws {
        _ = central
        let timeout: Double = CBManager.authorization == .notDetermined ? 20 : 8
        try await wait(seconds: timeout, "Bluetooth unavailable. Check the app’s Bluetooth permission.") {
            if [.poweredOff, .unauthorized, .unsupported].contains(self.central.state) {
                throw PrintFailure("Bluetooth is off or unavailable to the app.")
            }
            return self.central.state == .poweredOn
        }
    }

    func discoverPrinters() async throws -> [PrinterChoice] {
        scanning = true
        try await powerOn()
        for peripheral in central.retrieveConnectedPeripherals(withServices: [service]) {
            if let name = peripheral.name, name.lowercased().hasPrefix("b1") {
                candidates[peripheral.identifier] = Candidate(peripheral: peripheral, name: name, rssi: 127)
            }
        }
        central.scanForPeripherals(withServices: nil)
        defer { central.stopScan() }
        try await Task.sleep(for: .seconds(3))
        central.stopScan()
        let found = candidates.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var compatible: [PrinterChoice] = []
        for candidate in found {
            try Task.checkCancellation()
            let choice = PrinterChoice(id: candidate.peripheral.identifier, name: candidate.name)
            let probe = BluetoothPrinter()
            if (try? await probe.identify(id: choice.id)) == 4097 {
                compatible.append(choice)
            }
        }
        return compatible
    }

    private func identify(id: UUID) async throws -> Int? {
        defer { disconnect() }
        try await connect(id: id)
        let model = try await request(0x40, [8], reply: 0x48, seconds: 1)
        guard let high = model.first else { return nil }
        return (Int(high) << 8) | Int(model.dropFirst().first ?? 0)
    }

    func readInfo(name: String, id: UUID?) async throws -> PrinterSnapshot {
        defer { disconnect() }
        try await connect(id: id)
        guard let device else { throw PrintFailure("Printer disconnected.") }
        let signal = deviceRSSI
        let actualName = device.name ?? name
        var packets: [UInt8: [UInt8]] = [:]
        let reads: [(UInt8, UInt8, UInt8)] = [
            (0x40, 8, 0x48), (0xA5, 1, 0xB5), (0xDC, 4, 0xD9), (0x1A, 1, 0x1B), (0xA3, 1, 0xB3),
            (0x40, 1, 0x41), (0x40, 2, 0x42), (0x40, 3, 0x43), (0x40, 6, 0x46), (0x40, 7, 0x47),
            (0x40, 9, 0x49), (0x40, 10, 0x4A), (0x40, 11, 0x4B), (0x40, 12, 0x4C), (0x40, 13, 0x4D),
            (0x40, 14, 0x4E), (0x40, 15, 0x4F)
        ]
        for (command, key, response) in reads {
            try Task.checkCancellation()
            if let failure { throw failure }
            packets[response] = try? await request(command, [key], reply: response, seconds: 0.65)
        }
        guard !packets.isEmpty else { throw PrintFailure("No printer information was received.") }
        return PrinterSnapshot(id: device.identifier, name: actualName, signal: signal, packets: packets)
    }

    private func printLabel(_ label: Label) async throws {
        _ = try await request(0x21, [3], reply: 0x31)
        _ = try await request(0x23, [1], reply: 0x33)
        _ = try await request(0x01, [0, 1, 0, 0, 0, 0, 0, 1, 0], reply: 0x02)
        do {
            _ = try await request(0xA3, [1], reply: 0xB3)
            let size = pair(label.height) + pair(label.width) + [0, 1] + Array(repeating: UInt8(0), count: 7)
            _ = try await request(0x13, size, reply: 0x14)
            let stride = label.width / 8
            var row = 0
            while row < label.height {
                let pixels = label.bitmap[(row * stride)..<((row + 1) * stride)]
                var count = 1
                while count < 200 && row + count < label.height {
                    let start = (row + count) * stride
                    guard pixels.elementsEqual(label.bitmap[start..<(start + stride)]) else { break }
                    count += 1
                }
                let dots = pixels.reduce(0) { $0 + $1.nonzeroBitCount }
                if dots == 0 {
                    try await write(0x84, pair(row) + [UInt8(count)], raster: true)
                } else {
                    let header = pair(row) + [0, UInt8(truncatingIfNeeded: dots), UInt8(dots >> 8), UInt8(count)]
                    try await write(0x85, header + pixels, raster: true)
                }
                row += count
            }
            _ = try await request(0xE3, [1], reply: 0xE4, seconds: 15)
            let deadline = Date().addingTimeInterval(25)
            while true {
                let status = try await request(0xA3, [1], reply: 0xB3)
                if status.count >= 4 && (status[0] != 0 || status[1] >= 1) { break }
                guard Date() < deadline else { throw PrintFailure("The print job timed out. Check the label before retrying.") }
                try await Task.sleep(for: .milliseconds(150))
            }
        } catch {
            _ = try? await request(0xF3, [1], reply: 0xF4)
            throw error
        }
        _ = try await request(0xF3, [1], reply: 0xF4)
    }

    private func pair(_ number: Int) -> [UInt8] {
        [UInt8(number >> 8), UInt8(truncatingIfNeeded: number)]
    }

    private func request(_ command: UInt8, _ body: [UInt8], reply: UInt8, seconds: Double = 3) async throws -> [UInt8] {
        replies[reply] = nil
        try await write(command, body)
        try await wait(seconds: seconds, String(format: "Printer command %02X timed out.", command)) {
            self.replies[reply] != nil
        }
        return replies.removeValue(forKey: reply) ?? []
    }

    private func write(_ command: UInt8, _ body: [UInt8], raster: Bool = false) async throws {
        guard let device, let characteristic else { throw PrintFailure("Printer disconnected.") }
        let length = UInt8(body.count)
        let checksum = body.reduce(command ^ length, ^)
        let packet = Data([0x55, 0x55, command, length] + body + [checksum, 0xAA, 0xAA])
        let type: CBCharacteristicWriteType = (raster || !characteristic.properties.contains(.write)) &&
            characteristic.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        guard packet.count <= device.maximumWriteValueLength(for: type) else {
            throw PrintFailure("The label packet exceeds the Bluetooth write limit.")
        }
        if type == .withoutResponse {
            try await wait(seconds: 3, "The printer stopped accepting data.") { device.canSendWriteWithoutResponse }
            device.writeValue(packet, for: characteristic, type: type)
            try await Task.sleep(for: .milliseconds(12))
        } else {
            writePending = true
            device.writeValue(packet, for: characteristic, type: type)
            try await wait(seconds: 3, "Bluetooth write timed out.") { !self.writePending }
        }
    }

    private func wait(seconds: Double, _ message: String, until ready: () throws -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while true {
            try Task.checkCancellation()
            if let failure { throw failure }
            if try ready() { return }
            if ContinuousClock.now >= deadline { throw PrintFailure(message) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    func disconnect() {
        if let device { central.cancelPeripheralConnection(device) }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {}

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? ""
        guard device == nil else { return }
        let signal = RSSI.intValue
        if let targetID, peripheral.identifier == targetID {
            deviceRSSI = signal
            connect(peripheral)
        } else if targetID == nil {
            let prefix = scanning ? "b1" : "b1 pro"
            if name.lowercased().hasPrefix(prefix) {
                candidates[peripheral.identifier] = Candidate(peripheral: peripheral, name: name, rssi: signal)
            }
        }
    }

    private struct Candidate {
        let peripheral: CBPeripheral
        let name: String
        let rssi: Int
    }

    private var targetID: UUID?
    private var scanning = false
    private var deviceRSSI: Int?
    private var candidates: [UUID: Candidate] = [:]

    private func connect(_ peripheral: CBPeripheral) {
        device = peripheral
        peripheral.delegate = self
        central.stopScan()
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        failure = error ?? PrintFailure("Could not connect to the printer.")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        failure = error ?? PrintFailure("Printer disconnected.")
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error { failure = error; return }
        guard let found = peripheral.services?.first(where: { $0.uuid == service }) else {
            failure = PrintFailure("The Niimbot Bluetooth service was not found.")
            return
        }
        peripheral.discoverCharacteristics([channel], for: found)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error { failure = error; return }
        guard let found = service.characteristics?.first(where: { $0.uuid == channel }) else { return }
        characteristic = found
        peripheral.setNotifyValue(true, for: found)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error { failure = error }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { failure = error }
        writePending = false
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error { failure = error; return }
        guard let value = characteristic.value else { return }
        buffer.append(contentsOf: value)
        while buffer.count >= 4 {
            guard buffer[0] == 0x55 && buffer[1] == 0x55 else {
                buffer.removeFirst()
                continue
            }
            let length = Int(buffer[3])
            let frameSize = length + 7
            guard buffer.count >= frameSize else { return }
            let body = Array(buffer[4..<(4 + length)])
            if body.reduce(buffer[2] ^ buffer[3], ^) == buffer[4 + length] &&
                buffer[5 + length] == 0xAA && buffer[6 + length] == 0xAA {
                replies[buffer[2]] = body
            }
            buffer.removeFirst(frameSize)
        }
    }
}
