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
  final files = migrations
      .listSync()
      .whereType<File>()
      .where((file) => file.path.endsWith('.sql'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    _readVolatility(file.readAsStringSync(), history);
  }
  return history;
}

void _readVolatility(String sql, Map<String, Set<String>> history) {
  for (final match in _createFunction.allMatches(sql)) {
    final name = match.group(1)!.toLowerCase();
    history.putIfAbsent(name, () => {}).add(_declaredAt(sql, match.end));
  }
  for (final match in _alterFunction.allMatches(sql)) {
    history
        .putIfAbsent(match.group(1)!.toLowerCase(), () => {})
        .add(match.group(2)!.toLowerCase());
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
