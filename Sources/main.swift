// SPDX-License-Identifier: GPL-3.0-or-later
// Le cuenta al Kode qué chats de Claude Code están trabajando y los tokens de hoy. Sin ventanas.
//   --mira [carpeta de usuario]   enseña una vez lo que contaría, sin Bluetooth ni guardar nada
import AppKit

let marca = Bundle.main.infoDictionary?["CFBundleName"] as? String ?? "Kode Agents"
let casa = FileManager.default.homeDirectoryForCurrentUser
let args = CommandLine.arguments

if args.contains("--prueba") { exit(prueba() ? 0 : 1) }
if let i = args.firstIndex(of: "--mira") {
    let r = Registro(casa: args.count > i + 1 ? URL(fileURLWithPath: args[i + 1]) : casa), t0 = Date()
    let chats = r.mira()
    print("tokens hoy: \(r.tokensHoy)  (\(String(format: "%.1f", Date().timeIntervalSince(t0))) s)")
    chats.forEach { print("  \($0.id.prefix(8))  \($0.estado) \($0.hace)  ayudantes \($0.ayudantes)  parado \(Int($0.parado)) s  \($0.titulo)\n            \($0.info)") }
    print("modelos: \(r.modelos)  plan: \(Plan.pregunta(casa: casa).map { "\($0)" } ?? "no se sabe")")
    r.charlas.forEach { print("  charla: \($0.de.prefix(8)) -> \($0.a.prefix(8))") }
    exit(0)
}

let app = NSApplication.shared
let registro = Registro(casa: casa)
let reparto = Reparto(fichero: casa.appendingPathComponent("Library/Application Support/\(marca)/cast.json"))
let radio = Radio()
let lectura = DispatchQueue(label: "registro", qos: .default)
var leyendo = false
var plan: Plan?, tPlan = Date.distantPast      // el último bueno, y cuándo
func miraPlan() {
    DispatchQueue.global(qos: .utility).async {
        let p = Plan.pregunta(casa: casa)
        DispatchQueue.main.async {
            if p != nil { plan = p; tPlan = Date() } else if Date().timeIntervalSince(tPlan) > 3600 { plan = nil }
        }
    }
}
miraPlan()
let relojPlan = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { _ in miraPlan() }
relojPlan.tolerance = 60
let reloj = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
    if leyendo { return }
    leyendo = true
    lectura.async {
        let q = reparto.reparte(registro.mira()), t = registro.tokensHoy, h = registro.charlas, mo = registro.modelos
        DispatchQueue.main.async {
            leyendo = false
            radio.cuenta(q, charlas: h, tokens: t, plan: plan, modelos: mo, claudeAbierto: !NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop").isEmpty)
        }
    }
}
reloj.tolerance = 0.3
#if MENU
let menu = Menu()
#else
app.setActivationPolicy(.prohibited)
#endif
app.run()
