---
title: Buvard privacy policy
lang: en
permalink: /en/privacy/
---

This policy covers the Buvard app for Mac and Buvard Editor, the text editor that ships inside it.
Responsible: João Pedro Costa. Contact: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## In short

- Buvard does not send your boards to the developer. It has no server of its own, Buvard account, advertising,
  telemetry or third-party analytics.
- Your boards stay **on your Mac**. You choose where to save or how to send the copies you export.
- Some features talk to **Apple services** (Weather, Maps, Apple Music, App Store), to **Open Library** when
  you search for a book and, when you put a link on a board, to **the link’s website and the destinations it points
  to**. What is sent in each case is described below.

## Where your data is kept

- **On your Mac**: boards, cards, copies of the files you paste or import, link previews and
  preferences are kept in the app's folder inside the protected area (sandbox) that macOS reserves for it
  (`~/Library/Containers/com.joaocosta.Mural`). Buvard Editor has its own folder
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). The apps share appearance preferences, a temporary launch signal and drafts sent to boards. At launch they
  remove pending transfers older than a day. The separate editor keeps a local draft for the next launch.
- Markdown export writes text to the location you select and includes copies of any images in a subfolder.
  Images may contain location and other metadata. Review them before sharing.
- **Retention on your Mac**. The app keeps link preview files on disk. Map snapshots, weather forecasts and music
  covers are kept only in memory, outside the board package. Covers saved by earlier test versions may stay on your
  Mac until you delete the board.
- **Exported copies**. You can save a `.buvard` file wherever you choose or send it using the macOS share menu. If
  you keep the copy in iCloud Drive, Apple stores the file in your account. Buvard does not upload boards to
  CloudKit, sync changes across Macs or save copies to iCloud Drive automatically.
- **References to Mac files or folders** only open on the original Mac. The exported copy omits the path and
  permission to access the original file.
- **Spotlight**. Buvard makes the names of your boards available to Spotlight search on this Mac. The index
  excludes card content and boards you received from other people.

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
  macOS. Playback requires an Apple Music subscription. The app stores no audio. Covers and artist names stay only in
  memory while the app is open: they are not saved on your Mac or included when a board is shared. Buvard Editor does
  not use Apple Music.
- **Purchase check and optional tip (StoreKit)**: at launch the app asks the App Store whether this copy was
  purchased; a button in Settings repeats the check when there is a problem, and it may ask for your password. The
  result is used only to show a notice: the app never blocks or hides your boards because of it. If you choose the
  optional developer tip (in Settings › General), the transaction is processed
  entirely by the App Store through StoreKit, without sending personal data or purchase history to the developer.

If you turned on sharing analytics with app developers in System Settings, Apple may show the developer crash reports
and aggregated usage numbers that do not identify you. This is your choice and is done by Apple, not by the app.

## Book search (Open Library)

When you search for a book, the term you typed (up to 120 characters) and your language code go directly from your Mac
to Open Library (`openlibrary.org`), a service of the Internet Archive, with no cookies and no account data. As with any
web request, the service also receives your connection's IP address and the app's name. The developer does not receive
this request. It is governed by the [Internet Archive's terms and privacy policy](https://archive.org/about/terms).

## Exporting and sending copies

A `.buvard` file may contain card text, notes, contact and reminder information, attachments and, for link
cards, the address, page title and website name. Preview images and summaries are left out of the copy. When saving a copy, you can choose whether to include the location of photos and videos. Buvard prepares
copies sent through the macOS share menu without that location metadata and keeps the original on your Mac.

## Third-party websites: link previews and pages opened in the app

- **Link preview**. When a card appears, Buvard may request the page, image and icons from websites referenced
  by the link or the page. The servers receive your connection’s IP address, the requested address, up to five
  of your Mac’s preferred languages, and the system’s default network identification. Buvard’s own requests use
  no cookies, stored credentials or system cache. They block local network addresses, including redirects.
  "Refresh Preview" in the card’s menu fetches the preview again.
- **Page opened inside the app**: when you open a link card, the page loads as in a browser and the website sees what
  it would see in a browser. Cookies and website data are kept only in memory while the page is open and are not
  saved on your Mac.
- What the website does with this data depends on its own privacy policy.

**Boards imported from a file** do not fetch previews, covers, weather or maps from the internet until you
allow it for that board. To withdraw that permission later, open the board and choose File › Board Info… › Block Web
Content. If the app says the block only lasts until you quit, block again to save it.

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
  the Shortcuts app to run it, and only on your own boards that were not imported.
- **Files and folders you choose**: the app opens or saves only what you pick in the system window or drag onto it.
- **Photos**: through the system photo picker, which gives the app only the photos and videos you choose. The app
  does not ask for access to your photo library.
- The app **does not ask** for access to location, contacts, camera or microphone. To create a contact card,
  paste a contact or choose a vCard file.

## How to delete your data

- **One board**. Choose File › Delete Board… or right-click the board. It goes to your Mac’s Trash. Empty the Trash
  to delete it for good.
- **Exported copies**. Delete copies saved on your Mac or in iCloud Drive in Finder. Deleting a board in Buvard
  does not delete exported files, copies you’ve sent, or iCloud Drive copies or CloudKit data from earlier test
  builds. Older copies may contain location metadata from the original files.
- **Everything on your Mac**: delete the app and the folders `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` and `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`.
  Removing only the app does not delete these folders.

If you email support, the developer receives your address and the content you choose to share to handle your
request. Avoid sending unnecessary personal information. Use the contact below to request access to,
correction of or deletion of these messages. Delete exported copies separately and check your backups.

## Children

Buvard’s proposed age rating is 16+ because the app can open pages on the open web. Buvard is not intended for
children. The developer collects no personal data through the app, including from children.

## Changes to this policy

If the app starts handling data differently, this page will be updated first, with the new date at the top.

## Contact

Privacy questions: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Home](../) · [Support](../support/) · [Português (Brasil)](../../privacidade/) · [Español](../../es/privacidad/) · [Deutsch](../../de/datenschutz/) · [Français](../../fr/confidentialite/)
