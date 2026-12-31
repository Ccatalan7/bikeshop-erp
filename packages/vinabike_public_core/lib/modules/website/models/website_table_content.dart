/// The «Tabla» block (2026-12-31, for the guide «Medidas de neumáticos»):
/// rows and columns, with a photo over a column when what is compared are
/// things. Written in the inspector a row per line, its cells split by «|»,
/// as the «Ruta» block writes its points.
library;

/// A column: its name and, when it is a thing (a valve, a brake), its
/// photo.
class WebsiteTableColumn {
  const WebsiteTableColumn({
    required this.index,
    required this.label,
    this.image = '',
    this.imageAlt = '',
  });

  /// Where it is stored in the block's list of columns.
  final int index;
  final String label;
  final String image;
  final String imageAlt;
}

/// What a «Tabla» block holds, ready to draw.
class WebsiteTableContent {
  const WebsiteTableContent({
    required this.title,
    required this.text,
    required this.columns,
    required this.rows,
    required this.caption,
    required this.rowNames,
  });

  factory WebsiteTableContent.fromData(Map<String, dynamic> data) {
    String read(Map<String, dynamic> map, String key) =>
        (map[key] ?? '').toString().trim();
    final columns = <WebsiteTableColumn>[
      if (data['columns'] case final List<Object?> raw)
        for (final (index, item) in raw.indexed)
          if (item is Map)
            WebsiteTableColumn(
              index: index,
              label: read(Map<String, dynamic>.from(item), 'label'),
              image: read(Map<String, dynamic>.from(item), 'image'),
              imageAlt: read(Map<String, dynamic>.from(item), 'image_alt'),
            ),
    ];
    return WebsiteTableContent(
      title: read(data, 'title'),
      text: read(data, 'text'),
      columns: columns,
      rows: parseRows(data['rows'], columns.length),
      caption: read(data, 'caption'),
      rowNames: read(data, 'first_column') == 'names',
    );
  }

  final String title;
  final String text;
  final List<WebsiteTableColumn> columns;

  /// Each row, as many cells as there are columns.
  final List<List<String>> rows;
  final String caption;

  /// Whether the first cell names its row («Para inflar»): on a phone it
  /// takes a line of its own over the row's other cells, so what is compared
  /// keeps its width.
  final bool rowNames;

  bool get isEmpty => columns.isEmpty || rows.isEmpty;

  /// Whether any column shows a photo.
  bool get hasPhotos => columns.any((column) => column.image.isNotEmpty);

  /// The rows [raw] writes, one per line, cells split by «|»: an empty line
  /// is skipped, a missing cell is empty and one past the last column is
  /// left out.
  static List<List<String>> parseRows(Object? raw, int columns) {
    if (columns <= 0) return const [];
    return [
      for (final line in (raw ?? '').toString().split('\n'))
        if (line.trim().isNotEmpty) _cells(line, columns),
    ];
  }

  static List<String> _cells(String line, int columns) {
    final cells = line.split('|').map((cell) => cell.trim()).toList();
    return [for (var i = 0; i < columns; i++) i < cells.length ? cells[i] : ''];
  }
}
