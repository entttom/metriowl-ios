# MetriOwl für iOS und iPadOS

Die Begleit-App für Teams, die [MetriOwl](https://metriowl.com) nutzen: Reviews und Support-Konversationen
beantworten, Entwürfe freigeben, die Zahlen des Tages sehen und Ende-zu-Ende verschlüsselte Mitteilungen erhalten. Die
Verwaltung bleibt in der Weboberfläche.

Swift 6, SwiftUI, iOS und iPadOS ab 26, Xcode 26. Arbeitet mit jeder MetriOwl-Instanz ab API-Stand 1 (`GET /api/v1/meta`).

**Stand:** in Entwicklung (Stufe 2 des Mobil-Plans). Noch nicht im Store.

[English](README.md)

## Spezifikation

Das Verhalten beider Apps ist im Server-Repository festgelegt, nicht hier:

- Specs der Apps: `openspec/changes/add-mobile-apps/specs/mobile/app-*` in
  [entttom/metriowl](https://github.com/entttom/metriowl) (nach der Veröffentlichung: `openspec/specs/mobile/`)
- Vertrag des Servers: `openspec/specs/mobile/` (Geräte-Anmeldung, Geräte-Push, Push-Relay, Server-Kompatibilität) und
  die OpenAPI-Beschreibung der REST-API
- Gemeinsame Vertragsdateien (Operationsliste, Push-Testvektoren, Gestaltungsvorgaben): `docs/mobile/` im
  Server-Repository

## Bauen und prüfen

Voraussetzungen: Xcode 26 oder neuer, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
make open     # MetriOwl.xcodeproj aus project.yml erzeugen und öffnen
make check    # was die CI prüft: erzeugte Dateien aktuell, Build, alle Tests auf einem iPhone- und einem iPad-Simulator
```

`make check` legt die Simulatoren „MetriOwl Test iPhone“ und „MetriOwl Test iPad“ mit der neuesten iOS-Version an und
fährt sie danach wieder herunter.

Nutzungsanalyse und „Hilfe und Feedback“ nutzen [metriowl-swift](https://github.com/entttom/metriowl-swift) und gehen an
die eigene MetriOwl-Instanz der Hersteller, nie an die des Teams. Sie bleiben aus, bis `MetriOwlTelemetryKey` und
`MetriOwlTelemetryHost` (eine https-Adresse) in `project.yml` gesetzt sind.

## Aufbau

| Pfad | Inhalt |
|---|---|
| `App/` | App-Ziel: Einstieg, Assets, Info.plist |
| `Widgets/`, `NotificationService/` | Widget-Erweiterung und Erweiterung für Mitteilungen (entschlüsselt die Mitteilungen) |
| `Packages/MetriOwlKit/` | `Core` (API-Client, Anmeldung, Schlüsselbund, Cache, Push-Entschlüsselung), `Strings` (Englisch und Deutsch), `DesignSystem`, je ein Modul pro Bereich, `AppShell` |
| `Contract/` | Kopien des gemeinsamen Vertrags aus dem Server-Repository (`docs/mobile/`): Operationsliste, Testvektoren für Push, Farben, Eule |
| `Localization/translations.json` | Deutscher Text zu jedem Schlüssel; `scripts/l10n.py` baut daraus den String-Katalog |
| `scripts/` | Generatoren (`operations.py`, `colors.py`, `l10n.py`) und `test.sh` |

## Regeln für dieses Repository

- **Keine Geheimnisse im Repository.** Signaturschlüssel, Store-Zugangsdaten, Relay-Schlüssel, API-Tokens und Adressen
  von Instanzen stehen nie in Code, Tests, Fixtures oder Protokollen. Geheimnisse der CI liegen nur in den Secrets von
  GitHub Actions.
- Commits nur mit der noreply-Adresse von GitHub.
- Jeden Text gibt es auf Deutsch und Englisch; jede Ansicht funktioniert in Hell, Dunkel und Automatisch.
- Die App protokolliert keine Inhalte, Tokens oder Adressen von Instanzen.

## Sicherheit

Mitteilungen werden auf der MetriOwl-Instanz für dieses Gerät verschlüsselt (RFC 8291) und passieren das Push-Relay
(`push.metriowl.com`) sowie Apple und Google nur verschlüsselt. Das lässt sich in diesem Code nachprüfen, und die App
lässt sich mit eigenem Relay selbst bauen.

## Lizenz

[Elastic License 2.0](LICENSE). Der Name „MetriOwl“ und das Eulen-Logo sind nicht Teil der Lizenz.
