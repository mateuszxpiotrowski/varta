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

func isSubsequence(_ q: String, of s: String) -> Bool {
    var it = s.makeIterator()
    for c in q {
        var found = false
        while let x = it.next() {
            if x == c { found = true; break }
        }
        if !found { return false }
    }
    return true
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
