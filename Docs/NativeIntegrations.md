# Integrações nativas

Este inventário separa o que o Buvard já implementa, o que depende de uma permissão do sistema e o que permanece como roadmap. Nenhuma integração lê containers privados de outro app, usa AppleScript como bypass do sandbox ou grava identificadores externos sem uma decisão de produto.

## Disponível

### Fotos

O botão **Fotos…** usa `PhotosPicker` com imagens e vídeos, seleção múltipla e `preferredItemEncoding: .current`. O sistema entrega somente os itens escolhidos; a primeira versão não pede acesso global à biblioteca. Cada item é recebido por `FileRepresentation`, copiado para staging em `Caches` e só então classificado por `UTType` e comprometido em `Items/`. Falhas individuais aparecem no estado de erro do mural; itens concluídos não são desfeitos.

O staging é cancelável e validado contra o mural, a aba, a pasta e a época da apresentação capturados antes do seletor. Live Photo é tratada pela representação still nesta versão. Falhas de download de iCloud Photos são reportadas por item.

Referências Apple: [PhotosPicker](https://sosumi.ai/documentation/photosui/photospicker), [PhotosPickerItem](https://sosumi.ai/documentation/photosui/photospickeritem), [FileRepresentation](https://sosumi.ai/documentation/coretransferable/filerepresentation) e [Bringing Photos picker to your SwiftUI app](https://sosumi.ai/documentation/photokit/bringing-photos-picker-to-your-swiftui-app).

### Arquivos

`Arquivo › Importar…`, arrastar e soltar e a área de transferência usam os tipos suportados pelo `ContentClassifier`: imagens, vídeos, PDFs e texto. O acesso ao arquivo é concedido pela ação explícita do usuário e a cópia é feita dentro do container do Buvard.

### Finder: miniatura e prévia

Duas extensões do Quick Look, dentro do app (`MuralThumbnail` e `MuralPreview`, em `Contents/PlugIns`), mostram o mural no lugar do ícone do arquivo e na barra de espaço, para `.buvard` e para o `.mural` antigo. Elas só leem o arquivo que o sistema entrega: sandbox sem rede e sem gravação, nada é guardado dentro do mural e nenhum dado sai do Mac. O arquivo que o app recusaria abrir fica com o ícone comum.

O desenho é próprio (`BoardSnapshot`, no MuralKit) e sempre claro: não traz o tema do mural, as ligações, os gráficos (aparece a tabela) nem as fórmulas desenhadas. As capas do Apple Music e o nome de lugar que veio do Mapas também não aparecem, porque só podem ser mostrados dentro do app.

Para ver a mudança no Finder:

- O macOS guarda qual extensão atende cada tipo de arquivo. Quem já via murais no Finder antes da atualização pode continuar com o ícone comum até encerrar a sessão ou reiniciar o Mac.
- A cópia do app compilada para testes não serve: nela o MuralKit fica num framework à parte e o sistema não abre as extensões. Use a compilação comum (Executar no Xcode) ou a de Release.

Referências Apple: [QLThumbnailProvider](https://sosumi.ai/documentation/quicklookthumbnailing/qlthumbnailprovider) e [QLPreviewProvider](https://sosumi.ai/documentation/quicklookui/qlpreviewprovider).

### Lembretes

O Buvard usa EventKit para listar os lembretes escolhidos e guardar um snapshot no card. A primeira ação que precisa da biblioteca pede `NSRemindersFullAccessUsageDescription`; negar ou revogar o acesso não apaga o snapshot já salvo. O card não apaga o lembrete no app de origem.

### Apple Music

Links, pasteboard e arrastar do Música alimentam os cards de Apple Music. Catálogo, biblioteca/playback, ausência de assinatura, autorização negada, item removido, rede indisponível e falha de artwork são estados distintos. O serviço MusicKit precisa estar habilitado no App ID para playback e catálogo.

### Cartões de apps da Apple

Todos usam o mesmo tipo de cartão (`appLink`) e só guardam o que a pessoa colou ou escolheu. Na barra de criação, o botão "Apps…" abre a lista dos quatro apps (Atalhos, Gravador, Mapas e Tempo) (também em Arquivo › Adicionar de App); o Calendário tem o botão "Calendário…" ao lado de "Lembretes…" e o item Arquivo › Adicionar do Calendário…; cada um abre uma folha própria para escolher visualmente, sem digitar endereço. Os formatos de link de Notas, Gravador, Calendário e Tempo são observados, não documentados pela Apple: o Buvard os reconhece pelo que foi visto na área de transferência e, se o app mudar o formato, o link vira um cartão de link comum. Os de Atalhos e Mapas são documentados.

- **Notas**: não é oferecido (o app não deixa outros apps listarem notas, e não há como confirmar que o link abre a nota). Links do Notas colados ou soltos viram link comum; cartões de nota já gravados continuam legíveis e o clique abre a nota no app.
- **Atalhos**: a folha lista os atalhos da pessoa, por pasta, pelo dicionário do "Shortcuts Events" (`com.apple.security.scripting-targets` → `com.apple.shortcuts.run`, caminho que a Apple indica para apps sandbox). O macOS pede a permissão de Automação só quando a pessoa clica em "Permitir acesso"; o Buvard só LÊ a lista (nome, subtítulo, cor, pasta). Negado, a folha oferece os Ajustes e "Colar link". Links `shortcuts://` e do iCloud continuam aceitos. O botão "Rodar" só aparece em mural próprio: não compartilhado e não importado de arquivo. Mural recebido ou importado só abre o atalho, nunca o executa; permitir buscas na internet no mural não libera a execução.
- **Gravador**: o app não tem esquema de URL nem dicionário de AppleScript. A folha recebe a gravação arrastada ou o arquivo escolhido (`.m4a`), que é copiado para dentro do mural. Ao exportar, o áudio é regravado sem metadados (localização).
- **Mapas**: a folha busca lugares com `MKLocalSearchCompleter`/`MKLocalSearch` (o que a pessoa digita) e mostra o mapa antes de adicionar; o cartão já nasce com coordenada, nome e endereço. Também aceita links unificados (`maps.apple.com/place?…`), os antigos (`ll`, `q`, `address`) e os curtos (`maps.apple/p/`), estes seguidos à mão, em poucos saltos e só para hosts do Mapas. O mapa vem de `MKMapSnapshotter` e o endereço de `MKGeocodingRequest` (macOS 26+). A rede só é usada com o consentimento de conteúdo remoto do mural; sem ele o cartão mostra apenas o que veio no link.
- **Calendário**: EventKit com Acesso Total, pedido só ao clicar em "Permitir acesso" na folha de eventos (com coluna de calendários para filtrar) (`NSCalendarsFullAccessUsageDescription`). O cartão guarda um snapshot; evento apagado vira faixa "não encontrado" e a repetição é procurada pela ocorrência perto da data guardada. O Buvard não altera nem apaga eventos.
- **Tempo**: WeatherKit, que exige o entitlement e a capability no App ID do portal (hoje pendente: sem eles o cartão mostra "Previsão indisponível"). Exibe a marca da Apple e o link "Fontes de dados" (atribuição obrigatória). A previsão não é gravada no mural: fica em memória, com cache de 1 h por coordenada, só com conteúdo remoto liberado. Não usa a localização do aparelho; a folha busca a cidade pelo nome (`MKLocalSearchCompleter` filtrado a localidades) e mostra a previsão antes de adicionar.

### Referência a arquivo e áudio

Arquivos de tipo não suportado e pastas viram um cartão de referência: o Buvard guarda um bookmark de sandbox (`com.apple.security.files.bookmarks.app-scope`) e o caminho, nada mais é copiado. O acesso é de leitura e abre pelo sistema. Bookmark e caminho valem só neste Mac e não sobem ao iCloud; em outro Mac, ou se o arquivo sumir, o cartão mostra "não encontrado" com um botão para apagá-lo. Áudio (`.m4a` e similares) é copiado para o mural e toca no próprio cartão.

## Roadmap controlado

### Contatos

Uma futura importação será um snapshot textual dos contatos escolhidos, com nome exibido e, opcionalmente, um telefone, email e organização. Os `CNKeyDescriptor`s serão mínimos; foto, endereço, aniversário, nota e identificadores locais ficam fora da primeira versão. A consulta ocorrerá fora da main thread. Revogar o acesso não apaga cópias que o usuário já colocou no mural.

## Fontes sem API pública de leitura apropriada

Mail, Mensagens, histórico/abas do Safari, Livros, Podcasts, TV, Casa, Saúde e Carteira não são lidos (Notas, Gravador e Mapas só entram pelos cartões descritos acima, sem ler o conteúdo dos apps) por containers privados ou scraping. Os caminhos suportados são copiar/colar, arrastar anexos, `NSSharingService`, `fileImporter`, abrir o app de origem e importar links ou formatos públicos já suportados.

O produto não promete EPUB, `.ics` ou `.vcf` enquanto o `ContentClassifier` não tiver suporte explícito a esses formatos.

## Permissões e sandbox

Permissões só são solicitadas no momento da ação que precisa delas. A build mantém App Sandbox e os entitlements de arquivos/serviços existentes; a validação de assinatura deve conferir o `Info.plist` e os entitlements do produto gerado, não apenas o manifesto do projeto. Dados pessoais, títulos, URLs, caminhos e identificadores externos não entram em logs ou signposts.
