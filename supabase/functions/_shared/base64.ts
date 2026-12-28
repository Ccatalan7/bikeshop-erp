/// Bytes a base64 sin gastar decenas de veces su tamaño en memoria.
///
/// El `encodeBase64` de la biblioteca estándar arma el texto sumando letra por letra, y V8
/// guarda cada suma hasta que alguien lo lee: 5,8 MB de fotos ocupaban 251 MB. Una función
/// tiene 256. El 2026-12-28 las ocho fotos de una bici botaron la lectura cuatro veces
/// seguidas («Memory limit exceeded», 546), y la quinta pasó por pesar un poco menos. Así
/// son 29 MB, y demora la mitad.
///
/// Toda foto que va dentro de un pedido se convierte con esta función.
export function base64Of(bytes: Uint8Array): string {
  // Múltiplo de tres: cada trozo cierra sin relleno y se pueden pegar.
  const step = 32_766;
  const pieces: string[] = [];
  for (let at = 0; at < bytes.length; at += step) {
    pieces.push(btoa(String.fromCharCode(...bytes.subarray(at, at + step))));
  }
  return pieces.join("");
}
