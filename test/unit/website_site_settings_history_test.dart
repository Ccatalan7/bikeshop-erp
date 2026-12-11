import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/providers/website_edit_mode_provider.dart';
import 'package:vinabike_public_core/modules/website/models/website_catalog_presentation.dart';

WebsiteEditModeProvider _editor({Map<String, dynamic> saved = const {}}) {
  final provider = WebsiteEditModeProvider()
    ..enterEditMode(
      [
        {
          'id': 'texto',
          'block_type': 'text',
          'sort_order': 0,
          'is_visible': true,
          'block_data': <String, dynamic>{'text': 'Hola'},
        },
      ],
      Map<String, dynamic>.of(saved),
    );
  addTearDown(provider.dispose);
  return provider;
}

void main() {
  test('the header, the footer and the theme are undone as the page is', () {
    final editor = _editor(saved: {'header_height': '60'});
    expect(editor.canUndo, isFalse);

    editor.updateHeaderSettings({'header_height': '90'});
    expect(editor.canUndo, isTrue);
    editor.updateFooterSettings({'footer_logo_height': '80'});
    editor.updateThemeSetting('theme_body_size', '18');

    editor.undo();
    expect(editor.getEffectiveThemeSetting('theme_body_size', ''), '');
    expect(editor.getEffectiveFooterSetting('footer_logo_height', ''), '80');
    editor.undo();
    expect(editor.getEffectiveFooterSetting('footer_logo_height', ''), '');
    expect(editor.getEffectiveHeaderSetting('header_height', ''), '90');
    editor.undo();
    expect(editor.getEffectiveHeaderSetting('header_height', ''), '60');
    expect(editor.pendingHeaderSettings, isEmpty);
    expect(editor.pendingFooterSettings, isEmpty);
    expect(editor.pendingThemeSettings, isEmpty);
    expect(editor.hasHeaderChanges, isFalse);
    expect(editor.hasFooterChanges, isFalse);
    expect(editor.hasThemeChanges, isFalse);
    expect(editor.canUndo, isFalse);

    editor
      ..redo()
      ..redo()
      ..redo();
    expect(editor.getEffectiveHeaderSetting('header_height', ''), '90');
    expect(editor.getEffectiveFooterSetting('footer_logo_height', ''), '80');
    expect(editor.getEffectiveThemeSetting('theme_body_size', ''), '18');
    expect(editor.hasHeaderChanges, isTrue);
  });

  test('undoing a change of the page leaves the header, and the other way', () {
    final editor = _editor();
    editor.updateHeaderSettings({'header_height': '90'});
    editor.updateBlockData('texto', 'text', 'Chao');

    editor.undo();
    expect(editor.getBlockData('texto')['text'], 'Hola');
    expect(editor.getEffectiveHeaderSetting('header_height', ''), '90');
    editor.undo();
    expect(editor.getEffectiveHeaderSetting('header_height', ''), '');
    editor.redo();
    editor.redo();
    expect(editor.getBlockData('texto')['text'], 'Chao');
    expect(editor.getEffectiveHeaderSetting('header_height', ''), '90');
  });

  test('a drag or a word being typed is one step', () {
    final editor = _editor();
    for (final value in ['61', '62', '70', '88']) {
      editor.updateHeaderSettings({'header_height': value});
    }
    editor.undo();
    expect(editor.getEffectiveHeaderSetting('header_height', ''), '');
    expect(editor.canUndo, isFalse);
  });

  test('a change of one setting leaves the rest of the pending ones', () {
    final editor = _editor();
    editor.updateHeaderSettings({'header_height': '90'});
    editor.updateHeaderSettings({'store_name': 'Viñabike'});
    expect(editor.pendingHeaderSettings, {
      'header_height': '90',
      'store_name': 'Viñabike',
    });
  });

  test('what is already so is not a step', () {
    final editor = _editor(saved: {'header_style': 'sticky'});
    editor.updateHeaderSettings({'header_style': 'sticky'});
    expect(editor.canUndo, isFalse);
  });

  test('saved, undoing does not take back what was saved', () {
    final editor = _editor(saved: {'header_height': '60'});
    editor.updateHeaderSettings({'header_height': '90'});
    editor.acknowledgeSavedBlocks(
      attemptedBlocks: editor.blocks,
      freshBlocks: editor.blocks,
    );
    editor.acknowledgeSavedHeaderSettings({'header_height': '90'});
    expect(editor.canUndo, isFalse);
    expect(editor.getEffectiveHeaderSetting('header_height', ''), '90');
    editor.updateHeaderSettings({'header_height': '100'});
    editor.undo();
    expect(editor.getEffectiveHeaderSetting('header_height', ''), '90');
  });

  group('a page of the catalog', () {
    final saved =
        WebsiteCatalogPresentation.catalogRoot(WebsiteCatalogRoot.services)
            .copyWith(layout: WebsiteCatalogLayout.priceList, heroTitle: 'A');
    String title(WebsiteEditModeProvider editor) =>
        editor.effectiveCatalogPresentation(saved).heroTitle;

    test('is undone and redone as the page is', () {
      final editor = _editor();
      editor.updateBlockData('texto', 'text', 'Chao');
      editor.stageCatalogPresentation(
        saved.copyWith(heroTitle: 'B'),
        saved: saved,
      );
      expect(title(editor), 'B');

      editor.undo();
      expect(title(editor), 'A');
      expect(editor.hasCatalogPresentationChanges, isFalse);
      expect(editor.getBlockData('texto')['text'], 'Chao');
      editor.undo();
      expect(editor.getBlockData('texto')['text'], 'Hola');
      expect(editor.canUndo, isFalse);

      editor
        ..redo()
        ..redo();
      expect(title(editor), 'B');
      expect(editor.getBlockData('texto')['text'], 'Chao');
      expect(editor.hasCatalogPresentationChanges, isTrue);
    });

    test('is undone where no other page was opened before', () {
      final editor = WebsiteEditModeProvider();
      addTearDown(editor.dispose);
      editor.stageCatalogPresentation(
        saved.copyWith(heroTitle: 'B'),
        saved: saved,
      );
      expect(editor.canUndo, isTrue);
      editor.undo();
      expect(title(editor), 'A');
      expect(editor.canUndo, isFalse);
      expect(editor.hasUnsavedChanges, isFalse);
    });

    test('typed in one go is one step', () {
      final editor = _editor();
      for (final text in ['B', 'Bi', 'Bic', 'Bici']) {
        editor.stageCatalogPresentation(
          saved.copyWith(heroTitle: text),
          saved: saved,
        );
      }
      expect(title(editor), 'Bici');
      editor.undo();
      expect(title(editor), 'A');
      expect(editor.canUndo, isFalse);
    });

    test('is taken back over what was saved of it', () {
      final editor = _editor();
      final next = saved.copyWith(heroTitle: 'B');
      editor.stageCatalogPresentation(next, saved: saved);
      editor.acknowledgeSavedCatalogPresentations({saved.ownerId: next});
      expect(editor.hasCatalogPresentationChanges, isFalse);

      editor.undo();
      // The registry holds B; A is what would be saved now.
      expect(editor.effectiveCatalogPresentation(next).heroTitle, 'A');
      expect(editor.hasCatalogPresentationChanges, isTrue);
      editor.redo();
      expect(editor.effectiveCatalogPresentation(next).heroTitle, 'B');
      expect(editor.hasCatalogPresentationChanges, isFalse);
    });

    test('written back by hand leaves nothing to save nor undo of it', () {
      final editor = _editor();
      editor.stageCatalogPresentation(saved, saved: saved);
      expect(editor.canUndo, isFalse);
    });
  });
}
