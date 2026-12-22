// SPDX-License-Identifier: GPL-3.0-or-later
// --prueba: con una carpeta de usuario inventada.
import Foundation

func prueba() -> Bool {
    var n = 0, mal = 0
    func ok(_ c: Bool, _ q: String) { n += 1; if !c { mal += 1; print("MAL", q) } }
    let fm = FileManager.default, casa = fm.temporaryDirectory.appendingPathComponent("kode-agents-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: casa) }
    let p = casa.appendingPathComponent(".claude/projects/x"), s = casa.appendingPathComponent("Library/Application Support/Claude/claude-code-sessions/a")
    try! fm.createDirectory(at: p.appendingPathComponent("uno/subagents"), withIntermediateDirectories: true)
    try! fm.createDirectory(at: s, withIntermediateDirectories: true)
    let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    // a mediodía de hoy, para que ninguna hora caiga en ayer
    let ahora = Calendar.current.startOfDay(for: Date()).addingTimeInterval(43200)
    func claude(_ id: String, _ tk: Int, _ fin: String?, _ hace: Double) -> String {
        "{\"type\":\"assistant\",\"cwd\":\"/a/Mi carpeta\",\"timestamp\":\"\(f.string(from: ahora - hace))\",\"message\":{\"id\":\"\(id)\",\"stop_reason\":\(fin.map { "\"\($0)\"" } ?? "null"),\"usage\":{\"output_tokens\":\(tk)}}}\n"
    }
    func yo(_ t: String, _ hace: Double) -> String { "{\"type\":\"user\",\"origin\":{\"kind\":\"human\"},\"cwd\":\"/a/Mi carpeta\",\"timestamp\":\"\(f.string(from: ahora - hace))\",\"message\":{\"content\":\"\(t)\"}}\n" }
    func pon(_ q: String, _ t: String) { try! t.write(to: p.appendingPathComponent(q), atomically: true, encoding: .utf8) }
    func suma(_ q: String, _ t: String) { let h = try! FileHandle(forWritingTo: p.appendingPathComponent(q)); h.seekToEndOfFile(); h.write(Data(t.utf8)); try! h.close() }
    func ses(_ n: String, _ mas: String) {
        try! "{\"cliSessionId\":\"\(n)\",\"sessionId\":\"local_\(n)\"\(mas)}".write(to: s.appendingPathComponent("local_\(n).json"), atomically: true, encoding: .utf8)
    }
    func est(_ c: [Chat]) -> [String: Estado] { Dictionary(uniqueKeysWithValues: c.map { ($0.id, $0.estado) }) }
    ses("uno", ",\"title\":\"Producción\"")

    pon("uno.jsonl", claude("viejo", 9999, "end_turn", 90000) + yo("hola", 60) + claude("m1", 10, "tool_use", 50) + claude("m1", 25, "tool_use", 49))
    pon("dos.jsonl", yo("hola", 60) + claude("m2", 100, "end_turn", 30) + claude("m1", 25, "tool_use", 49).replacingOccurrences(of: "tool_use", with: "end_turn"))
    pon("tres.jsonl", yo("hola", 5000) + claude("m3", 1, "tool_use", 4000))
    pon("cuatro.jsonl", claude("m4", 1, "tool_use", 20) + yo("[Request interrupted by user]", 10))
    let r = Registro(casa: casa)
    var c = r.mira(ahora: ahora)
    ok(est(c) == ["uno": .trabaja, "dos": .acaba, "cuatro": .acaba] && c.last?.titulo == "Producción", "quién está: \(c)")
    ok(r.tokensHoy == 127, "tokens \(r.tokensHoy)")
    suma("uno.jsonl", String(claude("m5", 7, "end_turn", 5).dropLast(20)))
    c = r.mira(ahora: ahora + 2); ok(est(c)["uno"] == .trabaja && r.tokensHoy == 127, "una línea a medias no cuenta")
    suma("uno.jsonl", String(claude("m5", 7, "end_turn", 5).suffix(20)))
    c = r.mira(ahora: ahora + 4); ok(est(c)["uno"] == .acaba && r.tokensHoy == 134, "al completarse, acaba")
    suma("dos.jsonl", yo("sigue", 0)); c = r.mira(ahora: ahora + 6); ok(c.first { $0.id == "dos" }?.titulo == "Mi carpeta" && est(c)["dos"] == .trabaja, "sin título, su carpeta")
    pon("uno/subagents/agent-1.jsonl", claude("m6", 3, "tool_use", 1))
    c = r.mira(ahora: ahora + 20); ok(est(c)["uno"] == .trabaja && c.last?.ayudantes == 1 && r.tokensHoy == 137, "sus agentes trabajan para él")
    ses("dos", ",\"title\":\"Dos\",\"peerReceipts\":[{\"targetSessionId\":\"local_uno\",\"sentAt\":\((ahora.timeIntervalSince1970 + 25) * 1000)}]")
    _ = r.mira(ahora: ahora + 30); ok(r.charlas.count == 1 && r.charlas[0].de == "dos" && r.charlas[0].a == "uno", "dos le escribe a uno")
    c = r.mira(ahora: ahora + 90); ok(r.charlas.isEmpty, "y acaban de hablar")
    func usa(_ h: String, _ f: String, _ hace: Double) -> String { claude("h\(h)\(hace)", 0, "tool_use", hace).replacingOccurrences(of: "\"usage\"", with: "\"content\":[{\"type\":\"tool_use\",\"name\":\"\(h)\",\"input\":{\"file_path\":\"\(f)\"}}],\"usage\"") }
    func hace(_ h: String, _ f: String = "") -> Hace? { Hace.de(h, ["file_path": f]) }
    ok(hace("Edit", "/a/b.c") == .escribe && hace("Write", "/a/b.svg") == .pinta && hace("Bash") == .martillo && hace("WebSearch") == .web && hace("mcp__claude-in-chrome__navigate") == .web, "herramientas")
    ok(hace("Read") == .lee && hace("mcp__studio__contenido_ver_pieza") == .lee && hace("SendMessage") == .correo && hace("mcp__visualize__show_widget") == .pinta && hace("Agent") == .piensa && hace("mcp__ccd_turn__update_plan") == nil, "más herramientas")
    pon("cinco.jsonl", yo("haz", -99) + usa("Edit", "/a/b.c", -100))
    func cinco(_ t: Double) -> Hace? { r.mira(ahora: ahora + t).first { $0.id == "cinco" }?.hace }
    ok(cinco(101) == .escribe && cinco(200) == .escribe, "mientras dura, sigue con ella")
    suma("cinco.jsonl", yo("x", -201).replacingOccurrences(of: "\"x\"", with: "[{\"type\":\"tool_result\"}]")); ok(cinco(210) == .escribe && cinco(230) == .piensa, "y si tarda en coger otra, piensa")
    suma("cinco.jsonl", usa("Bash", "", -231) + yo("otra cosa", -232)); ok(cinco(233) == .piensa, "le has escrito: lo piensa")
    try! fm.removeItem(at: p.appendingPathComponent("cinco.jsonl"))
    ses("cuatro", ",\"title\":\"C\",\"postTurnSummary\":{\"status_category\":\"blocked\"},\"postTurnSummaryFor\":\"u\",\"lastAssistantUuid\":\"u\"")
    c = r.mira(ahora: ahora + 700); ok(est(c) == ["uno": .siesta, "dos": .siesta, "cuatro": .pide], "a los diez minutos se duermen: \(est(c))")
    ses("uno", ",\"isArchived\":true"); c = r.mira(ahora: ahora + 710); ok(est(c)["uno"] == nil, "archivado, fuera")
    suma("dos.jsonl", claude("m7", 1, "tool_use", -720).replacingOccurrences(of: "\"usage\"", with: "\"content\":[{\"type\":\"tool_use\",\"name\":\"AskUserQuestion\"}],\"usage\""))
    c = r.mira(ahora: ahora + 730); ok(est(c)["dos"] == .pide, "te pregunta algo")
    c = r.mira(ahora: ahora + 3000); ok(c.isEmpty, "a la media hora se van")
    c = r.mira(ahora: ahora + 86400); ok(c.isEmpty && r.tokensHoy == 0, "otro día, a cero")

    // en qué anda cada uno
    func her(_ h: String, _ entra: String, _ t: Double, _ fin: String = "tool_use") -> String { claude("i\(t)", 0, fin, -t).replacingOccurrences(of: "\"usage\"", with: "\"content\":[{\"type\":\"tool_use\",\"name\":\"\(h)\",\"input\":\(entra)}],\"usage\"") }
    let r2 = Registro(casa: casa, idioma: .en); func info(_ t: Double) -> String? { r2.mira(ahora: ahora + t).first { $0.id == "seis" }?.info }
    pon("seis.jsonl", yo("haz", 0)); ok(info(1) == "Thinking", "recién pedido")
    suma("seis.jsonl", her("Bash", "{\"description\":\"Run the tests\"}", 2)); ok(info(3) == "Run the tests", "lo último que ha dicho")
    suma("seis.jsonl", her("mcp__ccd_turn__update_plan", "{\"items\":[{\"content\":\"Uno\",\"status\":\"in_progress\"},{\"content\":\"Dos\",\"status\":\"pending\"},{\"content\":\"Tres\",\"status\":\"pending\"}]}", 4)); ok(info(5) == "Uno", "el paso")
    suma("seis.jsonl", her("mcp__ccd_turn__update_plan", "{\"advance\":true}", 6) + her("Read", "{\"file_path\":\"/a/b.c\"}", 7)); ok(info(8) == "Dos", "avanza, y manda el paso")
    pon("siete.jsonl", yo("haz", 0) + her("TodoWrite", "{\"todos\":[{\"content\":\"A\",\"status\":\"in_progress\"},{\"content\":\"B\",\"status\":\"pending\"},{\"content\":\"C\",\"status\":\"pending\"}]}", 1))
    func siete(_ t: Double) -> String? { r2.mira(ahora: ahora + t).first { $0.id == "siete" }?.info }
    ok(siete(12) == "A", "otro plan"); suma("siete.jsonl", her("mcp__ccd_turn__update_plan", "{\"advance\":true}", 13)); ok(siete(14) == "B" && siete(15) == "B", "avanza uno, aunque sea lo último escrito")
    suma("siete.jsonl", yo("[Request interrupted by user]", -16) + yo("otra cosa", -17)); ok(siete(18) == "Thinking" || siete(18) == "B", "parado")
    suma("siete.jsonl", yo("[Request interrupted by user]", -19)); _ = siete(20); suma("siete.jsonl", yo("otra", -21)); ok(siete(22) == "Thinking", "tras parar, el paso viejo no vuelve")
    suma("siete.jsonl", her("AskUserQuestion", "{\"questions\":[{\"question\":\"¿Sí?\"}]}", 23)); ok(siete(24) == "¿Sí?", "pregunta")
    suma("siete.jsonl", yo("x", -25).replacingOccurrences(of: "\"x\"", with: "[{\"type\":\"tool_result\"}]")); _ = siete(26); suma("siete.jsonl", claude("sf", 0, "end_turn", -27)); ok(siete(28) == "Just finished", "contestada, no vuelve al acabar")
    try! fm.createDirectory(at: casa.appendingPathComponent(".claude/projects/y"), withIntermediateDirectories: true); try! fm.copyItem(at: p.appendingPathComponent("siete.jsonl"), to: casa.appendingPathComponent(".claude/projects/y/siete.jsonl"))
    ok(r2.mira(ahora: ahora + 40).filter { $0.id == "siete" }.count == 1, "en dos carpetas, uno solo")
    try! fm.removeItem(at: p.appendingPathComponent("siete.jsonl")); try! fm.removeItem(at: casa.appendingPathComponent(".claude/projects/y"))
    suma("seis.jsonl", her("mcp__ccd_turn__update_plan", "{\"done\":[2],\"start\":3}", 9)); ok(info(10) == "Tres", "salta a otro")
    suma("seis.jsonl", her("AskUserQuestion", "{\"questions\":[{\"question\":\"¿Rojo o azul?\"}]}", 11)); ok(info(12) == "¿Rojo o azul?", "la pregunta")
    suma("seis.jsonl", yo("x", -13).replacingOccurrences(of: "\"x\"", with: "[{\"type\":\"tool_result\"}]")); ok(info(14) == "Tres", "contestada, sigue")
    suma("seis.jsonl", her("mcp__ccd_turn__wrap_up", "{\"ask\":\"¿Lo subo?\"}", 15) + claude("fin1", 0, "end_turn", -16) + claude("fin1", 0, "end_turn", -16)); ok(info(17) == "¿Lo subo?", "la pregunta del final")
    suma("seis.jsonl", yo("no", -18) + claude("fin2", 0, "end_turn", -19)); ok(info(20) == "Just finished" && info(200) == "Finished 3 min ago", "acaba sin preguntar")
    ses("seis", ",\"title\":\"S\",\"postTurnSummary\":{\"status_category\":\"blocked\",\"status_detail\":\"d\",\"needs_action\":\"Check the PR\"},\"postTurnSummaryFor\":\"u\",\"lastAssistantUuid\":\"u\""); ok(info(210) == "Check the PR", "lo que necesita")
    ses("seis", ",\"title\":\"S\",\"postTurnSummary\":{\"status_category\":\"completed\",\"status_detail\":\"Subido\"},\"postTurnSummaryFor\":\"u\",\"lastAssistantUuid\":\"u\""); ok(info(220) == "Subido", "cómo acabó")
    // cada uno, en el idioma de su chat
    func ocho(_ t: Double) -> String? { r2.mira(ahora: ahora + t).first { $0.id == "ocho" }?.info }
    pon("ocho.jsonl", yo("Oye, mira a ver por qué no funciona la aplicación del Kode", -300)); ok(ocho(301) == "Pensando", "en español: \(ocho(301) ?? "")")
    suma("ocho.jsonl", her("Bash", "{\"description\":\"Check the current state of the build and run all the tests\"}", 302)); ok(ocho(303) == "Trabajando", "lo que Claude apunta en inglés no sale: \(ocho(303) ?? "")")
    suma("ocho.jsonl", her("Bash", "{\"description\":\"Mirar por qué no arranca\"}", 304)); ok(ocho(305) == "Mirar por qué no arranca", "en español, sí")
    suma("ocho.jsonl", her("Read", "{\"file_path\":\"/a/main.c\"}", 306)); ok(ocho(307) == "Leyendo main.c", "leyendo")
    suma("ocho.jsonl", claude("oc", 0, "end_turn", -308)); ok(ocho(309) == "Acaba de terminar" && ocho(500) == "Terminó hace 3 min", "acaba")
    ses("ocho", ",\"title\":\"O\",\"postTurnSummary\":{\"status_category\":\"completed\",\"status_detail\":\"Fixed the build and pushed the new version to the store\"},\"postTurnSummaryFor\":\"u\",\"lastAssistantUuid\":\"u\""); ok(ocho(510) == "Terminó hace 3 min", "el resumen en inglés no sale: \(ocho(510) ?? "")")
    suma("ocho.jsonl", yo("Please look at the whole project again and tell me what is wrong with the current build and with the tests", -511)); suma("ocho.jsonl", yo("I would like you to answer everything in English from now on, thanks", -512)); ok(ocho(513) == "Thinking", "y si cambias de idioma, él también: \(ocho(513) ?? "")")
    try! fm.removeItem(at: p.appendingPathComponent("ocho.jsonl"))
    let larga = Mensaje.texto(31, "i", String(repeating: "¿ñ\"", count: 90), letras: 130, cabe: 180)
    ok(larga.count <= 180 && (try? JSONSerialization.jsonObject(with: larga.dropFirst())) != nil, "larga")

    let uso = "You are using your subscription\n\nCurrent session: 35% used · resets 3pm (Europe/Madrid)\nCurrent week (all models): 10% used · day 7 of 7 · resets Dec 23 at 5pm (Europe/Madrid)\nCurrent week (Fable): 0% used · resets Dec 23 at 5pm (Europe/Madrid)\n  92%  Start fresh"
    ok(Plan.lee(uso) == Plan(semana: 90, sesion: 65, vuelve: "Resets Dec 23 at 5pm"), "el plan: \(String(describing: Plan.lee(uso)))")
    ok(Plan.lee("Not logged in") == nil, "sin plan")
    let dg = Mensaje.desglose(Plan.lee(uso), ["Opus": 4_900_000, "Sonnet": 500_400, "Haiku": 12, "Other": 0])
    ok(String(decoding: dg.dropFirst(), as: UTF8.self) == "{\"f\":[[\"5 h\",65,\"65%\"],[\"Opus\",90,\"4.9M\"],[\"Sonnet\",9,\"500K\"],[\"Haiku\",1,\"12\"]],\"r\":\"Resets Dec 23 at 5pm\",\"u\":90}", "desglose: \(String(decoding: dg, as: UTF8.self))")
    ok(Registro.familia("claude-opus-5-6") == "Opus" && Registro.familia("raro") == "Other" && Mensaje.corto(999_600) == "1.0M", "modelos")

    let rf = casa.appendingPathComponent("cast.json"), a = Reparto(fichero: rf)
    let ch = (0..<45).map { Chat(id: "chat\($0)", titulo: "t") }
    let q = a.reparte(Array(ch[0..<32]), ahora: ahora)
    ok(Set(q.map(\.c)).count == 32, "todos distintos")
    let b = Reparto(fichero: rf)
    ok(b.reparte([ch[3]], ahora: ahora + 100).first?.c == q[3].c, "el mismo después de reiniciar")
    for i in 0..<32 where i != 7 { _ = b.reparte([ch[i]], ahora: ahora + 200) }
    ok(b.reparte([ch[40]], ahora: ahora + 300).first?.c == q[7].c, "se recicla el más olvidado")
    ok(b.reparte([ch[3], ch[40]], ahora: ahora + 400).map(\.chat.id) == ["chat40", "chat3"], "por orden de llegada")
    ok(b.reparte(ch, ahora: ahora + 500).count == 32, "más chats que personajes")
    for t in ["My app", "Producción «2» \"x\" \\ \n", String(repeating: "ñ", count: 300), "🚀🚀"] {
        let d = Mensaje.texto(19, "w", t, letras: 60, cabe: 100)
        ok(d.count <= 100 && d.first == 1 && (try? JSONSerialization.jsonObject(with: d.dropFirst())) != nil, "título \(t.prefix(12))")
    }
    let dos = [(c: 7, chat: Chat(id: "x", titulo: "", ayudantes: 9, hace: .web)), (c: 3, chat: Chat(id: "y", titulo: "", estado: .pide))]
    ok(Mensaje.quienes(dos, [(de: "y", a: "x"), (de: "y", a: "nadie")], 12) == Data([1]) + Data("{\"a\":[[7,1,3,3],[3,3,0,0]],\"h\":[[3,7]],\"t\":12}".utf8), "quiénes")
    let doce = (0..<12).map { (c: $0, chat: Chat(id: "\($0)", titulo: "", estado: $0 % 2 == 0 ? .trabaja : .acaba, parado: Double($0))) }
    ok(Mensaje.caben(doce).map(\.c) == [0, 1, 2, 3, 4, 5, 6, 7, 8, 10] && Mensaje.quienes(Mensaje.caben(doce), [], 99_999_999).count < 180, "los que caben")
    let llena = (0..<20).map { (c: $0, chat: Chat(id: "\($0)", titulo: "", estado: $0 == 19 ? .pide : .trabaja, parado: Double($0))) }
    ok(Mensaje.caben(llena).map(\.c) == [0, 1, 2, 3, 4, 5, 6, 7, 8, 19], "con la casa llena, el que te pregunta entra")
    print("\(n) comprobaciones, \(mal) mal")
    return mal == 0
}
