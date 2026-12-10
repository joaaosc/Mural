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

**Resultado esperado: 16+.** A resposta “Sim” para “Unrestricted Web Access” fundamenta a faixa pela tabela da Apple.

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
| User-Generated Content | Não | Não há distribuição ampla de conteúdo entre pessoas: o mural é compartilhado por convite do iCloud ou por link que o dono envia, só para ver, sem feed, busca pública ou lista de murais de outras pessoas. Ver a dúvida abaixo. |
| Social Media | Não | Sem perfis, seguidores ou publicação. |
| Social Media Disabled for Users Under 13 | Não se aplica | Não há rede social. |
| Messaging and Chat | Não | As pessoas não conversam pelo app; quem recebe um mural só o vê. |
| Shared Location | Não | O app não compartilha a posição atual ou contínua de uma pessoa. Cartões de Mapas e Tempo mostram lugares escolhidos. Metadados de localização detectados em fotos e vídeos são removidos antes do envio pelo CloudKit. |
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

## Compartilhamento por link

O dono pode disponibilizar um mural para qualquer pessoa com o link, com acesso de leitura. Como o app não tem
lista nem feed público, a resposta proposta é “Não” para User-Generated Content. Quem publica deve confirmar
o enquadramento desse compartilhamento no questionário.

---

# Buvard age rating · English (U.S.)

App Store Connect › Apps › Buvard › General › App Information › Age Ratings › Set Up Age Ratings or Edit.
**Expected result: 16+.** Answer Yes to Unrestricted Web Access. A link card opens the web in a view that
can follow links and go back or forward, with HTTPS required.
[Set an app age rating](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating)
and [Age ratings values and definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions).

| Section | Answers and reasons |
|---|---|
| In-App Controls | No to Parental Controls and Age Assurance. No parental controls or age checks. |
| Capabilities | Yes to Unrestricted Web Access. Proposed No to User-Generated Content because there is no public directory or feed. Board owners can invite recipients or grant view-only access by link. No to Social Media, Messaging and Chat, Shared Location, and Advertising. Social Media Disabled for Users Under 13 is not applicable. Maps and Weather cards show chosen places. Buvard does not share someone’s current or ongoing location and removes detected location metadata from photos and videos before sending them through CloudKit. |
| Mature Themes | None for Profanity or Crude Humor, Horror/Fear Themes and Alcohol, Tobacco, or Drug Use or References. No to Dating and Relationships. The app has no dating, relationship or virtual companion features. |
| Medical or Wellness | None for Medical or Treatment Information and Health or Wellness Topics. |
| Sexuality or Nudity | None for Mature or Suggestive Themes, Sexual Content or Nudity, and Graphic Sexual Content and Nudity. |
| Violence | None for Cartoon or Fantasy Violence, Realistic Violence, Prolonged Graphic or Sadistic Realistic Violence, and Guns or Other Weapons. |
| Chance-Based Activities | No to Gambling and Loot Boxes. None for Simulated Gambling and Contests. |
| Additional Information | Proposed 16+, with Age Categories and Override set to Not Applicable and no Age Suitability URL. The privacy policy states the proposed rating and that the app is not intended for children. |

The owner can share a board with anyone who has its link. The publisher should confirm the proposed answer to
User-Generated Content based on this access model. Confirm the calculated rating, Brazilian storefront rating,
and exact answer labels in the form before saving. The proposed rating assumes the current in-app browser behavior.
