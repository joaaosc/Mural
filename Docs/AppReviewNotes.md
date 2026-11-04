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
3. Send the invitation to the Apple Account used on Mac B and let that person make changes.
4. On Mac B, open the link. The board opens in Mural; edits on either Mac appear on the other within seconds.

Live Share (SharePlay):
1. With the board shared as above, start a FaceTime call between the two accounts.
2. On Mac A, open the Share popover and click "Live Share...".
3. Both people see each other's pointer, dragged cards and open card on the board. People in the call who were
   not invited to the board see nothing from it and can ask the owner for access.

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

Antes de enviar: publicar o esquema do iCloud em produção (README, "Murais compartilhados pelo iCloud").
