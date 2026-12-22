// La imagen de Google pesa cerca de 500 KB, y una lista muestra decenas de bicis. A calidad
// 82 queda en menos de 200 y a la vista es la misma.
import {
  ImageMagick,
  initializeImageMagick,
  MagickFormat,
} from "npm:@imagemagick/magick-wasm@0.0.35";

let ready: Promise<void> | null = null;

export async function lighten(jpeg: Uint8Array): Promise<Uint8Array> {
  ready ??= Deno.readFile(
    new URL("magick.wasm", import.meta.resolve("npm:@imagemagick/magick-wasm@0.0.35")),
  ).then(initializeImageMagick);
  await ready;
  return ImageMagick.read(jpeg, (image) => {
    image.quality = 82;
    return image.write(MagickFormat.Jpeg, (data) => Uint8Array.from(data));
  });
}
