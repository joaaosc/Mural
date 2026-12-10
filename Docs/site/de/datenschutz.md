---
title: Datenschutzerklärung von Buvard
lang: de
permalink: /de/datenschutz/
---

Gültig seit dem 26. November 2026.

Diese Erklärung gilt für die Mac-App Buvard und den Buvard-Editor, den darin enthaltenen Texteditor.
Für diese Erklärung ist João Pedro Costa verantwortlich. Kontakt per E-Mail an [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## Kurz zusammengefasst

- **Der Entwickler erhebt keine Daten über dich.** Buvard hat keinen eigenen Server, kein Konto, keine Anmeldung,
  keine Werbung, keine Telemetrie und keine Analyse durch Dritte. Auf Seiten des Entwicklers gibt es keinen Ort,
  an den deine Daten gelangen könnten. Der Entwickler kann deine Boards nicht sehen.
- Deine Boards bleiben **auf deinem Mac** und, wenn du iCloud verwendest, **in deinem iCloud-Konto**.
- Einige Funktionen kommunizieren mit **Apple-Diensten** (Wetter, Karten, Apple Music, Büchersuche, iCloud,
  App Store). Wenn du einen Link auf ein Board setzt, kommuniziert die App außerdem mit **der Website des Links
  und den Zielen, auf die er verweist**. Welche Daten dabei jeweils übermittelt werden, steht weiter unten.

## Wo deine Daten gespeichert werden

- **Auf deinem Mac**

  Boards, Karten, Kopien eingefügter oder importierter Dateien, Link-Vorschauen, Albumcover
  und Einstellungen liegen im App-Ordner innerhalb des geschützten Bereichs (Sandbox), den macOS dafür
  reserviert (`~/Library/Containers/com.joaocosta.Mural`). Der Buvard-Editor hat einen eigenen Ordner
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). Beide Apps verwenden einen gemeinsamen Ordner, um Text
  vom Editor auf ein Board zu übertragen. Beim Start löscht die App dort verbliebene Daten, die älter als einen
  Tag sind.
- **Aufbewahrung auf deinem Mac**. Die App speichert Dateien für Link-Vorschauen und Albumcover auf dem
  Laufwerk. Kartenausschnitte und Wettervorhersagen werden im Arbeitsspeicher außerhalb des Board-Pakets
  aufbewahrt.
- **In deiner iCloud (CloudKit)**. Wenn du ein Board teilst, wird es in die private Datenbank deines Kontos
  hochgeladen, damit es auf deinen anderen Macs erscheint. Personen, die die Einladung annehmen, greifen über
  die geteilte Datenbank darauf zu.
- **In deinem iCloud Drive**. Ist „Kopien in iCloud Drive sichern“ unter Buvard › Einstellungen… › Allgemein aktiviert,
  enthält der Buvard-Ordner eine `.mural`-Kopie jedes deiner Boards, auch der nicht geteilten. Die Einstellung
  ist standardmäßig aktiviert und kann ausgeschaltet werden. Boards, die du von anderen Personen erhalten hast,
  werden nicht kopiert.
- **Verweise auf Dateien oder Ordner auf dem Mac** lassen sich nur auf dem ursprünglichen Mac öffnen. Beim
  Teilen über CloudKit kann die Karte mitgeteilt werden, der Pfad und die Zugriffsberechtigung für die
  Originaldatei werden jedoch ausgelassen.
- **Spotlight**. Buvard stellt die Namen deiner Boards für die Spotlight-Suche auf diesem Mac bereit. Der Index
  enthält weder Karteninhalte noch Boards, die du von anderen Personen erhalten hast.

iCloud und iCloud Drive sind Apple-Dienste in deinem Konto. Der Entwickler hat keinen Zugriff darauf.

## Von der App verwendete Apple-Dienste

Diese Anfragen gehen direkt von deinem Mac an Apple. Der Entwickler erhält sie nicht. Für sie gilt die
[Datenschutzerklärung von Apple](https://www.apple.com/de/legal/privacy/).

- **Wetter (WeatherKit)**

  Um die Vorhersage auf einer Wetterkarte anzuzeigen, sendet die App die Koordinaten
  (Breiten- und Längengrad) des Ortes, den du auf der Karte ausgewählt hast. Der Standort deines Mac wird nicht
  verwendet, denn Buvard fragt nicht nach Standortzugriff. Das Dienstlogo wird von einer von Apple angegebenen
  Adresse geladen.
- **Karten (MapKit)**

  Der von dir eingegebene Suchtext für einen Ort, die Anfrage für das Kartenbild einer
  Kartenkarte und, wenn du einen kurzen Karten-Link einfügst, die Abfrage dieses Links bei `maps.apple.com`.
- Buvard nutzt **Apple Music (MusicKit)** für die Wiedergabe, für Kataloganfragen zu Alben, Titeln und Playlists
  und zum Wiederfinden der Playlists aus deiner Mediathek, die du auf ein Board gelegt hast. Dafür
  wird dein von macOS verwaltetes Apple-Music-Konto verwendet. Für die Wiedergabe ist ein Apple-Music-Abo
  erforderlich. Die App speichert keine Audiodateien. Albumcover werden von einer von Apple zurückgegebenen
  Adresse geladen, nur auf deinem Mac gespeichert und beim Teilen eines Boards nicht an andere Personen
  weitergegeben. Der Buvard-Editor verwendet das Netzwerk ausschließlich für die Suche im Apple-Music-Katalog.
- **Büchersuche**

  Wenn du nach einem Buch suchst, werden der eingegebene Suchbegriff (bis zu 120 Zeichen) und
  das Land der Region deines Mac ohne Cookies und Kontodaten an Apples Suche (`itunes.apple.com`) gesendet.
- **iCloud und Teilen (CloudKit)**. Eingeladene Personen und Personen mit dem Link, wenn der Linkzugriff
  aktiviert ist, können die Board-Inhalte sehen und Änderungen verfolgen. Dazu gehören Notizen, Kontakt- und
  Erinnerungsdetails auf dem Board sowie Adressen entfernter Bilder. Dateien für Link-Vorschauen und Albumcover
  bleiben auf dem Mac. Neue Einladungen gewähren nur Lesezugriff. Ältere Einladungen können in iCloud noch mit
  Bearbeitungszugriff angezeigt werden, obwohl diese Buvard-Version alle erhaltenen Boards schreibgeschützt
  öffnet.
- **Standortdaten in Fotos und Videos**. Vor dem Senden von Fotos und Videos über CloudKit entfernt Buvard
  Standortdaten, die in den Metadaten erkannt werden. Das Original bleibt auf deinem Mac. Schlägt das Entfernen
  fehl, zeigt die App einen Hinweis an und lässt die Datei von der Synchronisierung aus. Die vollständige
  iCloud-Drive-Kopie kann die ursprünglichen Standortdaten enthalten.
- **Kaufprüfung (StoreKit)**

  Beim Start fragt die App den App Store, ob diese Kopie gekauft wurde. Bei einem
  Problem wiederholt eine Taste in den Einstellungen die Prüfung. Dabei kann dein Passwort abgefragt werden.
  Das Ergebnis dient ausschließlich dazu, einen Hinweis anzuzeigen. Deine Boards bleiben zugänglich.

Wenn du in den Systemeinstellungen das Teilen von Analysedaten mit App-Entwicklern aktiviert hast, kann Apple
dem Entwickler Absturzberichte und aggregierte Nutzungszahlen anzeigen, die dich nicht identifizieren. Das ist
deine Entscheidung und wird von Apple erledigt, nicht von der App.

## Websites Dritter und in der App geöffnete Seiten

- **Link-Vorschau**. Wenn eine Karte angezeigt wird, kann Buvard die Seite, das Bild und Symbole von Websites
  anfordern, auf die der Link oder die Seite verweist. Die Server erhalten die IP-Adresse deiner Verbindung,
  die angeforderte Adresse, bis zu fünf bevorzugte Sprachen deines Mac und die standardmäßige
  Netzwerkidentifikation des Systems. Buvards eigene Anfragen verwenden keine Cookies, gespeicherten
  Zugangsdaten oder den Systemcache. Lokale Netzwerkadressen werden blockiert, auch bei Weiterleitungen. Fehlt
  der Titel, kann macOS eine Ersatzanfrage ohne Laden von Bildern oder Symbolen stellen. Diese Anfrage kann vor
  der Prüfung einer Weiterleitung ins lokale Netzwerk folgen. Buvard verwirft das Ergebnis, wenn das endgültige
  Ziel nicht öffentlich ist. „Vorschau aktualisieren“ im Kartenmenü ruft die Vorschau erneut ab.
- **In der App geöffnete Seite**

  Wenn du eine Link-Karte öffnest, wird die Seite wie in einem Browser geladen
  und die Website sieht, was sie auch in einem Browser sehen würde. Cookies und Website-Daten bleiben nur
  während des Öffnens der Seite im Arbeitsspeicher und werden nicht auf deinem Mac gespeichert.
- Wie die Website mit diesen Daten umgeht, hängt von ihrer eigenen Datenschutzerklärung ab.

**Von anderer Stelle erhaltene Boards** (aus einer Datei importiert oder per Einladung erhalten) rufen erst
Vorschauen, Cover, Wetter oder Karten aus dem Internet ab, wenn du es für dieses Board erlaubst.

## Von der App angefragte Berechtigungen

macOS fragt erst nach, wenn du die betreffende Funktion verwendest. Du kannst jede Berechtigung später unter
Systemeinstellungen › Datenschutz & Sicherheit ändern.

- Mit **vollem Zugriff auf Kalender** kann Buvard die von dir ausgewählten Ereignisse auf einem Board anzeigen und bei
  Änderungen wiederfinden. Ereignisse werden nur gelesen und niemals geändert.
- Mit **vollem Zugriff auf Erinnerungen** kann Buvard die von dir ausgewählten Erinnerungen auf einem Board anzeigen und
  die von dir auf der Karte markierte Erinnerung als erledigt oder nicht erledigt markieren. Wenn du die
  Karte löschst, wird die Erinnerung nicht gelöscht.
- Der Zugriff auf **Apple Music** ermöglicht die Wiedergabe und Anzeige von Titeln aus Alben und Playlists auf
  einem Board. Buvard fragt die Playlists ab, um die aus deiner Mediathek stammenden zu finden.
- Die **Automation der App Kurzbefehle** listet deine Kurzbefehle nach Name, Untertitel, Farbe und Ordner auf,
  damit du einen für ein Board auswählen kannst. Über diesen Zugriff führt die App keine Kurzbefehle aus,
  erstellt oder ändert sie. Die Taste „Ausführen“ auf einer Karte bittet die App Kurzbefehle, den Kurzbefehl
  auszuführen, und zwar nur auf deinen eigenen, nicht importierten Boards.
- **Von dir ausgewählte Dateien und Ordner**

  Die App öffnet oder sichert nur die Dateien und Ordner, die du
  im Systemfenster auswählst oder auf die App ziehst.
- **Fotos**

  Über die System-Fotoauswahl erhält die App nur die Fotos und Videos, die du auswählst. Die App
  fragt nicht nach Zugriff auf deine Fotomediathek.
- Die App **fragt nicht** nach Zugriff auf Standort, Kontakte, Kamera oder Mikrofon. Um eine Kontaktkarte zu
  erstellen, füge einen Kontakt ein oder wähle eine vCard-Datei aus.

## So löschst du deine Daten

- Um **ein Board** zu löschen, wähle Datei › Board löschen… oder öffne das Kontextmenü per Rechtsklick auf das Board. Es wird in den Papierkorb deines
  Mac verschoben. Leere den Papierkorb, um es endgültig zu löschen. Ein gelöschtes Board wird auch aus iCloud
  (CloudKit) entfernt. Wenn „Kopien in iCloud Drive sichern“ aktiviert und iCloud Drive verfügbar ist, wird auch die
  Kopie im Ordner „Buvard“ in iCloud Drive in den Papierkorb verschoben; ist die Einstellung ausgeschaltet (oder
  iCloud Drive nicht verfügbar), bleibt eine vorhandene Kopie dort — einschließlich möglicher ursprünglicher
  Standortmetadaten — und muss im Finder gelöscht werden.
- **Teilen beenden**. Verwende im Teilen-Bereich „Personen verwalten…“, um Eingeladene zu entfernen oder den
  öffentlichen Link auszuschalten. „Aus iCloud entfernen…“ beendet die Synchronisierung und entzieht allen den
  CloudKit-Zugriff auf das Board. Das Original auf diesem Mac und vorhandene Kopien in iCloud Drive bleiben
  erhalten. Empfänger können „Geteiltes Board verlassen…“ verwenden.
- **Kopien in iCloud Drive**

  Schalte „Kopien in iCloud Drive sichern“ unter Buvard › Einstellungen… › Allgemein aus und
  lösche den Buvard-Ordner in iCloud Drive im Finder. Das Ausschalten der Einstellung löscht vorhandene Kopien
  nicht.
- **Alle von der App in iCloud gespeicherten Daten**

  Wähle in den Systemeinstellungen deinen Namen
  (Apple Account) › iCloud › Speicher verwalten, wähle Buvard und lösche die Daten. Die Bezeichnungen können
  je nach macOS-Version leicht abweichen.
- **Alles auf deinem Mac**

  Lösche die App und die Ordner `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` und
  `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`. Wenn du nur die App entfernst, bleiben diese
  Ordner erhalten.

Da der Entwickler keine Daten über dich speichert, gibt es auf seiner Seite nichts, dessen Löschung du
beantragen könntest.

## Kinder

Die vorgeschlagene Altersfreigabe für Buvard ist 16+, weil die App Seiten im offenen Web öffnen kann. Buvard ist
nicht für Kinder bestimmt. Der Entwickler erhebt über die App keine personenbezogenen Daten, auch nicht von
Kindern.

## Änderungen an dieser Erklärung

Wenn die App künftig Daten anders verarbeitet, wird diese Seite zuerst mit dem neuen Datum oben aktualisiert.

## Kontakt

Bei Fragen zum Datenschutz schreibe an [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Startseite](../) · [Support](../support/) · [Português (Brasil)](../../privacidade/) · [English](../../en/privacy/) · [Español](../../es/privacidad/) · [Français](../../fr/confidentialite/)
