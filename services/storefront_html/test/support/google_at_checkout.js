// «Continuar con Google» at the checkout, walked as a visitor does: the
// checkout, Google's answer at /auth/callback and the checkout again, each
// with its own HTML and scripts; and the same button on the login and on the
// QR page. `google_at_checkout_test.dart` draws the pages and runs one of
// these at a time:
//
//   node google_at_checkout.js <pages.json> <scenario>
'use strict';
const assert = require('node:assert/strict');
const { readFileSync } = require('node:fs');
const { Visitor } = require('./page_in_node.js');

const [, , pagesFile, scenario] = process.argv;
const pages = JSON.parse(readFileSync(pagesFile, 'utf8'));
const { tenant, words } = pages;
const STORE = 'https://tienda.example';
const PRODUCT = '6f1d2a3e-0000-4000-8000-000000000008';
const CART = `flutter.public_store_cart_v2.${Buffer.from(tenant).toString('base64url')}`;
const SESSION = 'sb-base-auth-token';
const VERIFIER = 'flutter.supabase.auth.token-code-verifier';

const SAFARI = 'Mozilla/5.0 (iPhone; CPU iPhone OS 26_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.5 Mobile/15E148 Safari/604.1';
const IPHONE = 'Mozilla/5.0 (iPhone; CPU iPhone OS 26_5_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko)';
const ANDROID = 'Mozilla/5.0 (Linux; Android 16; SM-S938B';
const INSTAGRAM = `${IPHONE} Mobile/23F84 Instagram 444.0.0.31.65 (iPhone18,3; iOS 26_5_2; es_CL; es; scale=3.00; 1206x2622) Safari/604.1`;

// ---- a visitor and what the network says ----------------------------------

const cart = (lines = [{ id: PRODUCT, q: 2 }]) => JSON.stringify(JSON.stringify({
  v: 1, tenant, saved_at: new Date().toISOString(), lines, revision: 'carro-1', applied_mutations: [],
}));
const token = (seconds = 3600) => `x.${Buffer.from(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + seconds })).toString('base64url')}.x`;
const user = { id: '7e570000-0000-4000-8000-0000000000ab', email: 'ana@example.invalid' };
const session = () => JSON.stringify({ access_token: token(), refresh_token: 'otra', expires_in: 3600, token_type: 'bearer', user });
const customer = { id: 'c1', tenant_id: tenant, auth_user_id: user.id, name: 'Ana Prueba', email: user.email, phone: null };
const saved = {
  id: 'd1', label: 'Casa', recipient_name: 'Ana Prueba', phone: '', street_address: 'Avenida Libertad', street_number: '1234',
  comuna: 'Viña del Mar', city: 'Viña del Mar', region: 'Valparaíso', is_default: true,
};

// The store's and Supabase's answers; [more] goes first and falls through
// with undefined.
function network(more = () => undefined) {
  return (request) => {
    const answer = more(request);
    if (answer !== undefined) return answer;
    const { path } = request;
    if (path.startsWith('/checkout/lineas')) {
      return {
        body: {
          adjusted: 0, gone: [], valid: true, outOfStock: false, gross: 70000, knownGross: 70000, net: 58824, tax: 11176, netLabel: 'Subtotal neto', ivaLabel: 'IVA', lead: null,
          lines: [{ id: PRODUCT, q: 2, limit: 9 }], rows: '<li>Cassette</li>',
          items: [{ product_id: PRODUCT, product_name: 'Cassette', product_sku: 'C8', quantity: 2, unit_price: 35000, subtotal: 70000 }],
        },
      };
    }
    if (path.endsWith('/quote_public_online_shipping')) {
      const { p_delivery_type: kind, p_item_gross: gross } = request.body;
      return { body: { delivery_type: kind, item_gross: gross, shipping_gross: 0, shipping_net: 0, shipping_tax: 0, tax_rate: 19, estimated_min_business_days: 1, estimated_max_business_days: 3 } };
    }
    if (path.endsWith('/google-places-proxy')) return { body: { enabled: false } };
    if (path.startsWith('/auth/v1/token?grant_type=pkce')) return { body: { access_token: token(), refresh_token: 'nueva', expires_in: 3600, token_type: 'bearer', user } };
    if (path === '/cuenta/accion') return { body: { state: 'entered' } };
    if (path.endsWith('/provision_current_public_store_customer')) return { body: null };
    if (path.startsWith('/rest/v1/customers?')) return { body: [customer] };
    if (path.startsWith('/rest/v1/customer_addresses?')) return { body: [saved] };
    return { status: 404 };
  };
}

const visitorWith = (more = {}) => new Visitor({ userAgent: SAFARI, ...more, local: { [CART]: cart(), ...more.local } });
const open = (visitor, url, answer, hurry) => {
  const { pathname, searchParams } = new URL(url, STORE);
  const name = pathname === '/checkout' ? 'checkout' : pathname === '/cuenta/vincular' ? 'claim' : pathname === '/auth/callback' || searchParams.has('code') ? 'entering' : 'login';
  return visitor.open(new URL(url, STORE).href, { ...pages[name], answer: network(answer), hurry });
};
const value = (page, name) => page.find(`[data-co-form] [name="${name}"]`).value;
const button = (page) => page.find('[data-act=google]');
const events = (page) => page.measured.map(([name]) => name);

// The visitor writes, chooses pickup and transfer, and leaves for Google.
async function leaves(visitor, written = {}) {
  const page = await open(visitor, '/checkout');
  for (const [name, text] of Object.entries(written)) page.find(`[data-co-form] [name="${name}"]`).write(text);
  button(page).click();
  await page.until(() => page.left, 'the way to Google');
  return page;
}

// ---- the walks ----------------------------------------------------------------

const walks = {
  async 'only without a session'() {
    const guest = await open(visitorWith(), '/checkout');
    assert.equal(button(guest).shown, true);
    assert.equal(button(guest).disabled, false);
    assert.equal(guest.find('[data-co-full]').hidden, false);

    const customerPage = await open(visitorWith({ local: { [SESSION]: session() } }), '/checkout');
    assert.equal(button(customerPage).shown, false);
    assert.equal(value(customerPage, 'name'), 'Ana Prueba');

    // A session that can no longer be renewed is no session.
    const old = JSON.parse(session());
    old.access_token = token(-60);
    const lapsed = await open(visitorWith({ local: { [SESSION]: JSON.stringify(old) } }), '/checkout',
      ({ path }) => (path.includes('grant_type=refresh_token') ? { status: 400, body: { error: 'invalid_grant' } } : undefined));
    assert.equal(button(lapsed).shown, true);
  },

  async 'never inside another app'() {
    const insideAnApp = {
      'Instagram, iPhone': INSTAGRAM,
      'Instagram, iPhone, until 2026': `${IPHONE} Mobile/21A329 Instagram 300.0.0.29.110 (iPhone14,5; iOS 17_0; es_CL)`,
      'Instagram, Android': `${ANDROID}; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/143.0.0.0 Mobile Safari/537.36 Instagram 444.0.0.46.85 Android (35/15; 450dpi)`,
      'Facebook, iPhone': `${IPHONE} Version/26.5 Mobile/15E148 Safari/604.1 [FBAN/FBIOS;FBAV/575.0.0.30.70;FBDV/iPhone18,3]`,
      'Facebook, Android': `${ANDROID}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36 [FB_IAB/FB4A;FBAV/575.1.0.55.73;IABMV/1;]`,
      'TikTok, iPhone': `${IPHONE} Version/18.7 Mobile/15E148 Safari/604.1 musical_ly_46.4.0 JsSdk/2.0 BytedanceWebview/d8a21c6`,
      'WhatsApp, iPhone': `${IPHONE} Version/26.5 Mobile/15E148 Safari/604.1 WAiOS/2.26.40`,
      'WhatsApp, Android': `${ANDROID}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36 WA4A/2.26.40`,
      'an app not named, Android': `${ANDROID}; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/143.0.0.0 Mobile Safari/537.36`,
      'an app not named, iPhone': `${IPHONE} Mobile/15E148`,
    };
    const browsers = {
      'Safari, iPhone': SAFARI,
      'Chrome, iPhone': `${IPHONE} CriOS/143.0.7499.60 Mobile/15E148 Safari/604.1`,
      'Chrome, Android': `${ANDROID}) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Mobile Safari/537.36`,
      'Samsung Internet': `${ANDROID}) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/29.0 Chrome/136.0.0.0 Mobile Safari/537.36`,
      'Firefox, Android': 'Mozilla/5.0 (Android 16; Mobile; rv:146.0) Gecko/146.0 Firefox/146.0',
      'Safari, Mac': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.5 Safari/605.1.15',
      'Chrome, Mac': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36',
      'Edge, Windows': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0',
      'Firefox, Windows': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:146.0) Gecko/20100101 Firefox/146.0',
    };
    for (const [name, userAgent] of [...Object.entries(insideAnApp), ...Object.entries(browsers)]) {
      const page = await open(visitorWith({ userAgent }), '/checkout');
      assert.equal(button(page).shown, name in browsers, name);
      assert.equal(page.find('[data-co-form] [name="name"]').shown, true, name);
    }
  },

  async 'leaves for Google with what is written'() {
    const visitor = visitorWith();
    const before = visitor.local.getItem(CART);
    const page = await open(visitor, '/checkout');
    page.find('[name="name"]').write('Ana');
    page.find('[name="phone"]').write('+56 9 1234 5678');
    page.find('[name="notes"]').write('Tocar el timbre');
    page.find('[name="create_account"]').click();
    page.find('[name="password"]').write('Secreta-123');
    button(page).click();
    // Inside the tap: Safari's way back skips a page left after it.
    assert.notEqual(page.left, null);
    // Only once, and it says it is leaving.
    assert.equal(button(page).disabled, true);
    assert.equal(button(page).getAttribute('aria-busy'), 'true');
    await page.until(() => page.left, 'the way to Google');

    const to = new URL(page.left.url);
    assert.equal(to.origin + to.pathname, 'https://base.example/auth/v1/authorize');
    assert.equal(to.searchParams.get('provider'), 'google');
    assert.equal(to.searchParams.get('redirect_to'), `${STORE}/auth/callback`);
    assert.equal(to.searchParams.get('code_challenge_method'), 's256');
    // The challenge is the one of the verifier the login page will redeem with.
    const verifier = JSON.parse(visitor.local.getItem(VERIFIER));
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier));
    assert.equal(to.searchParams.get('code_challenge'), Buffer.from(digest).toString('base64url'));

    const kept = visitor.session.getItem('vb-checkout-draft');
    assert.deepEqual(JSON.parse(kept).values, { name: 'Ana', phone: '+56 9 1234 5678', notes: 'Tocar el timbre' });
    assert.equal(Object.values({ ...visitor.session.all, ...visitor.local.all }).some((text) => text.includes('Secreta')), false);
    assert.equal(visitor.local.getItem(CART), before);
  },

  async 'comes back entered, with the account'() {
    const visitor = visitorWith();
    const before = visitor.local.getItem(CART);
    const out = await leaves(visitor);
    assert.deepEqual(events(out), ['begin_checkout']);

    const entering = await open(visitor, '/auth/callback?code=abc');
    await entering.until(() => entering.left, 'the way back');
    assert.deepEqual(entering.left, { how: 'replace', url: `${STORE}/checkout` });
    const redeemed = entering.asked.find(({ path }) => path.includes('grant_type=pkce'));
    assert.equal(redeemed.body.auth_code, 'abc');
    assert.equal(visitor.local.getItem(VERIFIER), null);

    const back = await open(visitor, '/checkout');
    assert.equal(button(back).shown, false);
    assert.equal(back.find('[data-co-toast]').hidden, true);
    assert.equal(back.find('[data-co-full]').hidden, false);
    assert.equal(value(back, 'name'), 'Ana Prueba');
    assert.equal(value(back, 'email'), 'ana@example.invalid');
    assert.equal(value(back, 'street'), 'Avenida Libertad');
    assert.equal(value(back, 'saved'), 'd1');
    // Google knows no phone: it is the one thing left to write.
    assert.equal(back.window.document.activeElement.name, 'phone');
    // The same visit: it does not begin twice.
    assert.deepEqual(events(back), []);
    assert.equal(visitor.local.getItem(CART), before);
    assert.deepEqual(Object.keys(visitor.session.all).filter((key) => key.startsWith('vb-')), []);
  },

  async 'keeps an address written before'() {
    const visitor = visitorWith();
    const out = await open(visitor, '/checkout');
    out.find('[name="phone"]').write('+56 9 1234 5678');
    out.find('[name="street"]').write('Álvarez');
    out.find('[name="comuna"]').write('Quilpué');
    out.find('[name="payment"][value="transfer"]').click();
    button(out).click();
    await out.until(() => out.left);
    const entering = await open(visitor, '/auth/callback?code=abc');
    await entering.until(() => entering.left);

    const back = await open(visitor, '/checkout');
    assert.equal(value(back, 'email'), 'ana@example.invalid');
    assert.equal(value(back, 'phone'), '+56 9 1234 5678');
    assert.equal(value(back, 'street'), 'Álvarez');
    assert.equal(value(back, 'comuna'), 'Quilpué');
    // The saved ones wait in the list, none picked.
    assert.equal(back.find('[data-co-saved]').shown, true);
    assert.equal(value(back, 'saved'), '');
    assert.equal(back.find('[name="payment"][value="transfer"]').checked, true);
    assert.deepEqual(events(back), []);
    back.find('[name="saved"]').write('d1');
    assert.equal(value(back, 'street'), 'Avenida Libertad');
  },

  async 'cancelled at Google, as it was'() {
    const visitor = visitorWith();
    const before = visitor.local.getItem(CART);
    const out = await open(visitor, '/checkout');
    out.find('[name="name"]').write('Ana');
    out.find('[name="delivery"][value="pickup"]').click();
    button(out).click();
    await out.until(() => out.left);

    const refused = await open(visitor, '/auth/callback?error=access_denied&error_description=The+user+denied+access');
    assert.deepEqual(refused.left, { how: 'replace', url: `${STORE}/checkout` });

    const back = await open(visitor, '/checkout');
    assert.equal(button(back).shown, true);
    assert.equal(button(back).disabled, false);
    assert.equal(back.find('[data-co-toast]').hidden, true);
    assert.equal(value(back, 'name'), 'Ana');
    assert.equal(back.find('[name="delivery"][value="pickup"]').checked, true);
    assert.equal(back.find('[data-co-pickup]').shown, true);
    assert.equal(visitor.local.getItem(CART), before);
    assert.deepEqual(Object.keys(visitor.session.all).filter((key) => key.startsWith('vb-')), []);
  },

  async 'a failure says so at the checkout'() {
    const failures = {
      'Google': ['/auth/callback?error=server_error&error_code=unexpected_failure', undefined],
      'an account closed in the store': ['/auth/callback?error=access_denied&error_code=signup_disabled', undefined],
      'a code Auth refuses': ['/auth/callback?code=abc', ({ path }) => (path.includes('grant_type=pkce') ? { status: 400, body: { error: 'invalid_grant' } } : undefined)],
      'no connection': ['/auth/callback?code=abc', ({ path }) => { if (path.includes('grant_type=pkce')) throw new Error('offline'); }],
      'the store does not answer': ['/auth/callback?code=abc', ({ path }) => (path === '/cuenta/accion' ? { body: { state: 'unavailable' } } : undefined)],
    };
    for (const [name, [address, answer]] of Object.entries(failures)) {
      const visitor = visitorWith();
      await leaves(visitor, { name: 'Ana' });
      const refused = await open(visitor, address, answer);
      await refused.until(() => refused.left, name);
      assert.deepEqual(refused.left, { how: 'replace', url: `${STORE}/checkout?google=no` }, name);
      assert.equal(visitor.local.getItem(SESSION), null, name);

      const back = await open(visitor, '/checkout?google=no');
      assert.equal(back.find('[data-co-toast]').textContent, 'No pudimos entrar con Google. Completa tus datos para seguir.', name);
      assert.equal(back.find('[data-co-toast]').hidden, false, name);
      assert.equal(back.location.href, `${STORE}/checkout`, name);
      assert.equal(button(back).shown, true, name);
      assert.equal(value(back, 'name'), 'Ana', name);
    }
  },

  async 'never waits for good'() {
    const visitor = visitorWith();
    await leaves(visitor);
    const slow = await open(visitor, '/auth/callback?code=abc',
      ({ path }) => (path.includes('grant_type=pkce') ? new Promise(() => {}) : undefined), 200);
    assert.equal(slow.find('[data-login]').dataset.link, 'entering');
    await slow.until(() => slow.left, 'the end of the wait');
    assert.deepEqual(slow.left, { how: 'replace', url: `${STORE}/checkout?google=no` });
  },

  async 'an empty cart says only that'() {
    const visitor = visitorWith();
    await leaves(visitor, { name: 'Ana' });
    visitor.local.removeItem(CART);
    for (const address of ['/checkout', '/checkout?google=no']) {
      const back = await open(visitor, address);
      assert.equal(back.find('[data-co-empty]').hidden, false, address);
      assert.equal(back.find('[data-co-full]').hidden, true, address);
      assert.equal(back.find('[data-co-toast]').hidden, true, address);
    }
  },

  async 'the browser\'s way back'() {
    const visitor = visitorWith();
    const page = await leaves(visitor, { name: 'Ana' });
    // Back from Google's page without choosing an account.
    await page.comesBack();
    assert.equal(button(page).disabled, false);
    assert.equal(button(page).getAttribute('aria-busy'), 'false');
    assert.equal(value(page, 'name'), 'Ana');
    assert.deepEqual(Object.keys(visitor.session.all).filter((key) => key.startsWith('vb-')), []);
    // It leaves again with another key, also inside the tap.
    const first = page.left.url;
    page.left = null;
    button(page).click();
    assert.notEqual(new URL(page.left.url).searchParams.get('code_challenge'), new URL(first).searchParams.get('code_challenge'));
    await page.comesBack();
    // And back to it after entering: the account, not the button.
    visitor.local.setItem(SESSION, session());
    await page.comesBack();
    assert.equal(button(page).shown, false);
    assert.equal(value(page, 'email'), 'ana@example.invalid');
  },

  async 'the login page goes on as before'() {
    // Google from the login: the account, and a refusal said there.
    const visitor = visitorWith();
    const login = await open(visitor, '/cuenta/login');
    assert.equal(login.find('[data-login]').dataset.link, undefined);
    login.find('[data-google]').click();
    assert.notEqual(login.left, null);
    assert.match(login.left.url, /^https:\/\/base\.example\/auth\/v1\/authorize\?provider=google&/);
    const entering = await open(visitor, '/auth/callback?code=abc');
    await entering.until(() => entering.left);
    assert.deepEqual(entering.left, { how: 'replace', url: `${STORE}/cuenta` });

    const refused = await open(visitorWith(), '/auth/callback?error=access_denied');
    assert.equal(refused.left, null);
    assert.equal(refused.location.href, `${STORE}/cuenta/login`);
    assert.equal(refused.find('[data-login]').dataset.link, '');
    assert.equal(refused.find('.lg-toast').textContent, words.googleFailed);

    // The page that sent the visitor to enter still gets them back.
    const asker = visitorWith({ session: { 'vb-after-login': '/productos/x/C8' }, local: { [VERIFIER]: '"v"' } });
    const answered = await open(asker, '/auth/callback?code=abc');
    await answered.until(() => answered.left);
    assert.deepEqual(answered.left, { how: 'replace', url: `${STORE}/productos/x/C8` });

    // Never out of the store.
    for (const elsewhere of ['//otra.example', '/\\otra.example', 'https://otra.example', '/cuenta/login']) {
      const tricked = visitorWith({ session: { 'vb-google-from': elsewhere, 'vb-after-login': elsewhere } });
      const page = await open(tricked, '/auth/callback?error=server_error');
      assert.equal(page.left, null, elsewhere);
    }

    // Inside another app, how to instead of the button; the rest as it is.
    assert.equal(login.find('[data-elsewhere]').hidden, true);
    const inside = await open(visitorWith({ userAgent: INSTAGRAM }), '/cuenta/login');
    assert.equal(inside.find('[data-google]').shown, false);
    assert.equal(inside.find('[data-or]').shown, false);
    assert.equal(inside.find('[data-elsewhere]').hidden, false);
    assert.equal(inside.find('[name="email"]').shown, true);

    // An account's confirmation opened in another browser: its notice, and
    // the form to enter.
    const confirmed = await open(visitorWith(), '/cuenta/login?confirmed=true&code=abc');
    assert.equal(confirmed.find('[data-login]').dataset.link, '');
    assert.equal(confirmed.find('[data-confirmed]').hidden, false);
  },
};

walks['the QR page comes back to itself'] = async () => {
  const CODE = 'q1w2e3r4t5y6u7i8o9p0a1s2d3f4g5h6j7k8l9z0x1c';
  const answers = ({ path, body }) => {
    if (path !== '/cuenta/accion') return undefined;
    if (body.action === 'claim-peek') return { body: { peek: { status: 'valid', first_name: 'Dora', bike: 'Trek Marlin 7' } } };
    if (body.action === 'claim') return { body: { claim: { status: 'linked' } } };
    return { body: { state: 'entered' } };
  };
  const goes = async (visitor) => {
    const page = await open(visitor, '/cuenta/vincular', answers);
    page.find('[name="phone"]').write('+56 9 1234 5678');
    page.find('[data-google]').click();
    assert.notEqual(page.left, null);
    return page;
  };
  const withCode = (more = {}) => visitorWith({ session: { 'vb-claim': JSON.stringify({ code: CODE }) }, ...more });

  // Entered: linked without another tap.
  const visitor = withCode();
  await goes(visitor);
  const entering = await open(visitor, '/auth/callback?code=abc', answers);
  await entering.until(() => entering.left);
  assert.deepEqual(entering.left, { how: 'replace', url: `${STORE}/cuenta/vincular` });
  const linked = await open(visitor, '/cuenta/vincular', answers);
  assert.equal(linked.find('[data-panel="done"]').shown, true);
  assert.deepEqual(linked.asked.at(-1).body.values, { code: CODE, phone: '+56 9 1234 5678' });

  // Not entered: here again, with the phone written and why.
  const refused = withCode();
  const page = await goes(refused);
  await page.comesBack();
  assert.equal(page.find('[data-google]').disabled, false);
  await goes(refused);
  const answer = await open(refused, '/auth/callback?error=server_error', answers);
  assert.deepEqual(answer.left, { how: 'replace', url: `${STORE}/cuenta/vincular?google=no` });
  const back = await open(refused, '/cuenta/vincular?google=no', answers);
  assert.equal(back.find('[data-panel="form"]').shown, true);
  assert.equal(back.find('[name="phone"]').value, '+56 9 1234 5678');
  assert.equal(back.find('[data-field="phone"] .lg-msg').textContent, words.googleFailed);
  assert.equal(back.location.href, `${STORE}/cuenta/vincular`);

  // Inside another app, only the e-mail.
  const inside = await open(withCode({ userAgent: INSTAGRAM }), '/cuenta/vincular', answers);
  assert.equal(inside.find('[data-google]').shown, false);
  assert.equal(inside.find('[data-or]').shown, false);
  assert.equal(inside.find('[data-email-toggle]').shown, true);
};

const walk = walks[scenario];
if (!walk) throw new Error(`no such walk: ${scenario}`);
walk().then(() => process.exit(0), (error) => { console.error(error.stack || error); process.exit(1); });
