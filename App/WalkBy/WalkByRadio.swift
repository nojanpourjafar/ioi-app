#if WALK_BY
@preconcurrency import CoreBluetooth
import WalkBy

/// Phone-to-phone Bluetooth for walk-by. Every phone is both central (connects to others) and peripheral (is
/// connected to).
/// It only moves bytes; the engine decides what they mean.
@MainActor
final class WalkByRadio: NSObject {
    var onEvent: (Engine.Event) -> Void = { _ in }
    private(set) var problem: String?
    var isRefused: Bool { CBManager.authorization == .denied }

    /// A connection this phone opened.
    private struct Outgoing {
        let peripheral: CBPeripheral
        let started = Date()
        var characteristic: CBCharacteristic?
        var open = false
        var askedRSSI = Date.distantPast
        var written = 0
    }

    private let tuning: Tuning
    private let serviceID = CBUUID(string: BLE.peerService)
    private let characteristicID = CBUUID(string: BLE.peerCharacteristic)
    private var central: CBCentralManager?
    private var manager: CBPeripheralManager?
    private var running = false

    private var outgoing: [UUID: Outgoing] = [:]
    private var notBefore: [UUID: Date] = [:]
    private var published: CBMutableCharacteristic?
    private var subscribers: [UUID: CBCentral] = [:]
    private var queues: [LinkID: [Data]] = [:]

    init(tuning: Tuning) {
        self.tuning = tuning
        super.init()
    }

    func start() {
        running = true
        if central == nil {
            central = CBCentralManager(delegate: self, queue: nil)
            manager = CBPeripheralManager(delegate: self, queue: nil)
        } else {
            scan()
            publish()
        }
    }

    func stop() {
        running = false
        if central?.state == .poweredOn { central?.stopScan() }
        if manager?.state == .poweredOn {
            manager?.stopAdvertising()
            manager?.removeAllServices()
        }
        for id in Array(outgoing.keys) { drop(id, retryAfter: 0) }
        for id in subscribers.keys { onEvent(.linkClosed(LinkID(id: id, isCentral: false))) }
        published = nil
        subscribers = [:]
        notBefore = [:]
        queues = [:]
    }

    func send(_ data: Data, on link: LinkID) {
        guard isOpen(link) else { return }  // also ignores the practice person's link
        queues[link, default: []].append(data)
        flush(link)
    }

    /// Only a central can disconnect.
    func close(_ link: LinkID, retryAfter: TimeInterval) {
        queues[link] = nil
        if link.isCentral { drop(link.id, retryAfter: retryAfter) }
    }

    func tick() {
        guard running else { return }
        let now = Date()
        for (id, link) in outgoing {
            if !link.open {
                if now.timeIntervalSince(link.started) > tuning.connectTimeout {
                    drop(id, retryAfter: tuning.reconnectDelay)
                }
            } else if now.timeIntervalSince(link.askedRSSI) >= tuning.rssiInterval {
                outgoing[id]?.askedRSSI = now
                link.peripheral.readRSSI()
            }
        }
        // The "ready" callbacks do not always arrive, so retry here too.
        flushAll()
    }

    private func isOpen(_ link: LinkID) -> Bool {
        link.isCentral ? outgoing[link.id]?.open == true : subscribers[link.id] != nil
    }

    private func flushAll() {
        for link in Array(queues.keys) { flush(link) }
    }

    /// First in, first out; a packet leaves the queue only once CoreBluetooth has taken it.
    private func flush(_ link: LinkID) {
        while let data = queues[link]?.first {
            if link.isCentral {
                // On a new connection the flag can read false until something has been written, so the first few
                // packets (the greeting) go out regardless.
                guard let out = outgoing[link.id], let characteristic = out.characteristic,
                      out.written < 3 || out.peripheral.canSendWriteWithoutResponse else { return }
                out.peripheral.writeValue(data, for: characteristic, type: .withoutResponse)
                outgoing[link.id]?.written += 1
            } else {
                guard let manager, let published, let other = subscribers[link.id],
                      manager.updateValue(data, for: published, onSubscribedCentrals: [other]) else { return }
            }
            queues[link]?.removeFirst()
        }
    }

    /// A Bluetooth value holds at most 512 bytes, whatever the phone reports.
    private func packetSize(_ reported: Int) -> Int { min(512, reported) }

    private func scan() {
        guard running, let central, central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: [serviceID], options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    private func publish() {
        guard running, published == nil, let manager, manager.state == .poweredOn else { return }
        let characteristic = CBMutableCharacteristic(
            type: characteristicID, properties: [.writeWithoutResponse, .notify], value: nil, permissions: [.writeable])
        let service = CBMutableService(type: serviceID, primary: true)
        service.characteristics = [characteristic]
        published = characteristic
        manager.add(service)
    }

    private func drop(_ id: UUID, retryAfter: TimeInterval) {
        guard let out = outgoing.removeValue(forKey: id) else { return }
        notBefore[id] = Date().addingTimeInterval(retryAfter)
        let link = LinkID(id: id, isCentral: true)
        queues[link] = nil
        if central?.state == .poweredOn {
            // The other phone's own connection to us can keep the radio link up, so a cancel alone may leave it
            // thinking we still listen.
            if out.peripheral.state == .connected, let characteristic = out.characteristic {
                out.peripheral.setNotifyValue(false, for: characteristic)
            }
            central?.cancelPeripheralConnection(out.peripheral)
        }
        if out.open { onEvent(.linkClosed(link)) }
    }

    private func note(_ state: CBManagerState) {
        switch state {
        case .poweredOff: problem = "Turn Bluetooth on."
        case .unauthorized: problem = "Allow Bluetooth for \(appName) in Settings."
        default: problem = nil
        }
    }
}

extension WalkByRadio: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        note(central.state)
        if central.state == .poweredOn {
            scan()
        } else {
            // Connections die without a disconnect callback.
            for id in Array(outgoing.keys) { drop(id, retryAfter: 0) }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let id = peripheral.identifier
        // In a crowd, leave far phones alone and don't open more than the engine will take. 10 dB under the
        // engine's own limit, because one advertisement reading jumps about. 127 means no reading.
        guard running, outgoing[id] == nil, outgoing.count < tuning.maxOutgoing,
              RSSI.intValue < 0, RSSI.intValue >= tuning.nearRSSI - 10,
              Date() >= notBefore[id] ?? .distantPast else { return }
        outgoing[id] = Outgoing(peripheral: peripheral)
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([serviceID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        drop(peripheral.identifier, retryAfter: tuning.reconnectDelay)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        drop(peripheral.identifier, retryAfter: tuning.reconnectDelay)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceID }) else {
            return drop(peripheral.identifier, retryAfter: tuning.reconnectDelay)
        }
        peripheral.discoverCharacteristics([characteristicID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == characteristicID }) else {
            return drop(peripheral.identifier, retryAfter: tuning.reconnectDelay)
        }
        outgoing[peripheral.identifier]?.characteristic = characteristic
        peripheral.setNotifyValue(true, for: characteristic)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: (any Error)?) {
        let id = peripheral.identifier
        guard error == nil, characteristic.isNotifying else {
            return drop(id, retryAfter: tuning.reconnectDelay)
        }
        guard outgoing[id]?.open == false else { return }
        outgoing[id]?.open = true
        onEvent(.linkOpened(LinkID(id: id, isCentral: true),
                            maxPacket: packetSize(peripheral.maximumWriteValueLength(for: .withoutResponse))))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        let link = LinkID(id: peripheral.identifier, isCentral: true)
        guard error == nil, isOpen(link), let value = characteristic.value else { return }
        onEvent(.received(link, value))
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: (any Error)?) {
        let link = LinkID(id: peripheral.identifier, isCentral: true)
        // 127 means "no reading".
        guard error == nil, isOpen(link), RSSI.intValue != 127 else { return }
        #if DEBUG
        print("walk-by signal \(RSSI.intValue)")  // for setting Tuning.nearRSSI, see docs/walk-by.md
        #endif
        onEvent(.rssi(link, RSSI.intValue))
    }

    /// The other phone switched walk-by off but the connection is still up.
    func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        if invalidatedServices.contains(where: { $0.uuid == serviceID }) {
            drop(peripheral.identifier, retryAfter: tuning.reconnectDelay)
        }
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        flushAll()
    }
}

extension WalkByRadio: @preconcurrency CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        note(peripheral.state)
        if peripheral.state == .poweredOn {
            publish()
        } else {
            published = nil
            let gone = Array(subscribers.keys)
            subscribers = [:]
            for id in gone {
                let link = LinkID(id: id, isCentral: false)
                queues[link] = nil
                onEvent(.linkClosed(link))
            }
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: (any Error)?) {
        guard running, error == nil else { return }
        // The service UUID and nothing else: no name.
        peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [serviceID]])
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        guard running else { return }
        subscribers[central.identifier] = central
        let link = LinkID(id: central.identifier, isCentral: false)
        queues[link] = nil
        onEvent(.linkOpened(link, maxPacket: packetSize(central.maximumUpdateValueLength)))
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        guard subscribers.removeValue(forKey: central.identifier) != nil else { return }
        let link = LinkID(id: central.identifier, isCentral: false)
        queues[link] = nil
        onEvent(.linkClosed(link))
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        // Writes without response: nothing to answer.
        for request in requests {
            let link = LinkID(id: request.central.identifier, isCentral: false)
            guard isOpen(link), let value = request.value else { continue }
            onEvent(.received(link, value))
        }
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        flushAll()
    }
}
#endif
