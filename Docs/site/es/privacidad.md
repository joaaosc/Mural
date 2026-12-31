---
title: Política de privacidad de Buvard
lang: es
permalink: /es/privacidad/
---

Esta política se aplica a la app Buvard para Mac y al Editor de Buvard, el editor de texto que viene incluido en ella.
Los nombres de los menús que aparecen a continuación se muestran en español. João Pedro Costa es el responsable. Puedes escribirle a
[joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## En resumen

- Buvard no envía tus tableros al desarrollador. Funciona sin servidor propio, cuenta de Buvard, publicidad,
  telemetría ni análisis de terceros.
- Tus tableros se quedan **en tu Mac**. Tú eliges dónde guardar o cómo enviar las copias que exportas.
- Para algunas funciones, la app se comunica con **servicios de Apple** (Tiempo, Mapas, Apple Music,
  App Store y Apple Books) y, cuando añades un enlace a un tablero, con **el sitio web
  del enlace y los destinos a los que lleva**. A continuación se
  describe qué se envía en cada caso.

## Dónde se guardan tus datos

- **En tu Mac**

  Los tableros, las tarjetas, las copias de los archivos que pegas o importas, las vistas previas de
  enlaces y las preferencias se guardan en la carpeta de la app, dentro del área protegida
  (sandbox) que macOS reserva para ella (`~/Library/Containers/com.joaocosta.Mural`). El Editor de Buvard tiene su propia
  carpeta (`~/Library/Containers/com.joaocosta.Mural.Editor`). Las apps comparten preferencias de aspecto, una señal temporal de inicio y los borradores enviados al
  tablero. Al iniciarse, eliminan los envíos pendientes de más de un día. El editor independiente guarda
  el borrador local para la próxima apertura.
- La exportación en Markdown guarda el texto en el destino elegido y las copias de las imágenes en una
  subcarpeta. Las imágenes pueden incluir la ubicación y otros metadatos. Revísalas antes de compartirlas.
- **Retención en tu Mac**

  La app guarda en el disco las vistas previas de enlaces. Las instantáneas de mapas, las previsiones meteorológicas
  y las carátulas de música se guardan solo en memoria, fuera del paquete del tablero. Las carátulas que guardaron
  versiones de prueba anteriores pueden seguir en el Mac hasta que elimines el tablero.
- **Copias exportadas**. Puedes guardar un archivo `.buvard` donde elijas o enviarlo mediante el menú de compartir
  de macOS. Si guardas la copia en iCloud Drive, Apple almacena el archivo en tu cuenta. Buvard no sube
  tableros a CloudKit, no sincroniza los cambios entre ordenadores Mac ni guarda copias de forma automática en
  iCloud Drive.
- **Referencias a archivos o carpetas del Mac**. Solo se abren en el Mac original. La copia exportada omite la
  ruta y el permiso de acceso al archivo original.
- **Spotlight**

  Buvard permite buscar en Spotlight los nombres de tus tableros en este Mac. El índice excluye el
  contenido de las tarjetas y los tableros recibidos de otras personas.

## Servicios de Apple que usa la app

Estas solicitudes van directamente de tu Mac a Apple. El desarrollador no las recibe. Se rigen por la
[Política de privacidad de Apple](https://www.apple.com/es/legal/privacy/).

- **Tiempo (WeatherKit)**

  Para mostrar la previsión en una tarjeta de Tiempo, la app envía las coordenadas (latitud y
  longitud) del lugar que elegiste en esa tarjeta. Buvard no pide acceso a la ubicación de tu Mac ni la usa. El logotipo del servicio se descarga de una dirección proporcionada por Apple.
- **Mapas (MapKit)**

  El texto que escribes para buscar un lugar, la solicitud de la imagen del mapa de una tarjeta de
  Mapas y, cuando pegas un enlace corto de Mapas, la consulta de ese enlace en `maps.apple.com`.
- Buvard usa **Apple Music (MusicKit)** para reproducir música, consultar el catálogo de álbumes, canciones y listas de
  reproducción y encontrar las listas de tu biblioteca que añadiste a un tablero. Esto usa tu cuenta de
  Apple Music, que gestiona macOS. Para reproducir música hace falta una suscripción a Apple Music. La app no guarda
  audio. Las carátulas y los nombres de los artistas permanecen solo en la memoria mientras la app está abierta: no se
  guardan en el Mac ni se incluyen cuando compartes un tablero. El Editor de Buvard no usa Apple Music.
- **Verificación de la compra y apoyo opcional (StoreKit)**

  Al abrirse, la app pregunta a la App Store si se compró esta copia. Un
  botón en Ajustes repite la verificación si hay algún problema y puede pedirte la contraseña. El resultado solo se usa
  para mostrar un aviso. Tus tableros siguen disponibles. Si decides realizar la contribución opcional al desarrollador
  (en Ajustes › General), la App Store procesa íntegramente la transacción
  mediante StoreKit, sin enviar datos personales ni historial de compras al desarrollador.

Si activaste en Ajustes del Sistema el envío de análisis a desarrolladores, Apple puede mostrar al desarrollador
informes de fallos y cifras de uso agregadas que no te identifican. Es una opción tuya y la gestiona Apple, no la app.

## Búsqueda de libros (Apple Books)

Cuando buscas un libro, el término que escribiste (hasta 120 caracteres) y el código de región de la tienda van
directamente de tu Mac a la iTunes Search API de Apple (`itunes.apple.com`). La búsqueda usa una conexión sin cookies,
credenciales ni caché en disco. Apple recibe la solicitud; el desarrollador no.
Para mostrar una portada, la app solicita la imagen a Apple (`mzstatic.com`). La tarjeta puede guardar la URL de la portada.
Buvard dibuja las portadas de la búsqueda y de las tarjetas sin descargar las imágenes de las editoriales.

## Exportación y envío de copias

Un archivo `.buvard` puede contener el texto de las tarjetas, notas, información de contactos y recordatorios,
archivos adjuntos y, en las tarjetas de enlace, la dirección, el título de la página y el nombre del sitio. Las imágenes
y los resúmenes de las vistas previas no se incluyen en la copia. Al guardar una copia, puedes elegir si quieres
incluir la ubicación de las fotos y los vídeos. Buvard prepara las copias que envías con el menú de compartir de
macOS sin esos metadatos de ubicación y conserva el original en tu Mac.

## Sitios web de terceros y páginas abiertas en la app

- **Vista previa de un enlace**

  Cuando aparece una tarjeta, Buvard puede solicitar la página, las imágenes y los iconos
  a los sitios web a los que apunta el enlace o la página. Los servidores reciben la dirección IP de tu conexión, la
  dirección solicitada, hasta cinco de los idiomas preferidos de tu Mac y la identificación de red estándar del sistema.
  Las solicitudes propias de Buvard no envían cookies ni credenciales guardadas y no usan la caché del sistema. Bloquean
  las direcciones de la red local, incluidos los redireccionamientos.
  «Actualizar vista previa», en el menú de la tarjeta, vuelve a solicitar la vista previa.
- **Página abierta dentro de la app**

  Cuando abres una tarjeta de enlace, la página se carga como en un navegador y el
  sitio ve lo mismo que vería en un navegador. Las cookies y los datos de los sitios web se guardan solo en memoria
  mientras la página está abierta y no se guardan en tu Mac.
- Lo que el sitio haga con estos datos depende de su propia política de privacidad.

**Los tableros importados de un archivo** no descargan de internet vistas previas, carátulas, previsiones
meteorológicas ni mapas hasta que lo permitas para ese tablero. Para retirar el permiso más tarde, abre el tablero y
elige Archivo › Información del tablero… › Bloquear contenido web. Si la app avisa de que el bloqueo solo dura hasta
cerrarla, repítelo para guardarlo.

## Permisos que solicita la app

macOS solo pregunta cuando usas la función. Después puedes cambiar cada permiso en Ajustes del Sistema › Privacidad y
seguridad.

- Con **acceso completo a Calendarios**, Buvard muestra en un tablero los eventos que eliges y vuelve a encontrarlos
  cuando cambian. Buvard lee los eventos sin modificarlos.
- Con **acceso completo a Recordatorios**, Buvard muestra los recordatorios que eliges y te permite cambiar su estado
  de completado desde la tarjeta. Si eliminas la tarjeta, el recordatorio no se elimina.
- El acceso a **Apple Music** permite reproducir y mostrar las canciones de los álbumes y las listas que añades a un
  tablero y encontrar las listas que vienen de tu biblioteca.
- La **automatización de la app Atajos** permite mostrar tus atajos (nombre, subtítulo, color y carpeta) para que
  puedas elegir uno para un tablero. La app nunca ejecuta, crea ni modifica un atajo mediante este acceso. El botón «Ejecutar» de una
  tarjeta pide a la app Atajos que lo ejecute, y solo en tus propios tableros que no se hayan importado.
- **Archivos y carpetas que eliges**

  La app solo abre o guarda lo que eliges en la ventana del sistema o arrastras a
  ella.
- **Fotos**

  Mediante el selector de fotos del sistema, que solo entrega a la app las fotos y los vídeos que eliges. La
  app no pide acceso a tu fototeca.
- La app **no solicita** acceso a la ubicación, los contactos, la cámara ni el micrófono. Para crear una tarjeta de
  contacto, pega un contacto o elige un archivo vCard.

## Cómo eliminar tus datos

- Para eliminar **un tablero**, elige Archivo › Eliminar tablero… o haz clic con el botón derecho en el tablero. Se envía a la Papelera de tu
  Mac. Vacía la Papelera para eliminarlo definitivamente.
- **Copias exportadas**. Elimina con el Finder las copias guardadas en tu Mac o en iCloud Drive. Eliminar un
  tablero de Buvard no elimina los archivos exportados, las copias enviadas ni las copias en iCloud Drive o los
  datos en CloudKit de versiones de prueba anteriores. Las copias antiguas pueden contener metadatos de ubicación
  de los archivos originales.
- **Todo lo del Mac**

  Elimina la app y las carpetas `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` y `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`.
  Eliminar solo la app no elimina estas carpetas.

Si escribes al soporte, el desarrollador recibe tu dirección de correo y el contenido que decidas compartir
para atender tu solicitud. Evita enviar datos personales innecesarios. Usa el contacto indicado abajo para
solicitar acceso, rectificación o eliminación de esos mensajes. Elimina por separado las copias exportadas y
revisa tus copias de seguridad.

## Menores

Buvard tiene una clasificación por edades propuesta de 16+ porque la app puede abrir páginas web de Internet abierta.
Buvard no está pensada para menores. El desarrollador no recopila datos personales mediante la app, tampoco de menores.

## Cambios en esta política

Si la app empieza a tratar los datos de otra manera, esta página se actualizará primero, con la nueva fecha al principio.

## Contacto

Si tienes preguntas sobre privacidad, escribe a [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Inicio](../) · [Soporte](../soporte/) · [Português (Brasil)](../../privacidade/) · [English](../../en/privacy/) · [Deutsch](../../de/datenschutz/) · [Français](../../fr/confidentialite/)
