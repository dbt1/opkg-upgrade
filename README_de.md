<!-- LANGUAGE_LINKS_START -->
<span style="color: grey;">🇩🇪 German</span> | [🇬🇧 English](README_en.md)
<!-- LANGUAGE_LINKS_END -->

# opkg-upgrade

Ein robuster **opkg**-Upgrader für Tuxbox-/OpenWrt-Systeme mit Backup-, Rollback-, JSON/JSONL-Ausgabe und BusyBox-Kompatibilität – optimiert für Embedded-Geräte mit knappen Ressourcen und hohen Sicherheitsanforderungen.

---

## Herkunft & Zielsetzung

**Fork von [tavinus/opkg-upgrade](https://github.com/tavinus/opkg-upgrade)** – erweitert und angepasst für Embedded-Systeme.  
Diese Version basiert auf dem Originalskript von *tavinus* und weiteren Mitwirkenden. Vielen Dank an die ursprünglichen Entwickler!

**Warum dieser Fork?**  
Das Paket-Management in OpenWrt- und Tuxbox-Systemen leidet unter **grundlegenden Architekturproblemen** und **kritischen Ausfallrisiken**, die bei Upgrades regelmäßig zu Systemausfällen, unbenutzbaren Geräten oder Datenverlust führen können.  
Offizielle OpenWrt-Dokumentation bezeichnet `opkg upgrade` als „stark abgeraten“ – ohne zusätzliche Sicherheitsmechanismen ist ein Upgrade **potenziell gefährlich**.

---

## Verbesserungen und Vergleich gegenüber dem Original

- **POSIX-/BusyBox-Kompatibilität** – keine Bashisms, 100 % `sh`-konform
- **JSON- & JSONL-Ausgabe** – maschinenlesbar für WebUIs und Automatisierung
- **Backup & Rollback** – automatische Konfigurationssicherung vor Upgrades
- **Kernel/kmod-Schutz** – Kernel-Module werden standardmäßig nicht aktualisiert
- **Sicherheitsprüfungen** – Speicherplatz, RAM, Netzwerkverfügbarkeit, Locking
- **Fehlerrobust** – erweiterte Behandlung von Abhängigkeits- und Speicherfehlern
- **Optional** – Downgrades und Kernel-Updates freigebbar


| Thema                | Original (tavinus/opkg-upgrade)     | Diese Fork (opkg-upgrade)                             | Hinweise                                    |
| -------------------- | ----------------------------------- | ----------------------------------------------------- | ------------------------------------------- |
| Shell-Kompatibilität | teils Bashisms, nicht strikt POSIX  | **100% POSIX/BusyBox-kompatibel** (ash)               | läuft auf Receivern/Routern ohne Bash       |
| JSON/JSONL-Ausgabe   | –                                   | **ja** (`--json`, `--jsonl`)                          | ideal für GUIs/Automation                   |
| Backups von Configs  | vereinzelt / manuell                | **automatisch pro Paket** (`/etc/*`)                  | tar ohne `-T` (BusyBox-freundlich)          |
| Rollback             | –                                   | **Configs wiederherstellbar**                         | Transaktions-ID, Backups optional behaltbar |
| Kernel/kmod-Umgang   | kann aktualisieren                  | **Standard: Skip** (aktivierbar mit `--allow-kmods`)  | schützt vor Boot-Problemen                  |
| Downgrades           | uneinheitlich                       | **Standard: verhindert**, Option `--allow-downgrades` | erfasst „Not downgrading …“ im Parsing      |
| Dependency-Konflikte | Parsing teils fehleranfällig        | **robustes Parsing** („Not selecting …“) + JSON/JSONL | keine Fake-Pakete durch Warnzeilen          |
| Interaktivität       | Eingabe via stdin, teils fehlerhaft | **TTY-Check** + `--yes` für non-interactive           | blockiert nicht in CI/Daemon                |
| Ressourcen-Checks    | –                                   | **Platz/RAM-Check** vor Start                         | sauberes Abbrechen statt Crash              |
| Netzwerkprüfung      | –                                   | **Reachability-Check** (Ping, Host)                   | verhindert sinnlose Läufe                   |
| Post-Run Hinweise    | –                                   | **`opkg list-changed-conffiles`** im Log              | zeigt Merge-Bedarf                          |
| Logging              | farbige/ausführliche Ausgabe        | **log-freundlich, neutral**, RAM-Log (`/tmp`)         | gut für Parser                              |
| Mail/Report          | integriert                          | **(entfernt)**, optional via Hook/GUI **geplant**     | reduziert Abhängigkeiten                    |
| Hooks/Blacklists     | –                                   | **geplant**                                           | für feingranulare Policies                  |
| Doku                 | README (engl.)                      | **README (de/en)** + Beispiele + TOC                  | inkl. mehrere Risiko-Hinweise               |


---

## Kritische Problemfelder in Embedded-Umgebungen

Diese Version adressiert gezielt die Schwächen, die im Originalskript und im opkg-Upgrade-Mechanismus immer wieder zu Ausfällen führen:

### 1. Hohe Systemrisiken & Kernel-Probleme
- Keine Laufzeitprüfung für **ABI- oder Kernelversion-Kompatibilität**
- Häufige **Totalausfälle nach opkg-Update** (z. B. `Error relocating /bin/opkg: __stat_time64: symbol not found`)
- Kernel-/kmod-Pakete erfordern exaktes Versionsmatching – sonst Systemfehler

### 2. Ressourcenengpässe
- Overlay-Speicher oft nur **512 KB–3 MB** → Upgrade bricht mitten im Prozess ab
- Geringer RAM (< 32 MB) führt zu **„Out of memory“**
- Keine Checks im Originalskript → System oft irreparabel nach Fehlschlag

### 3. Shell-/Tool-Kompatibilität
- BusyBox `ash` unterstützt keine Arrays, `[[ ]]`, oder erweiterte Parameterexpansion
- Eingeschränkte `sed`-, `grep`- und `awk`-Funktionen verhindern zuverlässige Textverarbeitung
- Originalskript bricht bei `curl | sh` automatisiertem Start ab

### 4. Abhängigkeiten & Versionen
- Keine Laufzeitvalidierung von Kernel-Features
- Häufige Meldungen wie „Package version has no valid architecture“
- Konflikte bei Konfigurationsdateien (`-opkg`-Suffix ohne Merge)

### 5. Netzwerk- & Repository-Fehler
- Häufige `wget returned 4/8`-Fehler, instabile Mirrors, SSL-Probleme
- Keine Retry- oder Mirror-Ausweichmechanismen
- Snapshot-Repositories verlieren regelmäßig alte Kernel-Pakete

### 6. Speicher- & Dateisystemlimits
- Overlay kann Originalpakete nicht überschreiben → jeder Upgrade-Vorgang belegt zusätzlichen Speicher
- tmpfs oft zu klein für große Pakete
- Platzmangel → Paketdatenbankkorruption möglich

### 7. Nutzererfahrung
- Keine Backups oder Rollback im Originalskript
- Keine Blacklist-Funktion
- Fehlermeldungen oft irreführend
- Kein strukturiertes Ausgabeformat → schlechte Automatisierungsintegration

---

## Features

- **Sicher** – Kernel- und kmod-Pakete werden standardmäßig übersprungen
- **Kompatibel** – 100 % POSIX-konform, getestet mit BusyBox `ash`
- **Backups** – automatische Sicherung von Konfigurationsdateien
- **Rollback** – Wiederherstellung bei Fehlschlägen
- **JSON/JSONL** – maschinenlesbare Ausgabe für Tools und WebUIs
- **Downgrade-Support** – optional aktivierbar
- **Flexibel** – interaktiv oder vollautomatisch
- **Robust** – erkennt und behandelt Speicher-, Netzwerk- und Abhängigkeitsprobleme
- **Aufräumen** – `opkg-autoremove` entfernt Abhängigkeiten, die nichts mehr braucht

---

## Installation

```bash
# Skript installieren
install -m 755 opkg-upgrade.sh /usr/sbin/opkg-upgrade

# Symlink erstellen (optional)
ln -sf /usr/sbin/opkg-upgrade /usr/sbin/opkg-upgrade.sh

# Nicht mehr benötigte Pakete entfernen (optional; die GUI sucht es hier)
install -m 755 opkg-autoremove /usr/bin/opkg-autoremove
```

---

## Schnellstart

```bash
# Interaktive Aktualisierung
opkg-upgrade

# Automatisch ohne Nachfragen
opkg-upgrade --yes

# Nur prüfen
opkg-upgrade --dry-run

# JSON-Ausgabe
opkg-upgrade --yes --json

# Live-Events als JSONL
opkg-upgrade --jsonl
```

---

## Optionen

| Option                | Kurz | Beschreibung |
|-----------------------|------|--------------|
| `--yes`               | `-y` | Nicht-interaktiv |
| `--dry-run`           | `-n` | Nur anzeigen |
| `--quiet`             | `-q` | Keine Konsolenausgabe |
| `--debug`             | `-d` | Debug-Ausgaben |
| `--json`              | `-j` | JSON-Gesamtausgabe |
| `--jsonl`             |      | Live-JSON-Events |
| `--no-backup`         |      | Keine Backups |
| `--keep-backups`      |      | Backups behalten |
| `--allow-downgrades`  |      | Downgrades erlauben |
| `--allow-kmods`       |      | Kernel/kmod-Updates |
| `--no-recommends`     |      | Empfohlene Pakete nicht installieren |
| `--priority "<Namen>"` |     | Diese Pakete zuerst aktualisieren, in der angegebenen Reihenfolge |
| `--removal-list <FILE>` |    | Die in FILE genannten installierten Pakete entfernen |
| `--log-file <FILE>`   |      | Log-Datei setzen |
| `--backup-dir <DIR>`  |      | Backup-Verzeichnis |
| `--min-disk <KB>`     |      | Mindest-Overlay-Speicher |
| `--min-mem <KB>`      |      | Mindest-RAM |

Kernel- und kmod-Pakete (`kernel`, `kernel-*`, `kmod-*`) werden
übersprungen, solange `--allow-kmods` nicht angegeben ist.

Ein Paket, das `opkg list-upgradable` nennt, wird nur verarbeitet, wenn
sein Name wohlgeformt ist (Buchstaben, Ziffern, `+`, `-`, `.`, `_`, am
Anfang ein Buchstabe oder eine Ziffer); jede andere Zeile wird mit einer
Warnung im Log übersprungen.

Ein Paket, dessen Feed-Version älter ist als die installierte, wird
übersprungen (Grund `downgrade_prevented`); mit `--allow-downgrades`
installiert der Upgrader es stattdessen mit
`opkg install --force-downgrade`. Ein Paket, das opkg beim Aktualisieren
eines anderen entfernt hat (eine verwaiste Abhängigkeit), wird danach
nicht mehr aktualisiert (Grund `removed_by_opkg`). Es zählt nur die
eigene opkg-Zeile `Removing <name> (<version>) from <dest>...` eines
erfolgreichen Upgrades; Text von Maintainer-Skripten zählt nicht.

Ein Image, das ohne empfohlene Pakete gebaut wurde, behält seinen
Paketbestand bei Upgrades nur, wenn opkg es gesagt bekommt: opkg
installiert zu jedem Paket, das es aktualisiert, die fehlenden
Empfehlungen nach. Mit `--no-recommends` erhält jeder Aufruf, der ein
Paket installiert oder aktualisiert (auch das erzwungene Downgrade), die
opkg-Option `--no-install-recommends`; die übrigen opkg-Aufrufe bleiben
unverändert. Das installierte opkg muss diese Option kennen.
Setzt die opkg-Konfiguration `option no_install_recommends` schon selbst,
lässt das Skript die Option weg: opkg meldet sonst bei jedem Aufruf
„Duplicate boolean option“.

---

## Exit-Status

Ein Upgrade-Lauf endet mit einem von drei Werten:

| Status | Bedeutung |
|--------|-----------|
| `0` | Alles Angeforderte wurde erledigt, oder es gab nichts zu tun |
| `1` | Der Lauf konnte nicht starten oder wurde abgebrochen (Sperre gehalten, kein root, zu wenig Platz, Aktualisierung der Feed-Listen fehlgeschlagen, Liste der aktualisierbaren Pakete nicht lesbar, mit `--removal-list` angegebene Datei fehlt, Antwort war Nein) |
| `2` | Der Lauf ist durchgelaufen, aber mindestens ein Paket konnte nicht aktualisiert, entfernt oder konfiguriert werden |

`--upgrade-check` behält seine eigene Bedeutung: `0`, wenn Updates
verfügbar sind, `1`, wenn nicht. `1` bedeutet auch, dass die Prüfung
selbst fehlgeschlagen ist (die Liste der aktualisierbaren Pakete war nicht
lesbar); der Fehler steht dann auf der Standardfehlerausgabe.

`--dry-run`, `--list-upgrades` und `--upgrade-check` aktualisieren die
Paketlisten (`opkg update`), außer mit `--no-opkg-update`, und ändern
sonst nichts; `--fallback` und `--fallback-hosts` ignorieren sie mit einer
Warnung. `--dry-run` nennt die Pakete, die es aktualisieren und entfernen
würde, auch in der JSON-Zusammenfassung (`removed` enthält die Namen, die
entfernt würden) und als JSONL-Ereignisse mit dem Status `dryrun`.

Sobald ein echter Lauf bestätigt ist (mit `--yes`, sobald die Liste der
Updates feststeht), ruft er `opkg configure` auf; das schließt Pakete ab,
die ein unterbrochener Lauf unkonfiguriert hinterlassen hat. Ein
abgelehnter oder nicht bestätigter Lauf ruft es nicht auf, ebenso wenig
`--dry-run`, `--list-upgrades` und `--upgrade-check`. Seine Ausgabe geht
nur ins Log. Schlägt es fehl, ruft der Lauf es nach den Upgrades und
Entfernungen noch einmal auf; ein zweiter Fehlschlag zählt als
fehlgeschlagenes Paket (`opkg-configure`, Grund `configure_failed`) und
beendet den Lauf mit Status `2`.

Der Wrapper `system-update` ist für den einfachen Aufruf gedacht. Er ruft
`opkg-upgrade.sh -y --no-recommends --priority "systemd busybox coreutils"`
auf und gibt eine Statuszeile aus (`[OK]`, `[Warn]` bei Status `2`, sonst
`[Error]`), auch wenn Argumente an den Upgrader durchgereicht werden. Er
endet mit dem Status des Upgraders.

Bei einem Status ungleich `0` gibt der Wrapper außerdem nach der Ausgabe
des Upgraders und vor der Statuszeile die zwei Zeilen `Collected errors:`
und ` * system-update: <Text>` aus (`some packages failed, see <Logdatei>`,
`update aborted, see <Logdatei>` oder `opkg-upgrade.sh not found`), jede
auf einer eigenen Zeile, auch wenn die letzte Zeile des Upgraders nicht
abgeschlossen war. Die dort und in der `[Warn]`-Zeile genannte Logdatei
ist die mit `--log-file` angegebene, sonst `LOG_FILE` oder
`/tmp/opkg-upgrade.log`. Die Paketverwaltung der GUI nimmt den Exit-Status
als Ergebnis des Laufs und meldet jeden Status ungleich `0` als
fehlgeschlagene Aktualisierung. Die zwei Zeilen bringen den Grund in die
Ausgabe, die sie anzeigt, in der Form, in der opkg seine eigenen Fehler
zusammenfasst.

---

## Entfernungsliste

Pakete, die nicht mehr zum Image gehören, werden nach den Upgrades
entfernt. Sie stehen in `/usr/share/tuxbox/removed-packages` (mit
`--removal-list <FILE>` eine andere Datei):

```
# ein Paketname pro Zeile
altes-paket
weiteres-altes-paket   # Kommentare am Zeilenende sind erlaubt
```

- `#` beginnt einen Kommentar, Leerzeilen werden ignoriert.
- Die Liste wird nach den Upgrades erneut gelesen; Namen, die ein Upgrade
  hineinschreibt (etwa ein neues Image-Inhaltspaket), werden also im
  selben Lauf entfernt.
- `--list-upgrades` und `--upgrade-check` lesen die Liste nicht.
- Ein Name, der nicht installiert ist, wird ohne Meldung übergangen.
- Ein Name, der zweimal vorkommt, wird einmal entfernt.
- Ein Paket aus der Liste wird vorher nicht aktualisiert, auch wenn der
  Feed eine neuere Version hat; es wird übersprungen (Grund
  `to_be_removed`) und entfernt.
- Nur wohlgeformte Namen (Buchstaben, Ziffern, `+`, `-`, `.`, `_`) werden
  verarbeitet; jede andere Zeile wird mit einer Warnung im Log übersprungen.
- Eine fehlgeschlagene Entfernung wird erneut versucht, solange der
  vorige Durchgang ein anderes Paket entfernt hat; ein Paket und eines,
  das von ihm abhängt, dürfen also in beliebiger Reihenfolge stehen. Eine
  Entfernung, die weiterhin fehlschlägt, beendet den Lauf mit Status `2`.
- Eine Liste, die vorhanden, aber nicht lesbar ist, beendet den Lauf mit
  Status `2` (Fehler `removal-list`, Grund `unreadable`). Eine mit
  `--removal-list` angegebene Datei, die nicht existiert, beendet den Lauf
  mit Status `1`, bevor etwas geändert wird; die Standardliste darf
  fehlen.

---

## Nicht mehr benötigte Pakete entfernen

`opkg-autoremove` ist ein eigenes Skript; `opkg-upgrade.sh` ruft es
nicht auf. Es entfernt die Pakete, die opkg nur als Abhängigkeiten
installiert hat und die nichts mehr braucht.

opkg markiert ein Paket, das es nur installiert hat, weil ein anderes
Paket es brauchte, mit `Auto-Installed: yes`. In opkg 0.5.0 nimmt
`opkg remove --autoremove <Name>` solche Pakete mit, die nur `<Name>`
brauchte, aber nur eine Stufe tief: Ein Paket, das nur diese brauchten,
bleibt installiert. `opkg-autoremove` entfernt jedes automatisch
installierte Paket, von dem kein installiertes Paket abhängt (`Depends`,
`Pre-Depends`) und das keines empfiehlt (`Recommends`), und macht
weiter, bis nichts mehr gehen kann. Von Alternativen (`a | b`) gelten
beide als gebraucht; `Suggests` zählt nicht.

Auf der Box als root ausführen, wie opkg:

```bash
# anzeigen, was entfernt würde, ohne etwas zu ändern
opkg-autoremove --dry-run

# entfernen, ohne Rückfrage
opkg-autoremove
```

`--dry-run` (`-n`) gibt einen Paketnamen pro Zeile aus, in der
Reihenfolge, in der sie entfernt würden, oder nichts, wenn nichts zu
entfernen ist. Ein echter Lauf gibt eine Zeile für jedes Paket aus, das
er entfernt oder das opkg behält; die eigene Ausgabe von opkg erscheint
nicht. Zum Beispiel, nachdem eine Entfernung zwei automatisch
installierte Bibliotheken zurückgelassen hat:

```
$ opkg-autoremove --dry-run
libdw1
libz1
$ opkg-autoremove
opkg-autoremove: removed libdw1
opkg-autoremove: removed libz1
```

Danach gibt `opkg-autoremove --dry-run` nichts mehr aus, es sei denn,
opkg hat ein Paket behalten.

Diese Pakete bleiben:

- Pakete, die mit Namen installiert wurden (`opkg install <Name>`; opkg
  markiert sie in seiner Statusdatei mit `user`),
- gehaltene Pakete (`opkg flag hold <Name>`), essenzielle Pakete und
  Pakete, die nicht vollständig installiert sind,
- jedes Paket, von dem ein verbleibendes Paket abhängt oder das es
  empfiehlt, auch über einen Namen, den es bereitstellt (`Provides`),
- Pakete, die einander brauchen: opkg entfernt keines, solange das andere
  installiert ist.

opkg hat das letzte Wort: Das Skript ruft `opkg remove <Name>` einzeln
für jedes Paket auf, das es entfernen würde. Ein Paket, das opkg nicht
entfernt, bleibt, und mit ihm alles, was es braucht; das Skript gibt
`opkg-autoremove: kept <Name>, opkg did not remove it` aus und macht mit
dem Rest weiter. Den Grund von opkg zeigt `opkg remove <Name>` von Hand.

Das Skript endet mit `0`, wenn es fertig ist, auch wenn nichts zu
entfernen war oder opkg ein Paket behalten hat; `0` heißt also nicht,
dass alles entfernt wurde. Es endet mit `1` bei einem falschen Aufruf
oder wenn die Statusdatei nicht lesbar ist. Ebenfalls mit `1` endet es,
wenn ein anderer opkg-Lauf die Sperre von opkg hält; dann gibt es
`opkg-autoremove: stopped, another opkg run holds the lock` aus. Nach
dem Ende des anderen Laufs erneut aufrufen.

Die Statusdatei ist `/var/lib/opkg/status`; `OPKG_STATUS_FILE` nennt eine
andere. Das nur mit `--dry-run` verwenden: Ohne den Schalter ruft das
Skript das lokale opkg für die Pakete auf, die es in dieser Datei
gefunden hat. Mit `--dry-run` prüft es eine Kopie der Statusdatei einer
Box auf einem anderen Rechner, der dafür nur `sh` und `awk` braucht.
`/var/lib/opkg/status` von der Box als `status` in das Verzeichnis
dieses Repositorys kopieren, dann:

```bash
OPKG_STATUS_FILE=status sh opkg-autoremove --dry-run
```

In Tuxbox-Images installiert das opkg-Paket das Skript als
`/usr/bin/opkg-autoremove`. Die Paketverwaltung der GUI (Neutrino) ruft
es nach jeder Entfernung auf, unabhängig vom Exit-Status von
`opkg remove --autoremove <Name>`: opkg 0.5.0 endet nach einer
vollständigen Entfernung mit Status 255, zum Beispiel wenn das entfernte
Paket ein nicht installiertes Paket empfiehlt. Die Zeilen des Skripts
erscheinen im Fenster, das die Entfernung zeigt. Fehlt die Datei,
entfernt die GUI Pakete nur mit `opkg remove --autoremove <Name>`.

---

## Tests

```bash
sh tests/run-tests.sh
```

Die Tests verwenden Attrappen für `opkg` und führen jedes Skript unter
`sh`, `dash` und BusyBox `ash` aus, soweit installiert. Sie brauchen kein
root und schreiben nur in ein temporäres Verzeichnis.

---

## Beispiele

**Normale Aktualisierung**
```bash
$ opkg-upgrade --yes
Updating package list...
Found 3 upgradeable packages:
- curl: 7.74.0 -> 7.75.0
...
Summary: 3 upgraded, 0 failed, 0 skipped
```

**JSON-Ausgabe**
```bash
$ opkg-upgrade --yes --json
{
  "upgraded": [
    {"name": "curl", "from": "7.74.0", "to": "7.75.0"}
  ],
  "failed": [],
  "skipped": [],
  "meta": {"version": "2.0.2"},
  "removed": []
}
```

**Live-Events**
```bash
$ opkg-upgrade --jsonl
{"event":"start","package":"curl","old":"7.74.0","new":"7.75.0"}
{"event":"finish","package":"curl","status":"ok"}
```

---

## ⚠ Sicherheitshinweise

- Kernel-/kmod-Updates nur mit `--allow-kmods` aktivieren
- Backups sichern nur Konfigurationsdateien, keine vollständigen Pakete
- Bei Speicherplatzfehlern erst Platz schaffen, bevor ein erneuter Versuch erfolgt
- JSON/JSONL-Ausgaben sind maschinenlesbar – ideal für Automatisierung

---

## Lizenz

MIT License – siehe [LICENSE](LICENSE)
