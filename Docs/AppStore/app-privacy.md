# Privacidade do app no App Store Connect · App Privacy

## Português (Brasil)

**Resposta proposta** no App Store Connect › Buvard › App Privacy › Get Started: **“No, we do not collect data from this app”**.
A declaração na loja será **Dados não coletados**. As políticas ficam em `https://buvard.pages.dev/privacidade/`,
`https://buvard.pages.dev/en/privacy/`, `https://buvard.pages.dev/es/privacidad/`, `https://buvard.pages.dev/de/datenschutz/` e
`https://buvard.pages.dev/fr/confidentialite/`. O campo opcional User Privacy Choices URL fica vazio.

O Buvard dispensa conta própria, servidor do desenvolvedor, publicidade, rastreamento e telemetria. O app e seu
Editor declaram zero tipos de dados coletados e rastreamento desativado nos manifestos de privacidade.

| Dados e fluxos | Tratamento no app |
|---|---|
| Conteúdo de murais | Os murais ficam no Mac. A pessoa pode salvar um arquivo .mural ou enviar uma cópia pelo menu de compartilhamento do macOS. O arquivo pode conter notas, contatos, lembretes, endereços remotos, lugares escolhidos e metadados originais de fotos e vídeos, incluindo localização. |
| Localização e buscas | O Tempo recebe as coordenadas do lugar escolhido. Mapas, busca de livros e Apple Music recebem os termos ou dados necessários para suas funções. O Buvard dispensa acesso à localização do Mac. |
| Permissões | EventKit lê os eventos do Calendário e permite marcar lembretes como concluídos. O seletor de fotos entrega os itens escolhidos. Contatos colados e arquivos vCard são lidos localmente. O app Atalhos só fornece a lista de atalhos após autorização. |
| Compra e apoio | A App Store processa a compra do app e a contribuição consumível opcional ao desenvolvedor (`com.joaocosta.Mural.tip.developer`). O app consulta o StoreKit, mantém os murais acessíveis se a verificação falhar e não envia nem armazena histórico de compras em servidor próprio. Relatórios de falha e uso disponibilizados pela Apple dependem do compartilhamento nos Ajustes do Sistema. |
| Editor | O auxiliar guarda o rascunho localmente. O App Group contém preferências de aparência, o sinal de abertura e transferências de rascunhos. A pessoa escolhe onde salvar o Markdown e as cópias das imagens. As imagens podem incluir localização e outros metadados. |
| Suporte | Mensagens enviadas voluntariamente por e-mail chegam ao desenvolvedor. Conferir a prática de retenção, o provedor do site e a descrição pública antes de publicar. |
| Spotlight | O índice recebe nomes de murais e identificadores internos. O conteúdo dos cartões fica fora do índice. |
| Prévias de links e navegação | Sites de destino podem receber o IP e o endereço solicitado. Na busca do Buvard, podem receber também até cinco idiomas preferidos e a identificação padrão do sistema. A sessão de prévia não usa cookies, credenciais armazenadas ou cache do sistema e bloqueia a rede local. A navegação usa dados de site não persistentes. Conteúdo remoto em murais importados exige consentimento. |

A resposta proposta se baseia no que o desenvolvedor e seus parceiros recebem. Serviços da Apple processam
suas próprias solicitações. Os sites acessados por links adicionados pelas pessoas recebem pedidos de prévia ou
de navegação. O desenvolvedor não recebe esses dados. Consulte a orientação oficial para tráfego da web aberta.
[App privacy details on the App Store](https://developer.apple.com/app-store/app-privacy-details/).

**StretchText 1.1.0.** A inspeção estática das fontes dos produtos StretchText e StretchTextUI na revisão
`e869bab65c434915944c82939f400fd337852c0b` não encontrou coleta, envio de dados nem telemetria próprios.
**A CONFERIR** no relatório de privacidade da build final. O texto exato da primeira pergunta e os nomes dos
controles na versão atual do App Store Connect também ficam a conferir na tela.

## English (U.S.)

**Proposed answer** in App Store Connect › Buvard › App Privacy › Get Started: **“No, we do not collect data from this app”**.
The store disclosure will read **Data Not Collected**. The policies are at `https://buvard.pages.dev/privacidade/`,
`https://buvard.pages.dev/en/privacy/`, `https://buvard.pages.dev/es/privacidad/`, `https://buvard.pages.dev/de/datenschutz/` and
`https://buvard.pages.dev/fr/confidentialite/`. Leave the optional User Privacy Choices URL field blank.

Buvard uses no separate account, developer server, advertising, tracking or telemetry. The main app and its
editor declare zero collected data types and no tracking in their privacy manifests.

| Data and flows | How the app handles it |
|---|---|
| Board content | Boards stay on the Mac. Users can save a .mural file or send a copy through the macOS share menu. The file can include notes, contacts, reminders, remote addresses, selected places, and original photo and video metadata such as location. |
| Location and searches | Weather receives the selected place’s coordinates. Maps, book search and Apple Music receive the terms or data needed for their features. Buvard does not request the Mac’s location. |
| Permissions | EventKit reads Calendar events and lets users complete reminders. The photo picker supplies selected items. Pasted contacts and vCard files are read locally. The Shortcuts app supplies its list after authorization. |
| Purchases and tip | The App Store handles the app purchase and the optional consumable developer tip (`com.joaocosta.Mural.tip.developer`). Buvard uses StoreKit, keeps boards accessible if verification fails, and neither sends nor stores purchase history on a developer server. Crash and usage reports from Apple depend on sharing settings in System Settings. |
| Editor | The helper saves its draft locally. The App Group stores appearance preferences, the launch signal and draft transfers. The user chooses where to export Markdown and image copies. Images may contain location and other metadata. |
| Support | Voluntary support emails reach the developer. Verify retention practices, website hosting and the public description before publishing. |
| Spotlight | The index receives board names and internal identifiers. It excludes card content. |
| Link previews and browsing | Destination websites can receive the IP and requested address. Buvard’s requests can also include up to five preferred languages and the system’s default identification. The preview session uses no cookies, stored credentials or system cache and blocks the local network. Browsing uses non-persistent website data. Remote content on imported boards requires consent. |

The proposed answer is based on what the developer and its partners receive. Apple services process their own
requests. Sites reached from links people add receive preview or browsing requests. The developer does not receive
this data. See Apple’s guidance on open-web traffic.
[App privacy details on the App Store](https://developer.apple.com/app-store/app-privacy-details/).

**StretchText 1.1.0.** Static inspection of StretchText and StretchTextUI sources at revision
`e869bab65c434915944c82939f400fd337852c0b` found no data collection, transmission or telemetry in those products.
**TO VERIFY** in the final build’s privacy report. The first question’s exact wording and current App Store Connect
control labels also remain to be checked in the form.
