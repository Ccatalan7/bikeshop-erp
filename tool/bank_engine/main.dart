import 'dart:js_interop';

import 'wire.dart';

@JS('globalThis.__bankRead')
external set _read(JSFunction value);
@JS('globalThis.__bankDecide')
external set _decide(JSFunction value);

void main() {
  _read = ((JSString input) => readStatement(input.toDart).toJS).toJS;
  _decide = ((JSString input) => decide(input.toDart).toJS).toJS;
}
