// Abre una página en WebKit, el motor de Safari, con el tamaño y el nombre de un
// iPhone y sin mostrar una ventana. Dice cuándo dibujó Flutter, cuándo se fue el
// logo y qué errores hubo, y deja una foto.
//
//   swift scripts/dev/webkit_open.swift <dirección> <foto.png> [segundos] [sesión]
//
// La sesión es la de local_shop (`.tmp/local_shop/session.json`): entra con la
// usuaria inventada y los datos salen de su REST, como en drive.cjs.
//
// Es el WebKit de macOS, no un iPhone: el teclado, Compartir, Face ID y la memoria
// que da el teléfono se prueban en uno.
import AppKit
import WebKit

let args = CommandLine.arguments
guard args.count >= 3, let address = URL(string: args[1]) else {
  print("webkit_open.swift <dirección> <foto.png> [segundos] [sesión]")
  exit(2)
}
let photo = URL(fileURLWithPath: args[2])
let seconds = args.count > 3 ? Double(args[3]) ?? 15 : 15
let session = args.count > 4 ? try String(contentsOfFile: args[4], encoding: .utf8) : "null"

let inPage = """
  (() => {
    const say = (text) => webkit.messageHandlers.said.postMessage(`${(performance.now() / 1000).toFixed(1)} s · ${text}`);
    addEventListener('error', (e) => say('error: ' + (e.message || e.target?.src || e.target?.href)), true);
    addEventListener('unhandledrejection', (e) => say('error: ' + e.reason));
    const wrote = console.error.bind(console);
    console.error = (...all) => { say('error: ' + all.join(' ')); wrote(...all); };

    const session = \(session);
    if (session) {
      localStorage.setItem('sb-127-auth-token', JSON.stringify(session));
      const network = fetch.bind(window);
      window.fetch = async (input, init) => {
        const asked = new Request(input, init), url = new URL(asked.url);
        if (url.origin !== 'http://127.0.0.1:54321') return network(input, init);
        if (!url.pathname.startsWith('/rest/v1/')) return Response.json(url.pathname.endsWith('/user') ? session.user : session);
        const headers = new Headers([...asked.headers].filter(([name]) => /^(accept|content-type|prefer|range|(accept|content)-profile)$/i.test(name)));
        headers.set('authorization', 'Bearer ' + session.access_token);
        const body = /GET|HEAD/.test(asked.method) ? undefined : await asked.text();
        return network('http://127.0.0.1:54399/' + url.pathname.slice(9) + url.search, { method: asked.method, headers, body });
      };
    }

    let drew = false;
    const look = setInterval(() => {
      if (!drew && document.querySelector('flutter-view')) { drew = true; say('Flutter dibuja'); }
      const logo = document.getElementById('app-shell');
      if (drew && (!logo || logo.classList.contains('hidden'))) { clearInterval(look); say('se va el logo'); }
    }, 50);
  })();
  """

final class Listener: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
  func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
    print(String(describing: message.body).prefix(300))
  }

  func webView(_: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError error: Error) {
    print("no abre: \(error.localizedDescription)")
    exit(1)
  }

  func webViewWebContentProcessDidTerminate(_: WKWebView) {
    print("WebKit cerró la página, como un iPhone al quedarse sin memoria")
    exit(1)
  }
}

NSApplication.shared.setActivationPolicy(.accessory)
let listener = Listener()
let configuration = WKWebViewConfiguration()
configuration.websiteDataStore = .nonPersistent()
configuration.userContentController.add(listener, name: "said")
configuration.userContentController.addUserScript(
  WKUserScript(source: inPage, injectionTime: .atDocumentStart, forMainFrameOnly: true))

let size = NSRect(x: 0, y: 0, width: 390, height: 844)
let page = WKWebView(frame: size, configuration: configuration)
page.navigationDelegate = listener
page.customUserAgent =
  "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"

// Fuera de la pantalla WebKit deja de dibujar; esto le dice que igual se ve.
let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
if page.responds(to: occlusion) {
  typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
  unsafeBitCast(page.method(for: occlusion), to: Setter.self)(page, occlusion, false)
}
let window = NSWindow(
  contentRect: size.offsetBy(dx: -6000, dy: -6000), styleMask: .borderless, backing: .buffered, defer: false)
window.contentView = page
window.orderFrontRegardless()
page.load(URLRequest(url: address))

DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
  page.takeSnapshot(with: nil) { image, error in
    guard let image, let tiff = image.tiffRepresentation,
      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
      (try? png.write(to: photo)) != nil
    else {
      print("sin foto: \(error?.localizedDescription ?? photo.path)")
      exit(1)
    }
    print("foto: \(photo.path)")
    exit(0)
  }
}
NSApplication.shared.run()
