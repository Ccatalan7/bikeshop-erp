import 'dart:io';

/// Una conexión desde fuera de Chile tarda un cuarto de segundo; cuatro
/// alcanzan para dos reintentos de una red mala.
const Duration _connectTimeout = Duration(seconds: 4);

Future<bool> supplierSiteOpensFromHere(String origin) async {
  final site = Uri.tryParse(origin);
  if (site == null || site.host.isEmpty) return false;
  try {
    final socket = await Socket.connect(
      site.host,
      site.hasPort ? site.port : 443,
      timeout: _connectTimeout,
    );
    socket.destroy();
    return true;
  } on SocketException {
    return false;
  }
}
