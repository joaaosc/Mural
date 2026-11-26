# Classificação etária do Buvard: respostas do questionário

Onde: App Store Connect › Apps › Buvard › Geral › **Informações do App** › Classificações etárias › **Set Up Age
Ratings** (ou **Edit**).

Fontes, conferidas em 26/11/2026:
- [Set an app age rating](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating)
  (passos e telas).
- [Age ratings values and definitions](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions)
  (itens de cada seção, definições e a faixa que cada um dá). Esta é a versão nova do questionário, com as faixas 4+,
  9+, 13+, 16+ e 18+ e as seções "In-App Controls" e "Capabilities".
- Decisão de quem publica (26/11/2026, `final_fixes/PASSO-A-PASSO-PESSOA.md`, passo 8, e
  `final_fixes/R08-web-no-app-e-zonas-cinzentas/HANDOFF.md`): responder "sim" a acesso irrestrito à web, sem mudar o
  código.

**Resultado: 16+.** Ele vem de um único item, "Unrestricted Web Access", que pela tabela da Apple leva a 16+. Todos os
outros itens são "não" ou "nenhum".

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
| **Unrestricted Web Access** | **Sim** | O cartão de link abre qualquer endereço `http`/`https` dentro do app, com página anterior e próxima (`LinkPageController.swift`, `LinkNavigationPolicy.swift`). A definição da Apple: "Users can navigate to any webpage within the app". Dá 16+. |
| User-Generated Content | Não | Não há distribuição ampla de conteúdo entre pessoas: o mural é compartilhado por convite do iCloud ou por link que o dono envia, só para ver, sem feed, busca pública ou lista de murais de outras pessoas. Ver a dúvida abaixo. |
| Social Media | Não | Sem perfis, seguidores ou publicação. |
| Social Media Disabled for Users Under 13 | Não se aplica | Não há rede social. |
| Messaging and Chat | Não | As pessoas não conversam pelo app; quem recebe um mural só o vê. |
| Shared Location | Não | O app não usa a localização do Mac. Um cartão de Mapas ou de Tempo mostra um lugar escolhido, não onde a pessoa está. |
| Advertising | Não | Sem anúncios. |

## 3. Mature Themes (temas adultos)

| Item | Resposta | Por quê |
|---|---|---|
| Profanity or Crude Humor | Nenhum | O app não traz conteúdo próprio além da interface e do mural de exemplo. |
| Horror/Fear Themes | Nenhum | Idem. |
| Alcohol, Tobacco, or Drug Use or References | Nenhum | Idem. |
| Dating and Relationships | Nenhum | Idem. |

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
| Age Suitability URL (opcional) | Vazio | Não há página própria sobre idade; a política de privacidade já diz que o app é 16+ e não é feito para crianças. |

Clicar em **Save**. A tela volta às Informações do App e mostra a classificação geral e as de cada região (a Apple
converte 16+ para a regra de cada país; conferir a do Brasil na tela).

## Dúvida que só quem publica decide

- **Link público do mural** (`SharePopover.swift`: "Qualquer pessoa com o link pode ver"): quem tem o link vê o mural
  de outra pessoa. A recomendação é manter "não" em User-Generated Content, porque o link é enviado pelo dono a quem
  ele escolhe, sem vitrine, busca ou lista pública dentro do app; a definição da Apple fala em "broad distribution".
  Se preferir não correr o risco, responder "sim" também não muda o resultado: a faixa continua 16+ por causa da web
  (a faixa que User-Generated Content dá não foi conferida nesta leitura).
- **Baixar para menos de 16+** exigiria mandar ao navegador os cliques que levam a outro site (R08, opção b). Fica
  para depois, se a classificação incomodar.
