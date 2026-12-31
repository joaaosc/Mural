# Buvard

App de macOS 27 em SwiftUI para reunir referências visuais num mural: imagens, vídeos,
PDFs, notas, post-its, listas e links. O conteúdo entra colando (⌘V), arrastando para a janela,
pela barra de criação no centro inferior ou por Arquivo › Importar…, e fica salvo entre aberturas.

A interface tem três níveis, cada um crescendo a partir do cartão clicado:

1. **Mural**: cartões livres, com zoom, filtros e prévia de pastas ao passar o ponteiro.
2. **Pasta**: o conteúdo em colunas de alturas livres, com etiquetas nos cantos; os post-its podem ser
   arrastados para qualquer lugar dela, por cima das colunas.
3. **Item**: detalhe por tipo (imagem com paleta e metadados, vídeo, PDF, texto, lista, página do link).

Controles flutuantes usam o material Liquid Glass padrão do sistema.

## Abas e murais

- **Uma janela, com abas como as do Safari** (layout compacto): cada mural aberto é uma aba na
  mesma linha dos botões da janela. Um mural fica em uma aba só; abri-lo de novo leva à aba dele.
  Trocar de aba não relê o disco, e o mural volta ao mesmo ponto.
- **Barra lateral** (botão ao lado dos botões da janela, ⌃⌘S): todos os murais, cada um com a capa em
  miniatura e a data da última mudança. Clique para abrir a aba.
  Os murais abertos nesta janela vêm primeiro; com mais de cinco, os cinco mais recentes ganham a seção
  "Recentes" e o resto fica em ordem alfabética. O campo de busca no alto filtra pelo nome. **+** (no alto e
  no rodapé) e ⌘N criam um mural novo numa aba; o rodapé mostra a contagem de murais.
  Com ela aberta, as abas começam depois dela, num vidro só em volta delas; a barra lateral é mais
  encorpada que o mural, que deixa ver o fundo como vidro.
- ⌘W fecha a aba; fechar a última fecha a janela, e o app continua aberto. Visualizar › Mostrar
  Todos os Murais (⇧⌘\) ou o Dock reabrem a janela. ⌃⇥ e ⌃⇧⇥ passam de uma aba para outra.
- As abas abertas voltam junto com a janela quando o macOS reabre as janelas do app.
- **Apagar mural**: botão direito no mural da barra lateral ou na aba, ou Arquivo › Apagar Mural….
  Depois da confirmação, a aba fecha e o mural vai para o Lixo do Mac; o rascunho de exemplo é
  descartado.

## Cores

- **Tema em Ajustes › Geral › Aparência**: Neutro (os cinzas de sempre), Quente (areia e linho), Frio
  (azul-gelo) ou Verde (sálvia). O tema muda o fundo do mural (com um gradiente leve), das páginas e o papel
  dos cartões, com variante clara, escura e de alto contraste; claro e escuro continuam seguindo o sistema.
  Post-its e as cores das tags não mudam. As capas já desenhadas só acompanham o tema quando o mural muda.
- **Cor no menu do botão direito**, como as tags do Finder: vermelho, laranja, amarelo, verde, azul,
  roxo e cinza, uma por cartão. Tocar de novo na cor (ou em "Remover cor") tira a cor.
- **Vários de uma vez**: com cartões marcados (⌘-clique ou Shift + arrastar), as bolinhas da barra do
  seletor pintam todos (ou tiram a cor).
- **Filtro por cor**: o botão de cor na barra de filtros destaca uma cor e esmaece o resto, junto
  com o filtro de tipo; cada nível começa sem filtro.
- Pasta, nota e lista ficam tingidas de leve (a pasta também ganha a aba na cor cheia, e a página
  dela, um tom mais leve); post-it, foto, vídeo, PDF e link ganham uma bolinha no canto.
- Um mural com alguma cor usa a versão 4 do formato: builds anteriores se recusam a abri-lo em vez
  de perder as cores ao gravar.
- **Vídeo ao passar o ponteiro**: com o ponteiro parado meio segundo sobre um cartão de vídeo, ele toca
  mudo e em laço dentro do cartão; ao sair, volta à miniatura. Vale no mural e dentro da pasta; não vale com
  o seletor de ⌘ aberto, na prévia de pasta nem com Reduzir Movimento. Live Photo ainda não: o Fotos entrega
  só a imagem, sem o vídeo que a acompanha.

## Texto

- **Nota**: título num campo próprio e corpo em Markdown (títulos, listas, tarefas,
  citações, código, **negrito** e fórmulas LaTeX `$…$` / `$$…$$` renderizadas offline via SwiftMath, licença MIT). Editar e Concluir ficam na pílula da página (⌘E, ⌘↩);
  ⌘B e ⌘I, no menu Formatar. As tarefas (`- [ ]`) marcam e desmarcam com um clique na página
  da nota, sem mudar as frases curtas nem fechar os parágrafos abertos.
- **Post-it**: texto curto sobre papel colorido, com as cinco cores na edição.
- **Mudar o tamanho** de um post-it ou de um texto livre solto no mural: arrastar o canto inferior
  direito (a alça aparece com o ponteiro em cima; Shift mantém a proporção) ou o menu do botão
  direito › Tamanho (Pequeno, Médio, Grande, Muito grande ou o padrão). A letra cresce junto. Dentro
  de uma pasta o post-it volta ao tamanho das colunas e guarda o dele para quando sair. Murais com
  algum tamanho escolhido usam a versão 11 do formato.
- **StretchText**: no corpo das notas e no texto de abertura das listas, cada parágrafo de duas frases
  ou mais ganha uma seta que o recolhe até a frase principal e o reabre no lugar
  ([StretchText](../Workbench/StretchText)). A nota começa com o texto inteiro, e o card mostra
  sempre o texto inteiro. Post-its não têm a seta.
- **Ligar e desligar o StretchText**: para todas as notas em Ajustes › Geral, ou só numa nota pelo
  botão no canto do cartão, pelo menu do cartão › StretchText ou pelo botão ao lado do título da
  página. Desligar esconde as setas e mostra tudo, sem esquecer os parágrafos recolhidos. A escolha de
  cada nota vale só neste Mac, como o tema do mural, e vence o ajuste geral.
- **Frase principal**: a primeira frase do parágrafo, ou a que já estava guardada na nota (versões
  anteriores a escolhiam com o modelo do aparelho) até o texto mudar. Os parágrafos recolhidos
  voltam recolhidos ao reabrir a nota.
- **⌘V com texto solto** abre um popup que pergunta se ele vira post-it, nota
  ou, quando parece lista, lista; a sugestão fica no Return.
- **Imagem na nota**: editando o corpo, ⌘V, Editar › Colar ou soltar uma imagem a põem
  numa linha própria do Markdown, `![Imagem colada](arquivo)`, onde está o cursor (com ⌘V no título
  ou fora do texto, ela vai para o fim do corpo; com a página aberta sem editar, ⌘V acrescenta no
  fim). Vale arquivo de imagem, captura de tela, "Copiar Imagem" e texto formatado com imagens
  (Notas, TextEdit, Pages, Safari); imagem que só existe na internet não é baixada. A leitura e a
  miniatura mostram a imagem; o arquivo fica em `Items/` e sai do disco quando nenhuma nota o cita
  mais. Murais com imagem em nota usam a versão 5 do formato.
- **Salvar no Notas**, na pílula da página e no menu do cartão (nota, post-it e lista): abre o
  painel do próprio Notas já preenchido, com títulos, listas, tarefas e imagens. Cada vez cria uma
  nota nova; o Buvard não lê nem atualiza notas do Notas.

## Marcar vários cartões

- **⌘-clique** marca ou desmarca um cartão; segurar ⌘ mostra o círculo de marcar em todos.
- **Shift + arrastar** numa área vazia, no mural ou dentro de uma pasta, desenha um retângulo: os
  cartões que ele cruza somam-se aos já marcados. Começado em cima de um cartão, o arrasto move o cartão.
- A barra do seletor mostra quantos estão marcados, as cores, Apagar (⌫, com confirmação) e Cancelar
  (Esc).

## Pastas

- **Pasta dentro de pasta**, até 8 níveis: "Pasta" na barra de criação e Arquivo › Nova Pasta de Cartões…
  (⌃⌘N) criam a subpasta na pasta aberta. No mural, soltar uma pasta sobre outra a guarda dentro
  (só destacam as pastas que podem recebê-la).
- **Renomear…** no menu do botão direito da pasta (no mural ou dentro de outra pasta) abre uma folha
  com o nome atual.
- O menu do botão direito tem "Mover para a pasta ▸" com o caminho ("Viagem › Hotel"), "Mover para
  a pasta de cima" e "Mover para o mural". Apagar uma pasta apaga tudo que há dentro, em todos os
  níveis, com o total no aviso.
- A pasta mostra em leque, pela borda direita, os três cartões mais recentes de dentro.
- Murais com pasta dentro de pasta usam a versão 2 do formato.
- **Post-it solto na pasta**: arrastar um post-it dentro da pasta o deixa solto onde foi largado, por cima
  das colunas, e o lugar fica guardado. Solto sobre uma subpasta (que fica destacada antes de soltar), ele
  entra nela. Levado para outra pasta ou para o mural, ele volta às colunas. Só post-its se movem assim.
  O post-it novo criado na pasta já nasce solto, no meio do que está à vista. Murais com post-it solto
  numa pasta usam a versão 9 do formato.

## Lembretes

- **Lembretes…**, na barra de criação e no menu Arquivo, abre uma folha com as listas e os lembretes
  do app Lembretes; cada lembrete escolhido vira um cartão com a bolinha na cor da lista, a data
  (em vermelho se atrasado), a prioridade e a lista. Na primeira vez o macOS pede acesso.
- Clicar na bolinha marca ou desmarca o lembrete no próprio app Lembretes; a página tem Marcar como
  concluído e Abrir no Lembretes. Os cartões se atualizam ao abrir o mural, ao voltar ao app e quando
  o Lembretes muda; um lembrete apagado lá fica acinzentado, e sem acesso o cartão mostra o último
  estado guardado. Apagar o cartão não apaga o lembrete.
- Murais com lembretes usam a versão 6 do formato.

## Links

- **⌘V com um endereço** cria um cartão de link com imagem, ícone, site, título e resumo da
  página. Vale para Copiar Link, o endereço da barra e favoritos ou itens da Lista de Leitura
  copiados no Safari, que já trazem título, resumo e imagem; vários endereços, um por linha,
  viram um cartão cada.
- **Página no detalhe**: abrir o cartão mostra a página dentro do Buvard, com página anterior e
  próxima, Abrir no navegador, Copiar link e Usar como prévia (o trecho visível vira a imagem
  do cartão). Só `http` e `https` abrem dentro; e-mail, telefone, mensagem e FaceTime vão para
  o app do sistema.
- **Prévias**: buscadas pela rede quando o cartão aparece, com limite por site; ficam em
  `LinkPreviews/`, ao lado dos murais, e se refazem sozinhas se o arquivo sumir. "Atualizar
  prévia", no menu do cartão, busca de novo.

## Apple Music

- **Arrastar do app Música** um álbum, uma faixa, uma playlist (do catálogo ou sua) ou uma estação
  cria um cartão com capa, tipo, título e artista, no ponto onde foi solto. ⌘C de faixas no Música
  e ⌘V no mural, ou um link `music.apple.com` copiado (Compartilhar › Copiar Link), fazem o mesmo.
  As capas e os nomes de artistas ficam só em memória enquanto o app está aberto (não são gravados em
  disco nem vão nas cópias exportadas); offline ou em exportação estática, o cartão usa uma capa editorial.
- **Tocar**: o botão sobre a capa (aparece com o ponteiro em cima), o menu do cartão ou a página
  tocam pelo Apple Music dentro do Buvard, um cartão por vez; o Tocando Agora do macOS mostra a faixa.
  Na primeira vez o macOS pede acesso ao Apple Music. Sem assinatura, aparece a oferta da Apple;
  "Abrir no Música" leva ao app. Apagar o cartão ou fechar o mural para a música.
- **Página**: capa grande, Tocar e Abrir no Música e, em álbuns e playlists, as faixas; clicar numa
  faixa toca a partir dela. Faixa copiada ou link colado sem capa ganham a capa do catálogo depois
  que o acesso é dado.
- Uma playlist sua chega só com o nome: o Buvard a procura na biblioteca ao tocar e avisa se houver
  duas com o mesmo nome.
- Murais com música usam a versão 8 do formato.

## Fotos e integrações nativas

- **Fotos…**, na barra de criação, abre o seletor do sistema para imagens e vídeos. A seleção é múltipla, preserva a âncora e a pasta capturadas antes do seletor e não pede acesso global à biblioteca. O Buvard recebe arquivos por staging cancelável dentro do sandbox, preserva HEIC/HEIF quando a representação fornece esse tipo e mostra falhas parciais sem desfazer os itens concluídos.
- Arquivos, Lembretes e Apple Music seguem os caminhos públicos já implementados. Contatos continua como snapshot planejado. Mail, Mensagens e outros apps sem API pública de leitura geral só entram por copiar/colar, compartilhar, arrastar ou arquivos fornecidos pelo usuário.
- **Cartões de apps da Apple**: a barra de criação tem Notas (título e link), Atalhos (abrir; "Rodar" só em mural próprio), Mapas (mapa e endereço), Calendário (evento escolhido, com permissão pedida só ao usar) e Tempo (previsão do WeatherKit, com a marca e as fontes de dados da Apple). Colar ou soltar o link do app também cria o cartão. Murais com esses cartões usam a versão 18 do formato.
- **Referência a arquivo**: qualquer arquivo ou pasta de tipo não suportado vira um cartão que aponta para o original, sem copiá-lo; vale só neste Mac e mostra "não encontrado" (com botão para apagar) quando o arquivo some.
- **Áudio**: arquivos de som (por exemplo, `.m4a` do Gravador) viram um cartão que toca no próprio mural.
- O inventário completo de permissões, limites do sandbox e alternativas está em [`Docs/NativeIntegrations.md`](Docs/NativeIntegrations.md). O protocolo de baseline e os signposts de performance estão em [`Docs/PerformanceBaseline.md`](Docs/PerformanceBaseline.md).

## Busca por texto em imagens (OCR) e Texto ao Vivo

O OCR e o Texto ao Vivo fazem parte gratuita do app principal e rodam **100% no dispositivo, sem conexão de rede**.

- **Para que existe:** permitir encontrar um cartão de imagem na busca global (`⌘K` / busca na barra lateral) por palavras que aparecem dentro da foto, captura de tela ou documento fotografado — além de copiar texto e recortar o assunto diretamente do cartão de imagem aberto.
- **Onde fica no código:** a extração e a indexação em segundo plano ficam em `Packages/MuralKit/Sources/MuralSearch/` (`ImageTextExtractor.swift`, `DocumentTextIndexer.swift`, `ImageTextCache.swift` e `SearchIndex.swift`), acionadas pelo modelo de busca (`Mural/Navigation/LibrarySearchModel.swift`); a interação no cartão aberto usa `VisionKit` (`ImageAnalysisInteraction`) na visualização de detalhe da imagem (`Mural/Detail/ImageDetailAnalysis.swift`).
- **Como funciona na busca global (`Vision` / `VNRecognizeTextRequest`):**
  - Roda **uma imagem por vez** em segundo plano (sempre dando prioridade a PDFs e EPUBs antes), usando os 5 idiomas do app (`pt-BR`, `en-US`, `es-ES`, `de-DE`, `fr-FR`) em precisão `accurate`.
  - **Por que existem pausas e limites:** para não travar o Mac nem estourar memória em bibliotecas grandes (especialmente Macs de 8 GB), o indexador aplica pausas intencionais (`300 ms` entre imagens e `2,3 s` a cada 10 imagens), ignora arquivos `> 50 MB`, `> 100 MP` ou apenas no iCloud, redimensiona a imagem até `1.600 px` antes do Vision, limita o texto guardado a `16 KB` por imagem e interrompe antes de chamar o Vision se o teto de memória do índice estiver cheio.
  - **Cache local e privacidade:** o texto extraído fica num cache em disco dentro do contêiner do app (`ImageTextCache`, validado por tamanho, `inode` e data de modificação), fora do Spotlight e fora das cópias `.buvard` exportadas. Imagens que não mudaram não passam pelo OCR de novo.
- **Como funciona no cartão de imagem (`VisionKit` / Texto ao Vivo):** só é ativado sob demanda quando você clica em **"Selecionar texto e recortes"** no detalhe da imagem — nunca dispara ao percorrer o mural. Permite copiar o texto reconhecido ou transformar o assunto recortado em um novo cartão PNG no mural (com desfazer/refazer).

## Barra de menus

- **Ícone do Buvard na barra de menus**, abre o Editor por padrão, mesmo sem a janela principal.
  Em Ajustes › Painel, escolha abrir a vitrine com um clique. A preferência já salva continua valendo.
- **Painel de murais** com a **vitrine dos murais**, em 3D como o Cover Flow, com reflexo. Cada capa mostra o mural
  inteiro, desenhada com os próprios cartões; as laterais ficam escurecidas, mais a cada passo para longe
  do centro, e a do centro, sem véu, é a escolhida. O centro começa no último mural usado pelo painel;
  senão, no da aba ativa; senão, no editado por último. ← → ou dois dedos trocam de mural, digitar
  letras procura pelo nome e Return abre o mural do centro. Janela › Abrir Painel de Murais abre o mesmo painel no meio da tela.
- **⌃⌥⌘M de qualquer app** abre e fecha o painel (outra combinação, ou nenhuma, em Ajustes ▸ Painel). Com dois
  Buvard abertos, só o que mostra o ícone responde ao atalho.
- **Arrastar o painel** pelo fundo o muda de lugar, e ele reabre ali; nos Ajustes dá para desligar
  isso ou voltar o painel para junto do ícone.
- **Editor de texto a um Tab**: sob a vitrine fica sempre a linha "Abrir editor de texto…". **Tab** a realça
  e Return (ou um clique nela) abre o editor (o Editor do Buvard, ver "Editor de texto" abaixo); Tab de novo, ⇧Tab ou Esc
  voltam à vitrine (nela, Esc fecha o painel).
  Return na vitrine, um clique na capa do centro ou ⌘↩ abrem o mural no app. Quando há música tocando,
  a capa do mural de onde ela vem ganha um selo animado (parado se estiver pausada). As capas ficam em
  `BoardCovers/`, ao lado dos murais, e são refeitas quando o mural muda.
- **Sem janela, fora do Dock**: com a janela fechada, o Buvard sai do Dock e fica só o ícone na barra de
  menus; abrir um mural pelo painel (ou o app pelo Finder) traz a janela, o Dock e os menus de volta.
  Com mais de um Buvard aberto (o instalado e uma cópia de desenvolvimento), só um mostra o ícone: o de
  Aplicativos e, entre cópias, o aberto há mais tempo.
- **Ajustes** (a engrenagem do painel, ⌘, ou Buvard › Ajustes…): na aba Geral, **Abrir ao Iniciar
  Sessão** (começa desligado; também no menu Buvard), com o qual o Buvard fica só na barra de menus, sem
  janela, e **Sair do Buvard**; na aba Painel, o atalho e o lugar do painel. Se o macOS pedir,
  "Permitir nos Ajustes do Sistema…" leva aos Itens de Início de Sessão.

## Tabelas e gráficos

- **Colar do Excel ou do Numbers**, arrastar ou importar `.csv` e `.xlsx`, ou criar uma **tabela nativa**
  pequena editável no mural (`Nova Tabela`, até 50 × 10 células). Arquivos `.xlsx` com várias planilhas
  abrem uma folha para escolher qual importar (folhas de resumo do Numbers são ignoradas automaticamente).
- **Gráfico no cartão**: alterne entre tabela e gráfico de barras, linha ou pizza, com título, unidade,
  prévia ao vivo e exportação em CSV ou PNG. Planilhas importadas ficam somente leitura; os dados originais
  continuam copiáveis e exportáveis (incluindo Markdown).

## Editor de texto

- **Prévia ao lado** mostra o Markdown formatado durante a escrita. Ajustar a página muda a posição e a largura
  da coluna só na tela. A largura de imagem limita a cópia estática exportada, sem ampliar o original.
- **Exportar como Markdown…** salva um arquivo de texto ou, com imagens, uma pasta com o arquivo e a subpasta
  `images/`. Imagens originais podem conservar metadados. Depois do sucesso é possível escolher um mural.
  O Editor envia um único cartão de texto. Post-its e listas continuam na criação do mural.
- Para manter o auxiliar no Dock, abra o Editor separado e escolha Opções › Manter no Dock no menu do ícone.

- **Editor do Buvard**: o editor de texto abre como um app próprio, com ícone no Dock, ⌘-Tab e menus (Arquivo › Novo e
  Colar no Mural… ⌘↩, Editar com as formatações e Inserir, Formatar com negrito e itálico). Vai dentro do pacote do Buvard
  (`Buvard.app/Contents/Helpers/Editor do Buvard.app`), com sandbox e contêiner próprios, e só abre quando a pessoa pede: a
  linha "Abrir editor de texto…" do painel ou Janela › Abrir Editor de Texto (com ele aberto, só volta para a frente com o
  texto que tinha). Fechar a janela fecha o editor; sair do Buvard também (o editor guarda o texto sozinho, ver abaixo).
- **Colar no Mural…** (⌘↩ ou o botão da barra): o texto (com as imagens coladas e os cartões embutidos) vai para a pasta do
  grupo de apps (`Outbox/<id>/`), o editor abre `mural://paste?draft=<id>` no Buvard que o contém e a galeria "Colar no
  Mural" aparece no Buvard. Com o Buvard fechado, ele abre só com a galeria, sem a janela dos murais atrás (depois do colar
  fica sem janela, com o Dock e o ícone da barra de menus para abrir os murais). Ao colar, o editor mostra "Colado em
  <mural>" e apaga a pasta; o texto continua no editor. Fechar a galeria sem colar mostra "Cancelado no Buvard" no editor por
  alguns segundos (o Buvard grava `cancelled.json` ao lado do rascunho); voltar a escrever no editor também encerra a espera.
  O Buvard lê o rascunho fora da thread principal e copia as imagens para a pasta temporária dele (`MuralEditorDraft-<id>`,
  apagada quando a galeria fecha); vão até 50 imagens, 64 MB cada e 128 MB somadas. Um endereço de rascunho que não existe
  mais não mostra nada. Rascunhos esquecidos saem depois de um dia.
- No editor separado não há "Lembrete…" nem "Música…" (o Editor do Buvard não usa EventKit nem MusicKit;
  essas integrações ficam apenas no app principal). Os cartões embutidos aparecem numa tira simples; no mural
  ficam como sempre.
- **Ajustes › Geral › Abrir o editor de texto como app separado** (ligado): desligado, o editor abre numa janela do próprio
  Buvard, como antes, com a tira dos cartões e os lembretes do Buvard, e o Dock mostra um ícone só.
- **Texto guardado e encerramento**: o editor separado guarda o texto sozinho, com os cartões embutidos e as imagens, na pasta
  `Application Support/EditorAutosave` do contêiner dele (um segundo depois da última mudança, ao fechar a janela e ao sair) e o
  restaura ao abrir. Fechar a janela e sair (⌘Q) não perguntam nada: gravam e saem. Quando o Buvard sai (⌘Q ou Sair do Buvard na
  barra de menus), o editor grava o texto e sai junto (regra 2.4.5(iii) da revisão da App Store), se o disco permitir a gravação. Há dois
  ícones no Dock só enquanto a pessoa escreve (sem janela, o Buvard já sai do Dock). Arquivo › Novo continua perguntando, porque
  apaga o texto guardado; texto vazio não deixa rascunho. Uma gravação que falha (imagens além dos tetos do rascunho, por
  exemplo) mantém o rascunho anterior. O editor do próprio Buvard (Ajustes desligados) não guarda o texto e continua perguntando
  antes de descartar.

## Murais locais e cópias

- O Buvard salva os murais neste Mac. Para transferir um mural, use **Arquivo › Salvar uma Cópia…**
  (formato `.buvard`) e **Arquivo › Abrir Mural…** no outro Mac (também abre pacotes `.mural` de versões
  anteriores). As alterações nas duas cópias são independentes.
- **Enviar Cópia…** abre o compartilhamento do macOS. Revise o conteúdo antes de enviar.
  O arquivo pode incluir notas, anexos e endereços de sites.
- Quem usou o TestFlight com sincronização deve conferir os murais e guardar cópias antes de atualizar.
  Esta versão não busca alterações remotas, não revoga convites antigos e não remove cópias do iCloud Drive.

## Requisitos

- macOS 27 e Xcode 27.2 ou mais novo (o projeto usa o formato JSON `project.xcproj`).
- O pacote [StretchText](https://github.com/joaaosc/StretchText), baixado do GitHub pelo Swift
  Package Manager (a partir da 1.1.0 no `MuralKit` e no projeto do app).
- Para tocar e listar faixas do Apple Music: o serviço MusicKit ligado no App ID do app
  (developer.apple.com › Certificates, Identifiers & Profiles › Identifiers › App Services ›
  MusicKit). Sem ele o build passa e o cartão aparece, mas tocar mostra um erro.

## Estrutura

| Pasta | Conteúdo |
| --- | --- |
| `Packages/MuralKit` | Domínio sem interface: modelos, importação, gravação, paleta, estado observável, junção de edições, leitura da área de transferência (`MuralKit`) e sincronização desativada na distribuição (`MuralSync`). |
| `Packages/MuralEditorKit` | O editor de texto compartilhado pelo Buvard e pelo Editor do Buvard: documento, campo de texto, barra, menus, rascunho (`TextEditorDraft`), caixa de saída do grupo (`EditorOutbox`) e o que cada app fornece (`EditorServices`). |
| `Editor/` | O Editor do Buvard, app auxiliar que vai em `Buvard.app/Contents/Helpers`. |
| `Mural/` | App: telas organizadas por área (`Tabs`, `Board`, `Collection`, `Detail`, `Cards`, `Chrome`, `Navigation`, `Input`, `Media`, `Style`, `MenuBar` com o painel da barra de menus, `Covers` com as capas da vitrine e `Cloud` com a integração do iCloud compilada apenas em Debug). |
| `MuralTests/` | Testes do app com Swift Testing. |
| `MuralUITests/` | Testes de interface que abrem o app com um mural de teste isolado. |
| `Config/Project.xcconfig` | Configurações de build comuns a todos os alvos. |
| `scripts/` | Verificação completa e conferência do arquivo de projeto. |

Os dados ficam em `~/Library/Containers/com.joaocosta.Mural/Data/Library/Application Support/Mural`:
cada mural é um pacote em `Boards/<id>.mural/` (`manifest.json`, `board.json` e `Items/` com as cópias dos
arquivos colados). Ao lado ficam `BoardCovers/` (capas da vitrine), `LinkPreviews/` (imagens das prévias)
e as pastas de cópias de segurança. Instalações anteriores podem manter estado em `Sync/`.

## Comandos

```sh
scripts/verify.sh          # formatação, projeto, domínio, build e testes do app
UI=1 scripts/verify.sh     # inclui os testes de interface (exigem o modo de automação)
scripts/ui-tests.sh        # só os de interface; esperam o Mac ficar livre de outros testes
swift test --package-path Packages/MuralKit
swift test --package-path Packages/MuralEditorKit   # editor de texto, rascunho e caixa de saída
xcodebuild -project Buvard.xcodeproj -scheme Buvard -destination 'platform=macOS' build
swift format -i -r Mural MuralTests MuralUITests Packages/MuralKit/Sources Packages/MuralKit/Tests
./release.sh               # release: pergunta a versão e se é candidata (RC), cria a tag e envia a main com ela
./release.sh 1.1.0 --rc    # candidata: v1.1.0-rc1, depois rc2…; --check só confere, --no-push não envia
```

## Release

- **Um comando**: `./release.sh` sobe `CLOUD_MARKETING_VERSION` e `CLOUD_BUILD_NUMBER` em `Config/Project.xcconfig`, faz
  o commit, cria a tag e envia a `main` e a tag juntas (`git push --atomic`); o Xcode Cloud faz a build de release ao
  receber a tag, com o número de build dele. Quem faz o trabalho é o comando geral `release`, da pasta
  `~/Projects/mac-scripts` (outro caminho: variável `RELEASE_TOOL`); as regras do Buvard ficam em
  `scripts/release-check.sh`.
- **Candidatas (RC)**: a tag é `v0.4.0-rc1`, `-rc2`…, com o número seguinte escolhido sozinho; a versão da build
  continua `0.4.0`, porque a App Store não aceita letras nela. A final é `v0.4.0-stable`.
- **Qual tag vira release** (a mesma regra no script e no Xcode Cloud, em `ci_scripts/release_rules.sh`): `vX.Y.Z` que
  sobe o major ou o minor ou que tem o patch 5, uma candidata `-rcN` ou uma tag terminada em `-stable`. O script recusa
  as outras antes de enviar.
- **Pelo Xcode**: Xcode › Ajustes › Comportamentos › **+**, dê um nome (e um atalho, se quiser) e marque "Executar" com
  `scripts/xcode-release.sh`. Ele pergunta a versão numa janela, mostra quantos commits vão subir, pede a confirmação e
  avisa o resultado numa notificação; o registro fica em `$TMPDIR/mural-release.log`.
- Sem tag, a build por commit do Xcode Cloud usa a versão de `Config/Project.xcconfig`.

## Convenções

- Regras de negócio ficam em `MuralKit`, com testes; o app só monta telas e liga ao sistema.
- O arquivo de projeto muda só por `xcrun xcodeproj`, nunca à mão. Arquivos novos de código
  entram sozinhos, porque as pastas do app são sincronizadas com o disco.
- `scripts/verify.sh` passa antes de cada commit.
- Commits pequenos e coesos, mensagem em português com até três linhas, descrevendo a mudança.
- Nenhum arquivo de mídia de teste é versionado; os testes geram as imagens de que precisam.
