import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_document_sanitizer.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_normalization.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_public_visibility.dart';
import 'package:vinabike_public_core/modules/website/models/website_page_composition.dart';
import 'package:vinabike_public_core/modules/website/models/website_schedule.dart';

// R-42 (2026-12-09): a slide or a block with dates leaves the site on its
// own. December in Chile is UTC−3, so «mar 8 dic, 23:59» is 02:59 UTC of
// the 9th.
final _endOfRide = DateTime.utc(2026, 12, 9, 2, 59);
final _christmasStart = DateTime.utc(2026, 12, 14, 3);
final _christmasEnd = DateTime.utc(2026, 12, 25, 2, 59);

Map<String, dynamic> _slide(String title, [Map<String, String>? schedule]) => {
  'title': title,
  'imageUrl': 'https://example.test/$title.webp',
  'schedule': ?schedule,
};

Map<String, dynamic> _carousel(List<Map<String, dynamic>> slides) => {
  'id': 'carousel',
  'block_type': 'carousel',
  'is_visible': true,
  'order_index': 0,
  'block_data': {'slides': slides},
};

Map<String, dynamic> _text(String id, {Map<String, String>? schedule}) => {
  'id': id,
  'block_type': 'text',
  'is_visible': true,
  'order_index': 1,
  'block_data': {'content': id, 'schedule': ?schedule},
};

void main() {
  group('WebsiteSchedule', () {
    test('reads stored instants and a time written without its zone', () {
      final stored = WebsiteSchedule.parse({
        'from': '2026-12-14T03:00:00.000Z',
        'until': '2026-12-25T02:59:00.000Z',
      });
      expect(stored.from, _christmasStart);
      expect(stored.until, _christmasEnd);

      // Written by hand, «2026-12-08T23:59» is the shop's clock.
      final byHand = WebsiteSchedule.parse({'until': '2026-12-08T23:59'});
      expect(byHand.from, isNull);
      expect(byHand.until, _endOfRide);

      expect(WebsiteSchedule.parse({'until': 'mañana'}).isEmpty, isTrue);
      expect(WebsiteSchedule.parse('2026-12-08').isEmpty, isTrue);
      expect(WebsiteSchedule.parse(null), WebsiteSchedule.none);
    });

    test('is shown from its start until, not including, its end', () {
      final ride = WebsiteSchedule(until: _endOfRide);
      expect(
        ride.stateAt(_endOfRide.subtract(const Duration(minutes: 1))),
        WebsiteScheduleState.live,
      );
      expect(ride.stateAt(_endOfRide), WebsiteScheduleState.ended);
      expect(ride.showsAt(_endOfRide), isFalse);

      final christmas = WebsiteSchedule(
        from: _christmasStart,
        until: _christmasEnd,
      );
      expect(christmas.stateAt(_endOfRide), WebsiteScheduleState.upcoming);
      expect(christmas.stateAt(_christmasStart), WebsiteScheduleState.live);
      expect(christmas.stateAt(_christmasEnd), WebsiteScheduleState.ended);
      expect(WebsiteSchedule.none.stateAt(_endOfRide), WebsiteScheduleState.always);
    });

    test('says when it next changes, and nothing once both dates passed', () {
      final christmas = WebsiteSchedule(
        from: _christmasStart,
        until: _christmasEnd,
      );
      expect(christmas.nextChangeAfter(_endOfRide), _christmasStart);
      expect(christmas.nextChangeAfter(_christmasStart), _christmasEnd);
      expect(christmas.nextChangeAfter(_christmasEnd), isNull);
    });

    test('stores UTC instants and drops the key when there are no dates', () {
      expect(WebsiteSchedule(until: _endOfRide).toJson(), {
        'until': '2026-12-09T02:59:00.000Z',
      });
      expect(WebsiteSchedule.none.toJson(), isNull);
    });

    test('labels it on the shop\'s clock, whatever the device says', () {
      final now = DateTime.utc(2026, 12, 9, 11, 30);
      expect(
        websiteScheduleLabel(WebsiteSchedule(until: _endOfRide), now),
        'Terminó · mar 8 dic, 23:59',
      );
      expect(
        websiteScheduleLabel(
          WebsiteSchedule(from: _christmasStart, until: _christmasEnd),
          now,
        ),
        'Desde lun 14 dic, 00:00',
      );
      expect(
        websiteScheduleLabel(
          WebsiteSchedule(from: _christmasStart, until: _christmasEnd),
          _christmasStart,
        ),
        'Hasta jue 24 dic, 23:59',
      );
      expect(websiteScheduleLabel(WebsiteSchedule.none, now), isNull);
      expect(
        websiteScheduleLabel(
          WebsiteSchedule(from: _christmasEnd, until: _christmasStart),
          now,
        ),
        'Las fechas no se cruzan',
      );
      expect(
        websiteScheduleHiddenLabel(WebsiteSchedule(until: _endOfRide), now),
        'No se ve · terminó mar 8 dic, 23:59',
      );
      expect(
        websiteScheduleHiddenLabel(
          WebsiteSchedule(from: _christmasStart, until: _christmasEnd),
          now,
        ),
        'No se ve · desde lun 14 dic, 00:00',
      );
      expect(
        websiteScheduleHiddenLabel(WebsiteSchedule(until: _christmasEnd), now),
        isNull,
      );
      expect(websiteScheduleShortDay(_endOfRide, now: now), '8 dic');
      expect(
        websiteScheduleShortDay(DateTime.utc(2027, 1, 2, 3), now: now),
        '2 ene 2027',
      );
      // Another year names it.
      expect(
        websiteScheduleMoment(DateTime.utc(2027, 1, 2, 3), now: now),
        'sáb 2 ene 2027, 00:00',
      );
    });

    test('an instant written on the shop\'s clock', () {
      expect(websiteScheduleShopInstant(2026, 12, 8, 23, 59), _endOfRide);
      // Winter: Chile is UTC−4 in July.
      expect(
        websiteScheduleShopInstant(2026, 7, 1, 0, 0),
        DateTime.utc(2026, 7, 1, 4),
      );
    });
  });

  group('the site with dates', () {
    final afterRide = DateTime.utc(2026, 12, 9, 11);
    final rows = [
      _carousel([
        _slide('En bici a Lo Vásquez', {'until': '2026-12-09T02:59:00Z'}),
        _slide('Bicicletas para niños'),
        _slide('Navidad', {
          'from': '2026-12-14T03:00:00Z',
          'until': '2026-12-25T02:59:00Z',
        }),
      ]),
      _text('ended', schedule: {'until': '2026-12-09T02:59:00Z'}),
      _text('always'),
    ];

    test('public and preview leave out what is out of its dates', () {
      for (final mode in [
        WebsitePageCompositionMode.public,
        WebsitePageCompositionMode.preview,
      ]) {
        final composition = WebsitePageComposition.project(
          blocks: rows,
          mode: mode,
          breakpoint: 'desktop',
          now: afterRide,
        );
        expect([for (final b in composition.blocks) b.id], [
          'carousel',
          'always',
        ]);
        final slides = composition.blocks.first.blockData['slides'] as List;
        expect([for (final s in slides) (s as Map)['title']], [
          'Bicicletas para niños',
        ]);
      }
    });

    test('edit keeps every block and slide, so they can be changed', () {
      final composition = WebsitePageComposition.project(
        blocks: rows,
        mode: WebsitePageCompositionMode.edit,
        breakpoint: 'desktop',
        now: afterRide,
      );
      expect(composition.blocks, hasLength(3));
      expect(composition.blocks.first.blockData['slides'], hasLength(3));
    });

    test('the dates were still on the night of the ride', () {
      final night = DateTime.utc(2026, 12, 8, 3);
      final composition = WebsitePageComposition.project(
        blocks: rows,
        mode: WebsitePageCompositionMode.public,
        breakpoint: 'mobile',
        now: night,
      );
      expect(composition.blocks.first.blockData['slides'], hasLength(2));
      expect([for (final b in composition.blocks) b.id], [
        'carousel',
        'ended',
        'always',
      ]);
    });

    test('a carousel whose every slide is out of its dates is not shown', () {
      final allEnded = _carousel([
        _slide('En bici a Lo Vásquez', {'until': '2026-12-09T02:59:00Z'}),
      ]);
      expect(
        isWebsiteBlockVisibleAtPublicBreakpoint(
          allEnded,
          'desktop',
          now: afterRide,
        ),
        isFalse,
      );
      expect(
        isWebsiteBlockVisibleOnAnyPublicBreakpoint(allEnded, now: afterRide),
        isFalse,
      );
      expect(
        WebsitePageComposition.projectPubliclyReachableBlocks([
          allEnded,
        ], now: afterRide),
        isEmpty,
      );
    });

    test('the next change across blocks and slides', () {
      expect(websiteBlocksNextScheduleChange(rows, afterRide), _christmasStart);
      expect(
        websiteBlocksNextScheduleChange(rows, DateTime.utc(2026, 12, 8, 3)),
        _endOfRide,
      );
      expect(
        websiteBlocksNextScheduleChange(rows, DateTime.utc(2027, 1, 1)),
        isNull,
      );
    });
  });

  test('the dates survive saving and reading the page back', () {
    final block = {
      ..._carousel([
        _slide('En bici a Lo Vásquez', {'until': '2026-12-09T02:59:00.000Z'}),
      ]),
      'block_data': {
        'schedule': {'from': '2026-12-01T03:00:00.000Z'},
        'slides': [
          _slide('En bici a Lo Vásquez', {'until': '2026-12-09T02:59:00.000Z'}),
        ],
      },
    };
    for (final kept in [
      sanitizeWebsiteBlockForPersistence(block),
      normalizeWebsiteBlockRows([block]).single,
    ]) {
      final data = kept['block_data'] as Map;
      expect(WebsiteSchedule.of(data).from, DateTime.utc(2026, 12, 1, 3));
      final slide = (data['slides'] as List).single as Map;
      expect(WebsiteSchedule.of(slide).until, _endOfRide);
    }
  });
}
