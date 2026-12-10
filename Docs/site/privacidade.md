---
title: Política de privacidade do Buvard
lang: pt-BR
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
  iCloud, App Store) e, quando você põe um link no mural, com **o site do link e os destinos que ele indica**. O que vai em cada caso está
  descrito abaixo.

## Onde os seus dados ficam

- **No Mac**: murais, cartões, cópias dos arquivos que você cola ou importa, prévias de links, capas de música e
  preferências ficam na pasta do app, dentro da área protegida (sandbox) que o macOS reserva para ele
  (`~/Library/Containers/com.joaocosta.Mural`). O Editor do Buvard tem a pasta dele
  (`~/Library/Containers/com.joaocosta.Mural.Editor`). Os dois dividem uma pasta só para levar um texto do editor
  ao mural; o app limpa pendências de mais de um dia ao abrir.
- **Retenção no Mac**. O app guarda os arquivos das prévias de links e das capas de música em disco. Recortes de
  mapas e previsões do tempo ficam em memória, fora do pacote do mural.
- **No seu iCloud (CloudKit)**. Quando você começa a compartilhar um mural, ele é enviado ao banco privado da
  sua conta para aparecer nos seus outros Macs. Quem aceita o convite acessa o mural pelo banco compartilhado.
- **No seu iCloud Drive**. Com o ajuste "Guardar cópias no iCloud Drive" ligado em Buvard › Ajustes… › Geral,
  a pasta Buvard guarda uma cópia `.mural` de cada mural seu, inclusive dos que você não compartilhou. O ajuste
  vem ligado e pode ser desligado. Murais recebidos de outras pessoas ficam fora dessas cópias.
- **Referências a arquivos ou pastas do Mac** só abrem no Mac de origem. O compartilhamento pelo CloudKit pode
  levar o cartão, mas omite o caminho e a permissão de acesso ao arquivo original.
- **Spotlight**. O Buvard disponibiliza o nome dos seus murais para a busca do Spotlight neste Mac. O índice
  não inclui o conteúdo dos cartões nem murais que você recebeu de outras pessoas.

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
- **iCloud e compartilhamento (CloudKit)**. As pessoas que você convida, ou que têm o link quando ele está
  habilitado, podem ver o conteúdo do mural e acompanhar as mudanças. Isso inclui notas, dados de contatos e
  lembretes adicionados ao mural, além de endereços de imagens remotas. Os arquivos de prévia de links e das
  capas de álbuns ficam no Mac. Novos convites dão acesso de leitura. Convites antigos ainda podem constar no
  iCloud com permissão de edição, embora esta versão do Buvard abra os murais recebidos apenas para leitura.
- **Localização em fotos e vídeos**. No envio pelo CloudKit, o Buvard retira a localização que identifica nos
  metadados das fotos e dos vídeos, conservando o original no Mac. Quando a remoção falha, o app avisa e deixa
  o arquivo fora da sincronização. A cópia completa no iCloud Drive pode conservar a localização do original.
- **Verificação da compra (StoreKit)**: ao abrir, o app pergunta à App Store se esta cópia foi comprada; um botão
  nos Ajustes repete a verificação quando há algum problema, e ela pode pedir a sua senha. O resultado só serve
  para mostrar um aviso: o app nunca bloqueia nem esconde os seus murais por causa dele.

Se você ativou nos Ajustes do Sistema o compartilhamento de análises com desenvolvedores, a Apple pode mostrar ao
desenvolvedor relatórios de falha e números de uso agregados, sem identificar você. Isso é decidido por você e
feito pela Apple, não pelo app.

## Sites de terceiros: prévias de links e páginas abertas no app

- **Prévia de link**. Quando um cartão aparece, o Buvard pode pedir a página, a imagem e os ícones aos sites
  indicados pelo link ou pela página. Os servidores recebem o endereço IP da conexão, o endereço solicitado, até
  cinco idiomas preferidos do Mac e a identificação de rede padrão do sistema. A busca do Buvard não usa cookies,
  credenciais armazenadas nem o cache do sistema. Ela recusa endereços da rede local, inclusive em redirecionamentos.
  Se faltar o título, o macOS pode fazer uma busca de reserva sem carregar imagens e ícones. Essa busca pode seguir
  um redirecionamento para a rede local antes da verificação. Se o destino final não for público, o Buvard descarta
  o resultado. A opção "Atualizar prévia" no menu do cartão refaz a busca.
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
  Atalhos que rode o atalho, e só em murais próprios que não foram importados.
- **Arquivos e pastas que você escolhe**: o app abre ou grava só o que você escolhe na janela do sistema ou arrasta
  para ele.
- **Fotos**: pelo seletor de fotos do sistema, que entrega ao app só as fotos e os vídeos que você escolher. O app não
  pede acesso à sua fototeca.
- O app **não pede** acesso à localização, aos contatos, à câmera nem ao microfone. Para criar um cartão de
  contato, cole um contato ou escolha um arquivo vCard.

## Como apagar os seus dados

- **Um mural**: Arquivo › Apagar Mural… (ou o botão direito no mural). Ele vai para o Lixo do Mac; esvazie o Lixo
  para apagá-lo de vez. Um mural excluído também sai do iCloud (CloudKit). Se o ajuste "Guardar cópias no iCloud Drive"
  estiver ligado e o iCloud Drive disponível, a cópia na pasta Buvard do iCloud Drive também é enviada ao Lixo; se o
  ajuste estiver desligado (ou sem acesso ao iCloud Drive), a cópia antiga continua lá — inclusive com eventuais
  metadados originais de localização — e precisa ser apagada pelo Finder.
- **Parar de compartilhar**. Em Compartilhar, use "Gerenciar pessoas…" para remover convidados ou desligar
  o link público. "Tirar do iCloud…" encerra a sincronização e remove o acesso ao mural pelo CloudKit para
  todos, mantendo o original neste Mac e eventuais cópias no iCloud Drive. Quem recebeu um mural pode usar
  "Sair do mural compartilhado…".
- **Cópias no iCloud Drive**: desligue "Guardar cópias no iCloud Drive" em Buvard › Ajustes… › Geral e apague a
  pasta Buvard do iCloud Drive pelo Finder (desligar o ajuste não apaga as cópias que já existem).
- **Tudo o que o app guardou no iCloud**: em Ajustes do Sistema, no seu nome (Conta Apple) › iCloud › Gerenciar
  armazenamento, escolha o Buvard e apague os dados. Os nomes podem variar um pouco entre versões do macOS.
- **Tudo do Mac**: apague o app e as pastas `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` e `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`.
  Remover só o app não apaga essas pastas.

Como o desenvolvedor não guarda nenhum dado seu, não há nada a pedir para ser apagado do lado dele.

## Crianças

A classificação etária proposta para o Buvard é 16+, pelo acesso à web aberta dentro do app. O Buvard não é
destinado a crianças. O desenvolvedor não coleta dados pessoais pelo app, inclusive de crianças.

## Mudanças nesta política

Se o app passar a tratar dados de outro jeito, esta página será atualizada antes, com a nova data no alto.

## Contato

Dúvidas sobre privacidade: [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Início](../) · [Suporte](../suporte/) · [English](../en/privacy/) · [Español](../es/privacidad/) · [Deutsch](../de/datenschutz/) · [Français](../fr/confidentialite/)
