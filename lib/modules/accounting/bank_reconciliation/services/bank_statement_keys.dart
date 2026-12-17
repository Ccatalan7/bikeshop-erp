/// The keys a bank may have put on the statement it mails, from the account
/// holder's RUT. Banco de Chile says which one in its own message: the last
/// four digits, without the check digit. The others are the ones the rest of
/// the Chilean banks use. Nothing here is stored: the RUT is already in the
/// company's record.
List<String> bankStatementKeysFor(String? rut) {
  final raw = (rut ?? '').trim().toUpperCase();
  final dash = raw.lastIndexOf('-');
  final digits = RegExp(r'[^0-9]');
  final body = (dash < 0 ? raw : raw.substring(0, dash)).replaceAll(digits, '');
  if (body.length < 4) return const <String>[];
  final check = dash < 0 ? '' : raw.substring(dash + 1).trim();
  return <String>{
    body.substring(body.length - 4),
    body.substring(0, 4),
    body,
    if (check.isNotEmpty) '$body$check',
    if (check.isNotEmpty) '$body-$check',
  }.toList(growable: false);
}
