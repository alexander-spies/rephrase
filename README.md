# Rephrase

## 1. Was es tut

Rephrase ist eine Menüleisten-App für macOS. Du markierst Text in einer beliebigen App und drückst ein Tastenkürzel, dann formuliert das lokale Claude Code daraus sauberes Englisch und ersetzt die Markierung damit. Rephrase schickt nie etwas ab und sendet nie Enter.

## 2. Voraussetzungen

- macOS 15 oder neuer und Xcode (installiert unter `/Applications/Xcode.app`).
- Empfohlen: `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`, weil die Command Line Tools auf diesem Mac kaputt sind. Das Makefile setzt `DEVELOPER_DIR` selbst und funktioniert auch ohne.
- Claude Code ist installiert und mit dem Team-Account eingeloggt (`claude` starten, dann `/login`).

## 3. Einmalig ein Signatur-Zertifikat anlegen

Mit einem festen Zertifikat bleibt die Berechtigung „Bedienungshilfen“ über Neubauten hinweg erhalten.

1. Schlüsselbundverwaltung öffnen → Menü „Schlüsselbundverwaltung“ → Zertifikatsassistent → Zertifikat erstellen …
2. Name: `Rephrase Local Signing`
3. Identitätstyp: „Selbst signiertes Stammzertifikat“
4. Zertifikattyp: „Codesignierung“
5. Erstellen.

Das Zertifikat gilt als nicht vertrauenswürdig. Signieren sollte damit trotzdem funktionieren, das Build-Skript findet es auch so. Ohne Zertifikat signiert das Skript ad hoc und warnt laut: Die Berechtigung „Bedienungshilfen“ muss dann nach jedem Build neu erteilt werden. Eine andere Identität wählst du mit der Umgebungsvariable `REPHRASE_SIGN_IDENTITY`.

## 4. Bauen und installieren

```sh
make install
```

Das baut `build/Rephrase.app`, signiert sie, beendet eine laufende Instanz, kopiert die App nach `~/Applications/Rephrase.app` und startet sie. Nur bauen und signieren: `make app`.

Beim ersten Signieren mit dem neuen Zertifikat fragt macOS eventuell, ob `codesign` den Schlüssel aus dem Schlüsselbund verwenden darf. Dann das Schlüsselbund-Passwort (meist das Anmeldepasswort) eingeben und „Immer erlauben“ wählen, sonst kommt die Frage bei jedem Build wieder.

## 5. Erster Start

- Berechtigung „Bedienungshilfen“ erteilen (Menü → Bedienungshilfen erlauben …) und Rephrase in den Systemeinstellungen aktivieren. Solange sie fehlt, weist Rephrase beim Start darauf hin.
- Zugriff auf die Zwischenablage erlauben: macOS fragt beim Start von Rephrase einmal nach. Danach in Systemeinstellungen → Datenschutz & Sicherheit für Rephrase „Immer erlauben“ wählen. Sonst kann macOS beim Kürzel erneut fragen, oder Rephrase bricht ab, ohne die Zwischenablage anzufassen.
- Mitteilungen erlauben, denn Rephrase meldet Probleme per Mitteilung.
- Optional im Menü „Beim Login starten“ einschalten.

## 6. Benutzung

1. Text markieren.
2. `⌃⌥K` drücken. Der Hinweis am Mauszeiger zeigt, dass Rephrase arbeitet, und gibt Meldungen aus. Das Menüleisten-Symbol pulsiert währenddessen; danach steht der englische Text an der Stelle der Markierung.

Ist das Rephrase-Symbol hinter anderen Menüleisten-Symbolen verborgen, mit gedrückter ⌘-Taste nach rechts ziehen oder unter Systemeinstellungen → Menüleiste (ab macOS 26) andere Symbole ausblenden. Das Menü braucht man für „Letztes Ergebnis kopieren“.

Menüeinträge:

- Letztes Original kopieren
- Letztes Ergebnis kopieren
- Prompt bearbeiten …
- Stilbeispiele bearbeiten …
- Einstellungen bearbeiten …
- Ordner im Finder zeigen
- Bedienungshilfen erlauben … (nur sichtbar, solange die Berechtigung fehlt)
- Beim Login starten
- Kürzel: ⌃⌥K (nur Anzeige)
- Rephrase beenden

Mentions: Beim Ersetzen wird aus einer Mention reiner Text. Also erst umformulieren, dann mentionen.

## 7. Anpassen

Alles liegt in `~/Library/Application Support/Rephrase/`. Bestehende Dateien überschreibt Rephrase nie.

- `prompt.md`: der System-Prompt (englisch).
- `examples.md`: Stilbeispiele.
- `config.json`: Einstellungen, alle Felder optional.

| Feld | Bedeutung | Default |
| --- | --- | --- |
| `claudePath` | Pfad zu `claude`; ohne Angabe sucht Rephrase an den üblichen Orten | nicht gesetzt |
| `model` | Claude-Modell | `sonnet` |
| `timeoutSeconds` | Zeitlimit pro Umformulierung in Sekunden (größer 0 und höchstens 600) | `30` |
| `hotkey` | Tastenkürzel | `ctrl+option+k` |

Beim `hotkey` gilt: Modifier sind `ctrl`/`control`, `opt`/`option`/`alt`, `cmd`/`command` und `shift`, mindestens einer ist Pflicht. Tasten sind `a`–`z`, `0`–`9` und `space`. Beispiel: `cmd+shift+space`.

Änderungen an `config.json` brauchen einen Neustart von Rephrase. `prompt.md` und `examples.md` gelten ab der nächsten Umformulierung. Ungültige Felder in `config.json` fallen einzeln auf den Default zurück. Ist die Datei kein gültiges JSON oder enthält sie kein JSON-Objekt, gelten für alle Felder die Defaults.

## 8. Fehlerbehebung

| Meldung | Abhilfe |
| --- | --- |
| Rephrase braucht die Berechtigung „Bedienungshilfen“. Menü → Bedienungshilfen erlauben … | Menüeintrag wählen und Rephrase in den Systemeinstellungen unter Datenschutz & Sicherheit → Bedienungshilfen aktivieren. Bei ad hoc signierten Builds nach jedem Build neu. |
| Rephrase braucht dauerhaften Zugriff auf die Zwischenablage. In Systemeinstellungen → Datenschutz & Sicherheit für Rephrase „Immer erlauben“ wählen. | Genau das tun. Fehlt Rephrase dort, Rephrase neu starten und die Rückfrage von macOS beantworten, dann erscheint es in der Liste. |
| Kein Text markiert. | Text markieren, dann das Kürzel drücken. |
| Claude Code nicht gefunden. Pfad in config.json unter claudePath eintragen. | `which claude` im Terminal ausführen und den Pfad in `config.json` unter `claudePath` eintragen, dann Rephrase neu starten. |
| Claude Code ist nicht eingeloggt. Im Terminal claude starten und /login ausführen. | Genau das tun. |
| Claude hat nicht rechtzeitig geantwortet. Dein Text ist unverändert. | Erneut versuchen oder `timeoutSeconds` in `config.json` erhöhen. |
| Claude hat keinen Text geliefert. Dein Text ist unverändert. | Erneut versuchen; hilft das nicht, den Prompt prüfen. |
| Umformulieren fehlgeschlagen: … | Die Meldung nennt den Grund. Meist hilft ein Test von `claude` im Terminal. |
| Fenster gewechselt, nichts eingefügt. Ergebnis im Menü unter „Letztes Ergebnis kopieren“. | Menü → Letztes Ergebnis kopieren und selbst einfügen. |
| Mention ist jetzt nur Text, bitte neu setzen. | Die Mention an der Stelle neu eingeben. |
| Formatierung ging verloren. | Formatierung im Zielfeld neu setzen. |
| config.json: … Für ungültige Angaben gelten die Standardwerte. | Das genannte Feld in `config.json` korrigieren und Rephrase neu starten. |
| Das Kürzel ist schon belegt. Anderes Kürzel in config.json eintragen und Rephrase neu starten. | Unter `hotkey` ein freies Kürzel eintragen. |
| Support-Ordner ließ sich nicht anlegen. Rephrase nutzt den eingebauten Prompt und die Standardwerte. | Rechte an `~/Library/Application Support/` prüfen, dann Rephrase neu starten. |
| „Beim Login starten“ ließ sich nicht umstellen: … | Die Meldung nennt den Grund. Rephrase sollte aus `~/Applications` oder `/Applications` laufen (`make install` legt es nach `~/Applications`). Sonst unter Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen prüfen. |
