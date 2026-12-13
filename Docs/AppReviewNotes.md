# Notas para a revisão da Apple

O bloco em inglês é o texto proposto para o campo **Notes** no App Store Connect. O bloco em português
é a versão equivalente. Os nomes de menu refletem a interface real do Buvard em cada idioma.

## English (U.S.)

```text
Buvard is a paid Mac board app available in English, Brazilian Portuguese, Spanish, German and French, with no sign-in, demo credentials, ads, developer server, in-app purchases or subscriptions.

To test:
1. Choose File › New Board…, name the board and paste text or a web address with Command-V. Press Return if a choice appears. Open a link card to browse in a non-persistent WebKit view. “Open in Browser” and “Copy Link” are in the link view. Open web access gives a proposed 16+ rating.
2. Use “Photos…” on the creation bar to open the system photo picker. File › “Add from Reminders…” and “Add from Calendar…” use EventKit. Access is requested from the relevant view with “Allow Access”. Checking a reminder updates Reminders. Deleting its card keeps the original reminder. File references use read-only, app-scoped bookmarks on the original Mac.
3. Open the boards panel with the menu bar icon, the default Control-Option-Command-M shortcut, or Window › “Open Boards Panel”. The shortcut uses RegisterEventHotKey in the sandbox and can be changed in Buvard › Settings… › Panel. Closing the last window keeps the menu bar icon. “Quit Buvard” or Command-Q quits. “Open at Login” is opt-in and uses SMAppService.mainApp.
4. Choose Window › “Open Text Editor”, or “Open Text Editor…” in the menu bar panel. The sandboxed Buvard Editor (com.joaocosta.Mural.Editor, Contents/Helpers) opens on request, with its own Dock icon and Quit command. It saves drafts on closing and exits when Buvard quits. It may prompt if a draft is incomplete. “Paste to Board…” (Command-Return) uses the shared App Group and a mural://paste link to open the board picker. The helper’s network access is for Apple Music catalog searches under Insert › Music…. To keep the editor in Buvard, turn off “Open the text editor as a separate app” in Settings… › General.
5. Test sharing with two Macs or macOS users on different Apple Accounts with iCloud Drive on. On Mac A, choose File › Share… › “Invite People…”. Open the invitation on Mac B to see the board and follow updates in view-only mode. “Keep copies in iCloud Drive” in Settings… › General controls separate .mural copies of owned boards. CloudKit strips detected location metadata from photos and videos before upload. Full iCloud Drive copies may retain it.

Apple integrations:
- File › Add from App › “Add from Shortcuts…” offers “Allow Access” to list shortcut names, subtitles, colors and folders through Shortcuts Events (com.apple.shortcuts.events, access group com.apple.shortcuts.run). Buvard uses Apple Events only to read this list. “Run” opens shortcuts://run-shortcut only for eligible shortcuts on owned, non-imported boards. Shortcuts also offers Buvard’s “Open Board” and “New Board”. Spotlight indexes owned board names, without card contents.
- WeatherKit uses the chosen coordinates. “Data Sources” credits Apple Weather. Forecasts stay in memory and use no device location. MusicKit playback requires Apple Music authorization and a subscription. “Open in Music” opens Music. Buvard stores no audio from Apple Music.

Privacy and purchase verification:
- The app fetches link previews without cookies or cache and blocks local network addresses. The macOS fallback can follow redirects before validation. Results with a non-public final address are discarded. External boards need permission to fetch remote previews.
- Buvard checks AppTransaction at launch and keeps the original app version and purchase date in memory only. If verification returns an unverified or revoked purchase, “Verify App Store Purchase…” appears in Settings… › General. Boards remain available even when StoreKit is offline.
- Data Not Collected. Policies: ENDEREÇO-A-DEFINIR/en/privacy/ (pt-BR: /privacidade/, es: /es/privacidad/, de: /de/datenschutz/, fr: /fr/confidentialite/).
```

## Português (Brasil)

```text
O Buvard é um app de murais para Mac em português do Brasil, inglês, espanhol, alemão e francês, com compra única, sem login, conta de demonstração, anúncios, servidor próprio, compras no app ou assinaturas.

Como testar:
1. Em Arquivo › Novo Mural…, dê um nome e cole texto ou link com ⌘V (pressione Return se surgir escolha). Abra um cartão de link para navegar em uma WebKit não persistente, com “Abrir no navegador” e “Copiar link”. O acesso à web aberta sustenta a proposta 16+.
2. Use “Fotos…” na barra de criação para o seletor do sistema. Arquivo › “Adicionar do app Lembretes…” e “Adicionar do app Calendário…” usam EventKit, com pedido em “Permitir acesso”. Marcar um lembrete o atualiza no Lembretes; apagar o cartão preserva o lembrete. Referências a arquivos usam permissões de leitura vinculadas ao app no Mac de origem.
3. Abra o painel pelo ícone da barra de menus, por ⌃⌥⌘M ou Janela › “Abrir Painel de Murais”. O atalho usa RegisterEventHotKey e muda em Buvard › Ajustes… › Painel. Fechar a última janela mantém o ícone; “Sair do Buvard” ou ⌘Q encerra o app. “Abrir ao Iniciar Sessão” é opcional (SMAppService.mainApp).
4. Em Janela › “Abrir Editor de Texto” ou “Abrir editor de texto…” no painel, o Editor do Buvard (com.joaocosta.Mural.Editor, Contents/Helpers) roda em sandbox a pedido, com ícone no Dock e Sair próprio. Salva rascunhos ao fechar, sai com o Buvard e pode confirmar rascunho incompleto. “Colar no Mural…” (⌘↩) usa o App Group e mural://paste para escolher o mural. A rede do Editor serve à busca do Apple Music em Inserir › Música…. Para usá-lo no Buvard, desligue “Abrir o editor de texto como app separado” em Ajustes… › Geral.
5. Use dois Macs ou usuários com Contas Apple diferentes e iCloud Drive ligado. No Mac A, em Arquivo › Compartilhar… › “Convidar pessoas…”, envie o convite e abra no Mac B em modo de leitura. “Guardar cópias no iCloud Drive” (Ajustes… › Geral) controla cópias .mural dos seus murais. O CloudKit remove a localização detectada de fotos e vídeos; cópias no iCloud Drive podem mantê-la.

Integrações com a Apple:
- Arquivo › Adicionar de App › “Adicionar do app Atalhos…” pede “Permitir acesso” para ler nomes, subtítulos, cores e pastas via Shortcuts Events (com.apple.shortcuts.events, grupo com.apple.shortcuts.run). Apple Events só lê essa lista. “Rodar” abre shortcuts://run-shortcut para atalhos compatíveis em murais próprios não importados. O Atalhos traz “Abrir Mural” e “Novo Mural”. O Spotlight indexa só nomes de murais próprios.
- WeatherKit usa coordenadas escolhidas, atribui ao Tempo da Apple em “Fontes de dados”, mantém previsões em memória e não usa localização do Mac. MusicKit exige autorização e assinatura do Apple Music; “Abrir no Música” abre o app Música e o Buvard não guarda áudio.

Privacidade e compra:
- Prévias de links sem cookies ou cache e bloqueio de rede local. A busca de reserva do macOS pode seguir redirecionamentos antes da validação e resultados não públicos são descartados. Murais externos pedem permissão para prévias remotas.
- O Buvard consulta AppTransaction ao abrir e mantém a versão original do app e a data da compra apenas em memória. Se a verificação indicar compra não validada ou revogada, “Verificar Compra na App Store…” aparece em Ajustes… › Geral. Os murais continuam disponíveis mesmo sem conexão.
- Dados não coletados. Políticas: ENDEREÇO-A-DEFINIR/privacidade/ (en: /en/privacy/, es: /es/privacidad/, de: /de/datenschutz/, fr: /fr/confidentialite/).
```
