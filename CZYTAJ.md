# Varta

Jedna aplikacja na macOS (13+), scalona z dwóch: **paska zadań** na dole ekranu
i **kursorów** z kołem menu w Finderze. Jedna binarka, jeden podpis, jeden komplet zgód
i jedno okno ustawień z zakładkami.

- [Pasek zadań](#pasek-zadań) — przyciski aplikacji, podgląd okien, menu Start
- [Kursory i koło menu](#kursory-i-koło-menu) — podmiana kursorów systemowych, koło w stylu GTA V

Licencja: [PolyForm Noncommercial 1.0.0](LICENSE.md). Każdy może używać, zmieniać i udostępniać Vartę
w celach niekomercyjnych. Sprzedaż i każde użycie komercyjne wymagają osobnej licencji od autora
(zgłoszenie „Commercial license” w Issues). Szczegóły: [License](README.md#license).

---

## Pasek zadań

### Instalacja
Wystarczą Command Line Tools (`xcode-select --install`), bez Xcode.

```
make certyfikat   # raz: własny certyfikat, żeby zgody systemowe przeżywały przebudowy
make              # zbuduj, podpisz, zainstaluj do ~/Applications i uruchom
make test         # testy: kursory, koło menu i reguły paska
make pokaz        # animacje funkcji do README.md (docs/*.gif, potrzebny ffmpeg)
make wersja       # następny numer wersji do Info.plist
```

Wersja: beta **0.5**. Numer ma postać `0.5.N.rr.mm.dd` (N — kolejna zmiana danego dnia),
każda zmiana to commit z tagiem `v<wersja>`, wypchnięty na GitHuba. Historia: [CHANGELOG.md](CHANGELOG.md).
Opis funkcji po angielsku, z animacjami: [README.md](README.md).

Przy pierwszym uruchomieniu Varta pokazuje ekran powitalny: trzy zgody (Dostępność,
Nagrywanie ekranu, Automatyzacja Findera) z opisem, do czego służą, i przełącznik
„Varta zastępuje Dock i pasek menu macOS". To samo jest potem w ustawieniach
(zakładki **Pasek** i **Zgody**). Żadnych skryptów — aplikacja zakłada i cofa zmiany sama.

### Co jest na pasku
- **Środek:** przycisk menu Start, przypięte i uruchomione aplikacje.
  Kreska = działa, **dwie kreski = kilka okien**, dłuższa = aktywna.
  Klik w aktywną aplikację ją ukrywa, prawy klik = przypnij / zakończ, a nad tym **ostatnie
  dokumenty** tej aplikacji (jak listy szybkiego dostępu w Windows i „Ostatnie” w Docku).
  Dokładnie tę samą listę co Dock Varta czyta z Pełnym dostępem do dysku; bez niego bierze
  ze Spotlight ostatnio otwierane pliki, których typ domyślnie otwiera się w tej aplikacji —
  wtedy wszystko (typ, ikona) pochodzi z indeksu, bez dotykania plików, więc najechanie na
  ikonę nie wywołuje pytań macOS o dostęp do Dokumentów czy Biurka.
  **Najechanie** na aplikację z kilkoma oknami pokazuje **żywe miniatury** każdego okna
  (odświeżane co sekundę) — klik podnosi wybrane. Miniatury to **koła w gronie**, jak
  w lampie lava: leżą na cieczy w barwie aplikacji (tej z ikony, jak w ⌘Tab), okno na
  wierzchu największe pośrodku, reszta wokół. Na otwarcie ciecz wypływa z ikony na pasku
  i rozdziela się na koła; potem każde powoli dryfuje we własnym rytmie, więc sąsiedzi raz
  łączą się mostkiem, raz się rozdzielają. Gdy kursor jest nad gronem, dryf przycicha,
  a koło pod kursorem staje, rośnie i dostaje obwódkę oraz krzyżyk zamykania; nad gronem
  podpis z nazwą aplikacji i tytułem tego okna. Zminimalizowane i pełnoekranowe mają
  znaczek na brzegu koła. Dwa różne terminale czy dwie przeglądarki
  rozróżnisz po obrazku, nie po samym tytule.
  **Wiadomości** mają w gronie, obok kół okien, **mniejsze kółeczka rozmów z nieprzeczytanymi**
  (najwyżej 6, najnowsze pierwsze). Na tej samej cieczy, ze zdjęciem albo inicjałami z Kontaktów
  i czerwonym licznikiem. Po najechaniu podpis pokazuje nazwę rozmowy, liczbę nieprzeczytanych
  i początek ostatniej wiadomości (w grupie z imieniem autora). Klik otwiera rozmowę na ostatniej
  nieprzeczytanej wiadomości, także w grupie. Grono pojawia się
  także wtedy, gdy Wiadomości nie mają otwartego okna. Varta czyta bazę Wiadomości
  (`~/Library/Messages/chat.db`) tylko do odczytu, gdy zmienia się plakietka albo gdy najedziesz
  na ikonę. Wymaga Pełnego dostępu do dysku. Kontakty są opcjonalne, bez nich zamiast imion
  widać numery. Wyłącznik: Ustawienia → Pasek → Podgląd okien. Bez Pełnego dostępu do dysku
  podgląd Wiadomości z nieprzeczytanymi pokazuje zamiast kółeczek podpowiedź, a klik w nią
  otwiera właściwy panel Ustawień systemowych.
  **Przeciąganie:** aplikację z Findera, z kafelków menu Start albo z jego listy wszystkich
  aplikacji upuszczasz na pasek: na ikonę, przed którą ma stanąć (kreska pokazuje miejsce),
  albo w puste miejsce, żeby była ostatnia z przypiętych. Tak się ją **przypina**. Przypięte
  ikony przestawia się tak samo. Przypiętą ikonę wyciągniętą **nad pasek** (przy kursorze
  pojawia się „Odepnij z paska”) i tam puszczoną Varta **odpina**. Puszczona nad otwartym menu
  Start ikona trafia do jego kafelków, a nie jest odpinana. Plik (nie aplikacja) upuszczony
  na ikonę otwiera się w tej aplikacji, jak w Docku.
  Ikona, która **znika z paska** (zamknięta nieprzypięta aplikacja albo odpięta), **rozsypuje
  się w pył**: od prawego górnego rogu, a wiatr niesie drobiny w prawo i w górę, poza pasek.
  Jej miejsce zamyka się płynnie dopiero wtedy, gdy pył odleci. Odpięcie działającej aplikacji
  nie ma animacji, bo ikona zostaje na pasku. Tak samo rozsypuje się **koło podglądu**, gdy
  zamykasz okno jego krzyżykiem — a reszta grona zajmuje jego miejsce. Wyłącznik: Ustawienia → Pasek → Na pasku.
  Podświetlenia po najechaniu są **kwadratowe i na całą wysokość paska**; przyciski aplikacji
  i przycisk menu Start są kwadratami o boku równym wysokości paska.
- **Lewo:** nazwa aktywnej aplikacji → klik pokazuje jej menu (Plik, Edycja, Widok…).
- **Prawo:** Pobrane, Kosz, „Nie usypiaj" / sieć / dźwięk / bateria (każda ikona z własnym menu:
  stan, suwak głośności, skróty do Ustawień systemowych), zegar z datą, zasilanie,
  wąski pasek przy krawędzi = Pokaż pulpit. Ikony zasobnika odznaczone w Ustawienia → Pasek →
  Zasobnik chowają się pod **strzałką ˄**, jak w Windows: klik w nią pokazuje rząd schowanych
  ikon, a klik w którąś otwiera jej zwykłe menu.
- **Kalendarz pod zegarem** (klik w zegar): miesiąc z polskimi **świętami wolnymi od pracy**
  w niebieskich kółkach — kilka świąt pod rząd w jednym tygodniu (np. Wigilia i oba dni Bożego
  Narodzenia) łączy jedna kapsuła — i **niedzielami handlowymi** w zielonych. Sobota i niedziela
  są odsunięte od dni roboczych i podłożone tłem. Bez legendy — po najechaniu na zaznaczony
  dzień dymek mówi „Dzień wolny od pracy" (z nazwą święta i datą) albo „Niedziela handlowa".
  **Wydarzenia z aplikacji Kalendarz** (iCloud, Google, Exchange — wszystko, co jest w Kalendarzu):
  pod dniem do trzech kropek w kolorach kalendarzy, a w dymku godzina i tytuł (najwyżej trzy,
  dalej „i jeszcze N"). Klik w dzień otwiera go w aplikacji Kalendarz. Tylko odczyt, za zgodą
  „Kalendarze" — macOS pyta przy pierwszym otwarciu kalendarza; bez zgody są same święta.
  Które kalendarze pokazywać — Ustawienia → Pasek → Kalendarz pod zegarem (domyślnie wszystkie
  poza kalendarzami świąt, które dublowałyby kółka). Strzałki, kółko myszy
  albo gładzik zmieniają miesiąc, kropka wraca do dziś, klik w dzień sąsiedniego miesiąca
  przenosi do niego. Święta według ustawy o dniach wolnych od pracy (Trzech Króli od 2011 r.,
  Wigilia od 2025 r.), niedziele handlowe według ustawy o ograniczeniu handlu (od 2020 r.;
  od 2025 r. trzy przed Wigilią). Pod miesiącem lista **„Dziś” i „Jutro”**: wydarzenia
  z godziną i kropką w kolorze kalendarza (najwyżej cztery na dzień, dalej „i jeszcze N”),
  zakończone przygaszone. Klik w wydarzenie otwiera jego dzień w Kalendarzu. Bez zgody na
  Kalendarze lista ustępuje podpowiedzi, a klik w nią prowadzi do zgody.
  Niżej „Otwórz Kalendarz" i „Data i godzina…".
- **„Nie usypiaj"** (tabletka w zasobniku, jak Amphetamine): w menu włącznik, „Ekran może
  gasnąć" i „Także po zamknięciu klapy". Włączone — Mac nie zasypia z bezczynności (blokady
  uśpienia jak `caffeinate`, bez żadnych zgód), a ekran gaśnie albo świeci, zależnie od
  ustawienia. Po zamknięciu klapy macOS usypia Maca mimo blokad; powstrzymuje to tylko
  systemowe `pmset disablesleep 1`, które wymaga roota. Dlatego przy pierwszym użyciu tego
  trybu Varta wyjaśnia, o co chodzi, i za hasłem administratora (systemowe okno macOS) dodaje
  regułę `/etc/sudoers.d/varta-nie-usypiaj`, która pozwala jej bez hasła **wyłącznie**
  wyłączać i przywracać usypianie (`pmset -a disablesleep 1` i `0`) — reguła przechodzi
  `visudo -c`, zanim trafi na miejsce. Zgodę cofa Ustawienia → Zgody → „Cofnij…" (usuwa
  regułę, znowu za hasłem). Usypianie wraca przy wyłączeniu, przy zamknięciu Varty, a gdyby
  Varta padła — przy jej następnym starcie. Stan włączenia nie przechodzi na kolejne
  uruchomienie. Uwaga: zamknięty, pracujący MacBook w torbie mocno się grzeje i szybko
  rozładowuje.
- **⌘Tab — przełącznik okien** (jak Alt+Tab): wszystkie okna, także z innych biurek
  i zminimalizowane, jako okrągłe miniatury w karuzeli — bez tła, które by je zbierało. Widać
  pięć kół: wybrane na środku, największe, z obwódką i podpisem (aplikacja i tytuł okna) pod
  spodem; skrajne gasną ku brzegom. Trzymasz ⌘ i naciskasz Tab — karuzela otwiera się na
  bieżącym oknie i odjeżdża do poprzedniego, a każdy kolejny Tab przesuwa koła w lewo
  (⇧Tab i ← w prawo, → jak Tab). Koła leżą na kolorowej „cieczy" w barwie aplikacji
  (przeważającej w jej ikonie; szare ikony — grafit). Ciecz łączy tylko koło główne z tym,
  które je zastępuje (po Tab — z następnym, po ← — z poprzednim): nowe dojeżdża do dawnego,
  za dawnym ciągnie się kropla i trzyma mostek, w którym barwy przechodzą jedna w drugą;
  gdy koła stają, mostek się przewęża i pęka, a koła wracają do okrągłości z lekkim
  odbiciem (rozmycie i próg przezroczystości, jak w efekcie gooey). Reszta kół jedzie
  równo, bez łączenia. Puszczenie ⌘ przełącza do okna na środku, Esc
  anuluje, klik w koło przełącza od razu. Plakietka z ikoną na brzegu koła mówi, czyje to
  okno. Szybkie ⌘Tab wraca do poprzedniego okna bez pokazywania przełącznika (a gdy aktywna
  aplikacja nie ma okna na wierzchu, np. po kliknięciu pulpitu — do okna na wierzchu).
  Aplikacje bez okien (Finder, Safari po zamknięciu ostatniego okna) też mają koła, z dużą
  ikoną: wybór takiego działa jak klik w ikonę na pasku. W trakcie, jak w systemowym przełączniku: Q zamyka zaznaczoną aplikację,
  H ją ukrywa, W zamyka zaznaczone okno. Przełącznik pokazuje się na ekranie pod kursorem.
  Systemowe ⌘Tab jest wyłączone tylko na czas działania Varty i wraca przy jej zamknięciu;
  ⌘` (okna tej samej aplikacji) zostaje systemowe. Gdy ⌘Tab trzyma już inna aplikacja,
  systemowe ⌘Tab zostaje włączone. Skrótów przełącznika nie da się przypisać układom okien.
  Ustawienia → Pasek → Podgląd okien: ⌘Tab, ⌥Tab (systemowe ⌘Tab zostaje) albo wyłączony;
  tam też „Miniatury okien zamiast ikon”, wspólne dla podglądu i przełącznika. Miniatury
  przychodzą po kolei, od kół najbliższych zaznaczonemu; okna, z których się przełączasz,
  Varta zrzuca w tle, więc okno zminimalizowane później ma swój ostatni wygląd. Każde
  przełączanie zostawia w dzienniku linię „przełącznik: …” z oknami bez miniatury.
- **Menu aplikacji (Start):** przypięte kafelki (też przeciągane), „Najczęściej używane”,
  „Ostatnio dodane” i pełna lista A–Z z paskiem liter po lewej — domyślnie w dwóch kolumnach.
  Indeks: Spotlight + skan folderów, zapamiętany na dysku, więc lista jest gotowa od razu po starcie.
  Strzałki ↑/↓ (i ←/→ przy wielu kolumnach) + Enter, Esc zamyka.
- **Wyszukiwanie w menu Start:**
  - aplikacje — polskie i angielskie nazwy, bez polskich znaków („zdjecia”),
    skróty („vsc” = Visual Studio Code), częściej używane wyżej;
  - **rachunki** — „12*7+3”, „(2+3)^4”; Enter kopiuje wynik do schowka;
  - **panele Ustawień systemowych** — „bluetooth”, „dzwiek”, „ekran”, „uprawnienia”;
  - **pliki i foldery** z katalogu domowego (indeks Spotlight) — **najpierw otwierane
    w ostatnich 90 dniach**, od najświeższego, pod nimi reszta według dopasowania nazwy.
    Ostatnio otwierane Varta trzyma w pamięci, więc pojawiają się od pierwszej litery;
    resztę dokłada Spotlight po chwili. Prawy klik: Pokaż w Finderze, Kopiuj ścieżkę.
    **Podstawowe miejsca** (Dokumenty, Biurko — także jako „pulpit", Pobrane, Obrazki, Filmy,
    Muzyka, Aplikacje, katalog domowy, iCloud Drive) są zawsze na górze, już po 2–3 literach
    polskiej albo angielskiej nazwy. Pliki z iCloud Drive (także foldery aplikacji, jak Pages)
    są w wynikach jak każde inne. Pliki z Dokumentów, Biurka i Pobranych wymagają zgody
    na te foldery (macOS pyta raz; Ustawienia → Zgody) — bez niej Spotlight ich Varcie nie pokazuje;
    Wyłączysz w Ustawieniach → Menu Start → Wyszukiwanie;
  - **„Szukaj w zawartości plików”** — otwiera wyszukiwanie zaawansowane (też ikoną lupy
    z kartką w polu szukania);
  - na końcu zawsze wyszukiwanie w internecie.
- **Wyszukiwanie zaawansowane** (osobne okno) szuka w treści plików, jak `grep`: domyślnie na
  **całym dysku** bez ukrytych plików (albo w wybranym folderze). Zakres **„Dokumenty”**
  (domyślny) to PDF, Word, RTF, ODT, TXT, MD, CSV, poczta i skany — bez kodu programów,
  folderów projektów (z `.git`) i folderów systemu oraz aplikacji; **„Wszystkie pliki”** szuka
  wszędzie, także w kodzie. Dalej: z opcjami wielkość liter (`-i`), całe wyrazy (`-w`), wyrażenia regularne (`-E`;
  `^` i `$` to początek i koniec wiersza, jak w grep),
  bez polskich znaków, maska plików („*.swift, *.txt”), ukryte pliki i pomijane foldery
  (domyślnie node_modules, .git, Library…). Czyta też PDF, DOCX, DOC, RTF i ODT, a **skany**
  (PDF-y bez warstwy tekstu, same zdjęcia stron) rozpoznaje wbudowanym w macOS OCR, po polsku
  i angielsku — każdy skan raz, potem tekst bierze z pamięci (`~/Library/Caches/pl.mateusz.varta/ocr`).
  Skan, którego którejś strony nie udało się rozpoznać, nie trafia do pamięci — następne
  szukanie spróbuje jeszcze raz.
  Pierwsze szukanie ze skanami trwa dłużej (ok. 200 skanów — 2 minuty), kolejne sekundy.
  Opcjonalnie OCR także zdjęć i zrzutów ekranu. Pomija pliki
  binarne i większe niż wybrany limit; rozumie UTF-8 i Windows-1250. Wyniki pojawiają się na
  bieżąco, pogrupowane po plikach, z numerem wiersza i podświetlonym trafieniem. Podwójny klik
  otwiera plik — w VS Code, Cursorze, Zedzie, Sublime czy BBEdit od razu na tym wierszu;
  prawy klik: Pokaż w Finderze, kopiuj ścieżkę (także z numerem wiersza) albo cały wiersz.
  Pliki czyta równolegle na wszystkich rdzeniach: cały dysk (ok. 95 tys. plików) w ok. 5 s.
- **Skrót:** Option + Spacja otwiera Start, Esc zamyka (skrót da się zmienić w ustawieniach).
- **Zamiast Spotlight:** ⌘Spacja, ⌥⌘Spacja i klawisz Spotlight (F4 z lupą) otwierają
  wyszukiwanie Varty. Na czas działania Varty skrót Spotlight jest wyłączony, a klawisz z lupą
  przemapowany (na F18) — osobno na każdej klawiaturze, z zachowaniem jej własnych przemapowań
  (np. zamiany ⌘ i ⌥ ustawionej przez `hidutil` tylko dla klawiatury zewnętrznej); klawisz
  z lupą przemapowany już przez użytkownika na coś innego zostaje nietknięty. Po zamknięciu
  Varty albo wyłączeniu przełącznika (Ustawienia → Menu Start → „Zamiast Spotlight")
  Spotlight wraca od razu; po awarii Varty przemapowanie zdejmuje jej następne uruchomienie.
  Ustawienia systemowe na dysku zostają nietknięte.

### Ogranicz ruch
Z włączonym „Ogranicz ruch” (Ustawienia systemowe → Dostępność → Wyświetlacz) Varta nie animuje
ruchu. Koła podglądu stoją na miejscach, bez wypływania z ikony, dryfu i rośnięcia pod kursorem.
Karuzela ⌘Tab przeskakuje bez przewijania. Menu Start i pasek w pełnym ekranie pojawiają się
przez przenikanie, a nie wysuwanie. Rozsypaniem w pył rządzi osobny przełącznik (Ustawienia →
Pasek → Na pasku): z „Ogranicz ruch” jest na początku wyłączony, ale włączony działa.

### Brakujące zgody
Brakującą zgodę Varta podpowiada w miejscu, gdzie jej brak widać, a klik w podpowiedź prowadzi do
niej. Dotyczy to Nagrywania ekranu i Dostępności w podglądzie okien, Pełnego dostępu do dysku
w podglądzie Wiadomości, Kalendarzy pod zegarem i Plików i folderów w wynikach wyszukiwania
menu Start (wtedy wyniki pomijają Dokumenty, Biurko i Pobrane).

### Ustawienia
Menu Start → **koło zębate** w stopce. Trzy zakładki:
- **Pasek** — wysokość, ikona przycisku menu Start, „Pokaż pulpit", podgląd okien, Kosz, Pobrane
  i „Nie usypiaj" na pasku, ikony zasobnika widoczne obok zegara (reszta pod strzałką ˄),
  animacja rozsypania ikony, menu Start, skrót, uruchamianie przy logowaniu, zastąpienie Docka, pasek na
  wszystkich monitorach;
- **Kursory** — zestawy kursorów i koło menu w Finderze;
- **Zgody** — stan zgód systemowych (Dostępność, Nagrywanie ekranu, Automatyzacja, dysk, pliki,
  Kalendarze, Kontakty) i zgody administratora dla „Nie usypiaj": brakujące nadaje się przyciskiem, nadane
  cofa „Cofnij…" — Varta każe macOS zapomnieć decyzję (`tccutil reset`), więc przy następnej
  potrzebie zapyta od nowa; gdyby się nie udało, otwiera właściwy panel Ustawień systemowych.

### Jak Varta zastępuje Dock
macOS nie pozwala aplikacjom rezerwować krawędzi ekranu — wolno to tylko Dockowi. Dlatego
„Varta zastępuje Dock” działa na jeden z dwóch sposobów (Ustawienia → System):

- **Dock schowany całkiem** (domyślnie): Dock ma autoukrywanie z opóźnieniem 1000 s, więc poza
  pełnym ekranem nie wysuwa się nigdy. Nie prześwituje spod paska ani w Mission Control.
  Miejsca dla paska pilnuje Varta przez Dostępność: okno, które macOS rozciągnie do dolnej
  krawędzi ekranu (maksymalizacja, kafelkowanie, „Wypełnij”), skraca do górnej krawędzi paska,
  a okno, którego nie da się zmniejszyć, podnosi. Okien położonych ręcznie nie rusza. Działa na
  każdym monitorze z paskiem. Poprawka przychodzi po fakcie: okno najpierw sięga do dołu
  ekranu, a chwilę później kończy się nad paskiem. Wymaga zgody na Dostępność.
- **Dock pod paskiem**: Dock zostaje włączony, zmniejszony dokładnie do wysokości paska
  (rezerwuje `tilesize + 20` pt) i leży pod Vartą. System sam widzi dół ekranu jako zajęty.
  Dock widać jednak, gdy paska na chwilę nie ma (Mission Control, restart Varty). Na dodatkowych
  monitorach pasek nie ma pod sobą Docka, więc tam zmaksymalizowane okna wchodzą pod niego.

Zmiana wysokości paska suwakiem przeskalowuje Dock (krótki restart Docka). Z Docka czytane są też
plakietki (np. liczba nieprzeczytanych) pokazywane na ikonach paska — także ze schowanego.

W pełnym ekranie pasek chowa się i wysuwa po dotknięciu kursorem dolnej krawędzi — zasłania
wtedy Dock, którego wysuwania w pełnym ekranie nie da się w macOS wyłączyć ani opóźnić.

Przezroczystości ani rozmiaru Docka nie da się zmienić: to okno innego procesu, a macOS pozwala to
tylko jego właścicielowi. Obejście (wstrzyknięcie kodu do Docka, jak w yabai) wymaga wyłączenia
części SIP, więc Varta go nie stosuje.

### Cofnięcie
Wyłącz „Varta zastępuje Dock" w ustawieniach albo wybierz w menu Start → zasilanie →
„Przywróć Dock i pasek menu, zakończ Vartę". Wraca Dock w poprzednim rozmiarze i pasek menu
(pasek menu w pełni po wylogowaniu).

### Uwagi
- **Zgody a przebudowy.** Uprawnienia w macOS są przypisane do podpisu aplikacji. Podpis ad-hoc
  to sam hash binarki, więc każda przebudowa gubi zgody — stąd `make certyfikat`, który daje
  stałą tożsamość. Druga przyczyna tego samego objawu to dwie kopie aplikacji pod różnymi
  ścieżkami; `make` zostawia dokładnie jedną, w `~/Applications`.
- **Górny pasek menu** chowa się w pełni dopiero po wylogowaniu albo po przełączeniu w
  Ustawienia systemowe → Centrum sterowania → „Automatycznie ukrywaj i pokazuj pasek menu" = Zawsze.
- **Podgląd okien** działa na każdym poziomie zgód: bez niczego pokazuje ikony i „Okno 1, 2…",
  z Nagrywaniem ekranu miniatury i tytuły, z Dostępnością podnosi konkretne okno.

---

## Rozmieszczanie okien

To samo co Spectacle: skrót klawiszowy ustawia aktywne okno w połowie, ćwiartce czy trzeciej
części ekranu. Ustawienia Varty → **Rozmieszczanie okien**. Wymaga zgody na Dostępność.

| Akcja | Skrót (zestaw „Varta") |
|---|---|
| **W lewo / w prawo** — kolejne naciśnięcia na tym samym oknie: ½ → ¼ góra → ¼ dół → ⅓ z boku → ⅓ środek | **⌥⌘← ⌥⌘→** |
| Lewa / prawa / górna / dolna połowa | ⌃⌥← ⌃⌥→ ⌃⌥↑ ⌃⌥↓ |
| Ćwiartki: lewa górna, prawa górna, lewa dolna, prawa dolna | ⌃⌥U ⌃⌥I ⌃⌥J ⌃⌥K |
| Trzecie: lewa, środkowa, prawa / dwie trzecie: lewe, prawe | ⌃⌥D ⌃⌥F ⌃⌥G / ⌃⌥E ⌃⌥T |
| Cały ekran / prawie cały / wyśrodkuj / pełna wysokość | ⌃⌥↩ ⌃⌥⇧↩ ⌃⌥C ⌃⌥⇧↑ |
| Powiększ / zmniejsz | ⌃⌥= ⌃⌥- |
| Na następny / poprzedni monitor | ⌃⌥⌘→ ⌃⌥⌘← |
| Cofnij / ponów | ⌃⌥Z ⌃⌥⇧Z |

- **Kolejne naciśnięcie** skrótu połowy lub ćwiartki zmienia szerokość: ½ → ⅔ → ⅓ (można
  wyłączyć; główne ⌥⌘←/→ przechodzą po swoich krokach zawsze).
- **Zestaw „Jak w Spectacle"** przestawia wszystko na skróty Spectacle (⌥⌘← to tam zwykła
  połowa, ⌥⌘F…). ⌥⌘←/→ w obu zestawach zabiera przeglądarkom przełączanie kart — karty
  przełącza też ⌃⇥.
- **Każdy skrót** można nagrać od nowa (klik w pole, naciśnięcie kombinacji; Esc anuluje,
  ⌫ usuwa). Na czas nagrywania skróty Varty są wstrzymane; nagrywanie kończy się samo, gdy
  zamkniesz okno albo przejdziesz do innej aplikacji. Konflikty z innym skrótem Varty (menu
  Start, ⌘Spacja, przełącznik okien) i skróty zajęte przez inne aplikacje są oznaczone —
  skrót menu Start, przełącznika i ⌘Spacja wygrywają z układem.
- **Odstęp** między oknami i od krawędzi ekranu — suwak 0–40 pt.
- **Własne układy**: dowolny prostokąt ekranu narysowany myszą na siatce (1–24 kolumn
  i wierszy) albo wpisany w procentach, z własnym skrótem i kilkoma krokami cyklu.
  Zapis i wczytywanie z pliku JSON — do przeniesienia na inny komputer. Przy wczytywaniu
  odpadają układy bez kroków (ponad 8 kroków jest przycinane) i skróty bez ⌃/⌥/⌘ (poza
  klawiszami funkcyjnymi); plik ustawia skróty tylko układom, które sam zawiera.
- **Bez klawiatury**: klik w nazwę aktywnej aplikacji na pasku → „Rozmieść okno".
- Okien na pełnym ekranie skróty nie ruszają.
- Z „Paskiem na wszystkich monitorach” okna na każdym ekranie kończą się nad paskiem Varty.

---

## Kursory i koło menu

Podmiana kursorów systemowych na dowolne pliki kursorów lub obrazy.

### Obsługiwane pliki

- `.cur`: kursory Windows (BMP 1/4/8/16/24/32‑bit z maską albo PNG), z punktem aktywnym z pliku
- `.ani`: animowane kursory Windows (z sekwencją i różnymi czasami klatek)
- `.ico`, PNG, JPEG, WebP, HEIC, BMP, SVG, PDF
- animowany GIF, APNG, animowany WebP

### Zestawy i wzory

Aplikacja rysuje wzory sama, więc nie trzeba do nich żadnego pliku; punkt aktywny i rozmiar ustawia się
tak samo jak dla kursorów wczytanych z dysku.

**Zestaw** to komplet 19 wzorów zbudowanych z jednego kształtu — po jednym na każdy kursor systemowy.
Zestawy są osobnymi pozycjami na liście, nad pojedynczymi kursorami; wybranie zestawu pokazuje, co dostanie
każdy kursor, a przycisk **Nałóż zestaw** podmienia wszystkie naraz. Suwak pod spodem zmienia rozmiar całego
zestawu jednym ruchem.

| zestaw | kształt | charakter |
|---|---|---|
| Kulki | koło | miękki, pełna kulka zamiast strzałki |
| Kwadraty | zaokrąglony kwadrat | kanciasty, czytelny w małym rozmiarze |
| Romby | romb | ostry, wierzchołki wskazują kierunek |
| Kontrast | koło | ciemne wypełnienie, gruby jasny obrys — dla słabszego wzroku |
| Obrysy | koło | sam kontur, nie zasłania tego, na co patrzysz |
| Pulsy | koło z falą | animowany — puls na każdym kursorze |

Kursor tekstowy jest wspólny dla wszystkich zestawów: prawdziwa belka z płaskich linii — pionowa kreska
z poprzeczkami u góry i u dołu. Tak samo jak groty kierunkowe niesie znaczenie, a nie charakter zestawu,
więc nie zmienia się razem z kształtem bazowym. W Pulsach zostaje nieruchomy, bo jest wąski i fala
tylko by go przecinała.

W **Pulsach** każdy nieruchomy kursor dostaje falę rozchodzącą się w rytmie (12 klatek, 0,8 s).
Kursory, które już mają własny ruch — czekanie, link i znikanie — zachowują go, bo dwie animacje naraz
tylko męczą oko. Animowane kursory rysowane są w mniejszej klatce (192 px zamiast 256) i bez skali 10×:
tak samo robi macOS, który swój wirujący kursor oczekiwania trzyma tylko w dwóch skalach. Bez tego cały
animowany zestaw wysyłałby do WindowServera ok. 120 MB obrazów zamiast 26 MB.

W każdym zestawie kształt mówi, co kursor robi: pełny działa, belka to kursor tekstowy, obrys chwyta,
wypełniony ciemny trzyma, trójkątne groty pokazują kierunek zmiany rozmiaru, a odznaka dokłada znaczenie
(plus przy kopiowaniu, strzałka przy aliasie, kropki przy menu). To, co w systemie trwa, rusza się:
link pulsuje szybko (30 klatek/s), czekanie obiega okrąg, a znikanie rozsypuje kształt na kawałki.

**Pojedyncze wzory** — kółko, kółko ciemne, pierścień, kropka, celownik, strzałka, kwadrat, serce, kręciołek
i puls — można nałożyć na dowolny kursor. Widok pojedynczego kursora pokazuje najpierw jego odpowiednik
z każdego zestawu, a pod spodem te wzory.

Suwak **Rozmiar wszystkich** na dole listy zmienia rozmiar całego kompletu naraz.

### Pliki zestawów

Menu **Pliki zestawów** w pasku narzędzi:

- **Zapisz zestaw do pliku** — cały komplet ląduje w jednym pliku `.kursory`, razem z obrazkami
  wczytanymi z dysku, więc zadziała na innym komputerze.
- **Wczytaj zestaw** — wczytuje taki plik z powrotem.
- **Wczytaj cape z Mousecape** — czyta pliki `.cape`, czyli gotowe zestawy krążące po sieci.
  Z pliku bierzemy najbogatszą rozdzielczość, tniemy ją na klatki i przeliczamy punkt aktywny.

### Użycie

1. Wybierz kursor z listy (strzałka, kursor tekstowy, dłoń, oczekiwanie, zmiana rozmiaru…), a potem wzór
   z galerii, plik przyciskiem **Wybierz plik…** albo przeciągnij plik na podgląd.
2. Albo wybierz **zestaw** z góry listy i kliknij **Nałóż zestaw** — podmienia wszystkie kursory naraz.
3. Suwakiem ustaw rozmiar, a kliknięciem w podgląd punkt aktywny.
4. **Użyj dla wszystkich kursorów** ustawia ten sam plik wszędzie.
5. **Przywróć systemowy** albo **Przywróć systemowe** w pasku narzędzi wraca do oryginałów.

### Koło menu w Finderze

Przytrzymanie lewego przycisku (0,4 s bez ruchu) na pulpicie albo w oknie folderu otwiera koło menu
w stylu wyboru broni z GTA V. Ruch myszy wybiera pozycję, puszczenie przycisku ją wykonuje,
a puszczenie w środku koła anuluje.

Po 0,1 s od wciśnięcia pojawia się **kółko ładowania**, które wypełnia się do końca przytrzymania —
widać, że gest został zauważony i co się zaraz stanie. Kółko pokazuje się tylko tam, gdzie koło
naprawdę wyskoczy, znika przy przerwaniu ruchem i nie mruga przy zwykłych, krótkich kliknięciach.
Potem rozwija się w koło w 0,1 s.

Pozycje:

Pozycje da się ułożyć po swojemu w **Narzędzia → Koło menu w Finderze**: włączyć, wyłączyć, zmienić
kolejność, nazwę i ikonę, dodać nowe. Każda pozycja ma zakres — pokazuje się zawsze, tylko na pustym
miejscu albo tylko na pliku. Koło rozpoznaje przez Dostępność, czy wskaźnik stoi na pliku, i dobiera
pozycje; ścieżkę pliku bierze z zaznaczenia w Finderze dopiero przy wykonaniu.

Gotowe czynności: nowy folder, nowy plik tekstowy, otwarcie w Terminalu, kopiowanie ścieżki, okno
informacji, przeniesienie do kosza, pokazanie ukrytych plików, otwarcie w wybranej aplikacji oraz
**własne polecenie** — `%f` podstawia wskazany plik lub folder, `%d` folder, w którym otwarto koło
(ścieżki są osłaniane cudzysłowem, więc spacje i apostrofy w nazwach nie psują polecenia).

Sposób wywołania wybiera się w tym samym miejscu: przytrzymanie lewego przycisku (z regulowanym czasem),
⌥ i kliknięcie albo środkowy przycisk. Obok jest suwak rozmiaru koła.

Funkcję włącza pozycja **Koło menu w Finderze** w sekcji *Narzędzia* na liście — tam jest przełącznik
i stan zgód. Wymaga zgód:

- **Dostępność** (Ustawienia → Prywatność i ochrona → Dostępność) — bez niej aplikacja nie widzi
  przytrzymania przycisku i koło nigdy się nie pojawi; na liście widać wtedy „Czeka na zgodę”.
  Aplikacja sprawdza zgodę co sekundę i zakłada podgląd zdarzeń od nowa, gdy ją dostanie — nie trzeba
  jej restartować. Po każdym przebudowaniu podpis się zmienia, więc może być konieczne usunięcie
  i ponowne dodanie jej do listy; najpewniej działa aplikacja przeniesiona do `/Applications`.
- **Automatyzacja → Finder** — tylko dla okien folderów; aplikacja pyta Findera o bieżący folder.
  Na pulpicie nie jest potrzebna.

Ścieżka folderu ustalana jest dopiero po puszczeniu przycisku. Pytanie Findera o bieżący folder trwa
około pół sekundy i gdyby padało przed pokazaniem koła, blokowałoby aplikację: koło pojawiałoby się
z opóźnieniem, a ruchy myszy z tego czasu przepadały — wybór nigdy nie dochodziłby do skutku.
Raz wybrany sektor trzyma się aż do powrotu bardzo blisko środka, żeby drgnięcie ręki przy puszczaniu
przycisku go nie skasowało.

Przebieg każdego użycia trafia do dziennika `~/Library/Application Support/Varta/wheel.log`
(zwykłe kliknięcia nie; po 512 KB zaczyna się nowy plik, a stary zostaje jako `wheel.1.log`):
rozpoznane miejsce, liczba ruchów, odległość w chwili puszczenia, wykonana akcja.
To samo w skrócie widać w sekcji *Diagnostyka* w ustawieniach koła.

Koło nie otwiera się nad oknami innych aplikacji, nad paskiem menu ani nad Dockiem. Finder pod spodem
zdąży zacząć zaznaczanie gumką — koło je zasłania, a zaznaczenie kończy się razem z puszczeniem przycisku.

### Jak to działa

macOS nie ma publicznego API do zmiany kursorów systemowych. Aplikacja korzysta z prywatnych funkcji
WindowServera (`CGSRegisterCursorWithImages`, `CGSCopyRegisteredCursorImages`), tych samych co Mousecape.
Dlatego:

- aplikacja nie może trafić do App Store i nie działa w sandboksie;
- przyszła aktualizacja macOS może ją zepsuć (sprawdzone na macOS 26.6);
- po wylogowaniu lub restarcie macOS przywraca domyślne kursory, więc aplikacja nakłada je ponownie
  przy starcie, po wybudzeniu i po zmianie monitorów.

Na macOS 26 strzałka i kursor tekstowy mają po dwie nazwy: starą (`com.apple.coregraphics.Arrow`,
`…IBeam`) i wariant „S” (`…ArrowS`, `…IBeamS`). Zapis pod starą nazwę kończy się sukcesem, ale widzi go
tylko proces, który go wykonał — reszta systemu dalej rysuje oryginał. Dlatego aplikacja rejestruje obie
nazwy; pozostałe kursory (`com.apple.cursor.N`) mają jedną nazwę i działają globalnie.

Kursorów wbudowanych w WindowServer nie da się wyrejestrować, więc przed pierwszą zmianą aplikacja
kopiuje oryginał (pod nazwą `pl.local.Kursory.original.*`) i przy przywracaniu nakłada go z powrotem.
Gdyby kopii zabrakło, przywróci go wylogowanie.

Ustawienia i kopie wybranych plików leżą w `~/Library/Application Support/Kursory/`. Wbudowane wzory nie
zajmują tam miejsca — w ustawieniach zapisywany jest tylko ich identyfikator, a obrazy powstają przy starcie.
