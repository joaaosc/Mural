---
title: Buvard privacy policy
permalink: /en/privacy/
---

Effective November 26, 2026.

This policy covers the Buvard app for Mac and Editor do Buvard, the text editor that ships inside it. The app's
interface is in Brazilian Portuguese; menu names below are given as they appear in the app.
Responsible: João Pedro Costa. Contact: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## In short

- **The developer collects no data about you.** Buvard has no server of its own, no account, no login, no ads, no
  telemetry and no third-party analytics. There is nowhere on the developer's side for your data to go, and the
  developer cannot see your boards.
- Your boards stay **on your Mac** and, if you use iCloud, **in your iCloud account**.
- Some features talk to **Apple services** (Weather, Maps, Apple Music, book search, iCloud, App Store) and, when you
  put a link on a board, to **that link's website**. What is sent in each case is described below.

## Where your data is kept

- **On your Mac**: boards, cards, copies of the files you paste or import, link previews, album covers and
  preferences are kept in the app's folder inside the protected area (sandbox) that macOS reserves for it
  (`~/Library/Containers/com.joaocosta.Mural`). Editor do Buvard has its own folder
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). The two apps share one folder only to carry a text from the
  editor to a board; leftovers there are deleted after one day.
- **In your iCloud**, if you use it: boards you put in iCloud are kept in your account's private database (CloudKit)
  so they appear on your other Macs. Boards you share or receive use iCloud's sharing database.
- **In your iCloud Drive**, when the "Guardar cópias no iCloud Drive" setting is on: a copy of each of your own boards
  in the Buvard folder. Boards received from other people are not copied.
- References to files or folders on your Mac work only on that Mac and are not sent to iCloud.

iCloud and iCloud Drive are Apple services in your account; the developer has no access to them.

## Apple services the app uses

These requests go straight from your Mac to Apple. The developer does not receive them. They are governed by the
[Apple Privacy Policy](https://www.apple.com/legal/privacy/).

- **Weather (WeatherKit)**: to show the forecast on a Weather card, the app sends the coordinates (latitude and
  longitude) of the place you chose on that card. Your Mac's location is not used: Buvard does not ask for location
  access. The service's logo is downloaded from an address given by Apple.
- **Maps (MapKit)**: the text you type to search for a place, the request for the map image of a Maps card and, when
  you paste a short Maps link, the lookup of that link on `maps.apple.com`.
- **Apple Music (MusicKit)**: catalog requests to show albums, tracks and playlists, a lookup of the playlists in
  your library to find the ones you put on a board, and playback. This uses your Apple Music account, managed by
  macOS. Playback requires an Apple Music subscription. The app stores no audio. Album covers are downloaded from an
  address Apple returns, kept only on your Mac, and are not included when a board is shared with other people.
  Editor do Buvard uses the network only to search the Apple Music catalog.
- **Book search**: when you search for a book, the term you typed (up to 120 characters) and the country of your
  Mac's region go to Apple's search (`itunes.apple.com`), with no cookies and no account data.
- **iCloud and sharing (CloudKit)**: syncs the boards you put in iCloud. When you share, the people you invite (or
  anyone with the link, if you choose a link) can see the board and its changes. People who receive a board can only
  view it; they cannot change it.
- **Purchase check (StoreKit)**: at launch the app asks the App Store whether this copy was purchased; a button in
  Settings repeats the check when there is a problem, and it may ask for your password. The result is used only to
  show a notice: the app never blocks or hides your boards because of it.

If you turned on sharing analytics with app developers in System Settings, Apple may show the developer crash reports
and aggregated usage numbers that do not identify you. This is your choice and is done by Apple, not by the app.

## Third-party websites: link previews and pages opened in the app

This is the only case in which the app talks to someone other than Apple.

- **Link preview**: when a link card appears, the app requests the page from the link's website to get its title,
  summary, image and icon. The website receives what any browser sends when it opens a page: your connection's IP
  address, the requested address, your system languages (up to five) and the system's standard identification. This
  request sends no cookies, stores no cookies and does not use the system cache. Addresses on your local network are
  refused. "Atualizar prévia" in the card's menu requests it again.
- **Page opened inside the app**: when you open a link card, the page loads as in a browser and the website sees what
  it would see in a browser. Cookies and website data are kept only in memory while the page is open and are not
  saved on your Mac.
- What the website does with this data depends on its own privacy policy.

**Boards received from elsewhere** (imported from a file or received by invitation) do not fetch
previews, covers, weather or maps from the internet until you allow it for that board.

## Permissions the app asks for

macOS asks only when you use the feature. You can change each one later in System Settings › Privacy & Security.

- **Calendars (full access)**: to show on a board the events you choose and find them again when they change. Events
  are only read, never changed.
- **Reminders (full access)**: to show on a board the reminders you choose and mark or unmark as completed the one
  you check on the card. Deleting the card does not delete the reminder.
- **Apple Music**: to play and show the tracks of the albums and playlists you put on a board, and to look up the
  playlists in your library to find the ones that came from it.
- **Automation of the Shortcuts app**: to list your shortcuts (name, subtitle, color and folder) so you can pick one
  for a board. The app never runs, creates or changes a shortcut through this access; a card's Run button asks
  the Shortcuts app to run it, and only on your own boards.
- **Files and folders you choose**: the app opens or saves only what you pick in the system window or drag onto it.
- **Photos**: through the system photo picker, which gives the app only the photos and videos you choose. The app
  does not ask for access to your photo library.
- The app **does not ask** for access to location, contacts, camera or microphone. A contact card is created only
  from a contact you copy and paste.

## How to delete your data

- **One board**: Arquivo › Excluir Mural… (or right-click the board). It goes to your Mac's Trash; empty the Trash to
  delete it for good. A deleted board is also removed from iCloud and iCloud Drive.
- **Only from iCloud**: "Tirar do iCloud…" keeps the board on this Mac only. A received board can be left with "Sair
  do mural compartilhado".
- **iCloud Drive copies**: turn off "Guardar cópias no iCloud Drive" in Buvard › Ajustes… › Geral and delete the
  Buvard folder in iCloud Drive with the Finder (turning the setting off does not delete existing copies).
- **Everything the app stored in iCloud**: in System Settings, your name (Apple Account) › iCloud › Manage storage,
  choose Buvard and delete its data. Names may vary slightly between macOS versions.
- **Everything on your Mac**: delete the app and the folders `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` and `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`.
  Removing only the app does not delete these folders.

Since the developer keeps no data about you, there is nothing to request to be deleted on the developer's side.

## Children

Buvard is rated 16+ on the App Store because it opens web pages inside the app without restriction. It is not made
for children and collects no data from anyone, children included.

## Changes to this policy

If the app starts handling data differently, this page will be updated first, with the new date at the top.

## Contact

Privacy questions: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Support](../support/) · [Português](../../privacidade/)
