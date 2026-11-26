---
title: Política de privacidade do Buvard
permalink: /privacidade/
---

Vigente desde 26 de novembro de 2026.

Esta política vale para o app Buvard para Mac e para o Editor do Buvard, o editor de texto que vem dentro dele.
Responsável: João Pedro Costa. Contato: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## Em resumo

- **O desenvolvedor não coleta nenhum dado seu.** O Buvard não tem servidor próprio, conta, login, anúncios,
  telemetria nem ferramenta de análise de terceiros. Não há para onde os seus dados irem do lado do desenvolvedor,
  e ele não consegue ver os seus murais.
- Seus murais ficam **no seu Mac** e, se você usa o iCloud, **na sua conta do iCloud**.
- Para algumas funções o app conversa com **serviços da Apple** (Tempo, Mapas, Apple Music, busca de livros,
  iCloud, App Store) e, quando você põe um link no mural, com **o site desse link**. O que vai em cada caso está
  descrito abaixo.

## Onde os seus dados ficam

- **No Mac**: murais, cartões, cópias dos arquivos que você cola ou importa, prévias de links, capas de música e
  preferências ficam na pasta do app, dentro da área protegida (sandbox) que o macOS reserva para ele
  (`~/Library/Containers/com.joaocosta.Mural`). O Editor do Buvard tem a pasta dele
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). Os dois dividem uma pasta só para levar um texto do editor
  ao mural; o que sobra nela é apagado depois de um dia.
- **No seu iCloud**, se você usa: os murais que você põe no iCloud ficam no banco de dados privado da sua conta
  (CloudKit) para aparecer nos seus outros Macs. Os murais que você compartilha ou recebe usam o banco de
  compartilhamento do iCloud.
- **No seu iCloud Drive**, quando o ajuste "Guardar cópias no iCloud Drive" está ligado: uma cópia de cada mural
  seu na pasta Buvard. Murais recebidos de outras pessoas não são copiados.
- Referências a arquivos ou pastas do Mac valem só naquele Mac e não vão para o iCloud.

O iCloud e o iCloud Drive são serviços da Apple na sua conta; o desenvolvedor não tem acesso a eles.

## Serviços da Apple que o app usa

Esses pedidos vão direto do seu Mac para a Apple. O desenvolvedor não os recebe. O tratamento é regido pela
[Política de Privacidade da Apple](https://www.apple.com/br/legal/privacy/).

- **Tempo (WeatherKit)**: para mostrar a previsão de um cartão de Tempo, o app envia as coordenadas (latitude e
  longitude) do lugar que você escolheu no cartão. A posição do seu Mac não é usada: o Buvard não pede acesso à
  localização. A imagem da marca do serviço é baixada de um endereço indicado pela própria Apple.
- **Mapas (MapKit)**: o texto que você digita para procurar um lugar, o pedido da imagem do mapa de um cartão de
  Mapas e, quando você cola um link curto do Mapas, a consulta desse link em `maps.apple.com`.
- **Apple Music (MusicKit)**: pedidos ao catálogo para mostrar álbuns, faixas e playlists, consulta das playlists
  da sua biblioteca para achar as que você pôs no mural, e a reprodução. Isso usa a sua conta do Apple Music, que o
  macOS administra. Tocar exige assinatura do Apple Music. Nenhum áudio é guardado pelo app. A capa do álbum é
  baixada de um endereço que a Apple devolve, guardada só no seu Mac e não vai junto quando um mural é compartilhado
  com outras pessoas. O Editor do Buvard só usa a rede para procurar no catálogo do Apple Music.
- **Busca de livros**: ao procurar um livro, o termo que você digitou (até 120 caracteres) e o país da região do
  seu Mac vão para a busca da Apple (`itunes.apple.com`), sem cookies e sem dados da sua conta.
- **iCloud e compartilhamento (CloudKit)**: sincroniza os murais que você põe no iCloud. Ao compartilhar, quem você
  convidar (ou quem tiver o link, se você escolher o link) pode ver o mural e as mudanças dele. Quem recebe só vê;
  não muda o mural.
- **Verificação da compra (StoreKit)**: ao abrir, o app pergunta à App Store se esta cópia foi comprada; um botão
  nos Ajustes repete a verificação quando há algum problema, e ela pode pedir a sua senha. O resultado só serve
  para mostrar um aviso: o app nunca bloqueia nem esconde os seus murais por causa dele.

Se você ativou nos Ajustes do Sistema o compartilhamento de análises com desenvolvedores, a Apple pode mostrar ao
desenvolvedor relatórios de falha e números de uso agregados, sem identificar você. Isso é decidido por você e
feito pela Apple, não pelo app.

## Sites de terceiros: prévias de links e páginas abertas no app

É o único caso em que o app fala com alguém que não é a Apple.

- **Prévia de link**: quando um cartão de link aparece, o app pede a página ao site do link para pegar o título, o
  resumo, a imagem e o ícone. O site recebe o que qualquer navegador envia ao abrir uma página: o endereço IP da sua
  conexão, o endereço pedido, os idiomas do seu sistema (até cinco) e a identificação padrão do sistema. Esse pedido
  não leva cookies, não guarda cookies e não usa o cache do sistema. Endereços da sua rede local são recusados.
  "Atualizar prévia", no menu do cartão, pede de novo.
- **Página aberta dentro do app**: quando você abre um cartão de link, a página é carregada como num navegador e o
  site vê o mesmo que veria num navegador. Cookies e dados de sites ficam só na memória enquanto a página está
  aberta e não são guardados no Mac.
- O que o site faz com esses dados depende da política de privacidade dele.

**Murais recebidos de fora** (importados de um arquivo ou recebidos por convite) não buscam na internet
prévias, capas, previsão do tempo nem mapas até você permitir naquele mural.

## Permissões que o app pede

O macOS só pergunta quando você usa a função. Você pode mudar cada uma depois em Ajustes do Sistema › Privacidade e
Segurança.

- **Calendários (acesso completo)**: para mostrar no mural os eventos que você escolher e encontrá-los de novo
  quando mudam. Os eventos só são lidos, nunca alterados.
- **Lembretes (acesso completo)**: para mostrar no mural os lembretes que você escolher e marcar ou desmarcar como
  concluído o que você marcar no cartão. Apagar o cartão não apaga o lembrete.
- **Apple Music**: para tocar e mostrar as faixas dos álbuns e das playlists que você põe no mural, e consultar as
  playlists da sua biblioteca para encontrar as que vieram dela.
- **Automação do app Atalhos**: para listar os seus atalhos (nome, subtítulo, cor e pasta) e você escolher qual pôr
  no mural. O app nunca roda, cria nem muda um atalho por esse acesso; o botão Rodar de um cartão pede ao app
  Atalhos que rode o atalho, e só em murais seus.
- **Arquivos e pastas que você escolhe**: o app abre ou grava só o que você escolhe na janela do sistema ou arrasta
  para ele.
- **Fotos**: pelo seletor de fotos do sistema, que entrega ao app só as fotos e os vídeos que você escolher. O app não
  pede acesso à sua fototeca.
- O app **não pede** acesso à localização, aos contatos, à câmera nem ao microfone. Um cartão de contato só nasce de
  um contato que você copia e cola.

## Como apagar os seus dados

- **Um mural**: Arquivo › Excluir Mural… (ou o botão direito no mural). Ele vai para o Lixo do Mac; esvazie o Lixo
  para apagá-lo de vez. Um mural excluído também sai do iCloud e do iCloud Drive.
- **Só do iCloud**: "Tirar do iCloud…" deixa o mural apenas neste Mac. Um mural recebido pode ser deixado com "Sair
  do mural compartilhado".
- **Cópias no iCloud Drive**: desligue "Guardar cópias no iCloud Drive" em Buvard › Ajustes… › Geral e apague a
  pasta Buvard do iCloud Drive pelo Finder (desligar o ajuste não apaga as cópias que já existem).
- **Tudo o que o app guardou no iCloud**: em Ajustes do Sistema, no seu nome (Conta Apple) › iCloud › Gerenciar
  armazenamento, escolha o Buvard e apague os dados. Os nomes podem variar um pouco entre versões do macOS.
- **Tudo do Mac**: apague o app e as pastas `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` e `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`.
  Remover só o app não apaga essas pastas.

Como o desenvolvedor não guarda nenhum dado seu, não há nada a pedir para ser apagado do lado dele.

## Crianças

O Buvard tem classificação 16+ na App Store, porque abre páginas da web dentro do app sem restrição. Ele não é feito
para crianças e não coleta dados de ninguém, inclusive de crianças.

## Mudanças nesta política

Se o app passar a tratar dados de outro jeito, esta página será atualizada antes, com a nova data no alto.

## Contato

Dúvidas sobre privacidade: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Suporte](../suporte/) · [English](../en/privacy/)
