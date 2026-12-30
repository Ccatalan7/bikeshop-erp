import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/shared/services/gemini_proxy_service.dart';

/// Con la tarea se sabe quién gasta en Claude (20261231340000). Que los códigos sean
/// los del servidor lo cuida `gemini-proxy/usage_ledger_test.ts`.
void main() {
  test('cada pregunta dice de qué parte de la app viene', () async {
    final sent = <Map<String, dynamic>>[];
    final client = SupabaseClient(
      'https://example.supabase.co',
      'anon',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'text': 'listo'}), 200,
            headers: const {'content-type': 'application/json'});
      }),
    );
    addTearDown(client.dispose);
    final service = GeminiProxyService(client: client);
    expect(
        await service.generateText(
            task: AiTask.supplierSpecs, prompt: 'Lee', model: 'liviano'),
        'listo');
    await service.generateContent(
        task: AiTask.mailReply, model: 'liviano', contents: const []);
    expect([for (final body in sent) body['task']],
        ['supplier_specs', 'mail_reply']);
    expect(sent.first['action'], 'generate-content');
  });

  test('un código, una tarea', () {
    final codes = {for (final task in AiTask.values) task.code};
    expect(codes, hasLength(AiTask.values.length));
    expect(codes, everyElement(matches(r'^[a-z][a-z0-9_]{2,40}$')));
  });
}
