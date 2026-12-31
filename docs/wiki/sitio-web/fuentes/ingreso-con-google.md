---
titulo: Ingreso con Google (política, botón y navegadores dentro de otras apps)
resumen: dónde rechaza Google el ingreso, cómo pide que se vea su botón y cómo se reconoce hoy el navegador de Instagram, Facebook, TikTok o WhatsApp
tipo: externa
revisado: 2026-12-30
---

# Ingreso con Google

Leído el 2026-12-30 para «Continuar con Google» en el
[pago](../paginas/checkout-y-pedidos.md). Hechos con palabras propias y su
enlace.

## Dónde lo rechaza

- Google no deja entrar desde un navegador metido dentro de otra app
  (`WebView` de Android, `WKWebView` o `UIWebView` de Apple) desde el
  30-sep-2021; responde 403 `disallowed_useragent`. Una pestaña de Safari
  abierta por una app (`SFSafariViewController`) sí sirve:
  <https://developers.googleblog.com/en/upcoming-security-changes-to-googles-oauth-20-authorization-endpoint-in-embedded-webviews/>
  y <https://developers.google.com/identity/protocols/oauth2/web-server>.
- Quien no acepta vuelve con `error=access_denied` (misma página de OAuth).
  Supabase agrega `error_code` sólo a sus propios rechazos, así que
  `access_denied` sin código es que la persona canceló.

## Cómo se reconoce ese navegador

- Por el nombre de la app en el agente. En octubre de 2026, en un iPhone,
  Instagram, Facebook y TikTok ya terminan o incluyen `Safari/604.1`: la prueba
  de siempre, «iPhone sin `Safari/`», no los ve. Nombres: `Instagram`,
  `FBAN`/`FBAV`/`FB_IAB`, `musical_ly`, `trill_`, `BytedanceWebview`:
  <https://hackernoon.com/how-to-detect-instagram-facebook-and-tiktok-in-app-browsers>
  (25-nov-2026, un tercero que los midió, no Meta).
- WhatsApp se anuncia como `WAiOS/` o `WA4A/`, Threads como `Barcelona` y
  Telegram sólo por un objeto en la página (`TelegramWebviewProxy`):
  biblioteca `inapp-spy` 5.0.10, <https://github.com/shalanah/inapp-spy>.
- En Android, `; wv)` marca un `WebView` cualquiera.
- Las apps cambian su agente sin avisar. Si alguien ve la página de error de
  Google, se mira su agente y se agrega a `insideAnApp`
  (`storefront_script.dart`).

## Cómo se ve el botón

- «Continuar con Google» es uno de los tres textos permitidos y se puede
  traducir; la «G» va en sus colores y sobre blanco, nunca de un solo color; en
  el tema claro, fondo `#FFFFFF`, borde `#747775` de 1 px y letra `#1F1F1F`:
  <https://developers.google.com/identity/branding-guidelines>. Google pide su
  letra (Google Sans); la tienda usa la suya, como el resto de sus botones.
