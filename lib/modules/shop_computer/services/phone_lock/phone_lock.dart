import '../../models/shop_computer.dart';
import 'phone_lock_io.dart' if (dart.library.js_interop) 'phone_lock_web.dart'
    as platform;

/// Con qué confirma alguien que es él, en este teléfono.
enum PhoneLockKind {
  face('Face ID'),
  touch('Touch ID'),
  finger('Huella'),
  code('Código del teléfono');

  const PhoneLockKind(this.label);
  final String label;
}

/// Por qué no salió la firma.
enum PhoneLockTrouble {
  /// Cerró el cuadro, o se le acabó el tiempo.
  cancelled,

  /// La llave de este teléfono ya no sirve: hay que activarlo de nuevo.
  lost,
  failed,
}

class PhoneLockException implements Exception {
  const PhoneLockException(this.trouble);
  final PhoneLockTrouble trouble;
}

/// La llave con que este teléfono confirma a su dueño en el computador del taller.
///
/// Vive en el almacén seguro del teléfono y firma sólo después de la huella, la cara o
/// el código: la huella no sale de ahí, y el ERP no la ve. En la app de Android, en su
/// almacén de llaves; en el ERP del navegador, una passkey. Lo que se firma lo comprueba
/// `supabase/functions/shift-session/phone_proof.ts`.
abstract class PhoneLock {
  factory PhoneLock.ofThisPhone() = platform.PlatformPhoneLock;

  /// Con qué se abre. Nulo: este aparato no puede confirmar a nadie.
  Future<PhoneLockKind?> kind();

  /// Este teléfono tiene la llave de [userId], entre las que conoce la base.
  Future<bool> knows(PhoneSignIn asked, String userId);

  /// Pide la huella y firma [number]. Con [activate] hace la llave primero.
  ///
  /// Se llama directo desde el toque, sin esperar nada antes: Safari sólo abre Face ID
  /// si la persona acaba de tocar. Lanza [PhoneLockException].
  Future<Map<String, String>> sign(PhoneSignIn asked, int number,
      {required String userId, required bool activate});
}
