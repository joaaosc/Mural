---
title: Buvard privacy policy
lang: en
permalink: /en/privacy/
---

Effective November 26, 2026.

This policy covers the Buvard app for Mac and Buvard Editor, the text editor that ships inside it.
Responsible: João Pedro Costa. Contact: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## In short

- **The developer collects no data about you.** Buvard has no server of its own, no account, no login, no ads, no
  telemetry and no third-party analytics. There is nowhere on the developer's side for your data to go, and the
  developer cannot see your boards.
- Your boards stay **on your Mac** and, if you use iCloud, **in your iCloud account**.
- Some features talk to **Apple services** (Weather, Maps, Apple Music, book search, iCloud, App Store) and, when you
  put a link on a board, to **the link’s website and the destinations it points to**. What is sent in each case is described below.

## Where your data is kept

- **On your Mac**: boards, cards, copies of the files you paste or import, link previews, album covers and
  preferences are kept in the app's folder inside the protected area (sandbox) that macOS reserves for it
  (`~/Library/Containers/com.joaocosta.Mural`). Buvard Editor has its own folder
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). The two apps share one folder only to carry a text from the
  editor to a board; the app clears leftovers older than one day when it starts.
- **Retention on your Mac**. The app keeps link preview and album artwork files on disk. Map snapshots and
  weather forecasts are kept in memory, outside the board package.
- **In your iCloud (CloudKit)**. When you start sharing a board, it is uploaded to your account’s private
  database so it appears on your other Macs. People who accept the invitation access it through the shared database.
- **In your iCloud Drive**. With "Keep copies in iCloud Drive" turned on in Buvard › Settings… › General,
  the Buvard folder holds a `.mural` copy of each of your boards, including boards you haven’t shared. The setting
  is on by default and can be turned off. Copies exclude boards you received from other people.
- **References to Mac files or folders** only open on the original Mac. CloudKit sharing may include the card,
  but leaves out the path and permission to access the original file.
- **Spotlight**. Buvard makes the names of your boards available to Spotlight search on this Mac. The index
  excludes card content and boards you received from other people.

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
  Buvard Editor uses the network only to search the Apple Music catalog.
- **Book search**: when you search for a book, the term you typed (up to 120 characters) and the country of your
  Mac's region go to Apple's search (`itunes.apple.com`), with no cookies and no account data.
- **iCloud and sharing (CloudKit)**. People you invite, or people with the link when link access is on, can
  see the contents of the board and follow changes. This includes notes, contact and reminder details added to
  the board, and remote image addresses. Link preview and album artwork files stay on the Mac. New invitations
  grant view-only access. Older invitations may still show editing permission in iCloud, although this version of
  Buvard opens all received boards in view-only mode.
- **Location in photos and videos**. Before sending photos and videos through CloudKit, Buvard removes location
  information it detects in their metadata, keeping the original on your Mac. If removal fails, the app shows
  a warning and skips syncing the file. The full iCloud Drive copy may retain the original location information.
- **Purchase check (StoreKit)**: at launch the app asks the App Store whether this copy was purchased; a button in
  Settings repeats the check when there is a problem, and it may ask for your password. The result is used only to
  show a notice: the app never blocks or hides your boards because of it.

If you turned on sharing analytics with app developers in System Settings, Apple may show the developer crash reports
and aggregated usage numbers that do not identify you. This is your choice and is done by Apple, not by the app.

## Third-party websites: link previews and pages opened in the app

- **Link preview**. When a card appears, Buvard may request the page, image and icons from websites referenced
  by the link or the page. The servers receive your connection’s IP address, the requested address, up to five
  of your Mac’s preferred languages, and the system’s default network identification. Buvard’s own requests use
  no cookies, stored credentials or system cache. They block local network addresses, including redirects. If
  the title is missing, macOS may make a fallback request without loading images or icons. This request may
  follow a redirect to the local network before the check. Buvard discards the result if the final destination
  is not public. "Refresh Preview" in the card’s menu fetches the preview again.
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
  the Shortcuts app to run it, and only on your own boards that were not imported.
- **Files and folders you choose**: the app opens or saves only what you pick in the system window or drag onto it.
- **Photos**: through the system photo picker, which gives the app only the photos and videos you choose. The app
  does not ask for access to your photo library.
- The app **does not ask** for access to location, contacts, camera or microphone. To create a contact card,
  paste a contact or choose a vCard file.

## How to delete your data

- **One board**: File › Delete Board… (or right-click the board). It goes to your Mac's Trash; empty the Trash to
  delete it for good. A deleted board is also removed from iCloud (CloudKit). If "Keep copies in iCloud Drive" is
  turned on and iCloud Drive is available, its copy in the Buvard folder of iCloud Drive is moved to the Trash as well;
  if the setting is turned off (or iCloud Drive is unavailable), any existing copy stays there — including any original
  location metadata — and must be deleted in the Finder.
- **Stop sharing**. In the Share panel, use "Manage People…" to remove invitees or turn off the public
  link. "Remove from iCloud…" stops syncing and removes CloudKit access to the board for everyone, keeping the
  original on this Mac and any copies in iCloud Drive. A recipient can use "Leave Shared Board…".
- **iCloud Drive copies**: turn off "Keep copies in iCloud Drive" in Buvard › Settings… › General and delete the
  Buvard folder in iCloud Drive with the Finder (turning the setting off does not delete existing copies).
- **Everything the app stored in iCloud**: in System Settings, your name (Apple Account) › iCloud › Manage storage,
  choose Buvard and delete its data. Names may vary slightly between macOS versions.
- **Everything on your Mac**: delete the app and the folders `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` and `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`.
  Removing only the app does not delete these folders.

Since the developer keeps no data about you, there is nothing to request to be deleted on the developer's side.

## Children

Buvard’s proposed age rating is 16+ because the app can open pages on the open web. Buvard is not intended for
children. The developer collects no personal data through the app, including from children.

## Changes to this policy

If the app starts handling data differently, this page will be updated first, with the new date at the top.

## Contact

Privacy questions: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Home](../) · [Support](../support/) · [Português (Brasil)](../../privacidade/) · [Español](../../es/privacidad/) · [Deutsch](../../de/datenschutz/) · [Français](../../fr/confidentialite/)
