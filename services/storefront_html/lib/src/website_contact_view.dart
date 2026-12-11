import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/theme/website_theme_roles.dart';
import 'package:vinabike_public_core/public_store/models/public_business_hours.dart';
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';
import 'package:vinabike_public_core/public_store/utils/social_url.dart';

import 'block_composition.dart';
import 'css_values.dart';
import 'material_icons.dart';
import 'website_blocks_view.dart';

/// Whether a contact block's form shows ([contactFormScript]).
bool contactBlockHasForm(Map<String, dynamic> data) =>
    data['showForm'] != false;

/// The contact block: its title and subtitle in the middle, then a form
/// that writes to the store's mailbox, with its WhatsApp under it, beside
/// the store's data, its hours and its networks. What it says of the store is the store's
/// own (`website_settings`): what it has none of is left out, never
/// another store's.
class ContactBlockView extends StatelessComponent {
  const ContactBlockView(this.composed, this.context, {super.key});

  final ComposedBlock composed;
  final BlockRenderContext context;

  Map<String, dynamic> get _data => composed.data;

  bool _shows(String key) => _data[key] != false;

  String _words(String key) => (_data[key] ?? '').toString().trim();

  String _setting(String key) => context.shell.setting(key).trim();

  /// One of the block's texts, or nothing while it is empty.
  Component? _text(
    String key,
    String tag, {
    String? classes,
    required int weight,
    required double fontSize,
    required double lineHeight,
    bool heading = false,
    bool responsiveSize = false,
    Map<String, String> attributes = const {},
  }) {
    final words = _words(key);
    if (words.isEmpty) return null;
    final formatting = _data['${key}Formatting'];
    return Component.element(
      tag: tag,
      classes: classes,
      attributes: {
        ...attributes,
        ...writtenText(
          context,
          [key],
          formatting,
          weight: weight,
          fontSize: fontSize,
          lineHeight: lineHeight,
          heading: heading,
          responsiveSize: responsiveSize,
        ),
      },
      children: [formattedWords(context, words, formatting)],
    );
  }

  Component? _cardTitle(String key) =>
      _text(key, 'h3', weight: 800, fontSize: 18, lineHeight: 1.5);

  Component _label(String key, {double fontSize = 15, int weight = 700}) =>
      _text(key, 'span', weight: weight, fontSize: fontSize, lineHeight: 1.2) ??
      span(const []);

  @override
  Component build(BuildContext _) {
    final form = contactBlockHasForm(_data) ? _form() : null;
    final (info, hours, whatsapp, social) = (
      _info(),
      _hours(),
      _whatsapp(),
      _social(),
    );
    final others = [?info, ?hours, ?social];
    // Writing on WhatsApp is under the form, in its column, so neither
    // column is left half empty.
    final under = form != null && others.isNotEmpty ? whatsapp : null;
    final cards = under != null ? others : [?info, ?hours, ?whatsapp, ?social];
    final beside = form != null && cards.isNotEmpty;
    final data = cards.isEmpty
        ? null
        : div(
            classes: beside ? 'contact-cards' : 'contact-cards row',
            attributes: {if (!beside) 'data-count': '${cards.length}'},
            cards,
          );
    return section(classes: 'contact-blk', [
      div(classes: 'contact-in', [
        ?_text(
          'title',
          'h2',
          classes: 'contact-t',
          heading: true,
          weight: 600,
          fontSize: 40,
          lineHeight: 1.12,
          responsiveSize: true,
        ),
        ?_text(
          'subtitle',
          'p',
          classes: 'contact-s',
          weight: 400,
          fontSize: 17,
          lineHeight: 1.45,
        ),
        if (form != null)
          div(classes: beside ? 'contact-cols two' : 'contact-cols', [
            div(classes: 'contact-main', [form, ?under]),
            ?data,
          ])
        else
          ?data,
      ]),
    ]);
  }

  Component _form() {
    final id = composed.block.id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
    final mail = context.siteContact.email.trim();
    Component field({
      required String name,
      required String label,
      required String hint,
      required String icon,
      String type = 'text',
      String? autocomplete,
      bool textarea = false,
      Map<String, String> rules = const {},
    }) {
      final key = 'cn-$id-${name.toLowerCase().replaceAll('é', 'e')}';
      final attributes = {
        'id': key,
        'name': name,
        'placeholder': hint,
        'autocomplete': ?autocomplete,
        // A field whose label was erased still says what it is for.
        if (_words(label).isEmpty) 'aria-label': name,
        'aria-describedby': '$key-error',
        for (final MapEntry(:key, :value) in rules.entries) 'data-$key': value,
      };
      return div(classes: textarea ? 'cn-field area' : 'cn-field', [
        if (textarea)
          Component.element(
            tag: 'textarea',
            attributes: {...attributes, 'rows': '5'},
            children: const [],
          )
        else
          Component.element(
            tag: 'input',
            attributes: {...attributes, 'type': type},
          ),
        ?_text(
          label,
          'label',
          attributes: {'for': key},
          weight: 400,
          fontSize: context.theme.bodySize + 2,
          lineHeight: 1.5,
        ),
        RawText(materialIcon(icon, size: 20, classes: 'cn-ico')),
        p(
          classes: 'cn-error',
          attributes: {'id': '$key-error', 'aria-live': 'polite'},
          const [],
        ),
      ]);
    }

    return Component.element(
      tag: 'form',
      classes: 'cn-form',
      attributes: {
        'novalidate': '',
        // Without scripts the browser writes the email itself.
        if (mail.isNotEmpty) ...{
          'action': 'mailto:$mail',
          'method': 'post',
          'enctype': 'text/plain',
          'data-mail': mail,
        },
      },
      children: [
        ?_text('formTitle', 'h3', weight: 800, fontSize: 24, lineHeight: 1.5),
        ?_text(
          'formText',
          'p',
          classes: 'cn-lead',
          weight: 400,
          fontSize: 15,
          lineHeight: 1.5,
        ),
        field(
          name: 'Nombre',
          label: 'nameLabel',
          hint: 'Tu nombre',
          icon: mdPersonOutline,
          autocomplete: 'name',
          rules: {'required': 'Por favor ingresa tu nombre'},
        ),
        div(classes: 'cn-pair', [
          field(
            name: 'Email',
            label: 'emailLabel',
            hint: 'tu@email.com',
            icon: mdEmailOutlined,
            type: 'email',
            autocomplete: 'email',
            rules: {
              'required': 'Por favor ingresa tu email',
              'email': 'Email inválido',
            },
          ),
          field(
            name: 'Teléfono',
            label: 'phoneLabel',
            hint: '+56 9 1234 5678',
            icon: mdPhoneOutlined,
            type: 'tel',
            autocomplete: 'tel',
          ),
        ]),
        field(
          name: 'Mensaje',
          label: 'messageLabel',
          hint: '¿En qué podemos ayudarte?',
          icon: mdMessageOutlined,
          textarea: true,
          rules: {
            'required': 'Por favor ingresa tu mensaje',
            'min': 'El mensaje debe tener al menos 10 caracteres',
          },
        ),
        // With no mailbox there is nowhere to send it.
        button(
          classes: 'cn-send',
          attributes: {'type': 'submit', if (mail.isEmpty) 'disabled': ''},
          [
            _label('formLabel', fontSize: 16, weight: 600),
            RawText(materialIcon(mdSend, size: 18)),
          ],
        ),
        p(
          classes: 'cn-toast',
          attributes: {'role': 'status', 'hidden': ''},
          [.text('Abriendo cliente de correo...')],
        ),
      ],
    );
  }

  /// A card's icon and title.
  Component _head(String icon, String title) => div(classes: 'cn-head', [
    span(classes: 'cn-badge', [RawText(materialIcon(icon))]),
    ?_cardTitle(title),
  ]);

  Component? _info() {
    final facts = resolveWebsiteContactBlockFacts(
      _data,
      site: context.siteContact,
    );
    if (!_shows('showInfo') || !facts.hasAny) return null;
    Component detail(String icon, String title, Component content) =>
        div(classes: 'cn-detail', [
          RawText(materialIcon(icon, size: 20)),
          div([
            ?_text(
              title,
              'p',
              classes: 'cn-dt',
              weight: 600,
              fontSize: 14,
              lineHeight: 1.5,
            ),
            content,
          ]),
        ]);
    return div(classes: 'cn-card', [
      _head(mdLocationOnOutlined, 'infoTitle'),
      if (facts.address.isNotEmpty)
        detail(
          mdMapOutlined,
          'addressTitle',
          p(classes: 'cn-dd', [.text(facts.address)]),
        ),
      if (facts.phone.isNotEmpty)
        detail(
          mdPhoneOutlined,
          'phoneTitle',
          a(
            classes: 'cn-dd',
            href: 'tel:${facts.phone.replaceAll(RegExp(r'[^\d+]'), '')}',
            [.text(facts.phone)],
          ),
        ),
      if (facts.email.isNotEmpty)
        detail(
          mdEmailOutlined,
          'emailTitle',
          a(classes: 'cn-dd', href: 'mailto:${facts.email}', [
            .text(facts.email),
          ]),
        ),
    ]);
  }

  Component? _hours() {
    if (!_shows('showHours')) return null;
    final rows = publicBusinessHourRows(
      const [
        'business_hours_json',
        'google_business_regular_hours',
      ].map(_setting).firstWhere((value) => value.isNotEmpty, orElse: () => ''),
    );
    final mapsUrl = context.shell.mapsUrl;
    if (rows.isEmpty && mapsUrl.isEmpty) return null;
    return div(classes: 'cn-card', [
      _head(mdAccessTimeRounded, 'hoursTitle'),
      if (rows.isNotEmpty)
        ul(classes: 'cn-hours', [
          for (final row in rows)
            li(classes: row.open ? 'open' : null, [
              span([.text(row.days)]),
              span(classes: 'cn-time', [.text(row.hours)]),
            ]),
        ]),
      if (rows.isNotEmpty && mapsUrl.isNotEmpty) hr(classes: 'cn-rule'),
      if (mapsUrl.isNotEmpty)
        a(
          classes: 'cn-maps',
          href: mapsUrl,
          attributes: {'target': '_blank', 'rel': 'noopener'},
          [RawText(materialIcon(mdMapOutlined, size: 18)), _label('mapLabel')],
        ),
    ]);
  }

  Component? _whatsapp() {
    final digits = context.siteContact.whatsappDigits;
    if (!_shows('showWhatsapp') || digits.isEmpty) return null;
    return div(classes: 'cn-card cn-wa', [
      div(classes: 'cn-wa-head', [
        RawText(materialIcon(mdChatBubbleOutlineRounded)),
        ?_cardTitle('whatsappTitle'),
      ]),
      ?_text('whatsappText', 'p', weight: 400, fontSize: 15, lineHeight: 1.5),
      a(
        href:
            'https://wa.me/$digits?text='
            '${Uri.encodeComponent('¡Hola! Me gustaría obtener más información.')}',
        attributes: {'target': '_blank', 'rel': 'noopener'},
        [_label('whatsappLabel')],
      ),
    ]);
  }

  Component? _social() {
    if (!_shows('showSocial')) return null;
    final instagram = normalizeSocialUrl(
      _setting('instagram'),
      'https://instagram.com/',
    );
    final facebook = normalizeSocialUrl(
      _setting('facebook'),
      'https://facebook.com/',
    );
    if (instagram == null && facebook == null) return null;
    Component network(String classes, String href, String icon, String name) =>
        a(
          classes: classes,
          href: href,
          attributes: {'target': '_blank', 'rel': 'noopener'},
          [RawText(materialIcon(icon, size: 20)), .text(name)],
        );
    return div(classes: 'cn-card cn-follow', [
      ?_cardTitle('socialTitle'),
      div(classes: 'cn-social', [
        if (instagram != null)
          network('ig', instagram, mdCameraAltOutlined, 'Instagram'),
        if (facebook != null) network('fb', facebook, mdFacebook, 'Facebook'),
      ]),
    ]);
  }
}

/// The contact block's rules: Flutter's sizes on the editor theme's roles;
/// the WhatsApp card is the ink on the page's color. Laid out by the width
/// the block has.
String contactBlockCss(WebsiteThemeRoles theme) {
  String px(double value) =>
      value == value.roundToDouble() ? '${value.round()}' : '$value';
  return '''
.contact-blk{${surfacePadding(64, 24, 64, 24)};--cn-onprim:${theme.onPrimary.css}}
@container (max-width:639.98px){.contact-blk{${surfacePaddingInline(16)}}}
.contact-in{max-width:${blockColumn(1100)};margin:0 auto;container-type:inline-size}
.contact-t{margin:0;text-align:center;--bx:auto;font:400 26px/29px var(--head);color:var(--w-on);-webkit-text-stroke:.032em currentColor}
.contact-s{margin:0;text-align:center;--bx:auto;font:400 17px/25px var(--body);letter-spacing:.5px;color:var(--w-onv)}
.contact-t+.contact-s{margin-top:12px}
:is(.contact-t,.contact-s)+:is(.contact-cols,.contact-cards){margin-top:36px}
@container (min-width:552px){.contact-t{font-size:34px;line-height:38px}}
@container (min-width:1088px){.contact-t{font-size:40px;line-height:45px}}
/* The form beside the store's cards; under them where there is no room,
   with its column's parts one by one between them. */
.contact-cols{display:grid;grid-template-columns:minmax(0,1fr);gap:var(--m-apart,48px);align-items:start}
.contact-cols>.contact-cards{order:-2}
.contact-cols.two>.contact-main{display:contents}
.contact-main>.cn-wa{order:-1;margin-top:calc(var(--m-gap,24px) - var(--m-apart,48px))}
@container (min-width:852px){
.contact-cols.two{grid-template-columns:var(--m-side,minmax(0,3fr)) minmax(0,2fr)}
.contact-cols>.contact-cards{order:0}
.contact-cols.two>.contact-main{display:grid;gap:var(--m-gap,24px)}
.contact-main>.cn-wa{order:0;margin-top:0}
}
.contact-cards{display:grid;grid-template-columns:minmax(0,1fr);gap:var(--m-gap,24px);align-items:start;align-content:start}
.contact-cards.row{grid-template-columns:repeat(auto-fit,minmax(min(100%,300px),1fr))}
.contact-cards.row[data-count="1"]{grid-template-columns:min(520px,100%);justify-content:center}
.cn-form{position:relative;padding:40px;border:1px solid var(--w-ovar);border-radius:12px;background:var(--w-bg)}
.cn-form h3{margin:0;font:800 24px/36px var(--body);letter-spacing:-.3px;color:var(--w-on)}
.cn-lead{margin:12px 0 0;font:400 15px/23px var(--body);letter-spacing:.25px;color:var(--w-onv)}
:is(.cn-form h3,.cn-lead)+.cn-field{margin-top:36px}
/* An error under one field centers the other beside it. */
.cn-pair{display:grid;grid-template-columns:1fr 1fr;gap:16px;align-items:center}
.cn-field{position:relative;margin-bottom:20px}
.cn-pair .cn-field{margin-bottom:0}.cn-pair{margin-bottom:20px}
.cn-field input,.cn-field textarea{display:block;width:100%;height:51px;margin:0;padding:0 16px 0 48px;border:1px solid var(--w-ovar);border-radius:8px;background:var(--w-low);font:400 15px/23px var(--body);color:var(--w-on);outline:none;resize:none}
.cn-field textarea{height:143px;padding-block:14px}
.cn-field input::placeholder,.cn-field textarea::placeholder{color:transparent}
.cn-field :focus::placeholder{color:var(--w-onv)}
.cn-field :focus{border:2px solid var(--w-prim);padding-left:47px}
.cn-field textarea:focus{padding-block:13px}
.cn-field label{position:absolute;left:48px;top:25.5px;translate:0 -50%;max-width:calc(100% - 64px);font:400 ${px(theme.bodySize + 2)}px/1.5 var(--body);letter-spacing:.5px;color:var(--w-onv);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;pointer-events:none;transform-origin:left center;transition:top .2s,left .2s,scale .2s}
.cn-field label[data-edit-text]{pointer-events:auto}
.cn-field.area label{top:71.5px}
.cn-field :focus+label,.cn-field :not(:placeholder-shown)+label{top:0;left:12px;scale:.75;padding:0 4px;background:linear-gradient(var(--w-bg) 50%,var(--w-low) 50%)}
.cn-field :focus+label{color:var(--w-prim)}
.cn-ico{position:absolute;left:14px;top:15.5px;color:var(--w-onv);pointer-events:none}
.cn-field.area .cn-ico{top:61.5px}
.cn-error{margin:0;padding:4px 16px 0;font:400 12px/16px var(--body);letter-spacing:.4px;color:#b3261e}
.cn-error:empty{display:none}
.cn-field [aria-invalid]{border-color:#b3261e}
.cn-field [aria-invalid]+label{color:#b3261e}
.cn-send{display:flex;align-items:center;justify-content:center;gap:8px;width:100%;height:52px;margin-top:32px;border:0;border-radius:12px;background:var(--w-prim);color:var(--cn-onprim);font:600 16px/24px var(--body);letter-spacing:.1px;cursor:pointer}
.cn-send:hover{background:linear-gradient(rgb(255 255 255 / .08),rgb(255 255 255 / .08)),var(--w-prim)}
.cn-send:disabled{background:rgb(0 0 0 / .12);color:rgb(0 0 0 / .38);cursor:default}
.cn-toast{position:fixed;left:50%;bottom:24px;z-index:20;translate:-50% 0;margin:0;padding:14px 16px;border-radius:4px;background:#4caf50;color:#fff;font:400 14px/20px var(--body);box-shadow:0 3px 5px -1px rgb(0 0 0 / .2),0 6px 10px rgb(0 0 0 / .14)}
.cn-card{padding:32px;border-radius:12px;background:var(--w-low)}
.cn-head{display:flex;align-items:center;gap:16px;margin-bottom:24px}
.cn-badge{display:grid;place-items:center;flex:none;width:46px;height:46px;border:1px solid var(--w-ovar);border-radius:10px;background:var(--w-bg);color:var(--w-on)}
.cn-card h3{margin:0;font:800 18px/27px var(--body);letter-spacing:.25px;color:var(--w-on)}
.cn-detail{display:flex;align-items:flex-start;gap:12px;color:var(--w-onv)}
.cn-detail+.cn-detail{margin-top:16px}
.cn-detail svg{flex:none}
.cn-dt{margin:0 0 4px;font:600 14px/21px var(--body);letter-spacing:.25px;color:var(--w-on)}
.cn-dd{display:block;margin:0;font:400 15px/23px var(--body);letter-spacing:.25px;color:var(--w-onv);text-decoration:none;overflow-wrap:anywhere}
a.cn-dd:hover{text-decoration:underline}
.cn-hours{margin:0;padding:0;list-style:none}
.cn-hours li{display:flex;justify-content:space-between;gap:16px;padding:10px 0;font:600 15px/23px var(--body);letter-spacing:.25px;color:var(--w-on)}
.cn-time{display:flex;align-items:center;color:var(--w-onv)}
.cn-time::before{content:"";width:6px;height:6px;margin-right:8px;border-radius:50%;background:var(--w-onv)}
.cn-hours .open .cn-time{color:var(--w-on)}.cn-hours .open .cn-time::before{background:#10b981}
.cn-rule{margin:18px 0 14px;border:0;border-top:1px solid var(--w-ovar)}
.cn-maps,.cn-social a{display:flex;align-items:center;justify-content:center;gap:8px;min-height:40px;padding:0 16px;border:1px solid var(--w-ovar);border-radius:8px;background:var(--w-bg);color:var(--w-on);font:700 15px/18px var(--body);letter-spacing:.1px;text-decoration:none}
.cn-maps:hover,.cn-social a:hover{background:linear-gradient(rgb(0 0 0 / .04),rgb(0 0 0 / .04)),var(--w-bg)}
.cn-wa{padding:28px;background:var(--w-on);color:var(--w-bg)}
.cn-wa-head{display:flex;align-items:center;gap:12px}
.cn-wa h3{color:var(--w-bg)}
.cn-wa p{margin:12px 0 0;font:400 15px/23px var(--body);letter-spacing:.25px;color:color-mix(in srgb,var(--w-bg) 72%,transparent)}
.cn-wa>a{display:flex;align-items:center;justify-content:center;min-height:42px;margin-top:20px;padding:0 16px;border-radius:8px;background:var(--w-bg);color:var(--w-on);font:700 15px/18px var(--body);letter-spacing:.1px;text-decoration:none}
.cn-follow{padding:28px}
.cn-follow h3{margin-bottom:16px}
.cn-social{display:flex;flex-wrap:wrap;gap:12px}
.cn-social a{flex:1 1 110px;font-weight:600}
.cn-social .ig{color:#e4405f}.cn-social .fb{color:#1877f2}
@container (max-width:500px){.cn-pair{grid-template-columns:minmax(0,1fr);gap:20px}.cn-form{padding:28px 20px}}
''';
}

/// Each form as Flutter checked and sent it: each field's message under it,
/// then an email to the store with the four fields and «Abriendo cliente de
/// correo...» while the form clears. The email opens through a link so the
/// page script counts it as `contact` (email).
const contactFormScript = r'''
[].forEach.call(document.querySelectorAll(".cn-form"),function(f){var mail=f.dataset.mail;
function check(el){var v=el.value.trim(),d=el.dataset,m="";
if(d.required!==undefined&&!v)m=d.required;else if(d.email&&v.indexOf("@")<0)m=d.email;else if(d.min&&v.length<10)m=d.min;
var out=document.getElementById(el.id+"-error");if(out)out.textContent=m;el.toggleAttribute("aria-invalid",!!m);return !m}
f.addEventListener("submit",function(e){e.preventDefault();if(!mail)return;
var els=[].slice.call(f.querySelectorAll("input,textarea")),ok=true,first=null;
els.forEach(function(el){if(!check(el)){ok=false;first=first||el}});
if(!ok){first.focus();return}
var v=function(n){return f.elements[n].value};
var body="Nombre: "+v("Nombre")+"\nEmail: "+v("Email")+"\nTeléfono: "+v("Teléfono")+"\n\nMensaje:\n"+v("Mensaje");
var a=document.createElement("a");a.href="mailto:"+mail+"?subject="+encodeURIComponent("Contacto desde sitio web")+"&body="+encodeURIComponent(body);
a.hidden=true;document.body.appendChild(a);a.click();a.remove();
var t=f.querySelector(".cn-toast");t.hidden=false;clearTimeout(t._h);t._h=setTimeout(function(){t.hidden=true},4000);
f.reset()});
f.addEventListener("input",function(e){var el=e.target;if(el.hasAttribute("aria-invalid"))check(el)});
});
''';
