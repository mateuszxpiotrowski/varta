import AppKit
import Combine
import Contacts
import SwiftUI

// MARK: - Nieprzeczytane rozmowy w gronie podglądu Wiadomości
//
// Po najechaniu na Wiadomości grono podglądu (PodgladGrona.swift) ma oprócz kół okien
// mniejsze kółeczka — po jednym na rozmowę z nieprzeczytanymi: zdjęcie albo inicjały
// z Kontaktów, czerwony licznik, a w podpisie nad gronem nazwa, liczba i początek
// ostatniej wiadomości. Klik otwiera rozmowę. Odczyt bazy — Rozmowy.swift.

/// Rozmowa gotowa do pokazania: z nazwą i zdjęciem z Kontaktów.
struct RozmowaNaPasku: Identifiable, Equatable {
    let rozmowa: Rozmowa
    let nazwa: String
    let zdjecie: NSImage?
    /// W grupie — kto napisał ostatnią wiadomość.
    let autor: String?

    var id: Int64 { rozmowa.id }
    /// Id koła w gronie — ujemne, żeby nie zderzyło się z numerami okien.
    var idKola: Int { -Int(rozmowa.id) }

    /// „3 · Ania: Będę o 18…" — liczba i początek ostatniej wiadomości.
    var opis: String {
        "\(rozmowa.nieprzeczytane) · " + (autor.map { "\($0): " } ?? "") + rozmowa.tekst
    }

    static func == (a: RozmowaNaPasku, b: RozmowaNaPasku) -> Bool {
        a.rozmowa == b.rozmowa && a.nazwa == b.nazwa && a.autor == b.autor && (a.zdjecie == nil) == (b.zdjecie == nil)
    }
}

final class NieprzeczytaneWiadomosci: ObservableObject {
    static let shared = NieprzeczytaneWiadomosci()
    static let pakiet = "com.apple.MobileSMS"

    @Published private(set) var rozmowy: [RozmowaNaPasku] = []
    /// Są nieprzeczytane (albo nie wiemy, bo nie widzimy plakietek), a bazy nie da się
    /// przeczytać — brak Pełnego dostępu do dysku. Podgląd podpowiada wtedy tę zgodę.
    @Published private(set) var bazaNiedostepna = false

    /// Baza i Kontakty tylko na tej kolejce.
    private let kolejka = DispatchQueue(label: "pl.mateusz.varta.wiadomosci", qos: .userInitiated)
    private let kontakty = CNContactStore()
    private var pamiecKontaktow: [String: (nazwa: String?, zdjecie: NSImage?)] = [:]
    private var nasluch: [AnyCancellable] = []
    private var zapytanoOKontakty = false

    private init() {
        // Plakietka Wiadomości się zmieniła — ktoś napisał albo coś przeczytano.
        nasluch.append(AppModel.shared.$plakietki
            .map { _ in Self.plakietka }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in self?.odswiez() })
        nasluch.append(NotificationCenter.default.publisher(for: .CNContactStoreDidChange)
            .sink { [weak self] _ in self?.kolejka.async { self?.pamiecKontaktow = [:] } })
    }

    static func czyWiadomosci(pid: pid_t) -> Bool {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == pakiet
    }

    /// Plakietka Wiadomości z Docka; `nil` — nie ma jej (albo nie czytamy plakietek).
    static var plakietka: String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: pakiet) else { return nil }
        return AppModel.shared.plakietki[Plakietki.klucz(url)]
    }

    /// Panel Ustawień systemowych ze zgodą na Kontakty.
    static let panelKontaktow = "com.apple.settings.PrivacySecurity.extension?Privacy_Contacts"

    static var dostepDoKontaktow: KalendarzApple.Dostep {
        switch CNContactStore.authorizationStatus(for: .contacts) {
        case .notDetermined: return .nieZapytano
        case .authorized: return .jest
        default: return .brak
        }
    }

    /// Czyta bazę od nowa (w tle). Woła to najechanie na Wiadomości i zmiana ich plakietki.
    func odswiez() {
        guard Settings.shared.rozmowyWPodgladzie else { ustaw([]); bazaNiedostepna = false; return }
        // Plakietka mówi, czy w ogóle są nieprzeczytane: gdy plakietki widzimy (Dostępność),
        // a Wiadomości jej nie mają, baza nie ma nic do powiedzenia.
        let plakietka = AXIsProcessTrusted() ? Self.plakietka : nil
        if AXIsProcessTrusted(), (plakietka ?? "").isEmpty { ustaw([]); bazaNiedostepna = false; return }
        let najwyzej = BazaWiadomosci.limit(plakietka: plakietka)
        kolejka.async { [weak self] in
            guard let self else { return }
            let lista = BazaWiadomosci.nieprzeczytane(najwyzej: najwyzej)
            let gotowe = (lista ?? []).map(self.opisz)
            DispatchQueue.main.async {
                if lista == nil {
                    dziennikPaska.notice("wiadomości: baza niedostępna — brak Pełnego dostępu do dysku?")
                } else if gotowe.count != self.rozmowy.count {
                    dziennikPaska.notice("wiadomości: rozmów z nieprzeczytanymi \(gotowe.count)")
                }
                if self.bazaNiedostepna != (lista == nil) { self.bazaNiedostepna = lista == nil }
                self.ustaw(gotowe)
                self.zapytajOKontaktyRaz(sa: !gotowe.isEmpty)
            }
        }
    }

    private func ustaw(_ r: [RozmowaNaPasku]) {
        if rozmowy != r { rozmowy = r }
    }

    /// Pierwszy raz, gdy są rozmowy do pokazania, a Kontakty jeszcze nie pytane — macOS
    /// pyta o zgodę (bez niej zamiast imion są numery). Po zgodzie odczyt od nowa.
    private func zapytajOKontaktyRaz(sa: Bool) {
        guard sa, !zapytanoOKontakty, Self.dostepDoKontaktow == .nieZapytano else { return }
        zapytanoOKontakty = true
        poprosOKontakty()
    }

    /// Prośba o Kontakty (macOS pyta raz); po zgodzie odczyt od nowa — już z imionami.
    func poprosOKontakty(gotowe: @escaping () -> Void = {}) {
        zapytanoOKontakty = true
        kontakty.requestAccess(for: .contacts) { [weak self] ok, _ in
            if ok { self?.kolejka.async { self?.pamiecKontaktow = [:] } }
            DispatchQueue.main.async {
                if ok { self?.odswiez() }
                gotowe()
            }
        }
    }

    /// Rozmowa w Wiadomościach, otwarta na ostatniej nieprzeczytanej; gdy linku nie ma —
    /// sama aplikacja.
    func otworz(_ r: Rozmowa) {
        if let url = BazaWiadomosci.link(r), NSWorkspace.shared.open(url) { return }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.pakiet) {
            NSWorkspace.shared.open(app)
        }
    }

    // MARK: Kontakty (na kolejce)

    private func opisz(_ r: Rozmowa) -> RozmowaNaPasku {
        let osoby = r.uczestnicy.map { (adres: $0, kontakt: kontakt($0)) }
        let nazwa: String
        if !r.nazwa.isEmpty {
            nazwa = r.nazwa
        } else if r.grupowa {
            nazwa = BazaWiadomosci.nazwaGrupy(osoby.map { $0.kontakt.nazwa ?? $0.adres })
        } else {
            nazwa = osoby.first?.kontakt.nazwa ?? r.uczestnicy.first ?? r.identyfikator
        }
        let autor = r.grupowa && !r.nadawca.isEmpty
            ? (kontakt(r.nadawca).nazwa.map { $0.split(separator: " ").first.map(String.init) ?? $0 } ?? r.nadawca)
            : nil
        return RozmowaNaPasku(rozmowa: r, nazwa: nazwa, zdjecie: r.grupowa ? nil : osoby.first?.kontakt.zdjecie, autor: autor)
    }

    private func kontakt(_ adres: String) -> (nazwa: String?, zdjecie: NSImage?) {
        if let z = pamiecKontaktow[adres] { return z }
        guard Self.dostepDoKontaktow == .jest else { return (nil, nil) }
        // Nadawca „InPost" czy krótki numer usługi nie jest ani numerem, ani adresem —
        // zapytanie o niego Kontakty odrzucają błędem.
        guard BazaWiadomosci.doSzukaniaWKontaktach(adres) else {
            pamiecKontaktow[adres] = (nil, nil)
            return (nil, nil)
        }
        // Także pola, po których szukamy, i te, które formatter imienia czyta poza swoim
        // opisem kluczy — bez nich Kontakty przy każdym zapytaniu zgłaszały wyjątek
        // „A property was not requested when contact was fetched".
        let klucze: [CNKeyDescriptor] = [
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactThumbnailImageDataKey as CNKeyDescriptor,
            CNContactTypeKey as CNKeyDescriptor,
            CNContactNicknameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
        ]
        let predykat = adres.contains("@")
            ? CNContact.predicateForContacts(matchingEmailAddress: adres)
            : CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: adres))
        let c = (try? kontakty.unifiedContacts(matching: predykat, keysToFetch: klucze))?.first
        let nazwa = c.flatMap { k -> String? in
            if let n = CNContactFormatter.string(from: k, style: .fullName), !n.isEmpty { return n }
            return k.organizationName.isEmpty ? nil : k.organizationName
        }
        let wynik = (nazwa: nazwa, zdjecie: c?.thumbnailImageData.flatMap(NSImage.init(data:)))
        pamiecKontaktow[adres] = wynik
        return wynik
    }
}

/// Kółeczko rozmowy w gronie: zdjęcie albo inicjały, czerwony licznik nieprzeczytanych;
/// pod kursorem obwódka, klik otwiera rozmowę.
struct KoloRozmowy: View {
    let rozmowa: RozmowaNaPasku
    let r: CGFloat
    /// 0…1: na ile koło jest pod kursorem.
    let najechanie: Double
    @ObservedObject var model: PeekModel

    var body: some View {
        tresc
            .frame(width: 2 * r, height: 2 * r)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 2.5).opacity(najechanie))
            // Licznik na brzegu koła, pod kątem 45°, jak plakietka w Wiadomościach.
            .overlay { licznik.position(x: r * 1.68, y: r * 0.32) }
            .contentShape(Circle())
            .onTapGesture {
                NieprzeczytaneWiadomosci.shared.otworz(rozmowa.rozmowa)
                WindowPeek.shared.hide()
            }
            .onHover { wewnatrz in
                if wewnatrz {
                    model.najechanaRozmowa = rozmowa.id
                } else if model.najechanaRozmowa == rozmowa.id {
                    model.najechanaRozmowa = nil
                }
            }
    }

    @ViewBuilder private var tresc: some View {
        if let z = rozmowa.zdjecie {
            Image(nsImage: z).resizable().interpolation(.medium).scaledToFill()
        } else {
            ZStack {
                // Szary jak awatar bez zdjęcia w Kontaktach.
                LinearGradient(colors: [Color(white: 0.66), Color(white: 0.48)], startPoint: .top, endPoint: .bottom)
                if !rozmowa.rozmowa.grupowa, let i = BazaWiadomosci.inicjaly(rozmowa.nazwa) {
                    Text(i).font(.system(size: r * (i.count > 1 ? 0.66 : 0.8), weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                } else {
                    Image(systemName: rozmowa.rozmowa.grupowa ? "person.2.fill" : "person.fill")
                        .font(.system(size: r * 0.78))
                        .foregroundStyle(.white)
                }
            }
        }
    }

    private var licznik: some View {
        Text(rozmowa.rozmowa.nieprzeczytane > 99 ? "99+" : "\(rozmowa.rozmowa.nieprzeczytane)")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 17, minHeight: 17)
            .background(Capsule().fill(Color.red))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.2))
            .allowsHitTesting(false)
    }
}
