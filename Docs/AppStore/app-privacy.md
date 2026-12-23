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
| Conteúdo de murais | Os murais ficam no Mac. A pessoa pode salvar um arquivo .mural ou enviar uma cópia pelo menu de compartilhamento do macOS. O arquivo pode conter notas, contatos, lembretes, endereços remotos, lugares escolhidos e metadados originais de fotos e vídeos, incluindo localização. |
| Localização e buscas | O Tempo recebe as coordenadas do lugar escolhido. Mapas, busca de livros e Apple Music recebem os termos ou dados necessários para suas funções. O Buvard dispensa acesso à localização do Mac. |
| Permissões | EventKit lê os eventos do Calendário e permite marcar lembretes como concluídos. O seletor de fotos entrega os itens escolhidos. Contatos colados e arquivos vCard são lidos localmente. O app Atalhos só fornece a lista de atalhos após autorização. |
| Loja e apoio opcional | O Buvard é gratuito e não oferece compras internas. Ao abrir, verifica a instalação com AppTransaction. A versão e a data de aquisição originais ficam apenas na memória. Em caso de problema, você pode repetir a verificação nos Ajustes e a Apple pode pedir autenticação. Seus murais continuam acessíveis. Quando o apoio está habilitado, o Buvard consulta a loja da App Store pelo Storefront sem gravar o país. Só na loja dos EUA os Ajustes podem exibir um link opcional para o Ko-fi. O link abre no navegador sem enviar dados dos murais. O Ko-fi e o processador tratam o pagamento fora do app e podem compartilhar com o desenvolvedor o nome, o e-mail, a mensagem e os dados da contribuição para administrar o apoio e cumprir obrigações legais. |
| Editor | O auxiliar guarda o rascunho localmente. O App Group contém preferências de aparência, o sinal de abertura e transferências de rascunhos. A pessoa escolhe onde salvar o Markdown e as cópias das imagens. As imagens podem incluir localização e outros metadados. |
| Suporte | O site usa Cloudflare Pages, que recebe o IP e o endereço solicitado para entregar as páginas. As mensagens de suporte são encaminhadas ao desenvolvedor pelo serviço de e-mail da ACM e recebidas no Proton Mail. O desenvolvedor conserva a conversa e os anexos enquanto forem necessários para atender ao pedido ou cumprir obrigações legais. |
| Spotlight | O índice recebe nomes de murais e identificadores internos. O conteúdo dos cartões fica fora do índice. |
| Prévias de links e navegação | Sites de destino podem receber o IP e o endereço solicitado. Na busca do Buvard, podem receber também até cinco idiomas preferidos e a identificação padrão do sistema. A sessão de prévia não usa cookies, credenciais armazenadas ou cache do sistema e bloqueia a rede local. A navegação usa dados de site não persistentes. Conteúdo remoto em murais importados exige consentimento. |

A resposta proposta se baseia no que o desenvolvedor e seus parceiros recebem. Serviços da Apple processam
suas próprias solicitações. Os sites acessados por links adicionados pelas pessoas recebem pedidos de prévia ou
de navegação. O desenvolvedor não recebe esses dados. Consulte a orientação oficial para tráfego da web aberta.
[App privacy details on the App Store](https://developer.apple.com/app-store/app-privacy-details/).

**StretchText 1.1.0.** A inspeção estática das fontes dos produtos StretchText e StretchTextUI na revisão
`e869bab65c434915944c82939f400fd337852c0b` não encontrou coleta, envio de dados nem telemetria próprios.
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
| Board content | Boards stay on the Mac. Users can save a .mural file or send a copy through the macOS share menu. The file can include notes, contacts, reminders, remote addresses, selected places, and original photo and video metadata such as location. |
| Location and searches | Weather receives the selected place’s coordinates. Maps, book search and Apple Music receive the terms or data needed for their features. Buvard does not request the Mac’s location. |
| Permissions | EventKit reads Calendar events and lets users complete reminders. The photo picker supplies selected items. Pasted contacts and vCard files are read locally. The Shortcuts app supplies its list after authorization. |
| Store and optional support | Buvard is free and has no in-app purchases. At launch, it checks the installation using AppTransaction. The original version and acquisition date stay in memory only. If a problem occurs, you can retry in Settings. Apple may ask you to authenticate. Your boards remain accessible. When contributions are enabled, Buvard checks the App Store storefront using Storefront without saving the country. Only the U.S. storefront can show an optional Ko-fi link in Settings. The link opens in your browser without sending board data. Ko-fi and the payment provider handle payments outside the app and may share your name, email, message and contribution details with the developer to manage contributions and meet legal obligations. |
| Editor | The helper saves its draft locally. The App Group stores appearance preferences, the launch signal and draft transfers. The user chooses where to export Markdown and image copies. Images may contain location and other metadata. |
| Support | Cloudflare Pages hosts this website and receives your IP address and the requested URL to deliver pages. ACM forwards support emails to the developer’s Proton Mail inbox. The developer keeps messages and attachments for as long as needed to handle the request or meet legal obligations. |
| Spotlight | The index receives board names and internal identifiers. It excludes card content. |
| Link previews and browsing | Destination websites can receive the IP and requested address. Buvard’s requests can also include up to five preferred languages and the system’s default identification. The preview session uses no cookies, stored credentials or system cache and blocks the local network. Browsing uses non-persistent website data. Remote content on imported boards requires consent. |

The proposed answer is based on what the developer and its partners receive. Apple services process their own
requests. Sites reached from links people add receive preview or browsing requests. The developer does not receive
this data. See Apple’s guidance on open-web traffic.
[App privacy details on the App Store](https://developer.apple.com/app-store/app-privacy-details/).

**StretchText 1.1.0.** Static inspection of StretchText and StretchTextUI sources at revision
`e869bab65c434915944c82939f400fd337852c0b` found no data collection, transmission or telemetry in those products.
**TO VERIFY** in the final build’s privacy report.

## Español (España)

**Respuesta propuesta** en App Store Connect › Buvard › Privacidad de la app › Empezar: **«No, no recopilamos datos de esta app»**.
En la ficha de la tienda figurará **No se recopilan datos**. Las políticas están en `https://buvard.pages.dev/privacidade/`,
`https://buvard.pages.dev/en/privacy/`, `https://buvard.pages.dev/es/privacidad/`, `https://buvard.pages.dev/de/datenschutz/` y
`https://buvard.pages.dev/fr/confidentialite/`. Deja en blanco el campo opcional de la URL de las opciones de privacidad del usuario.

Buvard no utiliza una cuenta propia, un servidor del desarrollador, publicidad, seguimiento ni telemetría. Los manifiestos de privacidad de la app principal y de su editor declaran que no se recopila ningún tipo de dato y que no se realiza seguimiento.

| Datos y flujos | Cómo los gestiona la app |
|---|---|
| Contenido de los tableros | Los tableros permanecen en el Mac. Puedes guardar un archivo .mural o enviar una copia mediante el menú Compartir de macOS. El archivo puede incluir notas, contactos, recordatorios, direcciones remotas, lugares seleccionados y metadatos originales de fotos y vídeos, como la ubicación. |
| Ubicación y búsquedas | El servicio meteorológico recibe las coordenadas del lugar seleccionado. Mapas, el buscador de libros y Apple Music reciben los términos de búsqueda o los datos necesarios para sus funciones. Buvard no solicita la ubicación del Mac. |
| Permisos | EventKit lee los eventos de Calendario y permite marcar recordatorios como completados. El selector de fotos proporciona los elementos seleccionados. Los contactos pegados y los archivos vCard se leen localmente. Atajos proporciona la lista de atajos una vez concedido el permiso. |
| App Store y aportaciones voluntarias | Buvard es gratis y no ofrece compras integradas. Al abrirse, verifica la instalación mediante AppTransaction. Solo conserva en memoria la versión y la fecha de adquisición originales. Si hay algún problema, puedes repetir la verificación en Ajustes. Apple puede pedirte que te autentiques. Tus tableros siguen disponibles. Cuando las aportaciones están activadas, Buvard consulta la tienda del App Store mediante Storefront sin guardar el país. Solo en la tienda de EE. UU. puede aparecer un enlace opcional a Ko-fi en Ajustes. Se abre en el navegador sin enviar datos de los tableros. Ko-fi y el proveedor de pagos procesan los pagos fuera de la app y pueden compartir tu nombre, correo electrónico, mensaje y datos de la aportación con el desarrollador para gestionar las aportaciones y cumplir obligaciones legales. |
| Editor | La app auxiliar guarda el borrador localmente. El grupo de apps almacena las preferencias de aspecto, la señal de inicio y las transferencias de borradores. Puedes elegir dónde exportar las copias en Markdown y las copias de las imágenes. Las imágenes pueden contener la ubicación y otros metadatos. |
| Asistencia | El sitio se aloja en Cloudflare Pages, que recibe tu dirección IP y la URL solicitada para servir las páginas. ACM reenvía los correos de asistencia al buzón del desarrollador en Proton Mail. El desarrollador conserva los mensajes y archivos adjuntos mientras sean necesarios para atender la solicitud o cumplir obligaciones legales. |
| Spotlight | El índice recibe los nombres de los tableros y sus identificadores internos. Excluye el contenido de las tarjetas. |
| Vistas previas de enlaces y navegación | Los sitios web de destino pueden recibir la dirección IP y la URL solicitada. Las solicitudes de Buvard también pueden incluir hasta cinco idiomas preferidos y la identificación predeterminada del sistema. La sesión de vista previa no utiliza cookies, credenciales guardadas ni la caché del sistema y bloquea el acceso a la red local. La navegación utiliza datos de sitios web no persistentes. El contenido remoto de los tableros importados requiere consentimiento. |

La respuesta propuesta se basa en los datos que reciben el desarrollador y sus colaboradores. Los servicios de Apple procesan sus propias solicitudes. Los sitios a los que apuntan los enlaces que añaden los usuarios reciben solicitudes de vista previa o navegación. El desarrollador no recibe esos datos. Consulta la documentación de Apple sobre el tráfico de la web abierta.
[Información sobre la privacidad de las apps en el App Store](https://developer.apple.com/app-store/app-privacy-details/).

**StretchText 1.1.0.** La revisión estática del código fuente de StretchText y StretchTextUI en la revisión
`e869bab65c434915944c82939f400fd337852c0b` no detectó recopilación ni transmisión de datos ni telemetría en estos productos.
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
| Boardinhalte | Deine Boards bleiben auf deinem Mac. Du kannst eine .mural-Datei speichern oder eine Kopie über das Teilen-Menü von macOS senden. Diese Datei kann Notizen, Kontakte, Erinnerungen, externe Adressen, ausgewählte Orte und die ursprünglichen Metadaten von Fotos und Videos enthalten, darunter Standortdaten. |
| Standort und Suche | Die Wetterfunktion erhält die Koordinaten des ausgewählten Orts. Karten, die Büchersuche und Apple Music erhalten die Suchbegriffe oder Daten, die sie für ihre Funktionen benötigen. Buvard fragt den Standort des Macs nicht ab. |
| Berechtigungen | Über EventKit liest Buvard Kalenderereignisse und lässt dich Erinnerungen als erledigt markieren. Die Fotoauswahl stellt die ausgewählten Medien bereit. Eingefügte Kontakte und vCard-Dateien werden lokal gelesen. Die App „Kurzbefehle“ stellt ihre Liste erst nach deiner Freigabe bereit. |
| App Store und freiwillige Unterstützung | Buvard ist kostenlos und bietet keine In-App-Käufe an. Beim Start prüft die App die Installation mit AppTransaction. Die ursprüngliche Version und das Erwerbsdatum bleiben nur im Arbeitsspeicher. Bei Problemen kannst du die Prüfung in den Einstellungen wiederholen. Apple kann eine Anmeldung verlangen. Deine Boards bleiben zugänglich. Wenn die Unterstützung aktiviert ist, ermittelt Buvard über Storefront die Länderversion des App Store, ohne das Land zu speichern. Nur im US-Store kann in den Einstellungen ein optionaler Link zu Ko-fi erscheinen. Er öffnet sich im Browser, ohne Boarddaten zu senden. Ko-fi und der Zahlungsdienstleister wickeln die Zahlung außerhalb der App ab und können dem Entwickler deinen Namen, deine E-Mail-Adresse, deine Nachricht und die Angaben zu deinem Beitrag mitteilen, um Beiträge zu verwalten und gesetzliche Pflichten zu erfüllen. |
| Editor | Die Hilfs-App speichert den Entwurf lokal. In der App-Gruppe (App Group) liegen die Darstellungseinstellungen, das Startsignal und die zur Übergabe bereitgestellten Entwürfe. Du wählst aus, wohin du Markdown-Dateien und Bildkopien exportierst. Bilder können Standortdaten und weitere Metadaten enthalten. |
| Support | Cloudflare Pages hostet diese Website und erhält deine IP-Adresse und die angeforderte URL zur Auslieferung der Seiten. ACM leitet Supportanfragen an das Proton-Mail-Postfach des Entwicklers weiter. Der Entwickler bewahrt Nachrichten und Anhänge so lange auf, wie es für die Bearbeitung der Anfrage oder zur Erfüllung gesetzlicher Pflichten erforderlich ist. |
| Spotlight | Der Index enthält Boardnamen und interne Kennungen. Karteninhalte werden nicht indiziert. |
| Linkvorschauen und Surfen | Zielwebsites können die IP-Adresse und die angeforderte Adresse erhalten. Anfragen von Buvard können außerdem bis zu fünf bevorzugte Sprachen und die Standardkennung des Systems enthalten. Die Sitzung für Linkvorschauen verwendet weder Cookies noch gespeicherte Anmeldedaten oder den Systemcache und blockiert Zugriffe auf das lokale Netzwerk. Beim Surfen werden Websitedaten nicht dauerhaft gespeichert. Externe Inhalte in importierten Boards werden erst nach deiner Zustimmung geladen. |

Die vorgeschlagene Antwort richtet sich danach, welche Daten der Entwickler und seine Partner erhalten. Apple-Dienste
verarbeiten die an sie gerichteten Anfragen. Websites, die du über hinzugefügte Links aufrufst, erhalten Anfragen für die
Vorschau oder zum Aufrufen der Seite. Der Entwickler erhält diese Daten nicht. Apple erläutert, wie Datenverkehr beim freien Surfen im Web zu behandeln ist.
[Datenschutzangaben für Apps im App Store](https://developer.apple.com/app-store/app-privacy-details/).

**StretchText 1.1.0.** Bei der statischen Prüfung des Quellcodes von StretchText und StretchTextUI in der Revision
`e869bab65c434915944c82939f400fd337852c0b` wurden keine Datenerfassung, Datenübertragung oder Telemetrie in diesen Produkten festgestellt.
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
| Contenu des tableaux | Les tableaux restent sur le Mac. Vous pouvez enregistrer un fichier .mural ou envoyer une copie via le menu de partage de macOS. Le fichier peut contenir des notes, des contacts, des rappels, des adresses distantes, des lieux sélectionnés et les métadonnées d’origine des photos et des vidéos, notamment leur localisation. |
| Localisation et recherches | Météo reçoit les coordonnées du lieu sélectionné. Plans, la recherche de livres et Apple Music reçoivent les termes de recherche ou les données nécessaires à leurs fonctions. Buvard ne demande pas la localisation du Mac. |
| Autorisations | EventKit lit les événements de Calendrier et permet de marquer des rappels comme terminés. Le sélecteur de photos fournit les éléments sélectionnés. Les contacts collés et les fichiers vCard sont lus localement. L’app Raccourcis fournit la liste des raccourcis après autorisation. |
| App Store et soutien facultatif | Buvard est gratuit et ne propose aucun achat intégré. Au lancement, l’app vérifie l’installation avec AppTransaction. La version d’origine et la date d’acquisition restent uniquement en mémoire. En cas de problème, vous pouvez relancer la vérification dans Réglages. Apple peut vous demander de vous authentifier. Vos tableaux restent accessibles. Lorsque le soutien est activé, Buvard consulte la boutique de l’App Store via Storefront sans enregistrer le pays. Un lien facultatif vers Ko-fi peut apparaître dans Réglages uniquement pour la boutique américaine. Le lien s’ouvre dans votre navigateur sans transmettre de données des tableaux. Ko-fi et le prestataire de paiement traitent les paiements en dehors de l’app et peuvent communiquer au développeur votre nom, votre adresse e-mail, votre message et les détails de votre contribution pour gérer les contributions et respecter ses obligations légales. |
| Éditeur | L’app auxiliaire enregistre son brouillon localement. L’App Group contient les préférences d’apparence, le signal d’ouverture et les données de transfert des brouillons. Vous choisissez l’emplacement d’exportation du fichier Markdown et des copies des images. Les images peuvent contenir des données de localisation et d’autres métadonnées. |
| Site et assistance | Cloudflare Pages héberge ce site et reçoit votre adresse IP et l’URL demandée pour servir les pages. ACM transfère les e-mails d’assistance vers la boîte Proton Mail du développeur. Le développeur conserve les messages et les pièces jointes aussi longtemps que nécessaire pour traiter la demande ou respecter ses obligations légales. |
| Spotlight | L’index reçoit les noms des tableaux et les identifiants internes. Le contenu des cartes n’est pas indexé. |
| Aperçus de liens et navigation | Les sites de destination peuvent recevoir l’adresse IP et l’adresse demandée. Les requêtes de Buvard peuvent également inclure jusqu’à cinq langues préférées et l’identifiant par défaut du système. La session d’aperçu n’utilise ni cookies, ni identifiants enregistrés, ni cache système et bloque l’accès au réseau local. La navigation utilise des données de sites web non persistantes. Le chargement du contenu distant des tableaux importés nécessite votre accord. |

La réponse proposée se fonde sur les données que reçoivent le développeur et ses partenaires. Les services d’Apple traitent leurs propres requêtes. Les sites ouverts à partir des liens ajoutés par les utilisateurs reçoivent des requêtes d’aperçu ou de navigation. Le développeur ne reçoit pas ces données. Consultez les indications d’Apple sur le trafic du web ouvert. [Informations sur la confidentialité des apps dans l’App Store](https://developer.apple.com/app-store/app-privacy-details/).

**StretchText 1.1.0.** L’inspection statique du code source de StretchText et StretchTextUI à la révision
`e869bab65c434915944c82939f400fd337852c0b` n’a révélé aucune collecte ou transmission de données ni aucune télémétrie dans ces produits.
**À VÉRIFIER** dans le rapport de confidentialité de la version finale.
