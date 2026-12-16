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
| Post-Run Hinweise    | –                                   | **`opkg list-changed-conffiles`** nach dem Lauf       | Warnung im Log, Dateien auf der Konsole     |
| Logging              | farbige/ausführliche Ausgabe        | **log-freundlich, neutral**, RAM-Log (`/tmp`)         | gut für Parser                              |
| Mail/Report          | integriert                          | **(entfernt)**, optional via Hook/GUI **geplant**     | reduziert Abhängigkeiten                    |
| Hooks/Blacklists     | –                                   | **geplant**                                           | für feingranulare Policies                  |
| Doku                 | README (engl.)                      | **README (de/en)** + Beispiele                        | inkl. mehrere Risiko-Hinweise               |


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
- **Lizenztexte** – mit `--lic-packages` werden die Lizenzpakete (`*-lic`) installiert, die den installierten Paketen fehlen, und die des Feeds entfernt, die keines davon braucht

---

## Installation

In Tuxbox-Images installiert das opkg-Paket die drei Skripte dieses
Repositorys nach `/usr/bin`: `opkg-upgrade.sh`, `system-update` und
`opkg-autoremove`. Von Hand ist dort nichts zu installieren.

Auf einem anderen opkg-System installiert man sie ebenso, als root, aus
einem Checkout dieses Repositorys:

```bash
# Der Upgrader
install -m 755 opkg-upgrade.sh /usr/bin/opkg-upgrade.sh

# Der Aufrufer für den einfachen Aufruf (optional); er sucht
# opkg-upgrade.sh neben sich, dann im PATH
install -m 755 system-update /usr/bin/system-update

# Nicht mehr benötigte Pakete entfernen (optional; die GUI sucht es hier)
install -m 755 opkg-autoremove /usr/bin/opkg-autoremove
```

`opkg-upgrade.sh --version` gibt danach Namen und Version aus, zum
Beispiel `opkg-upgrade.sh v0.4.1.21`.

---

## Schnellstart

Als root ausführen:

```bash
# Interaktive Aktualisierung
opkg-upgrade.sh

# Automatisch ohne Nachfragen
opkg-upgrade.sh --yes

# Nur prüfen
opkg-upgrade.sh --dry-run

# JSON-Ausgabe
opkg-upgrade.sh --yes --json

# Live-Events als JSONL
opkg-upgrade.sh --jsonl
```

---

## Optionen

| Option                | Kurz | Beschreibung |
|-----------------------|------|--------------|
| `--version`           | `-V` | Version anzeigen und beenden |
| `--yes`               | `-y` | Nicht-interaktiv |
| `--dry-run`           | `-n` | Nur anzeigen |
| `--upgrade-check`     | `-u` | Mit `0` enden, wenn Updates vorliegen, sonst mit `1` (siehe [Exit-Status](#exit-status)) |
| `--list-upgrades`     | `-l` | Aktualisierbare Pakete auflisten und beenden |
| `--quiet`             | `-q` | Keine Konsolenausgabe |
| `--debug`             | `-d` | Debug-Ausgaben |
| `--json`              | `-j` | JSON-Gesamtausgabe |
| `--jsonl`             |      | Live-JSON-Events |
| `--no-backup`         |      | Keine Backups |
| `--no-opkg-update`    |      | Die Feed-Listen vorher nicht aktualisieren (`opkg update`) |
| `--keep-backups`      |      | Backups behalten |
| `--allow-downgrades`  |      | Downgrades erlauben |
| `--allow-kmods`       |      | Kernel/kmod-Updates |
| `--no-recommends`     |      | Empfohlene Pakete nicht installieren |
| `--priority "<Namen>"` |     | Diese Pakete zuerst aktualisieren, in der angegebenen Reihenfolge |
| `--removal-list <FILE>` |    | Die in FILE genannten installierten Pakete entfernen |
| `--lic-packages`      |      | Lizenzpakete (`*-lic`) installieren, die den installierten Paketen fehlen, und die des Feeds entfernen, die keines davon braucht (siehe [Lizenzpakete](#lizenzpakete)) |
| `--log-file <FILE>`   |      | Log-Datei setzen |
| `--backup-dir <DIR>`  |      | Backup-Verzeichnis |
| `--min-disk <KB>`     |      | Mindest-Overlay-Speicher |
| `--min-mem <KB>`      |      | Mindest-RAM |
| `--fallback`          |      | Adresse eines Feeds nachschlagen, der nicht antwortet (siehe unten) |
| `--fallback-hosts`    |      | Wie `--fallback`, und diese Adresse in `/etc/hosts` eintragen |
| `--help`              | `-h` | Hilfe anzeigen und beenden |

Bevor er etwas ändert, fragt ein Lauf jeden Feed an, den eine `src`-
oder `src/gz`-Zeile in `/etc/opkg/*.conf` mit einer `http`- oder
`https`-Adresse nennt. Antwortet einer nicht, endet der Lauf mit
Status `1`. Mit `--fallback` schlägt er vorher die Adresse des
Feed-Rechners nach (`getent`, sonst `ping`), fragt den Feed unter
dieser Adresse an und schreibt den `/etc/hosts`-Eintrag, der helfen
würde, ins Log; der Lauf endet trotzdem. `--fallback-hosts` trägt
diesen Eintrag in `/etc/hosts` ein, sichert die Datei vorher als
`/etc/hosts.opkg-upgrade.bak` und macht weiter, wenn dann jeder Feed
antwortet.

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
| `2` | Der Lauf ist durchgelaufen, aber nicht alles wurde erledigt: Ein Paket konnte nicht aktualisiert, installiert, entfernt oder konfiguriert werden, oder die Entfernungsliste oder die Lizenzpakete ließen sich nicht prüfen |

`--upgrade-check` behält seine eigene Bedeutung: `0`, wenn Updates
verfügbar sind, `1`, wenn nicht. `1` bedeutet auch, dass die Prüfung
selbst fehlgeschlagen ist (die Liste der aktualisierbaren Pakete war nicht
lesbar); der Fehler steht dann auf der Standardfehlerausgabe.

`--dry-run`, `--list-upgrades` und `--upgrade-check` aktualisieren die
Feed-Listen (`opkg update`), außer mit `--no-opkg-update`, und ändern
sonst nichts; sie ignorieren `--fallback` und `--fallback-hosts` mit einer
Warnung. `--dry-run` nennt die Pakete, die es aktualisieren, entfernen
und (mit `--lic-packages`) installieren würde, auch in der
JSON-Zusammenfassung (`removed` und `installed` enthalten die Namen, die
entfernt und installiert würden) und als JSONL-Ereignisse mit dem Status
`dryrun`.

Sobald ein echter Lauf bestätigt ist (mit `--yes`, sobald die Liste der
Updates feststeht), ruft er `opkg configure` auf; das schließt Pakete ab,
die ein unterbrochener Lauf unkonfiguriert hinterlassen hat. Ein
abgelehnter oder nicht bestätigter Lauf ruft es nicht auf, ebenso wenig
`--dry-run`, `--list-upgrades` und `--upgrade-check`. Die Ausgabe von
`opkg configure` geht nur ins Log. Schlägt es fehl oder scheitert der
Aufruf, der die Lizenzpakete installiert, ruft der Lauf es nach den
Upgrades, den Entfernungen und den Lizenzpaketen noch einmal auf;
scheitert dieser zweite Aufruf, zählt das als fehlgeschlagenes Paket
(`opkg-configure`, Grund `configure_failed`) und beendet den Lauf mit
Status `2`.

Der Wrapper `system-update` ist für den einfachen Aufruf gedacht. Er ruft
`opkg-upgrade.sh -y --no-recommends --priority "systemd busybox coreutils" --lic-packages`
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

## Lizenzpakete

Mit `--lic-packages` installiert der Upgrader nach den Upgrades und der
Entfernungsliste die Lizenzpakete (`*-lic`), die den installierten
Paketen fehlen, und entfernt die des Feeds, die keines davon braucht.
Ein Lizenzpaket enthält die Lizenztexte eines Rezepts (der
Bauanleitung, aus der eine Gruppe von Paketen entsteht) unter
`/usr/share/licenses/<Rezept>/`; so trägt eine Box die Lizenztexte der
Software, die auf ihr installiert ist. `system-update` gibt diese Option
immer mit, und kein Argument schaltet sie ab.

opkg allein hält sie nicht passend: Es installiert ein Paket nur, wenn
es genannt wird oder ein installiertes Paket von ihm abhängt oder es
empfiehlt, und das tun für ein Lizenzpaket nur wenige Pakete. Eine Box,
die nur mit opkg aktuell gehalten wird, hat die Lizenztexte der Pakete
nicht, die sie dazubekommt, und behält die der Pakete, die sie verliert.

Der Schritt läuft in jedem echten Lauf mit der Option, auch wenn nichts
zu aktualisieren ist. Auf einer Box, deren Image keine Lizenzpakete
enthält, installiert der erste Lauf die aller installierten Pakete, für
die der Feed eines hat. Bei einem Test-Image mit 424 Paketen waren das
217 Lizenzpakete mit 767 Dateien: etwa 8 MiB entpackt, 1,8 MB zum
Herunterladen. Die Prüfung des freien Speichers zu Beginn eines Laufs
(`--min-disk`) zählt sie nicht mit; ein Lizenzpaket, das nicht mehr
passt, wird nicht installiert, der Lauf endet mit Status `2`, und der
nächste Lauf versucht es erneut.

Für Image-Bauer muss der Feed Folgendes liefern:

- die Lizenzpakete: Der Bau erzeugt sie nur mit
  `LICENSE_CREATE_PACKAGE = "1"` in der Distro- oder lokalen
  Konfiguration, und sie müssen in den Feeds veröffentlicht sein, die
  die Boxen nutzen;
- das Feld `OE:` in jedem Eintrag der Feed-Indizes, das OpenEmbedded
  schreibt; Pakete aus Feeds ohne dieses Feld bekommen nur `<Name>-lic`;
- eine opkg-Konfiguration im Image ohne `option compress_list_files`
  (siehe unten).

Das Image-Feature `lic-pkgs` (in `IMAGE_FEATURES`) bringt die
Lizenzpakete schon ins Image, sodass eine frisch geflashte Box sie von
Anfang an hat; ohne es lädt der erste Lauf sie herunter. Image-Feature
und Option sind zweierlei: Die Option ist für Boxen, die mit opkg
aktuell gehalten werden.

### Welche Lizenzpakete gebraucht werden

Meist heißt ein Lizenzpaket `<Rezept>-lic`, etwa `busybox-lic`. Das
Lizenzpaket eines Bibliotheksrezepts kann stattdessen nach der
Bibliothek heißen; es nennt dann `<Rezept>-lic` unter `Provides`, etwa
`libc6-lic` zum Rezept `glibc`.

Was der Upgrader über den Feed weiß, steht in den Feed-Listen: den
Paketindizes, die `opkg update` ablegt, einer je Feed. Jeder Eintrag
nennt im Feld `OE:` das Rezept, aus dem sein Paket gebaut ist.

- Ein installiertes Paket braucht das Lizenzpaket `<Name>-lic`, wenn
  die Feed-Listen ein Paket dieses Namens haben, sonst das Lizenzpaket
  seines Rezepts: das Paket dieses Rezepts, das `<Rezept>-lic` heißt
  oder es unter `Provides` nennt. Fehlende installiert der Upgrader.
- Pakete, deren Name `-locale-` enthält, auf `-dev`, `-doc`, `-dbg`,
  `-staticdev` oder `-lic` endet oder mit `locale-base-` oder
  `kernel-module-` beginnt, brauchen kein Lizenzpaket, weder
  `<Name>-lic` noch das ihres Rezepts.
- Ein installiertes Lizenzpaket eines Rezepts (wie oben), das kein
  installiertes Paket mehr braucht, entfernt der Upgrader, etwa nachdem
  die Entfernungsliste das letzte Paket seines Rezepts genommen hat.
  Jedes andere `*-lic`-Paket bleibt.
- Nie entfernt er ein Lizenzpaket, das ein installiertes Paket in seinen
  Einträgen der Feed-Listen unter `Pre-Depends`, `Depends` oder
  `Recommends` nennt, unter seinem Namen oder einem Namen, den es
  bereitstellt. Diese Felder lassen den Upgrader nie ein Lizenzpaket
  installieren. opkg selbst weigert sich, ein Paket zu entfernen, das
  die installierte Version eines Pakets unter `Depends` oder
  `Recommends` nennt; die `Pre-Depends` installierter Pakete hält es
  nicht fest. Will der Upgrader ein Lizenzpaket entfernen, das nur die
  installierte Version eines Pakets dort nennt, weigert sich opkg, und
  der Lauf endet mit Status `2`.
- Bei einem installierten Paket, das in den Feed-Listen fehlt, ist das
  Rezept unbekannt: Es braucht nur `<Name>-lic`. Heißt das Lizenzpaket
  seines Rezepts anders, wird es entfernt, wenn die Feed-Listen es noch
  haben und kein anderes Paket es braucht.
- Ein von Hand entferntes Lizenzpaket kommt mit dem nächsten Lauf
  zurück, solange ein Paket installiert ist, das es braucht.
- Enthalten die Feed-Listen keine Lizenzpakete, installiert und
  entfernt der Schritt nichts; die Prüfungen unter „Welche Feed-Listen
  gelesen werden“ gelten trotzdem.

Das sind die Regeln von `lic-pkgs`, angewandt auf die Feed-Listen. Ein
Schritt fehlt, weil die Listen nicht sagen, wie ein Paket hieß, bevor
der Bau es umbenannt hat: Bei einem solchen Paket (etwa `libasound2`,
vom Rezept `alsa-lib` als `libasound` gebaut) versucht `lic-pkgs` das
Lizenzpaket, das nach dem alten Namen heißt, vor dem des Rezepts, und
dieses Paket kann zu einem anderen Rezept gehören. Beim Test-Image oben
wählten beide dieselben 217 Lizenzpakete. Anders als `lic-pkgs` entfernt
der Upgrader auch Lizenzpakete.

### Welche Feed-Listen gelesen werden

Der Upgrader liest die Listen der Feeds, die `src`- und `src/gz`-Zeilen
in `/etc/opkg/*.conf` nennen, den Dateien, die opkg liest; die
Umgebungsvariable `OPKG_CONF_DIR` nennt ein anderes Verzeichnis, und
opkg liest sie ebenfalls. Die Listen liegen in dem Verzeichnis, das das
erste `option lists_dir` dort nennt (wo `opkg update` sie ablegt), sonst
in `/var/lib/opkg/lists`. Die Umgebungsvariable `OPKG_LISTS_DIR` legt
das Verzeichnis nur für den Upgrader fest; opkg liest sie nicht. Mit
`--no-opkg-update` gelten die Listen der letzten Aktualisierung.

- Ein konfigurierter Feed ohne Liste wird im Log vermerkt. Pakete, die
  nur dieser Feed hat, zählen als in den Feed-Listen fehlend, und der
  Schritt entfernt kein Lizenzpaket; der Exit-Status ändert sich
  dadurch nicht.
- Hält opkg die Listen komprimiert (`option compress_list_files`), kann
  der Upgrader sie nicht lesen: Der Schritt installiert und entfernt
  nichts, und der Lauf endet mit Status `2` (Fehler `lic-packages`,
  Grund `lists_compressed`). Da `system-update` die Option immer
  mitgibt, wird dann jede Aktualisierung darüber als fehlgeschlagen
  gemeldet. Ohne die Option legt `opkg update` die Listen unkomprimiert
  ab.
- Lässt sich eine Liste oder eine Konfigurationsdatei nicht lesen,
  installiert und entfernt der Schritt nichts, und der Lauf endet mit
  Status `2` (Grund `lists_unreadable` oder `conf_unreadable`). opkg
  liest dieselben Dateien früher im Lauf; ein solcher Fehler beendet
  den Lauf deshalb meist schon vorher, mit Status `1`.

### Ergebnisse und Fehler

Alle zu installierenden Lizenzpakete gehen in einen Aufruf
`opkg install`; jedes zu entfernende bekommt einen eigenen Aufruf
`opkg remove`. Was erledigt ist, entscheidet die danach gelesene Liste
der installierten Pakete. Diese Liste nennt auch ein Paket, das opkg
entpackt, aber nicht konfigurieren konnte; scheitert der Aufruf
`opkg install`, ruft der Lauf deshalb an seinem Ende noch einmal
`opkg configure` auf. Ein solches Paket zählt als installiert, denn
seine Lizenztexte liegen, sobald opkg es entpackt hat; scheitert dieses
zweite `opkg configure`, endet der Lauf mit Status `2` und nennt den
Fehler `opkg-configure`. Das Log (`--log-file`, sonst
`/tmp/opkg-upgrade.log`) nennt jedes installierte und entfernte
Lizenzpaket und jeden Fehler.

- Ein Lizenzpaket, das danach noch fehlt oder noch installiert ist,
  beendet den Lauf mit Status `2` (Grund `install_failed` oder
  `remove_failed`).
- Lässt sich die Liste der installierten Pakete vor oder nach den
  Änderungen nicht lesen, endet der Lauf mit Status `2` (Fehler
  `lic-packages`, Grund `list_installed_failed`).
- Die JSON-Zusammenfassung nennt die installierten Lizenzpakete unter
  `installed`, die entfernten unter `removed` und jeden Fehler unter
  `failed` mit Namen (`lic-packages` für den Schritt als Ganzes) und
  Grund. `--jsonl` meldet sie als Ereignisse `install` und `remove`,
  einen Fehlschlag des ganzen Schritts als Ereignis `lic-packages`.

Jeder Status `2` oben lässt die GUI die Aktualisierung als
fehlgeschlagen melden, auch wenn alle Upgrades gelungen sind;
`system-update` gibt `some packages failed, see <Logdatei>` aus, und das
Log nennt den Grund.

Ohne `--yes` fragt der Lauf, bevor er Lizenzpakete installiert oder
entfernt, es sei denn, er hat in diesem Lauf schon gefragt. Diese
frühere Frage kam, bevor die Lizenzpakete feststanden; der Schritt
nennt sie, bevor er etwas ändert (mit `--quiet` nur im Log). Ein Nein
beendet den Lauf mit Status `1`; da die Frage nur kommt, wenn vorher
nichts gefragt wurde, hat der Lauf dann kein Paket geändert. Ohne
Terminal, auf dem er fragen kann, endet der Lauf ebenfalls mit
Status `1`.

`opkg-upgrade.sh --dry-run --lic-packages` nennt die Lizenzpakete, die
ein echter Lauf für die gerade installierten Pakete installieren und
entfernen würde; die Upgrades und die Entfernungsliste eines echten
Laufs können das ändern. Wie jeder Lauf mit `--dry-run` aktualisiert es
die Feed-Listen, außer mit `--no-opkg-update`, und ändert sonst nichts.
Nach einem Lauf, dessen Lizenzschritt gelungen ist, nennt
`opkg-upgrade.sh --dry-run --lic-packages --no-opkg-update` kein
Lizenzpaket. `--list-upgrades` und `--upgrade-check` ignorieren die
Option.

`opkg-autoremove` lässt die Lizenzpakete stehen, die der Upgrader
installiert hat: Sie sind mit Namen installiert (`opkg install <Name>`),
und solche Pakete entfernt `opkg-autoremove` nicht (siehe unten).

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

Die Ausgaben unten stammen aus Läufen mit dem Fake-`opkg` aus `tests/`
anstelle des echten, für eine Box namens `hd51` mit drei zu
aktualisierenden Paketen.

**Normale Aktualisierung**
```
$ opkg-upgrade.sh --yes
Device......: hd51
System......: Tuxbox-OS
Version.....: 4.0.32
...
+-----+----------+-----------+-----------+
|   # | Package  | Current   | Update    |
+-----+----------+-----------+-----------+
|   1 | curl     | 7.74.0-r0 | 7.75.0-r0 |
|   2 | libcurl4 | 7.74.0-r0 | 7.75.0-r0 |
|   3 | nano     | 5.4-r0    | 5.6-r0    |
+-----+----------+-----------+-----------+
...
```

Die ersten Zeilen nennen die Box (`uname -n`) und ihr System
(`/etc/os-release`). Wo das Beispiel `...` zeigt, gibt opkg seine
eigenen Zeilen aus: die von `opkg update` vor der Tabelle, die jedes
`opkg upgrade` nach ihr. Eine eigene Zusammenfassung gibt der Upgrader
nicht aus. Sein Log (`/tmp/opkg-upgrade.log` oder die mit `--log-file`
angegebene Datei) hält jeden Schritt fest, darunter eine Zeile wie:

```
2026-12-16 22:53:18 [opkg-upgrade.sh] [INFO] Done: upgraded=3 failed=0 skipped=0 removed=0 installed=0
```

**JSON-Ausgabe**

`--json` gibt am Ende des Laufs eine Zusammenfassung aus, in einer
Zeile; mit `--quiet` ist sie die einzige Ausgabe. Zum Lesen
formatiert:

```
$ opkg-upgrade.sh --yes --quiet --json
{
  "upgraded": [
    {
      "name": "curl",
      "from": "7.74.0-r0",
      "to": "7.75.0-r0"
    },
    {
      "name": "libcurl4",
      "from": "7.74.0-r0",
      "to": "7.75.0-r0"
    },
    {
      "name": "nano",
      "from": "5.4-r0",
      "to": "5.6-r0"
    }
  ],
  "failed": [],
  "skipped": [],
  "summary": {
    "upgraded": 3,
    "failed": 0,
    "skipped": 0
  },
  "transaction": {
    "id": "20261216-225317",
    "backup_dir": "/tmp/opkg-backup"
  },
  "meta": {
    "host": "hd51",
    "script": "opkg-upgrade.sh",
    "version": "0.4.1.21"
  },
  "removed": [],
  "installed": []
}
```

- `upgraded`, `failed` und `skipped` haben je Paket einen Eintrag;
  Einträge in `failed` haben zusätzlich `reason`, Einträge in `skipped`
  haben `name`, `to` und `reason`.
- `summary` zählt sie.
- `transaction` nennt den Lauf und sein Backup-Verzeichnis. Nur ein
  Lauf, der Pakete mit Backups aktualisiert, hat es: Mit `--no-backup`,
  mit `--dry-run` und wenn nichts zu aktualisieren ist, fehlt es.
- `meta` nennt die Box (`uname -n`), das Skript und seine Version.
- `removed` und `installed` nennen die Pakete, die der Lauf entfernt
  und installiert hat (siehe [Entfernungsliste](#entfernungsliste) und
  [Lizenzpakete](#lizenzpakete)).

**Live-Events**

`--jsonl` gibt während des Laufs ein Event je Zeile aus. Mit `--quiet`
sind die Events die einzige Ausgabe; ohne `--quiet` erscheinen auch die
Tabelle und opkgs eigene Zeilen, die von `opkg upgrade` zwischen
`start` und `finish` jedes Pakets.

```
$ opkg-upgrade.sh --yes --quiet --jsonl
{"event":"transaction_start","id":"20261216-225317"}
{"event":"start","package":"curl","old":"7.74.0-r0","new":"7.75.0-r0"}
{"event":"finish","package":"curl","status":"ok"}
{"event":"start","package":"libcurl4","old":"7.74.0-r0","new":"7.75.0-r0"}
{"event":"finish","package":"libcurl4","status":"ok"}
{"event":"start","package":"nano","old":"5.4-r0","new":"5.6-r0"}
{"event":"finish","package":"nano","status":"ok"}
{"event":"transaction_commit","id":"20261216-225317"}
```

`finish` meldet den Status `ok`, `ok_downgrade`, `fail`, `skipped` oder,
mit `--dry-run`, `dryrun`. Weitere Events sind `queue`, `skip`,
`remove`, `install`, `configure`, `lic-packages`, `rollback_start`,
`rollback_complete`, `host_resolved` und `hosts_added`.

---

## ⚠ Sicherheitshinweise

- Kernel-/kmod-Updates nur mit `--allow-kmods` aktivieren
- Backups sichern nur Konfigurationsdateien, keine vollständigen Pakete
- Bei Speicherplatzfehlern erst Platz schaffen, bevor ein erneuter Versuch erfolgt
- JSON/JSONL-Ausgaben sind maschinenlesbar – ideal für Automatisierung

---

## Lizenz

MIT License – siehe [LICENSE](LICENSE)
