---
titulo: Editores de sitios (Wix Studio, Squarespace, Framer, Webflow, Elementor, Shopify)
resumen: qué deja hacer cada editor profesional sobre la página misma (alto, espaciado, fondo, foto, texto, atajos), leído en su ayuda oficial para medir la edición directa del editor de Viñabike
tipo: externa
revisado: 2026-12-21
---

# Editores de sitios `[Ed]`

El dueño, el 2026-12-09: la edición directa del editor «está lejísimo de otros
editores». Para no suponer qué hacen los otros, se leyó la ayuda oficial de
cada uno ese día. Lo que sigue son hechos con palabras propias y el enlace; la
comparación control por control está en el lienzo «Bloques del sitio
Viñabike», página «Edición directa: propuesta (9 dic)», y lo que se decidió con
ella en [editor del sitio](../paginas/editor-del-sitio.md).

## Wix Studio

- El alto de una sección se arrastra desde una manija en su borde de abajo; el
  valor exacto (alto y alto mínimo) está en el inspector. Wix recomienda
  «ajustar a la pantalla» o un alto fijo, y advierte que un alto en píxeles
  puede cortar o desbordar lo de adentro `[Ed 2026-12-09]`
  (support.wix.com, artículos de secciones y de tamaño de elementos; el que
  da el mínimo de 40 px es antiguo).
- El relleno de una sección o un contenedor se arrastra en la página: se elige
  el contenedor y se pasa el puntero por su relleno. «Ver › Indicaciones del
  lienzo › Relleno» lo deja marcado siempre. Lo que se cambia en escritorio
  baja a tableta y teléfono `[Ed 2026-12-09]`
  (<https://support.wix.com/en/article/studio-editor-working-with-docking-margins-and-padding>).
- Punto focal y recorte de una imagen, los dos por tamaño de pantalla; si
  detecta una cara la usa como punto focal `[Ed 2026-12-09]`
  (<https://support.wix.com/en/article/studio-editor-editing-and-customizing-images>).

## Wix (el editor clásico, usado)

El 2026-12-10 se probó el editor de un sitio de Wix en el Chrome del dueño,
sin publicar nada: «que todas las implementaciones inline que sean las más
limpias y las más útiles, quiero que las repliques» y «tenemos que ser bien
selectivos», porque lo encuentra sobrecargado `[Dueño]`.

- **Se tomó:** elegir en dos pasos (la sección y después lo de adentro); una
  barra chica sobre lo elegido que parte por la acción principal, escrita; el
  alto en el borde de abajo, con doble clic para quitar el aire que sobra; el
  «+» en la costura entre dos secciones; el menú del clic derecho; y borrar
  sin preguntar, con «Deshacer» `[Ed 2026-12-10]`.
- **No se tomó:** poner cada cosa en cualquier lugar (avisa cuando algo queda
  fuera de su grilla, y en el teléfono hay que ordenarlo de nuevo), el árbol
  de capas, las animaciones, los bordes con forma, la escritura con IA y el
  cajón gigante de elementos `[Ed 2026-12-10]`.

## Squarespace (Fluid Engine)

- Alto de la sección: una flecha en la esquina de abajo a la derecha se
  arrastra en la página; también se fija la cantidad de filas de su grilla, con
  un mínimo que ponen los bloques. «Llenar la pantalla» abre tamaños chico,
  mediano, grande o a medida `[Ed 2026-12-09]`.
- Con «Llenar la pantalla», la alineación del contenido decide dónde queda el
  espacio que sobra: arriba deja el espacio abajo, centrado lo reparte y abajo
  lo deja arriba `[Ed 2026-12-09]`.
- La separación entre bloques: ninguna, una de las fijas o una a medida,
  vertical y horizontal por separado `[Ed 2026-12-09]`.
- Fondo de la sección: imagen, video o arte, a sangre o con margen; el color
  sale de un tema de colores que comparten todas las secciones que lo usan.
  Entre escritorio y teléfono sólo cambia la cantidad de filas `[Ed 2026-12-09]`
  (<https://support.squarespace.com/hc/en-us/articles/46489938125965-Style-page-sections>).
- El punto focal es un círculo que aparece al pasar sobre la imagen y se
  arrastra; existe en imágenes, galerías y fondos de sección
  (<https://support.squarespace.com/hc/en-us/articles/205826028-Using-focal-points-to-center-images>).
  El fondo con imagen trae «Reemplazar» y la opacidad de su capa
  (<https://support.squarespace.com/hc/en-us/articles/4424798177549-Section-background-images>).
  El recorte en el editor de imágenes cambia el original para siempre
  (<https://support.squarespace.com/hc/en-us/articles/205814528-Image-blocks>)
  `[Ed 2026-12-09]`.

## Framer

- El espacio lo maneja la pila (*stack*): separación, relleno, alineación y
  reparto. Cada lado de un marco tiene su modo de tamaño: fijo, llenar o
  ajustar al contenido; lo típico es una sección que llena el ancho y ajusta
  su alto a lo que tiene. Lo que va con posición absoluta no cuenta para ese
  ajuste `[Ed 2026-12-09]`
  (<https://www.framer.com/academy/lessons/sizing-modes>,
  <https://www.framer.com/academy/lessons/framer-fundamentals-stacks-and-relative-positioning>).
- En su academia no aparecen manijas de relleno sobre el lienzo: el espacio se
  cambia en el panel de la pila.

## Webflow

- La ayuda de espaciado respondió 403 a la lectura automática; lo que sigue
  sale de sus novedades y del resumen de esa ayuda en el buscador. El relleno
  y el margen se arrastran en el cuadro de espaciado del panel: con Mayús el
  valor va a los cuatro lados y con Opción (Alt) también al lado opuesto. Con
  Alt+Mayús, al pasar el puntero por la página se ven las cifras del
  espaciado de cualquier elemento `[Ed 2026-12-09]`
  (<https://help.webflow.com/hc/en-us/articles/33961243177875-Spacing-margin-and-padding>,
  <https://webflow.com/updates/see-spacing-values-on-the-canvas>).

## Elementor

- El contenedor tiene alto mínimo en píxeles o en alto de pantalla, distinto
  por dispositivo; 100 de pantalla la llena `[Ed 2026-12-09]`
  (<https://elementor.com/help/container-layout-tab-settings/>).
- Atajos: ⌘Z y ⇧⌘Z, ⌘C y ⌘V, ⇧⌘V pega sólo el estilo, ⌘D duplica, Supr borra,
  ⌘I abre el navegador de capas, ⌘E el buscador y ⌘? la lista entera
  `[Ed 2026-12-09]` (<https://elementor.com/help/hotkeys/>).
- Cada elemento tiene menú con clic derecho; el texto de esa ayuda no se pudo
  leer entero (<https://elementor.com/help/right-click/>).

## Shopify (editor de temas)

- Secciones y bloques se reordenan arrastrando su manija ⋮⋮; un bloque puede
  pasar a otra sección compatible y, si no cabe, vuelve a su lugar `[Ed 2026-12-09]`
  (<https://help.shopify.com/en/manual/online-store/themes/theme-structure/sections-and-blocks>).
- En los temas que lo permiten, el texto se escribe haciendo clic en la vista
  previa; si no, en los ajustes del bloque. El inspector de la vista abre los
  ajustes del elemento marcado. Para el tema, un texto se puede escribir en la
  vista sólo si ocupa solo su elemento `[Ed 2026-12-09]`
  (<https://shopify.dev/docs/storefronts/themes/architecture/settings/input-settings>).
- En su ayuda no aparece un arrastre de alto ni de espaciado sobre la vista:
  lo que se ajusta de una sección son los controles que define el tema, en el
  panel.

## Cómo leerla

- Es la ayuda del 2026-12-09; estos editores cambian seguido, y una ayuda
  puede describir menos (o más) de lo que el editor hace ese día.
- Lo que la comparación del lienzo dice y no está en esta ficha (la barra de
  texto de cada uno, la grilla de Wix, las pilas de Framer en el lienzo) es
  conocimiento general de esos editores, sin una página leída ese día.
- Sirve para decidir qué tiene que hacer el editor de Viñabike sobre la página,
  no para copiar el aspecto de ninguno.

## Transferencia bancaria (2026-12-21)

- [Shopify, pagos manuales](https://help.shopify.com/en/manual/payments/manual-payments).
  La tienda puede describir el método durante el checkout. Al terminar muestra las
  instrucciones. El comercio marca pagado al recibir el dinero. [Ed]
- [WooCommerce, transferencia bancaria](https://woocommerce.com/document/bacs/).
  En espera, con la cuenta en la página de recepción y el correo. Quien vende
  comprueba que el banco abonó los fondos antes de avanzar el pedido. [Ed]
