# 1.3.1 – SoC-Datenweg und sparsame manuelle Aktualisierung

## Befund
Der ausgewertete Laufzeitexport enthielt eine erfolgreiche Antwort mit einem älteren SoC aus dem Batteriemanagement. Die beiden anderen SoC-Felder hatten weder Wert noch Zeitstempel. Alle drei relevanten SoC-Felder waren im verwendeten Container enthalten; kein fehlender SoC-Descriptor als Ursache nachgewiesen. Die konkrete Ursache für den Unterschied zu My BMW ist nicht abschließend nachgewiesen.

## Technische Änderungen
- CarData-GETs fordern `.reloadIgnoringLocalAndRemoteCacheData`, `Cache-Control: no-cache, no-store, max-age=0` und `Pragma: no-cache` an. Kein neuer Container und keine zusätzliche Vergleichsanfrage nötig.
- HTTP-Response-Metadaten Date, Age und Cache-Control werden zusätzlich ins lokale Laufzeitlog geschrieben (keine Authorization-Header). Das ermöglicht die weitere Cache-Abgrenzung. Die Änderung ist vorsorgliche Härtung; ein Cache als bisherige Ursache ist nicht bewiesen. Ein Server muss dadurch keine neue Fahrzeugmessung erzeugen.
- Reproduzierbarer Netzwerkpfad-Test mit abgefangenem URLProtocol-Transport, ohne BMW-Konto oder echte Netzverbindung: zwei Anfragen, wechselnde SoC-Antwort, Cache-Policy/Header, lokale Kontingentzählung und Metadatenlog.
- Gemeinsame SoC-Auswahl: neuester gültiger Wert 0–100, bei identischem Zeitstempel angezeigter SoC bevorzugt. NaN, unendliche Zahlen und unplausible Werte werden verworfen. Ältere oder undatierte Antworten überschreiben keinen neueren datierten SoC.
- Keine erfundene Hochrechnung und kein Ersatz durch Ziel-SoC oder SoC vom Fahrtende.
- Leere/unverwertbare Antworten bleiben Fehler statt neuer Snapshot mit scheinbar aktuellem Prozentwert. Bereits gespeicherte Werte behalten ihren ursprünglichen Zeitstempel. Ohne verwertbaren SoC und ohne alten belegten SoC wird kein 0-%-Snapshot erzeugt.
- Fehlende oder ältere einzelne Felder überschreiben nicht mehr vorhandene neuere Felder.

## Verbrauch
- Normaler manueller Fahrzeugabruf hängt keine fällige 12-V-, Ladehistorien-, Bild- oder tägliche Metadaten-Aktualisierung mehr an. Fehlende Basisdaten können bei Ersteinrichtung weiterhin geladen werden.
- Im eingerichteten störungsfreien Zustand mit gespeicherter Container-ID und Basisdaten ist eine CarData-Fahrzeuganfrage vorgesehen. Einrichtung, Fehlerbehebung und Auth-Retry können zusätzliche Requests benötigen; keine absolute Ein-Call-Garantie.
- Zusatzdaten bleiben über ihre expliziten Bedienelemente und im automatischen Zeitplan erreichbar; 12 V automatisch höchstens einmal pro Wien-Kalendertag, manuell nach Bedarf.
- Verbrauch pro Aktualisierung wird sichtbar und im Laufzeitlog als Abrufbilanz ausgegeben.

## Sichtbarkeit
- Alle acht Designs zeigen die eigene SoC-Datenzeit, Alter, Quelle und Serverabfragezeit getrennt.
- „Keine neuere SoC-Meldung“ wird vom erfolgreichen HTTP-Abruf unterschieden.
- Die alte Überschrift „Auto: …“ heißt „Neuester Feldwert“; sie belegt ausdrücklich nicht die Aktualität aller Messwerte.

## Grenzen und Prüfung
Die Regressionstests enthalten die nicht-identifizierende SoC-Struktur des gemeldeten Problems. Netzwerk- und iOS-Prüfungen laufen im Cloud-Workflow. Ein erfolgreicher Build beweist nicht, dass BMW nach der Installation tatsächlich neuere Daten liefern wird. Kein direkter Zugriff auf die BMW-Sitzung des iPhones im Entwicklungsarbeitsbereich; keine Live-Abfrage des Nutzerfahrzeugs durchgeführt.

Offizielle BMW-Dokumentation: https://bmw-cardata.bmwgroup.com/customer/public/api-documentation (Updatebedingungen je Datenpunkt, Zeitstempel und GET pro Container). Streaming ist ein gesonderter Datenweg und wird in dieser Korrektur nicht ungefragt aktiviert; bestehende Kopplung/Scopes bleiben erhalten.
