# Notas para a revisão da Apple

Texto para o campo "Notes" da revisão no App Store Connect. Em inglês, porque a revisão o lê assim.

```text
Mural is a local board app (cards, folders, notes) that can share a board through iCloud. The interface is in
Brazilian Portuguese; menu and button names are given below as they appear. Testing sharing needs two Macs (or
two macOS user accounts) signed in to two different Apple Accounts with iCloud Drive on.

Sharing a board (CloudKit):
1. On Mac A, create a board ("Arquivo" > "Novo Mural...") and add a card (paste any text with Command-V and
   press Return).
2. Click the Share button in the window toolbar (or "Arquivo" > "Compartilhar..."), then "Convidar pessoas...".
3. Send the invitation to the Apple Account used on Mac B (view-only: people who receive a board can see it and follow its changes, but cannot edit it).
4. On Mac B, open the link. The board opens in Mural in read-only mode; edits made on Mac A appear on Mac B within seconds.

iCloud Drive copies:
- Boards created on the account appear as .mural packages in the "Mural" folder of iCloud Drive. This can be
  turned off in "Mural" > "Ajustes..." > "Geral" ("Guardar cópias no iCloud Drive"). Boards received from
  other people are not copied.

Text editor helper app ("Editor do Mural"):
- Mural embeds a second sandboxed app, "Editor do Mural" (com.joaocosta.Mural.Editor), in
  Mural.app/Contents/Helpers. It is only a text editor for writing a note before pasting it into a board.
- It opens only when the user asks for it: the row "Abrir editor de texto..." of the menu bar panel or "Window" >
  "Abrir Editor de Texto". It has its own Dock icon, menus and Quit command, so the user always sees that it is
  running and can quit it.
- The editor quits together with Mural: when Mural quits, the editor saves its draft in its own container and quits,
  and the draft is restored the next time the editor opens. Closing the editor window or choosing Quit in its menu
  also saves the draft and quits. Nothing keeps running without a visible window and a Dock icon (guideline
  2.4.5(iii)).
- "Colar no Mural..." (Command-Return) in the editor saves the text in the App Group container shared by the two
  apps (33FPG9442W.com.joaocosta.Mural) and opens the URL mural://paste?draft=<id> in the Mural app that contains
  the editor. Mural shows its "Colar no Mural" window, the user picks a board and the card is created. No data
  leaves the Mac; leftovers in the shared folder are deleted after one day.
- To use the editor inside Mural instead, turn off "Mural" > "Ajustes..." > "Geral" > "Abrir o editor de texto
  como app separado".
- The editor connects to the network only for the Apple Music catalog search ("Inserir" > "Música...").

Apple app cards and file references:
- Cards for Notes, Shortcuts, Maps, Calendar and Weather are created only when the user pastes or drops an
  app link or picks an item. Apple apps are opened by URL (applenotes://, shortcuts://, maps.apple.com). "Run" for a
  shortcut is offered only on the user's own boards, never on a board that was shared or imported from a file.
- Shortcuts (Apple Events automation): to let the user pick shortcuts from a list, Mural reads the names, subtitles,
  colors and folders of the user's shortcuts from "Shortcuts Events" (com.apple.shortcuts.events), using the
  com.apple.security.scripting-targets entitlement limited to the com.apple.shortcuts.run access group, as documented
  for sandboxed apps in WWDC21 "Meet Shortcuts for macOS". The macOS Automation consent prompt is shown only when the
  user clicks "Permitir acesso" in the "Adicionar do Atalhos" sheet (Arquivo > Adicionar de App > Atalhos). Mural never
  runs, creates or changes a shortcut through Apple Events: the chosen shortcut becomes a card that opens it with
  shortcuts://open-shortcut, and the card's Run button opens shortcuts://run-shortcut only on the user's own boards.
  The com.apple.shortcuts.run access group would also allow running shortcuts, but Mural sends no such event: it only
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

Extensions (ExtensionKit, "Extensões" menu > "Gerenciar Extensões...", or the puzzle-piece button at the bottom of
the sidebar):
- Mural declares the extension point "MuralCommands" so that extensions can add text commands. The only extension in
  the app bundle is Mural's own "Nuvem de Palavras" (word cloud), signed with our team, running with App Sandbox and
  Enhanced Security. No third-party extension ships in the package, and Mural never downloads or installs code:
  third-party extensions arrive inside their own apps from the App Store and stay off until the user turns them on in
  the system list shown in the window. The window is a settings and help screen, not a catalog: it has no store,
  search or links to other developers' extensions.
- Before any text leaves Mural, an alert names the extension and its bundle identifier, says which kinds of text are
  sent (board title, card titles and text, captions, lists, free text; never file or photo contents) and from where
  (the selected N cards, the board "X", or all N boards), and, for third-party extensions, that Mural did not make
  them. Consent is asked again for every run. Opening the app does not start any third-party extension process.
- In-app purchase: "Nuvem de Palavras" is unlocked by the non-consumable com.joaocosta.Mural.wordcloud, bought in the
  app and restorable with "Restaurar compras" (always visible in the "Nuvem de Palavras" section).
- To test: open the window, buy or restore in "Nuvem de Palavras", then in "Executar" choose "Nuvem de Palavras",
  pick "Mural atual" and click the command; confirm the alert ("Compartilhar e executar"). The word cloud and a word
  list appear; "Guardar no mural" adds the image and a note to that board.

No account, login or server of our own is used; all data stays in the user's iCloud.
```

## Editor do Mural (app auxiliar): o que conferir antes de enviar

- **O auxiliar fecha junto com o Mural** (regra 2.4.5(iii), que proíbe processos que continuam rodando sem o consentimento de
  quem usa): o auxiliar observa a lista de apps abertos do `NSWorkspace` e, quando o Mural deixa de estar aberto, grava o
  rascunho e encerra pelo caminho normal de sair. O rascunho fica em `Application Support/EditorAutosave` do contêiner do
  próprio auxiliar (mesmo formato do `draft.json`, fora do grupo de apps), é gravado um segundo depois da última mudança, ao
  fechar a janela e ao sair, e volta quando o auxiliar abre; por isso sair e fechar a janela não perguntam mais nada (só
  Arquivo › Novo pergunta). A nota acima, em inglês, diz isso à revisão. **Conferir antes de enviar, no app assinado**: ⌘Q no
  Mural e Sair do Mural com o Mural só na barra de menus (sem janela) fecham o auxiliar com a sandbox ligada, e o texto volta
  ao abrir o auxiliar de novo; o código usa a observação de `runningApplications` porque o sistema não manda
  `didTerminateApplicationNotification` de apps em segundo plano, e isso ainda não foi observado com os dois apps reais.
- **Sandbox**: os dois apps têm App Sandbox, hardened runtime e o mesmo App Group (`33FPG9442W.com.joaocosta.Mural`, coberto
  pelo perfil do time). O auxiliar tem ainda `com.apple.security.network.client` (busca do Apple Music) e arquivos escolhidos
  pela pessoa (só leitura, para o Inserir ▸ arquivo). Nada fora da pasta do grupo é compartilhado; o endereço `mural://` só leva o id do rascunho.
- **Apple Music no auxiliar**: o identificador `com.joaocosta.Mural.Editor` precisa do serviço MusicKit ligado no portal
  (Certificates, Identifiers & Profiles › Identifiers › App Services), como o do Mural; sem isso, "Música…" no auxiliar mostra
  "Não foi possível procurar".
- **Assinatura do auxiliar dentro do Mural**: a fase "Embed Helper Apps" copia o auxiliar com "Remove Headers On Copy" (o
  Xcode não mostra caixa para um `.app` nessa fase, e o `xcrun xcodeproj` grava o atributo de novo ao incluir o arquivo).
  Isso só importa nas compilações de TESTE, em que os pacotes viram frameworks dinâmicos dentro do auxiliar e perdem a pasta
  `Modules`: ali o `codesign --verify --deep --strict` falha. No build Release (conferido em 03/11) os pacotes entram
  estáticos, o auxiliar não tem `Contents/Frameworks`, e `codesign --verify --deep --strict` no `Mural.app` passa ("valid
  on disk", "satisfies its Designated Requirement"). Antes de enviar: arquivar, repetir o `codesign` no `.app` exportado e
  validar no Organizer.

## Cartões de apps da Apple: o que conferir antes de enviar

- **WeatherKit**: ligar o serviço no App ID `com.joaocosta.Mural` no portal e recolocar `com.apple.developer.weatherkit` nos
  entitlements (foi retirado porque o perfil atual não tem a capability; sem ela o cartão mostra "Previsão indisponível").
  A atribuição (marca e "Fontes de dados") já aparece no cartão.
- **Calendário**: `NSCalendarsFullAccessUsageDescription` já está no `Info.plist`; a permissão só é pedida ao clicar em "Permitir acesso".
- **Bookmarks de arquivo**: o entitlement `com.apple.security.files.bookmarks.app-scope` está no app; conferir no `.app` exportado.
- **Compartilhamento somente leitura**: popover e convite não oferecem edição; a revisão testa com duas contas.

Antes de enviar: publicar o esquema do iCloud em produção (README, "Murais compartilhados pelo iCloud").
