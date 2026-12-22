// SPDX-License-Identifier: GPL-3.0-or-later
// Lee los registros que Claude Code deja en este Mac: quién está trabajando y cuántos tokens se han escrito hoy. Solo lee.
import Foundation

/// Cómo está un chat. Los números son los que entiende el Kode (KE_ en main/ka_elenco.h).
enum Estado: Int { case trabaja = 1, acaba = 2, pide = 3, siesta = 4 }
/// Qué tiene entre manos (KE_ en main/ka_elenco.h).
enum Hace: Int {
    case piensa = 0, escribe, martillo, web, lee, pinta, correo

    var palabra: Frase {
        [Frase("Pensando", "Thinking"), Frase("Escribiendo", "Writing"), Frase("Trabajando", "Working"), Frase("Mirando en internet", "Using the browser"),
         Frase("Leyendo", "Reading"), Frase("Dibujando", "Making visuals"), Frase("Con mensajes", "On messages")][rawValue]
    }

    /// Por la última herramienta que ha usado; nil si no dice nada nuevo.
    static func de(_ nombre: String, _ que: [String: Any]) -> Hace? {
        let n = nombre.lowercased(), f = (que["file_path"] as? String ?? "").lowercased() as NSString
        func hay(_ p: String...) -> Bool { p.contains { n.contains($0) } }
        if hay("askuserquestion", "exitplanmode", "update_plan", "wrap_up", "toolsearch", "todowrite") { return nil }
        if hay("gmail", "slack", "sendmessage", "send_message", "calendar", "_draft", "create_event") { return .correo }
        if ["edit", "write", "notebookedit", "multiedit"].contains(n) { return ["svg", "css", "html", "png", "xcassets"].contains(f.pathExtension) ? .pinta : .escribe }
        if hay("visualize", "imagen", "image", "canva", "figma", "davinci", "chart") { return .pinta }
        if hay("websearch", "webfetch", "browser", "chrome", "playwright", "fetch") { return .web }
        if ["read", "grep", "glob", "ls", "skill"].contains(n) || hay("search", "read", "list", "get_", "_ver_", "guide") { return .lee }
        if n == "agent" || n == "task" || n == "workflow" { return .piensa }
        return .martillo
    }
}
struct Chat: Equatable { let id: String; let titulo: String; var estado = Estado.trabaja; var ayudantes = 0; var hace = Hace.piensa; var parado: TimeInterval = 0; var info = "" }

final class Registro {
    private struct Fichero {
        var leido: UInt64 = 0
        var resto = Data()
        var ultimo = Date.distantPast      // la hora de lo último que pasó, la que pone el propio registro (la del fichero no es de fiar)
        var trabajando = false
        var pregunta = false               // ha lanzado una pregunta para ti y no hay respuesta
        var carpeta = ""
        var hace = Hace.piensa
        var herramienta = Date.distantPast  // cuándo la usó
        var enMarcha = false               // y aún no ha acabado
        var plan: [(que: String, como: String)] = []   // los pasos que ha apuntado, y cómo va cada uno
        var orden = Frase()                     // lo último que ha dicho que iba a hacer
        var duda = ""                      // lo que te ha preguntado
        var parada = Frase()                    // por qué se paró, si no acabó
        var dicho = ""                     // lo último que le has escrito tú, para saber el idioma
        var idioma: Idioma?
    }
    private let proyectos: URL, sesiones: URL
    private var ficheros: [String: Fichero] = [:]
    private var recientes: [URL] = []
    private var tokensDe: [String: Int] = [:]      // por id de mensaje: cada trozo de una respuesta repite la cuenta entera
    private var dia = Date.distantPast
    private struct Sesion { var cli = "", local = "", titulo = "", archivada = false, bloqueada = false, detalle = "", necesita = ""; var mandados: [(a: String, t: Double)] = [] }
    private var sesion: [String: (Date, Sesion)] = [:]     // por fichero, con su fecha: solo se relee el que cambia
    private var porCli: [String: Sesion] = [:]
    private var ultimasSesiones = Date.distantPast
    private(set) var charlas: [(de: String, a: String)] = []
    private var ultimaBusqueda = Date.distantPast
    private(set) var tokensHoy = 0
    private(set) var modelos: [String: Int] = [:]   // los de hoy, por familia: «Opus», «Sonnet»...

    static let callado: TimeInterval = 600         // una orden larga puede tardar esto en decir algo
    static let calladoAyudante: TimeInterval = 120
    static let duerme: TimeInterval = 600          // acabó hace un rato: se queda frito
    static let seVa: TimeInterval = 1800           // y si sigue sin moverse, se va a casa
    static let entreHerramientas: TimeInterval = 20   // si tarda más en coger otra, es que está pensando
    static let charla: Double = 45                 // lo que se cuenta un mensaje de un chat a otro

    private let deCasa: Idioma
    init(casa: URL, idioma: Idioma = .delMac) {
        deCasa = idioma
        proyectos = casa.appendingPathComponent(".claude/projects")
        sesiones = casa.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions")
    }

    /// Los chats que trabajan o han trabajado hace poco.
    func mira(ahora: Date = Date()) -> [Chat] {
        let hoy = Calendar.current.startOfDay(for: ahora)
        if hoy != dia {
            dia = hoy; marcas = [hoy, hoy.addingTimeInterval(86400)].map { "\"timestamp\":\"" + Self.hora.string(from: $0).prefix(10) }; tokensDe = [:]; tokensHoy = 0; modelos = [:]; ficheros = [:]; ultimaBusqueda = .distantPast
        }
        if ahora.timeIntervalSince(ultimaBusqueda) >= 10 { ultimaBusqueda = ahora; recientes = buscaRecientes(desde: hoy) }
        if ahora.timeIntervalSince(ultimasSesiones) >= 4 { ultimasSesiones = ahora; leeSesiones() }
        for u in recientes { autoreleasepool { lee(u) } }

        var ayudantes: [String: Int] = [:]
        for u in recientes {
            let p = u.pathComponents
            if let i = p.lastIndex(of: "subagents"), i > 0, let f = ficheros[u.path], f.trabajando, ahora.timeIntervalSince(f.ultimo) < Self.calladoAyudante {
                ayudantes[p[i - 1], default: 0] += 1
            }
        }
        var r: [Chat] = []
        for u in recientes where !u.pathComponents.contains("subagents") {
            guard let f = ficheros[u.path], f.ultimo > .distantPast else { continue }
            let id = u.deletingPathExtension().lastPathComponent, s = porCli[id], parado = max(0, ahora.timeIntervalSince(f.ultimo)), n = ayudantes[id] ?? 0
            var c = Chat(id: id, titulo: s.map(\.titulo).flatMap { $0.isEmpty ? nil : $0 } ?? (f.carpeta as NSString).lastPathComponent, ayudantes: n, hace: f.enMarcha || ahora.timeIntervalSince(f.herramienta) < Self.entreHerramientas ? f.hace : .piensa, parado: parado)
            if f.pregunta && parado < Self.seVa { c.estado = .pide }
            else if n > 0 || (f.trabajando && !f.pregunta && parado < Self.callado) { c.estado = .trabaja }
            else if parado >= Self.seVa || s?.archivada == true { continue }
            else if s?.bloqueada == true { c.estado = .pide }
            else { c.estado = parado < Self.duerme ? .acaba : .siesta }
            c.info = Self.info(c, f, s, f.idioma ?? deCasa)
            r.append(c)
        }
        let t = ahora.timeIntervalSince1970, cli = Dictionary(porCli.values.map { ($0.local, $0.cli) }, uniquingKeysWith: { a, _ in a })
        charlas = porCli.values.flatMap { s in s.mandados.filter { t - $0.t < Self.charla && t >= $0.t - 5 }.compactMap { m in cli[m.a].map { (s.cli, $0) } } }
        let uno = Dictionary(r.map { ($0.id, $0) }, uniquingKeysWith: { $0.parado <= $1.parado ? $0 : $1 })   // el mismo chat puede estar en dos carpetas
        return uno.values.sorted { $0.id < $1.id }
    }

    /// Una línea de qué se trae entre manos: lo que te pregunta, el paso en el que va o cómo acabó.
    private static func info(_ c: Chat, _ f: Fichero, _ s: Sesion?, _ i: Idioma) -> String {
        func primero(_ t: String?...) -> String { t.compactMap { $0 }.first { !$0.isEmpty } ?? "" }
        func suyo(_ t: String?) -> String { Frase(tal: t ?? "").en(i) }      // lo que resume la app de Claude a veces viene en inglés
        let min = Int(c.parado / 60), n = c.ayudantes
        let hace = min < 1 ? Frase("Acaba de terminar", "Just finished") : Frase("Terminó hace \(min) min", "Finished \(min) min ago")
        switch c.estado {
        case .pide:
            let espera = Frase("Esperando tu respuesta", "Waiting for your answer").en(i)
            return f.pregunta ? primero(f.duda, espera) : primero(suyo(s?.necesita), f.duda, suyo(s?.detalle), espera)
        case .trabaja:
            let paso = suyo(f.plan.first { $0.como == "in_progress" }?.que)
            return f.trabajando ? primero(paso, f.orden.en(i), c.hace.palabra.en(i))
                : primero(f.duda, paso, (n == 1 ? Frase("Esperando a su ayudante", "Waiting for 1 helper") : Frase("Esperando a \(n) ayudantes", "Waiting for \(n) helpers")).en(i))
        case .acaba, .siesta:
            return primero(f.duda, f.parada.en(i), f.trabajando ? Frase("Sin noticias desde hace \(min) min", "No news for \(min) min").en(i) : suyo(s?.detalle), hace.en(i))
        }
    }

    private func buscaRecientes(desde: Date) -> [URL] {
        let claves: [URLResourceKey] = [.contentModificationDateKey]
        guard let e = FileManager.default.enumerator(at: proyectos, includingPropertiesForKeys: claves, options: [.skipsHiddenFiles]) else { return [] }
        var r: [URL] = []
        for case let u as URL in e where u.pathExtension == "jsonl" {
            if let m = try? u.resourceValues(forKeys: Set(claves)).contentModificationDate, m >= desde { r.append(u) }
        }
        return r
    }

    /// Lo que apunta la app de Claude de cada chat: el título, si está archivado, si espera algo de ti y a quién ha escrito.
    private func leeSesiones() {
        let clave: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let e = FileManager.default.enumerator(at: sesiones, includingPropertiesForKeys: Array(clave)) else { return }
        var nuevo: [String: (Date, Sesion)] = [:]
        for case let u as URL in e where u.lastPathComponent.hasPrefix("local_") && u.pathExtension == "json" {
            guard let m = try? u.resourceValues(forKeys: clave).contentModificationDate else { continue }
            if let ya = sesion[u.path], ya.0 == m { nuevo[u.path] = ya; continue }
            autoreleasepool {
                guard let d = try? Data(contentsOf: u), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let cli = j["cliSessionId"] as? String else { return }
                var s = Sesion(cli: cli, local: j["sessionId"] as? String ?? "", titulo: j["title"] as? String ?? "", archivada: j["isArchived"] as? Bool ?? false)
                if let p = j["postTurnSummary"] as? [String: Any], j["postTurnSummaryFor"] as? String == j["lastAssistantUuid"] as? String {
                    s.bloqueada = p["status_category"] as? String == "blocked"
                    s.detalle = p["status_detail"] as? String ?? ""; s.necesita = p["needs_action"] as? String ?? ""
                }
                s.mandados = (j["peerReceipts"] as? [[String: Any]] ?? []).suffix(5).compactMap { r in
                    guard let a = r["targetSessionId"] as? String, let t = r["sentAt"] as? Double else { return nil }
                    return (a, t / 1000)
                }
                nuevo[u.path] = (m, s)
            }
        }
        sesion = nuevo
        porCli = Dictionary(nuevo.values.map { ($0.1.cli, $0.1) }, uniquingKeysWith: { a, _ in a })
    }

    private func lee(_ u: URL) {
        var f = ficheros[u.path] ?? Fichero()
        guard let h = try? FileHandle(forReadingFrom: u) else { return }
        defer { try? h.close() }
        guard let fin = try? h.seekToEnd() else { return }
        if fin < f.leido { f = Fichero() }         // lo han reescrito
        guard fin > f.leido, (try? h.seek(toOffset: f.leido)) != nil else { ficheros[u.path] = f; return }
        while let d = try? h.read(upToCount: 4 << 20), !d.isEmpty {
            f.leido += UInt64(d.count)
            f.resto.append(d)
            let bloque = f.resto
            var desde = 0
            bloque.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                guard let base = b.baseAddress else { return }
                var ultima: (Int, Int)?
                while desde < b.count, let n = memchr(base + desde, 10, b.count - desde) {
                    let largo = UnsafeRawPointer(n) - (base + desde)
                    let q = Self.interesa(base + desde, largo)
                    if q == .cuenta && esDeHoy(base + desde, largo) {
                        autoreleasepool { linea(Data(bytes: base + desde, count: largo), &f) }
                        ultima = nil                // ya está leída: dos veces, el plan avanzaría dos pasos
                    } else if q != .nada { ultima = (desde, largo) }
                    desde += largo + 1
                }
                if let (o, l) = ultima { autoreleasepool { linea(Data(bytes: base + o, count: l), &f) } }
            }
            f.resto = Data(bloque.dropFirst(desde))
        }
        ficheros[u.path] = f
    }

    /// Antes de descifrar una línea (las hay de megas): ¿lleva tokens, dice si trabaja, o nada?
    private enum Interes { case nada, estado, cuenta }
    private static func interesa(_ p: UnsafeRawPointer, _ n: Int) -> Interes {
        if memmem(p, n, "\"type\":\"assistant\"", 18) != nil { return .cuenta }
        if memmem(p, n, "\"origin\":{\"kind\":\"human\"", 24) != nil { return .cuenta }
        return memmem(p, n, "\"type\":\"user\"", 13) != nil && memmem(p, n, "\"isMeta\":true", 13) == nil ? .estado : .nada
    }
    /// A ojo, por la fecha escrita (en UTC, así que valen dos días); linea() lo mira bien.
    private func esDeHoy(_ p: UnsafeRawPointer, _ n: Int) -> Bool {
        marcas.contains { memmem(p, n, $0, $0.utf8.count) != nil }
    }
    private var marcas: [String] = []

    private static let hora: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()

    private func linea(_ d: Data, _ f: inout Fichero) {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let tipo = j["type"] as? String,
              tipo == "user" || tipo == "assistant", let m = j["message"] as? [String: Any],
              let ts = j["timestamp"] as? String, let t = Self.hora.date(from: ts) else { return }
        if let c = j["cwd"] as? String { f.carpeta = c }
        if tipo == "assistant" {
            if t >= dia, let id = m["id"] as? String, let uso = m["usage"] as? [String: Any], let n = uso["output_tokens"] as? Int {
                let antes = tokensDe[id] ?? 0
                if n > antes { tokensDe[id] = n; tokensHoy += n - antes; modelos[Self.familia(m["model"] as? String ?? ""), default: 0] += n - antes }
            }
            let fin = m["stop_reason"] as? String
            f.trabajando = !(fin == "end_turn" || fin == "stop_sequence" || fin == "refusal")
            for h in m["content"] as? [[String: Any]] ?? [] where h["type"] as? String == "tool_use" {
                Self.apunta(h["name"] as? String ?? "", h["input"] as? [String: Any] ?? [:], &f)
                if let q = Hace.de(h["name"] as? String ?? "", h["input"] as? [String: Any] ?? [:]) { f.hace = q; f.herramienta = t; f.enMarcha = true }
            }
            if !f.trabajando {
                f.enMarcha = false; f.orden = Frase()
                f.parada = j["isApiErrorMessage"] as? Bool == true ? Frase("Se paró por un error", "Stopped by an error") : Frase()
            }
            f.pregunta = (m["content"] as? [[String: Any]])?.contains { ["AskUserQuestion", "ExitPlanMode"].contains($0["name"] as? String ?? "") } ?? false
        } else if j["isMeta"] as? Bool != true {
            if let c = m["content"] as? String, c.hasPrefix("<command-name>") || c.hasPrefix("<local-command-") { return }   // un /model no es un encargo
            f.trabajando = !Self.interrumpido(m["content"])
            f.parada = f.trabajando ? Frase() : Frase("Lo paraste tú", "You stopped it")
            if f.pregunta { f.duda = "" }              // contestada
            if !f.trabajando { f.plan = []; f.orden = Frase() }   // la has parado: el siguiente encargo es otro
            f.pregunta = false
            f.enMarcha = false
            let deHerramienta = (m["content"] as? [[String: Any]])?.contains { $0["type"] as? String == "tool_result" } ?? false
            if !deHerramienta && (j["origin"] as? [String: Any])?["kind"] as? String != "task-notification" {
                f.duda = ""; f.plan = []; f.orden = Frase()
                if f.trabajando && j["isCompactSummary"] as? Bool != true { Self.oye(m["content"], &f) }
            }
            f.herramienta = deHerramienta ? max(f.herramienta, t) : .distantPast   // lo has escrito tú: a pensarlo
        }
        f.ultimo = max(f.ultimo, t)
    }

    /// Aprende el idioma de lo que le escribes; lo pegado entre <etiquetas> no cuenta.
    private static func oye(_ c: Any?, _ f: inout Fichero) {
        let t = [c as? String].compactMap { $0 } + ((c as? [[String: Any]])?.compactMap { $0["text"] as? String } ?? [])
        for x in t where !x.hasPrefix("<") {
            let u = String(x.prefix(300))
            f.dicho = String((f.dicho + " " + u).suffix(600))
            f.idioma = (u.count >= 40 ? Idioma.de(u) : nil) ?? Idioma.de(f.dicho.trimmingCharacters(in: .whitespacesAndNewlines)) ?? f.idioma
        }
    }

    /// De las herramientas con las que Claude cuenta lo que hace: el plan, la pregunta del final y la frase con la que explica cada orden.
    private static func apunta(_ nombre: String, _ que: [String: Any], _ f: inout Fichero) {
        let n = nombre.components(separatedBy: "__").last ?? nombre
        if n == "wrap_up" { f.duda = que["ask"] as? String ?? ""; f.plan = []; return }
        if f.pregunta { f.duda = "" }
        switch n {
        case "AskUserQuestion": f.duda = (que["questions"] as? [[String: Any]])?.first?["question"] as? String ?? ""
        case "ExitPlanMode": f.duda = Frase("El plan espera tu visto bueno", "The plan is ready for your OK").en(f.idioma ?? .delMac)
        case "update_plan", "TodoWrite":
            if let i = (que["items"] ?? que["todos"]) as? [[String: Any]] { f.plan = i.map { ($0["content"] as? String ?? "", $0["status"] as? String ?? "") } }
            func pasa(_ de: String, _ a: String) { if let k = f.plan.firstIndex(where: { $0.como == de }) { f.plan[k].como = a } }
            if que["advance"] as? Bool == true { pasa("in_progress", "completed"); pasa("pending", "in_progress") }
            for k in que["done"] as? [Int] ?? [] where f.plan.indices.contains(k - 1) { f.plan[k - 1].como = "completed" }
            if let k = que["start"] as? Int, f.plan.indices.contains(k - 1) { pasa("in_progress", "completed"); f.plan[k - 1].como = "in_progress" }
        default:
            if let d = que["description"] as? String, !d.isEmpty { f.orden = Frase(tal: d) }
            else if let p = que["file_path"] as? String {
                let q = p as NSString, u = q.lastPathComponent
                f.orden = ["png", "jpg", "jpeg", "webp", "gif"].contains(q.pathExtension.lowercased()) ? Frase("Mirando una imagen", "Looking at an image")
                    : n == "Read" ? Frase("Leyendo " + u, "Reading " + u) : Frase("Editando " + u, "Editing " + u)
            }
            else if let q = que["query"] as? String, n == "WebSearch" { f.orden = Frase("Buscando: " + q, "Searching: " + q) }
            else if Hace.de(nombre, que) != nil { f.orden = Frase(tal: que["action_summary"] as? String ?? que["summary"] as? String ?? "") }
        }
    }

    /// «claude-opus-5-6» -> «Opus»
    static func familia(_ m: String) -> String { ["Opus", "Sonnet", "Haiku", "Fable"].first { m.lowercased().contains($0.lowercased()) } ?? "Other" }

    /// Al pulsar Stop queda escrito «[Request interrupted by user]».
    private static func interrumpido(_ c: Any?) -> Bool {
        let marca = "[Request interrupted"
        if let s = c as? String { return s.hasPrefix(marca) }
        return (c as? [[String: Any]])?.contains { ($0["text"] as? String)?.hasPrefix(marca) == true } ?? false
    }
}
