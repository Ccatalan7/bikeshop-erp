/// Si lo que se le escribe a un compañero pide una respuesta.
///
/// Decide si «Espera respuesta» viene puesto: se ve antes de enviar y se cambia
/// con un toque, así que basta con acertar casi siempre. El dueño dicta y el
/// dictado no pone signos: cuentan también las palabras con que se pregunta.
///
/// La base usa el mismo patrón para una nota de voz, que se lee después de
/// enviada (`team_asks_internal`); `test/unit/team_asks_test.dart` revisa que
/// sigan iguales.
bool teamAsks(String text) => _asks.hasMatch(_plain(text));

/// Es una pregunta de vuelta («¿cuál?») y no una respuesta que además pregunta
/// («lista, ¿le aviso?»): empieza preguntando.
bool teamAsksBack(String text) =>
    teamAsks(_plain(text).split(RegExp(r'[.,;:!\n]')).first);

String _plain(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[ \t]+'), ' ').trim();

/// Un signo de pregunta; o, al empezar la frase, una palabra que pregunta o
/// «puedes…»; o, en cualquier parte, «dime…», «mándame…», «me avisas…», si no
/// es para después («me avisas cuando llegue»).
const teamAsksPattern = r'[¿?]'
    r'|(^|[.,;:!\n] ?)((y|oye|hola|ya|pero|entonces|oiga) )*'
    r'(qué|cuál|cuáles|cual|cuales|cu[aá]nt[oa]s?|cuándo|d[oó]nde|quién|quiénes|quien|cómo|por qué|a qué|en qué|para qué'
    r'|como (va|van|vas|está|están|quedó|quedaron|estamos|anda)'
    r'|puedes|puede|podrías|podrás|puedo|podemos|alcanzas|alcanzaste|sabes|viste)( |$)'
    r'|(^|[ .,;:!\n])'
    r'(dime|cu[eé]ntame|conf[ií]rmame|resp[oó]ndeme|cont[eé]stame|m[aá]ndame|env[ií]ame|mu[eé]strame'
    r'|me (cuentas|confirmas|respondes|contestas|mandas|envías)|necesito saber|quiero saber'
    r'|(av[ií]same|me avisas|me dices)(?! (cuando|apenas|si|en cuanto|después|luego|mañana)))( |[.,;:!\n]|$)';

final _asks = RegExp(teamAsksPattern);
