# Questionário "App Privacy" (Privacidade do app) do Buvard

Onde: App Store Connect › Apps › Buvard › barra lateral **App Privacy** (Privacidade do app). Papel exigido: Account
Holder, Admin ou App Manager.

Fontes, conferidas em 26/11/2026:
- [Manage app privacy](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy)
  (passos e ordem das telas).
- [App privacy details on the App Store](https://developer.apple.com/app-store/app-privacy-details/) (o que conta
  como "coletar").
- Prova no código: o levantamento de privacidade de 26/11/2026, feito arquivo por arquivo e guardado fora do
  repositório (citado como "Inventário §N"), com as correções de 26/11: Lembretes é usado (`Mural/Reminders/EventKitReminders.swift`), a capa do Apple Music não vai no pacote
  compartilhado, e o texto novo da permissão do Apple Music.

Resultado na página da loja: **"Dados não coletados"** (Data Not Collected).

## Respostas, na ordem em que o App Store Connect pergunta

### 1. Get Started › "Você ou seus parceiros terceiros coletam dados deste app?"

**Resposta: "No, we do not collect data from this app"** (Não, não coletamos dados deste app). Depois, **Save**.

- Por quê: a Apple chama de "coletar" mandar dados para fora do aparelho de um jeito que o desenvolvedor ou seus
  parceiros possam acessá-los por mais tempo do que o necessário para atender o pedido na hora. O Buvard não tem
  servidor, SDK de análise, anúncio, login nem parceiro: nenhum dado chega ao desenvolvedor.
- Prova: Inventário §1 (nota abaixo da tabela: nenhum host próprio nem de terceiro fixo no código; os únicos são
  `itunes.apple.com`, `maps.apple` e `maps.apple.com`), §5 (sem SDK de terceiros), §4 (os dois manifestos de
  privacidade com `NSPrivacyCollectedDataTypes` vazio e `NSPrivacyTracking` falso).

Com "No", o App Store Connect não faz mais perguntas: não há tipos de dado, finalidades, "ligado à pessoa" nem
rastreamento para responder (segundo a página "Manage app privacy").

### 2. Publish

Clicar em **Publish** no alto e confirmar em "Publish Your App Privacy Responses?". Isso declara que as respostas são
verdadeiras e que serão atualizadas se o app mudar.

### 3. Privacy Policy (na mesma tela, "Edit" ao lado de Privacy Policy)

- **Privacy Policy URL**: `ENDEREÇO-A-DEFINIR/privacidade/` (página em `Docs/site/privacidade.md`). Na página em
  inglês da loja, se houver: `ENDEREÇO-A-DEFINIR/en/privacy/`.
- **User Privacy Choices URL** (opcional): deixar vazio. Não há escolhas de privacidade a fazer fora do app: nada é
  coletado.
- A mudança de URL sai junto com a próxima versão enviada.

## Conferência por tipo de dado (para ter certeza de que "No" é a resposta certa)

Cada linha é um dos tipos que o questionário listaria se a resposta fosse "Yes". Nenhum é coletado.

| Tipo de dado (nome da Apple) | O que o app faz | Coletado? | Prova |
|---|---|---|---|
| Contact Info (nome, e-mail, telefone, endereço) | Não pede; não há conta | Não | §1, §5 |
| Health & Fitness | Não usa | Não | §2 |
| Financial Info | A compra é feita pela App Store; o app só pergunta à App Store se a cópia foi comprada | Não | §1 item 12 |
| Location (precisa ou aproximada) | Não usa a localização do Mac; o Tempo manda à Apple as coordenadas do lugar escolhido no cartão, atendidas na hora | Não | §1 item 1, §2 (Localização) |
| Sensitive Info | Não usa | Não | §2 |
| Contacts | Não pede acesso; só lê um contato colado, no Mac | Não | §2 (Contatos) |
| User Content (fotos, áudio, texto, outros) | Fica no Mac e no iCloud da própria pessoa; o desenvolvedor não tem acesso | Não | §1 itens 10, 11, 14; §3 |
| Browsing History | Páginas abertas no app não são registradas nem enviadas ao desenvolvedor | Não | §1 itens 7 e 8 |
| Search History | Buscas de lugar, de livro e de música vão à Apple e são atendidas na hora | Não | §1 itens 3, 4, 6 |
| Identifiers (usuário, aparelho) | Não cria nem envia identificador | Não | §1, §4 |
| Purchases | Só a Apple vê a transação | Não | §1 item 12 |
| Usage Data | Sem telemetria | Não | §1 (nota), §5 |
| Diagnostics | Sem código de diagnóstico no app; relatórios de falha só pelo Organizer do Xcode, quando a pessoa permite | Não | §1 item 13 |
| Other Data | Nenhum | Não | §1 |

Serviços da Apple (Tempo, Mapas, Apple Music, busca de livros, iCloud, App Store): a página da Apple diz "You are not
responsible for disclosing data collected by Apple". O que vai para eles é atendido pela Apple e não chega ao
desenvolvedor. O iCloud e o iCloud Drive guardam dados na conta da própria pessoa.

## O caso de dúvida: prévia de link e páginas da web dentro do app

É o único fluxo para alguém que não é a Apple (Inventário §1, itens 7 e 8, e a nota sobre `RemoteContentConsent`).

- **O que acontece**: ao mostrar um cartão de link, o app pede a página ao site do link para tirar título, imagem e
  ícone; o site recebe o IP, o endereço pedido, até cinco idiomas do sistema e a identificação padrão do sistema, sem
  cookies (sessão `ephemeral`, sem armazenamento de cookies, `SystemLinkPreviewFetcher.swift:75-85`). Ao abrir o
  cartão, a página carrega num WebKit sem dados guardados (`websiteDataStore = .nonPersistent()`,
  `LinkPageController.swift:79`). Em mural próprio a prévia é buscada sozinha quando o cartão aparece; em mural
  recebido de fora, só depois de a pessoa permitir.
- **Por que continua "dados não coletados"**:
  1. O site do link não é parceiro do desenvolvedor: não há contrato, SDK nem envio de dados a ele por conta do app.
     É a pessoa quem escolhe o link, como num navegador.
  2. A página da Apple diz, sobre web views: "Data collected via web traffic must be declared, unless you are
     enabling the user to navigate the open web". Abrir qualquer site que a pessoa pôs no mural é exatamente
     "navegar na web aberta".
  3. Nada do que o site recebe volta ao desenvolvedor, e o app não guarda cookies nem identificador.
- **Como a dúvida fica coberta**: a política de privacidade descreve esse fluxo com o que o site recebe (seção "Sites
  de terceiros"), e a classificação etária responde "sim" a acesso irrestrito à web (16+).
- **Se a revisão discordar**: o caminho menos custoso é explicar nas notas de revisão (já está em
  `Docs/AppReviewNotes.md`); mudar a resposta para "Yes" exigiria declarar tipos que o desenvolvedor de fato não
  recebe, o que deixaria a página da loja menos exata.

## O que ficou sem conferir

- O texto exato da primeira pergunta na tela (a página de ajuda descreve a pergunta, mas não a cita palavra por
  palavra). As duas respostas ("No, we do not collect data from this app" / "Yes, we collect data from this app")
  estão citadas na ajuda.
- Se o pacote StretchText, a única dependência de fora (do próprio desenvolvedor), usa a rede (Inventário §5).
  Antes de enviar: gerar o "Privacy Report" do Xcode no arquivo da build (Inventário §4).
