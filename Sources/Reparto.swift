// SPDX-License-Identifier: GPL-3.0-or-later
// Qué personaje le toca a cada chat. Una vez dado no cambia; si se acaban, se recicla el del chat que lleva más tiempo sin trabajar.
import Foundation

final class Reparto {
    static let personajes = 32                     // KE_PERSONAJES en main/ka_elenco.h
    private struct Ficha: Codable { var c: Int; var visto: Double }
    private let fichero: URL
    private var de: [String: Ficha] = [:]
    private var orden: [String] = []               // los de ahora, por orden de llegada

    init(fichero: URL) {
        self.fichero = fichero
        if let d = try? Data(contentsOf: fichero), let x = try? JSONDecoder().decode([String: Ficha].self, from: d) { de = x.filter { (0..<Self.personajes).contains($0.value.c) } }
    }

    /// Los personajes de estos chats, en orden de llegada. Si hay más chats que personajes, los que no caben no salen.
    func reparte(_ chats: [Chat], ahora: Date = Date()) -> [(c: Int, chat: Chat)] {
        let t = ahora.timeIntervalSince1970
        let vivos = Dictionary(uniqueKeysWithValues: chats.map { ($0.id, $0) })
        var cambia = false
        orden.removeAll { vivos[$0] == nil }
        for c in chats where !orden.contains(c.id) { orden.append(c.id) }
        for id in orden {
            if de[id] == nil {
                if let c = libre(id) {
                    de[id] = Ficha(c: c, visto: t)
                } else if let viejo = de.filter({ vivos[$0.key] == nil }).min(by: { $0.value.visto < $1.value.visto }) {
                    de[viejo.key] = nil
                    de[id] = Ficha(c: viejo.value.c, visto: t)
                }
                cambia = true
            } else if t - de[id]!.visto > 60 {
                de[id]!.visto = t
                cambia = true
            }
        }
        if cambia { guarda() }
        return orden.compactMap { id in de[id].map { ($0.c, vivos[id]!) } }
    }

    /// Uno sin dueño. Se empieza por un sitio que depende del chat.
    private func libre(_ id: String) -> Int? {
        let h = Int(id.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 } % UInt32(Self.personajes)), usados = Set(de.values.map(\.c))
        return (0..<Self.personajes).map { (h + $0) % Self.personajes }.first { !usados.contains($0) }
    }

    private func guarda() {
        try? FileManager.default.createDirectory(at: fichero.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(de) { try? d.write(to: fichero, options: .atomic) }
    }
}
