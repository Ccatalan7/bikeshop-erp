# Las guías del ERP

Una guía explica cómo se hace algo con las pantallas de verdad, y se abre desde el
lugar donde se hace (dueño, 2026-12-23: «que cualquier cambio en los sistemas y
procesos sean actualizados en esos helpers, para que la ayuda quede al día»).

- El botón es siempre `AppGuideButton` (o `AppGuideTile` en una hoja del teléfono), en
  `lib/shared/guides/app_guide.dart`. Una guía nueva es una línea más en `AppGuide`.
- El enlace vive en `company_settings`, `guide_<código>`: sin él no hay botón.
- Quien cambia una pantalla que sale en una guía, corrige la guía en la misma tarea.
