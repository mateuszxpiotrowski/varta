import AppKit
import SwiftUI
import IOKit.ps
import Carbon.HIToolbox
import ServiceManagement
import ApplicationServices
import Network
import QuartzCore
import CoreAudio
import Combine
import UniformTypeIdentifiers
import ScreenCaptureKit

// MARK: - Wyszukiwanie: normalizacja tekstu

private let searchLocale = Locale(identifier: "pl_PL")

/// "Zdjęcia" -> "zdjecia", "Łódź" -> "lodz"
func normalize(_ s: String) -> String {
    let folded = s.lowercased()
        .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: searchLocale)
    // „ł" to nie znak diakrytyczny, folding go nie rusza
    return folded.contains("ł") ? folded.replacingOccurrences(of: "ł", with: "l") : folded
}

/// Dzieli na słowa, także camelCase: "TextEdit" -> ["text", "edit"]
func splitWords(_ s: String) -> [String] {
    var out: [String] = []
    var cur = ""
    var prevLower = false
    for ch in s {
        if !(ch.isLetter || ch.isNumber) {
            if !cur.isEmpty { out.append(cur) }
            cur = ""
            prevLower = false
            continue
        }
        if ch.isUppercase && prevLower && !cur.isEmpty {
            out.append(cur)
            cur = ""
        }
        cur.append(ch)
        prevLower = ch.isLowercase
    }
    if !cur.isEmpty { out.append(cur) }
    return out.map(normalize)
}

/// Jak dobrze nazwa pasuje do wpisanego tekstu (0 — wcale). Tylko ciągłe fragmenty:
/// cała nazwa, jej początek, początek słowa, inicjały („vsc") albo kawałek ze środka.
///
/// Bez dopasowania „liter w kolejności z przerwami": „doku" trafiało wtedy w
/// „wiDOK blatU" (polska nazwa Desk View), bo d-o-k-u występują w tej kolejności —
/// wynik, którego nikt szukający dokumentów się nie spodziewa.
func ocenaNazwy(_ q: String, qc: String, tokens: [String], _ k: SearchKey) -> Int {
    if k.full == q || k.compact == qc { return 1000 }
    if k.full.hasPrefix(q) || k.compact.hasPrefix(qc) { return 850 }
    if k.words.contains(where: { $0.hasPrefix(q) }) { return 700 }
    if tokens.count > 1, tokens.allSatisfy({ t in k.words.contains { $0.hasPrefix(t) } }) { return 680 }
    if qc.count >= 2 && k.initials.hasPrefix(qc) { return 600 }
    if k.full.contains(q) { return 450 }
    return 0
}

struct SearchKey: Hashable, Codable {
    let full: String
    let compact: String     // bez spacji
    let words: [String]
    let initials: String    // "Visual Studio Code" -> "vsc"

    init(_ raw: String) {
        full = normalize(raw)
        compact = full.replacingOccurrences(of: " ", with: "")
        words = splitWords(raw)
        initials = String(words.compactMap { $0.first })
    }
}
