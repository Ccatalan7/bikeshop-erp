import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/network/request_safety.dart';

/// R-93 (2026-12-14): la app decidía si una función lee o escribe por su
/// nombre (`get_`, `list_`…) y una lista escrita a mano. Una lectura nueva que
/// se llamaba `*_v1` caía como escritura: si se cortaba, la pantalla decía
/// «Sin guardar» por algo que nadie cambió, y no se reintentaba. Ese día eran
/// 69 funciones que la base declara `STABLE` o `IMMUTABLE`, o sea lecturas que
/// Postgres no deja escribir.
///
/// La base ya lo declara: esta prueba lee las migraciones y exige que toda
/// función que la app llama y que nunca fue `VOLATILE` se clasifique como
/// lectura. Si falla, el nombre va en `_readsWithoutReadName`
/// (`lib/shared/services/network/request_safety.dart`).
void main() {
  test('lo que la base declara de sólo lectura, la app lo trata como lectura',
      () {
    final declared = _volatilityHistory(Directory('supabase/migrations'));
    final called = _rpcsCalledByTheApp(Directory('lib'));
    expect(called.length, greaterThan(100),
        reason: 'la búsqueda de llamadas dejó de encontrar las de la app');

    final treatedAsWrites = <String>[];
    var declaredReads = 0;
    for (final name in called) {
      final history = declared[name];
      if (history == null || history.contains('volatile')) continue;
      declaredReads++;
      final safety = classifyRequest(
        'POST',
        Uri.parse('https://example.supabase.co/rest/v1/rpc/$name'),
      );
      if (safety.effect != RequestEffect.read) treatedAsWrites.add(name);
    }
    // El 2026-12-14 eran 142: con muchas menos, la lectura de las migraciones
    // dejó de reconocer cómo se declaran y la prueba pasaría en blanco.
    expect(declaredReads, greaterThan(100),
        reason: 'la lectura de las migraciones dejó de encontrar lecturas');
    treatedAsWrites.sort();
    expect(
      treatedAsWrites,
      isEmpty,
      reason: 'Estas funciones son STABLE o IMMUTABLE en todas sus '
          'definiciones y la app las trata como guardados: van en '
          '_readsWithoutReadName.',
    );
  });

  // La base no las puede declarar `STABLE`: al leerlas anotan qué se vio o
  // cierran lo que ya se resolvió. Leer dos veces da lo mismo, y nadie cambió
  // nada: con la conexión lenta decían «Guardando…» (2026-12-28).
  test('lo que se pone al día al leerse también es una lectura', () {
    for (final name in const [
      'agent_today_v1',
      'chat_review_overview_v1',
      'chat_review_notes_v1',
      'job_parts_v1',
      'product_merge_preview_v1',
    ]) {
      final safety = classifyRequest(
        'POST',
        Uri.parse('https://example.supabase.co/rest/v1/rpc/$name'),
      );
      expect(safety.effect, RequestEffect.read, reason: name);
      expect(safety.belongsInJournal, isFalse, reason: name);
    }
  });

  // El nombre engaña: `count_online_order_shelf_v1` cuenta el estante y corrige el
  // stock, y por partir con `count_` pasaba por lectura. Esperaba turno detrás de
  // las demás y un corte la mandaba dos veces (2026-12-30).
  test('lo que la base deja escribir no es una lectura sólo por su nombre', () {
    final last = <String, String>{};
    for (final file in _migrations(Directory('supabase/migrations'))) {
      _readVolatility(file.readAsStringSync(), {}, last: last);
    }
    final named = _namesInTheApp(Directory('lib'));
    final treatedAsReads = [
      for (final MapEntry(key: name, value: volatility) in last.entries)
        if (volatility == 'volatile' &&
            named.contains(name) &&
            !_reviewedReads.contains(name) &&
            classifyRequest(
                        'POST',
                        Uri.parse(
                            'https://example.supabase.co/rest/v1/rpc/$name'))
                    .effect ==
                RequestEffect.read)
          name
    ]..sort();
    expect(
      treatedAsReads,
      isEmpty,
      reason: 'La base deja que estas funciones escriban y la app las trata '
          'como lecturas: van en _writesDespiteReadName o, si leerlas dos veces '
          'da lo mismo, en _reviewedReads de esta prueba.',
    );
    final counted = classifyRequest(
      'POST',
      Uri.parse('https://example.supabase.co/rest/v1/rpc/'
          'count_online_order_shelf_v1'),
    );
    expect(counted.isWrite, isTrue);
    expect(counted.replayIsHarmless, isFalse);
    expect(counted.label, 'Conteo de un pedido web');
  });

  test('la lectura de las migraciones distingue lo declarado', () {
    const sql = '''
create or replace function public.lee_v1(p uuid)
returns int language sql stable as \$\$ select 1 \$\$;
create function public.escribe_v1() returns void as \$body\$
begin insert into t values (1); end;
\$body\$ language plpgsql;
create function public.pura_v1() returns int as \$\$ select 2 \$\$
language sql immutable;
alter function public.escribe_v1() stable;
''';
    final history = <String, Set<String>>{};
    _readVolatility(sql, history);
    expect(history['lee_v1'], {'stable'});
    expect(history['escribe_v1'], {'volatile', 'stable'});
    expect(history['pura_v1'], {'immutable'});
  });
}

/// Sin declarar de sólo lectura, y miradas una por una el 2026-12-30: leen, o se
/// ponen al día al leerse. Pedirlas dos veces da lo mismo.
const _reviewedReads = {
  'agent_today_v1',
  'calculate_net_income',
  'chat_reply_propose_v1',
  'chat_review_notes_v1',
  'chat_review_overview_v1',
  'find_compatible_hubs',
  'find_compatible_spokes',
  'get_backup_summary',
  'get_balance_sheet_data',
  'get_expense_aggregate_save_operation',
  'get_expense_breakdown',
  'get_expense_period_details',
  'get_income_expense_daily_timeseries',
  'get_income_expense_timeseries',
  'get_income_statement_data',
  'get_my_erp_profile',
  'get_online_order_correction_preview',
  'get_product_conversion_status',
  'get_public_online_order_by_access_token',
  'get_purchase_payment_edit_operation',
  'get_sales_payment_edit_operation',
  'get_stock_adjustment_details',
  'get_trial_balance',
  'job_parts_v1',
  'preview_next_document_number',
  'product_merge_preview_v1',
  'shop_computer_v1',
  'shop_sign_in_state_v1',
  'today_since_v1',
};

final _createFunction = RegExp(
  r'create\s+(?:or\s+replace\s+)?function\s+(?:public\.)?"?([a-z0-9_]+)"?\s*\(',
  caseSensitive: false,
);
final _alterFunction = RegExp(
  r'alter\s+function\s+(?:public\.)?([a-z0-9_]+)\s*\([^;]*?\)\s+(stable|immutable|volatile)\b',
  caseSensitive: false,
);
final _bodyStart = RegExp(r'\bas\s+(\$[a-z0-9_]*\$)', caseSensitive: false);
final _immutable = RegExp(r'\bimmutable\b', caseSensitive: false);
final _stable = RegExp(r'\bstable\b', caseSensitive: false);
final _rpcCall = RegExp(r'''\.rpc(?:<[^>]*>)?\(\s*['"]([a-z0-9_]+)['"]''');

/// Cada volatilidad con que se definió cada función, en todas las migraciones.
Map<String, Set<String>> _volatilityHistory(Directory migrations) {
  final history = <String, Set<String>>{};
  for (final file in _migrations(migrations)) {
    _readVolatility(file.readAsStringSync(), history);
  }
  return history;
}

List<File> _migrations(Directory migrations) => migrations
    .listSync()
    .whereType<File>()
    .where((file) => file.path.endsWith('.sql'))
    .toList()
  ..sort((a, b) => a.path.compareTo(b.path));

/// [last]: cómo quedó cada una, según su última definición.
void _readVolatility(String sql, Map<String, Set<String>> history,
    {Map<String, String>? last}) {
  void note(String name, String declared) {
    history.putIfAbsent(name, () => {}).add(declared);
    last?[name] = declared;
  }

  for (final match in _createFunction.allMatches(sql)) {
    note(match.group(1)!.toLowerCase(), _declaredAt(sql, match.end));
  }
  for (final match in _alterFunction.allMatches(sql)) {
    note(match.group(1)!.toLowerCase(), match.group(2)!.toLowerCase());
  }
}

/// La volatilidad va antes del cuerpo o después de él, hasta el `;`.
String _declaredAt(String sql, int from) {
  var body = _bodyStart.firstMatch(sql.substring(from));
  // Un cuerpo entre comillas simples: el `as $$` encontrado es de otra
  // sentencia, después del `;` de ésta.
  final statementEnd = sql.indexOf(';', from);
  if (body != null && statementEnd >= 0 && from + body.start > statementEnd) {
    body = null;
  }
  String declaration;
  if (body == null) {
    final end = sql.indexOf(';', from);
    declaration = sql.substring(from, end < 0 ? sql.length : end);
  } else {
    final bodyAt = from + body.start;
    final tag = body.group(1)!;
    final close = sql.indexOf(tag, from + body.end);
    var trailer = '';
    if (close >= 0) {
      final end = sql.indexOf(';', close + tag.length);
      trailer = sql.substring(close + tag.length, end < 0 ? sql.length : end);
    }
    declaration = '${sql.substring(from, bodyAt)} $trailer';
  }
  if (_immutable.hasMatch(declaration)) return 'immutable';
  if (_stable.hasMatch(declaration)) return 'stable';
  return 'volatile';
}

Set<String> _rpcsCalledByTheApp(Directory lib) {
  final names = <String>{};
  for (final file in lib.listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart')) continue;
    for (final match in _rpcCall.allMatches(file.readAsStringSync())) {
      names.add(match.group(1)!);
    }
  }
  return names;
}

/// Todo lo que la app nombra entre comillas simples: una función también llega como
/// argumento de otra que la llama.
Set<String> _namesInTheApp(Directory lib) {
  final literal = RegExp(r"'([a-z][a-z0-9_]+)'");
  final names = <String>{};
  for (final file in lib.listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.dart') ||
        file.path.endsWith('request_safety.dart')) {
      continue;
    }
    for (final match in literal.allMatches(file.readAsStringSync())) {
      names.add(match.group(1)!);
    }
  }
  return names;
}
