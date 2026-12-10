---
title: Política de privacidad de Buvard
lang: es
permalink: /es/privacidad/
---

Vigente desde el 26 de noviembre de 2026.

Esta política se aplica a la app Buvard para Mac y al Editor de Buvard, el editor de texto que viene incluido en ella.
Los nombres de los menús que aparecen a continuación se muestran en español. João Pedro Costa es el responsable. Puedes escribirle a
[joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

## En resumen

- **El desarrollador no recopila ningún dato tuyo.** Buvard no tiene servidor propio, cuenta, inicio de sesión,
  anuncios, telemetría ni servicios de análisis de terceros. El desarrollador no tiene acceso a tus tableros.
- Tus tableros se quedan **en tu Mac** y, si usas iCloud, **en tu cuenta de iCloud**.
- Para algunas funciones, la app se comunica con **servicios de Apple** (Tiempo, Mapas, Apple Music, búsqueda de libros,
  iCloud, App Store) y, cuando añades un enlace a un tablero, con **el sitio web del enlace y los destinos a los que
  lleva**. A continuación se
  describe qué se envía en cada caso.

## Dónde se guardan tus datos

- **En tu Mac**

  Los tableros, las tarjetas, las copias de los archivos que pegas o importas, las vistas previas de
  enlaces, las carátulas de álbumes y las preferencias se guardan en la carpeta de la app, dentro del área protegida
  (sandbox) que macOS reserva para ella (`~/Library/Containers/com.joaocosta.Mural`). El Editor de Buvard tiene su propia
  carpeta (`~/Library/Containers/com.joaocosta.Mural.Editor`). Las dos apps comparten una carpeta solo para llevar un
  texto del editor a un tablero. Al iniciarse, la app elimina los restos que tienen más de un día.
- **Retención en tu Mac**

  La app guarda en el disco las vistas previas de enlaces y las carátulas de álbumes. Las
  instantáneas de mapas y las previsiones meteorológicas se guardan en memoria, fuera del paquete del tablero.
- **En tu iCloud (CloudKit)**

  Cuando empiezas a compartir un tablero, se carga en la base de datos privada de tu cuenta
  para que aparezca en tus otros Mac. Las personas que aceptan la invitación acceden a él mediante la base de datos
  compartida.
- **En tu iCloud Drive**

  Con «Guardar copias en iCloud Drive» activado en Buvard › Ajustes… › General, la carpeta
  Buvard contiene una copia `.mural` de cada uno de tus tableros, incluidos los que no compartiste. El ajuste está
  activado por defecto y puedes desactivarlo. No se copian los tableros que recibiste de otras personas.
- **Referencias a archivos o carpetas del Mac**

  Solo se abren en el Mac original. El uso compartido de CloudKit puede
  incluir la tarjeta, pero excluye la ruta y el permiso para acceder al archivo original.
- **Spotlight**

  Buvard permite buscar en Spotlight los nombres de tus tableros en este Mac. El índice excluye el
  contenido de las tarjetas y los tableros recibidos de otras personas.

iCloud e iCloud Drive son servicios de Apple en tu cuenta. El desarrollador no tiene acceso a ellos.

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
  audio. La carátula del álbum se descarga de una dirección que proporciona Apple, se guarda solo en tu Mac y no se
  incluye cuando compartes un tablero con otras personas. El Editor de Buvard solo usa la red para buscar en el
  catálogo de Apple Music.
- **Búsqueda de libros**

  Cuando buscas un libro, el término que escribiste (hasta 120 caracteres) y el país de la región
  de tu Mac se envían a la búsqueda de Apple (`itunes.apple.com`), sin cookies ni datos de tu cuenta.
- **iCloud y uso compartido (CloudKit)**

  Las personas a las que invites, o quienes tengan el enlace si activas el
  acceso mediante enlace, pueden ver el contenido del tablero y seguir sus cambios. Esto incluye notas, datos de
  contactos y recordatorios añadidos al tablero, y direcciones de imágenes remotas. Las vistas previas de enlaces y
  las carátulas de álbumes se quedan en el Mac. Las invitaciones nuevas permiten solo ver. Las invitaciones antiguas
  pueden seguir mostrando permiso de edición en iCloud, aunque esta versión de Buvard abre todos los tableros recibidos
  en modo de solo lectura.
- **Ubicación en fotos y vídeos**

  Antes de enviar fotos y vídeos mediante CloudKit, Buvard elimina la información de
  ubicación que detecta en sus metadatos y conserva el original en tu Mac. Si la eliminación falla, la app muestra un
  aviso y no sincroniza el archivo. La copia completa de iCloud Drive puede conservar la información de ubicación
  original.
- **Verificación de la compra (StoreKit)**

  Al abrirse, la app pregunta a la App Store si se compró esta copia. Un
  botón en Ajustes repite la verificación si hay algún problema y puede pedirte la contraseña. El resultado solo se usa
  para mostrar un aviso. Tus tableros siguen disponibles.

Si activaste en Ajustes del Sistema el envío de análisis a desarrolladores, Apple puede mostrar al desarrollador
informes de fallos y cifras de uso agregadas que no te identifican. Es una opción tuya y la gestiona Apple, no la app.

## Sitios web de terceros y páginas abiertas en la app

- **Vista previa de un enlace**

  Cuando aparece una tarjeta, Buvard puede solicitar la página, las imágenes y los iconos
  a los sitios web a los que apunta el enlace o la página. Los servidores reciben la dirección IP de tu conexión, la
  dirección solicitada, hasta cinco de los idiomas preferidos de tu Mac y la identificación de red estándar del sistema.
  Las solicitudes propias de Buvard no envían cookies ni credenciales guardadas y no usan la caché del sistema. Bloquean
  las direcciones de la red local, incluidos los redireccionamientos. Si falta el título, macOS puede hacer una solicitud
  de reserva sin cargar imágenes ni iconos. Esta solicitud puede seguir un redireccionamiento a la red local antes de
  comprobarlo. Buvard descarta el resultado si el destino final no es público. «Actualizar vista previa», en el menú de
  la tarjeta, vuelve a solicitar la vista previa.
- **Página abierta dentro de la app**

  Cuando abres una tarjeta de enlace, la página se carga como en un navegador y el
  sitio ve lo mismo que vería en un navegador. Las cookies y los datos de los sitios web se guardan solo en memoria
  mientras la página está abierta y no se guardan en tu Mac.
- Lo que el sitio haga con estos datos depende de su propia política de privacidad.

**Los tableros importados de un archivo o recibidos por invitación** no descargan de internet vistas previas,
carátulas, previsiones meteorológicas ni mapas hasta que lo permitas para ese tablero.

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
  Mac. Vacía la Papelera para eliminarlo definitivamente. Un tablero eliminado también se quita de iCloud (CloudKit). Si
  «Guardar copias en iCloud Drive» está activado e iCloud Drive está disponible, su copia en la carpeta Buvard de
  iCloud Drive también se mueve a la Papelera; si el ajuste está desactivado (o sin acceso a iCloud Drive), cualquier
  copia anterior sigue allí —incluidos los metadatos originales de ubicación— y debes eliminarla desde el Finder.
- **Dejar de compartir**

  En el panel Compartir, usa «Gestionar personas…» para quitar a las personas invitadas o
  desactivar el enlace público. «Quitar de iCloud…» detiene la sincronización y elimina el acceso de CloudKit al tablero
  para todos. Conserva el original en este Mac y las copias que haya en iCloud Drive. Quien recibió el tablero puede
  usar «Salir del tablero compartido…».
- **Copias de iCloud Drive**

  Desactiva «Guardar copias en iCloud Drive» en Buvard › Ajustes… › General y elimina la
  carpeta Buvard de iCloud Drive con el Finder (desactivar el ajuste no elimina las copias que ya existen).
- **Todo lo que la app guardó en iCloud**

  En Ajustes del Sistema, selecciona tu nombre (Cuenta de Apple) › iCloud ›
  Gestionar almacenamiento, elige Buvard y elimina sus datos. Los nombres pueden variar un poco según la versión de
  macOS.
- **Todo lo del Mac**

  Elimina la app y las carpetas `~/Library/Containers/com.joaocosta.Mural`,
  `~/Library/Containers/com.joaocosta.Mural.Editor` y `~/Library/Group Containers/33FPG9442W.com.joaocosta.Mural`.
  Eliminar solo la app no elimina estas carpetas.

Como el desarrollador no guarda ningún dato tuyo, no hay nada que pedirle que elimine.

## Menores

Buvard tiene una clasificación por edades propuesta de 16+ porque la app puede abrir páginas web de Internet abierta.
Buvard no está pensada para menores. El desarrollador no recopila datos personales mediante la app, tampoco de menores.

## Cambios en esta política

Si la app empieza a tratar los datos de otra manera, esta página se actualizará primero, con la nueva fecha al principio.

## Contacto

Si tienes preguntas sobre privacidad, escribe a [joaopedrocosta1@acm.org](mailto:joaopedrocosta1@acm.org).

[Inicio](../) · [Soporte](../soporte/) · [Português (Brasil)](../../privacidade/) · [English](../../en/privacy/) · [Deutsch](../../de/datenschutz/) · [Français](../../fr/confidentialite/)
