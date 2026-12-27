import Flutter
import UIKit
import CoreBluetooth

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var sadaBleBridge: SadaBleBridge?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SadaBleBridge") else {
      return
    }
    sadaBleBridge = SadaBleBridge(messenger: registrar.messenger())
  }
}

private final class SadaBleBridge: NSObject, FlutterStreamHandler,
                                   CBCentralManagerDelegate, CBPeripheralManagerDelegate,
                                   CBPeripheralDelegate {
  private static let serviceId = CBUUID(string: "7b7e0001-6f4a-4c2d-9a11-534144410001")
  private static let frameId = CBUUID(string: "7b7e0002-6f4a-4c2d-9a11-534144410001")
  private let methodChannel: FlutterMethodChannel
  private let eventChannel: FlutterEventChannel
  private var eventSink: FlutterEventSink?
  private var central: CBCentralManager!
  private var peripheralManager: CBPeripheralManager!
  private var frameCharacteristic: CBMutableCharacteristic?
  private var peers: [UUID: CBPeripheral] = [:]
  private var writableCharacteristics: [UUID: CBCharacteristic] = [:]
  private var writeQueues: [UUID: [PendingWrite]] = [:]
  private var activeWrites: Set<UUID> = []
  private var pendingStart: FlutterResult?
  private var started = false
  private var serviceAdded = false
  private var serviceAdding = false
  private var scanning = false

  private final class BroadcastBatch {
    private var remaining: Int
    private var completed = false
    private let result: FlutterResult

    init(count: Int, result: @escaping FlutterResult) {
      self.remaining = count
      self.result = result
    }

    func finish(success: Bool, message: String? = nil) {
      guard !completed else { return }
      if !success {
        completed = true
        result(FlutterError(code: "ble_write_failed",
                            message: message ?? "A BLE fragment write failed",
                            details: nil))
        return
      }
      remaining -= 1
      if remaining == 0 {
        completed = true
        result(nil)
      }
    }
  }

  private struct PendingWrite {
    let data: Data
    let batch: BroadcastBatch
  }

  init(messenger: FlutterBinaryMessenger) {
    methodChannel = FlutterMethodChannel(name: "sada/ble/methods", binaryMessenger: messenger)
    eventChannel = FlutterEventChannel(name: "sada/ble/events", binaryMessenger: messenger)
    super.init()
    eventChannel.setStreamHandler(self)
    methodChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "start":
        self.start(result: result)
      case "broadcast":
        self.broadcast(arguments: call.arguments, result: result)
      case "stop":
        self.stop()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    central = CBCentralManager(
      delegate: self,
      queue: nil,
      options: [CBCentralManagerOptionRestoreIdentifierKey: "com.sada.central"]
    )
    peripheralManager = CBPeripheralManager(
      delegate: self,
      queue: nil,
      options: [CBPeripheralManagerOptionRestoreIdentifierKey: "com.sada.peripheral"]
    )
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  private func emit(_ event: [String: Any]) {
    DispatchQueue.main.async { [weak self] in self?.eventSink?(event) }
  }

  private func start(result: @escaping FlutterResult) {
    if started {
      result(["maxPacketSize": 20])
      return
    }
    started = true
    pendingStart = result
    startIfReady()
  }

  private func startIfReady() {
    guard started else { return }
    if central.state == .poweredOn && !scanning {
      central.scanForPeripherals(
        withServices: [Self.serviceId],
        options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
      )
      scanning = true
    }
    if peripheralManager.state == .poweredOn && !serviceAdded && !serviceAdding {
      serviceAdding = true
      let characteristic = CBMutableCharacteristic(
        type: Self.frameId,
        properties: [.write, .writeWithoutResponse],
        value: nil,
        permissions: [.writeable]
      )
      frameCharacteristic = characteristic
      let service = CBMutableService(type: Self.serviceId, primary: true)
      service.characteristics = [characteristic]
      peripheralManager.add(service)
    }
    if central.state == .poweredOn && serviceAdded, let result = pendingStart {
      pendingStart = nil
      result(["maxPacketSize": 20])
    }
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    if central.state == .poweredOn {
      startIfReady()
    } else if central.state == .unauthorized || central.state == .unsupported || central.state == .poweredOff {
      failBluetoothStart("Bluetooth is unavailable or not authorized")
    }
  }

  func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
    if peripheral.state == .poweredOn {
      startIfReady()
    } else if peripheral.state == .unauthorized || peripheral.state == .unsupported || peripheral.state == .poweredOff {
      failBluetoothStart("Bluetooth peripheral mode is unavailable or not authorized")
    }
  }

  private func failBluetoothStart(_ message: String) {
    started = false
    scanning = false
    central.stopScan()
    peripheralManager.stopAdvertising()
    let result = pendingStart
    pendingStart = nil
    result?(FlutterError(code: "ble_unavailable", message: message, details: nil))
    emit(["kind": "error", "message": message])
  }

  func peripheralManager(_ peripheral: CBPeripheralManager,
                         didAdd service: CBService,
                         error: Error?) {
    serviceAdding = false
    guard started else { return }
    guard error == nil else {
      started = false
      let result = pendingStart
      pendingStart = nil
      result?(FlutterError(code: "ble_service_failed", message: error!.localizedDescription, details: nil))
      return
    }
    serviceAdded = true
    peripheralManager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Self.serviceId]])
    startIfReady()
  }

  func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
    if let error = error {
      emit(["kind": "error", "message": "BLE advertising failed: \(error.localizedDescription)"])
    }
  }

  func centralManager(_ central: CBCentralManager,
                      didDiscover peripheral: CBPeripheral,
                      advertisementData: [String: Any],
                      rssi RSSI: NSNumber) {
    if peers[peripheral.identifier] != nil { return }
    peers[peripheral.identifier] = peripheral
    peripheral.delegate = self
    central.connect(peripheral, options: nil)
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    peripheral.discoverServices([Self.serviceId])
  }

  func centralManager(_ central: CBCentralManager,
                      didFailToConnect peripheral: CBPeripheral,
                      error: Error?) {
    peers.removeValue(forKey: peripheral.identifier)
    emit(["kind": "peer", "peerId": peripheral.identifier.uuidString, "reachable": false])
  }

  func centralManager(_ central: CBCentralManager,
                      didDisconnectPeripheral peripheral: CBPeripheral,
                      error: Error?) {
    peers.removeValue(forKey: peripheral.identifier)
    writableCharacteristics.removeValue(forKey: peripheral.identifier)
    failQueuedWrites(for: peripheral.identifier,
                     reason: "Nearby peer disconnected before all BLE fragments were written")
    activeWrites.remove(peripheral.identifier)
    emit(["kind": "peer", "peerId": peripheral.identifier.uuidString, "reachable": false])
    if started && central.state == .poweredOn && !scanning {
      central.scanForPeripherals(withServices: [Self.serviceId], options: nil)
      scanning = true
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard error == nil,
          let service = peripheral.services?.first(where: { $0.uuid == Self.serviceId }) else {
      central.cancelPeripheralConnection(peripheral)
      return
    }
    peripheral.discoverCharacteristics([Self.frameId], for: service)
  }

  func peripheral(_ peripheral: CBPeripheral,
                  didDiscoverCharacteristicsFor service: CBService,
                  error: Error?) {
    guard error == nil,
          let characteristic = service.characteristics?.first(where: { $0.uuid == Self.frameId }) else {
      central.cancelPeripheralConnection(peripheral)
      return
    }
    writableCharacteristics[peripheral.identifier] = characteristic
    emit(["kind": "peer", "peerId": peripheral.identifier.uuidString, "reachable": true])
    let maximum = max(20, peripheral.maximumWriteValueLength(for: .withResponse))
    emit(["kind": "mtu", "peerId": peripheral.identifier.uuidString, "maxPacketSize": min(maximum, 512)])
  }

  func peripheral(_ peripheral: CBPeripheral,
                  didWriteValueFor characteristic: CBCharacteristic,
                  error: Error?) {
    let id = peripheral.identifier
    guard var queue = writeQueues[id], !queue.isEmpty else {
      activeWrites.remove(id)
      return
    }
    let pending = queue.removeFirst()
    writeQueues[id] = queue
    pending.batch.finish(success: error == nil, message: error?.localizedDescription)
    activeWrites.remove(id)
    startNextWrite(for: peripheral)
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
    for request in requests {
      guard request.characteristic.uuid == Self.frameId,
            request.offset == 0,
            let value = request.value else {
        peripheralManager.respond(to: request, withResult: .unlikelyError)
        continue
      }
      emit([
        "kind": "fragment",
        "peerId": request.central.identifier.uuidString,
        "bytes": Array(value).map { Int($0) }
      ])
      peripheralManager.respond(to: request, withResult: .success)
    }
  }

  private func broadcast(arguments: Any?, result: @escaping FlutterResult) {
    guard let payload = arguments as? [String: Any],
          let rawPackets = payload["packets"] as? [[Int]],
          !rawPackets.isEmpty else {
      result(FlutterError(code: "invalid_packets", message: "No BLE fragments were supplied", details: nil))
      return
    }
    let targets = writableCharacteristics.keys.compactMap { peers[$0] }
    guard !targets.isEmpty else {
      result(FlutterError(code: "no_reachable_peers", message: "No nearby Sada peers are connected yet", details: nil))
      return
    }
    let packets = rawPackets.map { Data($0.map { UInt8(truncatingIfNeeded: $0) }) }
    let batch = BroadcastBatch(count: targets.count * packets.count, result: result)
    for peer in targets {
      var queue = writeQueues[peer.identifier] ?? []
      queue.append(contentsOf: packets.map { PendingWrite(data: $0, batch: batch) })
      writeQueues[peer.identifier] = queue
      startNextWrite(for: peer)
    }
  }

  private func failQueuedWrites(for peerId: UUID, reason: String) {
    let pending = writeQueues.removeValue(forKey: peerId) ?? []
    for write in pending {
      write.batch.finish(success: false, message: reason)
    }
  }

  private func startNextWrite(for peer: CBPeripheral) {
    let id = peer.identifier
    guard !activeWrites.contains(id),
          let queue = writeQueues[id],
          let next = queue.first,
          let characteristic = writableCharacteristics[id] else { return }
    activeWrites.insert(id)
    peer.writeValue(next.data, for: characteristic, type: .withResponse)
  }

  private func stop() {
    started = false
    pendingStart = nil
    central.stopScan()
    scanning = false
    serviceAdding = false
    peripheralManager.stopAdvertising()
    peripheralManager.removeAllServices()
    for peer in peers.values {
      central.cancelPeripheralConnection(peer)
    }
    peers.removeAll()
    writableCharacteristics.removeAll()
    for peerId in Array(writeQueues.keys) {
      failQueuedWrites(for: peerId,
                       reason: "Nearby Bluetooth stopped before all BLE fragments were written")
    }
    activeWrites.removeAll()
    frameCharacteristic = nil
    serviceAdded = false
  }
}
