import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_guide.dart';
import 'package:vinabike_storefront_html/src/block_product_picks.dart';
import 'package:vinabike_storefront_html/storefront_html.dart';

/// Supabase's edge closes a kept-alive connection after a quiet spell; the
/// next read on it failed with «Connection reset by peer» and the visitor got
/// a bare 500 (2026-10-05). A read is idempotent: it is asked again once.
void main() {
  test(
    'a read on a connection the other side dropped is asked again',
    () async {
      var calls = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        calls++;
        if (calls == 1) {
          final socket = await request.response.detachSocket(
            writeHeaders: false,
          );
          socket.destroy();
          return;
        }
        final shell = {'settings': {}, 'navigation': []};
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode(
              request.uri.path.endsWith('_shell_if_changed_v1')
                  ? {'stamp': 'a', 'shell': shell}
                  : shell,
            ),
          );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));

      final reads = SupabasePublicReads(
        StorefrontConfig(
          supabaseUrl: 'http://127.0.0.1:${server.port}',
          publishableKey: 'test',
        ),
      );
      final shell = await reads.shell();
      expect(shell.shell['navigation'], isEmpty);
      // The shell and the payment methods, plus the one retried.
      expect(calls, greaterThanOrEqualTo(3));
    },
  );

  // The order read handed its PDF route the bare text, and the route, which
  // reads the answer, said «Pedido no encontrado» to every real order
  // (found 2026-11-03). Both link reads come back decoded, asked once.
  test(
    'an order and a quote read with their link come back as the answer',
    () async {
      final asked = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final name = request.uri.pathSegments.last;
        final args = jsonDecode(await utf8.decodeStream(request)) as Map;
        asked.add('$name ${args['p_token']}');
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode(
              name == 'get_public_customer_quote_v1'
                  ? {
                      'quote': {'number': 'COT-26-00012'},
                    }
                  : {
                      'order': {'number': 'WEB-26-00021'},
                    },
            ),
          );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));

      final reads = SupabasePublicReads(
        StorefrontConfig(
          supabaseUrl: 'http://127.0.0.1:${server.port}',
          publishableKey: 'test',
        ),
      );
      final order = await reads.publicOrder('order-link');
      final quote = await reads.publicQuote('quote-link');

      expect((order as Map)['order'], {'number': 'WEB-26-00021'});
      expect((quote as Map)['quote'], {'number': 'COT-26-00012'});
      expect(asked, [
        'get_public_online_order_by_access_token order-link',
        'get_public_customer_quote_v1 quote-link',
      ]);
    },
  );

  // Every page read the whole shell (~37 kB compressed) and crawlers ask for
  // ~4,400 pages a day: the largest share of the project's egress
  // (2026-10-31). A page now trusts the kept shell for a few seconds, then
  // asks with the stamp it knows; the shell travels only when it changed.
  test('the shell travels once and then only its stamp', () async {
    final shellAsks = <String?>[];
    var paymentReads = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final name = request.uri.pathSegments.last;
      Object? body = const <Object?>[];
      if (name == 'get_public_storefront_shell_if_changed_v1') {
        final args = jsonDecode(await utf8.decodeStream(request)) as Map;
        final known = args['p_known_stamp'] as String?;
        shellAsks.add(known);
        body = known == 'a'
            ? {'stamp': 'a'}
            : {
                'stamp': 'a',
                'shell': {
                  'settings': {'store_name': 'Vinabike'},
                  'navigation': [],
                },
              };
      } else if (name == 'get_public_checkout_capabilities') {
        paymentReads++;
        body = {'card': true};
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    final reads = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );

    final first = await reads.shell();
    first.shell['settings']['store_name'] = 'cambiado por una página';
    final second = await reads.shell();

    expect(shellAsks, [null], reason: 'two pages in a row read it once');
    expect(paymentReads, 1);
    expect(
      second.shell['settings']['store_name'],
      'Vinabike',
      reason: 'a page never sees what another one did to its copy',
    );
    expect(second.payments, {'card': true});

    // Once the kept shell is old enough to ask again, it asks with its
    // stamp and keeps the shell it has.
    final asking = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
      shellCheckEvery: Duration.zero,
    );
    shellAsks.clear();
    await asking.shell();
    final kept = await asking.shell();
    expect(shellAsks, [null, 'a']);
    expect(kept.shell['settings']['store_name'], 'Vinabike');
  });

  // The site's own photos come as small as their place needs (2026-12-10):
  // each page says which copies exist, and asks the database only once in a
  // while.
  test('a page brings the copies of the photos it shows', () async {
    final asked = <List<Object?>>[];
    var refuses = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final name = request.uri.pathSegments.last;
      final body = await utf8.decodeStream(request);
      Object? answer = const <Object?>[];
      if (name == 'get_public_storefront_shell_if_changed_v1') {
        answer = {
          'stamp': 'a',
          'shell': {
            'settings': {
              // A setting keeps JSON inside its text.
              'catalog_category_presentations_v1': jsonEncode({
                'ruedas': {
                  'mega_menu_image_url': 'https://cdn.example/menu.webp',
                },
              }),
            },
            'navigation': [],
          },
        };
      } else if (name == 'get_public_image_thumbnails_v1') {
        final urls = (jsonDecode(body) as Map)['p_urls'] as List<Object?>;
        asked.add(urls);
        if (refuses) request.response.statusCode = 500;
        answer = [
          for (final url in urls)
            {'source_url': url, 'source_width': 800, 'source_height': 600},
        ];
      } else if (name == 'website_pages') {
        answer = [
          {
            'id': 'p',
            'slug': 'taller',
            'website_blocks': [
              {
                'id': 'b',
                'block_type': 'gallery',
                'block_data': {
                  'images': [
                    {'imageUrl': 'https://cdn.example/taller.jpg'},
                  ],
                  'videoUrl': 'https://cdn.example/taller.mp4',
                  'responsive': {
                    'mobile': {'imageUrl': 'https://cdn.example/taller-m.png'},
                  },
                },
              },
            ],
          },
        ];
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(answer));
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    SupabasePublicReads open() => SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );
    List<Object?> photos(Map<String, dynamic> shell) => [
      for (final row in (shell['photo_copies'] as List<Object?>? ?? const []))
        (row as Map)['source_url'],
    ];

    final reads = open();
    final page = await reads.websitePage('taller', (_) => const PagePicks());
    expect(photos(page.shell), [
      'https://cdn.example/menu.webp',
      'https://cdn.example/taller.jpg',
      'https://cdn.example/taller-m.png',
    ]);
    final once = asked.length;
    await reads.websitePage('taller', (_) => const PagePicks());
    expect(asked, hasLength(once), reason: 'what is known is not asked again');

    // Without an answer the page is drawn all the same, with its photos.
    refuses = true;
    final alone = await open().websitePage('taller', (_) => const PagePicks());
    expect(alone.page?['slug'], 'taller');
    expect(photos(alone.shell), isEmpty);
  });

  test("a product's page brings the copies of every photo it shows", () async {
    final asked = <List<Object?>>[];
    Map<String, Object?> row(String name, {List<String> more = const []}) => {
      'id': '00000000-0000-4000-8000-00000000000$name',
      'name': 'Producto $name',
      'image_urls': [
        'https://cdn.example/$name.jpg',
        for (final extra in more) 'https://cdn.example/$name-$extra.jpg',
      ],
    };
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final name = request.uri.pathSegments.last;
      final body = jsonDecode(await utf8.decodeStream(request)) as Map;
      Object? answer = const <Object?>[];
      if (name == 'get_public_storefront_shell_if_changed_v1') {
        answer = {'stamp': 'a', 'shell': <String, Object?>{}};
      } else if (name == 'get_public_product_page_v2') {
        answer = {
          'product': row('1', more: ['b']),
          'related': [
            row('2', more: ['b']),
          ],
          'fits': {
            'kind': 'tubes',
            'items': [row('3')],
          },
          'model': {
            'id': 'm',
            'variants': [row('1'), row('4')],
          },
        };
      } else if (name == 'get_public_image_thumbnails_v1') {
        asked.add(body['p_urls'] as List<Object?>);
        answer = [
          {'source_url': 'https://cdn.example/1.jpg', 'source_width': 9},
        ];
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(answer));
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    final reads = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );
    final read = await reads.productPage(sku: 'x');
    expect(asked.single, [
      for (final name in ['1', '1-b', '2', '3', '4'])
        'https://cdn.example/$name.jpg',
    ]);
    expect((read.page!['thumbnails'] as List).single['source_width'], 9);
  });

  // Since 20261219043000 the page's own answer brings how each product is
  // offered without stock and the copies of its photos: the second trip to
  // the database (~27 ms of every visit) is gone.
  test("a product's page that brings its offers and copies asks for nothing "
      'else', () async {
    const pageId = '11111111-1111-4111-8111-111111111111';
    const relatedId = '22222222-2222-4222-8222-222222222222';
    const variantId = '33333333-3333-4333-8333-333333333333';
    final asked = <String>[];
    Map<String, Object?> row(String id, String photo) => {
      'id': id,
      'name': 'Producto',
      'product_type': 'product',
      'image_url': ' https://cdn.example/$photo.jpg ',
    };
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final name = request.uri.pathSegments.last;
      await utf8.decodeStream(request);
      asked.add(name);
      final answer = switch (name) {
        'get_public_storefront_shell_if_changed_v1' => {
          'stamp': 'a',
          'shell': <String, Object?>{},
        },
        'get_public_product_page_v2' => {
          'product': row(pageId, 'a'),
          'related': [row(relatedId, 'b')],
          'model': {
            'id': 'm',
            'variants': [row(pageId, 'a'), row(variantId, 'c')],
          },
          'sold_out_offers': {
            pageId: {'mode': 'quote'},
            variantId: {
              'mode': 'on_order',
              'leadDaysMin': 3,
              'leadDaysMax': 5,
              'maxQuantity': 2,
            },
          },
          // `b.jpg` has no copy yet: it is missing, and not asked for.
          'photo_copies': [
            {'source_url': 'https://cdn.example/a.jpg', 'source_width': 9},
            {'source_url': 'https://cdn.example/c.jpg', 'source_width': 7},
          ],
        },
        _ => const <Object?>[],
      };
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(answer));
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    final reads = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );

    final page = (await reads.productPage(sku: 'x')).page!;

    expect((page['product'] as Map)['sold_out_offer'], 'quote');
    final related = (page['related'] as List).single as Map;
    expect(related.containsKey('sold_out_offer'), isFalse);
    final variants = (page['model'] as Map)['variants'] as List;
    expect((variants.last as Map)['on_order'], {
      'leadDaysMin': 3,
      'leadDaysMax': 5,
      'maxQuantity': 2,
    });
    expect(
      [
        for (final copy in page['thumbnails'] as List)
          (copy as Map)['source_width'],
      ],
      [9, 7],
    );
    expect(asked, isNot(contains('get_public_sold_out_offers_v1')));
    expect(asked, isNot(contains('get_public_image_thumbnails_v1')));
  });

  // A page is kept while the database's stamp stands (`PageCopies`,
  // 2026-11-28). When the stamp moves, a page is built again, and it must
  // not be built with a shell or payment methods this server read before the
  // change: kept under the new stamp, they would stay for as long as nothing
  // else changes.
  test('when the change stamp moves the shell and the payments are asked '
      'again', () async {
    var stamp = 'a';
    final stampAsks = <Map<Object?, Object?>>[];
    final shellAsks = <String?>[];
    var paymentReads = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final name = request.uri.pathSegments.last;
      final args = jsonDecode(await utf8.decodeStream(request)) as Map;
      Object? body = const <Object?>[];
      if (name == 'get_public_storefront_change_stamp_v1') {
        stampAsks.add(args);
        body = stamp;
      } else if (name == 'get_public_storefront_shell_if_changed_v1') {
        shellAsks.add(args['p_known_stamp'] as String?);
        body = {
          'stamp': 'shell-$stamp',
          'shell': {
            'settings': {'store_name': 'Tienda $stamp'},
            'navigation': [],
          },
        };
      } else if (name == 'get_public_checkout_capabilities') {
        paymentReads++;
        body = {'card': true};
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    final reads = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
        tenantId: 'tienda-1',
      ),
    );

    expect(await reads.changeStamp(), 'a');
    expect(stampAsks.single, {'p_tenant_id': 'tienda-1'});
    await reads.shell();
    await reads.shell();
    expect(await reads.changeStamp(), 'a');
    await reads.shell();
    expect(shellAsks, [null], reason: 'the same stamp keeps what is kept');
    expect(paymentReads, 1);

    stamp = 'b';
    expect(await reads.changeStamp(), 'b');
    final after = await reads.shell();
    expect(shellAsks, [null, 'shell-a']);
    expect(paymentReads, 2);
    expect(after.shell['settings']['store_name'], 'Tienda b');
    // And then it is trusted again.
    await reads.shell();
    expect(shellAsks, hasLength(2));
  });

  test('a change stamp that is not text is no answer', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await utf8.decodeStream(request);
      request.response
        ..headers.contentType = ContentType.json
        ..write('null');
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    final reads = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );
    await expectLater(reads.changeStamp(), throwsA(isA<PublicReadException>()));
  });

  // An editor page is served at the path its template gives it: a guide at
  // `/guias/<slug>`, dated and timed. The page read once left the template
  // out, the test doubles carried it, and every guide moved back to
  // `/pagina/` (2026-10-09).
  test('an editor page is read with its template and its dates', () async {
    final selects = <String>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path.endsWith('/website_pages')) {
        selects.add(request.uri.queryParameters['select'] ?? '');
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          request.uri.path.endsWith('_shell_if_changed_v1')
              ? '{"stamp":"a","shell":{}}'
              : request.uri.path.contains('/rpc/')
              ? '{}'
              : '[]',
        );
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    final reads = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );
    await reads.websitePage('mantencion', (_) => const PagePicks());
    await reads.guides();
    expect(selects, hasLength(2));
    for (final select in selects) {
      final columns = select.split(',');
      for (final column in [
        'template',
        'is_home',
        'published_at',
        'created_at',
        'updated_at',
      ]) {
        expect(columns, contains(column), reason: select);
      }
    }
  });

  // Entering provisions the store's customer; a refusal means «not a
  // customer here», the database failing does not (2026-10-07).
  test('entering tells a refusal from the database failing', () async {
    var status = 400;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.statusCode = status;
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    String b64(Map<String, Object?> value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final token =
        '${b64({'alg': 'HS256'})}.'
        '${b64({'sub': '7fac2000-0000-4000-8000-000000000001', 'exp': 4102444800})}.'
        'firma';
    final reads = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );
    expect(await reads.customerEnter(token), isNull);
    status = 503;
    await expectLater(
      reads.customerEnter(token),
      throwsA(
        isA<PublicReadException>().having(
          (error) => error.retryable,
          'retryable',
          isTrue,
        ),
      ),
    );
  });

  // Two sends of the same chat message at once both miss the key; the base
  // keeps one row per key (`messages_one_per_client_key`) and refuses the
  // second with 23505, which is a message already sent (2026-10-08).
  test('a chat message the base already holds counts as sent', () async {
    var stored = false;
    var refuseWithoutRow = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await utf8.decoder.bind(request).join();
      if (request.method == 'GET') {
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode(
              stored
                  ? [
                      {'id': 'f1000000-0000-4000-8000-000000000001'},
                    ]
                  : [],
            ),
          );
      } else {
        // The other request wrote it between the look and the insert.
        stored = !refuseWithoutRow;
        request.response
          ..statusCode = 409
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'code': '23505',
              'message': 'duplicate key value violates unique constraint',
            }),
          );
      }
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    String b64(Map<String, Object?> value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final token =
        '${b64({'alg': 'HS256'})}.'
        '${b64({'sub': '7fac2000-0000-4000-8000-000000000001', 'exp': 4102444800})}.'
        'firma';
    final reads = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );
    Future<bool> send() => reads.customerChatMessage(
      token,
      conversationId: 'c0000000-0000-4000-8000-0000000000c1',
      text: 'Hola',
      clientId: 'k0123456789abcdef',
    );
    expect(await send(), isTrue);
    // A conflict whose row the customer cannot see is not «sent».
    stored = false;
    refuseWithoutRow = true;
    expect(await send(), isFalse);
  });

  group('a catalog read', () {
    late HttpServer server;
    final calls = <String, int>{};
    final bodies = <String, Map<String, dynamic>>{};
    var facetStatus = 200;
    var atOnce = 0;
    var mostAtOnce = 0;

    setUp(() async {
      calls.clear();
      bodies.clear();
      facetStatus = 200;
      atOnce = 0;
      mostAtOnce = 0;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final function = request.uri.pathSegments.last;
        calls[function] = (calls[function] ?? 0) + 1;
        final body = await utf8.decoder.bind(request).join();
        if (body.isNotEmpty) {
          bodies[function] = Map<String, dynamic>.from(jsonDecode(body) as Map);
        }
        atOnce++;
        if (atOnce > mostAtOnce) mostAtOnce = atOnce;
        // Long enough for the burst below to arrive while it is answered.
        await Future<void>.delayed(const Duration(milliseconds: 80));
        atOnce--;
        if (function == 'get_public_product_facets_v2' && facetStatus != 200) {
          request.response.statusCode = facetStatus;
        } else {
          request.response
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode(
                function == 'get_public_product_facets_v2'
                    ? [
                        {'facet_key': 'summary', 'item_count': 3},
                      ]
                    : [],
              ),
            );
        }
        await request.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    SupabasePublicReads reads() => SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );

    CatalogRequest request({
      String searchQuery = '',
      bool includeOutOfStock = false,
    }) => CatalogRequest(
      categoryIds: null,
      searchQuery: searchQuery,
      includeOutOfStock: includeOutOfStock,
      brandIds: const [],
      specFilters: null,
      minPrice: null,
      maxPrice: null,
      onlyInStock: true,
      sortBy: 'name',
      limit: 20,
      offset: 0,
    );

    // «Incluir agotados» (2026-10-24): the listing and its facets ask for it;
    // a read that does not want it does not send the parameter at all.
    test(
      'a search widened to what is out of stock says so to both reads',
      () async {
        await reads().catalog(
          request(searchQuery: 'camara fv', includeOutOfStock: true),
        );
        expect(
          bodies['get_public_products_faceted_v2']?['p_include_out_of_stock'],
          isTrue,
        );
        expect(
          bodies['get_public_product_facets_v2']?['p_include_out_of_stock'],
          isTrue,
        );

        bodies.clear();
        await reads().catalog(request(searchQuery: 'camara fv'));
        expect(
          bodies['get_public_products_faceted_v2'],
          isNot(contains('p_include_out_of_stock')),
        );
        expect(
          bodies['get_public_product_facets_v2'],
          isNot(contains('p_include_out_of_stock')),
        );
      },
    );

    // A crawler asked `/productos` a dozen times in a few seconds
    // (PerplexityBot, 2026-10-06): the same reads, once.
    test('a burst on one page asks each read once', () async {
      final store = reads();
      final pages = await Future.wait([
        for (var i = 0; i < 6; i++) store.catalog(request()),
      ]);
      expect(pages, hasLength(6));
      expect(calls['get_public_products_faceted_v2'], 1);
      expect(calls['get_public_product_facets_v2'], 1);
      expect(calls['get_public_spec_option_labels_v1'], 1);
      // Each page decodes its own rows: no two share them.
      expect(identical(pages[0].facets, pages[1].facets), isFalse);

      // Once answered, the next visit reads again: nothing is kept.
      await store.catalog(request());
      expect(calls['get_public_product_facets_v2'], 2);
    });

    // Twelve different pages at once (a crawler, 2026-10-07) put some
    // eighty queries on the free database together, and the ones past
    // anon's 3 s were cancelled: the database sees four at a time and every
    // page arrives.
    test('twelve different pages reach the database four at a time', () async {
      final store = reads();
      final pages = await Future.wait([
        for (var i = 0; i < 12; i++)
          store.catalog(
            CatalogRequest(
              categoryIds: null,
              searchQuery: 'pagina $i',
              brandIds: const [],
              specFilters: null,
              minPrice: null,
              maxPrice: null,
              onlyInStock: true,
              sortBy: 'name',
              limit: 20,
              offset: 0,
            ),
          ),
      ]);
      expect(pages, hasLength(12));
      expect(pages.every((page) => page.facets != null), isTrue);
      expect(calls['get_public_product_facets_v2'], 12);
      expect(mostAtOnce, 4);
    });

    test('a facet read that fails leaves the listing', () async {
      facetStatus = 500;
      final page = await reads().catalog(request());
      expect(page.facets, isNull);
      expect(page.products, isEmpty);
      expect(page.optionLabels, isEmpty);
    });
  });

  // A home with a featured block and a hand-picked one: the featured list
  // failing (2026-10-07, Codex) answered the whole home with a 503; Flutter
  // only leaves that block empty.
  test(
    'a product list that cannot be read leaves only its block empty',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final name = request.uri.pathSegments.last;
        Object? body;
        switch (name) {
          case 'get_public_featured_products':
            request.response.statusCode = 500;
          case 'get_public_storefront_shell_if_changed_v1':
            body = {'stamp': 'a', 'shell': <String, Object?>{}};
          case 'website_pages':
            body = [
              {
                'id': 'home',
                'slug': 'inicio',
                'is_published': true,
                'website_blocks': [
                  {
                    'id': 'f',
                    'block_type': 'products',
                    'order_index': 0,
                    'is_visible': true,
                    'block_data': {'productSource': 'featured'},
                  },
                  {
                    'id': 'm',
                    'block_type': 'products',
                    'order_index': 1,
                    'is_visible': true,
                    'block_data': {
                      'productSource': 'manual',
                      'productIds': ['p1'],
                    },
                  },
                ],
              },
            ];
          case 'get_public_products':
            body = [
              {'id': 'p1', 'name': 'Casco', 'sku': 'C1', 'price': 1000},
            ];
          default:
            body = <Object?>[];
        }
        if (request.response.statusCode == 200) {
          request.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(body));
        }
        await request.response.close();
      });
      final reads = SupabasePublicReads(
        StorefrontConfig(
          supabaseUrl: 'http://127.0.0.1:${server.port}',
          publishableKey: 'test',
        ),
      );
      final home = await reads.homePage(pagePicks);
      expect(home.lists.values.single, isEmpty);
      expect(home.products, hasLength(1));
    },
  );

  // The showcase (20261130230000): «Lo más visto» and «Recién llegados»
  // read it, of a category when the tab names one; a shuffled block reads
  // twice what it shows of «Lo más visto», for the browser to choose from,
  // and «Recién llegados» keeps its order.
  test('the tabs of a products block read the showcase in their order, twice '
      'what they show when shuffled, with their category', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final asked = <String, List<Map<String, dynamic>>>{};
    server.listen((request) async {
      final name = request.uri.pathSegments.last;
      final text = await utf8.decodeStream(request);
      if (text.isNotEmpty && text.startsWith('{')) {
        (asked[name] ??= []).add(
          Map<String, dynamic>.from(jsonDecode(text) as Map),
        );
      }
      Object? body;
      switch (name) {
        case 'get_public_storefront_shell_if_changed_v1':
          body = {'stamp': 'a', 'shell': <String, Object?>{}};
        case 'website_pages':
          body = [
            {
              'id': 'home',
              'slug': 'inicio',
              'is_published': true,
              'website_blocks': [
                {
                  'id': 'v',
                  'block_type': 'products',
                  'order_index': 0,
                  'is_visible': true,
                  'block_data': {
                    'maxProducts': 6,
                    'rotate': true,
                    'tabs': [
                      {
                        'id': 'bicis',
                        'productSource': 'trending',
                        'categoryId': 'cat-bici',
                      },
                      {'id': 'nuevo', 'productSource': 'newest'},
                    ],
                  },
                },
              ],
            },
          ];
        case 'get_public_showcase_products_v1':
          final order = asked[name]!.last['p_order'];
          body = [
            order == 'trending'
                ? {'id': 'p1', 'name': 'Bici', 'sku': 'B1', 'price': 149990}
                : {'id': 'p2', 'name': 'Casco', 'sku': 'C1', 'price': 39990},
          ];
        default:
          body = <Object?>[];
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await request.response.close();
    });
    final reads = SupabasePublicReads(
      StorefrontConfig(
        supabaseUrl: 'http://127.0.0.1:${server.port}',
        publishableKey: 'test',
      ),
    );
    final home = await reads.homePage(pagePicks);
    expect(
      asked['get_public_showcase_products_v1'],
      unorderedEquals([
        {
          'p_tenant_id': isA<String>(),
          'p_order': 'trending',
          'p_category_ids': ['cat-bici'],
          'p_limit': 12,
        },
        {'p_tenant_id': isA<String>(), 'p_order': 'newest', 'p_limit': 6},
      ]),
    );
    expect(home.lists['trending:cat-bici:12'], ['p1']);
    expect(home.lists['newest::6'], ['p2']);
  });

  // How a product is offered without stock (20261103070000): one read for
  // the page and its related cards, or a listing, in stock too (the quote
  // page needs it beyond the stock); each row carries `sold_out_offer` and,
  // on order, its lead time (`on_order`). A failed read offers nothing.
  group('sold-out offers', () {
    const soldOutId = '11111111-1111-4111-8111-111111111111';
    const otherId = '22222222-2222-4222-8222-222222222222';
    const inStockId = '33333333-3333-4333-8333-333333333333';
    Map<String, Object?> row(String id, {required int stock}) => {
      'id': id,
      'name': 'Neumático $id',
      'sku': id.substring(0, 4),
      'price': 42990,
      'product_type': 'product',
      'track_stock': true,
      'stock_quantity': stock,
    };

    Future<(SupabasePublicReads, List<List<Object?>>)> serve({
      required List<Object?> listing,
      bool termsFail = false,
    }) async {
      final asked = <List<Object?>>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final name = request.uri.pathSegments.last;
        Object? body;
        switch (name) {
          case 'get_public_sold_out_offers_v1':
            final args = jsonDecode(await utf8.decodeStream(request)) as Map;
            asked.add(args['p_product_ids'] as List<Object?>);
            if (termsFail) {
              request.response.statusCode = 500;
            } else {
              // The in-stock one is not offered without stock: it is missing.
              body = {
                soldOutId: {
                  'mode': 'on_order',
                  'leadDaysMin': 3,
                  'leadDaysMax': 5,
                  'maxQuantity': 4,
                },
                otherId: {'mode': 'quote'},
              };
            }
          case 'get_public_storefront_shell_if_changed_v1':
            body = {'stamp': 'a', 'shell': <String, Object?>{}};
          case 'get_public_product_page_v2':
            body = {
              'product': row(soldOutId, stock: 0),
              'related': [row(inStockId, stock: 2), row(otherId, stock: 0)],
            };
          case 'get_public_products_faceted_v2':
            body = listing;
          default:
            body = <Object?>[];
        }
        if (request.response.statusCode == 200) {
          request.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(body));
        }
        await request.response.close();
      });
      return (
        SupabasePublicReads(
          StorefrontConfig(
            supabaseUrl: 'http://127.0.0.1:${server.port}',
            publishableKey: 'test',
          ),
        ),
        asked,
      );
    }

    CatalogRequest listing() => CatalogRequest(
      categoryIds: null,
      searchQuery: 'neumatico',
      brandIds: const [],
      specFilters: null,
      minPrice: null,
      maxPrice: null,
      onlyInStock: false,
      sortBy: 'name',
      limit: 24,
      offset: 0,
      facets: false,
      includeOutOfStock: true,
    );

    test('the page and its related cards carry how they are offered', () async {
      final (reads, asked) = await serve(listing: const []);
      final page = (await reads.productPage(sku: '1111')).page!;

      final product = page['product'] as Map;
      expect(product['sold_out_offer'], 'on_order');
      // With how many one purchase may take (20261120210000).
      expect(product['on_order'], {
        'leadDaysMin': 3,
        'leadDaysMax': 5,
        'maxQuantity': 4,
      });
      final related = (page['related'] as List).cast<Map>();
      expect(related.map((each) => each['sold_out_offer']), [null, 'quote']);
      expect(related.map((each) => each['on_order']), [null, null]);
      // Every good, in one read.
      expect(asked, [
        [soldOutId, inStockId, otherId],
      ]);
    });

    test('a listing merges it, in stock too', () async {
      final (reads, asked) = await serve(
        listing: [row(soldOutId, stock: 0), row(inStockId, stock: 2)],
      );
      final found = await reads.catalog(listing());
      expect(found.products.cast<Map>().map((each) => each['on_order']), [
        {'leadDaysMin': 3, 'leadDaysMax': 5, 'maxQuantity': 4},
        null,
      ]);
      expect(asked, [
        [soldOutId, inStockId],
      ]);
    });

    test('a failed read offers nothing without stock', () async {
      final (reads, asked) = await serve(listing: const [], termsFail: true);
      final page = (await reads.productPage(sku: '1111')).page!;
      expect((page['product'] as Map).containsKey('on_order'), isFalse);
      expect((page['product'] as Map).containsKey('sold_out_offer'), isFalse);
      expect(asked, isNotEmpty);
    });
  });

  // Modelos con tallas y colores (20261120230000): the store asks for them,
  // and each variant of the page is offered like the page itself.
  group('models', () {
    test('the page, the listing and the counts ask for one card per model, '
        'and the variants carry how they are offered', () async {
      const pageId = '44444444-4444-4444-8444-444444444444';
      const soldOutVariant = '55555555-5555-4555-8555-555555555555';
      final args = <String, Map>{};
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final name = request.uri.pathSegments.last;
        final body = await utf8.decodeStream(request);
        if (body.isNotEmpty) args[name] = jsonDecode(body) as Map;
        Object? answer;
        switch (name) {
          case 'get_public_storefront_shell_if_changed_v1':
            answer = {'stamp': 'a', 'shell': <String, Object?>{}};
          case 'get_public_product_page_v2':
            answer = {
              'product': {'id': pageId, 'product_type': 'product'},
              'related': const [],
              'model': {
                'id': 'm1',
                'name': 'Rodillera',
                'axes': [
                  {
                    'name': 'Talla',
                    'values': ['S/M', 'XXL'],
                  },
                ],
                'variants': [
                  {
                    'id': pageId,
                    'product_type': 'product',
                    'options': {'Talla': 'S/M'},
                  },
                  {
                    'id': soldOutVariant,
                    'product_type': 'product',
                    'options': {'Talla': 'XXL'},
                  },
                ],
              },
            };
          case 'get_public_sold_out_offers_v1':
            answer = {
              soldOutVariant: {
                'mode': 'on_order',
                'leadDaysMin': 3,
                'leadDaysMax': 5,
                'maxQuantity': 2,
              },
            };
          case 'get_public_search_facet_counts_v1':
          case 'get_public_products_faceted_v2':
            answer = const <Object?>[];
          default:
            answer = const <Object?>[];
        }
        request.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(answer));
        await request.response.close();
      });
      final reads = SupabasePublicReads(
        StorefrontConfig(
          supabaseUrl: 'http://127.0.0.1:${server.port}',
          publishableKey: 'test',
        ),
      );

      final page = (await reads.productPage(sku: '4444')).page!;
      expect(args['get_public_product_page_v2']?['p_group_models'], isTrue);
      final variants = ((page['model'] as Map)['variants'] as List).cast<Map>();
      expect(variants.last['sold_out_offer'], 'on_order');
      expect(variants.last['on_order'], {
        'leadDaysMin': 3,
        'leadDaysMax': 5,
        'maxQuantity': 2,
      });
      expect(args['get_public_sold_out_offers_v1']?['p_product_ids'], [
        pageId,
        soldOutVariant,
      ]);

      await reads.catalog(
        CatalogRequest(
          categoryIds: null,
          searchQuery: 'rodillera',
          brandIds: const [],
          specFilters: null,
          minPrice: null,
          maxPrice: null,
          onlyInStock: true,
          sortBy: 'name',
          limit: 24,
          offset: 0,
          facets: false,
        ),
      );
      expect(args['get_public_products_faceted_v2']?['p_group_models'], isTrue);
      await reads.searchFacetCounts('rodillera', includeOutOfStock: false);
      expect(
        args['get_public_search_facet_counts_v1']?['p_group_models'],
        isTrue,
      );
    });
  });

  // «Cuadros» was one card although the frame comes in three colors: too
  // little for a visitor, and out of Google (2026-12-28).
  group('a short list shows each color of its models', () {
    const frame = '7e570000-0000-4000-8000-000000000001';
    const blue = '7e570000-0000-4000-8000-000000000002';
    const blueSmall = '7e570000-0000-4000-8000-000000000003';
    const green = '7e570000-0000-4000-8000-000000000004';
    const plain = '7e570000-0000-4000-8000-000000000005';

    Map<String, Object?> row(String id, {int stock = 1}) => {
      'id': id,
      'name': id,
      'price': 249990,
      'stock_quantity': stock,
      'inventory_qty': stock,
      'track_stock': true,
      'product_type': 'product',
      'image_url': 'https://example.invalid/$id.jpg',
    };

    /// What was asked of the base, and what a list of [total] cards answers.
    Future<(CatalogReads, List<String>)> listed({
      required int total,
      bool eachColor = true,
      bool failing = false,
    }) async {
      final asked = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final name = request.uri.pathSegments.last;
        await utf8.decodeStream(request);
        asked.add(name);
        final failed = failing && name == 'get_public_product_model_v1';
        request.response
          ..statusCode = failed ? 500 : 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode(switch (name) {
              'get_public_products_faceted_v2' => [
                {
                  ...row(frame),
                  'total_count': total,
                  'model_id': 'm1',
                  'model_name': 'Cuadro Enduro 29',
                  'model_summary': {
                    'variants': 4,
                    'axes': [
                      {'name': 'Color', 'count': 3},
                      {'name': 'Talla', 'count': 2},
                    ],
                  },
                },
                {...row(plain), 'total_count': total},
              ],
              'get_public_product_model_v1' => {
                'id': 'm1',
                'name': 'Cuadro Enduro 29',
                'axes': [
                  {
                    'name': 'Color',
                    'values': ['Negro', 'Azul', 'Verde'],
                  },
                  {
                    'name': 'Talla',
                    'values': ['S1', 'S2'],
                  },
                ],
                'variants': [
                  {
                    ...row(frame),
                    'options': {'Color': 'Negro', 'Talla': 'S2'},
                  },
                  {
                    ...row(blueSmall),
                    'options': {'Color': 'Azul', 'Talla': 'S1'},
                  },
                  {
                    // Without stock, but the supplier brings it.
                    ...row(blue, stock: 0),
                    'options': {'Color': 'Azul', 'Talla': 'S2'},
                  },
                  {
                    ...row(green, stock: 0),
                    'options': {'Color': 'Verde', 'Talla': 'S1'},
                  },
                ],
              },
              'get_public_sold_out_offers_v1' => {
                blue: {
                  'mode': 'on_order',
                  'leadDaysMin': 3,
                  'leadDaysMax': 5,
                  'maxQuantity': 2,
                },
              },
              _ => const <Object?>[],
            }),
          );
        await request.response.close();
      });
      final reads = SupabasePublicReads(
        StorefrontConfig(
          supabaseUrl: 'http://127.0.0.1:${server.port}',
          publishableKey: 'test',
        ),
      );
      final catalog = await reads.catalog(
        CatalogRequest(
          categoryIds: const ['c1'],
          searchQuery: '',
          brandIds: const [],
          specFilters: null,
          minPrice: null,
          maxPrice: null,
          onlyInStock: false,
          sortBy: 'name',
          limit: 24,
          offset: 0,
          facets: false,
          eachColor: eachColor,
        ),
      );
      return (catalog, asked);
    }

    List<Object?> ids(CatalogReads catalog) => [
      for (final row in catalog.products) (row! as Map)['id'],
    ];

    test('one card for each color that can be bought, counted, with its '
        'photo\'s copies asked', () async {
      final (catalog, asked) = await listed(total: 2);
      expect(ids(catalog), [frame, blue, plain]);
      expect(
        {for (final row in catalog.products) (row! as Map)['total_count']},
        {3},
      );
      final card = catalog.products[1]! as Map;
      expect((card['model_summary'] as Map)['color'], 'Azul');
      expect(card['sold_out_offer'], 'on_order');
      expect(asked, contains('get_public_image_thumbnails_v1'));
    });

    test('a list that passes its first row, or one that was asked something, '
        'keeps a card for each model', () async {
      final (long, askedLong) = await listed(total: 5);
      expect(ids(long), [frame, plain]);
      expect(askedLong, isNot(contains('get_public_product_model_v1')));
      final (filtered, askedFiltered) = await listed(
        total: 2,
        eachColor: false,
      );
      expect(ids(filtered), [frame, plain]);
      expect(askedFiltered, isNot(contains('get_public_product_model_v1')));
    });

    test('a failed read of the colors leaves the list as it was', () async {
      final (catalog, _) = await listed(total: 2, failing: true);
      expect(ids(catalog), [frame, plain]);
      expect((catalog.products.first! as Map)['total_count'], 2);
    });

    test('only a page as it opens asks for them: not a visitor\'s filter, a '
        'measure\'s page nor the workshop\'s services', () {
      CatalogRequest asked(
        String query, {
        WebsiteCatalogLanding? landing,
        bool services = false,
      }) => catalogRequestFor(
        shell: StorefrontShell.fromJson(const {
          'categories': [
            {'id': 'c1', 'name': 'Cuadros', 'parent_id': null},
          ],
        }),
        categoryId: 'c1',
        query: parseCatalogQuery(Uri.parse('/productos$query')).query,
        landing: landing,
        services: services,
      );
      const brand = '8bd8a8e0-3ec0-47bf-a504-743edfe8721d';
      expect(asked('').eachColor, isTrue);
      expect(asked('?sort=price_asc').eachColor, isTrue);
      expect(asked('?page_size=50').eachColor, isTrue);
      expect(asked('?brand=$brand').eachColor, isFalse);
      expect(asked('?q=azul').eachColor, isFalse);
      expect(asked('?max_price=100').eachColor, isFalse);
      expect(asked('', services: true).eachColor, isFalse);
      expect(
        asked(
          '',
          landing: WebsiteCatalogLanding(
            slug: 'marca',
            label: 'Marca',
            brandIds: const [brand],
          ),
        ).eachColor,
        isTrue,
      );
      expect(
        asked(
          '',
          landing: WebsiteCatalogLanding(
            slug: 'aro-26',
            label: 'Aro 26',
            specFilters: const {
              'wheel_size': ['26'],
            },
          ),
        ).eachColor,
        isFalse,
      );
    });
  });

  // A read the database cancels at its limit, or has no room for, is what
  // tells this server to send it less (`DatabaseStrain`, 2026-12-03). A
  // refusal about the request itself says nothing of the database's room.
  group('what the database had no room for is told to the strain', () {
    Future<SupabasePublicReads> readsAnswering(
      int status,
      Map<String, Object?> error, {
      required DatabaseStrain strain,
      DatabaseGate? gate,
      Duration takes = Duration.zero,
    }) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final name = request.uri.pathSegments.last;
        await utf8.decodeStream(request);
        if (takes > Duration.zero) await Future<void>.delayed(takes);
        final failing = name == 'get_public_product_page_v2';
        request.response
          ..statusCode = failing ? status : 200
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode(
              failing
                  ? error
                  : name.endsWith('_shell_if_changed_v1')
                  ? {
                      'stamp': 'a',
                      'shell': {'settings': {}, 'navigation': []},
                    }
                  : {},
            ),
          );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      return SupabasePublicReads(
        StorefrontConfig(
          supabaseUrl: 'http://127.0.0.1:${server.port}',
          publishableKey: 'test',
        ),
        strain: strain,
        gate: gate,
      );
    }

    Future<void> askThreeProducts(SupabasePublicReads reads) async {
      for (final sku in ['a', 'b', 'c']) {
        await expectLater(
          reads.productPage(sku: sku),
          throwsA(isA<PublicReadException>()),
        );
      }
    }

    test('a statement cancelled at its time limit', () async {
      final strain = DatabaseStrain(onStrained: (_, _) {});
      final reads = await readsAnswering(500, {
        'code': '57014',
        'details': null,
        'hint': null,
        'message': 'canceling statement due to statement timeout',
      }, strain: strain);
      await askThreeProducts(reads);
      expect(strain.strained, isTrue);
    });

    test('a gateway that gave up, or no connection free in the pool', () async {
      for (final (status, error) in [
        (
          504,
          {'code': 'PGRST003', 'message': 'Timed out acquiring connection'},
        ),
        (503, {'message': 'Service Unavailable'}),
        (502, {'message': 'Bad Gateway'}),
      ]) {
        final strain = DatabaseStrain(onStrained: (_, _) {});
        final reads = await readsAnswering(status, error, strain: strain);
        await askThreeProducts(reads);
        expect(strain.strained, isTrue, reason: '$status');
      }
    });

    test('not a refusal, nor a function that fails on its own', () async {
      for (final (status, error) in [
        (400, {'code': 'P0001', 'message': 'no'}),
        (404, {'code': 'PGRST202', 'message': 'no such function'}),
        (500, {'code': 'XX000', 'message': 'internal error'}),
      ]) {
        final strain = DatabaseStrain(onStrained: (_, _) {});
        final reads = await readsAnswering(status, error, strain: strain);
        await askThreeProducts(reads);
        expect(strain.strained, isFalse, reason: '$status');
      }
    });

    test('no turn at the gate in time, and from then the gate lets fewer '
        'through', () async {
      final strain = DatabaseStrain(onStrained: (_, _) {});
      final reads = await readsAnswering(
        200,
        const {},
        strain: strain,
        gate: DatabaseGate(limit: 1, maxWait: const Duration(milliseconds: 20)),
        takes: const Duration(milliseconds: 150),
      );
      // Two pages at once are six reads for one place.
      await Future.wait([
        for (final sku in ['a', 'b'])
          reads.productPage(sku: sku).then<void>((_) {}, onError: (_) {}),
      ]);
      expect(strain.strained, isTrue);
    });

    test('a read without a strain to tell works as before', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        await utf8.decodeStream(request);
        request.response
          ..statusCode = 500
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'code': '57014'}));
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));
      final reads = SupabasePublicReads(
        StorefrontConfig(
          supabaseUrl: 'http://127.0.0.1:${server.port}',
          publishableKey: 'test',
        ),
      );
      await expectLater(
        reads.productPage(sku: 'a'),
        throwsA(
          isA<PublicReadException>().having(
            (error) => error.statusCode,
            'statusCode',
            500,
          ),
        ),
      );
    });
  });
}
