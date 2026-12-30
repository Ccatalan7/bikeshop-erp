import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:intl/intl.dart';
import '../../modules/messaging/services/messaging_service.dart';
import '../../modules/messaging/utils/unsent_after_greeting.dart';
import '../../modules/sales/models/sales_models.dart';
import '../../modules/bikeshop/models/bikeshop_models.dart';
import '../services/tenant_service.dart';
import '../services/whatsapp_send_receipt.dart';
import 'whatsapp_pending_send_store.dart';
import '../widgets/whatsapp_web_viewer.dart';
import 'supabase_functions_region.dart';
import '../utils/contact_greeting.dart';

export '../services/whatsapp_send_receipt.dart';

const Set<String> _compoundWhatsAppGivenNames = {
  'ana maria',
  'ana paula',
  'ana sofia',
  'carmen gloria',
  'francisco javier',
  'jorge luis',
  'jose antonio',
  'jose carlos',
  'jose francisco',
  'jose ignacio',
  'jose luis',
  'jose manuel',
  'jose maria',
  'jose miguel',
  'jose pablo',
  'juan antonio',
  'juan carlos',
  'juan francisco',
  'juan ignacio',
  'juan jose',
  'juan luis',
  'juan manuel',
  'juan miguel',
  'juan pablo',
  'juan sebastian',
  'luis alberto',
  'luis enrique',
  'luis felipe',
  'luis miguel',
  'luz maria',
  'marco antonio',
  'maria angelica',
  'maria carolina',
  'maria elena',
  'maria fernanda',
  'maria ignacia',
  'maria isabel',
  'maria jesus',
  'maria jose',
  'maria paz',
  'maria soledad',
  'maria teresa',
  'miguel angel',
  'pedro pablo',
  'rosa maria',
};

String _foldWhatsAppNameToken(String value) => value
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ü', 'u');

/// Cómo saludamos a alguien en una plantilla: por su nombre, no por su
/// nombre completo. La regla no es «la primera palabra» —conserva compuestos
/// como «José Luis»— y por eso vive en un solo lugar.
///
/// Dejó de ser sólo-para-pruebas el 2026-08-21: la previsualización del
/// asistente tiene que usar exactamente esta función, porque si la revisión
/// dice «Cirilo Marte» y el mensaje sale «Cirilo», la revisión no sirve.
String resolveWhatsAppTemplateGreetingName(String fullName) {
  final parts = fullName
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList(growable: false);
  if (parts.length <= 1) return parts.isEmpty ? '' : parts.first;

  final firstPair = '${_foldWhatsAppNameToken(parts[0])} '
      '${_foldWhatsAppNameToken(parts[1])}';
  final preservesCompoundName =
      parts.length >= 3 && _compoundWhatsAppGivenNames.contains(firstPair);
  final hasTwoGivenNames = parts.length >= 4 &&
      !const {'de', 'del', 'la', 'las', 'los'}
          .contains(_foldWhatsAppNameToken(parts[1]));

  return preservesCompoundName || hasTwoGivenNames
      ? '${parts[0]} ${parts[1]}'
      : parts.first;
}

/// La marca con que la app le dice a `whatsapp-send` que el primer
/// parámetro ya es el saludo elegido en la ficha del contacto («Cómo
/// saludarle», 20261119200000) y que no lo recorte con la regla de nombres.
/// Sin ella el servidor normaliza, como siempre lo hizo con las apps que
/// mandan el nombre completo.
const String whatsAppGreetingNameSourceKey = 'greeting_name_source';
const String whatsAppGreetingFromContactPreference = 'contact_preference';

enum WhatsAppTemplatePurpose {
  firstContact,
  jobUpdate,
  readyForPickup,
  quoteFollowUp,
  supplierIntroduction,
  supplierGreeting,
  supplierResumeContact,
  supplierAskForNews,
  supplierPendingPurchase,
}

enum WhatsAppTemplateAudience { customer, supplier }

enum WhatsAppMessageCategory { utility, marketing, authentication }

enum WhatsAppTemplateParameterLayout {
  contactAndAgent,
  contactAndBusiness,
  contactOnly,
}

class WhatsAppTemplateOption {
  final WhatsAppTemplatePurpose purpose;
  final String key;
  final String label;
  final String description;
  final String defaultTemplateName;
  final String defaultLanguage;
  final String templateNameSettingKey;
  final String templateLanguageSettingKey;
  final IconData icon;
  final WhatsAppTemplateAudience audience;
  final WhatsAppMessageCategory category;
  final WhatsAppTemplateParameterLayout parameterLayout;
  final bool requiresAgentName;

  const WhatsAppTemplateOption({
    required this.purpose,
    required this.key,
    required this.label,
    required this.description,
    required this.defaultTemplateName,
    required this.defaultLanguage,
    required this.templateNameSettingKey,
    required this.templateLanguageSettingKey,
    required this.icon,
    required this.audience,
    required this.category,
    required this.parameterLayout,
    this.requiresAgentName = false,
  });

  bool get isSupplier => audience == WhatsAppTemplateAudience.supplier;

  /// El texto tiene que ser **literalmente** el cuerpo que Meta aprobó, en
  /// `supabase/functions/_shared/whatsapp_templates.ts`. No es una redacción
  /// nuestra: es la copia local de algo que ya está publicado.
  ///
  /// El 2026-08-21 estas tres llevaban tilde —«está lista», «actualización»,
  /// «aprobación»— y los cuerpos aprobados no la llevan. El cliente recibía una
  /// cosa y la bandeja del taller archivaba otra. Se comprobó con un envío real
  /// al teléfono del dueño: llegó sin tildes.
  String renderPreview({
    required String contactName,
    required String businessName,
    String? agentName,
  }) {
    final greetingName = _greetingFor(contactName);
    final normalizedSender =
        agentName == null ? '' : resolveWhatsAppTemplateGreetingName(agentName);
    final sender =
        normalizedSender.isNotEmpty ? normalizedSender : 'parte del equipo';

    return switch (purpose) {
      WhatsAppTemplatePurpose.firstContact =>
        'Hola $greetingName, hablas con $sender de Viñabike. Te escribo por el servicio de tu bicicleta.',
      WhatsAppTemplatePurpose.jobUpdate =>
        'Hola $greetingName, tenemos una actualización sobre tu bicicleta en $businessName. Responde este mensaje para continuar la conversación.',
      WhatsAppTemplatePurpose.readyForPickup =>
        'Hola $greetingName, tu bicicleta está lista para retiro en $businessName. Responde este mensaje si necesitas coordinar algo.',
      WhatsAppTemplatePurpose.quoteFollowUp =>
        'Hola $greetingName, necesitamos tu respuesta sobre un presupuesto o aprobación pendiente en $businessName. Responde este mensaje para continuar.',
      WhatsAppTemplatePurpose.supplierIntroduction =>
        'Hola $greetingName, buen día. Soy $sender, del equipo de Viñabike en Viña del Mar, razón social NEWEN SpA. Con nuestro equipo estamos usando este nuevo número para comunicarnos con nuestros proveedores, así que quería presentarme y confirmar que podemos coordinarnos por aquí para compras, cotizaciones, documentos y despachos.\n\nQuedo atento. Saludos.',
      WhatsAppTemplatePurpose.supplierGreeting =>
        'Hola $greetingName, buen día.',
      WhatsAppTemplatePurpose.supplierResumeContact =>
        'Hola $greetingName, buen día. Cuando puedas me hablas, porfa. Quedo atento. Saludos.',
      WhatsAppTemplatePurpose.supplierAskForNews =>
        'Hola $greetingName, buen día. Cuando puedas me cuentas si hay alguna novedad, porfa. Quedo atento. Saludos.',
      WhatsAppTemplatePurpose.supplierPendingPurchase =>
        'Hola $greetingName, buen día. Te escribo para seguir con el pedido que tenemos pendiente. Cuando puedas me hablas, porfa. Quedo atento, saludos.',
    };
  }

  /// Quien llama ya pasa el saludo resuelto ([WhatsAppService.templateGreeting]):
  /// el que eligió la ficha del contacto o del cliente, o su primer nombre.
  /// Va tal cual; el servidor no lo vuelve a recortar.
  String _greetingFor(String contactName) =>
      normalizeContactGreeting(contactName);

  List<String> bodyParameters({
    required String contactName,
    required String businessName,
    String? agentName,
  }) {
    final normalizedContact = _greetingFor(contactName);
    if (normalizedContact.isEmpty) {
      throw ArgumentError.value(
        contactName,
        'contactName',
        'El nombre del contacto no puede estar vacío',
      );
    }

    // Quien escribe se presenta como se presenta una persona: por su nombre.
    // Se usa la MISMA regla que para el cliente, que conserva compuestos como
    // «José Luis» y deja fuera el apellido.
    final normalizedAgent = agentName == null
        ? null
        : resolveWhatsAppTemplateGreetingName(agentName);
    if (requiresAgentName &&
        (normalizedAgent == null || normalizedAgent.isEmpty)) {
      throw ArgumentError.value(
        agentName,
        'agentName',
        'La plantilla requiere el nombre del usuario conectado',
      );
    }
    return switch (parameterLayout) {
      WhatsAppTemplateParameterLayout.contactAndAgent => [
          normalizedContact,
          normalizedAgent?.isNotEmpty == true
              ? normalizedAgent!
              : 'parte del equipo',
        ],
      WhatsAppTemplateParameterLayout.contactAndBusiness => [
          normalizedContact,
          businessName.trim(),
        ],
      WhatsAppTemplateParameterLayout.contactOnly => [normalizedContact],
    };
  }
}

class WhatsAppTemplateReviewStatus {
  final String status;
  final String? category;
  final String? rejectedReason;

  const WhatsAppTemplateReviewStatus({
    required this.status,
    this.category,
    this.rejectedReason,
  });

  bool get isApproved => status == 'APPROVED';

  factory WhatsAppTemplateReviewStatus.fromMap(Map<dynamic, dynamic> data) {
    String? normalized(String key) {
      final value = data[key]?.toString().trim();
      return value == null || value.isEmpty ? null : value.toUpperCase();
    }

    return WhatsAppTemplateReviewStatus(
      status: normalized('status') ?? 'UNKNOWN',
      category: normalized('category'),
      rejectedReason: normalized('rejected_reason'),
    );
  }
}

/// WhatsApp messaging service for customer communication
/// Sends through WhatsApp Cloud API and falls back to manual WhatsApp Web if needed.
class WhatsAppService {
  static final WhatsAppService _instance = WhatsAppService._internal();
  static const String firstContactTemplateName =
      'seguimiento_servicio_bicicleta';
  static const String firstContactTemplateLanguage = 'es_CL';
  static const String firstContactTemplateNameSettingKey =
      'whatsapp_first_contact_template_name';
  static const String firstContactTemplateLanguageSettingKey =
      'whatsapp_first_contact_template_language';

  /// La plantilla con el PDF en el encabezado: la única forma de mandarle un
  /// archivo a quien no escribió en las últimas 24 h. Nombre, idioma y texto
  /// son los de `supabase/functions/_shared/whatsapp_templates.ts`; el
  /// servidor arma el encabezado con el archivo ya validado. Meta sólo acepta
  /// PDF en un encabezado de documento.
  static const String documentTemplateName = 'documento_adjunto_v1';

  /// El pedido de reseña de Google que la base manda sola después de una
  /// entrega (`process_whatsapp_review_requests_v1`). Desde 20261107120000
  /// lleva el botón «Dejar una reseña» apenas Meta aprueba esta plantilla;
  /// mientras tanto sale [reviewRequestFallbackTemplateName], con el link en
  /// el texto. Su texto vive en
  /// `supabase/functions/_shared/whatsapp_templates.ts`.
  ///
  /// Desde el 2026-11-08 la preferida es la `_v3`, que nombra la bici del
  /// cliente; mientras Meta la revisa sale la `_v2`.
  static const String reviewRequestTemplateName = 'resena_google_v3';
  static const String reviewRequestFallbackTemplateName = 'resena_google_v2';

  /// El código con que una cuenta del portal confirma su teléfono
  /// (`customer-phone-verification`, 20261105010000). Plantilla de
  /// autenticación: Meta fija su texto.
  static const String phoneVerificationTemplateName = 'codigo_verificacion_v1';

  /// Los avisos del taller al cliente que manda la base sola
  /// (`process_workshop_customer_notices_v1`, 20261105130000): recibida,
  /// presupuesto listo, lista para retirar y entregada. Desde 20261107120000
  /// llevan título, pie y un botón a la ficha del cliente («Listo para
  /// retirar», además, el mapa del taller); mientras Meta revisa cada una
  /// sale su `_v1`, con el link en el texto. Su texto vive en
  /// `supabase/functions/_shared/whatsapp_templates.ts`.
  static const String workshopReceivedTemplateName = 'taller_recibida_v2';
  static const String workshopQuoteReadyTemplateName = 'taller_presupuesto_v2';
  static const String workshopReadyTemplateName = 'taller_lista_v3';
  static const String workshopDeliveredTemplateName = 'taller_entregada_v2';

  /// «Lista para retirar» con el mapa y «Te esperamos …»: Meta la dejó como
  /// MARKETING al crearla y un aviso sale sólo con una de servicio
  /// (20261107140000); la `_v3` dice lo mismo con palabras de retiro.
  static const String workshopReadyV2TemplateName = 'taller_lista_v2';

  /// El presupuesto y el comprobante en PDF arriba del aviso
  /// (20261107130000): salen cuando la tienda ya dibuja los PDF y el trabajo
  /// puede llevarlo; si no, la `_v2` con botón.
  static const String workshopQuotePdfTemplateName =
      'taller_presupuesto_pdf_v1';
  static const String workshopDeliveredPdfTemplateName =
      'taller_entregada_pdf_v1';
  static const String workshopReceivedV1TemplateName = 'taller_recibida_v1';
  static const String workshopQuoteReadyV1TemplateName =
      'taller_presupuesto_v1';
  static const String workshopReadyV1TemplateName = 'taller_lista_v1';
  static const String workshopDeliveredV1TemplateName = 'taller_entregada_v1';

  /// Los avisos con trato humano (dueño, 2026-11-08: «el contacto humano con
  /// el cliente es lo primero»): nombran la bici en vez del número de
  /// trabajo, y el presupuesto ya no dice el monto. La base los prefiere
  /// apenas Meta los aprueba; mientras tanto salen los de arriba.
  static const String workshopReceivedV3TemplateName = 'taller_recibida_v3';
  static const String workshopQuotePdfV2TemplateName =
      'taller_presupuesto_pdf_v2';
  static const String workshopReadyV4TemplateName = 'taller_lista_v4';
  static const String workshopDeliveredPdfV2TemplateName =
      'taller_entregada_pdf_v2';

  /// El presupuesto en dos toques (2026-12-02): «Revisar y aprobar» manda el
  /// resumen y sólo «Sí, apruebo» aprueba. Sale donde
  /// `company_settings.workshop_quote_review_step` lo enciende.
  static const String workshopQuotePdfV3TemplateName =
      'taller_presupuesto_pdf_v3';

  /// La v3 con el texto que dice dónde está el PDF (dueño, 2026-12-02:
  /// WhatsApp muestra el archivo arriba sin ícono y «no queda claro dónde
  /// apretar»). La base la prefiere a la v3 apenas Meta la aprueba.
  static const String workshopQuotePdfV4TemplateName =
      'taller_presupuesto_pdf_v4';

  /// El comprobante que pregunta si quiere el aviso de la próxima mantención, y
  /// ese aviso (20261218015000). Salen donde
  /// `company_settings.maintenance_reminder` los enciende.
  static const String workshopDeliveredPdfV3TemplateName =
      'taller_entregada_pdf_v3';
  static const String workshopMaintenanceTemplateName = 'taller_mantencion_v1';

  /// Para cuándo llega lo que espera su trabajo, y si se atrasó
  /// (20261218032000). Salen donde `company_settings.job_parts_tell` los
  /// enciende.
  static const String workshopPartOrderedTemplateName =
      'taller_repuesto_pedido_v1';
  static const String workshopPartLateTemplateName =
      'taller_repuesto_atraso_v1';

  /// La recepción que el cliente acepta (20261224020000): el PDF con «Acepto
  /// las condiciones», su copia cuando firmó en el taller, «Lista» con el último
  /// día sin costo y el aviso antes del bodegaje. Salen donde
  /// `company_settings.workshop_reception_mode` los enciende.
  static const String workshopReceptionPdfTemplateName =
      'taller_recepcion_pdf_v1';

  /// La que además abre la página para firmar con el dedo (20261224080000).
  static const String workshopReceptionPdfV2TemplateName =
      'taller_recepcion_pdf_v2';
  static const String workshopReceptionSignedTemplateName =
      'taller_recepcion_firmada_v1';
  static const String workshopReadyV5TemplateName = 'taller_lista_v5';
  static const String workshopStorageNoticeTemplateName =
      'taller_bodegaje_aviso_v2';
  static const List<String> workshopNoticeTemplateNames = [
    workshopReceptionPdfV2TemplateName,
    workshopReceptionPdfTemplateName,
    workshopReceptionSignedTemplateName,
    workshopReadyV5TemplateName,
    workshopStorageNoticeTemplateName,
    workshopReceivedV3TemplateName,
    workshopQuotePdfV4TemplateName,
    workshopQuotePdfV3TemplateName,
    workshopQuotePdfV2TemplateName,
    workshopReadyV4TemplateName,
    workshopDeliveredPdfV3TemplateName,
    workshopMaintenanceTemplateName,
    workshopPartOrderedTemplateName,
    workshopPartLateTemplateName,
    workshopDeliveredPdfV2TemplateName,
    workshopQuotePdfTemplateName,
    workshopDeliveredPdfTemplateName,
    workshopReceivedTemplateName,
    workshopQuoteReadyTemplateName,
    workshopReadyTemplateName,
    workshopReadyV2TemplateName,
    workshopDeliveredTemplateName,
    workshopReceivedV1TemplateName,
    workshopQuoteReadyV1TemplateName,
    workshopReadyV1TemplateName,
    workshopDeliveredV1TemplateName,
  ];
  static const String documentTemplateLanguage = 'es_CL';

  /// El texto literal que recibe [contactName] junto al PDF. Con
  /// [greetingIsChosen] —el saludo de la ficha del contacto o del cliente—
  /// [contactName] ya es el saludo y va tal cual; si no, su primer nombre.
  static String documentTemplatePreview(
    String contactName, {
    bool greetingIsChosen = false,
  }) =>
      'Hola ${_documentGreeting(contactName, greetingIsChosen)}, te enviamos '
      'el documento adjunto desde Viñabike. Si tienes dudas, responde este '
      'mensaje.';

  static String _documentGreeting(String contactName, bool greetingIsChosen) =>
      templateGreeting(contactName, chosen: greetingIsChosen);

  /// El saludo que va en una plantilla: [name] tal cual si ya es el que se
  /// eligió en la ficha («Cómo saludarle», 20261119200000 y 20261121200000);
  /// si no, su primer nombre, que es lo que se usa cuando nadie eligió.
  /// Antes el cliente iba con una regla de nombres compuestos que el servidor
  /// aplicaba otra vez: la vista previa decía «José Luis» y llegaba «José».
  static String templateGreeting(String name, {required bool chosen}) => chosen
      ? normalizeContactGreeting(name)
      : contactGreetingName(
          fullName: name,
          style: ContactGreetingStyle.firstName,
        );
  static const List<WhatsAppTemplateOption> customerTemplateOptions = [
    WhatsAppTemplateOption(
      purpose: WhatsAppTemplatePurpose.firstContact,
      key: 'first_contact',
      label: 'Primer contacto',
      description: 'Abre una conversación nueva con el cliente.',
      defaultTemplateName: firstContactTemplateName,
      defaultLanguage: firstContactTemplateLanguage,
      templateNameSettingKey: firstContactTemplateNameSettingKey,
      templateLanguageSettingKey: firstContactTemplateLanguageSettingKey,
      icon: Icons.waving_hand_outlined,
      audience: WhatsAppTemplateAudience.customer,
      category: WhatsAppMessageCategory.utility,
      parameterLayout: WhatsAppTemplateParameterLayout.contactAndAgent,
    ),
    WhatsAppTemplateOption(
      purpose: WhatsAppTemplatePurpose.jobUpdate,
      key: 'job_update',
      label: 'Actualización de taller',
      description: 'Reabre una conversación por una actualización del trabajo.',
      defaultTemplateName: 'actualizacion_servicio_bicicleta',
      defaultLanguage: firstContactTemplateLanguage,
      templateNameSettingKey: 'whatsapp_job_update_template_name',
      templateLanguageSettingKey: 'whatsapp_job_update_template_language',
      icon: Icons.build_outlined,
      audience: WhatsAppTemplateAudience.customer,
      category: WhatsAppMessageCategory.utility,
      parameterLayout: WhatsAppTemplateParameterLayout.contactAndBusiness,
    ),
    WhatsAppTemplateOption(
      purpose: WhatsAppTemplatePurpose.readyForPickup,
      key: 'ready_for_pickup',
      label: 'Lista para retiro',
      description: 'Avisa que la bicicleta está lista o requiere coordinación.',
      defaultTemplateName: 'bicicleta_lista_retiro',
      defaultLanguage: firstContactTemplateLanguage,
      templateNameSettingKey: 'whatsapp_ready_pickup_template_name',
      templateLanguageSettingKey: 'whatsapp_ready_pickup_template_language',
      icon: Icons.task_alt_outlined,
      audience: WhatsAppTemplateAudience.customer,
      category: WhatsAppMessageCategory.utility,
      parameterLayout: WhatsAppTemplateParameterLayout.contactAndBusiness,
    ),
    WhatsAppTemplateOption(
      purpose: WhatsAppTemplatePurpose.quoteFollowUp,
      key: 'quote_follow_up',
      // No lleva el presupuesto: sólo pide la respuesta de uno ya enviado.
      // Con el nombre anterior («Presupuesto / aprobación») se mandó como si
      // fuera el presupuesto y el cliente contestó que no le había llegado
      // (2026-11-30). El presupuesto sale con «Enviar presupuesto».
      label: 'Recordar presupuesto enviado',
      description: 'Pide respuesta sobre un presupuesto que ya se le envió.',
      defaultTemplateName: 'seguimiento_presupuesto_bicicleta',
      defaultLanguage: firstContactTemplateLanguage,
      templateNameSettingKey: 'whatsapp_quote_follow_up_template_name',
      templateLanguageSettingKey: 'whatsapp_quote_follow_up_template_language',
      icon: Icons.request_quote_outlined,
      audience: WhatsAppTemplateAudience.customer,
      category: WhatsAppMessageCategory.utility,
      parameterLayout: WhatsAppTemplateParameterLayout.contactAndBusiness,
    ),
  ];

  static const List<WhatsAppTemplateOption> supplierTemplateOptions = [
    WhatsAppTemplateOption(
      purpose: WhatsAppTemplatePurpose.supplierIntroduction,
      key: 'supplier_introduction',
      label: 'Presentación / nuevo número',
      description: 'Presenta este número y al usuario que inició sesión.',
      defaultTemplateName: 'proveedor_presentacion_nuevo_numero_v1',
      defaultLanguage: firstContactTemplateLanguage,
      templateNameSettingKey: 'whatsapp_supplier_introduction_template_name',
      templateLanguageSettingKey:
          'whatsapp_supplier_introduction_template_language',
      icon: Icons.waving_hand_outlined,
      audience: WhatsAppTemplateAudience.supplier,
      category: WhatsAppMessageCategory.marketing,
      parameterLayout: WhatsAppTemplateParameterLayout.contactAndAgent,
      requiresAgentName: true,
    ),
    WhatsAppTemplateOption(
      purpose: WhatsAppTemplatePurpose.supplierGreeting,
      key: 'supplier_greeting',
      label: 'Hola, buen día',
      description: 'Un saludo breve para volver a abrir la conversación.',
      defaultTemplateName: 'proveedor_saludo_v1',
      defaultLanguage: firstContactTemplateLanguage,
      templateNameSettingKey: 'whatsapp_supplier_greeting_template_name',
      templateLanguageSettingKey:
          'whatsapp_supplier_greeting_template_language',
      icon: Icons.chat_bubble_outline,
      audience: WhatsAppTemplateAudience.supplier,
      category: WhatsAppMessageCategory.marketing,
      parameterLayout: WhatsAppTemplateParameterLayout.contactOnly,
    ),
    WhatsAppTemplateOption(
      purpose: WhatsAppTemplatePurpose.supplierResumeContact,
      key: 'supplier_resume_contact',
      label: 'Retomar contacto',
      description: 'Pide que te escriban cuando puedan.',
      defaultTemplateName: 'proveedor_retomar_contacto_v1',
      defaultLanguage: firstContactTemplateLanguage,
      templateNameSettingKey: 'whatsapp_supplier_resume_template_name',
      templateLanguageSettingKey: 'whatsapp_supplier_resume_template_language',
      icon: Icons.forum_outlined,
      audience: WhatsAppTemplateAudience.supplier,
      category: WhatsAppMessageCategory.marketing,
      parameterLayout: WhatsAppTemplateParameterLayout.contactOnly,
    ),
    WhatsAppTemplateOption(
      purpose: WhatsAppTemplatePurpose.supplierAskForNews,
      key: 'supplier_ask_for_news',
      label: 'Consultar novedades',
      description: 'Pregunta de forma casual si hay alguna novedad.',
      defaultTemplateName: 'proveedor_consulta_novedades_v1',
      defaultLanguage: firstContactTemplateLanguage,
      templateNameSettingKey: 'whatsapp_supplier_news_template_name',
      templateLanguageSettingKey: 'whatsapp_supplier_news_template_language',
      icon: Icons.mark_chat_unread_outlined,
      audience: WhatsAppTemplateAudience.supplier,
      category: WhatsAppMessageCategory.marketing,
      parameterLayout: WhatsAppTemplateParameterLayout.contactOnly,
    ),
    WhatsAppTemplateOption(
      purpose: WhatsAppTemplatePurpose.supplierPendingPurchase,
      key: 'supplier_pending_purchase',
      label: 'Pedido pendiente',
      description: 'Retoma el pedido que sigue pendiente.',
      defaultTemplateName: 'proveedor_pedido_pendiente_v3',
      defaultLanguage: firstContactTemplateLanguage,
      templateNameSettingKey:
          'whatsapp_supplier_pending_purchase_template_name',
      templateLanguageSettingKey:
          'whatsapp_supplier_pending_purchase_template_language',
      icon: Icons.shopping_cart_outlined,
      audience: WhatsAppTemplateAudience.supplier,
      category: WhatsAppMessageCategory.utility,
      parameterLayout: WhatsAppTemplateParameterLayout.contactOnly,
    ),
  ];

  /// Backwards-compatible customer option list for existing call sites.
  static const List<WhatsAppTemplateOption> templateOptions =
      customerTemplateOptions;

  static List<WhatsAppTemplateOption> templateOptionsForConversation({
    required bool isSupplier,
  }) {
    return isSupplier ? supplierTemplateOptions : customerTemplateOptions;
  }

  factory WhatsAppService() => _instance;
  WhatsAppService._internal();

  final SupabaseClient _client = Supabase.instance.client;

  final _currencyFormat = NumberFormat.currency(
    symbol: '\$',
    decimalDigits: 0,
    locale: 'es_CL',
  );

  final _dateFormat = DateFormat('dd/MM/yyyy', 'es_CL');

  /// Corrige en Meta el texto de las plantillas cuyo cuerpo aprobado difiere
  /// del que el ERP considera correcto.
  ///
  /// `deploy_defaults` sólo crea lo que falta, así que un cuerpo mal escrito se
  /// queda para siempre: así llegó a producción un «tu bicicleta esta lista»
  /// sin tilde. Editar manda la plantilla de vuelta a revisión de Meta, y
  /// mientras esté pendiente el envío con ese nombre puede fallar.
  Future<
      ({
        List<String> editadas,
        List<String> sinCambios,
        List<String> faltan
      })> syncApprovedTemplateBodies() async {
    final response = await _client.functions.invoke(
      'whatsapp-template-manager',
      headers: kSupabaseFunctionsRegionHeaders,
      body: const {'action': 'sync_bodies'},
    );
    final data = response.data;
    if (data is! Map) {
      throw StateError('Meta no confirmó la sincronización de plantillas.');
    }
    List<String> names(String key) => (data[key] as List? ?? const [])
        .map((item) => item is Map ? '${item['name']}' : '$item')
        .toList(growable: false);
    return (
      editadas: names('edited'),
      sinCambios: names('unchanged'),
      faltan: names('missing'),
    );
  }

  /// Crea en Meta la plantilla de documento. El servidor sube un PDF de
  /// ejemplo —Meta lo exige para revisar un encabezado con archivo— y
  /// devuelve el estado con que quedó, normalmente `PENDING`. Sólo dueño,
  /// administrador o encargado; si ya existe, devuelve su estado actual.
  Future<WhatsAppTemplateReviewStatus> createDocumentTemplateInMeta() =>
      createTemplateInMeta(documentTemplateName);

  /// Crea en Meta una de las plantillas del ERP que todavía no existe allá
  /// (`deploy_defaults` con su nombre) y devuelve el estado con que quedó.
  Future<WhatsAppTemplateReviewStatus> createTemplateInMeta(
    String templateName,
  ) async {
    final FunctionResponse response;
    try {
      response = await _client.functions.invoke(
        'whatsapp-template-manager',
        headers: kSupabaseFunctionsRegionHeaders,
        body: {
          'action': 'deploy_defaults',
          'templateNames': [templateName],
        },
      );
    } on FunctionException catch (error) {
      if (error.status == 403) {
        throw StateError(
          'Sólo el dueño, un administrador o un encargado puede crearla.',
        );
      }
      debugPrint('[WhatsAppTemplates] crear $templateName: '
          '${error.status} ${error.details}');
      throw StateError('Meta no aceptó la plantilla. Vuelve a intentarlo.');
    }
    final data = response.data;
    if (data is Map) {
      for (final key in const ['created', 'skipped']) {
        for (final item in data[key] as List? ?? const []) {
          if (item is! Map) continue;
          final state = key == 'created' ? item['result'] : item['existing'];
          if (state is Map) {
            return WhatsAppTemplateReviewStatus.fromMap({
              'status': 'PENDING',
              ...state,
            });
          }
        }
      }
      debugPrint('[WhatsAppTemplates] crear $templateName: '
          '${data['failed']}');
    }
    throw StateError('Meta no aceptó la plantilla. Vuelve a intentarlo.');
  }

  Future<Map<String, WhatsAppTemplateReviewStatus>>
      getSupplierTemplateReviewStatuses() async {
    final response = await _client.functions.invoke(
      'whatsapp-template-manager',
      headers: kSupabaseFunctionsRegionHeaders,
      body: const {'action': 'list'},
    );
    if (response.status < 200 || response.status >= 300) {
      throw StateError(
        'Meta no pudo confirmar el estado de las plantillas de proveedores.',
      );
    }

    final data = response.data;
    if (data is! Map || data['templates'] is! List) {
      throw const FormatException(
        'La respuesta de Meta no contiene el listado de plantillas.',
      );
    }

    // Se devuelven las de proveedor Y las de cliente. Corregir un texto manda
    // la plantilla a revisión de Meta, y mientras esté pendiente el envío
    // falla con 132001: sin ver ese estado, el taller sólo sabe que «no se
    // pudo enviar» y no por qué ni hasta cuándo.
    final expectedNames = <String>{
      ...supplierTemplateOptions.map((option) => option.defaultTemplateName),
      ...customerTemplateOptions.map((option) => option.defaultTemplateName),
      documentTemplateName,
      reviewRequestTemplateName,
      reviewRequestFallbackTemplateName,
      phoneVerificationTemplateName,
      ...workshopNoticeTemplateNames,
    };
    final statuses = <String, WhatsAppTemplateReviewStatus>{};
    for (final item in data['templates'] as List) {
      if (item is! Map) continue;
      final name = item['name']?.toString().trim();
      final language = item['language']?.toString().trim();
      if (name == null ||
          !expectedNames.contains(name) ||
          language != firstContactTemplateLanguage) {
        continue;
      }
      statuses[name] = WhatsAppTemplateReviewStatus.fromMap(item);
    }
    return statuses;
  }

  /// Format Chilean phone number (remove spaces, dashes, +56 prefix)
  String _formatPhoneNumber(String phone) {
    String cleaned = phone.replaceAll(RegExp(r'[^0-9]'), '');

    if (cleaned.startsWith('56') && cleaned.length > 9) {
      cleaned = cleaned.substring(2);
    }

    if (!cleaned.startsWith('9')) {
      cleaned = '9$cleaned';
    }

    return '56$cleaned';
  }

  /// Nombre, teléfono y negocio de un cliente, para previsualizar y enviar una
  /// plantilla desde el asistente. Vive acá y no en el asistente porque el
  /// teléfono es dato de contacto: el servidor nunca se lo manda al modelo,
  /// sólo le dice si existe.
  /// Incluye el nombre de quien tiene la sesión abierta: las plantillas de
  /// primer contacto se presentan por persona —«hablas con Claudio»— y ese
  /// dato es el segundo parámetro que recibe Meta, no el del negocio.
  /// Trae también el saludo que eligió la ficha del cliente («Cómo
  /// saludarle»): con él va la plantilla.
  Future<
      ({
        String name,
        String greeting,
        String phone,
        String businessName,
        String? agentName,
      })?> customerContactForAssistant(String customerId) async {
    try {
      final tenantId = await TenantService().getTenantId();
      if (tenantId == null || tenantId.isEmpty) return null;
      final row = await _client
          .from('customers')
          .select('name, phone, greeting_style, greeting_custom_name')
          .eq('id', customerId)
          .eq('tenant_id', tenantId)
          .maybeSingle();
      if (row == null) return null;
      final phone = (row['phone'] as String?)?.trim() ?? '';
      final name = (row['name'] as String?)?.trim() ?? '';
      if (phone.isEmpty || name.isEmpty) return null;
      final greeting = usableContactGreetingName(
        fullName: name,
        style: ContactGreetingStyle.fromWire(row['greeting_style']),
        customName: row['greeting_custom_name']?.toString(),
      );
      if (greeting == null) return null;
      return (
        name: name,
        greeting: greeting,
        phone: phone,
        businessName: await _resolveBusinessName(),
        agentName: await _resolveSignedInAgentName(),
      );
    } catch (error) {
      debugPrint('⚠️ No se pudo resolver el contacto del cliente: $error');
      return null;
    }
  }

  /// Nombre de quien tiene la sesión abierta, tal como lo muestra el ERP.
  Future<String?> _resolveSignedInAgentName() async {
    try {
      final userId = _client.auth.currentUser?.id;
      if (userId == null) return null;
      // El nombre visible del operador lo resuelve el mismo servicio que usa
      // la ventana de conversación, para que la plantilla del asistente firme
      // igual que una enviada a mano.
      final info = await MessagingService().getSenderInfo(userId);
      final name = info?['name']?.toString().trim();
      return name == null || name.isEmpty ? null : name;
    } catch (error) {
      debugPrint('⚠️ No se pudo resolver el nombre del usuario: $error');
      return null;
    }
  }

  /// El nombre del negocio tal como aparecerá en la plantilla. Público porque
  /// la previsualización tiene que usar exactamente el mismo valor que el
  /// envío, y ese valor lo resuelve este servicio.
  Future<String> resolveBusinessNameForPreview() => _resolveBusinessName();

  static const Duration _sendSettingsCacheTtl = Duration(minutes: 10);
  static String? _cachedBusinessName;
  static DateTime? _cachedBusinessNameAt;
  static final Map<String, ({String templateName, String templateLanguage})>
      _cachedTemplateSettings = {};
  static final Map<String, DateTime> _cachedTemplateSettingsAt = {};

  Future<String> _resolveBusinessName() async {
    final cached = _cachedBusinessName;
    final cachedAt = _cachedBusinessNameAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _sendSettingsCacheTtl) {
      return cached;
    }
    try {
      final tenant = await TenantService().getCurrentTenant();
      final shopName = tenant?['shop_name']?.toString().trim();
      if (shopName != null && shopName.isNotEmpty) {
        _cachedBusinessName = shopName;
        _cachedBusinessNameAt = DateTime.now();
        return shopName;
      }
    } catch (error) {
      debugPrint('⚠️ [WhatsAppService] Could not resolve tenant name: $error');
    }

    return 'Viñabike';
  }

  /// [greetingIsChosen]: [customerName] ya es el saludo de la ficha (a un
  /// proveedor siempre); si no, se saluda con su primer nombre.
  String buildTemplatePreviewText({
    required WhatsAppTemplateOption option,
    required String customerName,
    required String businessName,
    String? agentName,
    bool greetingIsChosen = false,
  }) {
    return option.renderPreview(
      contactName: templateGreeting(
        customerName,
        chosen: greetingIsChosen || option.isSupplier,
      ),
      businessName: businessName,
      agentName: agentName,
    );
  }

  String? _extractExternalMessageId(dynamic data) {
    if (data is! Map<String, dynamic>) {
      return null;
    }

    final directId = data['external_message_id']?.toString().trim();
    if (directId != null && directId.isNotEmpty) {
      return directId;
    }

    final graphResult = data['graph_result'];
    if (graphResult is Map<String, dynamic>) {
      final messages = graphResult['messages'];
      if (messages is List && messages.isNotEmpty) {
        final firstMessage = messages.first;
        if (firstMessage is Map<String, dynamic>) {
          final id = firstMessage['id']?.toString().trim();
          if (id != null && id.isNotEmpty) {
            return id;
          }
        }
      }
    }

    return null;
  }

  String? _extractMessageId(dynamic data) {
    if (data is! Map) return null;
    final messageId = data['message_id']?.toString().trim();
    return messageId == null || messageId.isEmpty ? null : messageId;
  }

  int? _extractErrorCode(dynamic data) {
    if (data is Map<String, dynamic>) {
      final directDetails = data['details'];
      if (directDetails is Map<String, dynamic>) {
        final error = directDetails['error'];
        if (error is Map<String, dynamic>) {
          final code = error['code'];
          if (code is num) {
            return code.toInt();
          }
        }
      }

      final errors = data['errors'];
      if (errors is List && errors.isNotEmpty) {
        final first = errors.first;
        if (first is Map<String, dynamic>) {
          final code = first['code'];
          if (code is num) {
            return code.toInt();
          }
        }
      }
    }

    return null;
  }

  bool _extractUnsafeToFallback(dynamic data) {
    return isUnsafeWhatsAppManualFallback(data);
  }

  bool _shouldSkipManualFallback(WhatsAppSendReceipt receipt) {
    return receipt.errorRequiresServerFix || receipt.unsafeToFallback;
  }

  bool _isCustomerServiceWindowOpen(DateTime? lastInboundAt) {
    if (lastInboundAt == null) {
      return false;
    }

    return DateTime.now().toUtc().difference(lastInboundAt.toUtc()) <
        const Duration(hours: 24);
  }

  Future<({String templateName, String templateLanguage})>
      _loadFirstContactTemplateSettings() async {
    return _loadTemplateSettings(customerTemplateOptions.first);
  }

  Future<({String templateName, String templateLanguage})>
      _loadTemplateSettings(WhatsAppTemplateOption option) async {
    try {
      final tenantId = await TenantService().getTenantId();
      if (tenantId == null || tenantId.isEmpty) {
        return (
          templateName: option.defaultTemplateName,
          templateLanguage: option.defaultLanguage,
        );
      }
      final cacheKey = '$tenantId::${option.key}';
      final cachedAt = _cachedTemplateSettingsAt[cacheKey];
      final cachedSettings = _cachedTemplateSettings[cacheKey];
      if (cachedSettings != null &&
          cachedAt != null &&
          DateTime.now().difference(cachedAt) < _sendSettingsCacheTtl) {
        return cachedSettings;
      }

      final rows = await _client
          .from('company_settings')
          .select('key, value')
          .eq('tenant_id', tenantId)
          .inFilter('key', [
        option.templateNameSettingKey,
        option.templateLanguageSettingKey,
      ]);

      String templateName = option.defaultTemplateName;
      String templateLanguage = option.defaultLanguage;

      for (final row in rows) {
        final key = row['key']?.toString();
        final value = row['value']?.toString().trim();
        if (value == null || value.isEmpty) {
          continue;
        }

        if (key == option.templateNameSettingKey) {
          templateName = value;
        } else if (key == option.templateLanguageSettingKey) {
          templateLanguage = value;
        }
      }

      final settings = (
        templateName: templateName,
        templateLanguage: templateLanguage,
      );
      _cachedTemplateSettings[cacheKey] = settings;
      _cachedTemplateSettingsAt[cacheKey] = DateTime.now();
      return settings;
    } catch (error) {
      debugPrint(
        '⚠️ [WhatsAppService] Falling back to default WhatsApp template settings: $error',
      );
      return (
        templateName: option.defaultTemplateName,
        templateLanguage: option.defaultLanguage,
      );
    }
  }

  Future<WhatsAppSendReceipt> _sendViaCloud(
    Map<String, dynamic> body, {
    String? resolvedMessageText,
  }) async {
    final stopwatch = Stopwatch()..start();
    final metadata = body['metadata'];
    final clientMessageId =
        metadata is Map ? metadata['client_message_id']?.toString() : null;
    debugPrint(
      '⏱️ [WhatsAppService] cloud_invoke_start type=${body['type']} conversation=${body['conversationId']} client=$clientMessageId',
    );

    try {
      // The database owns the accepted intent. No Edge cold start or Meta
      // response is on the first-check path; old/non-chat callers keep their
      // existing synchronous contract (including reactions).
      if (body['conversationId'] != null &&
          clientMessageId?.isNotEmpty == true &&
          body['type'] != 'reaction') {
        final data = await _enqueueDurably(body, clientMessageId!);
        final receipt = parseDurableWhatsAppSendReceipt(
          data,
          resolvedMessageText: resolvedMessageText,
        );
        stopwatch.stop();
        debugPrint(
          '✅ [WhatsAppService] outbox_accepted elapsed=${stopwatch.elapsedMilliseconds}ms client=$clientMessageId message=${receipt.messageId}',
        );
        return receipt;
      }
      final response = await _client.functions.invoke(
        'whatsapp-send',
        headers: kSupabaseFunctionsRegionHeaders,
        body: body,
      );
      stopwatch.stop();

      final status = response.status;
      if (status >= 200 && status < 300) {
        if (!isDurableWhatsAppSendPayload(response.data)) {
          final externalMessageId = _extractExternalMessageId(response.data);
          debugPrint(
            '❌ [WhatsAppService] cloud_invoke_malformed_success status=$status elapsed=${stopwatch.elapsedMilliseconds}ms client=$clientMessageId data=${response.data}',
          );
          return WhatsAppSendReceipt(
            deliveryMethod: WhatsAppDeliveryMethod.failed,
            resolvedMessageText: resolvedMessageText,
            messageId: _extractMessageId(response.data),
            externalMessageId: externalMessageId,
            unsafeToFallback: true,
          );
        }
        final receipt = parseDurableWhatsAppSendReceipt(
          response.data,
          resolvedMessageText: resolvedMessageText,
        );
        debugPrint(
          '✅ [WhatsAppService] cloud_invoke_done status=$status elapsed=${stopwatch.elapsedMilliseconds}ms client=$clientMessageId external=${receipt.externalMessageId}',
        );
        // The function reports where its own time went; without the
        // dashboard this log is the only place that breakdown can be read.
        final serverTimings =
            response.data is Map ? (response.data as Map)['timings'] : null;
        if (serverTimings != null) {
          debugPrint('⏱️ [WhatsAppService] server_timings $serverTimings');
        }
        return receipt;
      }

      final errorCode = _extractErrorCode(response.data);
      final externalMessageId = _extractExternalMessageId(response.data);
      final unsafeToFallback = _extractUnsafeToFallback(response.data);

      debugPrint(
        '❌ [WhatsAppService] cloud_invoke_failed status=$status elapsed=${stopwatch.elapsedMilliseconds}ms client=$clientMessageId error=$errorCode data=${response.data}',
      );
      return WhatsAppSendReceipt(
        deliveryMethod: WhatsAppDeliveryMethod.failed,
        errorCode: errorCode,
        resolvedMessageText: resolvedMessageText,
        messageId: _extractMessageId(response.data),
        externalMessageId: externalMessageId,
        unsafeToFallback: unsafeToFallback,
      );
    } on PostgrestException catch (error) {
      // A database rejection is atomic. Unknown transport failures take the
      // generic branch below and must not launch a second/manual send.
      debugPrint('❌ [WhatsAppService] outbox_rejected code=${error.code}');
      return WhatsAppSendReceipt(
        deliveryMethod: WhatsAppDeliveryMethod.failed,
        resolvedMessageText: resolvedMessageText,
      );
    } on FunctionException catch (error) {
      stopwatch.stop();
      final data = error.details;
      final errorCode = _extractErrorCode(data);
      final externalMessageId = _extractExternalMessageId(data);
      final unsafeToFallback = _extractUnsafeToFallback(data);
      debugPrint(
        '❌ [WhatsAppService] cloud_invoke_failed status=${error.status} elapsed=${stopwatch.elapsedMilliseconds}ms client=$clientMessageId error=$errorCode',
      );
      return WhatsAppSendReceipt(
        deliveryMethod: WhatsAppDeliveryMethod.failed,
        errorCode: errorCode,
        resolvedMessageText: resolvedMessageText,
        messageId: _extractMessageId(data),
        externalMessageId: externalMessageId,
        unsafeToFallback: unsafeToFallback,
      );
    } catch (error) {
      stopwatch.stop();
      debugPrint(
        '❌ [WhatsAppService] cloud_invoke_error elapsed=${stopwatch.elapsedMilliseconds}ms client=$clientMessageId error=$error',
      );
      return WhatsAppSendReceipt(
        deliveryMethod: WhatsAppDeliveryMethod.failed,
        resolvedMessageText: resolvedMessageText,
        unsafeToFallback: true,
      );
    }
  }

  /// Waits between acceptance attempts while the network is down; the last
  /// one repeats.
  static const List<Duration> _enqueueRetryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  /// A request with no answer this long is asked again; same key, same row.
  static const Duration _enqueueAttemptTimeout = Duration(seconds: 20);

  final Set<String> _enqueuesInFlight = <String>{};

  /// Asks the database to accept [body] until it answers.
  ///
  /// Un fallo de red ya no deja el mensaje «incierto» y abandonado: la llave
  /// del cliente hace que repetir la petición devuelva la misma fila, así que
  /// se repite —con el reloj en la burbuja— hasta que la base contesta. Una
  /// respuesta de la base (aceptado o rechazado) es definitiva. El envío queda
  /// guardado en [WhatsAppPendingSendStore] mientras tanto y, si la app se
  /// cierra, se retoma al volver ([replayPendingSends]).
  Future<Object?> _enqueueDurably(
    Map<String, dynamic> body,
    String clientMessageId,
  ) async {
    final userId = _client.auth.currentUser?.id;
    final tenantId = TenantService().currentTenantId;
    final store = WhatsAppPendingSendStore.instance;
    if (userId != null && tenantId != null) {
      await store.remember(
        PendingWhatsAppSend(
          clientMessageId: clientMessageId,
          userId: userId,
          tenantId: tenantId,
          body: body,
          savedAt: DateTime.now(),
        ),
      );
    }
    // Otra persona entró en este equipo, o la misma pasó a otra tienda: lo
    // pendiente queda guardado para su dueño y su tienda, y no se manda desde
    // el alcance nuevo (revisión cruzada, 2026-10-08: sólo se miraba la
    // persona).
    bool sameScope() =>
        _client.auth.currentUser?.id == userId &&
        TenantService().currentTenantId == tenantId;
    _enqueuesInFlight.add(clientMessageId);
    try {
      var attempt = 0;
      while (true) {
        // También antes del primer intento: el cambio pudo ocurrir mientras
        // se guardaba el pendiente.
        if (!sameScope()) {
          throw StateError('The session or the shop changed during a retry');
        }
        try {
          final data = await _client.rpc(
            'enqueue_whatsapp_message_v1',
            params: {'p_request': body},
          ).timeout(_enqueueAttemptTimeout);
          await store.forget(clientMessageId);
          return data;
        } on PostgrestException {
          if (sameScope()) await store.forget(clientMessageId);
          rethrow;
        } catch (error) {
          if (!sameScope()) rethrow;
          final delay = _enqueueRetryDelays[
              math.min(attempt, _enqueueRetryDelays.length - 1)];
          attempt += 1;
          debugPrint(
            '⏳ [WhatsAppService] outbox_retry client=$clientMessageId '
            'attempt=$attempt in=${delay.inSeconds}s error=$error',
          );
          await Future<void>.delayed(delay);
        }
      }
    } finally {
      _enqueuesInFlight.remove(clientMessageId);
    }
  }

  /// Sends that never reached the server in an earlier run of the app.
  ///
  /// Returns the ones the database refused, so the chat can give their text
  /// back to the operator. A send still in flight in this run is skipped.
  Future<List<PendingWhatsAppSend>> replayPendingSends() async {
    final userId = _client.auth.currentUser?.id;
    final tenantId = TenantService().currentTenantId;
    if (userId == null || tenantId == null) return const [];
    final pending = await WhatsAppPendingSendStore.instance.pendingFor(
      userId: userId,
      tenantId: tenantId,
    );
    final refused = <PendingWhatsAppSend>[];
    for (final send in pending) {
      if (_enqueuesInFlight.contains(send.clientMessageId)) continue;
      try {
        await _enqueueDurably(send.body, send.clientMessageId);
        debugPrint(
          '✅ [WhatsAppService] outbox_replayed client=${send.clientMessageId}',
        );
      } on PostgrestException catch (error) {
        debugPrint(
          '❌ [WhatsAppService] outbox_replay_refused '
          'client=${send.clientMessageId} code=${error.code}',
        );
        refused.add(send);
      } catch (_) {
        // Sesión cambiada: se intentará con su dueño.
        break;
      }
    }
    return refused;
  }

  Future<WhatsAppSendReceipt> _sendWithFallback({
    BuildContext? context,
    required String phoneNumber,
    required String message,
    required Map<String, dynamic> cloudBody,
    bool allowManualFallback = true,
  }) async {
    final cloudReceipt = await _sendViaCloud(
      cloudBody,
      resolvedMessageText: message,
    );
    if (cloudReceipt.isSuccess) return cloudReceipt;

    if (!allowManualFallback || _shouldSkipManualFallback(cloudReceipt)) {
      return cloudReceipt;
    }

    if (context == null || !context.mounted) {
      return cloudReceipt;
    }
    final opened = await _openWhatsApp(context, phoneNumber, message);
    return cloudReceipt.copyWith(
      deliveryMethod: opened
          ? WhatsAppDeliveryMethod.manualFallback
          : WhatsAppDeliveryMethod.failed,
    );
  }

  /// Open WhatsApp with pre-filled message
  /// On desktop: Opens WhatsApp Web in WebView
  /// On mobile: Opens WhatsApp app
  Future<bool> _openWhatsApp(
    BuildContext context,
    String phoneNumber,
    String message,
  ) async {
    try {
      final formattedPhone = _formatPhoneNumber(phoneNumber);
      final encodedMessage = Uri.encodeComponent(message);
      final uri = Uri.parse(
        'https://wa.me/$formattedPhone?text=$encodedMessage',
      );

      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS) {
        if (await canLaunchUrl(uri)) {
          return await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      }
      if (!context.mounted) return false;

      // El visor es de la app: en un navegador se caía al abrirse. Y Safari
      // bloquea la pestaña que se abre después de una espera: se abre con otro
      // toque, y mientras tanto el mensaje sigue sin salir.
      if (kIsWeb) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            persist: false,
            duration: const Duration(seconds: 8),
            content: const Text('No salió desde el ERP'),
            action: SnackBarAction(
              label: 'Abrir WhatsApp',
              onPressed: () =>
                  launchUrl(uri, mode: LaunchMode.externalApplication),
            ),
          ),
        );
        return false;
      }

      // Open WhatsApp Web in WebView (desktop) or app (mobile)
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => WhatsAppWebViewer(
            phoneNumber: formattedPhone,
            message: message,
          ),
        ),
      );

      return true;
    } catch (e) {
      debugPrint('❌ [WhatsAppService] Error opening WhatsApp WebView: $e');
      try {
        final formattedPhone = _formatPhoneNumber(phoneNumber);
        final encodedMessage = Uri.encodeComponent(message);
        final url = 'https://wa.me/$formattedPhone?text=$encodedMessage';

        final uri = Uri.parse(url);
        if (await canLaunchUrl(uri)) {
          return await launchUrl(uri, mode: LaunchMode.externalApplication);
        }
      } catch (fallbackError) {
        debugPrint('❌ [WhatsAppService] Fallback launch error: $fallbackError');
      }
      return false;
    }
  }

  /// Send invoice via WhatsApp
  Future<WhatsAppSendReceipt> sendInvoice({
    BuildContext? context,
    required String customerPhone,
    required String customerName,
    required Invoice invoice,
  }) async {
    final message = '''
Hola $customerName! 👋

Aquí está tu presupuesto de Viña Bike:

*Factura N° ${invoice.invoiceNumber}*
Fecha: ${_dateFormat.format(invoice.date)}

📦 *Productos/Servicios:*
${invoice.items.map((item) => '• ${item.productName ?? item.description}\n  Cantidad: ${item.quantity} × ${_currencyFormat.format(item.unitPrice)}\n  Subtotal: ${_currencyFormat.format(item.lineTotal)}').join('\n\n')}

💰 *Resumen:*
Subtotal: ${_currencyFormat.format(invoice.subtotal)}
${invoice.total - invoice.subtotal - invoice.ivaAmount > 0 ? 'Descuento: -${_currencyFormat.format(invoice.total - invoice.subtotal - invoice.ivaAmount)}\n' : ''}IVA (19%): ${_currencyFormat.format(invoice.ivaAmount)}
━━━━━━━━━━━━━━━
*TOTAL: ${_currencyFormat.format(invoice.total)}*

Por favor confirma para proceder con el trabajo. 🔧

¿Alguna duda? ¡Escríbenos! 📞
    ''';

    return _sendWithFallback(
      context: context,
      phoneNumber: customerPhone,
      message: message,
      cloudBody: {
        'phoneNumber': _formatPhoneNumber(customerPhone),
        'contactName': customerName,
        'contextType': 'invoice',
        'contextId': invoice.id,
        'type': 'text',
        'text': message,
        'metadata': {
          'source': 'flutter_erp',
          'invoiceId': invoice.id,
          'invoiceNumber': invoice.invoiceNumber,
        },
      },
    );
  }

  /// Send payment confirmation receipt
  Future<WhatsAppSendReceipt> sendPaymentReceipt({
    BuildContext? context,
    required String customerPhone,
    required String customerName,
    required Payment payment,
    required Invoice invoice,
    required String paymentMethodName,
  }) async {
    final message = '''
Hola $customerName! 👋

✅ *Pago Recibido - Viña Bike*

*Factura N° ${invoice.invoiceNumber}*
Fecha de pago: ${_dateFormat.format(payment.date)}

💵 *Detalles del Pago:*
Monto pagado: ${_currencyFormat.format(payment.amount)}
Método: $paymentMethodName
${payment.reference != null && payment.reference!.isNotEmpty ? 'Referencia: ${payment.reference}\n' : ''}
━━━━━━━━━━━━━━━

📊 *Estado de la Factura:*
Total factura: ${_currencyFormat.format(invoice.total)}
${invoice.paidAmount > 0 ? 'Pagado anteriormente: ${_currencyFormat.format(invoice.paidAmount - payment.amount)}\n' : ''}Pago actual: ${_currencyFormat.format(payment.amount)}
*Saldo restante: ${_currencyFormat.format(invoice.balance)}*

${invoice.balance <= 0 ? '🎉 ¡Factura pagada completamente!' : '⚠️ Saldo pendiente: ${_currencyFormat.format(invoice.balance)}'}

¡Gracias por tu confianza! 🚴‍♂️
    ''';

    return _sendWithFallback(
      context: context,
      phoneNumber: customerPhone,
      message: message,
      cloudBody: {
        'phoneNumber': _formatPhoneNumber(customerPhone),
        'contactName': customerName,
        'contextType': 'invoice',
        'contextId': invoice.id,
        'type': 'text',
        'text': message,
        'metadata': {
          'source': 'flutter_erp',
          'invoiceId': invoice.id,
          'invoiceNumber': invoice.invoiceNumber,
          'paymentId': payment.id,
        },
      },
    );
  }

  /// Send mechanic job status update
  Future<WhatsAppSendReceipt> sendJobStatusUpdate({
    BuildContext? context,
    required String customerPhone,
    required String customerName,
    required MechanicJob job,
    required String bikeBrand,
    required String? bikeModel,
  }) async {
    final statusEmoji = _getStatusEmoji(job.status);
    final statusText = job.status.displayName;

    final message = '''
Hola $customerName! 👋

$statusEmoji *Actualización de tu bicicleta*

🚴 Bici: $bikeBrand${bikeModel != null ? ' $bikeModel' : ''}
📋 Trabajo: ${job.clientRequest ?? job.diagnosis ?? 'Servicio'}
📅 Estado: *$statusText*

${_getStatusMessage(job.status)}

${job.deliveryDeadline != null ? '⏰ Fecha estimada: ${_dateFormat.format(job.deliveryDeadline!)}\n' : ''}${job.notes != null && job.notes!.isNotEmpty ? '📝 Notas: ${job.notes}\n' : ''}
¿Alguna duda? ¡Escríbenos! 📞

Viña Bike - Tu taller de confianza 🔧
    ''';

    return _sendWithFallback(
      context: context,
      phoneNumber: customerPhone,
      message: message,
      cloudBody: {
        'phoneNumber': _formatPhoneNumber(customerPhone),
        'contactName': customerName,
        'contextType': job.id != null ? 'job' : null,
        'contextId': job.id,
        'jobId': job.id,
        'type': 'text',
        'text': message,
        'metadata': {
          'source': 'flutter_erp',
          'jobId': job.id,
          'jobStatus': job.status.name,
        },
      },
    );
  }

  /// Send bike ready for pickup notification
  Future<WhatsAppSendReceipt> sendReadyForPickup({
    BuildContext? context,
    required String customerPhone,
    required String customerName,
    required MechanicJob job,
    required String bikeBrand,
    required String? bikeModel,
  }) async {
    final message = '''
Hola $customerName! 👋

🎉 *¡Tu bicicleta está lista!*

🚴 Bici: $bikeBrand${bikeModel != null ? ' $bikeModel' : ''}
📋 Trabajo realizado: ${job.clientRequest ?? job.diagnosis ?? 'Servicio'}

✅ El trabajo ha sido completado y tu bici está lista para retiro.

${job.invoiceId != null ? '💰 *Recuerda:* Debes pagar la factura antes de retirar.\n' : ''}
📍 *Ubicación:* Viña del Mar
⏰ *Horario:* Lunes a Viernes 9:00-18:00

🔧 *Garantía:* 1 semana de prueba incluida

¡Te esperamos! 🚴‍♂️

Viña Bike
    ''';

    return _sendWithFallback(
      context: context,
      phoneNumber: customerPhone,
      message: message,
      cloudBody: {
        'phoneNumber': _formatPhoneNumber(customerPhone),
        'contactName': customerName,
        'contextType': job.id != null ? 'job' : null,
        'contextId': job.id,
        'jobId': job.id,
        'type': 'interactive',
        'text': message,
        'caption': message,
        'actionType': 'confirm_delivery',
        'actionKind': 'job',
        'actionTargetId': job.id,
        'metadata': {
          'source': 'flutter_erp',
          'jobId': job.id,
          'jobStatus': job.status.name,
        },
      },
    );
  }

  /// Send generic message
  Future<WhatsAppSendReceipt> sendMessage({
    BuildContext? context,
    required String customerPhone,
    required String message,
    String? contactName,
    String? templateContactName,
    bool isSupplierConversation = false,
    String? conversationId,
    String? contextType,
    String? contextId,
    DateTime? lastInboundAt,
    String? clientMessageId,
    String? replyToMessageId,
    Map<String, dynamic>? metadata,
    bool allowTemplateFallback = true,
  }) async {
    final normalizedTemplateContact = templateContactName?.trim();
    final normalizedBindingContact = contactName?.trim();
    final customerDisplayName = isSupplierConversation
        ? normalizedTemplateContact ?? ''
        : normalizedTemplateContact?.isNotEmpty == true
            ? normalizedTemplateContact!
            : normalizedBindingContact?.isNotEmpty == true
                ? normalizedBindingContact!
                : 'cliente';

    if (!_isCustomerServiceWindowOpen(lastInboundAt)) {
      if (!allowTemplateFallback) {
        return const WhatsAppSendReceipt(
          deliveryMethod: WhatsAppDeliveryMethod.failed,
          errorCode: WhatsAppSendReceipt.reengagementErrorCode,
        );
      }
      return isSupplierConversation
          ? sendSupplierReengagementTemplate(
              customerPhone: customerPhone,
              supplierContactName: customerDisplayName,
              bindingContactName: contactName,
              conversationId: conversationId,
              contextType: contextType,
              contextId: contextId,
              clientMessageId: clientMessageId,
              unsentText: message,
            )
          : sendFirstContactTemplate(
              customerPhone: customerPhone,
              customerName: customerDisplayName,
              conversationId: conversationId,
              contextType: contextType,
              contextId: contextId,
              clientMessageId: clientMessageId,
              unsentText: message,
            );
    }

    final cloudBody = {
      'conversationId': conversationId,
      'phoneNumber': _formatPhoneNumber(customerPhone),
      'contactName': contactName,
      'contextType': contextType,
      'contextId': contextId,
      'type': 'text',
      'text': message,
      if (replyToMessageId != null) 'replyToMessageId': replyToMessageId,
      'metadata': {
        'source': 'flutter_erp',
        ...?metadata,
        if (clientMessageId != null) 'client_message_id': clientMessageId,
      },
    };

    final cloudReceipt = await _sendViaCloud(
      cloudBody,
      resolvedMessageText: message,
    );
    if (cloudReceipt.isSuccess) return cloudReceipt;
    var failureReceipt = cloudReceipt;

    if (allowTemplateFallback && cloudReceipt.errorRequiresCustomerReply) {
      final templateReceipt = isSupplierConversation
          ? await sendSupplierReengagementTemplate(
              customerPhone: customerPhone,
              supplierContactName: customerDisplayName,
              bindingContactName: contactName,
              conversationId: conversationId,
              contextType: contextType,
              contextId: contextId,
              clientMessageId: clientMessageId,
              unsentText: message,
            )
          : await sendFirstContactTemplate(
              customerPhone: customerPhone,
              customerName: customerDisplayName,
              conversationId: conversationId,
              contextType: contextType,
              contextId: contextId,
              clientMessageId: clientMessageId,
              unsentText: message,
            );

      if (templateReceipt.isSuccess) return templateReceipt;
      failureReceipt = templateReceipt;
    }

    if (_shouldSkipManualFallback(failureReceipt)) {
      return failureReceipt;
    }

    if (context == null || !context.mounted) return failureReceipt;
    final opened = await _openWhatsApp(context, customerPhone, message);
    return failureReceipt.copyWith(
      deliveryMethod: opened
          ? WhatsAppDeliveryMethod.manualFallback
          : WhatsAppDeliveryMethod.failed,
    );
  }

  Future<WhatsAppSendReceipt> sendFirstContactTemplate({
    required String customerPhone,
    required String customerName,
    String? agentName,
    String? conversationId,
    String? contextType,
    String? contextId,
    String? clientMessageId,
    String? unsentText,
  }) async {
    return sendTemplateMessage(
      option: customerTemplateOptions.first,
      customerPhone: customerPhone,
      customerName: customerName,
      agentName: agentName,
      conversationId: conversationId,
      contextType: contextType,
      contextId: contextId,
      clientMessageId: clientMessageId,
      unsentText: unsentText,
    );
  }

  Future<WhatsAppSendReceipt> sendSupplierReengagementTemplate({
    required String customerPhone,
    required String supplierContactName,
    String? bindingContactName,
    String? conversationId,
    String? contextType,
    String? contextId,
    String? clientMessageId,
    String? unsentText,
  }) async {
    final receipt = await sendTemplateMessage(
      option: supplierTemplateOptions[2],
      customerPhone: customerPhone,
      customerName: supplierContactName,
      bindingContactName: bindingContactName,
      conversationId: conversationId,
      contextType: contextType,
      contextId: contextId,
      clientMessageId: clientMessageId,
      unsentText: unsentText,
    );
    return receipt.copyWith(usedFirstContactTemplate: receipt.isSuccess);
  }

  Future<WhatsAppSendReceipt> sendTemplateMessage({
    required WhatsAppTemplateOption option,
    required String customerPhone,
    required String customerName,
    String? agentName,
    String? bindingContactName,
    String? conversationId,
    String? contextType,
    String? contextId,
    String? clientMessageId,
    bool greetingIsChosen = false,

    /// Lo que se quería decir y espera a que conteste ([unsentAfterGreeting]).
    String? unsentText,
  }) async {
    // El mismo saludo en la vista previa, en los parámetros y en lo que se
    // archiva: el que eligió la ficha o el primer nombre.
    final greeting = templateGreeting(
      customerName,
      chosen: greetingIsChosen || option.isSupplier,
    );
    // Two independent reads, asked for together; both are cached for a
    // while because a template's name and the shop's name do not change
    // between two sends.
    final settingsFuture =
        option.purpose == WhatsAppTemplatePurpose.firstContact
            ? _loadFirstContactTemplateSettings()
            : _loadTemplateSettings(option);
    final businessNameFuture = _resolveBusinessName();
    final templateSettings = await settingsFuture;
    final businessName = await businessNameFuture;
    final renderedMessage = buildTemplatePreviewText(
      option: option,
      customerName: greeting,
      businessName: businessName,
      agentName: agentName,
      greetingIsChosen: true,
    );
    final bodyParameters = option.bodyParameters(
      contactName: greeting,
      businessName: businessName,
      agentName: agentName,
    );

    final receipt = await _sendViaCloud({
      'conversationId': conversationId,
      'phoneNumber': _formatPhoneNumber(customerPhone),
      'contactName': bindingContactName ?? customerName,
      'contextType': contextType,
      'contextId': contextId,
      'type': 'template',
      'templateName': templateSettings.templateName,
      'templateLanguage': templateSettings.templateLanguage,
      if (option.category == WhatsAppMessageCategory.utility)
        'deliveryStrategy': 'direct_send_utility',
      'caption': renderedMessage,
      'templateComponents': [
        {
          'type': 'body',
          'parameters': bodyParameters
              .map(
                (value) => {
                  'type': 'text',
                  'text': value,
                },
              )
              .toList(growable: false),
        },
      ],
      'metadata': {
        'source': 'flutter_erp',
        if (clientMessageId != null) 'client_message_id': clientMessageId,
        'template_purpose': option.key,
        'template_name': templateSettings.templateName,
        'template_language': templateSettings.templateLanguage,
        'message_category': option.category.name,
        // El saludo ya está resuelto: whatsapp-send no lo recorta.
        whatsAppGreetingNameSourceKey: whatsAppGreetingFromContactPreference,
        if (unsentText != null && unsentText.trim().isNotEmpty)
          unsentTextKey: unsentText.trim(),
      },
    }, resolvedMessageText: renderedMessage);

    return receipt.copyWith(
      usedFirstContactTemplate: receipt.isSuccess &&
          option.purpose == WhatsAppTemplatePurpose.firstContact,
    );
  }

  Future<WhatsAppSendReceipt> sendAttachment({
    BuildContext? context,
    required String customerPhone,
    required String attachmentId,
    required String filename,
    required String messageType,
    String? caption,
    String? contactName,
    String? conversationId,
    String? customerId,
    String? contextType,
    String? contextId,
    String? clientMessageId,
    Map<String, dynamic>? metadata,
    String? documentTemplateGreetingName,
    bool documentTemplateGreetingIsChosen = false,
  }) async {
    if (documentTemplateGreetingName != null) {
      return _sendDocumentTemplate(
        customerPhone: customerPhone,
        attachmentId: attachmentId,
        filename: filename,
        greetingName: documentTemplateGreetingName,
        greetingIsChosen: documentTemplateGreetingIsChosen,
        contactName: contactName,
        conversationId: conversationId,
        customerId: customerId,
        contextType: contextType,
        contextId: contextId,
        clientMessageId: clientMessageId,
        metadata: metadata,
      );
    }
    final isImage = messageType == 'image';
    final isAudio = messageType == 'audio';
    final resolvedCaption = caption?.trim();
    final contentType = metadata?['contentType']?.toString() ??
        metadata?['content_type']?.toString();
    final fallbackMessage =
        resolvedCaption != null && resolvedCaption.isNotEmpty
            ? resolvedCaption
            : 'Te compartimos $filename.';

    return _sendWithFallback(
      context: context,
      phoneNumber: customerPhone,
      message: fallbackMessage,
      allowManualFallback: false,
      cloudBody: {
        'conversationId': conversationId,
        'customerId': customerId,
        'phoneNumber': _formatPhoneNumber(customerPhone),
        'contactName': contactName,
        'contextType': contextType,
        'contextId': contextId,
        'type': isAudio
            ? 'audio'
            : isImage
                ? 'image'
                : 'document',
        'attachmentId': attachmentId,
        if (metadata?['reply_to'] is Map &&
            metadata!['reply_to']['external_message_id'] != null)
          'replyToMessageId': metadata['reply_to']['external_message_id'],
        if (!isImage && !isAudio) 'documentFilename': filename,
        if (contentType != null && contentType.isNotEmpty)
          'contentType': contentType,
        if (resolvedCaption != null && resolvedCaption.isNotEmpty)
          'caption': resolvedCaption,
        'metadata': {
          'source': 'flutter_erp',
          'filename': filename,
          if (clientMessageId != null) 'client_message_id': clientMessageId,
          ...?metadata,
        },
      },
    );
  }

  /// El PDF de [attachmentId] con la plantilla [documentTemplateName], para
  /// quien no escribió en 24 h. Nunca va por Direct Send: ahí no hay
  /// encabezado con archivo.
  Future<WhatsAppSendReceipt> _sendDocumentTemplate({
    required String customerPhone,
    required String attachmentId,
    required String filename,
    required String greetingName,
    bool greetingIsChosen = false,
    String? contactName,
    String? conversationId,
    String? customerId,
    String? contextType,
    String? contextId,
    String? clientMessageId,
    Map<String, dynamic>? metadata,
  }) {
    final request = documentTemplateRequest(
      phoneNumber: _formatPhoneNumber(customerPhone),
      attachmentId: attachmentId,
      filename: filename,
      greetingName: greetingName,
      greetingIsChosen: greetingIsChosen,
      contactName: contactName,
      conversationId: conversationId,
      customerId: customerId,
      contextType: contextType,
      contextId: contextId,
      clientMessageId: clientMessageId,
      metadata: metadata,
    );
    return _sendViaCloud(request,
        resolvedMessageText: request['caption'] as String);
  }

  /// El pedido de un PDF con la plantilla de documento. [greetingName] es el
  /// nombre completo de un cliente, que se saluda por su nombre de pila; con
  /// [greetingIsChosen] es el saludo ya elegido en la ficha del contacto de
  /// un proveedor, que va tal cual y con la marca para que el servidor no lo
  /// recorte. El encabezado no va acá: lo arma el servidor con el archivo ya
  /// validado, desde su catálogo.
  @visibleForTesting
  static Map<String, dynamic> documentTemplateRequest({
    required String phoneNumber,
    required String attachmentId,
    required String filename,
    required String greetingName,
    bool greetingIsChosen = false,
    String? contactName,
    String? conversationId,
    String? customerId,
    String? contextType,
    String? contextId,
    String? clientMessageId,
    Map<String, dynamic>? metadata,
  }) {
    final greeting = _documentGreeting(greetingName, greetingIsChosen);
    if (greeting.isEmpty) {
      throw ArgumentError.value(
        greetingName,
        'greetingName',
        'La plantilla saluda por el nombre: falta el del contacto',
      );
    }
    final rendered = documentTemplatePreview(
      greetingName,
      greetingIsChosen: greetingIsChosen,
    );
    return {
      'conversationId': conversationId,
      'customerId': customerId,
      'phoneNumber': phoneNumber,
      'contactName': contactName ?? greetingName,
      'contextType': contextType,
      'contextId': contextId,
      'type': 'template',
      'templateName': documentTemplateName,
      'templateLanguage': documentTemplateLanguage,
      'attachmentId': attachmentId,
      'documentFilename': filename,
      'caption': rendered,
      'templateComponents': [
        {
          'type': 'body',
          'parameters': [
            {'type': 'text', 'text': greeting},
          ],
        },
      ],
      'metadata': {
        'source': 'flutter_erp',
        'filename': filename,
        ...?metadata,
        if (clientMessageId != null) 'client_message_id': clientMessageId,
        'template_purpose': 'document_attached',
        'template_name': documentTemplateName,
        'template_language': documentTemplateLanguage,
        'message_category': WhatsAppMessageCategory.utility.name,
        // El saludo ya está resuelto (elegido o primer nombre).
        whatsAppGreetingNameSourceKey: whatsAppGreetingFromContactPreference,
      },
    };
  }

  /// Sends the workshop quote of [jobId] to its customer: the notice of
  /// «Esperando aprobación» itself — the approved template, the PDF with each
  /// line and the buttons to approve — now, whatever the job's status or the
  /// customer's last 24 hours (`send_job_quote_v1`, 20261203180000).
  ///
  /// [conversationId] is the chat it is asked from: the quote goes to that
  /// chat's number, which must be the job's customer. Without it, to the
  /// mobile on the customer's file. It is the only way the app sends a quote.
  Future<JobQuoteSendResult> sendJobQuote({
    required String jobId,
    String? conversationId,
  }) async {
    try {
      final data = await _client.rpc(
        'send_job_quote_v1',
        params: {'p_job_id': jobId, 'p_conversation_id': conversationId},
      );
      return JobQuoteSendResult.fromResponse(data);
    } on PostgrestException catch (error) {
      // A rejection is atomic: nothing went out.
      debugPrint('❌ [WhatsAppService] quote_send_rejected code=${error.code}');
      return JobQuoteSendResult.refused(
        error.code == '42501'
            ? 'Tu usuario no puede enviar mensajes por WhatsApp.'
            : JobQuoteSendResult.fallbackMessage,
        reason: error.code,
      );
    } catch (error) {
      debugPrint('❌ [WhatsAppService] quote_send_unconfirmed $error');
      return const JobQuoteSendResult.unknown();
    }
  }

  /// A payment request or a delivery confirmation: a card with two buttons.
  /// A quote never goes this way: see [sendJobQuote].
  Future<WhatsAppSendReceipt> sendInteractiveAction({
    BuildContext? context,
    required String customerPhone,
    required String customerName,
    required String conversationId,
    required String actionType,
    required String actionKind,
    required String actionTargetId,
    required String message,
    String? customerId,
    String? contextType,
    String? contextId,
    String? jobId,
    double? amount,
    bool markQuoteSent = false,
    Map<String, dynamic>? metadata,
    String? documentUrl,
    String? documentFilename,
  }) async {
    return _sendWithFallback(
      context: context,
      phoneNumber: customerPhone,
      message: message,
      cloudBody: {
        'conversationId': conversationId,
        'customerId': customerId,
        'phoneNumber': _formatPhoneNumber(customerPhone),
        'contactName': customerName,
        'contextType': contextType,
        'contextId': contextId,
        'jobId': jobId,
        'type': 'interactive',
        'text': message,
        'caption': message,
        'actionType': actionType,
        'actionKind': actionKind,
        'actionTargetId': actionTargetId,
        'amount': amount,
        'markQuoteSent': markQuoteSent,
        if (documentUrl != null) 'documentUrl': documentUrl,
        if (documentFilename != null) 'documentFilename': documentFilename,
        'metadata': {
          'source': 'flutter_erp',
          ...?metadata,
        },
      },
    );
  }

  // Helper methods for status formatting
  String _getStatusEmoji(JobStatus status) {
    switch (status) {
      case JobStatus.pendiente:
        return '⏳';
      case JobStatus.diagnostico:
        return '🔍';
      case JobStatus.esperandoAprobacion:
        return '⏰';
      case JobStatus.esperandoRepuestos:
        return '📦';
      case JobStatus.enCurso:
        return '🔧';
      case JobStatus.finalizado:
        return '✅';
      case JobStatus.entregado:
        return '🎉';
      case JobStatus.cancelado:
        return '❌';
    }
  }

  String _getStatusMessage(JobStatus status) {
    switch (status) {
      case JobStatus.pendiente:
        return 'Estamos revisando los detalles de tu solicitud.';
      case JobStatus.diagnostico:
        return 'Estamos realizando el diagnóstico de tu bicicleta.';
      case JobStatus.esperandoAprobacion:
        return 'El diagnóstico está completo. Esperamos tu aprobación para continuar.';
      case JobStatus.esperandoRepuestos:
        return 'Estamos esperando que lleguen los repuestos necesarios.';
      case JobStatus.enCurso:
        return 'El trabajo está en progreso. Te avisaremos cuando esté listo.';
      case JobStatus.finalizado:
        return 'El trabajo ha sido completado. Estamos realizando las pruebas finales.';
      case JobStatus.entregado:
        return '¡Gracias por confiar en nosotros! Recuerda: tienes 1 semana de garantía para probar tu bici.';
      case JobStatus.cancelado:
        return 'El trabajo ha sido cancelado.';
    }
  }
}
