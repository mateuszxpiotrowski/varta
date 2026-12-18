# Changelog

Versions have the form `MAJOR.N.YY.MM.DD`: the main version set by the author, the number of the change within that day, and the date. Every version is a git tag `v<version>`. See [Versioning](README.md#versioning).

## 0.5.2.26.12.18 (2026-12-18)

The taskbar that did not come back after leaving full screen. Today's logs caught it twice, which led to the cause.

### Fixed

- **The taskbar could stay invisible after leaving a full-screen app.** macOS sometimes leaves the taskbar's window assigned only to the Space of the full-screen app. Varta's recovery (taking the window down and putting it back) has no effect in that state, and its retries were spaced further and further apart, up to a minute. Varta now checks the assignment every time it shows the taskbar and adds the window to the current Space (back in about 0.01 s in the test). If the taskbar is still not drawn after 1.4 s, it gets a new window.
- **The whole taskbar froze for about half a second whenever an app was opened or closed.** The app index read Spotlight results on the main thread. It now does so in the background. This was also the real cause of the 0.4–0.5 s gap after a full-screen app quits abruptly, listed below as a known issue: the taskbar now returns in 0.02–0.09 s.
- Leaving full screen is detected from the window server within 80 ms, without waiting for the macOS notification, which can be late or missing.
- A full-screen reading that arrives after the desktop is already back no longer hides the taskbar again.

### Known issues

- What makes macOS assign the taskbar to the wrong Space is not known. The faulty state was recreated artificially in a test program running the same taskbar code; the old version failed exactly as in the logs and the new one recovered.

## 0.5.1.26.12.18 (2026-12-18)

Found by deliberately breaking Varta with a test app that enters and leaves full screen, hangs and quits.

### Fixed

- The taskbar stayed hidden after leaving full screen when a hung app had a screen-sized window on the desktop. Varta waited for that app to say whether it was in full screen and kept the old state until it responded or quit. Varta now asks the window server first: on a regular Space the taskbar comes back at once (0.02 s in the test).

### Known issues

- When a full-screen app quits abruptly, the taskbar returns 0.4–0.5 s after the desktop appears.
- After leaving full screen the taskbar is occasionally shown but not drawn, as seen in the logs. Not reproduced yet.

## 0.5.1.26.12.11 (2026-12-11)

Fixes for problems found in Varta's logs.

### Fixed

- **Icons and preview circles crumble to dust again.** Since December 9 the animation was silently skipped when Reduce Motion was on in macOS, even with Varta's own switch turned on. Now only that switch decides; Reduce Motion sets its initial value.
- Locked or sleeping screen: Varta kept taking the taskbar down and putting it back, and logged "taskbar shown but not drawn" errors, because the login window covers everything. Checks now pause until the screen is back.
- Clicking an icon whose window is on another Space sometimes did nothing until the second click. Varta now checks that the window appeared and repeats the switch once.
- The taskbar no longer flashes for a moment when moving between two full-screen apps.
- Radial menu log (`wheel.log`): it recorded the position of every mouse click in every app, grew without limit, and was written to disk while the mouse event was being handled. Ordinary clicks are no longer logged, writing happens in the background, and the file is rotated at 512 KB.
- Radial menu: the chosen action runs after the mouse event is handled, so a slow Finder no longer holds up the mouse release.
- The permission hint in the radial menu settings named the old app (Kursory) instead of Varta.

### Changed

- Dust animations are logged at a level macOS keeps, so a missing animation can be diagnosed.

## 0.5.2.26.12.10 (2026-12-10)

- License: [PolyForm Noncommercial 1.0.0](LICENSE.md). Varta may be used, changed and shared for any noncommercial purpose; commercial use needs a separate license from the author. See [License](README.md#license).
- The repository is public on GitHub.

## 0.5.1.26.12.10 (2026-12-10)

First tagged beta. Everything below is new since the last untagged commit (`fd137be`).

### Added

- Window previews as a liquid cluster of round live thumbnails, with drift, hover growth and a close button; closed windows crumble to dust.
- Unread Messages conversations as small circles in the Messages preview (read-only access to the Messages database, names and photos from Contacts).
- ⌘Tab window switcher: a carousel of every window, including minimised windows and other Spaces, with Q / H / W shortcuts and a quick switch to the previous window.
- Calendar under the clock: Polish public holidays and trading Sundays computed for any year, events from Apple Calendar (dots, hover list, Today and Tomorrow), click to open a day in Calendar.
- Keep awake in the tray, optionally with the lid closed through a narrow sudoers rule for `pmset disablesleep`.
- Pinning and reordering by drag and drop from Finder and the Start menu; unpinning by dragging above the bar.
- Recent documents in the taskbar icon menu.
- Windows stretched to the bottom of the screen are shortened to end above the taskbar when the Dock is hidden.
- Return opens the selected item in Finder, F2 renames.
- English README with a detailed description of every feature and 17 animations rendered offscreen from mockups and Varta's own code (`make pokaz`).
- Version scheme `0.5.N.YY.MM.DD`, `make wersja`, this changelog.
