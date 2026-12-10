# Classificação etária do Buvard: respostas do questionário

Onde: App Store Connect › Apps › Buvard › Geral › **Informações do App** › Classificações etárias › **Set Up Age
Ratings** (ou **Edit**).

Fontes, conferidas em 26/11/2026:
- [Set an app age rating](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating)
  (passos e telas).
- [Age ratings values and definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions)
  (itens de cada seção, definições e a faixa que cada um dá). Esta é a versão nova do questionário, com as faixas 4+,
  9+, 13+, 16+ e 18+ e as seções "In-App Controls" e "Capabilities".
- Decisão de quem publica (26/11/2026): responder "sim" a acesso irrestrito à web, sem mudar o código.

**Resultado esperado: 16+ (global) e A16 (Brasil).** A resposta “Sim” para “Unrestricted Web Access” fundamenta a faixa pela tabela da Apple; confirme a faixa final exibida para o Brasil e demais lojas na tela antes de salvar.

Não conferido: os rótulos exatos das opções de frequência na tela. A tabela da Apple usa "Infrequent" e "Frequent";
abaixo, "Nenhum" é a opção de ausência (na tela, provavelmente "None").

## 1. In-App Controls (controles dentro do app)

| Item | Resposta | Por quê |
|---|---|---|
| Parental Controls | Não marcar | O app não tem ferramenta para pais limitarem conteúdo ou funções. |
| Age Assurance | Não marcar | O app não confere idade de ninguém (nem pela API de faixa etária, nem por documento). |

## 2. Capabilities (recursos)

| Item | Resposta | Por quê |
|---|---|---|
| **Unrestricted Web Access** | **Sim** | O cartão de link abre a web em uma visualização com navegação entre páginas e exige HTTPS (`LinkPageController.swift`, `LinkNavigationPolicy.swift`). A definição da Apple: "Users can navigate to any webpage within the app". Dá 16+. |
| User-Generated Content | A confirmar (proposta: Não) | Não há feed, diretório ou busca pública entre pessoas, mas o dono pode liberar um mural para qualquer pessoa com o link (acesso de leitura). Quem publica deve confirmar no formulário se esse compartilhamento por link público se enquadra ou não em conteúdo gerado por usuários (ver seção abaixo). |
| Social Media | Não | Sem perfis, seguidores ou publicação. |
| Social Media Disabled for Users Under 13 | Não se aplica | Não há rede social. |
| Messaging and Chat | Não | As pessoas não conversam pelo app; quem recebe um mural só o vê. |
| Shared Location | A confirmar (proposta: Não) | O app não lê nem compartilha a posição atual ou contínua da pessoa, e remove a localização detectada de fotos e vídeos antes do envio pelo CloudKit. Porém, cartões de Mapas e Tempo guardam e compartilham as coordenadas dos lugares escolhidos (e cópias completas no iCloud Drive podem preservar metadados originais de fotos e vídeos). Quem publica deve confirmar no formulário se o envio de coordenadas escolhidas em murais compartilhados se enquadra ou não neste item. |
| Advertising | Não | Sem anúncios. |

## 3. Mature Themes (temas adultos)

| Item | Resposta | Por quê |
|---|---|---|
| Profanity or Crude Humor | Nenhum | O app não traz conteúdo próprio além da interface e do mural de exemplo. |
| Horror/Fear Themes | Nenhum | Idem. |
| Alcohol, Tobacco, or Drug Use or References | Nenhum | Idem. |
| Dating and Relationships | Não | O app não tem recursos de namoro, relacionamentos ou companhia virtual. |

## 4. Medical or Wellness (saúde e bem-estar)

| Item | Resposta | Por quê |
|---|---|---|
| Medical or Treatment Information | Nenhum | Não é um app de saúde. |
| Health or Wellness Topics | Nenhum | Idem. |

## 5. Sexuality or Nudity (sexualidade e nudez)

| Item | Resposta | Por quê |
|---|---|---|
| Mature or Suggestive Themes | Nenhum | Sem conteúdo próprio desse tipo. |
| Sexual Content or Nudity | Nenhum | Idem. |
| Graphic Sexual Content and Nudity | Nenhum | Idem. |

## 6. Violence (violência)

| Item | Resposta | Por quê |
|---|---|---|
| Cartoon or Fantasy Violence | Nenhum | Sem conteúdo próprio desse tipo. |
| Realistic Violence | Nenhum | Idem. |
| Prolonged Graphic or Sadistic Realistic Violence | Nenhum | Idem. |
| Guns or Other Weapons | Nenhum | Idem. |

## 7. Chance-Based Activities (jogos de azar e sorteios)

| Item | Resposta | Por quê |
|---|---|---|
| Gambling | Não | Sem apostas. |
| Simulated Gambling | Nenhum | Sem jogos. |
| Contests | Nenhum | Sem concursos ou sorteios. |
| Loot Boxes | Não | Sem compras dentro do app. |

O que a pessoa abre na web, cola ou importa é escolha dela e é coberto pelo item de acesso irrestrito à web; o
questionário pergunta pelo conteúdo que o app traz.

## 8. Additional Information (informações adicionais)

| Campo | Resposta | Por quê |
|---|---|---|
| Classificação calculada | 16+ (conferir na tela) | Vem do acesso irrestrito à web. |
| Age Categories and Override | **Not Applicable** | Não é app para crianças (Made for Kids só existe para 4+ e 9+) e 16+ já é a faixa certa; não há termo de uso com idade mínima maior. |
| Age Suitability URL (opcional) | Vazio | Não há página própria sobre idade; a política menciona a proposta de 16+ e que o app não é destinado a crianças. |

A classificação calculada, a faixa exibida no Brasil e os nomes exatos das opções devem ser conferidos na tela antes de salvar.

## Pontos a confirmar no formulário (compartilhamento por link e coordenadas escolhidas)

- **User-Generated Content:** o dono pode disponibilizar um mural para qualquer pessoa com o link, com acesso de leitura. Mesmo sem feed ou catálogo público, quem publica deve confirmar no formulário da Apple se esse modelo de link público exige responder “Sim” ou “Não”.
- **Shared Location:** o app nunca consulta a localização do Mac e remove metadados de localização detectados em fotos e vídeos enviados pelo CloudKit, mas murais compartilhados incluem as coordenadas dos lugares adicionados em cartões de Mapas e Tempo. Quem publica deve confirmar no formulário se a definição da Apple abrange essas coordenadas escolhidas pelo usuário.

---

# Buvard age rating · English (U.S.)

App Store Connect › Apps › Buvard › General › App Information › Age Ratings › Set Up Age Ratings or Edit.
**Expected result: 16+ (global) and A16 (Brazil).** Answer Yes to Unrestricted Web Access. A link card opens the web in a view that
can follow links and go back or forward, with HTTPS required.
[Set an app age rating](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating)
and [Age ratings values and definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions).

| Section | Answers and reasons |
|---|---|
| In-App Controls | No to Parental Controls and Age Assurance. No parental controls or age checks. |
| Capabilities | Yes to Unrestricted Web Access. To confirm (proposed No) for User-Generated Content: there is no public directory or feed, but board owners can grant view-only access to anyone with a public link. To confirm (proposed No) for Shared Location: Buvard does not access or share live/ongoing device location and strips detected location metadata from photos and videos before CloudKit upload, but shared boards include chosen place coordinates from Maps and Weather cards (and full iCloud Drive copies may retain photo/video location). No to Social Media, Messaging and Chat, and Advertising. Social Media Disabled for Users Under 13 is not applicable. |
| Mature Themes | None for Profanity or Crude Humor, Horror/Fear Themes and Alcohol, Tobacco, or Drug Use or References. No to Dating and Relationships. The app has no dating, relationship or virtual companion features. |
| Medical or Wellness | None for Medical or Treatment Information and Health or Wellness Topics. |
| Sexuality or Nudity | None for Mature or Suggestive Themes, Sexual Content or Nudity, and Graphic Sexual Content and Nudity. |
| Violence | None for Cartoon or Fantasy Violence, Realistic Violence, Prolonged Graphic or Sadistic Realistic Violence, and Guns or Other Weapons. |
| Chance-Based Activities | No to Gambling and Loot Boxes. None for Simulated Gambling and Contests. |
| Additional Information | Proposed 16+, with Age Categories and Override set to Not Applicable and no Age Suitability URL. The privacy policy states the proposed rating and that the app is not intended for children. |

The owner can share a board with anyone who has its link, and shared boards include chosen place coordinates from
Maps and Weather cards. The publisher should confirm both User-Generated Content and Shared Location in the form
against Apple’s current definitions. Confirm the calculated global rating (16+), Brazilian storefront rating (A16),
and exact answer labels in the form before saving. The proposed rating assumes the current in-app browser behavior.
