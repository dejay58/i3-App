# i3 Cockpit 1.2.0 – vorbereiteter Stand

## Abrufe und Kontingent
- Auf der Startseite: „Heute noch X von 50 Abrufen“ mit Fortschrittsanzeige. Das ist der lokale Zähler dieser Installation, nicht ein von BMW bestätigter Restwert für andere Apps/Geräte.
- Automatische BMW-CarData-Abrufe nur von 08:00 bis vor 20:00 Uhr Europe/Vienna (mit Sommer-/Winterzeit).
- Öffnen und Vordergrund teilen sich einen Mindestabstand von 30 Minuten. Abrufversuche werden je Fahrzeug gespeichert, damit ein Neustart nach einem Fehler den Abstand nicht zurücksetzt.
- Hintergrund frühestens stündlich im Zeitfenster; iOS entscheidet über die tatsächliche Ausführung. Keine garantierten stündlichen Abfragen.
- Fünf Abrufe bleiben für manuelle Aktionen reserviert. Auch jeder einzelne nachfolgende CarData-Aufruf prüft bei automatischen Aktualisierungen Zeitfenster und Reserve.
- 12-V-Zusatzdaten frühestens alle vier Stunden; Ladehistorie alle zwei Stunden bzw. nach Ladeende frühestens nach 30 Minuten und nur bei ausreichendem Kontingent. Keine automatische Reifendiagnose mehr.
- Manuelles Aktualisieren ist außerhalb des Zeitfensters weiterhin möglich. Der Kontingenttag folgt wie bisher UTC; ein Updatecheck ist kein BMW-Aufruf.

## Fahrten und Orte
- Gruppierte Rundfahrten zeigen Start – am weitesten entfernten bekannten BMW-Zwischenpunkt – Ende. Es werden keine nicht aufgezeichneten Strecken oder Zwischenstopps erfunden.
- Kartenansicht zeigt zusätzlich diesen bekannten Zwischenpunkt, sofern vorhanden.
- Eigene Ortsnamen über Fahrtkarte → „Eigenen Namen vergeben“ oder Setup → „Eigene Orte“. Fester Umkreis 100 m, bei Überlappung gilt der nächste benannte Punkt. Namen sind später änderbar/löschbar; Koordinaten bleiben unverändert.
- Ortsnamen und Rundfahrt-Zusammenfassung erscheinen auch im CSV-Export.

## Cockpit und Laden
- Modellüberschrift BMW i3; keine ungeprüfte Farbangabe.
- Realistische Reichweite nutzt den letzten plausiblen Fahrtverbrauch; Schätzcharakter und Ersatzwert werden kenntlich gemacht. Kälteumschaltung bleibt erhalten.
- Keine Reifen-, Ladeziel- oder nicht steuerbaren Klimaelemente auf dem Cockpit.
- Türen, Verriegelung und Fenster verwenden gemeldete Zustände; fehlende Daten bleiben unbekannt.
- Lade-KPIs, Diagramm und Liste verwenden denselben Filter: 24 Stunden / 7 Tage / 30 Tage / laufender Monat / letzte 12 Monate.
- Diagramm wahlweise Balken/Linie sowie Energie/Kosten. Fehlende historische Abdeckung und geschätzte Kosten werden kenntlich gemacht.
- Abgerufene Ladevorgänge bleiben lokal je Fahrzeug archiviert. BMW liefert weiterhin nur den angefragten 30-Tage-Ausschnitt; frühere Jahre werden nicht rückwirkend erfunden. Deshalb keine pauschale Gesamtstatistik mit behaupteter Vollständigkeit.

## Designs und begrenzte Konfigurationsupdates
- Drei auswählbare Oberflächen: Electric, Atelier (hell/warm/Serif) und Night Drive (dunkel/Limette/digitale Instrumente). Gleiche Daten und Funktionen.
- Setup → Design & Konfigurationsupdates.
- Updateprüfung beim Aktivieren und alle 30 Minuten im Vordergrund gegen `Config/app-config.json` im Repository. Offline bleibt der gespeicherte Stand aktiv.
- Angebot mit Release Notes und ausdrücklicher Übernahme. Zulässig sind ausschließlich das bekannte JSON-Schema, vorbereitete Designauswahl und validierte Akzentfarbe. Keine Skripte, ausführbaren Downloads oder beliebiger Swift-Code.
- Neue native Funktionen benötigen weiterhin einen TestFlight-Build. Konfigurationen mit höherer Mindest-App-Version werden nicht angewendet.
- Für ein Konfigurationsupdate die Manifest-Revision erhöhen; Ausgangsrevision ist 1. Eigene ausdrücklich gewählte Designs haben Vorrang vor einem Manifest-Standarddesign.

## Prüfstand
- 57 Modelltests unter Swift 6.0.3 im Swift-5-Sprachmodus erfolgreich.
- Syntaxprüfung aller Swift-Quelldateien erfolgreich.
- Neue Orts- und Konfigurationsdienste zusätzlich mit Modell-/Store-Testhülle typgeprüft. Diese Prüfung ersetzt keinen iOS-/SwiftUI-Build.
- Workflow-YAML, Manifest-JSON und `git diff --check` ohne Fehler.
- **Noch nicht erfolgt:** vollständige Xcode-Archivierung, Signierung, Apple-Upload und Laufzeittest dieser Version auf einem iPhone.
- Für den Cloud-Build muss der vorbereitete Stand ins Repository gepusht werden; in dieser Arbeitsumgebung ist aktuell kein GitHub-Schreibcredential vorhanden.

## Vorheriger Upload und weitere Builds
- Version 1.1.3: GitHub-Run 47147502257 erfolgreich einschließlich Signierungs-/Uploadschritt. Apple-Verarbeitung/TestFlight-Freigabe ist damit nicht separat bestätigt.
- Version 1.2.0: Workflow vorbereitet; Intel mit `allow_older_sdk: true` ist ausdrücklich zulässig. Der bekannte SDK-Hinweis kann dabei weiterhin auftreten.
- Nächtlicher SDK-27-Versuch bleibt auf 03:00 UTC geplant, mit Vermeidung eines erneuten Uploads desselben bereits erfolgreich mit SDK 27 hochgeladenen Commits.
- Die neue 1.2.0-Konfiguration ist erst nach Push veröffentlicht und erst nach Installation des zugehörigen nativen Builds nutzbar.
