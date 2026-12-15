# Notas para a revisão da Apple

O bloco em inglês é o texto proposto para o campo **Notes** no App Store Connect. O bloco em português
é a versão equivalente. Os nomes de menu refletem a interface real do Buvard em cada idioma.

## English (U.S.)

```text
Buvard is a paid Mac board app in English, Brazilian Portuguese, Spanish, German and French, with no sign-in, demo account, ads, developer server or subscriptions, plus one optional consumable developer tip (`com.joaocosta.Mural.tip.developer`, $4.00 USD).

To test:
1. Choose File › New Board…, name the board and paste text or a web address with Command-V. Press Return if a choice appears. Open a link card to browse in a non-persistent WebKit view. “Open in Browser” and “Copy Link” are in the link view. Open web access gives a proposed 16+ rating.
2. Use “Photos…” on the creation bar to open the system photo picker. File › “Add from Reminders…” and “Add from Calendar…” use EventKit. Access is requested from the relevant view with “Allow Access”. Checking a reminder updates Reminders. Deleting its card keeps the original reminder. File references use read-only, app-scoped bookmarks on the original Mac.
3. Click the menu bar icon to open the editor by default. To change the click action, use Settings › Panel. The configurable Control-Option-Command-M shortcut and Window › Open Boards Panel open the boards panel. Closing the last window keeps the icon. Choose Quit Buvard or press Command-Q to quit. Open at Login is opt-in via SMAppService.mainApp.
4. Open the editor from the menu bar or Window › Open Text Editor. The sandboxed Buvard Editor (com.joaocosta.Mural.Editor, Contents/Helpers) opens on request, saves drafts and quits with Buvard. Paste to Board… (Command-Return) uses the App Group and mural://paste to add a Note to a selected board, with an optional title. In either editor mode, File › Export as Markdown… writes a .md file or a folder containing the text and images to a chosen destination, then offers to save a Note to a board. The helper has read/write access to user-selected locations for explicit export. Settings › General lets you open the editor inside Buvard.
5. Choose File › “Save a Copy…” to export a .mural file. Use File › “Open Board…” to import it. “Send Copy…” opens the macOS share menu. Boards are stored on the Mac.

Apple integrations:
- File › Add from App › “Add from Shortcuts…” offers “Allow Access” to list shortcut names, subtitles, colors and folders through Shortcuts Events (com.apple.shortcuts.events, access group com.apple.shortcuts.run). Buvard uses Apple Events only to read this list. “Run” opens shortcuts://run-shortcut only for eligible shortcuts on owned, non-imported boards. Shortcuts also offers Buvard’s “Open Board” and “New Board”.
- WeatherKit uses the chosen coordinates. “Data Sources” credits Apple Weather. Forecasts stay in memory and use no device location. MusicKit playback requires Apple Music authorization and a subscription. “Open in Music” opens Music. Buvard stores no audio from Apple Music.

Privacy and purchase verification:
- The app fetches link previews without cookies or cache and checks for local network addresses before each request and redirect. Imported boards need permission to load remote content.
- Buvard checks AppTransaction at launch and keeps the original app version and purchase date in memory only. If verification returns an unverified or revoked purchase, “Verify App Store Purchase…” appears in Settings… › General. Boards remain available even when StoreKit is offline.
- Optional tip (`com.joaocosta.Mural.tip.developer`, Consumable, $4.00 USD): in the sidebar footer heart button next to Settings and in Settings… › General › “Support Buvard”. Uses StoreKit 2 (Product, PurchaseAction, launch Transaction.updates/unfinished) and unlocks no extra features.
- Data Not Collected. Policies: https://buvard.pages.dev/en/privacy/ (pt-BR: /privacidade/, es: /es/privacidad/, de: /de/datenschutz/, fr: /fr/confidentialite/).
```

## Português (Brasil)

```text
O Buvard é um app de murais para Mac em português do Brasil, inglês, espanhol, alemão e francês, compra única, sem login, anúncios, servidor próprio ou assinaturas, e uma contribuição consumível opcional ao desenvolvedor (`com.joaocosta.Mural.tip.developer`, US$ 4,00).

Como testar:
1. Em Arquivo › Novo Mural…, dê um nome e cole texto ou link com ⌘V (pressione Return se surgir escolha). Abra um cartão de link para navegar em uma WebKit não persistente, com “Abrir no navegador” e “Copiar link”. O acesso à web aberta sustenta a proposta 16+.
2. Use “Fotos…” na barra de criação para o seletor do sistema. Arquivo › “Adicionar do app Lembretes…” e “Adicionar do app Calendário…” usam EventKit, com pedido em “Permitir acesso”. Marcar um lembrete o atualiza no Lembretes; apagar o cartão preserva o lembrete. Referências a arquivos usam permissões de leitura vinculadas ao app no Mac de origem.
3. Clique no ícone da barra de menus para abrir o editor por padrão. Altere a ação em Ajustes › Painel. O atalho configurável ⌃⌥⌘M e Janela › Abrir Painel de Murais abrem o painel. Fechar a última janela mantém o ícone. Use Sair do Buvard ou ⌘Q para encerrar. Abrir ao Iniciar Sessão é opcional (SMAppService.mainApp).
4. Abra o editor pela barra de menus ou em Janela › Abrir Editor de Texto. O Editor do Buvard (com.joaocosta.Mural.Editor, Contents/Helpers) roda em sandbox a pedido, guarda rascunhos e sai com o Buvard. Colar no Mural… (⌘↩) usa o App Group e mural://paste para criar uma Nota num mural escolhido, com título opcional. Nos dois modos, Arquivo › Exportar como Markdown… salva um .md ou uma pasta com texto e imagens no destino escolhido. Ao concluir, oferece salvar uma Nota no mural. O auxiliar usa acesso de leitura e escrita ao destino escolhido para a exportação explícita. Ajustes › Geral permite abrir o editor no próprio Buvard.
5. Em Arquivo › “Salvar uma Cópia…”, exporte um arquivo .mural. Use Arquivo › “Abrir Mural…” para importá-lo. “Enviar Cópia…” abre o menu de compartilhamento do macOS. Os murais ficam no Mac.

Integrações com a Apple:
- Arquivo › Adicionar de App › “Adicionar do app Atalhos…” pede “Permitir acesso” para ler nomes, subtítulos, cores e pastas via Shortcuts Events (com.apple.shortcuts.events, grupo com.apple.shortcuts.run). Apple Events só lê essa lista. “Rodar” abre shortcuts://run-shortcut para atalhos compatíveis em murais próprios não importados. O Atalhos traz “Abrir Mural” e “Novo Mural”.
- WeatherKit usa coordenadas escolhidas, atribui ao Tempo da Apple em “Fontes de dados”, mantém previsões em memória e não usa localização do Mac. MusicKit exige autorização e assinatura do Apple Music; “Abrir no Música” abre o app Música e o Buvard não guarda áudio.

Privacidade e compra:
- O Buvard busca prévias sem cookies ou cache e verifica os endereços de rede local antes de cada pedido e redirecionamento. Murais importados pedem permissão para carregar conteúdo remoto.
- O Buvard consulta AppTransaction ao abrir e mantém a versão original do app e a data da compra apenas em memória. Se a verificação indicar compra não validada ou revogada, “Verificar Compra na App Store…” aparece em Ajustes… › Geral. Os murais continuam disponíveis mesmo sem conexão.
- Apoio opcional (`com.joaocosta.Mural.tip.developer`, consumível, US$ 4,00): no botão de coração ao lado de Ajustes na barra lateral e em Ajustes… › Geral › “Apoiar o Buvard”. Usa StoreKit 2 (Product, PurchaseAction, Transaction.updates/unfinished ao abrir) e não altera recursos.
- Dados não coletados. Políticas: https://buvard.pages.dev/privacidade/ (en: /en/privacy/, es: /es/privacidad/, de: /de/datenschutz/, fr: /fr/confidentialite/).
```
