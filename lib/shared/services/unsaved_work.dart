import 'package:flutter/widgets.dart';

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
  static final Map<Object, ValueGetter<bool>> _probes = Map.identity();

  static void watch(Object owner, ValueGetter<bool> hasUnsaved) {
    _probes[owner] = hasUnsaved;
  }

  static void release(Object owner) {
    _probes.remove(owner);
  }

  /// Si una de las preguntas falla, cuenta como que sí: cerrar por no haber
  /// podido preguntar es peor que esperar.
  static bool get any {
    for (final hasUnsaved in _probes.values.toList(growable: false)) {
      try {
        if (hasUnsaved()) return true;
      } catch (error) {
        debugPrint('⚠️ [UnsavedWork] no se pudo preguntar: $error');
        return true;
      }
    }
    return false;
  }

  @visibleForTesting
  static void reset() => _probes.clear();
}

/// Un editor que sabe si tiene algo sin guardar.
mixin HoldsUnsavedWork<T extends StatefulWidget> on State<T> {
  /// Lo que se perdería si la app se cerrara en este momento.
  bool get holdsUnsavedWork;

  @override
  void initState() {
    super.initState();
    UnsavedWork.watch(this, () => mounted && holdsUnsavedWork);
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
bool hasTouchedForm() {
  var found = false;
  void visit(Element element, {required bool inForm}) {
    if (found) return;
    final inside = inForm || element.widget is Form;
    if (element is StatefulElement) {
      final state = element.state;
      if (state is HoldsUnsavedWork) return;
      if (inside && state is FormFieldState && state.hasInteractedByUser) {
        found = true;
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
/// solo «sin guardar».
bool hasTypedTextWithin(BuildContext context) {
  var found = false;
  void visit(Element element) {
    if (found) return;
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
