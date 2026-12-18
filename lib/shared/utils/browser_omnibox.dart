String normalizeBrowserHostForMatch(String value) {
  final normalized = value.trim().toLowerCase();
  return normalized.startsWith('www.') ? normalized.substring(4) : normalized;
}

class BrowserInlineCompletion {
  const BrowserInlineCompletion({
    required this.value,
    required this.selectionStart,
  });

  final String value;
  final int selectionStart;

  int get selectionEnd => value.length;
}

/// Builds the Chrome-style inline host completion for an ordered list of
/// visited domains. The caller owns ranking; this helper only accepts a direct
/// host prefix so a normal search phrase is never rewritten unexpectedly.
BrowserInlineCompletion? browserInlineHostCompletion({
  required String query,
  required Iterable<String> rankedHosts,
}) {
  if (query != query.trim() ||
      query.length < 2 ||
      query.contains(RegExp(r'\s')) ||
      query.contains('://')) {
    return null;
  }

  final lowerQuery = query.toLowerCase();
  final keepsWwwPrefix = lowerQuery.startsWith('www.');
  final hostQuery = keepsWwwPrefix ? lowerQuery.substring(4) : lowerQuery;
  if (hostQuery.isEmpty) return null;

  for (final host in rankedHosts) {
    final normalizedHost = normalizeBrowserHostForMatch(host);
    if (!normalizedHost.startsWith(hostQuery) ||
        normalizedHost.length <= hostQuery.length) {
      continue;
    }

    final completion = keepsWwwPrefix ? 'www.$normalizedHost' : normalizedHost;
    return BrowserInlineCompletion(
      value: completion,
      selectionStart: query.length,
    );
  }

  return null;
}

/// Moves the highlighted omnibox suggestion with the arrow keys.
///
/// `null` means the free-typed text is active (Chrome's behaviour): the first
/// ↓ highlights the first row, ↑ from the first row returns to the free text
/// instead of wrapping, and ↓ past the last row stays on the last row so a
/// held key never cycles surprisingly.
int? nextOmniboxHighlight({
  required int? current,
  required int count,
  required int delta,
}) {
  if (count <= 0 || delta == 0) return null;
  if (current == null) {
    return delta > 0 ? 0 : null;
  }
  final next = current + delta;
  if (next < 0) return null;
  if (next >= count) return count - 1;
  return next;
}

/// Returns a lower score for a stronger local omnibox match.
/// `-1` means the visited site does not match the current input.
int browserSiteMatchRank({
  required String query,
  required String host,
  required String title,
  required String url,
}) {
  final normalizedQuery = query.trim().toLowerCase();
  if (normalizedQuery.isEmpty) return 0;

  final normalizedHost = normalizeBrowserHostForMatch(host);
  final normalizedTitle = title.trim().toLowerCase();
  final normalizedUrl = url.trim().toLowerCase();

  if (normalizedHost == normalizedQuery) return 0;
  if (normalizedHost.startsWith(normalizedQuery)) return 1;
  if (normalizedTitle.startsWith(normalizedQuery)) return 2;
  if (normalizedHost.contains(normalizedQuery)) return 3;
  if (normalizedTitle.contains(normalizedQuery)) return 4;
  if (normalizedUrl.contains(normalizedQuery)) return 5;
  return -1;
}

/// La dirección web que alguien escribió fuera de la barra del navegador —en
/// el buscador del ERP—: `vinabike.cl`, `www.shimano.com/es`,
/// `https://sii.cl`. `null` cuando lo escrito es otra cosa.
///
/// Es más estricta que la barra del navegador, donde todo lo escrito es una
/// dirección o una búsqueda. El buscador recibe en la misma caja montos
/// (`1.234.567`), medidas (`27.5`), códigos de repuesto, correos y nombres de
/// archivo (`factura.pdf`), y nada de eso debe abrir una página al apretar
/// Enter. Sin `http(s)://` ni `www.`, el dominio tiene que terminar en uno de
/// verdad: dos letras de país (`.cl`, `.de`) o un genérico de
/// [_typedGenericTlds]. Lo demás se abre escribiendo el `https://`.
Uri? typedWebAddress(String text) {
  final value = text.trim();
  if (value.isEmpty || value.length > 2048 || value.contains(_whitespace)) {
    return null;
  }
  final lower = value.toLowerCase();
  final explicit = lower.startsWith('http://') || lower.startsWith('https://');
  // `mailto:`, `tel:`, `javascript:` o cualquier otro esquema no es una
  // página; `vinabike.cl:8080` sí (lo que sigue a los dos puntos es puerto).
  if (!explicit && (value.contains('://') || _otherScheme.hasMatch(value))) {
    return null;
  }
  final uri = Uri.tryParse(explicit ? value : 'https://$value');
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return null;
  }
  // `ana@correo.cl` es un correo, no una página con usuario.
  if (uri.userInfo.isNotEmpty) return null;
  final host = uri.host.toLowerCase();
  if (!_webHostShape.hasMatch(host)) return null;
  // Con el esquema escrito, la persona ya dijo que es una dirección.
  if (explicit) return uri;

  final labels = host.split('.');
  final tld = labels.last;
  if (!_lettersOnly.hasMatch(tld)) return null;
  if (labels.first == 'www') return labels.length >= 3 ? uri : null;
  if (tld.length == 2 || _typedGenericTlds.contains(tld)) return uri;
  return null;
}

final RegExp _whitespace = RegExp(r'\s');
final RegExp _otherScheme =
    RegExp(r'^[a-z][a-z0-9+.-]*:(?!\d)', caseSensitive: false);
final RegExp _webHostShape = RegExp(
  r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$',
);
final RegExp _lettersOnly = RegExp(r'^[a-z]{2,}$');

/// Los dominios genéricos que bastan sin `www.` ni `https://`. Quedan fuera
/// los que también son extensiones de archivo (`.zip`, `.mov`) y los que son
/// palabras de repuestos y bicicletas (`.bike`, `.pro`, `.racing`,
/// `.sport`): «dr.bike» se busca, no se abre.
const Set<String> _typedGenericTlds = <String>{
  'com', 'net', 'org', 'info', 'biz', 'edu', 'gov', 'mil', 'int', //
  'app', 'dev', 'page', 'site', 'online', 'website', //
  'store', 'shop', 'tienda', 'market', 'tech', 'cloud', 'digital', //
  'software', 'tools', 'systems', 'network', 'solutions', 'services', //
  'company', 'group', 'agency', 'studio', 'design', 'media', 'news', //
  'blog', 'wiki', 'live', 'life', 'world', 'today', 'global', 'xyz', //
  'name', 'mobi', 'tel', 'asia', 'cat', 'lat', 'club', 'space', 'email', //
  'chat', 'link', 'help', 'zone', 'photo', 'video', 'music', 'travel', //
  'health', 'finance', 'bank', 'money', 'legal', 'ltd', 'inc', 'llc', //
  'aero', 'coop', 'museum', 'jobs', 'academy', 'education', 'social', //
  'marketing',
};
