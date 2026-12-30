import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'workspace_manager.dart';

/// Quién tiene ahora algo escrito que todavía no se guarda.
///
/// La app se actualiza sola cuando nadie la está usando
/// (`desktop_auto_update.dart`), y para eso tiene que saber si cerrarla bota el
/// trabajo de alguien. Cada editor responde por lo suyo: con
/// [HoldsUnsavedWork] en su `State`, o con [watch] y [release] si vive en un
/// servicio. Sólo se pregunta: nunca abre un diálogo ni cambia nada.
///
/// Contrato: docs/architecture/write-durability-contract.md. Que ningún editor
/// se quede afuera lo revisa `test/unit/unsaved_work_contract_test.dart`.
abstract final class UnsavedWork {
  static final Map<Object, (ValueGetter<bool>, ValueGetter<String?>)> _probes =
      Map.identity();

  /// [lostAs] nombra lo que se pierde cuando cambia la persona que usa el computador
  /// del taller. Nulo es que le vuelve solo cuando entra de nuevo; vacío, que no hay
  /// nada que perder: una búsqueda, o algo que ya va en camino.
  static void watch(
    Object owner,
    ValueGetter<bool> hasUnsaved, {
    ValueGetter<String?> lostAs = _something,
  }) {
    _probes[owner] = (hasUnsaved, lostAs);
  }

  static String? _something() => 'Algo sin guardar';

  static void release(Object owner) {
    _probes.remove(owner);
  }

  /// Si una de las preguntas falla, cuenta como que sí: cerrar por no haber
  /// podido preguntar es peor que esperar.
  static bool get any {
    for (final (hasUnsaved, _) in _probes.values.toList(growable: false)) {
      try {
        if (hasUnsaved()) return true;
      } catch (error) {
        debugPrint('⚠️ [UnsavedWork] no se pudo preguntar: $error');
        return true;
      }
    }
    return false;
  }

  /// Lo que se perdería al cambiar la persona que usa el computador, por el nombre de
  /// donde está. Lo que le vuelve solo a quien lo escribió no se cuenta.
  static List<String> get namesLost {
    final names = <String>{};
    for (final (hasUnsaved, lostAs) in _probes.values.toList(growable: false)) {
      try {
        if (!hasUnsaved()) continue;
        if (lostAs() case final name? when name.isNotEmpty) names.add(name);
      } catch (error) {
        debugPrint('⚠️ [UnsavedWork] no se pudo preguntar: $error');
        names.add(_something()!);
      }
    }
    if (_touchedForm() case final form?) names.add(placeOf(form));
    return names.toList(growable: false);
  }

  /// Cuántas cosas a medio escribir le quedan guardadas a quien se va.
  static int get kept {
    var kept = 0;
    for (final (hasUnsaved, lostAs) in _probes.values.toList(growable: false)) {
      try {
        if (hasUnsaved() && lostAs() == null) kept++;
      } catch (error) {
        debugPrint('⚠️ [UnsavedWork] no se pudo preguntar: $error');
      }
    }
    return kept;
  }

  /// Dónde está algo: su herramienta de la barra derecha o su pestaña. Lo que no está
  /// en ninguna es un cuadro abierto encima.
  static String placeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<UnsavedPlace>()?.name ??
      context.read<Workspace?>()?.title ??
      'Cuadro abierto';

  @visibleForTesting
  static void reset() => _probes.clear();
}

/// Cómo se llama lo que está abierto aquí, para lo que no vive en una pestaña.
class UnsavedPlace extends InheritedWidget {
  const UnsavedPlace({super.key, required this.name, required super.child});

  final String name;

  @override
  bool updateShouldNotify(UnsavedPlace oldWidget) => false;
}

/// Un editor que sabe si tiene algo sin guardar.
mixin HoldsUnsavedWork<T extends StatefulWidget> on State<T> {
  /// Lo que se perdería si la app se cerrara en este momento.
  bool get holdsUnsavedWork;

  /// Cómo se llama lo que se pierde al cambiar la persona que usa el computador del
  /// taller: si nadie dice otra cosa, dónde está. Nulo y vacío, como en
  /// [UnsavedWork.watch].
  String? get lostToAnother => UnsavedWork.placeOf(context);

  @override
  void initState() {
    super.initState();
    UnsavedWork.watch(
      this,
      () => mounted && holdsUnsavedWork,
      lostAs: () => lostToAnother,
    );
  }

  @override
  void dispose() {
    UnsavedWork.release(this);
    super.dispose();
  }
}

/// Si alguien cambió un campo de un formulario abierto que no responde por su
/// cuenta: las páginas chicas (una cuenta contable, una categoría) se cierran
/// hoy sin preguntar, y lo escrito en ellas vive sólo en la pantalla.
///
/// Cuenta sólo lo que está dentro de un [Form]: el filtro de una lista usa los
/// mismos controles y no hay nada que guardar en él. No entra en un editor con
/// [HoldsUnsavedWork]: ése ya contestó, y sus campos siguen «tocados» aunque
/// haya guardado.
bool hasTouchedForm() => _touchedForm() != null;

Element? _touchedForm() {
  Element? found;
  void visit(Element element, {required bool inForm}) {
    if (found != null) return;
    final inside = inForm || element.widget is Form;
    if (element is StatefulElement) {
      final state = element.state;
      if (state is HoldsUnsavedWork) return;
      if (inside && state is FormFieldState && state.hasInteractedByUser) {
        found = element;
        return;
      }
    }
    element.visitChildren((child) => visit(child, inForm: inside));
  }

  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root, inForm: false);
  return found;
}

/// Si hay algo escrito en algún campo dentro de [context]: para un panel que
/// junta muchas herramientas chicas (un chat, una tarea rápida) y no tiene un
/// solo «sin guardar». No entra en un editor con [HoldsUnsavedWork]: una
/// respuesta que propuso Claude llena un campo sin que nadie haya escrito nada.
bool hasTypedTextWithin(BuildContext context) {
  var found = false;
  void visit(Element element) {
    if (found) return;
    if (element is StatefulElement && element.state is HoldsUnsavedWork) return;
    final widget = element.widget;
    if (widget is EditableText) {
      found = !widget.readOnly && widget.controller.text.trim().isNotEmpty;
      return;
    }
    element.visitChildElements(visit);
  }

  context.visitChildElements(visit);
  return found;
}
