/// Un nombre puesto para probar: «Test», «Test Taller», «Prueba» o «Prueba
/// interna». «Testarossa» o «Ana Test» son nombres como cualquier otro.
///
/// Es la única regla de la app (R-47 de `AGENT_ROOT_FIX_PLAN.md`); la base
/// tiene la misma en `is_test_name_internal`. Si una cambia, cambia la otra en
/// la misma tarea.
bool isTestName(String? name) {
  final label = name?.trim().toLowerCase() ?? '';
  return label == 'test' ||
      label == 'prueba' ||
      label.startsWith('test ') ||
      label.startsWith('prueba ');
}
