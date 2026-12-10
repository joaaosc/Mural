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
- StoreKit checks AppTransaction at launch. On error, “Verify App Store Purchase…” in Settings… › General retries on request and leaves boards available.
- Data Not Collected. Policies: ENDEREÇO-A-DEFINIR/en/privacy/ (pt-BR: /privacidade/, es: /es/privacidad/, de: /de/datenschutz/, fr: /fr/confidentialite/).
```

## Português (Brasil)

```text
O Buvard é um app de murais para Mac, disponível em português do Brasil, inglês, espanhol, alemão e francês, com compra única, sem login, conta de demonstração, anúncios, servidor próprio, compras no app ou assinaturas.

Como testar:
1. Escolha Arquivo › Novo Mural…, dê um nome ao mural e cole texto ou um link com ⌘V. Se houver uma escolha, pressione Return. Abra um cartão de link para navegar em uma visualização WebKit não persistente, com “Abrir no navegador” e “Copiar link”. O acesso à web aberta fundamenta a proposta de classificação 16+.
2. Use “Fotos…” na barra de criação para abrir o seletor de fotos do sistema. Arquivo › “Adicionar do app Lembretes…” e “Adicionar do app Calendário…” usam EventKit. O acesso é pedido com “Permitir acesso” na tela correspondente. Marcar um lembrete o atualiza no app Lembretes. Apagar seu cartão preserva o lembrete. Referências a arquivos usam permissões de leitura vinculadas ao app no Mac de origem.
3. Abra o painel pelo ícone da barra de menus, pelo atalho padrão ⌃⌥⌘M ou por Janela › “Abrir Painel de Murais”. O atalho usa RegisterEventHotKey e pode mudar em Buvard › Ajustes… › Painel. Fechar a última janela mantém o ícone. “Sair do Buvard” ou ⌘Q encerra o app. “Abrir ao Iniciar Sessão” depende de ativação e usa SMAppService.mainApp.
4. Escolha Janela › “Abrir Editor de Texto” ou “Abrir editor de texto…” no painel. O Editor do Buvard (com.joaocosta.Mural.Editor, Contents/Helpers) roda em sandbox e abre a pedido, com ícone no Dock e menu Sair próprio. O Editor salva rascunhos ao fechar e sai com o Buvard. Pode pedir confirmação se o rascunho estiver incompleto. “Colar no Mural…” (⌘↩) usa o grupo dos apps e um link mural://paste para abrir a escolha do mural. O Editor usa a rede para buscar no catálogo do Apple Music, em Inserir › Música…. Para usá-lo dentro do Buvard, desligue “Abrir o editor de texto como app separado” em Ajustes… › Geral.
5. Use dois Macs ou usuários do macOS, com Contas Apple diferentes e iCloud Drive ligado. No Mac A, escolha Arquivo › Compartilhar… › “Convidar pessoas…”. Abra o convite no Mac B para ver o mural e acompanhar mudanças em modo de leitura. “Guardar cópias no iCloud Drive”, em Ajustes… › Geral, controla as cópias .mural dos seus murais. O CloudKit recebe fotos e vídeos com a localização detectada removida. Cópias completas no iCloud Drive podem preservá-la.

Integrações com a Apple:
- Arquivo › Adicionar de App › “Adicionar do app Atalhos…” oferece “Permitir acesso” para listar nomes, subtítulos, cores e pastas pelo Shortcuts Events (com.apple.shortcuts.events, grupo com.apple.shortcuts.run). O Buvard usa Apple Events só para ler essa lista. “Rodar” abre shortcuts://run-shortcut para atalhos compatíveis em murais próprios não importados. O app Atalhos também oferece “Abrir Mural” e “Novo Mural” do Buvard. O Spotlight indexa os nomes de murais próprios, sem o conteúdo dos cartões.
- WeatherKit usa as coordenadas escolhidas. “Fontes de dados” atribui a previsão ao Tempo da Apple. A previsão fica em memória e dispensa a localização do Mac. Tocar pelo MusicKit exige autorização e assinatura do Apple Music. “Abrir no Música” abre o app Música. O Buvard não guarda áudio do Apple Music.

Privacidade e compra:
- O app busca prévias sem cookies ou cache e bloqueia endereços da rede local. A busca de reserva do macOS pode seguir redirecionamentos antes da verificação. Resultados com destino final não público são descartados. Murais de fora precisam de autorização para buscar prévias remotas.
- O StoreKit confere AppTransaction ao abrir. Se houver erro, “Verificar Compra na App Store…” em Ajustes… › Geral tenta novamente a pedido e mantém os murais disponíveis.
- Dados não coletados. Políticas: ENDEREÇO-A-DEFINIR/privacidade/ (en: /en/privacy/, es: /es/privacidad/, de: /de/datenschutz/, fr: /fr/confidentialite/).
```
