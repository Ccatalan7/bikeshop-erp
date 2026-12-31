/// Los otros nombres de cada pantalla, por su ruta.
///
/// **Por qué existe** (2026-12-18). Alguien renombró «Facturas de compra» a
/// «Documentos de compra», y escribir «facturas de compra» dejó de encontrar
/// la pantalla: el dueño tuvo que pedir que se devolviera el nombre. Una
/// pantalla responde a su título, a **los nombres que tuvo** y a cómo se la
/// pide en el taller; el buscador compara cada uno entero
/// (`GlobalSearchTier.destination`) y con plurales («factura de compra» y
/// «facturas de compra» son lo mismo).
///
/// **Cómo se mantiene.** `test/unit/global_search_destination_names_test.dart`
/// guarda el título de cada ruta del menú: si uno cambia, la prueba falla
/// hasta que el nombre anterior se agregue acá. Así un cambio de nombre nunca
/// vuelve a romper la búsqueda en silencio.
///
/// **Qué no va acá.** Nada que nombre a otra pantalla (`caja` es la Caja, no
/// el POS), ni palabras sueltas que significan cosas distintas según la frase
/// («cambio», «pata», «pendiente»: GPT las revisó con el vocabulario medido
/// del taller, `docs/wiki/compatibilidad/paginas/palabras-del-taller.md`).
/// Los registros no se nombran acá: los encuentra el servidor.
const Map<String, List<String>> kGlobalSearchDestinationNames =
    <String, List<String>>{
  // Compras
  '/purchases': <String>[
    'Documentos de compra', // su nombre en octubre de 2026
    'Facturas recibidas',
    'Compras recibidas',
    'Facturas de proveedores',
  ],
  '/purchases/new': <String>[
    'Nueva factura de compra', // su nombre antes de «Nuevo documento»
    'Ingresar factura de compra',
    'Ingresar compra',
  ],
  '/purchases/payments': <String>['Pagos a proveedores', 'Pagos de compras'],
  '/purchases/needs': <String>['Por reponer', 'Que falta comprar', 'Faltantes'],
  // Ventas
  '/sales/invoices': <String>['Facturas emitidas', 'Boletas'],
  '/sales/payments': <String>['Pagos de clientes', 'Cobros', 'Pagos de ventas'],
  '/sales/quotes': <String>['Presupuestos de venta', 'Cotizar'],
  // Contabilidad
  '/accounting/bank-reconciliation': <String>[
    'Cartola',
    'Cartolas',
    'Banco',
    'Movimientos del banco',
    'Extracto bancario',
  ],
  '/accounting/available': <String>[
    'Plata disponible',
    'Cuanto puedo gastar',
    'Cuanto puedo comprar',
    'Plata para comprar',
  ],
  '/accounting/months': <String>[
    'Cuanto quedo',
    'Ganancia del mes',
    'Utilidad del mes',
    'Resultado mensual',
  ],
  '/accounting/cash': <String>['Efectivo', 'Contar la caja'],
  '/accounting/journal-entries': <String>['Asientos', 'Libro diario'],
  '/tax-reports/f29': <String>['F29', 'IVA del mes', 'Impuestos del mes'],
  // RR.HH.
  '/hr/payroll': <String>[
    'Liquidaciones', // su nombre antes de «Nóminas»
    'Liquidaciones de sueldo',
    'Sueldos',
    'Remuneraciones',
  ],
  '/hr/employees': <String>['Equipo', 'Empleados', 'Personal'],
  // Taller
  '/taller/pegas': <String>['Pegas', 'Ordenes de trabajo'],
  '/taller/pegas/nueva': <String>[
    'Nueva pega',
    'Ingresar bicicleta',
    'Recibir bicicleta',
  ],
  '/taller/calendario': <String>['Agenda', 'Horas del taller'],
  '/taller/bicicletas': <String>['Bicicletas', 'Bicis'],
  // Inventario
  '/inventory/products': <String>['Bodega', 'Existencias'],
  '/inventory/count': <String>[
    'Contar bodega',
    'Toma de inventario',
    'Inventario fisico',
  ],
  '/inventory/photos': <String>[
    'Sacar fotos',
    'Productos sin foto',
    'Foto del local',
  ],
  // POS y sitio
  '/pos': <String>['Punto de venta'],
  '/website/product-visibility': <String>[
    'Visibilidad productos', // su nombre antes de «Catálogo de la tienda»
  ],
  // Barra derecha: con estos nombres se pide el panel y no su configuración
  'tool:messages': <String>['WhatsApp', 'Instagram', 'Chats', 'Mensajes'],
  'tool:notifications': <String>['Notificaciones', 'Avisos', 'Campana'],
  // Configuración
  '/settings': <String>['Ajustes', 'Configurar'],
  '/settings/company': <String>['Datos del negocio', 'Razón social'],
  '/settings/business-hours': <String>[
    'Horario',
    'Horario del local',
    'Días cerrados',
    'Feriados',
    'Cerrar por vacaciones',
  ],
  '/settings/users': <String>['Usuarios', 'Permisos', 'Invitar a alguien'],
  '/settings/appearance': <String>['Modo oscuro', 'Tema', 'Logo'],
  '/settings/phones': <String>['Vincular celular', 'Vincular teléfono'],
  '/settings/shop-computer': <String>[
    'Cambio de turno',
    'Cambiar de cuenta',
    'Computador del mesón',
  ],
  '/settings/label-printer': <String>['Impresora', 'Imprimir etiquetas'],
  '/settings/payment-methods': <String>['Medios de pago', 'Formas de pago'],
  '/settings/payment-terminals': <String>[
    'Máquinas de tarjeta',
    'Comisiones de tarjeta',
  ],
  '/settings/backup': <String>['Respaldos', 'Copias de seguridad'],
};

/// Los títulos del menú tal como estaban el 2026-12-18, por ruta. Lo lee la
/// prueba de nombres: si un título cambia, su nombre anterior tiene que quedar
/// en [kGlobalSearchDestinationNames].
const Map<String, String> kGlobalSearchMenuTitlesSnapshot = <String, String>{
  '/accounting/expenses': 'Gastos',
  '/accounting/available': 'Disponible',
  '/accounting/months': 'Resultado del mes',
  '/accounting/cash': 'Caja',
  '/accounting/bank-reconciliation': 'Conciliación bancaria',
  '/accounting/journal-entries': 'Asientos contables',
  '/tax-reports/f29': 'Declaraciones F29',
  '/clientes': 'Lista de clientes',
  '/taller/pegas': 'Trabajos',
  '/taller/pegas/nueva': 'Nuevo trabajo',
  '/taller/bicicletas': 'Bicicletas registradas',
  '/taller/calendario': 'Calendario',
  '/taller/manual': 'Manual del taller',
  '/inventory/products': 'Productos',
  '/inventory/services': 'Servicios',
  '/inventory/categories': 'Categorías',
  '/inventory/brands': 'Marcas',
  '/inventory/count': 'Contar',
  '/sales/invoices': 'Facturas de venta',
  '/sales/quotes': 'Cotizaciones',
  '/purchases/needs': 'Lo que no puede faltar',
  '/purchases/assistant': 'Asistente de compras',
  '/purchases/suppliers': 'Proveedores',
  '/purchases': 'Facturas de compra',
  '/purchases/new': 'Nuevo documento',
  '/pos': 'Panel POS',
  '/hr/employees': 'Trabajadores',
  '/hr/payroll': 'Nóminas',
  '/website/product-visibility': 'Catálogo de la tienda',
};
