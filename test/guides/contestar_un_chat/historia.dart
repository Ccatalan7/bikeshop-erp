// «Contestar un chat»: quién espera, qué se le contesta y qué no se promete.
// Las personas, las bicis y los montos son inventados.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/messaging/models/conversation_context_hint.dart';
import 'package:vinabike_erp/shared/services/whatsapp_service.dart';

import '../../support/frame_capture.dart';
import '../../support/guide_chats.dart';
import '../../support/guide_screens.dart';
import '../../support/silent_realtime.dart';

export '../../support/guide_chats.dart';

const folder = 'contestar-un-chat';
const guide = GuideScreens(folder);

/// Una base que sabe del trabajo de Tomás y nada más.
Future<void> prepare() async {
  await prepareFrameCapture();
  SharedPreferences.setMockInitialValues({});
  await initializeDateFormatting('es_CL');
  await Supabase.initialize(
    url: 'http://127.0.0.1:54321',
    publishableKey: 'guia',
    authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(), autoRefreshToken: false),
    realtimeClientOptions: silentRealtimeOptions,
    httpClient: MockClient((request) async => http.Response(
          jsonEncode(switch (request.url.pathSegments.last) {
            'conversation_jobs_v1' when request.body.contains('tomas') => [
                _tomasJob,
              ],
            'whatsapp-template-manager' => {
                'templates': [
                  {
                    'name': WhatsAppService.documentTemplateName,
                    'language': 'es_CL',
                    'status': 'APPROVED',
                  },
                ],
              },
            _ => [],
          }),
          200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'},
        )),
  );
}

const _tomasJob = {
  'job_id': 'job-tomas',
  'job_number': 'PG-00846',
  'is_primary': true,
  'is_open': true,
  'status_id': 'en-curso',
  'status_code': 'EN_CURSO',
  'status_name': 'En Curso',
  'status_color': '#2563EB',
  'stage': 'taller',
  'bike_label': 'Giant Talon 2',
  'bike_count': 1,
  'workflow_kind': 'quotation',
  'quotation_status': 'approved',
  'job_total': 38000,
  'total': 38000,
  'paid': 0,
  'balance': 38000,
  'approval_id': 'si-tomas',
  'approval_scope': 'quote',
  'approval_channel': 'whatsapp_button',
  'approved_total': 38000,
  'approved_at': '2026-12-28T15:10:00Z',
  'customer_name': 'Tomás Vera',
};

/// La bandeja de la guía, de lo último a lo más viejo.
List<Talk> talks() => [
      Talk(
        'ignacia',
        'Ignacia Lobos',
        unread: 2,
        lines: [
          said('Hola! Se me pinchó la rueda de atrás, es aro 29',
              today(const Duration(minutes: 11))),
          said('Cuánto sale cambiar la cámara?',
              today(const Duration(minutes: 10))),
        ],
      ),
      Talk(
        'tomas',
        'Tomás Vera',
        unread: 1,
        hint: const ConversationContextHint(
          customerId: 'cliente-tomas',
          customerName: 'Tomás Vera',
          jobId: 'job-tomas',
          jobNumber: 'PG-00846',
          jobStatus: 'En Curso',
          jobStatusColor: '#2563EB',
          bikeName: 'Giant Talon 2',
        ),
        lines: [
          answered('Hola Tomás! Ya está aprobado, empezamos con los frenos.',
              daysAgo(1, 16, 20)),
          said('Dale, gracias', daysAgo(1, 16, 24)),
          said('Hola, está lista mi bici?', today(const Duration(minutes: 24))),
        ],
      ),
      Talk(
        'florencia',
        'Florencia Duarte',
        unread: 1,
        lines: [
          said('Hola! Tienen pastillas de freno? Me sirven para la mía?',
              today(const Duration(minutes: 41))),
        ],
      ),
      Talk(
        'emilia',
        'Emilia Sáez',
        lines: [
          said('Puedo dejarla pagada por transferencia?',
              today(const Duration(minutes: 58))),
        ],
      ),
      Talk(
        'lucas',
        'Lucas Oyarce',
        channel: 'instagram',
        lines: [said('Ya, muchas gracias!', daysAgo(1, 18, 5))],
      ),
    ];

const arrived = 'Llegó el cassette de 9! Sale \$24.000. Te lo guardo?';
const greeting = 'Hola Benjamín, hablas con Simona de Viñabike. Te escribo por '
    'el servicio de tu bicicleta.';

/// Escribió hace tres días, y hoy hay algo que contarle. [greeted]: ya le llegó
/// el saludo, y contestó.
Talk benjamin({bool greeted = false}) => Talk(
      'benjamin',
      'Benjamín Tapia',
      unread: greeted ? 1 : 0,
      lines: [
        said('Hola, buscaba un cassette de 9 para mi bici', daysAgo(3, 12, 10)),
        answered('Hola Benjamín! Ahora no hay. Te avisamos cuando llegue.',
            daysAgo(3, 12, 18)),
        if (greeted) ...[
          answered(greeting, today(const Duration(minutes: 14)),
              unsent: arrived),
          said('Hola! Sí, dime', today(const Duration(minutes: 1))),
        ],
      ],
    );
