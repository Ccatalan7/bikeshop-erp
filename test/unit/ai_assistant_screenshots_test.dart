// Pantallazos en el asistente (lienzo aprobado el 2026-12-12; base
// 20261213010000): la imagen se reduce antes de viajar, el pedido la lleva
// sólo cuando hay, el bloque «Revisado» se separa de la respuesta y la
// sesión manda los pantallazos con el turno.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:vinabike_erp/modules/ai_assistant/models/ai_agent_gateway_contracts.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_image_attachment.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_session_state.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_usage.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_agent_gateway_client.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/gateway_ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_assistant_attachments.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/shared/services/authority_scoped_cache.dart';

import '../support/ai_assistant_session_harness.dart';

const _thread = '11111111-1111-4111-8111-111111111111';
const _run = '22222222-2222-4222-8222-222222222222';
const _request = '44444444-4444-4444-8444-444444444444';

const _authority = AIAssistantTurnAuthority(
  ErpAuthorityScopeKey(userId: 'user-a', tenantId: 'tenant-a'),
  role: 'owner',
  permissions: <String>{'ai.read.operational'},
);

Map<String, Object?> _response() => <String, Object?>{
      'version': 1,
      'threadId': _thread,
      'runId': _run,
      'text': 'Ya quedó.',
      'cards': const <Object?>[],
      'status': 'completed',
    };

class _QueueTransport implements AIAgentGatewayTransport {
  final List<Map<String, Object?>> bodies = <Map<String, Object?>>[];

  @override
  Future<Object?> send(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
  }) async {
    bodies.add(body);
    return _response();
  }
}

/// Un motor que lleva imágenes y anota lo que recibió.
class _ImageEngine extends AIAssistantService
    implements AIAssistantImageTurnEngine {
  final List<String> messages = <String>[];
  final List<List<AIAssistantImageAttachment>> images =
      <List<AIAssistantImageAttachment>>[];

  @override
  Future<AIAssistantResponse> sendMessageWithImages(
    String message, {
    required List<AIAssistantImageAttachment> images,
    required AIAssistantTurnAuthority authority,
    List<MechanicJob>? jobs,
    bool jobsAreCurrentView = false,
    bool visibleJobsSourceUnavailable = false,
    AIAssistantReportContext? reportContext,
    AIAssistantModelChoice modelChoice = AIAssistantModelChoice.deep,
  }) async {
    messages.add(message);
    this.images.add(images);
    return const AIAssistantResponse(text: 'Lo veo.');
  }
}

Uint8List _png(int width, int height, {bool alpha = false}) {
  final image = img.Image(
    width: width,
    height: height,
    numChannels: alpha ? 4 : 3,
  );
  img.fill(
    image,
    color: alpha ? img.ColorRgba8(20, 40, 60, 0) : img.ColorRgb8(20, 40, 60),
  );
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  group('reducir antes de viajar', () {
    test('un pantallazo grande queda en JPEG de lado mayor 1568', () async {
      final reduced =
          await AIAssistantImageAttachment.fromRaw(_png(3136, 1764));
      expect(reduced, isNotNull);
      expect(reduced!.mediaType, 'image/jpeg');
      expect(reduced.width, 1568);
      expect(reduced.height, 882);
      expect(reduced.bytes.take(3), <int>[0xff, 0xd8, 0xff]);
      expect(reduced.bytes.length,
          lessThanOrEqualTo(AIAssistantImageAttachment.maxBytes));
      expect(reduced.sha256, sha256Of(reduced.bytes));
    });

    test('uno vertical se reduce por su alto y uno chico no se agranda',
        () async {
      final tall = await AIAssistantImageAttachment.fromRaw(_png(800, 2400));
      expect((tall!.width, tall.height), (523, 1568));
      final small = await AIAssistantImageAttachment.fromRaw(_png(640, 360));
      expect((small!.width, small.height), (640, 360));
    });

    test('lo transparente queda blanco, no negro', () async {
      final reduced = await AIAssistantImageAttachment.fromRaw(
        _png(40, 40, alpha: true),
      );
      final decoded = img.decodeJpg(reduced!.bytes)!;
      final pixel = decoded.getPixel(20, 20);
      expect(pixel.r, greaterThan(240));
      expect(pixel.g, greaterThan(240));
      expect(pixel.b, greaterThan(240));
    });

    test('lo que no es imagen se rechaza', () async {
      expect(
        await AIAssistantImageAttachment.fromRaw(
          Uint8List.fromList(utf8.encode('esto no es una imagen')),
        ),
        isNull,
      );
      expect(await AIAssistantImageAttachment.fromRaw(Uint8List(0)), isNull);
    });
  });

  group('el pedido al gateway', () {
    AIAgentGatewayRequest request(List<AIAssistantImageAttachment> images) =>
        AIAgentGatewayRequest(
          clientRequestId: _request,
          threadId: null,
          message: 'estaba tratando de crear el juego',
          viewContext: AIAgentGatewayViewContext.none(),
          images: images,
        );

    test('sin pantallazos, el pedido es el de siempre', () {
      expect(request(const []).toJson().containsKey('images'), isFalse);
    });

    test('cada pantallazo viaja con su tipo y sus bytes en base64', () {
      final bytes = Uint8List.fromList(<int>[0xff, 0xd8, 0xff, 1, 2, 3]);
      final json = request(<AIAssistantImageAttachment>[
        AIAssistantImageAttachment.forTest(bytes),
      ]).toJson();
      expect(json['images'], <Object?>[
        <String, Object?>{
          'mediaType': 'image/jpeg',
          'data': base64Encode(bytes)
        },
      ]);
    });

    test('más de cuatro no se arman', () {
      final one =
          AIAssistantImageAttachment.forTest(Uint8List.fromList(<int>[1]));
      expect(
        () => request(List<AIAssistantImageAttachment>.filled(5, one)),
        throwsA(isA<AIAgentGatewayContractException>()),
      );
    });

    test('la app avisa que lleva pantallazos', () async {
      late http.Request captured;
      final transport = SupabaseAIAgentGatewayTransport(
        supabaseUrl: 'https://project.supabase.co',
        publishableKey: 'public-project-key',
        accessTokenProvider: () async => 'caller-jwt',
        httpClientFactory: () => MockClient((sent) async {
          captured = sent;
          return http.Response.bytes(
            utf8.encode(jsonEncode(_response())),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }),
      );
      await transport.send(
        <String, Object?>{'version': 1},
        abortTrigger: Completer<void>().future,
      );
      expect(captured.headers['x-vinabike-ai-screenshots'], '1');
    });

    test('el motor manda los pantallazos del turno y nada en los demás',
        () async {
      final transport = _QueueTransport();
      final engine = GatewayAIAssistantTurnEngine(
        client: AIAgentGatewayClient(transport: transport),
        idFactory: () => _request,
      );
      final shot = AIAssistantImageAttachment.forTest(
        Uint8List.fromList(<int>[0xff, 0xd8, 0xff, 9, 9]),
      );
      await engine.sendMessageWithImages(
        'mira',
        images: <AIAssistantImageAttachment>[shot],
        authority: _authority,
      );
      await engine.sendMessage('¿y ahora?', authority: _authority);
      expect((transport.bodies.first['images'] as List).length, 1);
      expect(transport.bodies.last.containsKey('images'), isFalse);
    });
  });

  group('«Revisado»', () {
    test('se separa de la respuesta, una fila por fuente', () {
      final reply = AIAssistantCheckedReply.parse(
        'Ya quedó: la ficha «0» se unió al juego 23325.\n\n'
        'Revisado\n'
        '- Pantallazo 1 · ficha «0» · 4 en bodega · Juego/Set apagado\n'
        '- Pantallazo 2 · lista · 23325 en 0\n'
        '- Base, ahora · 23325-L 4 · 23325-R 4 · 4 juegos',
      );
      expect(reply.body, 'Ya quedó: la ficha «0» se unió al juego 23325.');
      expect(reply.rows.map((row) => row.label), <String>[
        'Pantallazo 1',
        'Pantallazo 2',
        'Base, ahora',
      ]);
      expect(reply.rows.first.screenshot, 1);
      expect(reply.rows.first.detail,
          'ficha «0» · 4 en bodega · Juego/Set apagado');
      expect(reply.rows.last.source, AIAssistantCheckedSource.data);
    });

    test('acepta el título en negrita y nombra igual «Base» y «Guía»', () {
      final reply = AIAssistantCheckedReply.parse(
        'Listo.\n**Revisado**\n- Base · FV-1203 · pagada\n- Guía · Ventas › Facturas',
      );
      expect(reply.rows.map((row) => row.label),
          <String>['Base, ahora', 'Guía del ERP']);
    });

    test('un cierre que no tiene la forma se deja entero, sin perder nada', () {
      const text =
          'Revisado\n- Pantallazo 1 · ficha\ny una frase suelta al final';
      final reply = AIAssistantCheckedReply.parse(text);
      expect(reply.rows, isEmpty);
      expect(reply.body, text);
      expect(AIAssistantCheckedReply.parse('Sin bloque.').rows, isEmpty);
    });

    test('más de cuatro filas no es el bloque', () {
      final rows = List<String>.generate(5, (i) => '- Pantallazo ${i + 1} · x')
          .join('\n');
      expect(AIAssistantCheckedReply.parse('Texto\nRevisado\n$rows').rows,
          isEmpty);
    });
  });

  group('la sesión', () {
    test('el mensaje lleva sus pantallazos y el motor los recibe', () async {
      final engine = _ImageEngine();
      final session = await boundAiSession(engineFactory: () => engine);
      addTearDown(session.dispose);
      final shot =
          AIAssistantImageAttachment.forTest(Uint8List.fromList(<int>[7]));

      expect(session.canAttachImages, isTrue);
      await session.send(
        'mira esto',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
        images: <AIAssistantImageAttachment>[shot],
      );

      expect(engine.messages, <String>['mira esto']);
      expect(engine.images.single.single.sha256, shot.sha256);
      final user = session.transcript.firstWhere(
        (entry) => entry.role == AIAssistantTranscriptRole.user,
      );
      expect(user.images.single.sha256, shot.sha256);
    });

    test('sólo imágenes: el turno lleva un texto que dice cuántas', () async {
      final engine = _ImageEngine();
      final session = await boundAiSession(engineFactory: () => engine);
      addTearDown(session.dispose);
      final shot =
          AIAssistantImageAttachment.forTest(Uint8List.fromList(<int>[7]));

      await session.send(
        '',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
        images: <AIAssistantImageAttachment>[shot, shot],
      );

      expect(engine.messages, <String>['2 pantallazos adjuntos.']);
      final user = session.transcript.firstWhere(
        (entry) => entry.role == AIAssistantTranscriptRole.user,
      );
      expect(user.text, isEmpty,
          reason: 'la burbuja muestra sólo las miniaturas');
    });

    test('un motor sin imágenes no recibe ninguna', () async {
      final session =
          await boundAiSession(engineFactory: () => AIAssistantService());
      addTearDown(session.dispose);
      expect(session.canAttachImages, isFalse);
      final before = session.transcript.length;
      await session.send(
        'mira',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
        images: <AIAssistantImageAttachment>[
          AIAssistantImageAttachment.forTest(Uint8List.fromList(<int>[7])),
        ],
      );
      expect(
        session.transcript.length,
        before,
        reason: 'no se manda a medias',
      );
    });
  });
}
