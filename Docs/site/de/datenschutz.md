---
title: Datenschutzerklärung von Buvard
lang: de
permalink: /de/datenschutz/
---

Diese Erklärung gilt für die Mac-App Buvard und den Buvard-Editor, den darin enthaltenen Texteditor.
Für diese Erklärung ist João Pedro Costa verantwortlich. Kontakt per E-Mail an [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## Kurz zusammengefasst

- Buvard sendet deine Boards nicht an den Entwickler. Die App funktioniert ohne eigenen Server, Buvard-Konto,
  Werbung, Telemetrie oder Analyse durch Dritte.
- Deine Boards bleiben **auf deinem Mac**. Du entscheidest, wo du exportierte Kopien speicherst oder wie du sie sendest.
- Einige Funktionen kommunizieren mit **Apple-Diensten** (Wetter, Karten, Apple Music, App Store und Apple Books). Wenn du einen Link auf ein Board setzt, kommuniziert die App außerdem mit **der Website des Links
  und den Zielen, auf die er verweist**. Welche Daten dabei jeweils übermittelt werden, steht weiter unten.

## Wo deine Daten gespeichert werden

- **Auf deinem Mac**

  Boards, Karten, Kopien eingefügter oder importierter Dateien, Link-Vorschauen und
  Einstellungen liegen im App-Ordner innerhalb des geschützten Bereichs (Sandbox), den macOS dafür
  reserviert (`~/Library/Containers/com.joaocosta.Mural`). Der Buvard-Editor hat einen eigenen Ordner
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). Die Apps teilen sich Darstellungseinstellungen, ein vorübergehendes Startsignal und an Boards gesendete
  Entwürfe. Beim Start entfernen sie ausstehende Übertragungen, die älter als ein Tag sind. Der separate
  Editor speichert den Entwurf lokal für den nächsten Start.
- Beim Markdown-Export werden der Text am gewählten Ort und Kopien der Bilder in einem Unterordner
  gespeichert. Bilder können Standortdaten und andere Metadaten enthalten. Prüfe die Dateien vor dem
  Teilen.
- **Aufbewahrung auf deinem Mac**. Die App speichert Dateien für Link-Vorschauen auf dem Laufwerk.
  Kartenausschnitte, Wettervorhersagen und Musikcover bleiben nur im Arbeitsspeicher, außerhalb des Board-Pakets.
  Cover, die frühere Testversionen gespeichert haben, können auf dem Mac bleiben, bis du das Board löschst.
- **Exportierte Kopien**. Du kannst eine `.buvard`-Datei am gewünschten Ort speichern oder über das Teilen-Menü
  von macOS senden. Wenn du die Kopie in iCloud Drive ablegst, speichert Apple die Datei in deinem Konto. Buvard
  lädt keine Boards in CloudKit hoch, synchronisiert keine Änderungen zwischen Macs und speichert keine
  Kopien automatisch in iCloud Drive.
- **Verweise auf Dateien oder Ordner auf dem Mac** lassen sich nur auf dem ursprünglichen Mac öffnen. Die
  exportierte Kopie enthält weder den Pfad noch die Zugriffsberechtigung für die Originaldatei.
- **Spotlight**. Buvard stellt die Namen deiner Boards für die Spotlight-Suche auf diesem Mac bereit. Der Index
  enthält weder Karteninhalte noch Boards, die du von anderen Personen erhalten hast.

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
  erforderlich. Die App speichert keine Audiodateien. Cover und Künstlernamen bleiben nur im Arbeitsspeicher,
  solange die App geöffnet ist. Sie werden weder auf deinem Mac gespeichert noch beim Teilen eines Boards
  weitergegeben. Der Buvard-Editor verwendet Apple Music nicht.
- **Kaufprüfung und freiwilliger Beitrag (StoreKit)**

  Beim Start fragt die App den App Store, ob diese Kopie gekauft wurde. Bei einem
  Problem wiederholt eine Taste in den Einstellungen die Prüfung. Dabei kann dein Passwort abgefragt werden.
  Das Ergebnis dient ausschließlich dazu, einen Hinweis anzuzeigen. Deine Boards bleiben zugänglich. Wenn du den
  freiwilligen Beitrag für den Entwickler wählst (in Einstellungen › Allgemein), verarbeitet der App Store die Transaktion vollständig über StoreKit, ohne personenbezogene Daten
  oder einen Kaufverlauf an den Entwickler zu übermitteln.

Wenn du in den Systemeinstellungen das Teilen von Analysedaten mit App-Entwicklern aktiviert hast, kann Apple
dem Entwickler Absturzberichte und aggregierte Nutzungszahlen anzeigen, die dich nicht identifizieren. Das ist
deine Entscheidung und wird von Apple erledigt, nicht von der App.

## Büchersuche (Apple Books)

Wenn du nach einem Buch suchst, werden der eingegebene Suchbegriff (bis zu 120 Zeichen) und der Regionscode des Stores
direkt von deinem Mac an Apples iTunes Search API (`itunes.apple.com`) gesendet. Die Suche verwendet eine Verbindung
ohne Cookies, Zugangsdaten oder Festplatten-Cache. Apple erhält die Anfrage, der Entwickler nicht.
Für die Anzeige eines Buchcovers ruft die App das Bild bei Apple ab (`mzstatic.com`). Die Karte kann die URL des Covers speichern.
Buvard zeichnet die Cover in der Suche und auf Karten selbst und lädt keine Verlagscover herunter.

## Kopien exportieren und senden

Eine `.buvard`-Datei kann Kartentexte, Notizen, Informationen zu Kontakten und Erinnerungen, Anhänge und bei
Linkkarten die Adresse, den Seitentitel und den Namen der Website enthalten. Bilder und Zusammenfassungen der
Vorschauen sind nicht in der Kopie. Beim Speichern einer Kopie kannst du wählen, ob die Standortdaten von Fotos und
Videos enthalten sein sollen. Buvard bereitet Kopien für das Teilen-Menü von macOS ohne diese Standortdaten vor.
Das Original bleibt auf deinem Mac.

## Websites Dritter und in der App geöffnete Seiten

- **Link-Vorschau**. Wenn eine Karte angezeigt wird, kann Buvard die Seite, das Bild und Symbole von Websites
  anfordern, auf die der Link oder die Seite verweist. Die Server erhalten die IP-Adresse deiner Verbindung,
  die angeforderte Adresse, bis zu fünf bevorzugte Sprachen deines Mac und die standardmäßige
  Netzwerkidentifikation des Systems. Buvards eigene Anfragen verwenden keine Cookies, gespeicherten
  Zugangsdaten oder den Systemcache. Lokale Netzwerkadressen werden blockiert, auch bei Weiterleitungen.
  „Vorschau aktualisieren“ im Kartenmenü ruft die Vorschau erneut ab.
- **In der App geöffnete Seite**

  Wenn du eine Link-Karte öffnest, wird die Seite wie in einem Browser geladen
  und die Website sieht, was sie auch in einem Browser sehen würde. Cookies und Website-Daten bleiben nur
  während des Öffnens der Seite im Arbeitsspeicher und werden nicht auf deinem Mac gespeichert.
- Wie die Website mit diesen Daten umgeht, hängt von ihrer eigenen Datenschutzerklärung ab.

**Aus einer Datei importierte Boards** rufen erst
Vorschauen, Cover, Wetter oder Karten aus dem Internet ab, wenn du es für dieses Board erlaubst.
Um die Erlaubnis später zurückzunehmen, öffne das Board und wähle Ablage › Board-Informationen… › Webinhalte
blockieren. Wenn die App meldet, dass die Blockierung nur bis zum Beenden gilt, wiederhole sie, um sie zu speichern.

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
  Mac verschoben. Leere den Papierkorb, um es endgültig zu löschen.
- **Exportierte Kopien**. Kopien auf deinem Mac oder in iCloud Drive kannst du im Finder löschen. Wenn du ein
  Board in Buvard löschst, bleiben exportierte Dateien, gesendete Kopien sowie Kopien in iCloud Drive und
  CloudKit-Daten aus früheren Testversionen erhalten. Ältere Kopien können Standortdaten aus den Originaldateien
  enthalten.
- **Alles auf deinem Mac**

  Lösche die App und die Ordner `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` und
  `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`. Wenn du nur die App entfernst, bleiben diese
  Ordner erhalten.

Wenn du dem Support schreibst, erhält der Entwickler deine E-Mail-Adresse und die von dir mitgeteilten
Inhalte, um deine Anfrage zu bearbeiten. Vermeide unnötige persönliche Angaben. Über die unten genannte
Kontaktadresse kannst du Auskunft, Berichtigung oder Löschung dieser Nachrichten verlangen. Lösche
exportierte Kopien separat und überprüfe deine Backups.

## Kinder

Die vorgeschlagene Altersfreigabe für Buvard ist 16+, weil die App Seiten im offenen Web öffnen kann. Buvard ist
nicht für Kinder bestimmt. Der Entwickler erhebt über die App keine personenbezogenen Daten, auch nicht von
Kindern.

## Änderungen an dieser Erklärung

Wenn die App künftig Daten anders verarbeitet, wird diese Seite zuerst mit dem neuen Datum oben aktualisiert.

## Kontakt

Bei Fragen zum Datenschutz schreibe an [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Startseite](../) · [Support](../support/) · [Português (Brasil)](../../privacidade/) · [English](../../en/privacy/) · [Español](../../es/privacidad/) · [Français](../../fr/confidentialite/)
