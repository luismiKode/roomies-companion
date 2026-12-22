// SPDX-License-Identifier: GPL-3.0-or-later
// Cuánto queda del plan. Se lo pregunta al propio Claude Code (`claude -p /usage`), que lo contesta sin gastar tokens; aquí no se toca ninguna clave.
import Foundation

struct Plan: Equatable {
    var semana: Int?, sesion: Int?     // lo que queda, en %
    var vuelve = ""

    /// «Current week (all models): 10% used · day 7 of 7 · resets Dec 23 at 5pm (Europe/Madrid)»
    static func lee(_ t: String) -> Plan? {
        var p = Plan()
        for l in t.split(separator: "\n") {
            guard let m = l.firstMatch(of: /^Current (session|week \(all models\)): (\d+)% used/), let usado = Int(m.2) else { continue }
            let queda = max(0, 100 - usado), r = l.firstMatch(of: /resets ([^(]+)/).map { $0.1.trimmingCharacters(in: .whitespaces) } ?? ""
            if m.1 == "session" { p.sesion = queda } else { p.semana = queda; p.vuelve = r.isEmpty ? "" : "Resets " + r }
        }
        return p.semana == nil && p.sesion == nil ? nil : p
    }

    /// Tarda unos segundos. nil si no hay `claude` o no contesta.
    static func pregunta(casa: URL) -> Plan? {
        guard let claude = [".local/bin/claude", ".claude/local/claude"].map({ casa.appendingPathComponent($0) }).first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else { return nil }
        let p = Process(), sale = Pipe()
        p.executableURL = claude
        p.arguments = ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", ""]
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        p.standardInput = FileHandle.nullDevice; p.standardOutput = sale; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + 45) { if p.isRunning { p.terminate() } }
        let d = sale.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any]).flatMap { $0["result"] as? String }.flatMap(lee)
    }
}
