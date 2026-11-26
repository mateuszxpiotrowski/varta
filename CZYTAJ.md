# Varta

Jedna aplikacja na macOS (13+), scalona z dwóch: **paska zadań** na dole ekranu
i **kursorów** z kołem menu w Finderze. Jedna binarka, jeden podpis, jeden komplet zgód
i jedno okno ustawień z zakładkami.

- [Pasek zadań](#pasek-zadań) — przyciski aplikacji, podgląd okien, menu Start
- [Kursory i koło menu](#kursory-i-koło-menu) — podmiana kursorów systemowych, koło w stylu GTA V

---

## Pasek zadań

### Instalacja
Wystarczą Command Line Tools (`xcode-select --install`), bez Xcode.

```
make certyfikat   # raz: własny certyfikat, żeby zgody systemowe przeżywały przebudowy
make              # zbuduj, podpisz, zainstaluj do ~/Applications i uruchom
make test         # testy: kursory, koło menu i reguły paska
```

Przy pierwszym uruchomieniu Varta pokazuje ekran powitalny: trzy zgody (Dostępność,
Nagrywanie ekranu, Automatyzacja Findera) z opisem, do czego służą, i przełącznik
„Varta zastępuje Dock i pasek menu macOS". To samo jest potem w ustawieniach
(zakładki **Pasek** i **Zgody**). Żadnych skryptów — aplikacja zakłada i cofa zmiany sama.

### Co jest na pasku
- **Środek:** przycisk Aplikacje, przypięte i uruchomione aplikacje.
  Kreska = działa, **dwie kreski = kilka okien**, dłuższa = aktywna.
  Klik w aktywną aplikację ją ukrywa, prawy klik = przypnij / zakończ.
  **Najechanie** na aplikację z kilkoma oknami pokazuje **żywe miniatury** każdego okna
  (odświeżane co sekundę) — klik podnosi wybrane. Dwa różne terminale czy dwie przeglądarki
  rozróżnisz po obrazku, nie po samym tytule.
  Przypięte aplikacje **przeciąga się myszą**, żeby zmienić kolejność.
  Ikona, która **znika z paska** (zamknięta nieprzypięta aplikacja albo odpięta), **rozsypuje
  się w pył**: od prawego górnego rogu, a wiatr niesie drobiny w prawo i w górę, poza pasek.
  Jej miejsce zamyka się płynnie dopiero wtedy, gdy pył odleci. Odpięcie działającej aplikacji
  nie ma animacji, bo ikona zostaje na pasku. Wyłącznik: Ustawienia → Pasek → Zawartość.
  Podświetlenia po najechaniu są **kwadratowe i na całą wysokość paska**.
- **Lewo:** nazwa aktywnej aplikacji → klik pokazuje jej menu (Plik, Edycja, Widok…).
- **Prawo:** sieć / dźwięk / bateria (klik = szybkie ustawienia), zegar z datą (klik = Kalendarz),
  wąski pasek przy krawędzi = Pokaż pulpit.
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
    polskiej albo angielskiej nazwy. Pliki z Dokumentów, Biurka i Pobranych wymagają zgody
    na te foldery (macOS pyta raz; Ustawienia → Zgody) — bez niej Spotlight ich Varcie nie pokazuje;
    Wyłączysz w Ustawieniach → Menu Start → Wyszukiwanie;
  - **„Szukaj w zawartości plików”** — otwiera wyszukiwanie zaawansowane (też ikoną lupy
    z kartką w polu szukania);
  - na końcu zawsze wyszukiwanie w internecie.
- **Wyszukiwanie zaawansowane** (osobne okno) szuka w treści plików, jak `grep`: domyślnie na
  **całym dysku** bez ukrytych plików (albo w wybranym folderze). Zakres **„Dokumenty”**
  (domyślny) to PDF, Word, RTF, ODT, TXT, MD, CSV, poczta i skany — bez kodu programów,
  folderów projektów (z `.git`) i folderów systemu oraz aplikacji; **„Wszystkie pliki”** szuka
  wszędzie, także w kodzie. Dalej: z opcjami wielkość liter (`-i`), całe wyrazy (`-w`), wyrażenia regularne (`-E`),
  bez polskich znaków, maska plików („*.swift, *.txt”), ukryte pliki i pomijane foldery
  (domyślnie node_modules, .git, Library…). Czyta też PDF, DOCX, DOC, RTF i ODT, a **skany**
  (PDF-y bez warstwy tekstu, same zdjęcia stron) rozpoznaje wbudowanym w macOS OCR, po polsku
  i angielsku — każdy skan raz, potem tekst bierze z pamięci (`~/Library/Caches/pl.mateusz.varta/ocr`).
  Pierwsze szukanie ze skanami trwa dłużej (ok. 200 skanów — 2 minuty), kolejne sekundy.
  Opcjonalnie OCR także zdjęć i zrzutów ekranu. Pomija pliki
  binarne i większe niż wybrany limit; rozumie UTF-8 i Windows-1250. Wyniki pojawiają się na
  bieżąco, pogrupowane po plikach, z numerem wiersza i podświetlonym trafieniem. Podwójny klik
  otwiera plik — w VS Code, Cursorze, Zedzie, Sublime czy BBEdit od razu na tym wierszu;
  prawy klik: Pokaż w Finderze, kopiuj ścieżkę (także z numerem wiersza) albo cały wiersz.
  Pliki czyta równolegle na wszystkich rdzeniach: cały dysk (ok. 95 tys. plików) w ok. 5 s.
- **Skrót:** Option + Spacja otwiera Start, Esc zamyka (skrót da się zmienić w ustawieniach).
- **Zamiast Spotlight:** ⌘ Spacja, ⌥⌘ Spacja i klawisz Spotlight (F4 z lupą) otwierają
  wyszukiwanie Varty. Na czas działania Varty skrót Spotlight jest wyłączony, a klawisz z lupą
  przemapowany (na F18); po zamknięciu Varty albo wyłączeniu przełącznika (Ustawienia →
  Menu Start → „Zamiast Spotlight") Spotlight wraca od razu. Ustawienia systemowe na dysku
  zostają nietknięte.

### Ustawienia
Menu Start → **koło zębate** w stopce. Trzy zakładki:
- **Pasek** — wysokość, ikona przycisku Aplikacje, „Pokaż pulpit", podgląd okien, Kosz i Pobrane
  na pasku, animacja rozsypania ikony, menu Start, skrót, uruchamianie przy logowaniu, zastąpienie Docka, pasek na
  wszystkich monitorach;
- **Kursory** — zestawy kursorów i koło menu w Finderze;
- **Zgody** — stan trzech zgód systemowych z przyciskami do ich nadania.

### Jak Varta zastępuje Dock
macOS nie pozwala aplikacjom rezerwować krawędzi ekranu — wolno to tylko Dockowi. Dlatego przy
włączonym „Varta zastępuje Dock" prawdziwy Dock zostaje włączony, zmniejszony dokładnie do
wysokości paska (rezerwuje `tilesize + 20` pt) i schowany pod Vartą. System widzi dół ekranu
jako zajęty, więc maksymalizacja i kafelkowanie kończą się nad paskiem. Zmiana wysokości
suwakiem przeskalowuje Dock (krótki restart Docka). Z Docka czytane są też plakietki
(np. liczba nieprzeczytanych) pokazywane na ikonach paska.

W pełnym ekranie pasek chowa się i wysuwa po dotknięciu kursorem dolnej krawędzi — zasłania
wtedy Dock, którego wysuwania w pełnym ekranie nie da się w macOS wyłączyć.

Na dodatkowych monitorach (opcja) pasek nie ma pod sobą Docka, więc tam zmaksymalizowane
okna wchodzą pod niego.

### Cofnięcie
Wyłącz „Varta zastępuje Dock" w ustawieniach albo wybierz w menu Start → zasilanie →
„Przywróć paski macOS i zakończ". Wraca Dock w poprzednim rozmiarze i pasek menu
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
| Większe / mniejsze | ⌃⌥= ⌃⌥- |
| Na następny / poprzedni monitor | ⌃⌥⌘→ ⌃⌥⌘← |
| Cofnij / ponów | ⌃⌥Z ⌃⌥⇧Z |

- **Kolejne naciśnięcie** skrótu połowy lub ćwiartki zmienia szerokość: ½ → ⅔ → ⅓ (można
  wyłączyć; główne ⌥⌘←/→ przechodzą po swoich krokach zawsze).
- **Zestaw „Jak w Spectacle"** przestawia wszystko na skróty Spectacle (⌥⌘← to tam zwykła
  połowa, ⌥⌘F…). ⌥⌘←/→ w obu zestawach zabiera przeglądarkom przełączanie kart — karty
  przełącza też ⌃⇥.
- **Każdy skrót** można nagrać od nowa (klik w pole, naciśnięcie kombinacji; Esc anuluje,
  ⌫ usuwa). Konflikty z innym skrótem Varty i skróty zajęte przez inne aplikacje są oznaczone.
- **Odstęp** między oknami i od krawędzi ekranu — suwak 0–40 pt.
- **Własne układy**: dowolny prostokąt ekranu narysowany myszą na siatce (1–24 kolumn
  i wierszy) albo wpisany w procentach, z własnym skrótem i kilkoma krokami cyklu.
  Zapis i wczytywanie z pliku JSON — do przeniesienia na inny komputer.
- **Bez klawiatury**: klik w nazwę aktywnej aplikacji na pasku → „Rozmieść okno".
- Okien na pełnym ekranie skróty nie ruszają.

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

Przebieg każdego użycia trafia do dziennika `~/Library/Application Support/Kursory/wheel.log`
(wciśnięcie, rozpoznane miejsce, liczba ruchów, odległość w chwili puszczenia, wykonana akcja).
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
