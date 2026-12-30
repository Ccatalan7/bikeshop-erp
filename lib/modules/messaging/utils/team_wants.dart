import '../models/message.dart';

/// Lo que un mensaje dice que hay que pedir.
class TeamWanted {
  const TeamWanted({
    required this.what,
    required this.search,
    this.quantity = 1,
  });

  /// Como lo escribió: «cámaras aro 20».
  final String what;

  /// Con lo que se busca en el catálogo: «cámara 20».
  final String search;
  final int quantity;

  /// `2 cámaras aro 20`; una sola va sin número.
  String get title => quantity > 1
      ? '$quantity $what'
      : what[0].toUpperCase() + what.substring(1);
}

/// «Hay que pedirle dos cámaras»: qué y cuántas, para ofrecer anotarlo en el
/// trabajo. Nulo si no lo dice. Sólo ofrece: con equivocarse no se anota nada.
TeamWanted? teamWantsPart(String text) {
  final match = _wants.firstMatch(text.toLowerCase());
  if (match == null) return null;
  final rest = text.substring(match.end).split(_end).first.trim();
  final words = rest.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  var quantity = 1;
  while (words.isNotEmpty) {
    final first = words.first.toLowerCase();
    if (_numbers[first] ?? int.tryParse(first) case final many?) {
      if (many < 1 || many > 50) return null;
      quantity = many;
    } else if (!_articles.contains(first)) {
      break;
    }
    words.removeAt(0);
  }
  if (words.isEmpty || words.length > 8) return null;
  final what = words.join(' ');
  if (what.length < 3 || _nothing.contains(words.first.toLowerCase())) {
    return null;
  }
  return TeamWanted(
    what: what,
    search: [
      for (final word in words)
        if (!_small.contains(word.toLowerCase())) _one(word),
    ].join(' '),
    quantity: quantity,
  );
}

/// Lo que dice [message], escrito o en una nota de voz ya leída.
String teamWordsOf(Message message) =>
    message.transcript ??
    message.metadata['caption'] as String? ??
    (message.type == 'text' ? message.content : '');

final _wants = RegExp(
  r'(?:(?:hay|habr[ií]a|hab[ií]a|tienes|tenemos|falta|toca) (?:que )?'
  r'(?:pedir|encargar|comprar)(?:le|les|lo|la|los|las|me|nos|sel[oa]s?)?'
  r'|(?:^|[ .,;:!?\n])(?:p[ií]de|enc[aá]rga|c[oó]mpra)(?:le|les|me))[ \n]+',
);

/// Hasta ahí llega lo que se pide.
final _end = RegExp(
    r'[.,;:!?¿\n()]| (?:para|porque|pero|y|a|al|si|cuando|antes|hoy|mañana) ',
    caseSensitive: false);

const _numbers = {
  'un': 1, 'una': 1, 'uno': 1, 'dos': 2, 'tres': 3, 'cuatro': 4, //
  'cinco': 5, 'seis': 6, 'par': 2, 'ocho': 8, 'diez': 10,
};
const _articles = {
  'el',
  'la',
  'los',
  'las',
  'unos',
  'unas',
  'de',
  'otra',
  'otro',
  'otras',
  'otros'
};
const _nothing = {
  'algo',
  'eso',
  'esto',
  'todo',
  'más',
  'perdón',
  'permiso',
  'hora',
  'ayuda',
  'que'
};

/// El catálogo no las escribe: «Cámara 20x1.95», no «cámara aro 20».
const _small = {
  'aro',
  'de',
  'del',
  'la',
  'el',
  'los',
  'las',
  'con',
  'para',
  'nueva',
  'nuevo',
  'nuevas',
  'nuevos'
};

/// «cámaras» se busca como «cámara», «piñones» como «piñón».
String _one(String word) {
  if (word.length < 5 || word.contains(RegExp('[0-9]'))) return word;
  if (word.endsWith('ones')) return '${word.substring(0, word.length - 4)}ón';
  return word.contains(RegExp(r'[aeiouáéíóú]s$'))
      ? word.substring(0, word.length - 1)
      : word;
}
