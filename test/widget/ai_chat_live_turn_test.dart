import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/ai_assistant_turn_contracts.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_agent_gateway_client.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/ai_assistant_session_service.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/gateway_ai_assistant_turn_engine.dart';
import 'package:vinabike_erp/modules/ai_assistant/widgets/ai_chat_bubble.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

import '../support/ai_assistant_session_harness.dart';

/// Un servidor de mentira que manda los avisos cuando la prueba lo dice.
class _ScriptedTransport implements AIAgentGatewayStreamingTransport {
  void Function(AIAssistantTurnProgress progress)? _onProgress;
  final Completer<void> finish = Completer<void>();

  void emit(AIAssistantTurnProgress progress) => _onProgress?.call(progress);

  @override
  Future<Object?> send(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
  }) async =>
      throw StateError('the panel listens, so the turn must stream');

  @override
  Future<Object?> sendStreaming(
    Map<String, Object?> body, {
    required Future<void> abortTrigger,
    required void Function(AIAssistantTurnProgress progress) onProgress,
  }) async {
    _onProgress = onProgress;
    await finish.future;
    return <String, Object?>{
      'version': 1,
      'threadId': '11111111-1111-4111-8111-111111111111',
      'runId': '22222222-2222-4222-8222-222222222222',
      'text': 'Hay **2** cadenas de 11v.',
      'cards': const <Object?>[],
      'status': 'completed',
    };
  }
}

void main() {
  testWidgets(
      'la pregunta en curso dice qué hace, se escribe y deja la respuesta',
      (tester) async {
    for (final brightness in Brightness.values) {
      final transport = _ScriptedTransport();
      final session = AIAssistantSessionService(
        engineFactory: () => GatewayAIAssistantTurnEngine(
          client: AIAgentGatewayClient(transport: transport),
        ),
        usageRepositoryFactory: () => const SilentAIAssistantUsageRepository(),
      );
      await session.synchronize(
        authUserId: 'user-test',
        profile: aiTestProfile(),
        profileIsLoading: false,
        profileLoadIssue: null,
        cachedTenantId: 'tenant-test',
        resolveTenantId: () async => 'tenant-test',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.resolve(
            preset: AppearancePresets.vinabike,
            brightness: brightness,
          ),
          home: Scaffold(
            body: SizedBox(
              width: 420,
              height: 700,
              child: ChangeNotifierProvider<AIAssistantSessionService>.value(
                value: session,
                child: const AIChatPanel(
                  jobs: [],
                ),
              ),
            ),
          ),
        ),
      );

      final sending = session.send(
        '¿hay stock de 11v?',
        services: const AIAssistantTurnServices(),
        visibleJobs: const [],
        hasVisibleJobsContext: false,
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('ai-chat-live-turn')), findsOneWidget);
      expect(find.text('Pensando…'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);

      transport.emit(const AIAssistantTurnStatus('Revisando el inventario…'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Revisando el inventario…'), findsOneWidget);
      final status = tester.widget<Text>(
        find.byKey(const ValueKey('ai-chat-live-status')),
      );
      // Sin burbuja desde el lienzo de pantallazos (2026-12-12): el estado se
      // lee contra el fondo del panel, igual que la respuesta.
      final ground = Theme.of(
              tester.element(find.byKey(const ValueKey('ai-chat-live-turn'))))
          .scaffoldBackgroundColor;
      expect(
        _contrastRatio(status.style!.color!, ground),
        greaterThanOrEqualTo(4.5),
      );

      transport.emit(const AIAssistantTurnTextDelta('Hay **2** '));
      transport.emit(const AIAssistantTurnTextDelta('cadenas'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Revisando el inventario…'), findsNothing);
      expect(find.textContaining('cadenas'), findsOneWidget);

      transport.finish.complete();
      await sending;
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const ValueKey('ai-chat-live-turn')), findsNothing);
      expect(find.textContaining('cadenas de 11v'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      session.dispose();
    }
  });
}

double _contrastRatio(Color foreground, Color background) {
  final lighter = foreground.computeLuminance() > background.computeLuminance()
      ? foreground
      : background;
  final darker = identical(lighter, foreground) ? background : foreground;
  return (lighter.computeLuminance() + 0.05) /
      (darker.computeLuminance() + 0.05);
}
