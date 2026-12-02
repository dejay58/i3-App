# i3 Cockpit – Native SwiftUI iPhone-App für den BMW i3

> **Direkt-Download der fertigen iPhone-App (`.ipa`):**  
> [**Hier unter Releases `i3Cockpit-unsigned.ipa` herunterladen**](https://github.com/dejay58/i3-App/releases)

Eine schlanke, werbefreie **native iOS-App (SwiftUI, ab iOS 17)** speziell für den **BMW i3 / i3s (60 Ah, 94 Ah, 120 Ah & REx)** auf Basis der offiziellen, kostenlosen **BMW CarData Customer API** (gemäß EU Data Act).

Komplett **ohne eigenen Mac** und **ohne kostenpflichtigen Apple Developer Account** kompilierbar über **GitHub Actions** (`macos-latest` + Xcode).

---

## Was macht i3 Cockpit besser als die MyBMW-App?

- **Ehrliche i3-Reichweite statt Tacho-Schönfärberei:** Direkter Vergleich zwischen realistischer Reichweite (auf Basis deines echten kWh/100-km-Verbrauchs, Winter-Modus & Akku-Alterung) und der BMW-Kombi-Anzeige.
- **Laden & echte Kosten (`Swift Charts`):** Lädt deine Ladevorgänge der letzten 30 Tage von BMW CarData, unterscheidet automatisch AC-Wallbox vs. DC-Schnelllader (CCS) und rechnet deine tatsächlichen Stromkosten in Euro aus.
- **i3 Hochvoltspeicher & SoH-Kalibrierung:** Unterstützt alle i3-Generationen (60 / 94 / 120 Ah, i3s & Range Extender) inkl. Eingabe von **`Batt. Kapa. max`** aus dem kostenlosen BMW-i3-Geheimmenü.
- **Automatische Fahrten-Erkennung:** Berechnet aus Kilometerstand- und SoC-Differenzen automatisch gefahrene Strecken und deinen realen Verbrauch.
- **100 % Direktverbindung ohne Fremdserver:** Spricht direkt vom iPhone mit `customer.bmwgroup.com` und `api-cardata.bmwgroup.com`. Deine Tokens liegen ausschließlich verschlüsselt im **iOS-Schlüsselbund (Keychain)**.
- **Intelligenter Quota-Schutz:** Schont das BMW-Limit von **50 API-Abrufen pro Tag (UTC)** durch lokales Caching von FIN, Fahrzeugbild, Stammdaten und Container-ID (im Alltag kostet ein Refresh nur **1 einzigen Call**).
- **Sofortiger Demo-Modus:** Direkt nach der Installation mit realistischen BMW-i3-Daten testbar – noch bevor die BMW Client-ID eingerichtet ist.

---

## Anleitung: Ohne Mac zur fertigen App auf deinem iPhone

### Schritt 1: Auf GitHub hochladen & `.ipa` automatisch bauen lassen

> **Tipp:** Erstelle das GitHub-Repository als **Public (öffentlich)**. Für öffentliche Repositories stellt GitHub die teuren **macOS-Build-Server mit Xcode zu 100 % kostenlos** bereit! (Es sind keinerlei Zugangsdaten oder Passwörter im Quellcode enthalten.)

1. Erstelle auf [github.com/new](https://github.com/new) ein neues, leeres Repository (z. B. `i3-cockpit-ios`, Sichtbarkeit **Public**).
2. Lade den Inhalt dieses Ordners per Git hoch (unter Windows z. B. in PowerShell / Git Bash):
   ```bash
   cd i3Cockpit-iOS
   git init -b main
   git add .
   git commit -m "Initial commit: i3 Cockpit native SwiftUI app"
   git remote add origin https://github.com/DEIN-BENUTZERNAME/i3-cockpit-ios.git
   git push -u origin main
   ```
   *(Wichtig: Falls du die Dateien statt per `git` im Browser hochlädst, achte darauf, dass auch der versteckte Ordner `.github/workflows/build-ipa.yml` mit hochgeladen wird!)*
3. Öffne in deinem GitHub-Repository oben den Reiter **„Actions“**.
4. Dort startet automatisch der Workflow **„Build iOS App (Unsigned IPA)“** (dauert ca. 2–4 Minuten).
5. Sobald ein grüner Haken erscheint, findest du deine fertige **`i3Cockpit-unsigned.ipa`** direkt rechts auf der Repo-Startseite unter **„Releases“** (oder im Actions-Lauf ganz unten unter *Artifacts*).

---

### Schritt 2: `i3Cockpit-unsigned.ipa` ohne Mac auf dem iPhone installieren

Da die `.ipa` ohne Apple-Entwicklerkonto (99 €/Jahr) gebaut wird, signierst du sie bei der Installation kostenlos mit deiner normalen Apple-ID:

#### Option A: Sideloadly (Windows / Linux – am schnellsten zum Start)
1. Lade [Sideloadly](https://sideloadly.io/) herunter (unter Windows müssen zusätzlich die klassischen Web-Versionen von *iTunes* und *iCloud* von Apple installiert sein, nicht die aus dem Microsoft Store).
2. Aktiviere auf dem iPhone unter **Einstellungen → Datenschutz & Sicherheit → Entwicklermodus** (einmaliger Neustart des iPhones nötig).
3. Verbinde dein iPhone per USB-Kabel, ziehe `i3Cockpit-unsigned.ipa` in Sideloadly, gib deine Apple-ID ein und klicke auf **Start**.
4. Vertraue deinem eigenen Profil einmalig auf dem iPhone unter **Einstellungen → Allgemein → VPN & Geräteverwaltung**.

#### Option B: SideStore / AltStore (Empfohlen für automatisches 7-Tage-Verlängern per WLAN)
- Mit einer kostenlosen Apple-ID läuft jede selbst signierte App nach 7 Tagen ab.
- Richtest du dir einmalig [SideStore](https://sidestore.io/) oder [AltStore](https://altstore.io/) ein, verlängert dein iPhone die App automatisch im heimischen WLAN – ohne das Kabel wieder anstecken zu müssen, und alle gespeicherten Einstellungen bleiben erhalten!

---

## Alternative: Direkt über Apple TestFlight installieren (komplett ohne Mac & ohne PC!)

Wenn du ein **Apple Developer Program Konto (99 €/Jahr)** besitzt, brauchst du weder Mac noch Windows-PC: Der Workflow `.github/workflows/testflight.yml` signiert die App vollautomatisch über Apples Cloud-Signierung und lädt sie direkt in dein **TestFlight** hoch!

1. **Bundle-ID registrieren:** Öffne [developer.apple.com/account/resources/identifiers/list](https://developer.apple.com/account/resources/identifiers/list) → **+** → **App IDs** → **App** → wähle eine eindeutige **Bundle ID** (z. B. `at.dejay58.i3cockpit`) → **Register**. Notiere dir oben rechts auch deine 10-stellige **Team ID**.
2. **App in App Store Connect anlegen:** Öffne [appstoreconnect.apple.com/apps](https://appstoreconnect.apple.com/apps) → **+** → **Neue App** → iOS, Name z. B. `i3 Cockpit`, wähle deine eben erstellte Bundle-ID aus.
3. **API-Schlüssel erzeugen:** Öffne in App Store Connect **Benutzer und Zugriffe → Integrationen → App Store Connect API → Team-Schlüssel** → **+** → Rolle **Admin** *(wichtig für Apples automatische Cloud-Signierung ohne Mac!)* → lade die Datei **`AuthKey_XXXXXX.p8`** herunter und notiere dir **Schlüssel-ID (Key ID)** sowie oben auf der Seite die **Issuer-ID**.
4. **5 GitHub Secrets eintragen:** Öffne in deinem Repo **[Settings → Secrets and variables → Actions](https://github.com/dejay58/i3-App/settings/secrets/actions)** → **New repository secret** und lege diese 5 Secrets an:
   - `APPLE_TEAM_ID` → deine 10-stellige Apple Team-ID
   - `APP_BUNDLE_ID` → deine gewählte Bundle-ID (z. B. `at.dejay58.i3cockpit`)
   - `ASC_KEY_ID` → die Key-ID deines API-Schlüssels
   - `ASC_ISSUER_ID` → die Issuer-ID aus App Store Connect
   - `ASC_KEY_P8` → den kompletten Textinhalt der heruntergeladenen `.p8`-Datei (inkl. `-----BEGIN PRIVATE KEY-----` bis `-----END PRIVATE KEY-----`)
5. **Upload starten:** Gehe in GitHub auf **[Actions → Upload to TestFlight](https://github.com/dejay58/i3-App/actions/workflows/testflight.yml)** → **Run workflow**. Nach ca. 3–5 Minuten Verarbeitung taucht die App direkt in der **TestFlight-App** auf deinem iPhone auf!

---

### Schritt 3: Kostenlose BMW CarData Client-ID verbinden

1. Logge dich am PC oder Smartphone im Browser ins MyBMW-Portal ein:  
   [https://bmw-cardata.bmwgroup.com/customer](https://bmw-cardata.bmwgroup.com/customer) (bzw. über *MyBMW Fahrzeugübersicht → BMW CarData*).
2. Klicke auf **„CarData Client erstellen“** und kopiere dir die angezeigte **Client-ID** sofort in eine Notiz.
3. Klicke darunter auf **„Zugriff auf CarData API anfordern“** (Scope `cardata:api:read`).  
   **Wichtig:** Klicke im BMW-Portal **nicht** auf den Button *„Gerät authentifizieren“* – diesen Schritt übernimmt gleich die App!
4. Warte ca. 60 Sekunden, öffne **i3 Cockpit** auf deinem iPhone → Tab **Setup**, füge deine **Client-ID** ein und tippe auf **„Mit BMW CarData koppeln“**.
5. Tippe auf **„Bei BMW anmelden & Zugriff freigeben“**, bestätige den angezeigten Code – fertig!

---

## Projektstruktur

```text
i3Cockpit-iOS/
├── .github/workflows/build-ipa.yml   # GitHub Actions macOS + Xcode IPA-Pipeline
├── project.yml                       # XcodeGen Projektdefinition (iOS 17+, Swift 5)
└── i3Cockpit/
    ├── Info.plist
    ├── i3CockpitApp.swift
    ├── Models/                       # BMW CarData OpenAPI v1 DTOs, i3-Modelle & Demo-Daten
    ├── Services/                     # OAuth2 PKCE (CryptoKit), iOS Keychain & REST-Client
    ├── Views/                        # Cockpit, Laden (Swift Charts), Fahrten/SoH & Setup
    └── Resources/Assets.xcassets/    # 1024x1024 App-Icon & BMW-i Akzentfarbe
```
