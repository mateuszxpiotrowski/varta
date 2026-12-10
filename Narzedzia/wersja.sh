#!/bin/zsh
# Następna wersja: <główna>.<N>.<rr>.<mm>.<dd>, np. 0.5.1.26.12.10.
# Główną (0.5) ustala właściciel projektu w CFBundleShortVersionString; N to kolejna zmiana
# danego dnia, liczona z tagów git v<wersja>. Skrypt wpisuje pełną wersję do CFBundleVersion
# i ją wypisuje — commit, tag i push robi się potem ręcznie.
set -e
cd "${0:A:h}/.."
plist=Info.plist
glowna=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" $plist)
dzien=$(date +%y.%m.%d)
n=$(git tag -l "v$glowna.*.$dzien" | wc -l | tr -d ' ')
wersja="$glowna.$((n + 1)).$dzien"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $wersja" $plist
echo $wersja
