import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_base_definitions.dart';
import 'package:vinabike_public_core/modules/website/models/website_responsive_authoring.dart';
import 'package:vinabike_public_core/public_store/models/public_commerce_product_projection.dart';
import 'package:vinabike_public_core/public_store/models/public_product_brand_names.dart';
import 'package:vinabike_public_core/public_store/utils/product_url.dart';
import 'package:vinabike_public_core/shared/models/product.dart';
import 'package:vinabike_public_core/shared/utils/chilean_utils.dart';

import 'block_composition.dart';
import 'block_product_picks.dart';
import 'material_icons.dart';
import 'product_card.dart';
import 'website_blocks_view.dart';
import 'website_sizes_view.dart';

/// Whether the block shows only the workshop's services: then it draws them
/// as rows of a price list, as `/servicios` does, since a service has no
/// photo for a card (2026-10-09). `_ProductsBlockWidget` follows the same
/// rule.
bool productsBlockShowsServices(List<Product> items) =>
    items.isNotEmpty && items.every((product) => product.isService);

/// Whether the block needs [productsCarouselScript]: a carousel moves and
/// its arrows turn it, and tabs switch their list. A shuffled list carries its
/// own script ([productsShuffleScript]).
bool productsBlockNeedsScript(Map<String, dynamic> data) {
  final contract = WebsiteProductsBlockContract.fromData(data);
  return contract.layout == 'carousel' || contract.hasTabs;
}

/// The products the block's first list shows ([productsTabItems]).
List<Product> productsBlockItems(
  Map<String, dynamic> data,
  BlockRenderContext context,
) {
  final contract = WebsiteProductsBlockContract.fromData(data);
  return productsTabItems(contract, contract.shownLists.first, context);
}

/// The products one of the block's lists shows, public and in stock (or sold
/// to order, «Lo más visto»): the picked ones in the author's order, or the
/// list as the store reads it ([BlockProductList]; none for a category it
/// does not name, as Flutter). A shuffled list keeps its whole pool, twice
/// what it shows, for the browser to choose from.
List<Product> productsTabItems(
  WebsiteProductsBlockContract contract,
  WebsiteProductsTab tab,
  BlockRenderContext context,
) {
  final items = !contract.hasTabs && contract.productSource == 'manual'
      ? [for (final id in contract.productIds) ?context.products[id]]
      : switch (BlockProductList.ofTab(tab, contract)) {
          final list? => context.productLists[list.key] ?? const <Product>[],
          null => const <Product>[],
        };
  final keep = BlockProductList.poolSize(contract, tab);
  return items.take(keep).toList(growable: false);
}

/// Whether the block needs [sizePickerScript].
bool productsBlockChoosesSize(Map<String, dynamic> data) =>
    WebsiteProductsBlockContract.fromData(data).choosesSize;

/// `_ProductsBlockWidget` (2026-11-30): the title and the subtitle, the
/// arrows, the pause and «view all» at their right, the lists as tabs when
/// there are several, and each list as a row that slides sideways
/// (`carousel`, the next card peeking at the window's edge) or as a grid of
/// `PremiumProductCard`s (two columns on a phone and a tablet, the author's
/// count on a desktop).
class ProductsBlockView extends StatelessComponent {
  const ProductsBlockView(this.composed, this.context, {super.key});

  final ComposedBlock composed;
  final BlockRenderContext context;

  /// The block's title and subtitle (`.prod-head h2`, `.prod-sub`), with
  /// the editor's formatting, written where they are in the editor's draft.
  Component _titles(Map<String, dynamic> data, String title, String subtitle) {
    final theme = context.theme;
    return div(classes: 'prod-ht', [
      h2(
        attributes: {
          ...context.editText(const ['title']),
          ...formattedStyle(
            data['titleFormatting'],
            context: context,
            family: theme.headingFont,
            weight: 600,
            fallback: 'var(--head)',
            fontSize: 36,
            lineHeight: 1.1,
          ),
        },
        [formattedWords(context, title, data['titleFormatting'])],
      ),
      if (subtitle.isNotEmpty)
        p(
          classes: 'prod-sub',
          attributes: {
            ...context.editText(const ['subtitle']),
            ...formattedStyle(
              data['subtitleFormatting'],
              context: context,
              family: theme.bodyFont,
              weight: 400,
              fallback: 'var(--body)',
              fontSize: 16,
              lineHeight: 1.5,
            ),
          },
          [formattedWords(context, subtitle, data['subtitleFormatting'])],
        ),
    ]);
  }

  @override
  Component build(BuildContext _) {
    final data = composed.data;
    final contract = WebsiteProductsBlockContract.fromData(data);
    final rawTitle = contract.title.trim();
    final title = rawTitle.isEmpty ? 'Destacados' : rawTitle;
    final subtitle = contract.subtitle.trim();
    // The lists with something to show; a tab without products is left out.
    final lists = [
      for (final tab in contract.shownLists)
        (tab: tab, items: productsTabItems(contract, tab, context)),
    ].where((list) => list.items.isNotEmpty).toList(growable: false);
    final viewAll = WebsiteActionValue.resolvePrimary(
      data,
      labelKeys: const ['viewAllText'],
      hrefKeys: const ['viewAllLink'],
      defaultLabel: 'Ver todos los productos',
      defaultHref: '/productos',
      defaultVariant: WebsiteActionVariant.outline,
      enabled: contract.showViewAll,
    );
    final viewAllHref = viewAll == null
        ? null
        : context.publicHref(viewAll.href);
    // The phone and tablet bands of the block's own document (legacy 640 and
    // 1024, canonical 600 and 900), by the window: the home's canvas.
    final canonical = WebsiteResponsiveDataCodec.usesCanonicalSchema(data);
    final band = canonical ? 'cn' : 'lg';
    if (lists.isEmpty) {
      return section(classes: 'prod-blk empty $band', [
        div(classes: 'prod-head', [_titles(data, title, subtitle)]),
        RawText(materialIcon(mdInventory, size: 48)),
        p(classes: 'prod-none', [.text('No hay productos disponibles')]),
      ]);
    }
    final services =
        !contract.hasTabs && productsBlockShowsServices(lists.first.items);
    // Chosen by size: what each product fits was read with the page. When it
    // could not be, the block lists its category as any other, at most as
    // many as it shows.
    final sized = contract.choosesSize
        ? sizedProducts(lists.first.items, context)
        : const <SizedProduct>[];
    if (contract.choosesSize && sized.isEmpty) {
      lists[0] = (
        tab: lists.first.tab,
        items: lists.first.items
            .take(contract.maxProducts)
            .toList(growable: false),
      );
    }
    final carousel =
        !services && sized.isEmpty && contract.layout == 'carousel';
    final tabbed = contract.hasTabs && lists.length > 1;
    final base = 'pb-${composed.block.id}';
    final all = viewAll == null || viewAllHref == null
        ? null
        : a(
            classes: 'prod-all',
            href: viewAllHref,
            attributes: context.editButton(WebsiteButtonFields.viewAll, data),
            [
              span(attributes: context.buttonLabel, [.text(viewAll.label)]),
              RawText(materialIcon(mdArrowForward, size: 18)),
            ],
          );
    return section(
      classes: [
        'prod-blk',
        band,
        if (carousel) 'is-rail',
        if (tabbed) 'has-tabs',
      ].join(' '),
      attributes: {
        if (carousel || tabbed) 'data-pblk': '',
        // (The editor draws it still: what is being worked on does not go
        // away.)
        if (carousel && contract.autoplay && !context.draft)
          'data-autoplay': '',
      },
      [
        div(classes: 'prod-in', [
          div(classes: 'prod-head', [
            _titles(data, title, subtitle),
            if (carousel || (all != null && sized.isEmpty))
              div(classes: 'prod-tools', [
                if (sized.isEmpty) ?all,
                if (carousel)
                  div(classes: 'prod-nav', [
                    if (contract.autoplay)
                      button(
                        classes: 'prod-play',
                        attributes: {
                          'type': 'button',
                          'aria-label': 'Pausar el movimiento',
                          'aria-pressed': 'false',
                        },
                        [
                          RawText(
                            materialIcon(mdPause, size: 18, classes: 'i-pause'),
                          ),
                          RawText(
                            materialIcon(
                              mdPlayArrow,
                              size: 18,
                              classes: 'i-play',
                            ),
                          ),
                        ],
                      ),
                    button(
                      classes: 'prod-prev',
                      attributes: {
                        'type': 'button',
                        'aria-label': 'Productos anteriores',
                      },
                      [RawText(materialIcon(mdChevronLeft, size: 22))],
                    ),
                    button(
                      classes: 'prod-next',
                      attributes: {
                        'type': 'button',
                        'aria-label': 'Más productos',
                      },
                      [RawText(materialIcon(mdChevronRightSharp, size: 22))],
                    ),
                  ]),
              ]),
          ]),
          if (tabbed)
            div(
              classes: 'prod-tabs',
              attributes: {'role': 'tablist', 'aria-label': title},
              [
                for (final (index, list) in lists.indexed)
                  button(
                    id: '$base-t$index',
                    classes: 'prod-tab',
                    attributes: {
                      'type': 'button',
                      'role': 'tab',
                      'aria-selected': index == 0 ? 'true' : 'false',
                      'aria-controls': '$base-p$index',
                      'tabindex': index == 0 ? '0' : '-1',
                    },
                    [.text(list.tab.shownLabel)],
                  ),
              ],
            ),
          for (final (index, list) in lists.indexed)
            div(
              id: tabbed ? '$base-p$index' : null,
              classes: 'prod-pane',
              attributes: {
                if (tabbed) ...{
                  'role': 'tabpanel',
                  'aria-labelledby': '$base-t$index',
                },
                if (tabbed && index > 0) 'hidden': '',
              },
              [
                if (services)
                  _serviceRows(list.items, contract, title: title)
                else if (sized.isNotEmpty)
                  SizePickerView(
                    id: composed.block.id,
                    opening: contract.openingSize,
                    items: sized,
                    listAttributes: measuredList(
                      'bloque-${composed.block.id}',
                      title,
                    ),
                    whatsapp: context.shell.whatsappDigits,
                    // Under the rows: what is picked comes first.
                    all: all,
                    card: (product) => _card(
                      product,
                      contract,
                      canonical: canonical,
                      sizes: '72px',
                    ),
                  )
                else if (contract.layout == 'list')
                  _list(
                    list.items,
                    contract,
                    shuffled: BlockProductList.shuffles(contract, list.tab),
                    canonical: canonical,
                    listId: tabbed
                        ? 'bloque-${composed.block.id}-${list.tab.id}'
                        : 'bloque-${composed.block.id}',
                    listName: tabbed ? list.tab.shownLabel : title,
                  )
                else if (carousel)
                  _carousel(
                    list.items,
                    contract,
                    shuffled: BlockProductList.shuffles(contract, list.tab),
                    canonical: canonical,
                    listId: tabbed
                        ? 'bloque-${composed.block.id}-${list.tab.id}'
                        : 'bloque-${composed.block.id}',
                    listName: tabbed ? list.tab.shownLabel : title,
                    eager: index == 0,
                  )
                else
                  _grid(
                    list.items,
                    contract,
                    shuffled: BlockProductList.shuffles(contract, list.tab),
                    canonical: canonical,
                    listId: tabbed
                        ? 'bloque-${composed.block.id}-${list.tab.id}'
                        : 'bloque-${composed.block.id}',
                    listName: tabbed ? list.tab.shownLabel : title,
                  ),
                if (!services && BlockProductList.shuffles(contract, list.tab))
                  script(content: productsShuffleScript),
              ],
            ),
        ]),
      ],
    );
  }

  /// The grid layout: the author's count a row on a desktop, two below.
  Component _grid(
    List<Product> items,
    WebsiteProductsBlockContract contract, {
    required bool shuffled,
    required bool canonical,
    required String listId,
    required String listName,
  }) => ul(
    classes: 'prod-grid',
    attributes: {
      'style': '--cols:${contract.itemsPerRow.clamp(2, 4)}',
      ...measuredList(listId, listName),
      if (shuffled) 'data-keep': '${contract.maxProducts}',
    },
    [
      for (final product in items)
        li([_card(product, contract, canonical: canonical)]),
    ],
  );

  /// The list layout (2026-12-31, for the guides: «sin cajas flotando»): a
  /// row each, split by lines — the photo, the name, the price and the «+»,
  /// always there.
  Component _list(
    List<Product> items,
    WebsiteProductsBlockContract contract, {
    required bool shuffled,
    required bool canonical,
    required String listId,
    required String listName,
  }) => ul(
    classes: 'prod-list',
    attributes: {
      ...measuredList(listId, listName),
      if (shuffled) 'data-keep': '${contract.maxProducts}',
    },
    [
      for (final product in items)
        li([_card(product, contract, canonical: canonical, sizes: '72px')]),
    ],
  );

  /// The workshop's services as the price list of `/servicios`: a row
  /// each, its name and its price, two columns from a tablet up.
  Component _serviceRows(
    List<Product> items,
    WebsiteProductsBlockContract contract, {
    required String title,
  }) => ul(
    classes: items.length == 1 ? 'prod-rows one' : 'prod-rows',
    attributes: measuredList('bloque-${composed.block.id}', title),
    [
      for (final product in items)
        li([
          a(
            href: publicProductPath(product),
            attributes: {
              // For Google Analytics, as a card names its product.
              'data-item-id': product.sku.trim().isNotEmpty
                  ? product.sku.trim()
                  : product.id,
              'data-item-name': product.name,
              'data-price': '${product.price.round()}',
            },
            [
              span(classes: 'prod-rname', [.text(product.name)]),
              if (contract.showPrice)
                span(classes: 'prod-rprice', [
                  .text(ChileanUtils.formatCurrency(product.price)),
                ]),
            ],
          ),
        ]),
    ],
  );

  /// The carousel layout (2026-11-30, as Specialized's «Favoritos de los
  /// ciclistas»): a row that slides sideways, the author's count of cards
  /// a row on a desktop with the next one peeking past the page's edge,
  /// two and a bit on a tablet, one and a half on a phone; a thin bar under
  /// it says where the row is.
  Component _carousel(
    List<Product> items,
    WebsiteProductsBlockContract contract, {
    required bool shuffled,
    required bool canonical,
    required String listId,
    required String listName,
    required bool eager,
  }) {
    final perRow = contract.itemsPerRow.clamp(2, 4);
    final (phone, tablet) = canonical ? (599, 899) : (639, 1023);
    final desktop = switch (perRow) {
      2 => 584,
      3 => 384,
      _ => 284,
    };
    return div(
      classes: 'prod-car',
      attributes: {'data-pcar': '', 'style': '--n:$perRow'},
      [
        ul(
          classes: 'prod-row',
          attributes: {
            ...measuredList(listId, listName),
            if (shuffled) 'data-keep': '${contract.maxProducts}',
          },
          [
            for (final product in items)
              li([
                _card(
                  product,
                  contract,
                  canonical: canonical,
                  // The photo is 80 % of its card: a phone's card is 64 % of
                  // the window, a tablet's 40 %, a desktop's its share of the
                  // 1.200 px row.
                  sizes:
                      '(max-width: ${phone}px) 52vw, '
                      '(max-width: ${tablet}px) 32vw, ${desktop}px',
                ),
              ]),
          ],
        ),
        div(
          classes: 'prod-bar',
          attributes: {'aria-hidden': 'true'},
          [span(const [])],
        ),
      ],
    );
  }

  Component _card(
    Product product,
    WebsiteProductsBlockContract contract, {
    required bool canonical,
    String? sizes,
  }) {
    final (phone, tablet) = canonical ? (599, 899) : (639, 1023);
    return productCard(
      product,
      context,
      showBrand: contract.showBrand,
      showSku: contract.showSku,
      showPrice: contract.showPrice,
      showStock: contract.showStock,
      quickAdd: true,
      // The photo is 80 % of the card: a phone's and a tablet's two columns,
      // a desktop's four of at most 1.200 px.
      sizes:
          sizes ??
          '(max-width: ${phone}px) calc(40vw - 20px), '
              '(max-width: ${tablet}px) calc(40vw - 40px), '
              '(max-width: 1295px) calc(20vw - 40px), 230px',
    );
  }
}

/// `PremiumProductCard` (2026-11-30, «no son tan elegantes… se ven un poco
/// todos con lo mismo»): the photo on a rounded tile lit from above, where a
/// white supplier photo melts in, with «Nuevo» on what arrived in the last
/// 30 days and its second photo when the pointer rests on it; under it the
/// brand in small capitals, the name as the catalog writes it and the price.
/// The name is the link and its hit area covers the card; with [quickAdd], a
/// product that can go straight to the cart (not a service, a set or
/// without stock) gets a round «+» on its photo that adds one. [sizes] says
/// how wide its photo is drawn.
Component productCard(
  Product product,
  BlockRenderContext context, {
  required bool showBrand,
  required bool showSku,
  required bool showPrice,
  required String sizes,
  bool showStock = false,
  bool quickAdd = false,
}) {
  final photos = publicProductImageUrls(product);
  final image = photos.isEmpty ? '' : photos.first;
  final copies = image.isEmpty ? null : context.thumbnails[image];
  final second = photos.length > 1 ? photos[1] : null;
  final secondCopies = second == null ? null : context.thumbnails[second];
  // A brand a shopper can recognize (`isPublicProductBrand`), as every other
  // card draws it. Until 2026-12-04 this one drew the brand as written, and
  // the home's showcase showed where a light was bought as its brand.
  final written = product.brand?.trim() ?? '';
  final brand = isPublicProductBrand(written) ? written : '';
  final sku = product.sku.trim();
  final rawName = product.name.trim();
  final name = rawName.isEmpty ? 'Producto' : rawName;
  final itemId = sku.isNotEmpty ? sku : product.id;
  final stock = product.trackStock ? product.stockQuantity : 0;
  final canAdd =
      quickAdd &&
      !product.isService &&
      !product.isSet &&
      product.price > 0 &&
      (!product.trackStock || stock > 0);
  final fresh =
      !product.isService &&
      DateTime.now().toUtc().difference(product.createdAt.toUtc()).inDays < 30;
  final label = [
    name,
    if (fresh) 'Nuevo',
    if (showBrand && brand.isNotEmpty) 'Marca $brand',
    if (showSku && sku.isNotEmpty) 'SKU $sku',
    if (showPrice) ChileanUtils.formatCurrency(product.price),
  ].join('. ');
  return div(classes: second == null ? 'pcard' : 'pcard has-alt', [
    span(classes: 'pcard-shot', [
      if (image.isNotEmpty)
        img(
          classes: 'pcard-img',
          // The photo itself and its name, as every card gives them to
          // Google (`ProductCard`); the browser takes a copy.
          src: image,
          alt: name,
          loading: MediaLoading.lazy,
          attributes: {
            if (copies != null && copies.variants.isNotEmpty) ...{
              'srcset': copies.srcset,
              'sizes': sizes,
            },
            'decoding': 'async',
          },
        )
      else
        RawText(materialIcon(mdPedalBikeOutlined, size: 56)),
      // The second photo is fetched the first time the pointer rests on the
      // card (`productsCarouselScript`), never with the page.
      if (second != null)
        img(
          classes: 'pcard-alt',
          // A blank pixel until then: nothing is fetched with the page.
          src:
              'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7',
          alt: '',
          attributes: {
            'data-src': secondCopies?.smallestUrl ?? second,
            if (secondCopies != null && secondCopies.variants.isNotEmpty) ...{
              'data-srcset': secondCopies.srcset,
              'sizes': sizes,
            },
            'decoding': 'async',
          },
        ),
      if (fresh) span(classes: 'pcard-tag', [.text('Nuevo')]),
      if (canAdd)
        button(
          classes: 'pcard-add',
          attributes: {
            'type': 'button',
            'aria-label': 'Agregar $name al carrito',
            'data-quick-add': '',
            'data-product-id': product.id,
            'data-max': '$stock',
            'data-item-id': itemId,
            'data-item-name': product.name,
            'data-price': '${product.price.round()}',
          },
          [
            RawText(materialIcon(mdAdd, size: 20, classes: 'pcard-plus')),
            RawText(materialIcon(mdCheck, size: 20, classes: 'pcard-ok')),
          ],
        ),
    ]),
    span(classes: 'pcard-info', [
      // Its line is kept without a brand, so a row of cards lines up.
      if (showBrand) span(classes: 'pcard-brand', [.text(brand)]),
      a(
        classes: 'pcard-name',
        href: publicProductPath(product),
        attributes: {
          'aria-label': label,
          // For Google Analytics, as `measuredItem` names a catalog card.
          'data-item-id': itemId,
          'data-item-name': product.name,
          'data-price': '${product.price.round()}',
        },
        [.text(name)],
      ),
      if (showSku && sku.isNotEmpty)
        span(classes: 'pcard-sku', [.text('SKU: $sku')]),
      if (showPrice || showStock)
        span(classes: 'pcard-row', [
          if (showPrice)
            span(classes: 'pcard-price', [
              .text(ChileanUtils.formatCurrency(product.price)),
            ]),
          if (showStock &&
              !product.isService &&
              (!product.trackStock || stock > 0))
            span(classes: 'pcard-stock', [.text('En stock')]),
        ]),
    ]),
  ]);
}

/// Shuffles the list just above it once per visit, before it is drawn, the
/// first ones more often (Efraimidis–Spirakis: each card draws u^(e^(rank/8)),
/// the highest first), and keeps `data-keep` of them: the page the store
/// keeps is one, and each visit still sees other products first.
const productsShuffleScript =
    '(function(s){var l=s.previousElementSibling;if(l&&!l.matches("ul"))'
    'l=l.querySelector("ul");if(!l)return;var k=+l.getAttribute("data-keep")||0,'
    'a=[].slice.call(l.children).map(function(e,i){return{e:e,k:Math.pow('
    'Math.random(),Math.exp(i/8))}});a.sort(function(x,y){return y.k-x.k});'
    'a.forEach(function(x,i){if(k&&i>=k)l.removeChild(x.e);else l.appendChild('
    'x.e)})})(document.currentScript)';

/// Plays the products blocks (2026-11-30): the tabs switch their list (and
/// the arrow keys move between them); the arrows turn the row by what it
/// shows; the bar under it follows the row; a card fetches its second photo
/// the first time the pointer rests on it; and with `data-autoplay` the row
/// moves on a card every 4,5 s while at least half of it is on screen,
/// nobody points at it, touches it or is in it and the page is visible —
/// never for a visitor who asks for less motion, and «Pausar» stops it for
/// the visit.
const productsCarouselScript = r'''
(function(){
var still=matchMedia("(prefers-reduced-motion: reduce)").matches;
document.addEventListener("pointerover",function(e){var c=e.target.closest&&e.target.closest(".pcard.has-alt");if(!c||c.dataset.alt)return;c.dataset.alt="1";var i=c.querySelector(".pcard-alt");if(!i)return;if(i.dataset.srcset)i.srcset=i.dataset.srcset;i.src=i.dataset.src;i.onload=function(){c.classList.add("alt-ready")}},{passive:true});
document.querySelectorAll("[data-pblk]").forEach(function(b){
var tabs=[].slice.call(b.querySelectorAll('[role="tab"]')),panes=[].slice.call(b.querySelectorAll(".prod-pane"));
var play=b.querySelector(".prod-play"),prev=b.querySelector(".prod-prev"),next=b.querySelector(".prod-next");
var auto=b.hasAttribute("data-autoplay")&&!still,paused=false,hover=false,inside=false,seen=false,held=0,timer=0;
function row(){var p=panes.filter(function(x){return!x.hidden})[0]||panes[0];return p&&p.querySelector(".prod-row")}
function step(r){var c=r.children[0];if(!c)return r.clientWidth;var g=parseFloat(getComputedStyle(r).columnGap)||0;return c.getBoundingClientRect().width+g}
function edges(r){return{start:r.scrollLeft<=2,end:r.scrollLeft+r.clientWidth>=r.scrollWidth-2}}
function bar(r){var p=r.closest(".prod-car"),t=p&&p.querySelector(".prod-bar span");if(!t)return;var w=r.scrollWidth>0?r.clientWidth/r.scrollWidth:1;t.style.width=Math.min(100,w*100)+"%";t.style.transform="translateX("+(r.scrollWidth>r.clientWidth?r.scrollLeft/(r.scrollWidth-r.clientWidth)*(1/w-1)*100:0)+"%)";p.classList.toggle("fits",w>=.999)}
function nav(){var r=row();if(!r||!prev)return;var e=edges(r);prev.disabled=e.start;next.disabled=e.end&&e.start;bar(r)}
function turn(d,one){var r=row();if(!r)return;var e=edges(r),by=one?step(r):Math.max(step(r),Math.floor(r.clientWidth/step(r))*step(r));if(d>0&&e.end)r.scrollTo({left:0,behavior:still?"auto":"smooth"});else r.scrollBy({left:d*by,behavior:still?"auto":"smooth"})}
panes.forEach(function(p){var r=p.querySelector(".prod-row");if(!r)return;var w=0;r.addEventListener("scroll",function(){if(w)return;w=requestAnimationFrame(function(){w=0;nav()})},{passive:true});r.addEventListener("touchstart",function(){held=Date.now()},{passive:true})});
if(prev)prev.addEventListener("click",function(){turn(-1)});
if(next)next.addEventListener("click",function(){turn(1)});
function select(i,focus){tabs.forEach(function(t,k){var on=k===i;t.setAttribute("aria-selected",on?"true":"false");t.tabIndex=on?0:-1;if(panes[k])panes[k].hidden=!on});if(focus)tabs[i].focus();var r=row();if(r)r.scrollLeft=0;nav()}
tabs.forEach(function(t,i){t.addEventListener("click",function(){select(i,false)});t.addEventListener("keydown",function(e){var k=e.key==="ArrowRight"?1:e.key==="ArrowLeft"?-1:0;if(e.key==="Home")k=-i;if(e.key==="End")k=tabs.length-1-i;if(!k)return;e.preventDefault();select((i+k+tabs.length)%tabs.length,true)})});
b.addEventListener("pointerenter",function(e){if(e.pointerType==="mouse")hover=true});
b.addEventListener("pointerleave",function(){hover=false});
b.addEventListener("focusin",function(){inside=true});
b.addEventListener("focusout",function(e){if(!b.contains(e.relatedTarget))inside=false});
if(play){if(!auto)play.hidden=true;play.addEventListener("click",function(){paused=!paused;play.setAttribute("aria-pressed",paused?"true":"false");play.setAttribute("aria-label",paused?"Reanudar el movimiento":"Pausar el movimiento");b.classList.toggle("paused",paused)})}
if(auto&&"IntersectionObserver"in window){new IntersectionObserver(function(es){seen=es[0].isIntersecting},{threshold:.5}).observe(b);timer=setInterval(function(){if(paused||hover||inside||!seen||document.hidden||Date.now()-held<8000)return;turn(1,true)},4500)}
addEventListener("resize",nav,{passive:true});
nav();
});
})();
''';
