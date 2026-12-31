# Notas para a revisão da Apple

Cole apenas o bloco do idioma escolhido no campo **Notes** do App Store Connect. O parágrafo sobre o apoio vale para a build com a compra `com.joaocosta.Mural.supporter`, enviada à revisão junto com o produto. Confira o rótulo dos botões na build antes de copiar as notas. O campo aceita até 4.000 bytes, e cada letra com acento conta dois.

## English (U.S.)

```text
Buvard is a free Mac app for organizing boards. It requires no sign-in or demo account and has no ads, developer server or subscriptions. The only in-app purchase is an optional contribution. Boards are stored on the Mac.

Review steps

1. Choose File > New Board…, name the board, and paste text or a web address with Command-V. Press Return if a choice appears. Open a link card to browse in a non-persistent WebKit view with "Open in Browser" and "Copy Link". Open web access is the basis for the proposed 16+ rating.
2. Use "Photos…" in the creation bar to open the system picker. File > "Add from Reminders…" and "Add from Calendar…" use EventKit. Select "Allow Access" in the relevant view. Completing a reminder updates it in Reminders. Deleting its card preserves the original. File references use read-only, app-scoped bookmarks on the original Mac.
3. Click the menu bar icon to open the editor by default. Change the action in Settings > Panel. The configurable Control-Option-Command-M shortcut and Window > Open Boards Panel open the boards panel. The icon stays after the last window closes. Use Quit Buvard or Command-Q to quit. Open at Login is opt-in via SMAppService.mainApp.
4. Open the editor from the menu bar or Window > Open Text Editor. The sandboxed Buvard Editor (com.joaocosta.Mural.Editor, Contents/Helpers) launches on request, saves drafts and quits with Buvard. "Paste to Board…" (Command-Return) uses the App Group and mural://paste to add a Note with an optional title to a selected board. File > "Export as Markdown…" writes a .md file, or a folder with images, to a chosen location, the only one the helper can read and write.
5. File > "Save a Copy…" exports a .buvard file. Finder shows its thumbnail, and Space previews it (sandboxed Quick Look extensions MuralThumbnail and MuralPreview). File > "Open Board…" imports it.
6. Paste spreadsheet cells, drag .csv/.xlsx or use File > New Table for a table card, switch to bar/line/pie chart and export CSV/PNG. Notes render offline LaTeX ($…$, $$…$$).
7. In an image card, "Select text and subjects" (VisionKit) copies text or turns a subject into a new card. Library search reads text in images on device (Vision).

Apple integrations

- File > Add from App > "Add from Shortcuts…" offers "Allow Access" to read shortcut names, subtitles, colors and folders through Shortcuts Events (com.apple.shortcuts.events, access group com.apple.shortcuts.run). Apple Events is used only to read this list. "Run" opens shortcuts://run-shortcut for eligible shortcuts on owned, non-imported boards. Shortcuts also offers "Open Board" and "New Board".
- WeatherKit uses chosen coordinates, keeps forecasts in memory and uses no device location. "Data Sources" credits Apple Weather. MusicKit playback requires Apple Music authorization and a subscription. Buvard stores no Apple Music audio. Book search queries Apple's iTunes Search API without cookies or disk cache.

Privacy and optional support

- Link preview requests use no cookies or HTTP cache. Buvard saves previews locally and leaves their images and summaries out of shared copies. Imported boards require permission to load remote content.
- StoreKit 2 AppTransaction is checked at launch for information only. If verification reports an unverified or revoked transaction, "Verify App Store Purchase…" appears in Settings > General. Boards stay available even when StoreKit is offline.
- The purchase (com.joaocosta.Mural.supporter, non-consumable) is voluntary and unlocks no features or content. In Settings > General, scroll to the supporter section and click the price. A thank-you badge replaces the offer. "Restore Purchases", in the same section, brings it back on another Mac with the same account. The app has no external payment links.
- Data Not Collected. Privacy policy available in the app and at https://buvard.pages.dev/en/privacy/.
```

## Português (Brasil)

```text
O Buvard é um app gratuito de murais para Mac. Dispensa login e conta de teste e não tem anúncios, servidor próprio ou assinaturas. A única compra no app é um apoio opcional. Os murais ficam no Mac.

Como testar

1. Em Arquivo > Novo Mural…, dê um nome ao mural e cole texto ou endereço com ⌘V. Pressione Return se surgir uma escolha. Abra um cartão de link para navegar em uma visualização WebKit não persistente, com "Abrir no navegador" e "Copiar link". O acesso à web aberta fundamenta a classificação proposta de 16+.
2. Use "Fotos…" na barra de criação para abrir o seletor do sistema. Arquivo > "Adicionar do app Lembretes…" e "Adicionar do app Calendário…" usam EventKit. Escolha "Permitir acesso" na tela correspondente. Concluir um lembrete o atualiza no Lembretes. Apagar seu cartão preserva o original. Referências a arquivos usam marcadores de leitura vinculados ao app no Mac de origem.
3. Clique no ícone da barra de menus para abrir o editor por padrão. Mude a ação em Ajustes > Painel. O atalho configurável ⌃⌥⌘M e Janela > Abrir Painel de Murais abrem o painel. O ícone fica após fechar a última janela. ⌘Q encerra. Abrir ao Iniciar Sessão é opcional (SMAppService.mainApp).
4. Abra o editor pela barra de menus ou Janela > Abrir Editor de Texto. O Editor do Buvard (com.joaocosta.Mural.Editor, Contents/Helpers) roda em sandbox a pedido, guarda rascunhos e sai com o Buvard. "Colar no Mural…" (⌘↩) usa o App Group e mural://paste para criar uma Nota com título opcional no mural escolhido. Arquivo > "Exportar como Markdown…" grava um .md, ou uma pasta com imagens, no destino escolhido, o único que o auxiliar lê e escreve.
5. Arquivo > "Salvar uma Cópia…" exporta um .buvard. O Finder mostra a miniatura, e a barra de espaço, a prévia (extensões Quick Look em sandbox MuralThumbnail e MuralPreview). Arquivo > "Abrir Mural…" importa o arquivo.
6. Cole células, arraste .csv/.xlsx ou use Arquivo > Nova Tabela, alterne para gráfico (barras, linha ou pizza) e exporte CSV/PNG. Notas renderizam LaTeX offline ($…$, $$…$$).
7. Num cartão de imagem, "Selecionar texto e recortes" (VisionKit) copia texto ou transforma o assunto em novo cartão. A busca lê o texto das imagens no próprio Mac (Vision).

Integrações da Apple

- Arquivo > Adicionar de App > "Adicionar do app Atalhos…" oferece "Permitir acesso" para ler nomes, subtítulos, cores e pastas via Shortcuts Events (com.apple.shortcuts.events, grupo com.apple.shortcuts.run). Apple Events só lê essa lista. "Rodar" abre shortcuts://run-shortcut para atalhos compatíveis em murais próprios não importados. O Atalhos também oferece "Abrir Mural" e "Novo Mural".
- WeatherKit usa coordenadas escolhidas, mantém previsões em memória e dispensa a localização do Mac. "Fontes de dados" atribui ao Tempo da Apple. Reproduzir com MusicKit exige autorização e assinatura do Apple Music. O Buvard não guarda áudio do Apple Music. A busca de livros consulta a iTunes Search API da Apple sem cookies ou cache em disco.

Privacidade e apoio opcional

- Pedidos de prévia dispensam cookies e cache HTTP. O Buvard salva prévias no Mac e não inclui as imagens e os resumos delas nas cópias. Murais importados pedem autorização para carregar conteúdo remoto.
- Na abertura, o Buvard consulta AppTransaction do StoreKit 2 para fins informativos. Se a transação não for validada ou tiver sido revogada, "Verificar Compra na App Store…" aparece em Ajustes > Geral. Os murais ficam disponíveis mesmo sem conexão com o StoreKit.
- A compra (com.joaocosta.Mural.supporter, não consumível) é voluntária e não libera recursos nem conteúdo. Em Ajustes > Geral, role até a seção do apoio e clique no preço. Um selo de agradecimento substitui a oferta. "Restaurar compras", na mesma seção, recupera o apoio em outro Mac com a mesma conta. O app não tem links de pagamento externo.
- Dados não coletados. Política de privacidade no app e em https://buvard.pages.dev/privacidade/.
```

## Español

```text
Buvard es una app gratuita de tableros para Mac. No tiene inicio de sesión, cuenta de prueba, publicidad, servidor propio ni suscripciones. La única compra dentro de la app es un apoyo opcional. Los tableros se guardan en el Mac.

Pasos para la revisión

1. Elige Archivo > Nuevo tablero…, asígnale un nombre y pega texto o una dirección web con ⌘V. Pulsa Retorno si aparece una opción. Abre una tarjeta de enlace para navegar en una vista WebKit no persistente con "Abrir en el navegador" y "Copiar enlace". El acceso a la web abierta fundamenta la clasificación propuesta de 16+.
2. "Fotos…" en la barra de creación abre el selector del sistema. Archivo > "Añadir desde la app Recordatorios…" y "Añadir desde la app Calendario…" usan EventKit. Elige "Permitir acceso". Completar un recordatorio lo actualiza en Recordatorios. Borrar la tarjeta conserva el original. Las referencias a archivos usan marcadores de solo lectura vinculados a la app en el Mac de origen.
3. El icono de la barra de menús abre el editor por omisión. Cambia la acción en Ajustes > Panel. Abre el panel con ⌃⌥⌘M (configurable) o Ventana > Abrir panel de tableros. El icono sigue tras cerrar la última ventana. ⌘Q cierra la app. Abrir al iniciar sesión es opcional (SMAppService.mainApp).
4. Abre el editor desde la barra de menús o Ventana > Abrir editor de texto. El Editor de Buvard (com.joaocosta.Mural.Editor, Contents/Helpers) se ejecuta en un entorno aislado a petición, guarda borradores y se cierra con Buvard. "Pegar en tablero…" (⌘↩) usa el App Group y mural://paste para crear una Nota con título opcional en el tablero elegido. Archivo > "Exportar como Markdown…" guarda un .md, o una carpeta con imágenes, en el destino elegido, el único que el auxiliar lee y escribe.
5. Archivo > "Guardar una copia…" exporta un .buvard. El Finder muestra su miniatura y, con la barra espaciadora, la vista previa (extensiones aisladas de Vista Rápida MuralThumbnail y MuralPreview). Archivo > "Abrir tablero…" lo importa.
6. Pega celdas, arrastra .csv/.xlsx o usa Archivo > Nueva tabla, cámbiala a gráfico y exporta CSV/PNG. Las notas renderizan LaTeX sin conexión ($…$, $$…$$).
7. En una tarjeta de imagen, "Seleccionar texto y sujetos" (VisionKit) copia texto o convierte el sujeto en una tarjeta nueva. La búsqueda lee el texto de las imágenes en el propio Mac (Vision).

Integraciones de Apple

- Archivo > Añadir desde una app > "Añadir desde la app Atajos…" ofrece "Permitir acceso" para leer nombres, subtítulos, colores y carpetas mediante Shortcuts Events (com.apple.shortcuts.events, grupo com.apple.shortcuts.run). Apple Events solo lee esa lista. "Ejecutar" abre shortcuts://run-shortcut para atajos compatibles en tableros propios no importados. Atajos ofrece "Abrir tablero" y "Nuevo tablero".
- WeatherKit usa las coordenadas elegidas, sin localizar el Mac, y guarda las previsiones en memoria. "Fuentes de datos" cita Tiempo de Apple. MusicKit requiere autorización y una suscripción a Apple Music para reproducir. Buvard no guarda audio de Apple Music. La búsqueda de libros consulta la iTunes Search API de Apple sin cookies ni caché en disco.

Privacidad y apoyo opcional

- Las solicitudes de vista previa no usan cookies ni caché HTTP. Se guardan en el Mac; sus imágenes y resúmenes no se incluyen en las copias. El contenido remoto de tableros importados requiere permiso.
- Al iniciar la app, StoreKit 2 consulta AppTransaction con fines informativos. Si la transacción no se verifica o se ha revocado, aparece "Verificar compra en App Store…" en Ajustes > General. Los tableros siguen accesibles sin conexión.
- La compra (com.joaocosta.Mural.supporter, no consumible) es voluntaria y no desbloquea nada. En Ajustes > General, sección del apoyo, haz clic en el precio. Una insignia sustituye la oferta. "Restaurar compras" la recupera en otro Mac. Sin enlaces de pago externos.
- No se recopilan datos. Política de privacidad en la app y en https://buvard.pages.dev/es/privacidad/.
```

## Deutsch

```text
Buvard ist eine kostenlose Mac-App für Boards. Ohne Anmeldung, Testkonto, Werbung, eigenen Server oder Abos. Einziger In-App-Kauf ist eine freiwillige Unterstützung. Die Boards bleiben auf dem Mac.

So testen Sie die App

1. Wählen Sie Datei > Neues Board…, benennen Sie das Board und fügen Sie Text oder eine Webadresse mit ⌘V ein. Bestätigen Sie eine Auswahl mit der Eingabetaste. Linkkarten öffnen Webseiten in einer nicht persistenten WebKit-Ansicht mit "Im Browser öffnen" und "Link kopieren". Der offene Webzugriff begründet die vorgeschlagene Einstufung 16+.
2. "Fotos…" in der Erstellungsleiste öffnet die Systemauswahl. Datei > "Aus Erinnerungen hinzufügen…" und "Aus Kalender hinzufügen…" nutzen EventKit. Wählen Sie "Zugriff erlauben". Abhaken aktualisiert den Eintrag in Erinnerungen. Löschen der Karte bewahrt das Original. Dateiverweise nutzen schreibgeschützte, appgebundene Lesezeichen auf dem ursprünglichen Mac.
3. Das Menüleistensymbol öffnet standardmäßig den Editor. Die Aktion ist unter Einstellungen > Panel änderbar. Fenster > Board-Panel öffnen oder ⌃⌥⌘M (anpassbar) zeigt das Panel. Das Symbol bleibt nach dem Schließen des letzten Fensters. ⌘Q beendet. "Bei der Anmeldung öffnen" ist optional (SMAppService.mainApp).
4. Öffnen Sie den Editor über die Menüleiste oder Fenster > Texteditor öffnen. Der Buvard-Editor (com.joaocosta.Mural.Editor, Contents/Helpers) startet auf Wunsch in der Sandbox, speichert Entwürfe und endet mit Buvard. "In Board einfügen…" (⌘↩) nutzt die App-Gruppe und mural://paste, um im gewählten Board eine Notiz mit optionalem Titel zu erstellen. Datei > "Als Markdown exportieren …" speichert eine .md-Datei oder einen Ordner mit Bildern am gewählten Ort; nur dort hat der Editor Lese- und Schreibzugriff.
5. Datei > "Kopie sichern…" exportiert eine .buvard-Datei. Der Finder zeigt ihre Miniatur, die Leertaste die Vorschau (Quick-Look-Erweiterungen MuralThumbnail und MuralPreview in der Sandbox). Datei > "Board öffnen…" importiert sie.
6. Tabellenzellen einfügen, .csv/.xlsx ziehen oder Datei > Neue Tabelle nutzen, als Diagramm zeigen und CSV/PNG exportieren. Notizen rendern LaTeX offline ($…$, $$…$$).
7. In einer Bildkarte kopiert "Text und Motive auswählen" (VisionKit) Text oder macht aus einem Motiv eine neue Karte. Die Suche liest Text in Bildern direkt auf dem Mac (Vision).

Apple-Integrationen

- Datei > Aus App hinzufügen > "Aus Kurzbefehle hinzufügen…" bietet "Zugriff erlauben", um Namen, Untertitel, Farben und Ordner über Shortcuts Events (com.apple.shortcuts.events, Gruppe com.apple.shortcuts.run) zu lesen. Apple Events liest nur diese Liste. "Ausführen" öffnet shortcuts://run-shortcut für geeignete Kurzbefehle auf eigenen, nicht importierten Boards. Kurzbefehle bietet "Board öffnen" und "Neues Board".
- WeatherKit nutzt gewählte Koordinaten und hält Vorhersagen im Arbeitsspeicher. "Datenquellen" weist Apple Wetter aus. Kein Zugriff auf den Mac-Standort. MusicKit-Wiedergabe benötigt Autorisierung und ein Apple-Music-Abo. Buvard speichert kein Apple-Music-Audio. Die Büchersuche fragt Apples iTunes Search API ohne Cookies oder Festplatten-Cache ab.

Datenschutz und freiwillige Unterstützung

- Linkvorschauen nutzen weder Cookies noch HTTP-Cache. Sie bleiben auf dem Mac und sind nicht in Kopien enthalten. Externe Inhalte importierter Boards erfordern Zustimmung.
- AppTransaction in StoreKit 2 dient beim Start nur zur Information. Bei nicht verifizierter oder widerrufener Transaktion erscheint "Kauf im App Store überprüfen…" unter Einstellungen > Allgemein. Boards bleiben zugänglich.
- Der Kauf (com.joaocosta.Mural.supporter, nicht verbrauchbar) schaltet nichts frei. Klicken Sie unter Einstellungen > Allgemein auf den Preis. Ein Abzeichen ersetzt das Angebot. "Käufe wiederherstellen" gilt für weitere Macs. Keine externen Zahlungslinks.
- Keine Datenerfassung. Datenschutzerklärung in der App und unter https://buvard.pages.dev/de/datenschutz/.
```

## Français

```text
Buvard est une app Mac gratuite de tableaux. Sans compte, identifiants de test, publicité, serveur propre ni abonnement. Le seul achat intégré est un soutien facultatif. Les tableaux restent sur le Mac.

Étapes de vérification

1. Dans Fichier > Nouveau tableau…, nommez le tableau puis collez un texte ou une adresse web (⌘V). Validez un choix avec Retour. Une carte de lien ouvre une vue WebKit non persistante avec "Ouvrir dans le navigateur" et "Copier le lien". L'accès au web motive la proposition 16+.
2. "Photos…" dans la barre de création ouvre le sélecteur système. Fichier > "Ajouter depuis l'app Rappels…" et "Ajouter depuis l'app Calendrier…" utilisent EventKit. Choisissez "Autoriser l'accès". Rappels suit la validation de la tâche et conserve l'original si sa carte est supprimée. Les références de fichiers utilisent des signets de lecture propres à l'app sur le Mac d'origine.
3. L'icône de la barre des menus ouvre l'éditeur par défaut (modifiable dans Réglages > Panneau). Ouvrez le panneau avec ⌃⌥⌘M (réglable) ou Fenêtre > Ouvrir le panneau des tableaux. L'icône reste après fermeture de la dernière fenêtre. ⌘Q quitte l'app. Ouvrir à l'ouverture de session est facultatif (SMAppService.mainApp).
4. Ouvrez l'éditeur depuis la barre des menus ou Fenêtre > Ouvrir l'éditeur de texte. L'Éditeur Buvard (com.joaocosta.Mural.Editor, Contents/Helpers) se lance sur demande en bac à sable, garde les brouillons et quitte avec Buvard. "Coller dans le tableau…" (⌘↩) utilise l'App Group et mural://paste pour créer une Note avec titre facultatif dans le tableau choisi. Fichier > "Exporter au format Markdown…" enregistre un .md, ou un dossier avec images, à l'emplacement choisi, le seul que l'éditeur lit et écrit.
5. Fichier > "Enregistrer une copie…" exporte un .buvard. Le Finder montre sa vignette et, avec la barre d'espace, son aperçu (extensions Coup d'œil MuralThumbnail et MuralPreview en bac à sable). Fichier > "Ouvrir un tableau…" l'importe.
6. Collez des cellules, glissez .csv/.xlsx ou créez un tableau (Fichier > Nouveau tableau), affichez-le en graphique et exportez CSV/PNG. Les notes rendent LaTeX hors ligne ($…$, $$…$$).
7. Dans une carte d'image, "Sélectionner du texte et des sujets" (VisionKit) copie du texte ou fait d'un sujet une nouvelle carte. La recherche lit le texte des images en local (Vision).

Intégrations Apple

- Fichier > Ajouter depuis une app > "Ajouter depuis l'app Raccourcis…" propose "Autoriser l'accès" pour lire noms, sous-titres, couleurs et dossiers via Shortcuts Events (com.apple.shortcuts.events, groupe com.apple.shortcuts.run). Apple Events ne lit que cette liste. "Exécuter" ouvre shortcuts://run-shortcut pour les raccourcis compatibles sur ses propres tableaux non importés. Raccourcis propose "Ouvrir un tableau" et "Nouveau tableau".
- WeatherKit utilise les coordonnées choisies, sans localiser le Mac, et garde les prévisions en mémoire. "Sources de données" crédite Météo d'Apple. MusicKit exige une autorisation et un abonnement Apple Music. Aucun audio Apple Music n'est conservé. La recherche de livres interroge l'API iTunes Search d'Apple sans cookies ni cache disque.

Confidentialité et soutien facultatif

- Les aperçus sont chargés sans cookies ni cache HTTP. Ils restent sur le Mac; leurs images et résumés ne figurent pas dans les copies. Les contenus distants importés nécessitent votre accord.
- StoreKit 2 vérifie AppTransaction au démarrage à titre informatif. Si la transaction est non vérifiée ou révoquée, "Vérifier l'achat sur l'App Store…" apparaît dans Réglages > Général. Les tableaux restent accessibles.
- L'achat (com.joaocosta.Mural.supporter, non consommable) ne débloque rien. Dans Réglages > Général, cliquez sur le prix. Un badge remplace l'offre. "Restaurer les achats" le rétablit sur un autre Mac. Aucun lien de paiement externe.
- Aucune donnée collectée. Politique de confidentialité dans l'app et à https://buvard.pages.dev/fr/confidentialite/.
```
