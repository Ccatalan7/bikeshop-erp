import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lo que está dibujado y no se lee entero. Sólo sirve con letras de verdad
/// (`loadRealFonts`): la de las pruebas es casi el doble de ancha.
List<String> cutTexts() => [
      for (final element in find.byType(RichText).evaluate())
        if (element.renderObject case final RenderParagraph text
            when text.hasSize && text.didExceedMaxLines)
          text.text.toPlainText(),
    ];
