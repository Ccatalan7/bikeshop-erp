import 'dart:convert';

/// Qué hace una petición al servidor y si se puede volver a mandar sin riesgo.
///
/// **Por qué existe (2026-11-04).** En el taller «cosas que yo sé que registré
/// no quedan registradas» (el encargado, por WhatsApp al dueño). Los registros
/// del servidor de ese día no tenían ni un error del Mac del taller: lo que
/// falla no llega. La conexión VTR se corta varios minutos en horario de
/// atención (el latido de `get_checked_in_employees`, una vez por minuto,
/// cae a cero), y cada pantalla mandaba su guardado una sola vez, sin tiempo
/// límite: un corte lo dejaba colgado o fallaba cuando la persona ya había
/// salido de la pantalla.
///
/// Reintentar a ciegas tampoco sirve: un alta que sí llegó, pero cuya
/// respuesta se perdió, quedaría dos veces. Por eso cada petición se clasifica
/// por lo que pasaría si se mandara de nuevo:
///
/// - **lectura**: no cambia nada;
/// - **comando con llave**: el servidor guarda un recibo por la llave de
///   operación (`p_operation_key`, `p_idempotency_key`, `p_operation_id`,
///   `p_checkout_key`) y el segundo envío devuelve el mismo resultado;
/// - **cambio repetible**: un `PATCH`, un `DELETE` o un alta con
///   `resolution=merge-duplicates` dejan lo mismo aplicados una o dos veces;
/// - **alta con identidad**: un `POST` a una tabla cuyas filas traen su `id`
///   (o su `idempotency_key`) desde el equipo. En producción toda tabla con
///   columna `id` la tiene como llave primaria (medido el 2026-11-04), así que
///   un segundo envío choca con la primera fila (409) en vez de crear otra;
/// - **alta**: un `POST` sin llave; dos envíos son dos filas;
/// - **sesión** y **función**: el refresco de la sesión rota su llave y una
///   función del borde puede mandar un WhatsApp: sólo se reintentan si la
///   petición nunca salió.
///
/// Lo que sólo se reintenta cuando no salió se decide en el transporte
/// ([TransportFailure.notSent]); acá se decide lo demás.
enum RequestEffect {
  read,
  keyedCommand,
  repeatableWrite,
  identifiedInsert,
  insert,
  auth,
  function,
}

class RequestSafety {
  const RequestSafety({
    required this.effect,
    required this.resourceKey,
    required this.label,
    this.rpcName,
    this.table,
    this.idempotencyKey,
    this.identityColumn,
    this.detail,
    this.durableElsewhere = false,
    this.versionGuarded = false,
    this.notAChange = false,
  });

  final RequestEffect effect;

  /// Método, ruta y consulta: dos envíos con la misma llave tocan lo mismo.
  /// Sirve para que un guardado posterior que sí llegó resuelva el pendiente.
  final String resourceKey;

  /// Cómo se llama esto para la persona: «Pago de venta», «Cliente».
  final String label;

  /// Un dato que reconoce el registro, sacado del cuerpo: el nombre, el monto.
  final String? detail;

  final String? rpcName;
  final String? table;

  /// La llave de operación del cuerpo, si el comando la trae, o la identidad
  /// de la fila en un alta con identidad.
  final String? idempotencyKey;

  /// En un alta con identidad, la columna que la lleva (`id` o
  /// `idempotency_key`): por ella se busca la fila si el reenvío choca.
  final String? identityColumn;

  /// La bandeja del taller, la cola de WhatsApp y la de los mensajes ya guardan
  /// en el equipo lo suyo y lo reenvían: un fallo de esas peticiones no va a
  /// «Sin guardar».
  final bool durableElsewhere;

  /// El comando dice qué versión espera encontrar (`p_expected_version`,
  /// `p_expected_plan_version`, `p_expected_updated_at`…, con valor): si ya
  /// se aplicó una vez, la versión cambió y un segundo envío se rechaza. Por
  /// eso no puede quedar dos veces aunque la persona lo haya repetido con otra
  /// llave (medido el 2026-11-04: los 16 comandos de compras que sacan la llave
  /// en cada llamada mandan su versión).
  final bool versionGuarded;

  /// Escribe algo, pero no es un cambio de la persona: reservar el folio de un
  /// documento que se está guardando, o el registro de acceso al leer una
  /// clave. Si no llega no hay nada que reenviar —el documento pide su folio
  /// otra vez al guardarse— y reenviarlo desde «Sin guardar» sólo gastaba un
  /// folio (visto en la app el 2026-11-04: una venta guardada sin conexión
  /// dejaba ahí un «Cambio» que nadie sabía qué era).
  final bool notAChange;

  /// El nombre técnico (la tabla o el comando), para el detalle chico.
  String get technicalName => rpcName ?? table ?? resourceKey;

  bool get isWrite => effect != RequestEffect.read;

  /// Si no llega, queda en «Sin guardar». No van ahí la sesión (no es un
  /// cambio de nadie), las funciones del borde (un análisis con IA o un
  /// reembolso no se reenvían después sin que la persona lo mire) ni lo que ya
  /// tiene su propia cola en el equipo.
  bool get belongsInJournal =>
      isWrite &&
      !durableElsewhere &&
      !notAChange &&
      effect != RequestEffect.auth &&
      effect != RequestEffect.function;

  /// Mandarla de nuevo no puede aplicar el cambio dos veces.
  bool get replayIsHarmless =>
      effect == RequestEffect.read ||
      effect == RequestEffect.keyedCommand ||
      effect == RequestEffect.repeatableWrite ||
      effect == RequestEffect.identifiedInsert;
}

/// Llaves de operación que los comandos de la base honran: la misma llave
/// deja un solo efecto (medido en producción el 2026-11-04: 80 comandos con
/// `p_operation_key`, 32 con `p_idempotency_key`, 11 con `p_operation_id` y la
/// venta del mesón con `p_checkout_key`). `p_key` no cuenta: es el nombre de un
/// ajuste.
const Set<String> requestIdempotencyKeyParams = {
  'p_operation_key',
  'p_idempotency_key',
  'p_operation_id',
  'p_checkout_key',
};

/// Prefijos de las funciones que sólo leen. Una función que escribe no se
/// llama así; las que lo hacen, pese al nombre, van en
/// [_writesDespiteReadName].
const List<String> _readPrefixes = [
  'get_',
  'list_',
  'search_',
  'inbox_',
  'preview_',
  'count_',
  'find_',
  'lookup_',
  'read_',
  'check_',
  'fetch_',
  'explain_',
  'describe_',
  'suggest_',
  'compute_',
  'calculate_',
  'estimate_',
];

/// Lecturas cuyo nombre no empieza con un prefijo de lectura.
const Set<String> _readsWithoutReadName = {
  'customer_quote_inbox_v1',
  // Qué le sirve a una bici (20270102220000).
  'bike_fit_board_v1',
  // Cómo se elige una cosa de AliExpress (20270102100000).
  'purchase_card_v1',
  'supplier_brands_v1',
  'brand_suppliers_v1',
  'supplier_brand_index_v1',
  'supplier_catalog_page_v1',
  'inventory_catalog_page_v1',
  'sales_invoice_page_v1',
  'customer_directory_page_v1',
  // La lista de gastos (20261231084000).
  'expenses_page_v1',
  'account_ledger_v1',
  'product_sheet_v1',
  'product_sheet_read_status_v1',
  'product_sheet_doubts_v1',
  'customer_quote_sold_out_summary_v1',
  // Lo que sigue en cada trabajo (20261215003000), los trabajos de un chat y
  // el contexto de un cambio: leen, y un corte no los deja como «Sin
  // guardar».
  'mechanic_job_next_steps_v1',
  'conversation_jobs_v1',
  'mechanic_job_change_context_v1',
  // Las versiones del presupuesto (20261215040000).
  'mechanic_job_quote_versions_v1',
  // Lo que la bici recuerda se calcula al preguntarlo (20261222232000).
  'bike_memory_v1',
  // La recepción que el cliente acepta y su bodegaje (20261224020000).
  'job_reception_v1',
  'job_storage_v1',
  // Los repuestos que esperan los trabajos (20261218030000): al leer se ponen al
  // día, y leer dos veces da lo mismo.
  'job_parts_v1',
  // Lo que hay que atender hoy, la revisión de los chats y lo que resultaría de
  // unir dos productos: también se ponen al día al leerse. Con la conexión
  // lenta salían como «Guardando…» y quedaban «Sin guardar» (2026-12-28).
  'agent_today_v1',
  // Quién tiene abierta cada fila de «Hoy» (20261231010000).
  'agent_today_marks_v1',
  // Qué cabe hoy en el taller (20261231222000).
  'workshop_day_fit_v1',
  // Lo que dice la ficha de un pago y la de los sueldos de una semana antes de
  // anotarlos (20261231126000).
  'bill_sheet_v1',
  'wages_sheet_v1',
  // La transferencia que avisó el banco, antes de confirmarla (20261231420000).
  'bank_notice_read_v1',
  // Lo que se conversó y la respuesta que escribe Claude (20261231128000): pedirla
  // otra vez devuelve la misma, y no cambia nada de la persona.
  'chat_reply_sheet_v1',
  'chat_reply_propose_v1',
  'chat_review_overview_v1',
  'chat_review_notes_v1',
  'product_merge_preview_v1',
  // El buscador (20261218130000): cada tecla lee, y un corte no deja nada
  // «Sin guardar».
  'global_search_v1',
  // Las horas y el pago de quien abre la app (20261226190000).
  'my_work_weeks_v1',
  // Con qué firma el servidor los avisos a este navegador (20261226200000).
  'web_push_public_key_v1',
  // Quién ya dejó su reseña en Google (20261227000000).
  'customer_google_review_v1',
  'google_reviews_without_customer_v1',
  // R-93 (2026-12-14): `STABLE` o `IMMUTABLE` en todas sus definiciones, o
  // sea lecturas que la base no deja escribir. La prueba
  // `request_safety_database_reads_test.dart` lee las migraciones y exige
  // que toda función así que la app llama esté aquí.
  'assistant_named_documents_v1',
  'assistant_preferences_v1',
  'assistant_reference_search_v1',
  'assistant_run_meta_v1',
  'bike_job_parts_v1',
  'bike_maintenance_reminder_v1',
  'bike_pending_work_v1',
  'bike_photo_set_v1',
  'phone_handoff_targets_v2',
  'phone_handoff_v1',
  'phone_link_v1',
  'phone_links_v1',
  'job_diagnosis_gaps_v1',
  'job_diagnosis_gap_options_v1',
  'job_part_options_v1',
  'job_quote_adjust_v1',
  // A qué grupo va cada línea de un presupuesto y qué le falta (20261231750000).
  'job_quote_kinds_v1',
  'brand_directory_v1',
  'brand_page_v1',
  'build_purchase_scenarios_v1',
  'business_cut_v1',
  'cash_ahead_v1',
  'cash_count_context_v1',
  'catalog_category_counts_v1',
  'catalog_featured_suggestions_v1',
  'catalog_hidden_details_v1',
  'catalog_search_misses_v1',
  'catalog_search_vocabulary_v1',
  'catalog_web_items_with_counts_v1',
  'catalog_web_states_v1',
  'chat_after_hours_overview_v1',
  'chat_after_hours_overview_v2',
  'claude_model_notices_v1',
  'conversation_job_events_v1',
  'customer_phone_verification_stats_v1',
  'customer_quote_detail_v1',
  'customer_quote_offer_document_v1',
  'customer_quote_settings_v1',
  'day_close_v1',
  'job_part_change_writers_v1',
  'job_stage_rules_mode_v1',
  'load_editor_page_with_blocks',
  'mail_counts_v2',
  'mail_inbox_v2',
  'mail_message_v1',
  'mail_payment_candidates_v1',
  'mail_recipient_directory_v1',
  'mail_record_messages_v1',
  'mechanic_job_line_approvals_v1',
  'mechanic_job_line_stock_v1',
  'month_review_v1',
  'online_order_on_order_detail_v1',
  'online_order_shipment_expense_options',
  'online_orders_waiting_v1',
  'online_shipping_bike_categories_for_editor',
  'online_shipping_zones_for_editor',
  'product_cost_card_v1',
  'product_duplicate_groups_v1',
  'product_model_candidates_v1',
  'product_model_for_product_v1',
  'product_set_conversion_preview_v1',
  'purchase_goods_inside_v1',
  'purchase_order_supplier_chat_v1',
  'purchase_priority_feed_v1',
  'purchase_supplier_evidence_v1',
  'quote_public_online_shipping',
  'rank_basket_suppliers_v1',
  'rank_purchase_candidates_v1',
  'rank_purchase_suppliers_v1',
  'resolve_product_by_supplier_code',
  'resolve_public_product_url_alias',
  'resolve_supplier_product_alias',
  'service_prices_v1',
  'install_prices_v1',
  'shop_manual_v1',
  'smart_task_attachment_pending_cleanup_v2',
  'smart_task_attachment_recovery_status_v1',
  'smart_task_thread_v1',
  'staff_clock_v1',
  'stock_count_v1',
  'stock_movement_detail_v1',
  'stock_needs_v1',
  'stock_order_offers_v1',
  'stock_cart_identify_v1',
  'stock_cart_proposals_v1',
  'stock_need_detail_v1',
  // Si la cuenta de AliExpress sigue autorizada (20261228070000).
  'aliexpress_connection_v1',
  // En qué quedó la compra de un número (20261228220000).
  'aliexpress_purchase_v1',
  // Lo que un gasto dice mientras se anota (20261230001000).
  'expense_entry_check_v1',
  // De qué movimiento del banco salió un gasto (20261231192000).
  'expense_bank_v1',
  // Cómo le ha ido a una marca en el taller (20261230011000).
  'part_grade_record_v1',
  'stock_events_v1',
  'supplier_availability_targets_v1',
  'supplier_box_jobs_v1',
  'supplier_box_products_v1',
  'supplier_dues_v1',
  'supplier_for_origin_v1',
  'supplier_last_availability_v1',
  'staff_names_v1',
  'team_cards_v1',
  'team_chat_v1',
  'team_inbox_v1',
  'team_people_v1',
  'today_asks_v1',
  'today_since_v1',
  'supplier_last_need_portal_search_v1',
  'supplier_legacy_transport_for_origin_v1',
  'supplier_need_portal_search_by_operation_key_v1',
  'supplier_open_order_schedule_v1',
  'supplier_order_box_v1',
  'supplier_order_send_settings_v1',
  'supplier_orders_in_transit_v1',
  'supplier_transfer_sheet_v1',
  'supply_need_stock_candidates_v1',
  'table_changes_since_v1',
  // Qué pago de una venta se va a deshacer (20261231205000).
  'sales_payment_to_undo_v1',
  // Si se puede anotar un pago con su comprobante, y a qué corresponde
  // (20261231026000).
  'transfer_receipt_open_v1',
  'transfer_receipt_sheet_v1',
  'user_tenant_id',
  'web_presence_terms_v1',
  // Cuándo quedó la última copia de toda la base (20261231227000).
  'whole_base_copies_v1',
  'workshop_calendar_v1',
  'workshop_customer_notice_overview_v1',
  'workshop_job_stage_detail_v1',
  'workshop_job_tramos_v1',
  'workshop_legacy_asset_read_v1',
  'workshop_operation_metrics_v1',
  // El Inicio (2026-12-18): lo que hay que atender, las estrellas del tramo y
  // de la base, y las entregas por día. Guardar una estrella es
  // `home_chart_range_set_v1` o `home_money_basis_set_v1`.
  'home_deliveries_v1',
  'home_preferences_v1',
  'home_queues_v1',
  'purchase_budget_v1',
  // Quién usa el computador del taller y en qué va una entrada pedida al
  // teléfono (20261231090000). Preguntar pone al día lo vencido.
  'shop_computer_v1',
  'shop_computer_email_v1',
  'shop_computers_v1',
  'shop_sign_in_state_v1',
  'shop_sign_in_v1',
  // Quién hizo cada cambio (20261231180000) y quién está en el taller.
  'change_history_v1',
  'change_marks_v1',
  'shop_person_here_v1',
  // Las fotos que le faltan a la tienda (20261231610000).
  'store_photos_v1',
};

/// Funciones con nombre de lectura que hacen algo (volátiles en producción el
/// 2026-11-04): consumen un folio, dejan un registro de acceso o calculan y
/// guardan. Se tratan como altas: sin llave, no se reintentan si salieron.
const Set<String> _writesDespiteReadName = {
  'get_next_document_number',
  'get_supplier_credential_v2',
  'calculate_payroll',
  // «Contar» en un pedido web corrige el stock. Como lectura esperaba turno detrás
  // de las demás y, si se cortaba la respuesta, se mandaba de nuevo: el segundo
  // envío decía «El stock cambió» por el conteo que sí había quedado (2026-12-30).
  'count_online_order_shelf_v1',
};

/// Funciones que escriben sin ser un cambio de la persona ([RequestSafety.notAChange]).
const Set<String> _notChangeRpcs = {
  'get_next_document_number',
  'get_supplier_credential_v2',
  // Abrir el comprobante de entrega lo arma si falta, y el QR saca un código
  // que sólo sirve dibujado en ese momento: ninguno es algo que la persona
  // cambió, y repetirlos después de un corte no sirve de nada (2026-11-04).
  'ensure_job_delivery_document_v1',
  'issue_customer_portal_claim_code_v1',
  // Qué versión corre en este equipo: se dice de nuevo en la próxima revisión.
  'app_installation_checkin_v1',
  // Qué es cada cosa que va a la confirmación de AliExpress: se dice de nuevo
  // cada vez que se abre (20270101250000).
  'note_aliexpress_checkout_v1',
  // Este navegador recibe avisos, o ya no: se dice de nuevo al abrir el ERP.
  'save_web_push_device_v1',
  'confirm_web_push_device_v1',
  'forget_web_push_device_v1',
  'forget_phone_v1',
  // Avisa que llegaron las fotos del ingreso. Si no sale, la ficha lo dice y las
  // manda de nuevo desde ahí: en «Sin guardar» sería repetir el aviso.
  'bike_photo_set_start_v1',
  // Pasar el ingreso al celular y lo que va pasando con él: la tarjeta dice cómo va, y
  // un traspaso que no salió se manda de nuevo.
  'phone_handoff_start_v2',
  'phone_handoff_move_v1',
  'phone_handoff_say_v1',
  // Vincular un celular: el código que no salió se muestra de nuevo, y en
  // Configuración se ve lo que quedó.
  'phone_link_offer_v1',
  'phone_link_accept_v1',
  'phone_link_change_v1',
  // Entrar en el computador del taller, cerrarlo y a quién le toca (20261231090000):
  // vale en ese momento. Mandado después de un corte abriría la cuenta de otro rato.
  'shop_computer_add_v1',
  'shop_computer_close_v1',
  'shop_computer_confirmed_v1',
  'shop_computer_entered_v1',
  'shop_computer_out_v1',
  'shop_sign_in_ask_v1',
  'shop_sign_in_refuse_v1',
  // El reloj control: la hora la pone la base al llegar, y mandado después quedaría con
  // otra. La pantalla dice que no se registró, con su «Reintentar».
  'shop_clock_v1',
  'staff_clock_mark_v1',
  // La recepción: dejar lista la versión que se muestra no cambia nada de la
  // persona, y un envío que no salió se ve en la misma pantalla, con su botón.
  'open_job_reception_v1',
  'send_job_reception_v1',
  // Lo que se hace en un chat del equipo: la pantalla dice que no salió y deja lo
  // escrito para mandarlo de nuevo; el mismo envío no queda dos veces.
  'team_about_v1',
  'team_need_v1',
  'team_question_v1',
  'team_ring_now_v1',
  'today_ask_read_v1',
  'today_ask_v1',
  // La foto de un producto y «No está»: la página las muestra sin guardar, con su
  // «Reintentar», y el mismo envío no queda dos veces.
  'store_photo_save_v1',
  'store_photo_missing_v1',
  // «Otra» en una regla del manual: la deja para otro día, sin decidir nada.
  'skip_shop_manual_v1',
  // Lo que la app hace sola. Se dice de nuevo la próxima vez, y en «Sin guardar» nadie
  // sabría qué es: en el teléfono del dueño «1 cambio sin guardar» era la cuenta de las
  // pantallas que se abren (2026-12-30).
  'note_screen_opens_v1',
  'mark_conversation_read',
  'supplier_store_next_read_v1',
  'supplier_store_read_done_v1',
  'assistant_supplier_read_request_v1',
  'assistant_record_supplier_store_reading_v1',
  'assistant_note_unreadable_supplier_page_v1',
};

/// Tablas donde la app se anota sola: a este teléfono le llegan avisos, y de esta
/// casilla se avisa el correo nuevo. Lo dice de nuevo cada vez que parte.
const Set<String> _notChangeTables = {
  'user_fcm_tokens',
  'email_push_subscriptions',
};

/// Comandos que ya tienen su propia cola durable en el equipo.
const Set<String> _durableElsewhereRpcs = {
  // WorkshopCommandOutbox (lib/modules/bikeshop/services/workshop_command_outbox.dart)
  'save_bike_aggregate',
  'save_mechanic_job_lines_v1',
  'transition_mechanic_job_status',
  'transition_mechanic_job_status_v2',
  'create_mechanic_job_v1',
  'record_workshop_command_attempts_v1',
  // La cola de mensajes de WhatsApp (whatsapp_service.dart, clientMessageId).
  'enqueue_whatsapp_message_v1',
};

/// Tablas cuyas filas ya tienen su propia cola en el equipo. Un mensaje se guarda
/// antes de salir y sigue intentando solo (`message_outbox.dart`).
const Set<String> _durableElsewhereTables = {'messages'};

const Map<String, String> _tableLabels = {
  'customers': 'Cliente',
  'customer_addresses': 'Dirección del cliente',
  'sales_invoices': 'Venta',
  'sales_invoice_items': 'Línea de venta',
  'sales_payments': 'Pago de venta',
  'attendances': 'Asistencia',
  'loyalty': 'Puntos del cliente',
  'products': 'Producto',
  'product_categories': 'Categoría',
  'purchase_invoices': 'Compra',
  'purchase_payments': 'Pago a proveedor',
  'expenses': 'Gasto',
  'suppliers': 'Proveedor',
  'bikes': 'Bicicleta',
  'bike_events': 'Ficha de la bici',
  'mechanic_jobs': 'Trabajo',
  'mechanic_job_items': 'Línea del trabajo',
  'smart_tasks': 'Tarea',
  'stock_movements': 'Movimiento de stock',
  'employees': 'Trabajador',
  'website_pages': 'Página del sitio',
  'website_blocks': 'Bloque del sitio',
  'website_settings': 'Ajuste del sitio',
};

const Map<String, String> _rpcLabels = {
  'create_atomic_sales_checkout': 'Venta del mesón',
  'register_sales_payment_with_invoice_tax': 'Pago de venta',
  'charge_job_invoice_v1': 'Pago de venta',
  'online_transfer_not_arrived_v1': 'Transferencia que no llegó',
  'count_online_order_shelf_v1': 'Conteo de un pedido web',
  'ensure_sales_invoice_journal_entry': 'Asiento de la venta',
  'create_sales_credit_note': 'Nota de crédito',
  'create_sales_return': 'Devolución',
  'create_billable_invoice_from_mechanic_job': 'Factura del trabajo',
  'bike_photo_set_attach_v1': 'Fotos de la bici',
  'convert_mechanic_job_to_billable': 'Factura del trabajo',
  'adjust_job_quote_v1': 'Presupuesto ajustado',
  'sign_job_reception_v1': 'Firma de la recepción',
  'note_job_arrival_v1': 'Estado al ingresar',
  'save_product_with_specs_v1': 'Producto',
  'save_product_with_specs_v2': 'Producto',
  'save_supplier_contact': 'Contacto del proveedor',
  'create_purchase_goods_receipt': 'Recepción de compra',
  'set_product_on_order_terms_v1': 'Venta a pedido del producto',
  'save_shop_manual_entry_v1': 'Regla del manual',
  'review_shop_manual_entry_v1': 'Regla del manual',
  'answer_shop_manual_question_v1': 'Respuesta del manual',
  'record_cash_count_v1': 'Conteo de caja',
  'stock_count_save_v1': 'Conteo de la bodega',
  'supplier_order_receive_v1': 'Caja de un proveedor',
  'supplier_order_close_v1': 'Pedido que no viene',
  'supplier_due_close_v1': 'Lo que debe un proveedor',
  'supplier_quote_drop_v1': 'Cotización de un proveedor',
  'supplier_transfer_note_v1': 'Transferencia a un proveedor',
  'supplier_transfer_undo_v1': 'Transferencia a un proveedor',
  'supplier_transfer_use_v1': 'Transferencia a un proveedor',
  'supplier_transfer_proof_v1': 'Comprobante de una transferencia',
  'supplier_order_pack_v1': 'Paquete de un proveedor',
  'follow_aliexpress_order_v1': 'Compra de AliExpress',
  'aliexpress_find_decide_v1': 'Publicación de AliExpress',
  'purchase_option_say_v1': 'Publicación de AliExpress',
  'purchase_lesson_retire_v1': 'Lo aprendido al comprar',
  'job_part_decide_v1': 'Repuesto del trabajo',
  'job_part_tell_v1': 'Fecha dicha al cliente',
  'record_freight_expense_v1': 'Flete',
  'save_expense_aggregate': 'Gasto',
  'remove_expense_v1': 'Gasto eliminado',
  'accept_month_v1': 'Cierre del mes',
  'set_bike_maintenance_reminder_v1': 'Aviso de mantención',
  'save_planned_bill_v1': 'Pago que viene',
  'settle_bill_v1': 'Pago hecho',
  'undo_bill_settlement_v1': 'Pago deshecho',
  'wages_paid_v1': 'Sueldos pagados',
  'wages_unpaid_v1': 'Sueldos pagados',
  // Lo que se le pasa a Claude en «Hoy» y lo que se aprueba de él
  // (20261231218000).
  'today_claude_take_v1': 'Encargo a Claude',
  'today_claude_drop_v1': 'Encargo a Claude',
  'today_claude_quote_add_v1': 'Presupuesto de Claude',
  'today_claude_quote_undo_v1': 'Presupuesto de Claude',
  'undo_change_v1': 'Cambio deshecho',
};

/// Clasifica [method] + [url] con su cuerpo. Nunca lanza: lo que no reconoce es
/// un alta, el caso más prudente.
RequestSafety classifyRequest(
  String method,
  Uri url, {
  Map<String, String> headers = const {},
  List<int> body = const [],
}) {
  final verb = method.toUpperCase();
  final path = url.path;
  final resourceKey = '$verb ${url.path}${url.hasQuery ? '?${url.query}' : ''}';
  final json = _decodeObject(body);

  if (path.contains('/auth/v1/')) {
    return RequestSafety(
      effect: verb == 'GET' ? RequestEffect.read : RequestEffect.auth,
      resourceKey: resourceKey,
      label: 'Sesión',
    );
  }
  if (path.contains('/functions/v1/')) {
    final name = path.split('/functions/v1/').last.split('/').first;
    return RequestSafety(
      effect: RequestEffect.function,
      resourceKey: resourceKey,
      label: 'Envío ($name)',
      rpcName: name,
    );
  }
  if (path.contains('/storage/v1/')) {
    final upsert = _header(headers, 'x-upsert')?.toLowerCase() == 'true';
    final signing = path.contains('/storage/v1/object/sign/') ||
        path.contains('/storage/v1/object/list/');
    final effect = verb == 'GET' || verb == 'HEAD' || signing
        ? RequestEffect.read
        : (verb == 'DELETE' || verb == 'PUT' || upsert)
            ? RequestEffect.repeatableWrite
            : RequestEffect.insert;
    return RequestSafety(
      effect: effect,
      resourceKey: resourceKey,
      label: 'Archivo',
      // Las seis fotos de un ingreso se mandan juntas y la ficha ofrece
      // reintentar: un corte no puede decir «6 cambios sin guardar». La de un
      // producto para la tienda, igual.
      notAChange:
          path.contains('/bike-intake/') || path.contains('/store-photo-'),
    );
  }

  final restIndex = path.indexOf('/rest/v1/');
  if (restIndex < 0) {
    final read = verb == 'GET' || verb == 'HEAD' || verb == 'OPTIONS';
    return RequestSafety(
      effect: read ? RequestEffect.read : RequestEffect.insert,
      resourceKey: resourceKey,
      label: 'Cambio',
    );
  }
  final rest = path.substring(restIndex + '/rest/v1/'.length);

  if (rest.startsWith('rpc/')) {
    final rpc = rest.substring('rpc/'.length).split('/').first;
    final key = _idempotencyKeyOf(json);
    final label = _rpcLabels[rpc] ?? 'Cambio';
    final durable = _durableElsewhereRpcs.contains(rpc);
    if (verb == 'GET' || _isReadRpc(rpc)) {
      return RequestSafety(
        effect: RequestEffect.read,
        resourceKey: resourceKey,
        label: label,
        rpcName: rpc,
      );
    }
    return RequestSafety(
      effect: key != null ? RequestEffect.keyedCommand : RequestEffect.insert,
      resourceKey: resourceKey,
      label: label,
      rpcName: rpc,
      idempotencyKey: key,
      detail: _detailOf(json),
      durableElsewhere: durable,
      versionGuarded: _expectsVersion(json),
      notAChange: _notChangeRpcs.contains(rpc),
    );
  }

  final table = rest.split('/').first;
  final label = _tableLabels[table] ?? 'Cambio';
  if (verb == 'GET' || verb == 'HEAD' || verb == 'OPTIONS') {
    return RequestSafety(
      effect: RequestEffect.read,
      resourceKey: resourceKey,
      label: label,
      table: table,
    );
  }
  final prefer = _header(headers, 'prefer')?.toLowerCase() ?? '';
  final upsert = prefer.contains('resolution=merge-duplicates') ||
      prefer.contains('resolution=ignore-duplicates');
  final repeatable =
      verb == 'PATCH' || verb == 'DELETE' || verb == 'PUT' || upsert;
  final identity = verb == 'POST' && !upsert ? rowIdentityOf(body) : null;
  return RequestSafety(
    effect: repeatable
        ? RequestEffect.repeatableWrite
        : identity != null
            ? RequestEffect.identifiedInsert
            : RequestEffect.insert,
    resourceKey: resourceKey,
    label: label,
    table: table,
    idempotencyKey: identity?.value,
    identityColumn: identity?.column,
    detail: _detailOf(json),
    durableElsewhere: _durableElsewhereTables.contains(table),
    notAChange: _notChangeTables.contains(table),
  );
}

final RegExp _uuidShape = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// La identidad con que nace la fila (o el lote) de un alta: su
/// `idempotency_key` si la trae (la llave que el dueño sostiene entre
/// intentos), si no su `id` con forma de uuid. Un lote la tiene sólo si todas
/// sus filas la tienen; entonces vale la de la primera, porque PostgREST
/// inserta el lote entero o nada.
({String column, String value})? rowIdentityOf(List<int> body) {
  if (body.isEmpty || body.length > 512 * 1024) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(body));
  } catch (_) {
    return null;
  }
  final rows = decoded is List ? decoded : [decoded];
  if (rows.isEmpty) return null;
  ({String column, String value})? first;
  for (final row in rows) {
    if (row is! Map) return null;
    final identity = _identityOfRow(row);
    if (identity == null) return null;
    first ??= identity;
  }
  return first;
}

({String column, String value})? _identityOfRow(Map<Object?, Object?> row) {
  final key = row['idempotency_key'];
  if (key is String && key.trim().isNotEmpty) {
    return (column: 'idempotency_key', value: key.trim());
  }
  final id = row['id'];
  if (id is String && _uuidShape.hasMatch(id.trim())) {
    return (column: 'id', value: id.trim());
  }
  return null;
}

/// Un parámetro `p_expected_…` con valor: el comando sólo se aplica sobre esa
/// versión del registro.
bool _expectsVersion(Map<String, Object?>? json) {
  if (json == null) return false;
  for (final entry in json.entries) {
    if (!entry.key.startsWith('p_expected_')) continue;
    final value = entry.value;
    if (value == null) continue;
    if (value is String && value.trim().isEmpty) continue;
    return true;
  }
  return false;
}

bool _isReadRpc(String rpc) {
  if (_writesDespiteReadName.contains(rpc)) return false;
  if (_readsWithoutReadName.contains(rpc)) return true;
  return _readPrefixes.any(rpc.startsWith);
}

String? _idempotencyKeyOf(Map<String, Object?>? json) {
  if (json == null) return null;
  for (final param in requestIdempotencyKeyParams) {
    final value = json[param];
    if (value == null) continue;
    final text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }
  return null;
}

/// Un dato que la persona reconoce: el nombre, la razón social, el monto.
String? _detailOf(Object? json) {
  final row = json is List && json.isNotEmpty ? json.first : json;
  if (row is! Map) return null;
  const names = [
    'p_customer_name',
    'name',
    'nombre',
    'title',
    'p_name',
    'full_name',
    'business_name',
    'invoice_number',
    'p_reference',
    'reference',
  ];
  for (final key in names) {
    final value = row[key];
    if (value is String && value.trim().isNotEmpty) {
      final text = value.trim();
      return text.length > 60 ? '${text.substring(0, 57)}…' : text;
    }
  }
  const amounts = ['p_amount', 'amount', 'total', 'p_total'];
  for (final key in amounts) {
    final value = row[key];
    if (value is num && value > 0) return _money(value);
  }
  return null;
}

String _money(num value) {
  final digits = value.round().abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return '\$ ${value < 0 ? '-' : ''}$buffer';
}

Map<String, Object?>? _decodeObject(List<int> body) {
  if (body.isEmpty || body.length > 512 * 1024) return null;
  try {
    final decoded = jsonDecode(utf8.decode(body, allowMalformed: false));
    if (decoded is Map) return Map<String, Object?>.from(decoded);
    if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
      return Map<String, Object?>.from(decoded.first as Map);
    }
  } catch (_) {
    // Un cuerpo que no es JSON (una foto, un formulario) no tiene llave.
  }
  return null;
}

String? _header(Map<String, String> headers, String name) {
  for (final entry in headers.entries) {
    if (entry.key.toLowerCase() == name) return entry.value;
  }
  return null;
}
