import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_table_content.dart';

/// The «Tabla» block (2026-12-31): a row per line, its cells split by «|».
void main() {
  test('every row has as many cells as there are columns', () {
    final content = WebsiteTableContent.fromData(const {
      'title': ' Medidas ',
      'columns': [
        {'label': 'Dice'},
        {'label': 'En mm', 'image': ' https://cdn.example/a.webp '},
        'nada',
      ],
      'rows': '29 x 2.25 | 57-622\n\n  700 x 35C|37-622 | de más\nsola\r\n',
    });
    expect(content.title, 'Medidas');
    expect(content.isEmpty, isFalse);
    expect(content.rowNames, isFalse);
    expect(content.hasPhotos, isTrue);
    expect(content.columns.last.image, 'https://cdn.example/a.webp');
    expect(content.rows, [
      ['29 x 2.25', '57-622'],
      ['700 x 35C', '37-622'],
      ['sola', ''],
    ]);
  });

  test('without columns or rows there is no table', () {
    expect(WebsiteTableContent.fromData(const {}).isEmpty, isTrue);
    expect(
      WebsiteTableContent.fromData(const {
        'columns': [
          {'label': 'Una'},
        ],
        'rows': ' \n ',
      }).isEmpty,
      isTrue,
    );
  });

  test('its first column can name the rows', () {
    expect(
      WebsiteTableContent.fromData(const {
        'first_column': 'names',
        'columns': [
          {'label': ''},
          {'label': 'De auto'},
        ],
        'rows': 'Agujero | 8,5 mm',
      }).rowNames,
      isTrue,
    );
  });
}
