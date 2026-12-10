# Varta — budowanie, instalacja i testy. Wystarczą Command Line Tools (bez Xcode).
#
#   make              zbuduj, podpisz, zainstaluj do ~/Applications i uruchom
#   make test         testy (kursory, koło menu, reguły paska, geometria okien)
#   make certyfikat   jednorazowo: własny certyfikat, żeby zgody przeżywały przebudowy
#   make ikona        narysuj ikonę od nowa
#   make wersja       następny numer wersji 0.5.N.rr.mm.dd do Info.plist (przed commitem i tagiem)
#   make pokaz        animacje funkcji do README (docs/*.gif); wybrane: make pokaz SCENY="pasek pyl"
#   make clean
#
# Integracją z systemem (Dock, pasek menu, zgody) zajmuje się sama aplikacja:
# ekran powitalny przy pierwszym uruchomieniu i zakładki w ustawieniach.

APP     := Varta.app
DEST    := $(HOME)/Applications/$(APP)
CERT    := Varta Lokalny Podpis
KEYCH   := $(HOME)/Library/Keychains/login.keychain-db
SRC     := $(wildcard Sources/Pasek/*.swift Sources/Kursory/*.swift Sources/Rozmieszczanie/*.swift \
                     Sources/Wyszukiwanie/*.swift)
# Testy kompilują tylko kod bez interfejsu: czystą logikę paska i silnik kursorów.
TESTSRC := Sources/Pasek/Reguly.swift Sources/Pasek/Nawigacja.swift Sources/Pasek/Grono.swift Sources/Pasek/Swieta.swift Sources/Pasek/Terminy.swift Sources/Pasek/Rozmowy.swift Sources/Pasek/Pyl.swift Sources/Pasek/ListaOstatnich.swift Sources/Pasek/Szukanie.swift Sources/Pasek/Pliki.swift \
           Sources/Rozmieszczanie/Geometria.swift Sources/Wyszukiwanie/Silnik.swift $(addprefix Sources/Kursory/,CursorAPI.swift CursorDecoder.swift \
           CursorStore.swift BuiltInCursors.swift RadialMenu.swift FinderWheel.swift CapeFile.swift \
           WheelAction.swift Kursory.swift)
# Command Line Tools 27 mają SDK, w którym `@State` w SwiftUI jest makrem — a wtyczki
# SwiftUIMacros, która je rozwija, nie ma w CLT (jest tylko w Xcode). Dopóki leży obok
# SDK 26, budujemy na nim; aplikacja i tak celuje w macOS 13+. Z pełnym Xcode wystarczy
# `make SDK=` (pusty), żeby wrócić do domyślnego.
SDK     ?= $(wildcard /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk)
SWIFTC  := xcrun swiftc $(if $(SDK),-sdk $(SDK)) -O -target arm64-apple-macos13.0

.PHONY: all build install test ikona pokaz certyfikat usun-certyfikat clean wersja

all: install

build: build/$(APP)

build/$(APP): $(SRC) Info.plist Resources/Varta.icns Makefile
	@rm -rf build/$(APP)
	@mkdir -p build/$(APP)/Contents/MacOS build/$(APP)/Contents/Resources
	$(SWIFTC) -parse-as-library $(SRC) -o build/$(APP)/Contents/MacOS/Varta 2>build/kompilacja.log || (grep -A6 "error:" build/kompilacja.log; rm -rf build/$(APP); exit 1)
	@cp Info.plist build/$(APP)/Contents/Info.plist
	@cp Resources/Varta.icns build/$(APP)/Contents/Resources/Varta.icns
	@if security find-identity -v -p codesigning 2>/dev/null | grep -qF "$(CERT)"; then \
	  codesign --force --sign "$(CERT)" build/$(APP) && echo "podpisane certyfikatem „$(CERT)”"; \
	else \
	  codesign --force --sign - build/$(APP) && echo "podpis ad-hoc — zgody systemowe przepadną przy każdej przebudowie; zrób raz: make certyfikat"; \
	fi

# Dokładnie jedna kopia aplikacji: dla macOS dwie ścieżki to dwie aplikacje i dwa komplety zgód.
install: build/$(APP)
	@pkill -x Varta 2>/dev/null; sleep 1; pkill -9 -x Varta 2>/dev/null; true
	@mkdir -p $(HOME)/Applications && rm -rf "$(DEST)" && mv build/$(APP) "$(DEST)"
	@open "$(DEST)" && echo "Varta zainstalowana i uruchomiona: $(DEST)"

test:
	@mkdir -p build/tests
	@$(SWIFTC) Tests/*.swift $(TESTSRC) -o build/tests/varta-tests 2>build/tests/kompilacja.log || (grep -A6 "error:" build/tests/kompilacja.log; exit 1)
	@build/tests/varta-tests

# Wersja: <główna>.<N>.<rr>.<mm>.<dd> — N to kolejna zmiana dnia, liczona z tagów v*.
wersja:
	@Narzedzia/wersja.sh

ikona:
	swift Narzedzia/ikona.swift

# Animacje do README: makiety ekranu renderowane poza ekranem, bez tapety i danych z tego Maca.
# Kod Varty (bez @main, -D POKAZ) + Narzedzia/Pokaz; GIF-y skleja ffmpeg (brew install ffmpeg).
POKAZ := $(wildcard Narzedzia/Pokaz/*.swift)
pokaz: $(SRC) $(POKAZ)
	@mkdir -p build/pokaz docs
	@xcrun swiftc $(if $(SDK),-sdk $(SDK)) -Onone -target arm64-apple-macos13.0 -D POKAZ $(SRC) $(POKAZ) \
	  -o build/pokaz/render 2>build/pokaz/kompilacja.log || (grep -A6 "error:" build/pokaz/kompilacja.log; exit 1)
	@build/pokaz/render $(SCENY)

# Podpis ad-hoc to sam hash binarki, więc każda przebudowa = nowa tożsamość = utrata zgód.
# Własny certyfikat daje stałą tożsamość. Zaufanie w domenie użytkownika — bez sudo.
# PKCS#12 musi mieć niepuste hasło i SHA-1/3DES, inaczej `security import` go odrzuca.
certyfikat:
	@if security find-identity -v -p codesigning 2>/dev/null | grep -qF "$(CERT)"; then echo "certyfikat już jest"; exit 0; fi; \
	set -e; T=$$(mktemp -d); trap "rm -rf $$T" EXIT; P=$$(openssl rand -hex 16); \
	openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout $$T/key.pem -out $$T/cert.pem -subj "/CN=$(CERT)" \
	  -addext "basicConstraints=critical,CA:false" -addext "keyUsage=critical,digitalSignature" \
	  -addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null; \
	openssl pkcs12 -export -out $$T/b.p12 -inkey $$T/key.pem -in $$T/cert.pem -name "$(CERT)" -passout "pass:$$P" \
	  -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 2>/dev/null; \
	security import $$T/b.p12 -k "$(KEYCH)" -P "$$P" -T /usr/bin/codesign -A >/dev/null; \
	security add-trusted-cert -r trustRoot -p codeSign -k "$(KEYCH)" $$T/cert.pem; \
	echo "certyfikat „$(CERT)” gotowy — teraz: make"

usun-certyfikat:
	@T=$$(mktemp); security find-certificate -c "$(CERT)" -p "$(KEYCH)" > $$T 2>/dev/null && security remove-trusted-cert $$T 2>/dev/null; rm -f $$T; \
	security delete-identity -c "$(CERT)" "$(KEYCH)" 2>/dev/null && echo "usunięty" || echo "nie było certyfikatu"

clean:
	rm -rf build
