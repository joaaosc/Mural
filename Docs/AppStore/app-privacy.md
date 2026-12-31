# Privacidade do app no App Store Connect · App Privacy

## Português (Brasil)

**Resposta proposta** no App Store Connect › Buvard › App Privacy › Get Started: **“No, we do not collect data from this app”**.
A declaração na loja será **Dados não coletados**. As políticas ficam em `https://buvard.pages.dev/privacidade/`,
`https://buvard.pages.dev/en/privacy/`, `https://buvard.pages.dev/es/privacidad/`, `https://buvard.pages.dev/de/datenschutz/` e
`https://buvard.pages.dev/fr/confidentialite/`. O campo opcional User Privacy Choices URL fica vazio.

O Buvard dispensa conta própria, servidor do desenvolvedor, publicidade, rastreamento e telemetria. O app e seu
Editor declaram zero tipos de dados coletados e rastreamento desativado nos manifestos de privacidade.

| Dados e fluxos | Tratamento no app |
|---|---|
| Conteúdo de murais | Os murais ficam no Mac. A pessoa pode salvar um arquivo .buvard ou enviar uma cópia pelo menu de compartilhamento do macOS. O arquivo pode conter notas, contatos, lembretes, endereços remotos, lugares escolhidos e metadados originais de fotos e vídeos, incluindo localização. |
| Localização e buscas | O Tempo recebe as coordenadas do lugar escolhido (a lista de cidades fica no app). Mapas e Apple Music recebem os termos ou dados necessários para suas funções. A busca normal de livros envia o termo digitado e a região da loja à iTunes Search API da Apple. O Buvard dispensa acesso à localização do Mac. |
| Permissões | EventKit lê os eventos do Calendário e permite marcar lembretes como concluídos. O seletor de fotos entrega os itens escolhidos. Contatos colados e arquivos vCard são lidos localmente. O app Atalhos só fornece a lista de atalhos após autorização. |
| Loja e apoio opcional | O Buvard é gratuito. A única compra no app é o apoio opcional, de pagamento único, que não libera recursos. A Apple processa o pagamento, e o app não recebe nome, e-mail nem dados do cartão. O Buvard lê essa compra no Mac, pela StoreKit, só para mostrar o selo. Ele não a grava nem a envia. “Restaurar compras” pode pedir autenticação da Apple. Ao abrir, verifica a instalação com AppTransaction. A versão e a data de aquisição originais ficam apenas na memória. Em caso de problema, você pode repetir a verificação nos Ajustes e a Apple pode pedir autenticação. Seus murais continuam acessíveis. O apoio pelo Ko-fi existe só no site, fora do app. O Ko-fi e o processador tratam esse pagamento e podem compartilhar com o desenvolvedor o nome, o e-mail, a mensagem e os dados da contribuição para administrar o apoio e cumprir obrigações legais. |
| Editor | O auxiliar guarda o rascunho localmente. O App Group contém preferências de aparência, o sinal de abertura e transferências de rascunhos. A pessoa escolhe onde salvar o Markdown e as cópias das imagens. As imagens podem incluir localização e outros metadados. |
| Suporte | O site usa Cloudflare Pages, que recebe o IP e o endereço solicitado para entregar as páginas. As mensagens de suporte são encaminhadas ao desenvolvedor pelo serviço de e-mail da ACM e recebidas no Proton Mail. O desenvolvedor conserva a conversa e os anexos enquanto forem necessários para atender ao pedido ou cumprir obrigações legais. |
| Spotlight | O índice recebe nomes de murais e identificadores internos. O conteúdo dos cartões fica fora do índice. |
| Texto em imagens e Quick Look | O reconhecimento de texto em imagens na busca (Vision) e o Texto ao Vivo com recorte de assunto (VisionKit) rodam localmente no Mac, sem acesso à rede. O texto extraído para a busca fica apenas no cache local em `Caches/Mural/ImageText/v1` e não vai para o Spotlight nem para cópias exportadas. As extensões Quick Look geram miniaturas e prévias de arquivos `.buvard` no Finder localmente, sem rede. |
| Prévias de links e navegação | Sites de destino podem receber o IP e o endereço solicitado. Na busca do Buvard, podem receber também até cinco idiomas preferidos e a identificação padrão do sistema. A sessão de prévia não usa cookies, credenciais armazenadas ou cache do sistema e bloqueia a rede local. A navegação usa dados de site não persistentes. Conteúdo remoto em murais importados exige consentimento. |

A resposta proposta se baseia no que o desenvolvedor e seus parceiros recebem. Serviços da Apple processam
suas próprias solicitações. Os sites acessados por links adicionados pelas pessoas recebem pedidos de prévia ou
de navegação. O desenvolvedor não recebe esses dados. Consulte a orientação oficial para tráfego da web aberta.
[App privacy details on the App Store](https://developer.apple.com/app-store/app-privacy-details/).

**Compra do apoio, reavaliada em 24/12/2026: a resposta não muda.** O app lê a compra só no Mac e não a envia. Pela página da Apple,
dado processado só no aparelho não é “coletado”, e o desenvolvedor não declara o que a própria Apple coleta. Se algum servidor
ou serviço passar a receber as transações, declare “Purchase History”.

**Busca de livros restaurada à iTunes Search API.** O código envia por HTTPS o termo digitado (até 120 caracteres) e a região
da loja diretamente a `itunes.apple.com`, sem cookies, credenciais ou cache em disco. Open Library só é selecionada por uma opção
de depuração durante o desenvolvimento. Este registro descreve o fluxo observado e não reavalia a resposta proposta na loja.
O Buvard desenha as capas da busca e dos cartões sem baixar as imagens das editoras.

**OCR local em imagens, Texto ao Vivo e Quick Look, avaliados em 30/12/2026: a resposta não muda.** Todo o processamento via
`Vision`, `VisionKit` e extensões Quick Look ocorre exclusivamente no dispositivo, sem conexão de rede, gravando apenas o cache
local em `Caches/Mural/ImageText/v1`.

**StretchText 1.1.0.** A inspeção estática das fontes dos produtos StretchText e StretchTextUI na revisão
`e869bab65c434915944c82939f400fd337852c0b` não encontrou coleta, envio de dados nem telemetria próprios.
**SwiftMath 1.8.1.** A inspeção estática das fontes na revisão `404bdc709e43d0940e27969db0d98adc6ff39c4b` (licença MIT) confirmou renderização 100% local via CoreText/CoreGraphics, sem rede, telemetria ou `UserDefaults`.
**A CONFERIR** no relatório de privacidade da build final.

## English (U.S.)

**Proposed answer** in App Store Connect › Buvard › App Privacy › Get Started: **“No, we do not collect data from this app”**.
The store disclosure will read **Data Not Collected**. The policies are at `https://buvard.pages.dev/privacidade/`,
`https://buvard.pages.dev/en/privacy/`, `https://buvard.pages.dev/es/privacidad/`, `https://buvard.pages.dev/de/datenschutz/` and
`https://buvard.pages.dev/fr/confidentialite/`. Leave the optional User Privacy Choices URL field blank.

Buvard uses no separate account, developer server, advertising, tracking or telemetry. The main app and its
editor declare zero collected data types and no tracking in their privacy manifests.

| Data and flows | How the app handles it |
|---|---|
| Board content | Boards stay on the Mac. Users can save a .buvard file or send a copy through the macOS share menu. The file can include notes, contacts, reminders, remote addresses, selected places, and original photo and video metadata such as location. |
| Location and searches | Weather receives the selected place’s coordinates (the city list stays on the Mac). Maps and Apple Music receive the terms or data needed for their features. Normal book search sends the typed term and store region to Apple’s iTunes Search API. Buvard does not request the Mac’s location. |
| Permissions | EventKit reads Calendar events and lets users complete reminders. The photo picker supplies selected items. Pasted contacts and vCard files are read locally. The Shortcuts app supplies its list after authorization. |
| Store and optional support | Buvard is free. The only in-app purchase is an optional one-time contribution that unlocks no features. Apple processes the payment, and the app receives no name, email or card details. Buvard reads that purchase on the Mac through StoreKit only to show the badge. It neither saves nor sends it. “Restore Purchases” may ask you to authenticate with Apple. At launch, it checks the installation using AppTransaction. The original version and acquisition date stay in memory only. If a problem occurs, you can retry in Settings. Apple may ask you to authenticate. Your boards remain accessible. Ko-fi contributions exist only on the website, outside the app. Ko-fi and the payment provider handle those payments and may share your name, email, message and contribution details with the developer to manage contributions and meet legal obligations. |
| Editor | The helper saves its draft locally. The App Group stores appearance preferences, the launch signal and draft transfers. The user chooses where to export Markdown and image copies. Images may contain location and other metadata. |
| Support | Cloudflare Pages hosts this website and receives your IP address and the requested URL to deliver pages. ACM forwards support emails to the developer’s Proton Mail inbox. The developer keeps messages and attachments for as long as needed to handle the request or meet legal obligations. |
| Spotlight | The index receives board names and internal identifiers. It excludes card content. |
| Image text and Quick Look | On-device text recognition in board images for search (Vision) and Live Text with subject lifting (VisionKit) run strictly locally on the Mac with no network access. Extracted search text is stored only in a local cache at `Caches/Mural/ImageText/v1` and is excluded from Spotlight and exported copies. Quick Look extensions render `.buvard` thumbnails and previews in Finder locally with no network access. |
| Link previews and browsing | Destination websites can receive the IP and requested address. Buvard’s requests can also include up to five preferred languages and the system’s default identification. The preview session uses no cookies, stored credentials or system cache and blocks the local network. Browsing uses non-persistent website data. Remote content on imported boards requires consent. |

The proposed answer is based on what the developer and its partners receive. Apple services process their own
requests. Sites reached from links people add receive preview or browsing requests. The developer does not receive
this data. See Apple’s guidance on open-web traffic.
[App privacy details on the App Store](https://developer.apple.com/app-store/app-privacy-details/).

**Supporter purchase, reassessed on December 24, 2026: the answer does not change.** The app reads the purchase only on the Mac and
never sends it. Per Apple’s page, data processed only on device is not “collected”, and developers do not disclose data collected by
Apple. If a server or service ever receives the transactions, declare “Purchase History”.

**Book search restored to Apple’s iTunes Search API.** The code sends the typed query (up to 120 characters) and store region over
HTTPS directly to `itunes.apple.com`, without cookies, credentials or a disk cache. Open Library is selected only by a development
debug option. This records the observed request flow and does not reassess the proposed store answer.
Buvard draws its own covers for search results and cards. It does not download publisher artwork.

**On-device image OCR, Live Text and Quick Look, assessed on December 30, 2026: the answer does not change.** All `Vision`, `VisionKit`
and Quick Look processing runs exclusively on device without network access, storing only a local cache at `Caches/Mural/ImageText/v1`.

**StretchText 1.1.0.** Static inspection of StretchText and StretchTextUI sources at revision
`e869bab65c434915944c82939f400fd337852c0b` found no data collection, transmission or telemetry in those products.
**SwiftMath 1.8.1.** Static inspection of sources at revision `404bdc709e43d0940e27969db0d98adc6ff39c4b` (MIT license) confirmed 100% local rendering via CoreText/CoreGraphics, with no networking, telemetry or `UserDefaults` access.
**TO VERIFY** in the final build’s privacy report.

## Español (España)

**Respuesta propuesta** en App Store Connect › Buvard › Privacidad de la app › Empezar: **«No, no recopilamos datos de esta app»**.
En la ficha de la tienda figurará **No se recopilan datos**. Las políticas están en `https://buvard.pages.dev/privacidade/`,
`https://buvard.pages.dev/en/privacy/`, `https://buvard.pages.dev/es/privacidad/`, `https://buvard.pages.dev/de/datenschutz/` y
`https://buvard.pages.dev/fr/confidentialite/`. Deja en blanco el campo opcional de la URL de las opciones de privacidad del usuario.

Buvard no utiliza una cuenta propia, un servidor del desarrollador, publicidad, seguimiento ni telemetría. Los manifiestos de privacidad de la app principal y de su editor declaran que no se recopila ningún tipo de dato y que no se realiza seguimiento.

| Datos y flujos | Cómo los gestiona la app |
|---|---|
| Contenido de los tableros | Los tableros permanecen en el Mac. Puedes guardar un archivo .buvard o enviar una copia mediante el menú Compartir de macOS. El archivo puede incluir notas, contactos, recordatorios, direcciones remotas, lugares seleccionados y metadatos originales de fotos y vídeos, como la ubicación. |
| Ubicación y búsquedas | Tiempo recibe las coordenadas del lugar seleccionado (la lista de ciudades está en la app). Mapas y Apple Music reciben los términos o datos necesarios para sus funciones. La búsqueda normal de libros envía el término escrito y la región de la tienda a la iTunes Search API de Apple. Buvard no solicita la ubicación del Mac. |
| Permisos | EventKit lee los eventos de Calendario y permite marcar recordatorios como completados. El selector de fotos proporciona los elementos seleccionados. Los contactos pegados y los archivos vCard se leen localmente. Atajos proporciona la lista de atajos una vez concedido el permiso. |
| App Store y aportaciones voluntarias | Buvard es gratis. La única compra dentro de la app es un apoyo opcional de pago único que no desbloquea funciones. Apple procesa el pago y la app no recibe tu nombre, tu correo electrónico ni los datos de la tarjeta. Buvard lee esa compra en el Mac mediante StoreKit solo para mostrar la insignia. No la guarda ni la envía. «Restaurar compras» puede pedirte que te autentiques con Apple. Al abrirse, verifica la instalación mediante AppTransaction. Solo conserva en memoria la versión y la fecha de adquisición originales. Si hay algún problema, puedes repetir la verificación en Ajustes. Apple puede pedirte que te autentiques. Tus tableros siguen disponibles. Las aportaciones por Ko-fi solo existen en el sitio web, fuera de la app. Ko-fi y el proveedor de pagos procesan esos pagos y pueden compartir tu nombre, correo electrónico, mensaje y datos de la aportación con el desarrollador para gestionar las aportaciones y cumplir obligaciones legales. |
| Editor | La app auxiliar guarda el borrador localmente. El grupo de apps almacena las preferencias de aspecto, la señal de inicio y las transferencias de borradores. Puedes elegir dónde exportar las copias en Markdown y las copias de las imágenes. Las imágenes pueden contener la ubicación y otros metadatos. |
| Asistencia | El sitio se aloja en Cloudflare Pages, que recibe tu dirección IP y la URL solicitada para servir las páginas. ACM reenvía los correos de asistencia al buzón del desarrollador en Proton Mail. El desarrollador conserva los mensajes y archivos adjuntos mientras sean necesarios para atender la solicitud o cumplir obligaciones legales. |
| Spotlight | El índice recibe los nombres de los tableros y sus identificadores internos. Excluye el contenido de las tarjetas. |
| Texto en imágenes y Vista Rápida | El reconocimiento de texto en imágenes para la búsqueda (Vision) y Texto en vivo con recorte de sujetos (VisionKit) se ejecutan localmente en el Mac, sin acceso a la red. El texto extraído para buscar se guarda solo en la caché local `Caches/Mural/ImageText/v1` y queda fuera de Spotlight y de las copias exportadas. Las extensiones de Vista Rápida generan miniaturas y vistas previas de `.buvard` en el Finder de forma local, sin red. |
| Vistas previas de enlaces y navegación | Los sitios web de destino pueden recibir la dirección IP y la URL solicitada. Las solicitudes de Buvard también pueden incluir hasta cinco idiomas preferidos y la identificación predeterminada del sistema. La sesión de vista previa no utiliza cookies, credenciales guardadas ni la caché del sistema y bloquea el acceso a la red local. La navegación utiliza datos de sitios web no persistentes. El contenido remoto de los tableros importados requiere consentimiento. |

La respuesta propuesta se basa en los datos que reciben el desarrollador y sus colaboradores. Los servicios de Apple procesan sus propias solicitudes. Los sitios a los que apuntan los enlaces que añaden los usuarios reciben solicitudes de vista previa o navegación. El desarrollador no recibe esos datos. Consulta la documentación de Apple sobre el tráfico de la web abierta.
[Información sobre la privacidad de las apps en el App Store](https://developer.apple.com/app-store/app-privacy-details/).

**Compra de apoyo, reevaluada el 24 de diciembre de 2026: la respuesta no cambia.** La app lee la compra solo en el Mac y no la envía.
Según la página de Apple, los datos procesados solo en el dispositivo no se «recopilan» y el desarrollador no declara los que recopila
Apple. Si algún servidor o servicio llega a recibir las transacciones, declara «Purchase History».

**Búsqueda de libros restaurada a la iTunes Search API de Apple.** El código envía por HTTPS el término escrito (hasta 120 caracteres)
y la región de la tienda directamente a `itunes.apple.com`, sin cookies, credenciales ni caché en disco. Open Library solo se selecciona
mediante una opción de depuración durante el desarrollo. Esta nota describe el flujo observado y no reevalúa la respuesta propuesta en la tienda.
Buvard dibuja las portadas de la búsqueda y de las tarjetas sin descargar las imágenes de las editoriales.

**OCR local en imágenes, Texto en vivo y Vista Rápida, evaluados el 30 de diciembre de 2026: la respuesta no cambia.** Todo el
procesamiento con `Vision`, `VisionKit` y las extensiones de Vista Rápida ocurre únicamente en el dispositivo, sin acceso a la red,
guardando solo la caché local en `Caches/Mural/ImageText/v1`.

**StretchText 1.1.0.** La revisión estática del código fuente de StretchText y StretchTextUI en la revisión
`e869bab65c434915944c82939f400fd337852c0b` no detectó recopilación ni transmisión de datos ni telemetría en estos productos.
**SwiftMath 1.8.1.** La revisión estática del código en la revisión `404bdc709e43d0940e27969db0d98adc6ff39c4b` (licencia MIT) confirmó renderizado 100 % local mediante CoreText/CoreGraphics, sin red, telemetría ni `UserDefaults`.
**PENDIENTE DE VERIFICAR** en el informe de privacidad de la compilación final.

## Deutsch (Deutschland)

**Vorgeschlagene Antwort** unter App Store Connect › Buvard › App Privacy › Get Started: **„No, we do not collect data from this app“**.
Im App Store erscheint der Hinweis **Keine Daten erfasst**. Die Datenschutzerklärungen findest du unter `https://buvard.pages.dev/privacidade/`,
`https://buvard.pages.dev/en/privacy/`, `https://buvard.pages.dev/es/privacidad/`, `https://buvard.pages.dev/de/datenschutz/` und
`https://buvard.pages.dev/fr/confidentialite/`. Das optionale Feld User Privacy Choices URL bleibt leer.

Buvard benötigt weder ein eigenes Konto noch einen Server des Entwicklers. Die App enthält keine Werbung, kein Tracking
und keine Telemetrie. Buvard und der Editor geben in ihren Datenschutzmanifesten an, dass sie keine Datentypen erfassen und kein Tracking einsetzen.

| Daten und Vorgänge | Verarbeitung in der App |
|---|---|
| Boardinhalte | Deine Boards bleiben auf deinem Mac. Du kannst eine .buvard-Datei speichern oder eine Kopie über das Teilen-Menü von macOS senden. Diese Datei kann Notizen, Kontakte, Erinnerungen, externe Adressen, ausgewählte Orte und die ursprünglichen Metadaten von Fotos und Videos enthalten, darunter Standortdaten. |
| Standort und Suche | Wetter erhält die Koordinaten des ausgewählten Orts (die Städteliste liegt lokal in der App). Karten und Apple Music erhalten die Suchbegriffe oder Daten, die sie benötigen. Die normale Büchersuche sendet den eingegebenen Begriff und die Store-Region an Apples iTunes Search API. Buvard fragt den Standort des Macs nicht ab. |
| Berechtigungen | Über EventKit liest Buvard Kalenderereignisse und lässt dich Erinnerungen als erledigt markieren. Die Fotoauswahl stellt die ausgewählten Medien bereit. Eingefügte Kontakte und vCard-Dateien werden lokal gelesen. Die App „Kurzbefehle“ stellt ihre Liste erst nach deiner Freigabe bereit. |
| App Store und freiwillige Unterstützung | Buvard ist kostenlos. Der einzige In-App-Kauf ist eine freiwillige, einmalige Unterstützung, die keine Funktionen freischaltet. Apple wickelt die Zahlung ab. Die App erhält weder deinen Namen noch deine E-Mail-Adresse oder Kartendaten. Buvard liest diesen Kauf auf dem Mac über StoreKit nur, um das Abzeichen anzuzeigen. Er wird weder gespeichert noch gesendet. „Käufe wiederherstellen“ kann eine Anmeldung bei Apple verlangen. Beim Start prüft die App die Installation mit AppTransaction. Die ursprüngliche Version und das Erwerbsdatum bleiben nur im Arbeitsspeicher. Bei Problemen kannst du die Prüfung in den Einstellungen wiederholen. Apple kann eine Anmeldung verlangen. Deine Boards bleiben zugänglich. Beiträge über Ko-fi gibt es nur auf der Website, außerhalb der App. Ko-fi und der Zahlungsdienstleister wickeln diese Zahlungen ab und können dem Entwickler deinen Namen, deine E-Mail-Adresse, deine Nachricht und die Angaben zu deinem Beitrag mitteilen, um Beiträge zu verwalten und gesetzliche Pflichten zu erfüllen. |
| Editor | Die Hilfs-App speichert den Entwurf lokal. In der App-Gruppe (App Group) liegen die Darstellungseinstellungen, das Startsignal und die zur Übergabe bereitgestellten Entwürfe. Du wählst aus, wohin du Markdown-Dateien und Bildkopien exportierst. Bilder können Standortdaten und weitere Metadaten enthalten. |
| Support | Cloudflare Pages hostet diese Website und erhält deine IP-Adresse und die angeforderte URL zur Auslieferung der Seiten. ACM leitet Supportanfragen an das Proton-Mail-Postfach des Entwicklers weiter. Der Entwickler bewahrt Nachrichten und Anhänge so lange auf, wie es für die Bearbeitung der Anfrage oder zur Erfüllung gesetzlicher Pflichten erforderlich ist. |
| Spotlight | Der Index enthält Boardnamen und interne Kennungen. Karteninhalte werden nicht indiziert. |
| Bildtext und Quick Look | Die Texterkennung in Bildern für die Suche (Vision) und Live Text mit Motivfreistellung (VisionKit) laufen vollständig lokal auf dem Mac ohne Netzwerkzugriff. Erkannter Suchtext liegt ausschließlich im lokalen Cache unter `Caches/Mural/ImageText/v1` und gelangt weder in Spotlight noch in exportierte Kopien. Die Quick-Look-Erweiterungen erzeugen Miniaturansichten und Vorschauen für `.buvard`-Dateien im Finder lokal ohne Netzwerkzugriff. |
| Linkvorschauen und Surfen | Zielwebsites können die IP-Adresse und die angeforderte Adresse erhalten. Anfragen von Buvard können außerdem bis zu fünf bevorzugte Sprachen und die Standardkennung des Systems enthalten. Die Sitzung für Linkvorschauen verwendet weder Cookies noch gespeicherte Anmeldedaten oder den Systemcache und blockiert Zugriffe auf das lokale Netzwerk. Beim Surfen werden Websitedaten nicht dauerhaft gespeichert. Externe Inhalte in importierten Boards werden erst nach deiner Zustimmung geladen. |

Die vorgeschlagene Antwort richtet sich danach, welche Daten der Entwickler und seine Partner erhalten. Apple-Dienste
verarbeiten die an sie gerichteten Anfragen. Websites, die du über hinzugefügte Links aufrufst, erhalten Anfragen für die
Vorschau oder zum Aufrufen der Seite. Der Entwickler erhält diese Daten nicht. Apple erläutert, wie Datenverkehr beim freien Surfen im Web zu behandeln ist.
[Datenschutzangaben für Apps im App Store](https://developer.apple.com/app-store/app-privacy-details/).

**Unterstützungskauf, am 24. Dezember 2026 neu bewertet: Die Antwort bleibt gleich.** Die App liest den Kauf nur auf dem Mac und
sendet ihn nicht. Laut der Apple-Seite gelten nur auf dem Gerät verarbeitete Daten nicht als „erfasst“, und Entwickler geben nicht an,
was Apple selbst erfasst. Sobald ein Server oder Dienst die Transaktionen erhält, ist „Purchase History“ anzugeben.

**Büchersuche wieder über Apples iTunes Search API.** Der Code sendet den eingegebenen Suchbegriff (bis zu 120 Zeichen) und die
Store-Region über HTTPS direkt an `itunes.apple.com`, ohne Cookies, Zugangsdaten oder Festplatten-Cache. Open Library wird nur während
der Entwicklung über eine Debug-Option ausgewählt. Dieser Eintrag beschreibt den beobachteten Ablauf und bewertet die vorgeschlagene Store-Antwort nicht neu.
Buvard zeichnet die Cover in der Suche und auf Karten selbst und lädt keine Verlagscover herunter.

**Lokale Bild-Texterkennung, Live Text und Quick Look, am 30. Dezember 2026 bewertet: Die Antwort bleibt gleich.** Die gesamte
Verarbeitung über `Vision`, `VisionKit` und Quick Look erfolgt ausschließlich auf dem Gerät ohne Netzwerkzugriff und legt nur einen
lokalen Cache unter `Caches/Mural/ImageText/v1` an.

**StretchText 1.1.0.** Bei der statischen Prüfung des Quellcodes von StretchText und StretchTextUI in der Revision
`e869bab65c434915944c82939f400fd337852c0b` wurden keine Datenerfassung, Datenübertragung oder Telemetrie in diesen Produkten festgestellt.
**SwiftMath 1.8.1.** Die statische Prüfung des Quellcodes in Revision `404bdc709e43d0940e27969db0d98adc6ff39c4b` (MIT-Lizenz) bestätigte rein lokales Rendern über CoreText/CoreGraphics ohne Netzwerkzugriff, Telemetrie oder `UserDefaults`.
**NOCH ZU PRÜFEN** im Datenschutzbericht des finalen Builds.

## Français (France)

Dans App Store Connect › Buvard › App Privacy › Get Started, sélectionner la **réponse proposée** **« No, we do not collect data from this app »**.
La fiche de l’App Store indiquera **Données non collectées**. Les politiques de confidentialité sont disponibles aux adresses
`https://buvard.pages.dev/privacidade/`, `https://buvard.pages.dev/en/privacy/`, `https://buvard.pages.dev/es/privacidad/`,
`https://buvard.pages.dev/de/datenschutz/` et `https://buvard.pages.dev/fr/confidentialite/`.
Laisser vide le champ facultatif User Privacy Choices URL.

Buvard n’utilise ni compte propre, ni serveur du développeur, ni publicité, ni suivi, ni télémétrie. Les manifestes de confidentialité de l’app principale et de son éditeur ne déclarent aucun type de données collectées ni aucun suivi.

| Données et flux | Traitement par l’app |
|---|---|
| Contenu des tableaux | Les tableaux restent sur le Mac. Vous pouvez enregistrer un fichier .buvard ou envoyer une copie via le menu de partage de macOS. Le fichier peut contenir des notes, des contacts, des rappels, des adresses distantes, des lieux sélectionnés et les métadonnées d’origine des photos et des vidéos, notamment leur localisation. |
| Localisation et recherches | Météo reçoit les coordonnées du lieu sélectionné (la liste des villes est locale dans l’app). Plans et Apple Music reçoivent les termes ou données nécessaires à leurs fonctions. La recherche normale de livres envoie le terme saisi et la région de la boutique à l’API iTunes Search d’Apple. Buvard ne demande pas la localisation du Mac. |
| Autorisations | EventKit lit les événements de Calendrier et permet de marquer des rappels comme terminés. Le sélecteur de photos fournit les éléments sélectionnés. Les contacts collés et les fichiers vCard sont lus localement. L’app Raccourcis fournit la liste des raccourcis après autorisation. |
| App Store et soutien facultatif | Buvard est gratuit. Le seul achat intégré est un soutien facultatif, payé une seule fois, qui ne débloque aucune fonctionnalité. Apple traite le paiement et l’app ne reçoit ni votre nom, ni votre adresse e-mail, ni les données de votre carte. Buvard lit cet achat sur le Mac via StoreKit uniquement pour afficher le badge. Il ne l’enregistre pas et ne l’envoie pas. « Restaurer les achats » peut vous demander de vous authentifier auprès d’Apple. Au lancement, l’app vérifie l’installation avec AppTransaction. La version d’origine et la date d’acquisition restent uniquement en mémoire. En cas de problème, vous pouvez relancer la vérification dans Réglages. Apple peut vous demander de vous authentifier. Vos tableaux restent accessibles. Les contributions via Ko-fi n’existent que sur le site web, en dehors de l’app. Ko-fi et le prestataire de paiement traitent ces paiements et peuvent communiquer au développeur votre nom, votre adresse e-mail, votre message et les détails de votre contribution pour gérer les contributions et respecter ses obligations légales. |
| Éditeur | L’app auxiliaire enregistre son brouillon localement. L’App Group contient les préférences d’apparence, le signal d’ouverture et les données de transfert des brouillons. Vous choisissez l’emplacement d’exportation du fichier Markdown et des copies des images. Les images peuvent contenir des données de localisation et d’autres métadonnées. |
| Site et assistance | Cloudflare Pages héberge ce site et reçoit votre adresse IP et l’URL demandée pour servir les pages. ACM transfère les e-mails d’assistance vers la boîte Proton Mail du développeur. Le développeur conserve les messages et les pièces jointes aussi longtemps que nécessaire pour traiter la demande ou respecter ses obligations légales. |
| Spotlight | L’index reçoit les noms des tableaux et les identifiants internes. Le contenu des cartes n’est pas indexé. |
| Texte des images et Coup d’œil | La reconnaissance de texte dans les images pour la recherche (Vision) et Texte en direct avec détourage de sujet (VisionKit) s’exécutent entièrement en local sur le Mac, sans accès réseau. Le texte extrait pour la recherche reste uniquement dans un cache local sous `Caches/Mural/ImageText/v1`, hors de Spotlight et des copies exportées. Les extensions Coup d’œil génèrent les vignettes et aperçus des fichiers `.buvard` dans le Finder en local, sans réseau. |
| Aperçus de liens et navigation | Les sites de destination peuvent recevoir l’adresse IP et l’adresse demandée. Les requêtes de Buvard peuvent également inclure jusqu’à cinq langues préférées et l’identifiant par défaut du système. La session d’aperçu n’utilise ni cookies, ni identifiants enregistrés, ni cache système et bloque l’accès au réseau local. La navigation utilise des données de sites web non persistantes. Le chargement du contenu distant des tableaux importés nécessite votre accord. |

La réponse proposée se fonde sur les données que reçoivent le développeur et ses partenaires. Les services d’Apple traitent leurs propres requêtes. Les sites ouverts à partir des liens ajoutés par les utilisateurs reçoivent des requêtes d’aperçu ou de navigation. Le développeur ne reçoit pas ces données. Consultez les indications d’Apple sur le trafic du web ouvert. [Informations sur la confidentialité des apps dans l’App Store](https://developer.apple.com/app-store/app-privacy-details/).

**Achat de soutien, réévalué le 24 décembre 2026 : la réponse ne change pas.** L’app lit l’achat uniquement sur le Mac et ne l’envoie pas.
Selon la page d’Apple, les données traitées uniquement sur l’appareil ne sont pas « collectées » et le développeur ne déclare pas
celles que collecte Apple. Si un serveur ou un service reçoit un jour les transactions, déclarer « Purchase History ».

**Recherche de livres rétablie sur l’API iTunes Search d’Apple.** Le code envoie par HTTPS le terme saisi (jusqu’à 120 caractères) et
la région de la boutique directement à `itunes.apple.com`, sans cookies, identifiants ni cache sur disque. Open Library n’est sélectionnée
que par une option de débogage pendant le développement. Cette note décrit le flux observé et ne réévalue pas la réponse proposée dans la boutique.
Buvard dessine les couvertures des résultats et des cartes sans télécharger les images des éditeurs.

**Reconnaissance de texte locale, Texte en direct et Coup d’œil, évalués le 30 décembre 2026 : la réponse ne change pas.** Tous les
traitements `Vision`, `VisionKit` et Coup d’œil ont lieu exclusivement sur l’appareil sans accès réseau, avec un cache purement local
dans `Caches/Mural/ImageText/v1`.

**StretchText 1.1.0.** L’inspection statique du code source de StretchText et StretchTextUI à la révision
`e869bab65c434915944c82939f400fd337852c0b` n’a révélé aucune collecte ou transmission de données ni aucune télémétrie dans ces produits.
**SwiftMath 1.8.1.** L’inspection statique du code source à la révision `404bdc709e43d0940e27969db0d98adc6ff39c4b` (licence MIT) a confirmé un rendu 100 % local via CoreText/CoreGraphics, sans accès réseau, télémétrie ni `UserDefaults`.
**À VÉRIFIER** dans le rapport de confidentialité de la version finale.
