import 'package:jaspr/dom.dart';
import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_heading.dart';
import 'package:vinabike_public_core/public_store/models/public_policy_content.dart';

import 'editor_page_view.dart';
import 'material_icons.dart';
import 'page_heading.dart';
import 'policy_page_model.dart';
import 'site_layout.dart';
import 'website_blocks_view.dart';

/// An information page: the icon, title, summary and the other information
/// pages beside its blocks from 816 px up (a frame of 768), above them
/// below.
///
/// Its blocks are drawn as on any page. Until 2026-12-10 those with words
/// to read had a drawing of their own here, which none of the block's
/// controls reached: its texts could not be worked on the page, and its
/// background, its icons or its columns changed nothing.
Component policyPageDocument(PolicyPageModel model) {
  final heading = PageHeading(
    model.page,
    WebsitePageHeading.info,
    title: model.title,
    lead: model.summary,
  );
  final drawn = windowPageBlocks(
    model.blocks,
    BlockRenderContext(
      shell: model.page.shell,
      theme: model.theme,
      storeUrl: model.page.storeUrl,
      products: model.products,
      productLists: model.productLists,
      prices: model.prices,
      sizes: model.sizes,
      thumbnails: model.thumbnails,
      draft: model.page.showsHidden,
      tenantId: model.page.tenantId,
      now: model.page.now,
    ),
    draft: model.page.showsHidden,
  );
  return sitePage(
    context: model.page,
    meta: model.meta,
    contentStyle: model.available ? heading.style : null,
    content: [
      if (!model.available)
        div(classes: 'pol-page', [
          div(classes: 'pol-missing', [
            RawText(materialIcon(mdInfoOutline, size: 48)),
            h1([.text(model.title)]),
            p([
              .text(
                'Esta página no tiene contenido público disponible en este '
                'momento.',
              ),
            ]),
            a(classes: 'w-btn plain', href: '/productos', [
              .text('Ver productos'),
            ]),
          ]),
        ])
      else
        div(classes: 'pol-page', [
          div(classes: 'pol', [
            div(classes: 'pol-side', attributes: heading.picked, [
              span(classes: 'pol-icon', [
                RawText(materialIcon(_icon(model.slug))),
              ]),
              h1(
                attributes: heading.titleOf(
                  weight: 800,
                  fontSize: 32,
                  lineHeight: 1.1,
                ),
                heading.titleWords,
              ),
              if (model.summary.isNotEmpty)
                p(
                  classes: 'pol-sum',
                  attributes: heading.leadOf(
                    weight: 400,
                    fontSize: 16,
                    lineHeight: 1.5,
                  ),
                  heading.leadWords,
                ),
              if (model.navigation.isNotEmpty) _PolicyNav(model),
            ]),
            div(classes: 'pol-main blocks', drawn.blocks),
          ]),
        ]),
    ],
    afterFooter: [if (model.available) ...drawn.scripts],
  );
}

String _icon(String slug) => switch (slug) {
  'nosotros' => mdStorefrontOutlined,
  'envios' => mdLocalShippingOutlined,
  'devoluciones' => mdAssignmentReturnOutlined,
  'terminos' => mdGavelOutlined,
  'privacidad' => mdShieldOutlined,
  _ => mdInfoOutline,
};

class _PolicyNav extends StatelessComponent {
  const _PolicyNav(this.model);

  final PolicyPageModel model;

  @override
  Component build(BuildContext context) {
    return nav(
      classes: 'pol-nav',
      attributes: {'aria-label': 'Información de la tienda'},
      [
        ul([
          for (final slug in model.navigation)
            li([
              a(
                href: '/$slug',
                attributes: {if (slug == model.slug) 'aria-current': 'page'},
                [
                  RawText(materialIcon(_icon(slug), size: 18)),
                  span([.text(PublicPolicyMeta.forSlug(slug, slug).navLabel)]),
                ],
              ),
            ]),
        ]),
      ],
    );
  }
}
