// SPDX-License-Identifier: GPL-3.0-or-later
// En qué idioma va cada chat, para que su muñeco hable igual. Lo mira el propio Mac, sin salir a internet.
import Foundation
import NaturalLanguage

enum Idioma: String {
    case es, en

    static var delMac: Idioma { Locale.preferredLanguages.first?.hasPrefix("es") == true ? .es : .en }

    /// El de un texto con bastante que leer; nil si no se sabe.
    static func de(_ t: String) -> Idioma? {
        guard t.count >= 20, let l = seguro(t, [.spanish, .english, .french, .german, .italian, .portuguese], 0.6) else { return nil }
        return l == .spanish ? .es : .en
    }
    /// ¿Desentona @p t en un chat que va en este idioma?
    func desentona(_ t: String) -> Bool {
        guard t.split(separator: " ").count >= 2, let l = Self.seguro(t, [.spanish, .english], 0.75) else { return false }
        return (l == .spanish ? Idioma.es : .en) != self
    }
    private static func seguro(_ t: String, _ entre: [NLLanguage], _ min: Double) -> NLLanguage? {
        let r = NLLanguageRecognizer(); r.languageConstraints = entre; r.processString(t)
        return r.languageHypotheses(withMaximum: 1).first { $0.value >= min }?.key
    }
}
/// Lo mismo en los dos idiomas. Lo que ha escrito Claude va igual en ambos.
struct Frase {
    var es = "", en = ""
    init() {}
    init(_ es: String, _ en: String) { self.es = es; self.en = en }
    init(tal: String) { es = tal; en = tal }
    /// Vacía si es de Claude y está en otro idioma.
    func en(_ i: Idioma) -> String { es == en ? (i.desentona(es) ? "" : es) : (i == .es ? es : en) }
}
