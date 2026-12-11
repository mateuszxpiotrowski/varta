# Varta

**Beta 0.5** · macOS 13 Ventura or later · Swift, AppKit + SwiftUI · no third-party dependencies · [free for noncommercial use](#license)

Varta replaces the macOS Dock and menu bar with a taskbar at the bottom of the screen. It has a Start menu with search, live window previews, a ⌘Tab window switcher, a calendar under the clock, a system tray, window layouts on keyboard shortcuts, a radial menu in Finder and custom mouse cursors. It is one app with one settings window.

![The Varta taskbar: Start button, apps, system tray and clock](docs/pasek.gif)

> [!NOTE]
> Varta is in beta. Its interface is in **Polish only** for now. The animations show a Mac set to English running Varta, so app names, windows and files are in English and Varta's own menus and buttons are in Polish. Where this README names a Varta label, the English meaning follows in brackets.

## Contents

- [Taskbar](#taskbar)
- [Window previews](#window-previews)
- [Unread Messages in the preview](#unread-messages-in-the-preview)
- [Icons turn to dust](#icons-turn-to-dust)
- [⌘Tab window switcher](#tab-window-switcher)
- [Start menu](#start-menu)
- [Search](#search)
- [Content search with OCR](#content-search-with-ocr)
- [Pinning by drag and drop](#pinning-by-drag-and-drop)
- [Calendar under the clock](#calendar-under-the-clock)
- [System tray](#system-tray)
- [App menu on the taskbar](#app-menu-on-the-taskbar)
- [Window layouts](#window-layouts)
- [Windows stop above the taskbar](#windows-stop-above-the-taskbar)
- [Full screen](#full-screen)
- [Radial menu in Finder](#radial-menu-in-finder)
- [Return opens items in Finder](#return-opens-items-in-finder)
- [Mouse cursors](#mouse-cursors)
- [Reduce Motion](#reduce-motion)
- [Settings](#settings)
- [Permissions](#permissions)
- [Privacy](#privacy)
- [Install](#install)
- [Uninstall](#uninstall)
- [Versioning](#versioning)
- [How it works](#how-it-works)
- [Known limitations](#known-limitations)
- [How the animations are made](#how-the-animations-are-made)
- [License](#license)

## Taskbar

The taskbar has three parts.

**Left:** the name of the active app. Clicking it opens that app's menus (see [App menu on the taskbar](#app-menu-on-the-taskbar)).

**Centre:** the Start button, then pinned and running apps.

- A short line under an icon means the app is running. Two lines mean it has more than one window. A longer line marks the active app.
- Clicking an app switches to it. Clicking the active app hides it.
- Badges from the Dock, such as unread counts, appear on the icons. Varta reads them even while the Dock is hidden.
- A file dropped on an app icon opens in that app, as in the Dock.
- Right-click opens the app's menu:
  - **Ostatnie dokumenty** (Recent documents) for that app, like Windows jump lists and the Dock's Recents. With Full Disk Access Varta reads the same list the Dock uses. Without it, Varta asks Spotlight for recently opened files whose type opens in that app by default. It reads type and icon from the index without touching the files, so hovering an icon never triggers a macOS folder-access prompt.
  - **Otwórz / Pokaż** (Open / Show).
  - **Przypnij do menu Start / Odepnij od menu Start** (Pin to / Unpin from Start).
  - **Przypnij do paska zadań / Odepnij od paska zadań** (Pin to / Unpin from taskbar).
  - **Pokaż w Finderze** (Show in Finder).
  - For running apps: **Ukryj / Pokaż** (Hide / Show) and **Zakończ** (Quit).
- Hover highlights are square and fill the whole height of the bar.

**Right:** the [system tray](#system-tray), the clock with the date, the power button and a thin **Pokaż pulpit** (Show desktop) strip at the right edge.

The bar height is adjustable from 36 to 72 pt. The bar can run on every display.

## Window previews

Hovering an app with several windows shows live thumbnails of its windows, refreshed every second. The thumbnails are circles in a cluster, floating on a liquid in the app's colour (the dominant colour of its icon, as in the switcher).

- On open, the liquid flows out of the taskbar icon and splits into circles. The window in front is the largest, in the middle.
- Each circle drifts slowly on its own rhythm, so neighbours join with a liquid bridge and separate again. While the pointer is over the cluster the drift calms down.
- The circle under the pointer stops, grows, gets an outline and a close button. A caption above the cluster shows the app name and the window title.
- Clicking a circle raises that window. Clicking the close button closes the window. Its circle turns to dust and the others move into its place.
- Minimised and full-screen windows have a badge on the edge of the circle.

![Safari window previews: hover, window title, closing a window](docs/podglad-okien.gif)

Previews work at every permission level. With no permissions Varta shows icons and "Okno 1, 2…" (Window 1, 2…). With Screen Recording it shows thumbnails and titles. With Accessibility it can raise a specific window.

## Unread Messages in the preview

For Messages the cluster also has smaller circles for conversations with unread messages, next to the window circles.

- Up to 6 conversations, newest first, each with a photo or initials from Contacts and a red unread count.
- Hovering shows the conversation name, the unread count and the start of the last message. In a group chat the author's name comes first.
- Clicking opens the conversation at the last unread message, also in group chats.
- The cluster appears even when Messages has no open window.

![Messages cluster with unread conversations](docs/wiadomosci.gif)

Varta reads the Messages database (`~/Library/Messages/chat.db`) read-only, only when the badge changes or when you hover the icon. This needs Full Disk Access. Contacts access is optional; without it you see phone numbers instead of names. Without Full Disk Access the cluster shows a hint instead, and clicking it opens the right System Settings pane.

## Icons turn to dust

When an icon leaves the taskbar (an unpinned app quits, or a closed app is unpinned), it crumbles into dust from the top-right corner and the wind carries the particles up and to the right. The gap closes only after the dust is gone. Preview circles closed with their close button crumble the same way. The animation can be switched off in Settings.

![Quitting an app from its icon menu, the icon crumbles to dust](docs/pyl.gif)

## ⌘Tab window switcher

Varta replaces the app switcher with a window switcher, like Alt+Tab on Windows.

- Every window is included: minimised ones and windows on other Spaces too. Windows appear as round thumbnails in a carousel with no background panel.
- Five circles are visible. The selected one is in the middle, largest, with an outline and a caption (app and window title). The outer ones fade towards the edges.
- Hold ⌘ and press Tab: the carousel opens on the current window and moves to the previous one. Each Tab moves left. ⇧Tab and ← move right, → works like Tab.
- Releasing ⌘ switches to the window in the middle. Esc cancels. Clicking a circle switches immediately.
- While the switcher is open: **Q** quits the selected app, **H** hides it, **W** closes the selected window.
- A quick ⌘Tab goes straight back to the previous window without showing the switcher.
- Apps with no windows (Finder, Safari after its last window is closed) get a circle with a large icon. Choosing one works like clicking its taskbar icon.
- The circles sit on a liquid in each app's colour. Only the selected circle and the one replacing it are joined: the new one slides in, a drop trails behind the old one and holds a bridge in which the colours blend. When they stop, the bridge thins, breaks and both circles bounce back to round (a "gooey" blur and threshold effect).
- The switcher opens on the display under the pointer.

![The ⌘Tab carousel](docs/przelacznik.gif)

The system ⌘Tab is disabled only while Varta runs and comes back when it quits. ⌘\` (windows of the same app) stays with macOS. If another app already owns ⌘Tab, Varta leaves it alone. In Settings the switcher can use ⌘Tab, ⌥Tab (leaving the system ⌘Tab in place) or be turned off.

## Start menu

The Start menu opens from the Start button or with **⌥Space** (also selectable: ⌃Space, ⌃⌥Space, ⌥A, or off).

- **Przypięte** (Pinned): tiles you can rearrange by dragging.
- **Najczęściej używane** (Most used) and **Ostatnio dodane** (Recently added).
- **Wszystkie aplikacje** (All apps): A–Z in one, two or three columns, with a letter index on the left. Clicking a letter scrolls to it.
- Keyboard: ↑/↓ (and ←/→ with several columns), Return opens, Esc closes.
- The footer has the user account (opens Users & Groups), Varta settings and a power menu: **Ustawienia Varty…** (Varta settings), **Uśpij** (Sleep), **Zablokuj ekran** (Lock screen), **Uruchom ponownie…** (Restart), **Wyłącz…** (Shut down), **Wyloguj…** (Log out), **Zakończ Vartę** (Quit Varta) and **Przywróć Dock i pasek menu, zakończ Vartę** (Restore Dock and menu bar, quit Varta).
- The app index combines Spotlight with a folder scan and is cached on disk, so the list is ready right after launch.

![Start menu: tiles, scrolling, jumping to a letter, opening Notes](docs/menu-start.gif)

## Search

Typing in the Start menu searches:

- **Apps** by Polish and English name, without diacritics ("zdjecia" finds Zdjęcia/Photos), by initials ("vsc" finds Visual Studio Code). Apps you use more rank higher.
- **Arithmetic**: "12*7+3", "(2+3)^4". Return copies the result.
- **System Settings panes**: "bluetooth", "dzwiek" (sound), "ekran" (display), "uprawnienia" (permissions).
- **Files and folders** in your home folder via the Spotlight index. Files opened in the last 90 days come first, newest first, then the rest by name match. Recently opened files are kept in memory, so they show from the first letter; Spotlight adds the rest a moment later. Right-click: Show in Finder, Copy path. Standard places (Documents, Desktop, Downloads, Pictures, Movies, Music, Applications, home, iCloud Drive) are always on top after 2–3 letters of their Polish or English name.
- **Szukaj w zawartości plików** (Search in file contents) opens [content search](#content-search-with-ocr).
- **Szukaj w internecie** (Search the web) is always last.

![Search: apps, a calculation, a System Settings pane, files](docs/wyszukiwanie.gif)

With **Zamiast Spotlight** (Instead of Spotlight) on, ⌘Space, ⌥⌘Space and the Spotlight key (F4 with a magnifier) open Varta's search. While Varta runs, the Spotlight shortcut is disabled and the Spotlight key is remapped to F18, per keyboard, keeping that keyboard's own remappings (for example ⌘/⌥ swapped with `hidutil` on an external keyboard only). A Spotlight key you have remapped yourself is left alone. When Varta quits or the option is turned off, Spotlight works again immediately; after a crash, the next launch removes the remapping. System settings on disk are never changed.

## Content search with OCR

A separate window that searches inside files, like `grep`, with results as they come in, grouped by file, with line numbers and highlighted matches.

- **Where:** the whole disk without hidden files (default) or a chosen folder.
- **Scope:** **Dokumenty** (Documents, default) means PDF, Word, RTF, ODT, TXT, MD, CSV, mail and scans, skipping source code, project folders (those with `.git`), and system and app folders. **Wszystkie pliki** (All files) includes code.
- **Options:** case sensitivity (`-i`), whole words (`-w`), regular expressions (`-E`, `^` and `$` match line start and end), ignore Polish diacritics, a file mask (`*.swift, *.txt`), hidden files, skipped folders (default `node_modules`, `.git`, `Library`…), a size limit.
- **Formats:** plain text in UTF-8 and Windows-1250, PDF, DOCX, DOC, RTF, ODT. Binary files are skipped.
- **Scans:** PDFs with no text layer are read with the macOS built-in OCR (Vision), in Polish and English. Each scan is recognised once and cached in `~/Library/Caches/pl.mateusz.varta/ocr`; a scan with an unrecognised page is not cached, so the next search tries again. OCR of photos and screenshots is optional. The first search with about 200 scans takes about 2 minutes; later ones take seconds.
- **Speed:** files are read in parallel on all cores; the whole disk (about 95,000 files) takes about 5 seconds.
- **Results:** double-click opens the file. In VS Code, Cursor, Zed, Sublime Text and BBEdit it opens at the matching line. Right-click: Show in Finder, copy the path (also with the line number), copy the line.

![Content search for "contract"](docs/wyszukiwanie-zaawansowane.gif)

## Pinning by drag and drop

- Drag an app from Finder, from the Start tiles or from the All apps list onto the taskbar. Drop it on the icon it should stand before (a line shows the spot) or on empty space to make it the last pinned app.
- Pinned icons are reordered the same way.
- Drag a pinned icon above the bar: **Odepnij z paska** (Unpin from taskbar) appears next to the pointer, and releasing there unpins it.
- An icon released over the open Start menu goes to its tiles instead.

![Pinning Calculator and unpinning Music](docs/przeciaganie.gif)

## Calendar under the clock

Clicking the clock opens a month view.

**Polish public holidays and trading Sundays.** Days off by law are marked with blue circles; several holidays in a row in one week (Christmas Eve and both days of Christmas) are joined into one capsule. Sundays when shops may open are marked green. Hovering a marked day shows **Dzień wolny od pracy** (Public holiday) with the holiday name and date, or **Niedziela handlowa** (Trading Sunday). Varta computes the dates itself, including the moving feasts from the date of Easter, so it works offline and for any year:

| Holiday | Date |
|---|---|
| Nowy Rok (New Year's Day) | 1 January |
| Trzech Króli (Epiphany) | 6 January, since 2011 |
| Wielkanoc (Easter Sunday) | moving |
| Poniedziałek Wielkanocny (Easter Monday) | Easter + 1 day |
| Święto Pracy (Labour Day) | 1 May |
| Święto Konstytucji 3 Maja (Constitution Day) | 3 May |
| Zielone Świątki (Pentecost) | Easter + 49 days |
| Boże Ciało (Corpus Christi) | Easter + 60 days |
| Wniebowzięcie NMP (Assumption) | 15 August |
| Wszystkich Świętych (All Saints' Day) | 1 November |
| Święto Niepodległości (Independence Day) | 11 November |
| Wigilia (Christmas Eve) | 24 December, since 2025 |
| Boże Narodzenie (Christmas Day) | 25 December |
| Drugi dzień świąt (Second Day of Christmas) | 26 December |

Trading Sundays follow the Sunday trading act, from 2020: the last Sunday of January, April, June and August, the Sunday before Easter, and the Sundays before Christmas Eve (two until 2024, three from 2025). A trading Sunday that falls on a holiday is dropped.

**Events from Apple Calendar.** Varta shows events from the Calendar app, so every account in it works (iCloud, Google, Exchange and others):

- up to three dots under a day, in the calendar colours;
- hovering a day lists up to three events with time and title, then "i jeszcze N" (and N more);
- under the month, **Dziś** (Today) and **Jutro** (Tomorrow) list up to four events each with time and a dot in the calendar colour. Events that have ended are dimmed;
- clicking a day or an event opens that day in Calendar.

Access is read-only and needs the Calendars permission, which macOS asks for the first time you open the calendar. Without it you get holidays only and a hint that leads to the permission. Settings let you choose which calendars to show; by default all except holiday calendars, which would duplicate the circles.

Arrows, the scroll wheel or the trackpad change the month, the dot returns to today, and clicking a day of the next or previous month jumps there. Below are **Otwórz Kalendarz** (Open Calendar) and **Data i godzina…** (Date & Time settings).

![Calendar: Christmas, today's and tomorrow's events](docs/kalendarz.gif)

## System tray

Every tray item is a button with its own menu. Items you untick in Settings → Pasek → Zasobnik (Taskbar → Tray) move under the **˄** arrow: clicking it shows the hidden icons in a row, and clicking one opens its usual menu.

| Item | Icon | What the menu shows |
|---|---|---|
| **Pobrane** (Downloads) | arrow in a circle | The three most recent downloads with icon and, on macOS 14.4 or later, relative time; unfinished downloads (`.download`, `.crdownload`, `.part`…) are skipped. Clicking opens the file; holding ⌥ turns each item into **Pokaż w Finderze** (Show in Finder). Then **Otwórz folder Pobrane** (Open Downloads). Without folder access: a hint and **Nadaj zgodę…** (Grant access). |
| **Kosz** (Trash) | trash can | **W Koszu: N elementów — ostatnio usunięte:** (In Trash: N items — recently deleted) with the three most recent items and when they were deleted; clicking one shows it in the Trash. Then **Otwórz Kosz** (Open Trash) and **Opróżnij Kosz…** (Empty Trash), which Finder confirms per your settings. Files dropped on the icon go to the Trash. Without Full Disk Access you see only the item count (from Finder) and a hint. |
| **Nie usypiaj** (Keep awake) | pill, filled when on | Status line, then **Nie usypiaj** (on/off), **Ekran może gasnąć** (Display may sleep) and **Także po zamknięciu klapy** (Also with the lid closed). See below. |
| **Sieć** (Network) | Wi-Fi, network or no-connection symbol | Status from `NWPathMonitor`: **Połączono przez Wi‑Fi** (Connected via Wi-Fi), **Połączono przez kabel lub inną sieć** (Connected via cable or another network) or **Brak połączenia z internetem** (No internet connection). Then shortcuts to the **Wi‑Fi**, **Sieć** (Network) and **Bluetooth** panes of System Settings. Varta does not list networks or Bluetooth devices itself. |
| **Głośność** (Sound) | speaker with 0–3 waves, crossed out when muted | A volume slider and **Wycisz / Włącz dźwięk** (Mute / Unmute), then the **Dźwięk** (Sound) settings pane. Varta follows the default output device through Core Audio, so the icon updates with the volume keys, other apps and device changes. If the output has no volume control, the menu says so. The tooltip shows the level in per cent. |
| **Bateria** (Battery) | battery level and percentage, laptops only | **Bateria: 80% — ładowanie** (Battery: 80% — charging) or **podłączono do zasilania** (plugged in, not charging), then the **Bateria** (Battery) and **Wyświetlacze** (Displays) panes. |
| Clock | time and date | The [calendar](#calendar-under-the-clock). |
| **Zasilanie** (Power) | power symbol | **Uśpij** (Sleep), **Zablokuj ekran** (Lock screen), **Uruchom ponownie…** (Restart), **Wyłącz…** (Shut down), **Wyloguj…** (Log out). Restart, shut down and log out show the macOS confirmation with a countdown, so a stray click does nothing and open windows can be restored. |
| **Pokaż pulpit** (Show desktop) | thin strip at the right edge | No menu. Clicking hides every app except Finder; clicking again brings back the apps it hid, as in Windows. |

Downloads, Trash, Keep awake, Power and Show desktop can each be removed from the bar in Settings.

![The ˄ arrow with hidden icons, turning on Keep awake](docs/zasobnik.gif)

### Keep awake

Similar to Amphetamine or `caffeinate`.

- **On:** the Mac does not sleep when idle. Varta holds power assertions; this needs no permissions. **Ekran może gasnąć** decides whether the display may turn off.
- **With the lid closed:** macOS sleeps anyway when the lid closes, whatever assertions are held. Only `pmset disablesleep 1` prevents that, and it needs root. The first time you turn this mode on, Varta explains why and, after the standard macOS administrator prompt, installs `/etc/sudoers.d/varta-nie-usypiaj`. The rule allows exactly two commands without a password, `pmset -a disablesleep 1` and `pmset -a disablesleep 0`, and nothing else. It is checked with `visudo -c` before it is put in place. Settings → Zgody (Permissions) → **Cofnij…** (Revoke) removes it, again with the administrator prompt.
- Sleep is restored when you switch the feature off or quit Varta, and if Varta crashes, on its next launch. The on state does not persist across launches.
- A closed MacBook that keeps running in a bag gets hot and drains its battery quickly.

## App menu on the taskbar

Varta hides the macOS menu bar at the top and moves the active app's menus to the bottom. Clicking the app name at the left of the taskbar opens its menus (File, Edit, View…), read through Accessibility. The last item is **Rozmieść okno** (Arrange window) with the [window layouts](#window-layouts) and **Ustawienia rozmieszczania…** (Layout settings), so layouts work without the keyboard.

![Safari menus and "Rozmieść okno" → left half](docs/menu-aplikacji.gif)

## Window layouts

Keyboard shortcuts move and resize the active window, as in Spectacle or Rectangle. This needs Accessibility.

| Action | Shortcut (Varta set) |
|---|---|
| **Left / right**: repeated presses on the same window cycle ½ → top ¼ → bottom ¼ → ⅓ at the side → middle ⅓ | **⌥⌘← ⌥⌘→** |
| Left / right / top / bottom half | ⌃⌥← ⌃⌥→ ⌃⌥↑ ⌃⌥↓ |
| Quarters: top left, top right, bottom left, bottom right | ⌃⌥U ⌃⌥I ⌃⌥J ⌃⌥K |
| Thirds: left, middle, right / two thirds: left, right | ⌃⌥D ⌃⌥F ⌃⌥G / ⌃⌥E ⌃⌥T |
| Maximise / almost maximise / centre / full height | ⌃⌥↩ ⌃⌥⇧↩ ⌃⌥C ⌃⌥⇧↑ |
| Larger / smaller | ⌃⌥= ⌃⌥- |
| Next / previous display | ⌃⌥⌘→ ⌃⌥⌘← |
| Undo / redo | ⌃⌥Z ⌃⌥⇧Z |

- Pressing a half or quarter shortcut again changes the width ½ → ⅔ → ⅓ (can be turned off).
- A **Spectacle** set switches every shortcut to Spectacle's (there ⌥⌘← is a plain half, ⌥⌘F maximises…). In both sets ⌥⌘←/→ takes tab switching away from browsers; ⌃⇥ still switches tabs.
- Every shortcut can be re-recorded: click the field and press the keys (Esc cancels, ⌫ clears). Conflicts with other Varta shortcuts and with shortcuts taken by other apps are flagged.
- A gap between windows and from the screen edges: 0–40 pt.
- **Custom layouts:** any rectangle drawn with the mouse on a grid (1–24 columns and rows) or typed in per cent, with its own shortcut and up to 8 steps in its cycle. Layouts export to and import from JSON.
- Full-screen windows are left alone.

![Repeated ⌥⌘← on a Safari window, then ⌥⌘→ and ⌃⌥↩](docs/rozmieszczanie.gif)

## Windows stop above the taskbar

macOS lets only the Dock reserve a screen edge. Varta offers two modes (Settings → System):

- **Dock hidden completely** (default). The Dock gets auto-hide with a 1000-second delay, so outside full screen it never shows, not even under the bar or in Mission Control. Varta keeps the space free through Accessibility: a window that macOS stretches to the bottom of the screen (zoom, tiling, "Fill") is shortened to the top of the taskbar, and a window that cannot be resized is moved up. Windows you placed by hand are left alone. The fix comes right after the fact: the window first reaches the bottom, a moment later it ends above the bar. Works on every display with a taskbar.
- **Dock under the taskbar.** The Dock stays on, shrunk to exactly the bar's height (it reserves `tilesize + 20` pt), and lies under Varta, so macOS itself treats the bottom as taken. The Dock shows when the bar is briefly absent (Mission Control, Varta restarting), and on extra displays maximised windows go under the bar.

![A window stretched to the bottom of the screen, then shortened above the bar](docs/okna-nad-paskiem.gif)

## Full screen

In full screen the taskbar hides. It slides in when the pointer touches the bottom edge of the screen and hides 1.5 seconds after the pointer leaves it. It covers the Dock, which macOS shows in full screen and does not let anyone disable or delay.

![The taskbar sliding in over a full-screen app](docs/pelny-ekran.gif)

## Radial menu in Finder

Hold the mouse button still for 0.4 s on the desktop or in a Finder window and a radial menu opens around the pointer. A loading ring appears after 0.1 s and fills up until the menu opens, so you can see the gesture was noticed. It appears only where the menu will actually open, disappears if you move, and never flashes on ordinary clicks. Move the mouse to pick an action, release to run it, release in the centre to cancel. A chosen sector stays selected until you come back very close to the centre, so a twitch while releasing does not lose it.

Varta checks through Accessibility whether the pointer is over a file and shows a different set of actions. The default menu has six actions, three for each case:

| On empty space (desktop or folder background) | On a file or folder |
|---|---|
| **Nowy folder** (New folder): creates "Nowy folder", "Nowy folder 2"… in that folder | **Kopiuj ścieżkę** (Copy path): copies the item's full POSIX path |
| **Otwórz w Terminalu** (Open in Terminal): opens Terminal in that folder | **Pokaż informacje** (Get Info): opens Finder's Info window |
| **Nowy plik tekstowy** (New text file): creates an empty "Nowy plik.txt" | **Przenieś do kosza** (Move to Trash): recoverable from the Trash |

In Settings each action can be switched off, reordered, renamed, given another icon and limited to **Zawsze / Na pustym miejscu / Na pliku lub folderze** (Always / On empty space / On a file or folder). More actions can be added:

- **Pokaż ukryte pliki** (Show hidden files): toggles Finder's hidden files and restarts Finder.
- **Otwórz w aplikacji** (Open with): opens the item, or the folder, in an app you choose.
- **Własne polecenie** (Custom command): a shell command run with `zsh`. `%f` is the file or folder under the pointer, `%d` the folder where the menu was opened. Paths are quoted, so spaces and apostrophes in names are safe.

The trigger is configurable: holding the left button (with an adjustable time), ⌥-click, or the middle button. The menu size is adjustable too. The menu does not open over other apps' windows, the menu bar or the Dock. Every use is logged in `~/Library/Application Support/Varta/wheel.log` (detected target, moves, release distance, action), and a summary is shown in Settings. Ordinary clicks are not logged, and the log is rotated at 512 KB.

![Radial menu: a new folder on empty space, then a file moved to the Trash](docs/kolo-menu.gif)

This needs Accessibility (to see the press) and, for Finder windows only, Automation → Finder (to ask for the current folder). Varta asks Finder only after you release the button, because the query takes about half a second and would otherwise delay the menu.

## Return opens items in Finder

Optional, on by default: in Finder's file views Return opens the selected folder or file, as Enter does in Windows, and F2 (fn+F2 on a Mac keyboard) renames. Return keeps its normal meaning everywhere else: while renaming, in the search field, in text fields, in dialogs and in every other app. Varta decides by the focused element (Accessibility). The key tap runs on its own thread, so a busy main thread never delays typing in other apps.

## Mouse cursors

Varta replaces the system cursors with your own files or built-in designs.

- **Files:** Windows `.cur` (BMP 1/4/8/16/24/32-bit with mask, or PNG, hot spot from the file), animated `.ani` (with sequence and per-frame timing), `.ico`, PNG, JPEG, WebP, HEIC, BMP, SVG, PDF, animated GIF, APNG and animated WebP.
- **Built-in sets** are drawn in code, 19 cursors each, one for every system cursor: **Kulki** (Balls), **Kwadraty** (Squares), **Romby** (Diamonds), **Kontrast** (High contrast), **Obrysy** (Outlines) and **Pulsy** (Pulses, animated). In every set the shape tells you what the cursor does: solid works, an I-beam is text, an outline grabs, a dark fill holds, triangular tips show the resize direction, badges add meaning (plus for copy, arrow for alias, dots for menu). Link pulses, wait spins, disappear crumbles.
- **Single designs** (circle, dark circle, ring, dot, crosshair, arrow, square, heart, spinner, pulse) can go on any cursor.
- Size and hot spot are adjustable. One slider resizes a whole set.
- A set can be saved to one `.kursory` file, including cursors loaded from disk, and loaded on another Mac. Mousecape `.cape` files can be imported.
- **Przywróć systemowe** (Restore system cursors) brings the originals back.

![The built-in cursor sets](docs/kursory.gif)

## Reduce Motion

With Reduce Motion on (System Settings → Accessibility → Display) Varta does not animate movement. Preview circles stay in place, the ⌘Tab carousel jumps without scrolling, and the Start menu and the full-screen taskbar fade in instead of sliding. The dust animation follows its own switch in Settings instead; with Reduce Motion on it is off until you turn it on.

## Settings

Start menu → gear icon, or **Ustawienia Varty…** in the power menu. Sections:

- **Pasek** (Taskbar): height, Start button icon, which items are on the bar, tray icons, calendars, window previews and the switcher, thumbnails instead of icons, Messages circles, the dust animation.
- **Menu Start** (Start menu): width, number of columns, shortcut, file search, the Spotlight replacement.
- **Rozmieszczanie okien** (Window layouts): shortcut set, recording, gap, custom layouts.
- **Kursory** (Cursors) and **Koło menu w Finderze** (Radial menu in Finder).
- **System**: Dock replacement mode, Return in Finder, taskbar on all displays, launch at login.
- **Zgody** (Permissions): the state of every permission, with buttons to grant or revoke.

Changes apply immediately.

## Permissions

On first launch Varta shows a welcome screen with the three main permissions, what each is for, and the switch **Varta zastępuje Dock i pasek menu macOS** (Varta replaces the Dock and menu bar). A missing permission is pointed out where its absence shows, and the hint leads to the right place.

| Permission | Used for | Without it |
|---|---|---|
| Accessibility | window titles and raising windows, app menus, window layouts, windows above the bar, radial menu, Return in Finder | those features are off; previews show icons only |
| Screen Recording | window thumbnails in previews and the switcher | icons instead of thumbnails |
| Automation → Finder | current folder for the radial menu, item count, opening and emptying the Trash | radial menu works on the desktop only |
| Automation → System Events | **Zablokuj ekran** (Lock screen) | that item does nothing |
| Automation → Calendar | opening a clicked day in Calendar | Calendar does not open |
| Full Disk Access (optional) | unread Messages, the Dock's recent documents, the list of recently deleted files | hints instead; recent documents come from Spotlight |
| Files and Folders (optional) | Documents, Desktop and Downloads in search and the Downloads menu | those folders are missing from results |
| Calendars (optional) | events under the clock | holidays only |
| Contacts (optional) | names and photos in Messages circles | phone numbers |
| Administrator, once (optional) | keep awake with the lid closed | that mode is unavailable |

**Cofnij…** (Revoke) in Settings → Zgody makes macOS forget the decision (`tccutil reset`), so Varta asks again next time it needs the permission.

## Privacy

Varta has no network code of its own, no telemetry and no account. Everything it reads stays on the Mac:

- the Messages database, Calendar events and Contacts are read only, never written, and only when a feature needs them;
- the OCR cache and the app index live in `~/Library/Caches` and `~/Library/Application Support`;
- the radial menu log contains only gesture data and action names.

The only thing that goes online is **Szukaj w internecie** (Search the web), which opens a Google search for the query in your default browser.

## Install

Varta is built from source. You need the Command Line Tools (`xcode-select --install`); Xcode is not required.

```sh
git clone https://github.com/mateuszxpiotrowski/varta.git
cd varta
make certyfikat   # once: a local code-signing certificate, so permissions survive rebuilds
make              # build, sign, install to ~/Applications and launch
make test         # tests
```

macOS ties permissions to the app's signature. An ad-hoc signature is just a hash of the binary, so every rebuild would lose them; `make certyfikat` creates a stable identity in your login keychain. The other cause of lost permissions is two copies of the app at different paths, so `make` keeps exactly one, in `~/Applications`.

Other targets: `make build`, `make clean`, `make ikona` (rebuilds the icon), `make pokaz` (renders the README animations), `make wersja` (sets the next version number), `make usun-certyfikat` (removes the certificate).

## Uninstall

Turn off **Varta zastępuje Dock** in Settings, or choose **Przywróć Dock i pasek menu, zakończ Vartę** in the Start power menu. The Dock comes back at its previous size and the menu bar returns (fully after you log out). Then delete `~/Applications/Varta.app`. If you allowed keep awake with the lid closed, revoke it first in Settings → Zgody, which removes the sudoers rule.

## Versioning

Versions have the form **`MAJOR.N.YY.MM.DD`**, for example `0.5.1.26.12.10`:

- `0.5` is the main version, set by the author. Today Varta is beta 0.5.
- `N` counts changes within one day, starting at 1.
- `YY.MM.DD` is the date of the change.

Every change is a commit tagged `v<version>` (for example `v0.5.1.26.12.10`) and pushed. `CFBundleShortVersionString` holds the main version, `CFBundleVersion` the full one. See [CHANGELOG.md](CHANGELOG.md).

## How it works

About 17,700 lines of Swift in four modules, plus 1,900 lines of tests:

| Folder | What |
|---|---|
| `Sources/Pasek` | taskbar, Start menu, search, previews, switcher, tray, calendar, Dock replacement |
| `Sources/Rozmieszczanie` | window layouts: geometry, shortcuts, the layout editor |
| `Sources/Wyszukiwanie` | content search: file walker, text extraction, OCR |
| `Sources/Kursory` | cursors, built-in sets, file decoders, the radial menu |
| `Tests` | a dependency-free test runner (`make test`) |
| `Narzedzia/Pokaz` | the offscreen renderer for the animations in `docs/` |

Built with AppKit and SwiftUI, ScreenCaptureKit (thumbnails), the Accessibility API (windows, menus), CoreAudio (volume), IOKit (battery), Network (connection state), EventKit (calendar), Contacts, Vision (OCR), PDFKit and SQLite (Messages, read-only). There are no packages to fetch.

Private APIs, kept to a minimum:

- `CGSRegisterCursorWithImages` and `CGSCopyRegisteredCursorImages` replace system cursors. macOS has no public API for that; Mousecape uses the same functions.
- `CGSSetSymbolicHotKeyEnabled` turns the system ⌘Tab and Spotlight shortcuts off while Varta runs.
- `_AXUIElementGetWindow` matches Accessibility windows to window server IDs.
- `SLSCopyManagedDisplaySpaces` tells a full-screen Space from a regular one, so the taskbar does not flash between two full-screen apps.

Because of them Varta cannot be sandboxed or sold on the App Store, and a macOS update can break them. Varta is developed and tested on macOS 26 and 27; the minimum supported version is 13.

## Known limitations

- The interface is Polish only.
- Varta cannot change the Dock's transparency or size beyond what the Dock offers. The Dock is another process, and the workaround (injecting code, as yabai does) requires disabling part of SIP, which Varta does not do.
- The top menu bar hides fully only after logging out, or with System Settings → Control Center → "Automatically hide and show the menu bar" set to Always.
- In "Dock hidden completely" mode the window fix happens after macOS has placed the window, so you see a short jump.
- After logging out or restarting, macOS restores the default cursors; Varta applies yours again at launch, after wake and when displays change.

## How the animations are made

`make pokaz` renders every animation into `docs/`, `make pokaz SCENY="kalendarz pyl"` only the chosen ones. The tool in `Narzedzia/Pokaz` composes each frame offscreen with SwiftUI `ImageRenderer`. Nothing is recorded from a real desktop, so the animations contain no wallpaper, files or data from the Mac they were made on: windows, files, events, messages and people are made up, and app icons are Apple's system icons. The taskbar, Start menu and menus are mockups of Varta's views, while Varta's own code computes the liquid and physics of the preview circles, the ⌘Tab carousel, the dust, the calendar with holidays, the arithmetic in search, the list of System Settings panes, the window layouts and the cursors. `ffmpeg` turns the frames into GIFs.

Polish developer notes are in [CZYTAJ.md](CZYTAJ.md).

## License

Varta is source-available under the [PolyForm Noncommercial License 1.0.0](LICENSE.md). This is not an OSI open-source license: it allows any noncommercial purpose and nothing else.

- **Allowed:** using, studying and changing Varta, building new work on it, and sharing copies, changed or not. This covers personal use, hobby projects, research, education, and use by charities, schools, public research bodies and government institutions.
- **Not allowed without a commercial license:** any commercial purpose, such as selling Varta or work based on it, putting it in a paid product or service, or using it inside a business.
- **When you share a copy:** include the license, or its URL, and the `Required Notice:` line at the top of [LICENSE.md](LICENSE.md).

**Commercial use.** If you want to make money with Varta or with code taken from it, you need a separate license from the author. Open an issue in this repository titled "Commercial license" and we will agree on the terms.

**Contributions.** By sending a pull request you agree that your contribution is licensed under the same terms and that the author may also include it in commercial licenses of Varta.
