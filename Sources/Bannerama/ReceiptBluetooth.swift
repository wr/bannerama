// Sending a banner to a Bluetooth receipt printer. These printers are not AirPrint printers and
// never show up in the system's print screen, so Bannerama finds them itself, over Bluetooth Low
// Energy, and sends them the bytes from Receipt.swift. A printer that has only the older
// "classic" Bluetooth cannot be reached this way.
import Combine
import CoreBluetooth
import Foundation

/// Finds receipt printers nearby and prints on one.
final class ReceiptPrinters: NSObject, ObservableObject {
    static let shared = ReceiptPrinters()

    /// Something found nearby. `likely` ones look like receipt printers, by name or by what
    /// they say they offer.
    struct Found: Identifiable, Equatable {
        let id: UUID
        var name: String
        var likely: Bool
    }
    /// Whether Bluetooth can be used at all.
    enum Radio: Equatable { case waiting, ready, off, denied, missing, unbundled }
    enum Job: Equatable { case idle, connecting, sending(Double), stopping, done, failed(String) }

    @Published private(set) var radio = Radio.waiting
    @Published private(set) var found: [Found] = []
    @Published private(set) var scanning = false
    @Published private(set) var job = Job.idle
    /// The printer to print on: the one last used, until another is picked.
    @Published var chosen: UUID? = UserDefaults.standard.string(forKey: "receiptPrinter").flatMap { UUID(uuidString: $0) } {
        didSet { remember() }
    }

    var busy: Bool { switch job { case .connecting, .sending, .stopping: return true; default: return false } }
    var canPrint: Bool { radio == .ready && !busy && chosen != nil && found.contains { $0.id == chosen } }

    // MARK: what a receipt printer looks like

    /// The places cheap ESC/POS printers take their bytes: a service and the characteristic in
    /// it to write to, the commonest first. Many printers have several of these at once.
    static let doors: [(service: CBUUID, write: CBUUID)] = [
        (CBUUID(string: "18F0"), CBUUID(string: "2AF1")),                                      // most generic printers
        (CBUUID(string: "49535343-FE7D-4AE5-8FA9-9FAFD205E455"), CBUUID(string: "49535343-8841-43F4-A8D4-ECBE34729BB3")),   // Microchip's serial port
        (CBUUID(string: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2"), CBUUID(string: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F")),
        (CBUUID(string: "FF00"), CBUUID(string: "FF02")),
        (CBUUID(string: "FFE0"), CBUUID(string: "FFE1")),
    ]
    /// "Cat" printers and their kin: thermal printers with a command set of their own, not ESC/POS.
    static let foreign = CBUUID(string: "AE30")
    /// Services every Bluetooth device has, which are never where the printing goes.
    static let dull: Set<CBUUID> = [CBUUID(string: "1800"), CBUUID(string: "1801"), CBUUID(string: "180A"), CBUUID(string: "180F")]

    static func looksLikePrinter(name: String, services: [CBUUID]) -> Bool {
        if services.contains(where: { s in doors.contains { $0.service == s } }) { return true }
        let n = name.lowercased()
        return ["print", "pos", "mpt", "mtp", "pt-2", "mp210", "mp58", "tm-p", "star ", "receipt", "thermal", "lmp", "yhk"].contains { n.contains($0) }
    }

    // MARK: finding printers

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var scanTimer: Timer?

    /// Turns Bluetooth on for the app (the first time, the system asks if it may) and looks for
    /// printers. Nothing here touches Bluetooth until the receipt printer is chosen.
    func look() {
        if central == nil {
            // without the reason in the app's Info.plist the system stops the app cold
            guard Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil else { radio = .unbundled; return }
            central = CBCentralManager(delegate: self, queue: .main)
            return                                   // the scan starts once Bluetooth says it is ready
        }
        guard let central, central.state == .poweredOn, !busy else { return }
        // the printer used last time, and any the system is already connected to
        var known: [CBPeripheral] = central.retrieveConnectedPeripherals(withServices: Self.doors.map(\.service))
        if let chosen { known += central.retrievePeripherals(withIdentifiers: [chosen]) }
        for p in known { note(p, name: p.name ?? (p.identifier == chosen ? UserDefaults.standard.string(forKey: "receiptPrinterName") : nil), services: [Self.doors[0].service]) }
        // Not every printer says what it offers until it is connected, so everything nearby is
        // listed and the likely printers are put first.
        central.scanForPeripherals(withServices: nil)
        scanning = true
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: false) { [weak self] _ in self?.stopLooking() }
    }

    func stopLooking() {
        scanTimer?.invalidate(); scanTimer = nil
        if let central, central.state == .poweredOn { central.stopScan() }
        scanning = false
    }

    private func note(_ p: CBPeripheral, name: String?, services: [CBUUID]) {
        guard let name, !name.isEmpty else { return }           // nameless things are never printers
        peripherals[p.identifier] = p
        let likely = Self.looksLikePrinter(name: name, services: services)
        if let i = found.firstIndex(where: { $0.id == p.identifier }) {
            found[i].name = name
            found[i].likely = found[i].likely || likely
        } else {
            found.append(Found(id: p.identifier, name: name, likely: likely))
        }
        if chosen == nil, likely { chosen = p.identifier }       // the first printer found is the one to use
    }

    private func remember() {
        UserDefaults.standard.set(chosen?.uuidString, forKey: "receiptPrinter")
        if let name = found.first(where: { $0.id == chosen })?.name { UserDefaults.standard.set(name, forKey: "receiptPrinterName") }
    }

    // MARK: printing

    private var printer: CBPeripheral?
    private var door: CBCharacteristic?
    private var waiting = 0                  // services still being looked through
    private var data = Data()
    private var sent = 0
    private var chunk = 20
    private var afterStop = Data()
    private var held = false                 // waiting for the system to have room for more
    private var timeout: Timer?
    /// The pause after each piece sent with no answer asked for, so the printer keeps up.
    static let pace = 0.012

    /// Prints `banner` on the chosen printer, on `paper`.
    func print(_ banner: Banner, paper: ReceiptPaper, cut: Bool) {
        guard canPrint, let central, let id = chosen, let p = peripherals[id] else { return }
        stopLooking()
        remember()
        data = ESCPOS.job(ReceiptRaster(banner, dots: paper.dots), cut: cut)
        afterStop = ESCPOS.stop(paper)
        sent = 0; door = nil; held = false
        printer = p
        p.delegate = self
        job = .connecting
        central.connect(p)
        timeout?.invalidate()
        timeout = Timer.scheduledTimer(withTimeInterval: 15, repeats: false) { [weak self] _ in
            guard let self, self.job == .connecting else { return }
            self.fail("Could not reach the printer. Check that it is switched on and close by.")
        }
    }

    /// Stops a job. If printing has begun, the printer is sent enough to finish tidily first.
    func cancel() {
        switch job {
        case .sending:
            data = afterStop; sent = 0
            job = .stopping
            // nothing is in flight only if a paced send is between pieces; then it carries on by itself
        case .connecting:
            finish(.idle)
        default: break
        }
    }

    func clearResult() { if !busy { job = .idle } }

    private func fail(_ why: String) { finish(.failed(why)) }

    private func finish(_ result: Job) {
        timeout?.invalidate(); timeout = nil
        if let printer, let central { central.cancelPeripheralConnection(printer) }
        printer = nil; door = nil; data = Data(); sent = 0
        job = result
    }

    /// Sends the next piece. With an answer asked for, the next goes when the answer comes; with
    /// none, after a short pause and only when the system has room.
    private func send() {
        guard let printer, let door else { return }
        guard sent < data.count else {
            let result: Job = job == .stopping ? .idle : .done
            // let the last pieces leave before hanging up
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.printer === printer else { return }
                self.finish(result)
            }
            self.door = nil
            if job != .stopping { job = .sending(1) }
            return
        }
        let asks = door.properties.contains(.write)
        if !asks, !printer.canSendWriteWithoutResponse { held = true; return }     // peripheralIsReady calls back
        let piece = data.subdata(in: sent..<min(data.count, sent + chunk))
        printer.writeValue(piece, for: door, type: asks ? .withResponse : .withoutResponse)
        sent += piece.count
        if job != .stopping { job = .sending(Double(sent) / Double(data.count)) }
        if !asks { DispatchQueue.main.asyncAfter(deadline: .now() + Self.pace) { [weak self] in self?.send() } }
    }
}

extension ReceiptPrinters: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: radio = .ready; look()
        case .poweredOff: radio = .off
        case .unauthorized: radio = .denied
        case .unsupported: radio = .missing
        default: radio = .waiting
        }
        if central.state != .poweredOn {
            scanning = false
            if busy { fail("Bluetooth was switched off.") }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        note(peripheral, name: advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
             services: advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? [])
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral === printer else { return }
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        guard peripheral === printer else { return }
        fail("Could not connect to the printer. Switch it off and on, then try again.")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard peripheral === printer else { return }
        if job == .stopping { finish(.idle) }
        else if busy { fail("The printer disconnected before the banner was finished.") }
    }
}

extension ReceiptPrinters: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === printer else { return }
        let services = (peripheral.services ?? []).filter { !Self.dull.contains($0.uuid) }
        guard error == nil, !services.isEmpty else { fail("This does not look like a receipt printer."); return }
        waiting = services.count
        for s in services { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard peripheral === printer, job == .connecting else { return }
        waiting -= 1
        guard waiting <= 0 else { return }
        // every service has been looked through: take the best place to write
        let services = (peripheral.services ?? []).filter { !Self.dull.contains($0.uuid) }
        func writable(_ c: CBCharacteristic) -> Bool { !c.properties.intersection([.write, .writeWithoutResponse]).isEmpty }
        var best: CBCharacteristic?
        for d in Self.doors where best == nil {
            best = services.first { $0.uuid == d.service }?.characteristics?.first { $0.uuid == d.write && writable($0) }
        }
        if best == nil, services.contains(where: { $0.uuid == Self.foreign }) {
            fail("This printer uses its own commands, not the usual receipt printer ones (ESC/POS), so Bannerama cannot print on it.")
            return
        }
        if best == nil { best = services.lazy.compactMap { $0.characteristics?.first(where: writable) }.first }
        guard let best else { fail("This does not look like a receipt printer."); return }
        timeout?.invalidate(); timeout = nil
        door = best
        // Each piece is one packet, as big as this connection carries. (Asked with an answer in
        // mind the system offers 512, which it would split into a long write many printers mishandle.)
        chunk = max(20, min(244, peripheral.maximumWriteValueLength(for: .withoutResponse)))
        job = .sending(0)
        send()
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard peripheral === printer else { return }
        if error != nil, job != .stopping { fail("The printer stopped taking the banner. Check its paper and try again."); return }
        send()
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard peripheral === printer, held else { return }
        held = false
        send()
    }
}
