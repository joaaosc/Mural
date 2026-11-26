# Notas para a revisão da Apple

Texto para o campo "Notes" da revisão no App Store Connect. Em inglês, porque a revisão o lê assim.

```text
Buvard is a local board app (cards, folders, notes) that can share a board through iCloud. The interface is in
Brazilian Portuguese; menu and button names are given below as they appear. Testing sharing needs two Macs (or
two macOS user accounts) signed in to two different Apple Accounts with iCloud Drive on.

Sharing a board (CloudKit):
1. On Mac A, create a board ("Arquivo" > "Novo Mural...") and add a card (paste any text with Command-V and
   press Return).
2. Click the Share button in the window toolbar (or "Arquivo" > "Compartilhar..."), then "Convidar pessoas...".
3. Send the invitation to the Apple Account used on Mac B (view-only: people who receive a board can see it and follow its changes, but cannot edit it).
4. On Mac B, open the link. The board opens in Buvard in read-only mode; edits made on Mac A appear on Mac B within seconds.

iCloud Drive copies:
- Boards created on the account appear as .mural packages in the "Buvard" folder of iCloud Drive. This can be
  turned off in "Buvard" > "Ajustes..." > "Geral" ("Guardar cópias no iCloud Drive"). Boards received from
  other people are not copied.

Text editor helper app ("Editor do Buvard"):
- Buvard embeds a second sandboxed app, "Editor do Buvard" (com.joaocosta.Mural.Editor), in
  Buvard.app/Contents/Helpers. It is only a text editor for writing a note before pasting it into a board.
- It opens only when the user asks for it: the row "Abrir editor de texto..." of the menu bar panel or "Window" >
  "Abrir Editor de Texto". It has its own Dock icon, menus and Quit command, so the user always sees that it is
  running and can quit it.
- The editor quits together with Buvard: when Buvard quits, the editor saves its draft in its own container and quits,
  and the draft is restored the next time the editor opens. Closing the editor window or choosing Quit in its menu
  also saves the draft and quits. Nothing keeps running without a visible window and a Dock icon (guideline
  2.4.5(iii)).
- "Colar no Mural..." (Command-Return) in the editor saves the text in the App Group container shared by the two
  apps (33FPG9442W.com.joaocosta.Mural) and opens the URL mural://paste?draft=<id> in the Buvard app that contains
  the editor. Buvard shows its "Colar no Mural" window, the user picks a board and the card is created. No data
  leaves the Mac; leftovers in the shared folder are deleted after one day.
- To use the editor inside Buvard instead, turn off "Buvard" > "Ajustes..." > "Geral" > "Abrir o editor de texto
  como app separado".
- The editor connects to the network only for the Apple Music catalog search ("Inserir" > "Música...").

Apple app cards and file references:
- Cards for Notes, Shortcuts, Maps, Calendar and Weather are created only when the user pastes or drops an
  app link or picks an item. Apple apps are opened by URL (applenotes://, shortcuts://, maps.apple.com). "Run" for a
  shortcut is offered only on the user's own boards, never on a board that was shared or imported from a file.
- Shortcuts (Apple Events automation): to let the user pick shortcuts from a list, Buvard reads the names, subtitles,
  colors and folders of the user's shortcuts from "Shortcuts Events" (com.apple.shortcuts.events), using the
  com.apple.security.scripting-targets entitlement limited to the com.apple.shortcuts.run access group, as documented
  for sandboxed apps in WWDC21 "Meet Shortcuts for macOS". The macOS Automation consent prompt is shown only when the
  user clicks "Permitir acesso" in the "Adicionar do Atalhos" sheet (Arquivo > Adicionar de App > Atalhos). Buvard never
  runs, creates or changes a shortcut through Apple Events: the chosen shortcut becomes a card that opens it with
  shortcuts://open-shortcut, and the card's Run button opens shortcuts://run-shortcut only on the user's own boards.
  The com.apple.shortcuts.run access group would also allow running shortcuts, but Buvard sends no such event: it only
  reads the list. The hardened runtime also carries com.apple.security.automation.apple-events.
  If the user denies access, the sheet points to System Settings and still accepts a pasted shortcut link.
- Calendar: the system permission (full access, needed to find the chosen event again) is requested only when the
  user taps "Permitir acesso" in the event picker. Events are only read, never changed.
- Weather: forecasts come from Apple WeatherKit, with the Apple Weather mark and the "Fontes de dados" link
  (legal attribution) shown on the card. They are fetched only when remote content is allowed for the board, are not
  saved in the board, and the device location is not used.
- File references: a card for a file or folder the user picked stores a sandbox bookmark
  (com.apple.security.files.bookmarks.app-scope) and opens it read-only. It works only on that Mac; if the file is
  gone the card says so and offers a button to delete it.
- Shared boards are view-only: invitations and public links never allow editing.

Global shortcut for the menu bar panel:
- Control-Option-Command-M (default) opens and closes the boards panel from any app. The default was checked against the
  standard macOS keyboard shortcuts. It is registered with the public Carbon API RegisterEventHotKey, which works inside the App Sandbox
  and does not ask for the Accessibility or Input Monitoring permission. Buvard never observes the keyboard of other apps;
  the recorder in Settings listens only inside Buvard windows, only after the user clicks the shortcut button in Settings ▸ Panel (it shows the current shortcut, or "Gravar atalho" when none is set).
- The user can record another combination or remove the shortcut in "Buvard" > "Ajustes..." > "Painel". If another app has
  already registered the same combination, Settings ▸ Panel says so, and the user can record another shortcut or remove it. The panel also opens from the menu bar icon, the window
  toolbar button, the "Janela" menu and the Dock icon.

Apple Music in the main app:
- Albums, tracks, playlists and stations dragged from the Music app (or pasted music.apple.com links) become cards
  that play inside Buvard through MusicKit, one card at a time. macOS asks for the Apple Music permission the first time
  the user plays music in Buvard. Playback requires an Apple Music subscription; without one, Apple's own
  offer is shown, and "Abrir no Música" opens the Music app.
- The user's library is read only to find, by name, a playlist the user put on a board. No audio is downloaded or
  stored. Album artwork is cached on the Mac only and is not included when a board is shared with other people.

Web content inside the app (age rating 16+):
- Opening a link card shows the page inside Buvard with WebKit, with back and forward buttons, "Abrir no navegador"
  and "Copiar link". Any http/https address can be opened, so the age rating answers Yes to "Unrestricted Web Access"
  (16+). The web view uses a non-persistent website data store: no cookies or website data are kept after the page
  closes. Other schemes (mail, phone, messages, FaceTime) go to the system app.
- Link previews: when a link card appears, Buvard requests that page from its website to show title, image and icon,
  using an ephemeral session with no cookies and no cache; local-network addresses are refused. This is the only
  traffic to parties other than Apple, and it goes only to the site of a link the user added. On boards imported from
  a file or received through an invitation, previews, artwork, weather and maps are not fetched until the user allows
  remote content for that board.

Reminders:
- "Lembretes..." (creation bar or "Arquivo" menu) lists the lists and reminders of the Reminders app; each chosen
  reminder becomes a card with its list color, due date and priority. Clicking the card's circle marks or unmarks the
  reminder as completed in the Reminders app, which is why full access is requested
  (NSRemindersFullAccessUsageDescription). Access is requested only the first time the user opens this sheet.
  Deleting the card never deletes the reminder.

Photos:
- "Fotos..." opens the system photo picker (PhotosUI). The app receives only the items the user picks and never asks
  for photo library access.

Purchase check:
- At launch Buvard reads AppTransaction (StoreKit) to confirm the copy came from the App Store; "Verificar Compra na
  App Store..." in Settings > Geral appears only when the check reports a problem, and calls refresh only when the
  user clicks it. The result only shows a notice: boards are never blocked or hidden. There are no in-app purchases
  or subscriptions.

Login item and menu bar:
- "Abrir ao Iniciar Sessão" (SMAppService.mainApp) is off by default and is turned on only by the user, in Settings >
  Geral or the "Buvard" menu.
- Closing the last window keeps Buvard running with only its menu bar icon (it leaves the Dock while it has no window).
  The icon opens the boards panel; "Sair do Buvard" in the panel and Command-Q quit the app.

Privacy:
- Privacy policy: ENDEREÇO-A-DEFINIR/en/privacy/ (Portuguese: ENDEREÇO-A-DEFINIR/privacidade/).
- The App Privacy answer is "Data Not Collected": there is no account, login, analytics, ads or server of our own.
  Boards stay on the Mac and, when the user uses iCloud, in the user's own iCloud. Requests to Apple services
  (WeatherKit, MapKit, MusicKit, book search on itunes.apple.com, CloudKit, StoreKit) go directly to Apple.
- No demo account is needed: the app has no sign-in. Only iCloud sharing needs real Apple Accounts (see above).
```

## Editor do Buvard (app auxiliar): o que conferir antes de enviar

- **O auxiliar fecha junto com o Buvard** (regra 2.4.5(iii), que proíbe processos que continuam rodando sem o consentimento de
  quem usa): o auxiliar observa a lista de apps abertos do `NSWorkspace` e, quando o Buvard deixa de estar aberto, grava o
  rascunho e encerra pelo caminho normal de sair. O rascunho fica em `Application Support/EditorAutosave` do contêiner do
  próprio auxiliar (mesmo formato do `draft.json`, fora do grupo de apps), é gravado um segundo depois da última mudança, ao
  fechar a janela e ao sair, e volta quando o auxiliar abre; por isso sair e fechar a janela não perguntam mais nada (só
  Arquivo › Novo pergunta). A nota acima, em inglês, diz isso à revisão. **Conferir antes de enviar, no app assinado**: ⌘Q no
  Buvard e Sair do Buvard com o Buvard só na barra de menus (sem janela) fecham o auxiliar com a sandbox ligada, e o texto volta
  ao abrir o auxiliar de novo; o código usa a observação de `runningApplications` porque o sistema não manda
  `didTerminateApplicationNotification` de apps em segundo plano, e isso ainda não foi observado com os dois apps reais.
- **Sandbox**: os dois apps têm App Sandbox, hardened runtime e o mesmo App Group (`33FPG9442W.com.joaocosta.Mural`, coberto
  pelo perfil do time). O auxiliar tem ainda `com.apple.security.network.client` (busca do Apple Music) e arquivos escolhidos
  pela pessoa (só leitura, para o Inserir ▸ arquivo). Nada fora da pasta do grupo é compartilhado; o endereço `mural://` só leva o id do rascunho.
- **Apple Music no auxiliar**: o identificador `com.joaocosta.Mural.Editor` precisa do serviço MusicKit ligado no portal
  (Certificates, Identifiers & Profiles › Identifiers › App Services), como o do Buvard; sem isso, "Música…" no auxiliar mostra
  "Não foi possível procurar".
- **Assinatura do auxiliar dentro do Buvard**: a fase "Embed Helper Apps" copia o auxiliar com "Remove Headers On Copy" (o
  Xcode não mostra caixa para um `.app` nessa fase, e o `xcrun xcodeproj` grava o atributo de novo ao incluir o arquivo).
  Isso só importa nas compilações de TESTE, em que os pacotes viram frameworks dinâmicos dentro do auxiliar e perdem a pasta
  `Modules`: ali o `codesign --verify --deep --strict` falha. No build Release (conferido em 03/11) os pacotes entram
  estáticos, o auxiliar não tem `Contents/Frameworks`, e `codesign --verify --deep --strict` no `Buvard.app` passa ("valid
  on disk", "satisfies its Designated Requirement"). Antes de enviar: arquivar, repetir o `codesign` no `.app` exportado e
  validar no Organizer.

## Cartões de apps da Apple: o que conferir antes de enviar

- **WeatherKit**: o serviço está ligado no App ID `com.joaocosta.Mural` no portal (Capabilities e App Services) e
  `com.apple.developer.weatherkit` está em `Mural/Mural.entitlements`. Se o build local reclamar que o perfil não inclui
  o WeatherKit, um build com `-allowProvisioningUpdates` renova o perfil. A atribuição (marca e "Fontes de dados") já
  aparece no cartão.
- **Calendário**: `NSCalendarsFullAccessUsageDescription` já está no `Info.plist`; a permissão só é pedida ao clicar em "Permitir acesso".
- **Bookmarks de arquivo**: o entitlement `com.apple.security.files.bookmarks.app-scope` está no app; conferir no `.app` exportado.
- **Compartilhamento somente leitura**: popover e convite não oferecem edição; a revisão testa com duas contas.

Antes de enviar: publicar o esquema do iCloud em produção (README, "Murais compartilhados pelo iCloud").
