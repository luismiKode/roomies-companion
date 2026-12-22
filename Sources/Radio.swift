// SPDX-License-Identifier: GPL-3.0-or-later
// Le escribe al Kode por la conexión que ya tiene abierta la app de Claude. No busca, no empareja y no lee nada de lo que se dicen.
import CoreBluetooth
import Foundation

final class Radio: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static let servicio = CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
    private static let escribir = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
    private var central: CBCentralManager!
    private var kode: CBPeripheral?
    private var rx: CBCharacteristic?
    private var cola: [Data] = []
    private var enVuelo = false
    private var mandada: [Int: String] = [:]       // qué título sabe ya el Kode de cada personaje
    private var contada: [Int: String] = [:]       // y en qué anda
    private var desglose = Data()
    private var ultimo = Data(), tUltimo = Date.distantPast
    private(set) var estado = "Starting" { didSet { if estado != oldValue { NSLog("%@: %@", marca, estado) } } }

    override init() { super.init(); central = CBCentralManager(delegate: self, queue: .main) }

    func cuenta(_ todos: [(c: Int, chat: Chat)], charlas: [(de: String, a: String)], tokens: Int, plan: Plan?, modelos: [String: Int], claudeAbierto: Bool) {
        guard central.state == .poweredOn else {
            estado = central.state == .unauthorized ? "Allow Bluetooth in System Settings" : "Bluetooth is off"
            return
        }
        if !claudeAbierto {        // que no sea este programa quien tenga cogido el Kode
            if let k = kode { central.cancelPeripheralConnection(k); suelta() }
            estado = "Open the Claude app"
            return
        }
        guard let k = kode else {
            if let k = central.retrieveConnectedPeripherals(withServices: [Self.servicio]).first(where: { $0.name?.hasPrefix("Claude Kode") == true }) {
                kode = k; k.delegate = self; central.connect(k)
            } else { estado = "Waiting for your Kode" }
            return
        }
        guard rx != nil, cola.isEmpty, !enVuelo else { return }
        let quienes = Mensaje.caben(todos)
        for q in quienes where mandada[q.c] != q.chat.titulo {
            mandada[q.c] = q.chat.titulo
            cola.append(Mensaje.texto(q.c, "w", q.chat.titulo, letras: 60, cabe: k.maximumWriteValueLength(for: .withoutResponse)))
        }
        for q in quienes where contada[q.c] != q.chat.info {
            contada[q.c] = q.chat.info
            cola.append(Mensaje.texto(q.c, "i", q.chat.info, letras: 130, cabe: k.maximumWriteValueLength(for: .withoutResponse)))
        }
        let d = Mensaje.desglose(plan, modelos)
        if d != desglose { desglose = d; cola.append(d) }
        let m = Mensaje.quienes(quienes, charlas, tokens)
        if m != ultimo || Date().timeIntervalSince(tUltimo) >= 5 { ultimo = m; tUltimo = Date(); cola.append(m) }
        sigue()
    }

    private func sigue() {
        guard !enVuelo, let k = kode, let c = rx, !cola.isEmpty else { return }
        enVuelo = true
        k.writeValue(cola.removeFirst(), for: c, type: .withResponse)
    }

    private func suelta() { kode = nil; rx = nil; cola = []; enVuelo = false; mandada = [:]; contada = [:]; ultimo = Data(); desglose = Data() }

    func centralManagerDidUpdateState(_ c: CBCentralManager) { if c.state != .poweredOn { suelta() } }
    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) { p.discoverServices([Self.servicio]) }
    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) { suelta() }
    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) { suelta(); estado = "Waiting for your Kode" }
    func peripheral(_ p: CBPeripheral, didModifyServices s: [CBService]) { rx = nil; p.discoverServices([Self.servicio]) }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let s = p.services?.first(where: { $0.uuid == Self.servicio }) else { central.cancelPeripheralConnection(p); suelta(); return }
        p.discoverCharacteristics([Self.escribir], for: s)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        rx = s.characteristics?.first { $0.uuid == Self.escribir }
        if rx != nil { estado = "Connected to your Kode" }
    }
    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        enVuelo = false
        if let e = error {         // aún sin cifrar, o se está yendo: se repite todo en la siguiente vuelta
            estado = "Trying again: \(e.localizedDescription)"; cola = []; mandada = [:]; contada = [:]; ultimo = Data(); desglose = Data()
        } else { sigue() }
    }
}

/// Los mensajes de main/ka_elenco.h. Cada uno va entero en una escritura y empieza por 0x01.
enum Mensaje {
    static let vistos = 10     // KE_VISTOS

    /// Si hay más de los que caben: primero quien te necesita y quien trabaja, y luego los que acaban de parar. Sin cambiarlos de orden.
    static func caben(_ q: [(c: Int, chat: Chat)]) -> [(c: Int, chat: Chat)] {
        if q.count <= vistos { return q }
        func peso(_ c: Chat) -> Double { (c.estado == .pide ? 0 : c.estado == .trabaja ? 1e6 : 2e6) + c.parado }
        let si = Set(q.sorted { peso($0.chat) < peso($1.chat) }.prefix(vistos).map(\.c))
        return q.filter { si.contains($0.c) }
    }
    static func quienes(_ q: [(c: Int, chat: Chat)], _ charlas: [(de: String, a: String)], _ tokens: Int) -> Data {
        let de = Dictionary(uniqueKeysWithValues: q.map { ($0.chat.id, $0.c) })
        let h = charlas.compactMap { x in de[x.de].flatMap { a in de[x.a].map { [a, $0] } } }.prefix(3)
        let a = q.map { [$0.c, $0.chat.estado.rawValue, min(3, $0.chat.ayudantes), $0.chat.hace.rawValue] }
        return Data([1]) + (try! JSONSerialization.data(withJSONObject: ["a": a, "h": Array(h), "t": tokens] as [String: Any], options: [.sortedKeys]))
    }
    /// Lo que sale al tocar los tokens: cuánto queda del plan y en qué modelos se han ido los de hoy.
    static func desglose(_ p: Plan?, _ modelos: [String: Int]) -> Data {
        let total = max(1, modelos.values.reduce(0, +))
        var f: [[Any]] = p?.sesion.map { [["5 h", $0, "\($0)%"]] } ?? []
        for (k, n) in modelos.filter({ $0.value > 0 }).sorted(by: { ($1.value, $0.key) < ($0.value, $1.key) }).prefix(3) { f.append([k, max(1, n * 100 / total), corto(n)]) }
        return Data([1]) + (try! JSONSerialization.data(withJSONObject: ["u": p?.semana ?? -1, "r": String((p?.vuelve ?? "").prefix(30)), "f": f] as [String: Any], options: [.sortedKeys, .withoutEscapingSlashes]))
    }
    static func corto(_ n: Int) -> String { n < 1000 ? "\(n)" : n < 999_500 ? "\((n + 500) / 1000)K" : n >= 99_950_000 ? "\((n + 500_000) / 1_000_000)M" : String(format: "%.1fM", locale: Locale(identifier: "en_US_POSIX"), Double(n) / 1e6) }

    /// El título ("w") o en qué anda ("i"), recortado a lo que cabe en una escritura.
    static func texto(_ c: Int, _ cual: String, _ t: String, letras: Int, cabe: Int) -> Data {
        var t = String(t.prefix(letras))
        while true {
            let d = Data([1]) + (try! JSONSerialization.data(withJSONObject: ["c": c, cual: t] as [String: Any], options: [.sortedKeys, .withoutEscapingSlashes]))
            if d.count <= cabe || t.isEmpty { return d }
            t.removeLast()
        }
    }
}
