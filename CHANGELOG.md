# Changelog

Versions have the form `MAJOR.N.YY.MM.DD`: the main version set by the author, the number of the change within that day, and the date. Every version is a git tag `v<version>`. See [Versioning](README.md#versioning).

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
