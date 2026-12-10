# Privacidade do app no App Store Connect · App Privacy

## Português (Brasil)

**Resposta proposta** no App Store Connect › Buvard › App Privacy › Get Started: **“No, we do not collect data from this app”**.
A declaração na loja será **Dados não coletados**. As políticas ficam em `ENDEREÇO-A-DEFINIR/privacidade/`,
`ENDEREÇO-A-DEFINIR/en/privacy/`, `ENDEREÇO-A-DEFINIR/es/privacidad/`, `ENDEREÇO-A-DEFINIR/de/datenschutz/` e
`ENDEREÇO-A-DEFINIR/fr/confidentialite/`. O campo opcional User Privacy Choices URL fica vazio.

O Buvard dispensa conta própria, servidor do desenvolvedor, publicidade, rastreamento e telemetria. O app e seu
Editor declaram zero tipos de dados coletados e rastreamento desativado nos manifestos de privacidade.

| Dados e fluxos | Tratamento no app |
|---|---|
| Conteúdo de murais | Fica no Mac e, quando aplicável, na conta iCloud da pessoa. O compartilhamento por CloudKit pode incluir notas, contatos e lembretes escolhidos, metadados de links e endereços de imagens remotas. O Buvard remove a localização detectada de fotos e vídeos enviados pelo CloudKit e deixa de enviar o arquivo se a limpeza falhar. A cópia completa no iCloud Drive pode preservar a localização original. |
| Localização e buscas | O Tempo recebe as coordenadas do lugar escolhido. Mapas, busca de livros e Apple Music recebem os termos ou dados necessários para suas funções. O Buvard dispensa acesso à localização do Mac. |
| Permissões | EventKit lê os eventos do Calendário e permite marcar lembretes como concluídos. O seletor de fotos entrega os itens escolhidos. Contatos colados e arquivos vCard são lidos localmente. O app Atalhos só fornece a lista de atalhos após autorização. |
| Compra e uso | A App Store processa a compra. O app consulta o StoreKit e mantém os murais acessíveis se a verificação falhar. Relatórios de falha e uso disponibilizados pela Apple dependem do compartilhamento nos Ajustes do Sistema. |
| Spotlight | O índice recebe o nome de cada mural próprio e um identificador interno. O conteúdo dos cartões e os murais recebidos ficam fora do índice. |
| Prévias de links e navegação | Sites de destino podem receber o IP e o endereço solicitado. Na busca do Buvard, podem receber também até cinco idiomas preferidos e a identificação padrão do sistema. A sessão de prévia não usa cookies, credenciais armazenadas ou cache do sistema e bloqueia a rede local. A busca de reserva do macOS pode seguir um redirecionamento para a rede local e o Buvard descarta o resultado se o destino final não for público. A navegação usa dados de site não persistentes. Prévias remotas em murais importados ou recebidos exigem consentimento. |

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
The store disclosure will read **Data Not Collected**. The policies are at `ENDEREÇO-A-DEFINIR/privacidade/`,
`ENDEREÇO-A-DEFINIR/en/privacy/`, `ENDEREÇO-A-DEFINIR/es/privacidad/`, `ENDEREÇO-A-DEFINIR/de/datenschutz/` and
`ENDEREÇO-A-DEFINIR/fr/confidentialite/`. Leave the optional User Privacy Choices URL field blank.

Buvard uses no separate account, developer server, advertising, tracking or telemetry. The main app and its
editor declare zero collected data types and no tracking in their privacy manifests.

| Data and flows | How the app handles it |
|---|---|
| Board content | Stays on the Mac and, where applicable, in the user’s iCloud account. CloudKit sharing can include selected notes, contacts and reminders, link metadata and remote image addresses. Buvard removes detected location metadata from photos and videos sent through CloudKit and skips the file if removal fails. The full iCloud Drive copy may retain the original location. |
| Location and searches | Weather receives the selected place’s coordinates. Maps, book search and Apple Music receive the terms or data needed for their features. Buvard does not request the Mac’s location. |
| Permissions | EventKit reads Calendar events and lets users complete reminders. The photo picker supplies selected items. Pasted contacts and vCard files are read locally. The Shortcuts app supplies its list after authorization. |
| Purchase and use | The App Store handles the purchase. Buvard checks it with StoreKit and keeps boards accessible if verification fails. Crash and usage reports from Apple depend on sharing settings in System Settings. |
| Spotlight | The index receives each owned board’s name and an internal identifier. It excludes card content and received boards. |
| Link previews and browsing | Destination websites can receive the IP and requested address. Buvard’s requests can also include up to five preferred languages and the system’s default identification. The preview session uses no cookies, stored credentials or system cache and blocks the local network. The macOS fallback may follow a redirect to the local network, and Buvard discards the result if the final address is not public. Browsing uses non-persistent website data. Remote previews on imported or received boards require consent. |

The proposed answer is based on what the developer and its partners receive. Apple services process their own
requests. Sites reached from links people add receive preview or browsing requests. The developer does not receive
this data. See Apple’s guidance on open-web traffic.
[App privacy details on the App Store](https://developer.apple.com/app-store/app-privacy-details/).

**StretchText 1.1.0.** Static inspection of StretchText and StretchTextUI sources at revision
`e869bab65c434915944c82939f400fd337852c0b` found no data collection, transmission or telemetry in those products.
**TO VERIFY** in the final build’s privacy report. The first question’s exact wording and current App Store Connect
control labels also remain to be checked in the form.
