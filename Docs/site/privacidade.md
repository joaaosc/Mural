---
title: Política de privacidade do Buvard
lang: pt-BR
permalink: /privacidade/
---

Esta política vale para o app Buvard para Mac e para o Editor do Buvard, o editor de texto que vem dentro dele.
Responsável: João Pedro Costa. Contato: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## Em resumo

- O Buvard não envia seus murais ao desenvolvedor. Ele funciona sem servidor próprio, conta do Buvard,
  publicidade, telemetria ou análise de terceiros.
- Seus murais ficam **no seu Mac**. Você escolhe onde salvar ou como enviar as cópias que exportar.
- Para algumas funções o app conversa com **serviços da Apple** (Tempo, Mapas, Apple Music, App Store), com a
  **Open Library**, quando você procura um livro, e, quando você põe um link no mural, com **o site do link e os
  destinos que ele indica**. O que vai em cada caso está
  descrito abaixo.

## Onde os seus dados ficam

- **No Mac**: murais, cartões, cópias dos arquivos que você cola ou importa, prévias de links e
  preferências ficam na pasta do app, dentro da área protegida (sandbox) que o macOS reserva para ele
  (`~/Library/Containers/com.joaocosta.Mural`). O Editor do Buvard tem a pasta dele
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). Os apps compartilham preferências de aparência, um sinal temporário de abertura e os rascunhos enviados ao
  mural. Ao iniciar, removem envios pendentes com mais de um dia. O Editor separado guarda o rascunho
  local para a próxima abertura.
- A exportação em Markdown grava o texto no destino escolhido e, se houver imagens, inclui cópias em uma
  subpasta. As imagens podem conter localização e outros metadados. Confira o conteúdo antes de
  compartilhar.
- **Retenção no Mac**. O app guarda os arquivos das prévias de links em disco. Recortes de mapas, previsões do
  tempo e capas de música ficam só em memória, fora do pacote do mural. Capas gravadas por versões de teste
  anteriores podem continuar no Mac até você excluir o mural.
- **Cópias exportadas**. Você pode salvar um arquivo `.buvard` no local de sua escolha ou enviá-lo pelo menu de
  compartilhamento do macOS. Se guardar a cópia no iCloud Drive, a Apple armazena o arquivo na sua conta. O
  Buvard não envia murais ao CloudKit, não sincroniza alterações entre Macs e não salva cópias
  automaticamente no iCloud Drive.
- **Referências a arquivos ou pastas do Mac** só abrem no Mac de origem. A cópia exportada omite o caminho e a
  permissão de acesso ao arquivo original.
- **Spotlight**. O Buvard disponibiliza o nome dos seus murais para a busca do Spotlight neste Mac. O índice
  não inclui o conteúdo dos cartões nem murais que você recebeu de outras pessoas.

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
  macOS administra. Tocar exige assinatura do Apple Music. Nenhum áudio é guardado pelo app. As capas e os nomes de
  artistas ficam só na memória enquanto o app está aberto: não são gravados no Mac nem vão junto quando um mural é
  compartilhado. O Editor do Buvard não usa o Apple Music.
- **Compra e apoio opcional (StoreKit)**: ao abrir, o app pergunta à App Store se esta cópia foi comprada; um botão
  nos Ajustes repete a verificação quando há algum problema, e ela pode pedir a sua senha. O resultado só serve
  para mostrar um aviso: o app nunca bloqueia nem esconde os seus murais por causa dele. Se você optar pela
  contribuição voluntária ao desenvolvedor (em Ajustes › Geral), a transação é
  processada integralmente pela App Store via StoreKit, sem envio de dados pessoais nem histórico de compras ao
  desenvolvedor.

Se você ativou nos Ajustes do Sistema o compartilhamento de análises com desenvolvedores, a Apple pode mostrar ao
desenvolvedor relatórios de falha e números de uso agregados, sem identificar você. Isso é decidido por você e
feito pela Apple, não pelo app.

## Busca de livros (Open Library)

Ao procurar um livro, o termo que você digitou (até 120 caracteres) e o código do seu idioma vão direto do seu Mac
para a Open Library (`openlibrary.org`), um serviço do Internet Archive, sem cookies e sem dados de conta. Como em
qualquer acesso à web, o serviço recebe também o endereço IP da sua conexão e o nome do app. O desenvolvedor não
recebe esse pedido. O tratamento segue os [termos e a política de privacidade do Internet Archive](https://archive.org/about/terms).

## Cópias exportadas e enviadas

O arquivo `.buvard` pode conter texto dos cartões, notas, informações de contatos e lembretes, anexos e, nos
cartões de link, o endereço, o título da página e o nome do site. As imagens e os resumos das prévias não vão na cópia. Ao salvar uma cópia, você pode escolher incluir a localização das fotos e dos vídeos. O
Buvard prepara as cópias enviadas pelo menu do macOS sem esses metadados de localização e conserva o original no
Mac.

## Sites de terceiros: prévias de links e páginas abertas no app

- **Prévia de link**. Quando um cartão aparece, o Buvard pode pedir a página, a imagem e os ícones aos sites
  indicados pelo link ou pela página. Os servidores recebem o endereço IP da conexão, o endereço solicitado, até
  cinco idiomas preferidos do Mac e a identificação de rede padrão do sistema. A busca do Buvard não usa cookies,
  credenciais armazenadas nem o cache do sistema. Ela recusa endereços da rede local, inclusive em redirecionamentos.
  A opção "Atualizar prévia" no menu do cartão refaz a busca.
- **Página aberta dentro do app**: quando você abre um cartão de link, a página é carregada como num navegador e o
  site vê o mesmo que veria num navegador. Cookies e dados de sites ficam só na memória enquanto a página está
  aberta e não são guardados no Mac.
- O que o site faz com esses dados depende da política de privacidade dele.

**Murais importados de um arquivo** não buscam na internet prévias, capas, previsão do tempo nem mapas
até você permitir naquele mural. Para retirar a permissão depois, abra o mural e escolha Arquivo › Informações do
Mural… › Bloquear conteúdo da web. Se o app avisar que o bloqueio só vale até fechar, repita o bloqueio para salvá-lo.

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
  Atalhos que rode o atalho, e só em murais próprios que não foram importados.
- **Arquivos e pastas que você escolhe**: o app abre ou grava só o que você escolhe na janela do sistema ou arrasta
  para ele.
- **Fotos**: pelo seletor de fotos do sistema, que entrega ao app só as fotos e os vídeos que você escolher. O app não
  pede acesso à sua fototeca.
- O app **não pede** acesso à localização, aos contatos, à câmera nem ao microfone. Para criar um cartão de
  contato, cole um contato ou escolha um arquivo vCard.

## Como apagar os seus dados

- **Um mural**. Use Arquivo › Apagar Mural… ou clique com o botão direito no mural. Ele vai para o Lixo do Mac. Esvazie o Lixo
  para apagá-lo de vez.
- **Cópias exportadas**. Apague as cópias salvas no Mac ou no iCloud Drive pelo Finder. Excluir um mural do
  Buvard não apaga arquivos exportados, cópias enviadas, nem cópias no iCloud Drive ou dados no CloudKit de
  versões de teste. Cópias antigas podem conter metadados de localização dos arquivos originais.
- **Tudo do Mac**: apague o app e as pastas `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` e `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`.
  Remover só o app não apaga essas pastas.

Se enviar um e-mail ao suporte, o desenvolvedor recebe seu endereço e o conteúdo que você decidir
compartilhar para atender ao pedido. Evite enviar dados pessoais desnecessários. Para solicitar acesso,
correção ou exclusão dessas mensagens, use o contato abaixo. Apague separadamente as cópias que exportou e
confira seus backups.

## Crianças

A classificação etária proposta para o Buvard é 16+, pelo acesso à web aberta dentro do app. O Buvard não é
destinado a crianças. O desenvolvedor não coleta dados pessoais pelo app, inclusive de crianças.

## Mudanças nesta política

Se o app passar a tratar dados de outro jeito, esta página será atualizada antes, com a nova data no alto.

## Contato

Dúvidas sobre privacidade: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Início](../) · [Suporte](../suporte/) · [English](../en/privacy/) · [Español](../es/privacidad/) · [Deutsch](../de/datenschutz/) · [Français](../fr/confidentialite/)
