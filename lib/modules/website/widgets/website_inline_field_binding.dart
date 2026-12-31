import 'package:vinabike_public_core/modules/website/models/website_block_content_scale.dart';
import 'package:vinabike_public_core/modules/website/models/website_block_measure.dart';
import 'package:vinabike_public_core/modules/website/models/website_collage.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_public_core/modules/website/models/website_ribbon.dart';
import 'package:vinabike_public_core/modules/website/models/website_text_style.dart';

import '../models/website_action.dart';
import '../models/website_block_capabilities.dart';
import '../models/website_block_definition.dart';
import '../models/website_block_geometry.dart';
import '../models/website_block_registry.dart';
import '../models/website_block_surface_style.dart';
import '../models/website_block_type.dart';
import '../models/website_page_composition.dart';
import '../models/website_responsive_authoring.dart';
import '../models/website_responsive_projection.dart';
import '../providers/website_edit_mode_provider.dart';
import 'website_block_content_presenters.dart';

/// How an inline control writes the fields of one block: the schema field
/// behind a slot's keys, the transaction's properties (canonical key,
/// responsive policy, companions), the target the provider leases and the
/// value the slot shows.
///
/// One owner for every surface that edits a block where it is drawn: the
/// Flutter canvas's text, image and action slots and the texts and buttons
/// and photos of the editor's «Vista HTML».
class WebsiteInlineFieldBinding {
  const WebsiteInlineFieldBinding({
    required this.provider,
    required this.blockId,
    required this.blockType,
  });

  final WebsiteEditModeProvider provider;
  final String blockId;
  final String blockType;

  /// The registered type of the block, or `null` for one the registry does
  /// not know.
  WebsiteBlockType? get registeredType {
    final normalized = blockType.trim().toLowerCase();
    for (final type in WebsiteBlockType.values) {
      if (type.name.toLowerCase() == normalized) return type;
    }
    return null;
  }

  /// The names the block's panel gives its fields, for the page to name
  /// what is under the pointer: `title`, and `slides.title` for a field of
  /// a list's items.
  Map<String, String> get fieldNames {
    final type = registeredType;
    if (type == null) return const {};
    final names = <String, String>{};
    for (final field in WebsiteBlockRegistry.definitionFor(type).fields) {
      names[field.key] = field.label;
      for (final item in field.itemFields) {
        names['${field.key}.${item.key}'] = item.label;
      }
    }
    return names;
  }

  /// The letters of the block's texts that have some of their own, each by
  /// the name the page has the text under (`data-edit-text`).
  Map<String, Object?> get letters {
    final type = registeredType;
    if (type == null) return const {};
    final found = <String, Object?>{};
    void of(WebsiteBlockFieldSchema field, Object? data, [String at = '']) {
      if (!field.supportsFormatting || data is! Map) return;
      final letters = data[field.resolvedFormattingKey];
      if (letters is Map && letters.isNotEmpty) {
        found['${field.key}$at'] = letters;
      }
    }

    final data = _data;
    for (final field in WebsiteBlockRegistry.definitionFor(type).fields) {
      of(field, data);
      if (field.itemFields.isEmpty) continue;
      for (final key in [field.key, ...field.migrationAliases]) {
        final items = data[key];
        if (items is! List) continue;
        for (final (index, item) in items.indexed) {
          for (final text in field.itemFields) {
            of(text, item, '@$key#$index');
          }
        }
        break;
      }
    }
    return found;
  }

  /// Where a field of [item] (or of the block itself) is, as the panel
  /// names it: the item's name and number in its list, then the field's
  /// ([field] when given, else its schema's label).
  List<String> pathOf(
    WebsiteInlineRepeaterTarget? item,
    List<String> keys, {
    String? field,
  }) {
    final name = field ?? schemaFieldFor(item, keys)?.label ?? 'Texto';
    final type = registeredType;
    if (item == null || type == null) return [name];
    String? itemName;
    for (final key in item.collectionKeys) {
      final list = WebsiteBlockRegistry.fieldForPath(type, key);
      itemName = list?.itemLabel;
      if (itemName != null) break;
    }
    return ['${itemName ?? 'Elemento'} ${item.itemIndex + 1}', name];
  }

  /// The node a write lands on: the block's own data, or one item of a
  /// collection.
  WebsiteInlineManipulationOwner ownerFor(WebsiteInlineRepeaterTarget? target) {
    if (target == null) return const WebsiteInlineBlockOwner();
    return WebsiteInlineRepeaterOwner(
      collectionKeys: target.collectionKeys,
      itemIndex: target.itemIndex,
      identityKey: target.identityKey,
      identityValue: target.identityValue,
    );
  }

  /// The schema field one of [keys] names, at the block's root or in one of
  /// [target]'s collections.
  WebsiteBlockFieldSchema? schemaFieldFor(
    WebsiteInlineRepeaterTarget? target,
    List<String> keys,
  ) {
    final type = registeredType;
    if (type == null) return null;
    if (target == null) {
      for (final key in keys) {
        final field = WebsiteBlockRegistry.fieldForPath(type, key);
        if (field != null) return field;
      }
      return null;
    }
    for (final collectionKey in target.collectionKeys) {
      for (final key in keys) {
        final field = WebsiteBlockRegistry.fieldForPath(
          type,
          '$collectionKey.$key',
        );
        if (field != null) return field;
      }
    }
    return null;
  }

  /// The transaction property for [keys]: the schema's canonical key and
  /// responsive policy (or [policyKeys]' for a companion such as a text's
  /// formatting), with the other keys and the schema's aliases written
  /// alongside while the scope is shared.
  WebsiteInlineManipulationProperty? propertyFor(
    WebsiteInlineRepeaterTarget? target,
    List<String> keys, {
    List<String> policyKeys = const <String>[],
    bool mayLackSchema = false,
  }) {
    if (keys.isEmpty) return null;
    final policySource = policyKeys.isEmpty ? keys : policyKeys;
    final field = schemaFieldFor(target, policySource);
    assert(
      registeredType == null || field != null || mayLackSchema,
      'Inline transaction for "${keys.first}" has no schema field on '
      '$blockType.',
    );
    final canonical =
        policyKeys.isEmpty && field != null ? field.key : keys.first;
    final companions = <String>{
      ...keys,
      if (policyKeys.isEmpty && field != null) ...field.migrationAliases,
    }..remove(canonical);
    return WebsiteInlineManipulationProperty(
      canonicalKey: canonical,
      policy:
          field?.responsivePolicy ?? WebsiteResponsivePropertyPolicy.sharedOnly,
      sharedCompanionKeys: companions,
    );
  }

  /// The fields one of the block's buttons writes (of [item], for one in a
  /// list): label, destination and look and, for the block's primary
  /// action, its `actions` mirror ([actionsKey]), as one step of the
  /// history (`WebsiteInlineActionFields.changes`).
  WebsiteInlineActionFields actionFields(
    WebsiteInlineRepeaterTarget? item, {
    required List<String> labelKeys,
    required List<String> hrefKeys,
    List<String> variantKeys = const <String>[],
    List<String> sizeKeys = const <String>[],
    String? lookKey,
    String? actionsKey,
  }) {
    return WebsiteInlineActionFields._(
      label: propertyFor(item, labelKeys),
      href: propertyFor(item, hrefKeys),
      variant: propertyFor(item, variantKeys, mayLackSchema: true),
      size: propertyFor(item, sizeKeys, mayLackSchema: true),
      look: lookKey == null
          ? null
          : propertyFor(item, <String>[lookKey], mayLackSchema: true),
      actions: actionsKey == null
          ? null
          : propertyFor(item, <String>[actionsKey], mayLackSchema: true),
      actionsKey: actionsKey,
    );
  }

  /// Starts editing one of the block's buttons where the page draws it (the
  /// editor's «Vista HTML»): [spec]'s, of the item stored at [index] for a
  /// button of a list, guarded from now as the canvas's action slot guards
  /// its card. `null` for a block not drawn yet or not picked, a button of
  /// another block type ([WebsiteButtonFields.block]: a hero and a call to
  /// action keep their labels under the same key, and only the latter
  /// mirrors its `actions`), or one whose fields the block's schema does
  /// not have.
  WebsiteInlineButtonWrite? beginButton(WebsiteButtonFields spec, int index) {
    if (registeredType != spec.block) return null;
    final item = _buttonItem(spec, index);
    final fields = actionFields(
      item,
      labelKeys: spec.label,
      hrefKeys: spec.href,
      variantKeys: spec.variant,
      sizeKeys: spec.size,
      lookKey: spec.lookKey,
      actionsKey: spec.actionsKey,
    );
    final value = _buttonValue(spec, item);
    final lease = captureLease(targetFor(item, fields.properties));
    if (value == null || lease == null || fields.changes(value, null) == null) {
      return null;
    }
    return WebsiteInlineButtonWrite._(
      provider,
      fields,
      lease,
      value,
      // Under the destination, what an empty one does: the block's own
      // rule, as its schema says it.
      destinationHelp: schemaFieldFor(item, spec.href)?.helpText,
      owner: () => _storedOwner(item),
    );
  }

  /// Starts replacing one of the block's photos where the page draws it
  /// (the editor's «Vista HTML»): [spec]'s, of the item stored at [index]
  /// for a photo of a list, guarded from now as the canvas's media slot
  /// guards its picker. `null` for a block not drawn yet or not picked, a
  /// photo of another block type ([WebsiteImageFields.block]), an item that
  /// is not there, or a photo the block's schema does not have.
  WebsiteInlineImageWrite? beginImage(WebsiteImageFields spec, int index) {
    if (registeredType != spec.block) return null;
    final item = spec.collection.isEmpty
        ? null
        : WebsiteInlineRepeaterTarget(
            collectionKeys: spec.collection,
            itemIndex: index,
          );
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (schemaFieldFor(item, spec.keys) == null || viewport == null) {
      return null;
    }
    final property = propertyFor(item, spec.keys);
    final url = textValue(item, spec.keys, viewport);
    final target = property == null ? null : targetFor(item, [property]);
    final lease = captureLease(target);
    if (property == null || url == null || target == null || lease == null) {
      return null;
    }
    return WebsiteInlineImageWrite._(
      provider,
      property.canonicalKey,
      target,
      lease,
      url.trim(),
    );
  }

  /// The photo of [spec] (of the item stored at [index]) as the page works
  /// it in its session: its address, its description where its schema
  /// keeps one, and whether its framing is the operator's to move. `null`
  /// as [beginImage] is.
  WebsiteInlinePhoto? photo(WebsiteImageFields spec, int index) {
    final at = _photoField(spec, index);
    if (at == null) return null;
    final url = textValue(at.item, spec.keys, at.viewport);
    if (url == null) return null;
    return WebsiteInlinePhoto(
      url: url.trim(),
      alt: at.field.supportsAltText
          ? (textValue(at.item, [at.field.altTextKey], at.viewport) ?? '')
              .trim()
          : null,
      framed: at.field.hasFocalPointControl,
      label: at.field.label.trim().isEmpty ? 'Foto' : at.field.label.trim(),
    );
  }

  ({
    WebsiteInlineRepeaterTarget? item,
    WebsiteBlockFieldSchema field,
    WebsiteViewport viewport,
  })? _photoField(WebsiteImageFields spec, int index) {
    if (registeredType != spec.block) return null;
    final item = spec.collection.isEmpty
        ? null
        : WebsiteInlineRepeaterTarget(
            collectionKeys: spec.collection,
            itemIndex: index,
          );
    final viewport = provider.renderedBlockViewportFor(blockId);
    final field = schemaFieldFor(item, spec.keys);
    if (field == null || viewport == null) return null;
    return (item: item, field: field, viewport: viewport);
  }

  /// Writes the framing the page dragged the photo to, as the panel's
  /// «Encuadre» does: its focal point ([x], [y], fractions of the photo,
  /// to a thousandth) for the band the block is drawn in, both axes one
  /// step of the history. Rejected for a photo whose framing is not the
  /// operator's.
  WebsiteInlineMutationResult commitImageFocal(
    WebsiteImageFields spec,
    int index,
    double x,
    double y,
  ) {
    final at = _photoField(spec, index);
    if (at == null ||
        !at.field.hasFocalPointControl ||
        !x.isFinite ||
        !y.isFinite) {
      return WebsiteInlineMutationResult.rejected;
    }
    final keys = [at.field.focalPointXKey, at.field.focalPointYKey];
    final lease = captureLease(targetFor(at.item, [
      for (final key in keys)
        WebsiteInlineManipulationProperty(
          canonicalKey: key,
          policy: WebsiteResponsivePropertyPolicy.perViewportGeometry,
        ),
    ]));
    if (lease == null) return WebsiteInlineMutationResult.rejected;
    double axis(double value) => (value.clamp(0.0, 1.0) * 1000).round() / 1000;
    return provider.commitInlineMutation(lease, {
      keys[0]: axis(x),
      keys[1]: axis(y),
    });
  }

  /// Writes the photo's description (its `alt`, the same in every band) as
  /// one step of the history. Rejected for a photo whose schema keeps none.
  WebsiteInlineMutationResult commitImageAlt(
    WebsiteImageFields spec,
    int index,
    String text,
  ) {
    final at = _photoField(spec, index);
    if (at == null || !at.field.supportsAltText) {
      return WebsiteInlineMutationResult.rejected;
    }
    final key = at.field.altTextKey;
    final value = text.trim();
    if ((textValue(at.item, [key], at.viewport) ?? '').trim() == value) {
      return WebsiteInlineMutationResult.unchanged;
    }
    final lease = captureLease(targetFor(at.item, [
      WebsiteInlineManipulationProperty(
        canonicalKey: key,
        policy: WebsiteResponsivePropertyPolicy.sharedOnly,
      ),
    ]));
    if (lease == null) return WebsiteInlineMutationResult.rejected;
    return provider.commitInlineMutation(lease, {key: value});
  }

  /// The item a button of [fields] belongs to: the one stored at [index]
  /// of its list, or none for a button of the block itself.
  WebsiteInlineRepeaterTarget? _buttonItem(
    WebsiteButtonFields fields,
    int index,
  ) =>
      fields.collection.isEmpty
          ? null
          : WebsiteInlineRepeaterTarget(
              collectionKeys: fields.collection,
              itemIndex: index,
            );

  /// The button of [fields] (of [item]) as the draft holds it for the band
  /// the block is drawn in ([WebsiteButtonFields.storedIn]), or `null` when
  /// the block, the item or the band is not there.
  WebsiteActionValue? _buttonValue(
    WebsiteButtonFields fields,
    WebsiteInlineRepeaterTarget? item,
  ) {
    final viewport = provider.renderedBlockViewportFor(blockId);
    final node = viewport == null ? null : _node(item, viewport);
    if (node == null) return null;
    return fields.storedIn(<String, dynamic>{
      for (final MapEntry(:key, :value) in node.entries) key.toString(): value,
    });
  }

  /// The block's data, or [item]'s as stored: what a primary action's
  /// `actions` mirror is merged into.
  Map<dynamic, dynamic>? _storedOwner(WebsiteInlineRepeaterTarget? item) {
    final raw = provider.getBlock(blockId)?['block_data'];
    if (raw is! Map) return null;
    if (item == null) return raw;
    for (final key in item.collectionKeys) {
      if (!raw.containsKey(key)) continue;
      final stored = raw[key];
      final index = item.itemIndex;
      if (stored is! List || index < 0 || index >= stored.length) return null;
      final entry = stored[index];
      return entry is Map ? entry : null;
    }
    return null;
  }

  /// The target the provider leases: the block in the band it is drawn in
  /// (`renderedBlockViewportFor`), or `null` before it has been drawn.
  WebsiteInlineManipulationTarget? targetFor(
    WebsiteInlineRepeaterTarget? target,
    List<WebsiteInlineManipulationProperty> properties, {
    bool requiresSelection = true,
  }) {
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (viewport == null || properties.isEmpty) return null;
    return WebsiteInlineManipulationTarget(
      blockId: blockId,
      owner: ownerFor(target),
      viewport: viewport,
      properties: properties,
      requiresSelection: requiresSelection,
    );
  }

  /// A one-shot guard for a discrete write to [target].
  WebsiteInlineManipulationLease? captureLease(
    WebsiteInlineManipulationTarget? target,
  ) {
    return target == null ? null : provider.captureInlineMutationLease(target);
  }

  /// The text the field of [keys] holds as the block is drawn in [viewport]
  /// (its copy for that band, where it has one), or `null` when the block,
  /// the item or the field is not there.
  String? textValue(
    WebsiteInlineRepeaterTarget? target,
    List<String> keys,
    WebsiteViewport viewport,
  ) {
    final node = _node(target, viewport);
    if (node == null) return null;
    for (final key in keys) {
      if (node.containsKey(key)) return node[key]?.toString() ?? '';
    }
    return '';
  }

  /// What [key] holds as the block is drawn in [viewport].
  Object? _value(
    WebsiteInlineRepeaterTarget? target,
    String key,
    WebsiteViewport viewport,
  ) =>
      _node(target, viewport)?[key];

  /// The block's data (or [target]'s item) as it is drawn in [viewport].
  Map<dynamic, dynamic>? _node(
    WebsiteInlineRepeaterTarget? target,
    WebsiteViewport viewport,
  ) {
    final type = registeredType;
    final block = provider.getBlock(blockId);
    final raw = block?['block_data'];
    if (type == null || raw is! Map) return null;
    final data = WebsiteResponsiveBlockProjection.project(
      type: type,
      data: Map<String, dynamic>.from(raw)..remove('visibility'),
      viewport: viewport,
    );
    Map<dynamic, dynamic>? node = data;
    if (target != null) {
      // The item is addressed where it is stored, as the lease writes it;
      // the band's projection may have left out what is not an item.
      Object? stored;
      Object? projected;
      for (final key in target.collectionKeys) {
        if (raw.containsKey(key)) {
          stored = raw[key];
          projected = data[key];
          break;
        }
      }
      final index = target.itemIndex;
      if (stored is! List ||
          projected is! List ||
          index < 0 ||
          index >= stored.length ||
          stored[index] is! Map) {
        return null;
      }
      final at = projected.length == stored.length
          ? index
          : stored.take(index).whereType<Map>().length;
      final item = at < projected.length ? projected[at] : null;
      node = item is Map ? item : null;
    }
    return node;
  }

  /// How the block's height is authored: exactly, as a minimum, or not at
  /// all (its content owns it).
  WebsitePageBlockHeightBehavior get heightBehavior {
    final type = registeredType;
    return type == null
        ? WebsitePageBlockHeightBehavior.intrinsic
        : WebsiteBlockCapabilityRegistry.profileFor(type).heightBehavior;
  }

  /// The heights the block's handle may set, by its type.
  ///
  /// A minimum's top is well past any content (2026-12-10): at 800 (900 for
  /// products) a block whose content was taller —a product grid of 1.667 px,
  /// a gallery of 1.055, testimonials of 887 at 1.440— could not be made
  /// taller at all, and its handle moved nothing.
  ({double min, double max}) get heightRange => (
        min: switch (blockType) {
          'hero' || 'carousel' => 200,
          'canvas' => 100,
          'products' => 250,
          'services' || 'features' => 150,
          'testimonials' || 'gallery' => 200,
          _ => 100,
        },
        max: switch (blockType) {
          'hero' || 'carousel' || 'canvas' => 1600,
          _ => 3000,
        },
      );

  /// The block's height transaction, leased now for one drag of its handle;
  /// `null` for a block whose content owns its height, one not drawn yet or
  /// not picked.
  WebsiteInlineManipulationLease? beginHeight() {
    if (heightBehavior == WebsitePageBlockHeightBehavior.intrinsic) {
      return null;
    }
    final target = targetFor(null, [
      WebsiteInlineManipulationProperty.fromSchema(
        WebsiteBlockMetaFields.blockHeight,
      ),
      if (_wordsGoWithHeight)
        WebsiteInlineManipulationProperty.fromSchema(
          WebsiteBlockMetaFields.contentScale,
        ),
    ]);
    return target == null ? null : provider.beginInlineManipulation(target);
  }

  bool get _wordsGoWithHeight =>
      WebsiteBlockContentScale.goesWithHeight(registeredType);

  /// Writes [height] (`null`: back to the content's own) with [lease], as
  /// one step of the history, and the size of the [words] that grow with it
  /// (`WebsiteBlockContentScale.goesWithHeight`; a height taken off takes it
  /// off too); `false` when the draft changed under it.
  bool commitHeight(
    WebsiteInlineManipulationLease lease,
    double? height, {
    double? words,
  }) {
    final range = scaleRange;
    final written = provider.commitInlineManipulation(lease, {
      WebsiteBlockMetaFields.blockHeight.key: height,
      if (_wordsGoWithHeight && (height == null || words != null))
        WebsiteBlockMetaFields.contentScale.key: words == null
            ? null
            : (words.clamp(range.min, range.max) * 100).round() / 100,
    });
    if (!written) provider.cancelInlineManipulation(lease);
    return written;
  }

  /// Whether the block's content has a size of its own
  /// (`WebsiteBlockContentScale`): its bottom edge then enlarges what it
  /// shows —logos, tiles, photos, the map— instead of adding space.
  bool get scalesContent =>
      WebsiteBlockContentScale.appliesTo(registeredType, _data);

  /// The limits of that size.
  ({double min, double max}) get scaleRange =>
      WebsiteBlockContentScale.rangeFor(registeredType, _data);

  /// The size of the block's content where it is drawn and the scope a drag
  /// of its edge writes; `null` for a block without one, or not drawn yet.
  ({double value, WebsiteWriteScope scope})? get scaleState {
    final viewport = provider.renderedBlockViewportFor(blockId);
    final scope = _scopeOf(WebsiteBlockMetaFields.contentScale);
    if (!scalesContent || viewport == null || scope == null) return null;
    final layout = WebsiteResponsiveBlockProjection.projectMeta(
      data: _data,
      viewport: viewport,
    );
    return (
      value: WebsiteBlockContentScale.resolve(registeredType, layout),
      scope: scope,
    );
  }

  /// The content size's transaction, leased now for one drag of the block's
  /// edge; `null` for a block without one, one not drawn yet or not picked.
  WebsiteInlineManipulationLease? beginScale() {
    if (!scalesContent) return null;
    final target = targetFor(null, [
      WebsiteInlineManipulationProperty.fromSchema(
        WebsiteBlockMetaFields.contentScale,
      ),
    ]);
    return target == null ? null : provider.beginInlineManipulation(target);
  }

  /// Writes [scale] (`null`: the value is taken off, back to the design's
  /// own size or to every size's) with [lease], inside the family's limits
  /// and to two decimals, as one step of the history; `false` when the
  /// draft changed under it.
  bool commitScale(WebsiteInlineManipulationLease lease, double? scale) {
    final range = scaleRange;
    final value = scale == null
        ? null
        : (scale.clamp(range.min, range.max) * 100).round() / 100;
    final written = provider.commitInlineManipulation(lease, {
      WebsiteBlockMetaFields.contentScale.key: value,
    });
    if (!written) provider.cancelInlineManipulation(lease);
    return written;
  }

  /// The block's data as the draft holds it.
  Map<String, dynamic> get _data {
    final raw = provider.getBlock(blockId)?['block_data'];
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  /// A plain field of the block (or of [item]) as the panel shows it where
  /// the block is drawn: its schema, its value there (the schema's default
  /// when unset) and the scope a write takes; `null` when the schema has no
  /// such field or the block is not drawn yet. The page's «Fondo» and
  /// «Posición» read and write the panel's own fields through it (stage 4,
  /// 2026-12-10).
  ({WebsiteBlockFieldSchema field, Object? value, WebsiteWriteScope scope})?
      fieldState(String key, {WebsiteInlineRepeaterTarget? item}) {
    final field = schemaFieldFor(item, [key]);
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (field == null || viewport == null) return null;
    final node = _node(item, viewport);
    if (node == null || !field.appliesTo(Map.from(node))) return null;
    final scope = item == null
        ? _scopeOf(field)
        : provider.fieldWriteScope(
            blockId: blockId,
            propertyKey: field.key,
            policy: field.responsivePolicy,
            viewport: viewport,
          );
    if (scope == null) return null;
    final value = node.containsKey(field.key)
        ? node[field.key]
        : field.migrationAliases
            .where(node.containsKey)
            .map((alias) => node[alias])
            .firstOrNull;
    return (field: field, value: value ?? field.defaultValue, scope: scope);
  }

  /// Writes [values] (a field's key to its value) into the block, or into
  /// [item], as one step of the history, each by its schema's policy. A
  /// choice must be one of its options and a number inside its range,
  /// snapped to its step, as the panel's control would write it; anything
  /// else is rejected and nothing is written.
  WebsiteInlineMutationResult commitFields(
    Map<String, Object?> values, {
    WebsiteInlineRepeaterTarget? item,
  }) {
    if (values.isEmpty) return WebsiteInlineMutationResult.rejected;
    final written = <String, Object?>{};
    final properties = <WebsiteInlineManipulationProperty>[];
    for (final MapEntry(:key, :value) in values.entries) {
      final field = schemaFieldFor(item, [key]);
      if (field == null) return WebsiteInlineMutationResult.rejected;
      final Object? checked = switch (field.type) {
        WebsiteBlockFieldType.select =>
          field.options.any((option) => option.value == value) ? value : null,
        WebsiteBlockFieldType.toggle => value is bool ? value : null,
        WebsiteBlockFieldType.number when value is num && value.isFinite =>
          _snapped(field, value.toDouble()),
        _ => null,
      };
      if (checked == null) return WebsiteInlineMutationResult.rejected;
      written[field.key] = checked;
      properties.add(WebsiteInlineManipulationProperty.fromSchema(field));
    }
    final lease = captureLease(targetFor(item, properties));
    if (lease == null) return WebsiteInlineMutationResult.rejected;
    return provider.commitInlineMutation(lease, written);
  }

  /// [value] inside [field]'s range and on its step, as its slider writes.
  static double _snapped(WebsiteBlockFieldSchema field, double value) {
    final min = field.min?.toDouble() ?? double.negativeInfinity;
    final max = field.max?.toDouble() ?? double.infinity;
    var next = value.clamp(min, max).toDouble();
    final step = field.step?.toDouble();
    if (step != null && step > 0) {
      final base = min.isFinite ? min : 0.0;
      next = base + ((next - base) / step).round() * step;
      next = next.clamp(min, max).toDouble();
    }
    // The page's slider and the panel's write the same decimals.
    return (next * 1000).round() / 1000;
  }

  /// The scope a write of [field] takes where the block is drawn: every
  /// size, or only this one («Escribe en»).
  WebsiteWriteScope? _scopeOf(WebsiteBlockFieldSchema field) {
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (viewport == null) return null;
    return provider.fieldWriteScope(
      blockId: blockId,
      propertyKey: field.key,
      policy: field.responsivePolicy,
      viewport: viewport,
    );
  }

  /// The block's own height where it is drawn (`null`: its content's) and
  /// the scope a drag of its handle writes; `null` for a block whose
  /// content owns its height, or not drawn yet.
  ({double? value, WebsiteWriteScope scope})? get heightState {
    final viewport = provider.renderedBlockViewportFor(blockId);
    final scope = _scopeOf(WebsiteBlockMetaFields.blockHeight);
    if (heightBehavior == WebsitePageBlockHeightBehavior.intrinsic ||
        viewport == null ||
        scope == null) {
      return null;
    }
    final layout = WebsiteResponsiveBlockProjection.projectMeta(
      data: _data,
      viewport: viewport,
    );
    final raw = layout[WebsiteBlockMetaFields.blockHeight.key];
    final value = raw is num && raw.isFinite && raw > 0 ? raw.toDouble() : null;
    return (value: value, scope: scope);
  }

  /// Whether the block has a padding that shows: every block but a canvas
  /// and the footer, which have no surface (`WebsiteBlockSurfaceSpec`), the
  /// route and the picture, which run from edge to edge, and a gallery drawn
  /// as a ribbon or a collage, bands of a height of their own. Measured
  /// 2026-12-10: a padding there moved nothing, in the page or the store,
  /// so neither the panel nor the page offers one.
  bool get hasPadding {
    final type = registeredType;
    if (type == null ||
        type == WebsiteBlockType.canvas ||
        type == WebsiteBlockType.footer ||
        type == WebsiteBlockType.route ||
        type == WebsiteBlockType.figure) {
      return false;
    }
    if (type == WebsiteBlockType.gallery &&
        (websiteGalleryIsRibbon(_data) || websiteGalleryIsCollage(_data))) {
      return false;
    }
    return true;
  }

  /// One side of the block's padding where it is drawn, as the panel's
  /// «Relleno» shows it: its value (the family's when the operator set
  /// none), the family's own, whether the operator set it, and the scope a
  /// write takes there; `null` for a block without padding or not drawn yet.
  ({double value, double fallback, bool authored, WebsiteWriteScope scope})?
      paddingState(WebsiteBlockFieldSchema side) {
    final viewport = provider.renderedBlockViewportFor(blockId);
    final type = registeredType;
    final scope = _scopeOf(side);
    if (!hasPadding || viewport == null || type == null || scope == null) {
      return null;
    }
    final data = _data;
    final surface = WebsiteBlockSurfaceStyle.resolve(
      data: data,
      viewport: viewport,
    );
    final defaults = WebsiteBlockSurfaceDefaults.paddingFor(
      blockType: type,
      viewport: viewport,
      data: data,
    );
    final (resolved, fallback) = switch (side.key) {
      'surfacePaddingTop' => (surface.paddingTop, defaults.top),
      'surfacePaddingBottom' => (surface.paddingBottom, defaults.bottom),
      'surfacePaddingLeft' => (surface.paddingLeft, defaults.left),
      _ => (surface.paddingRight, defaults.right),
    };
    return (
      value: resolved.value ?? fallback,
      fallback: fallback,
      authored: resolved.value != null,
      scope: scope,
    );
  }

  /// The padding sides of [fields] (top, bottom, or both at once), leased
  /// now for one drag or one press, as the panel's «Relleno» leases them:
  /// all in the first side's scope, a side written for every size going
  /// into the block's style map (`style.paddingTop`), one for this size
  /// into its override (`responsive.<size>.surfacePaddingTop`). `null` for
  /// a block without padding, not drawn yet or not picked.
  WebsiteInlineManipulationLease? beginPadding(
    List<WebsiteBlockFieldSchema> fields,
  ) {
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (!hasPadding || viewport == null || fields.isEmpty) return null;
    final first = _scopeOf(fields.first)!;
    for (final field in fields.skip(1)) {
      if (_scopeOf(field) == first) continue;
      provider.setFieldWriteScope(
        blockId: blockId,
        propertyKey: field.key,
        policy: field.responsivePolicy,
        scope: first,
        viewport: viewport,
      );
    }
    final data = _data;
    final properties = <String, WebsiteInlineManipulationProperty>{};
    var needsBaseMap = false;
    for (final field in fields) {
      if (_scopeOf(field) == WebsiteWriteScope.shared) {
        needsBaseMap = true;
      } else {
        properties[field.key] =
            WebsiteInlineManipulationProperty.fromSchema(field);
      }
    }
    if (needsBaseMap) {
      final property = WebsiteInlineManipulationProperty(
        canonicalKey: WebsiteBlockSurfaceFields.baseMapKey(data),
        policy: WebsiteResponsivePropertyPolicy.sharedOnly,
      );
      properties[property.canonicalKey] = property;
    }
    final target = targetFor(null, properties.values.toList());
    return target == null ? null : provider.beginInlineManipulation(target);
  }

  /// Writes the padding [values] with [lease], as one step of the history:
  /// a side leased for every size into the block's style map (`null`
  /// removes it: the family's own again), one for this size into its
  /// override. `false` when the draft changed under it.
  bool commitPadding(
    WebsiteInlineManipulationLease lease,
    Map<WebsiteBlockFieldSchema, double?> values,
  ) {
    final raw = lease.sourceBlock['block_data'];
    final source =
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final shared = <WebsiteBlockFieldSchema, Object?>{};
    final operation = <String, Object?>{};
    for (final entry in values.entries) {
      if (lease.writeScopes[entry.key.key] == WebsiteWriteScope.viewport) {
        operation[entry.key.key] = entry.value;
      } else {
        shared[entry.key] = entry.value;
      }
    }
    if (shared.isNotEmpty) {
      operation[WebsiteBlockSurfaceFields.baseMapKey(source)] =
          WebsiteBlockSurfaceFields.sharedMapWithValues(
        data: source,
        values: shared,
      );
    }
    final written = provider.commitInlineManipulation(lease, operation);
    if (!written) provider.cancelInlineManipulation(lease);
    return written;
  }

  /// The padding sides of [fields] back one level, as one step of the
  /// history: for every size, to the family's own (out of the style map);
  /// for one size, to what every size has (its override cleared, as the
  /// panel's «Restablecer» does, the scope going back to every size).
  bool resetPadding(List<WebsiteBlockFieldSchema> fields) {
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (!hasPadding || viewport == null || fields.isEmpty) return false;
    final viewportScoped = viewport.supportsOverride &&
        fields.any((field) => _scopeOf(field) == WebsiteWriteScope.viewport);
    if (!viewportScoped) {
      final lease = beginPadding(fields);
      return lease != null &&
          commitPadding(lease, {for (final field in fields) field: null});
    }
    return _clearOverrides(fields, viewport);
  }

  /// [fields] of this size back to what every size has, as one step of the
  /// history: their overrides cleared, as the panel's «Restablecer» does,
  /// and the scope a write takes going back to every size.
  bool _clearOverrides(
    List<WebsiteBlockFieldSchema> fields,
    WebsiteViewport viewport,
  ) {
    final target = targetFor(null, [
      WebsiteInlineManipulationProperty(
        canonicalKey: WebsiteResponsiveDataCodec.containerKey,
        policy: WebsiteResponsivePropertyPolicy.sharedOnly,
      ),
    ]);
    final lease = captureLease(target);
    if (lease == null) return false;
    final raw = lease.sourceBlock['block_data'];
    var next =
        raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    for (final field in fields) {
      next = WebsiteResponsiveDataCodec.clearOverride(
        data: next,
        propertyKey: field.key,
        viewport: viewport,
        policies: {field.key: field.responsivePolicy},
      );
    }
    final result = provider.commitInlineMutation(lease, {
      WebsiteResponsiveDataCodec.containerKey:
          next[WebsiteResponsiveDataCodec.containerKey],
    });
    if (!result.accepted) return false;
    for (final field in fields) {
      provider.setFieldWriteScope(
        blockId: blockId,
        propertyKey: field.key,
        policy: field.responsivePolicy,
        scope: WebsiteWriteScope.shared,
        viewport: viewport,
      );
    }
    return true;
  }

  /// The space after the block where it is drawn, as the canvas's spacer
  /// and the panel's «Espacio después» show it: its value (the theme's
  /// [sectionSpacing] when the operator set none), the theme's, whether it
  /// was set, and the scope a write takes there.
  ({double value, double fallback, bool authored, WebsiteWriteScope scope})?
      gapState({required double sectionSpacing}) {
    final viewport = provider.renderedBlockViewportFor(blockId);
    final scope = _scopeOf(WebsiteBlockMetaFields.spacingAfter);
    if (viewport == null || scope == null) return null;
    final layout = WebsiteResponsiveBlockProjection.projectMeta(
      data: _data,
      viewport: viewport,
    );
    final raw = layout[WebsiteBlockMetaFields.spacingAfter.key];
    return (
      value: WebsitePageComposition.resolveSpacingAfter(
        raw,
        sectionSpacing: sectionSpacing,
      ),
      fallback: WebsitePageComposition.resolveSectionSpacing(sectionSpacing),
      authored: raw is num && raw.isFinite,
      scope: scope,
    );
  }

  /// The space after the block, leased now for one drag of its seam, as
  /// the canvas's spacer leases it.
  WebsiteInlineManipulationLease? beginGap() {
    final target = targetFor(null, [
      WebsiteInlineManipulationProperty.fromSchema(
        WebsiteBlockMetaFields.spacingAfter,
      ),
    ]);
    return target == null ? null : provider.beginInlineManipulation(target);
  }

  /// Writes the space after the block ([gap], within the canvas's bounds;
  /// `null`: the theme's again) with [lease], as one step of the history;
  /// `false` when the draft changed under it.
  bool commitGap(WebsiteInlineManipulationLease lease, double? gap) {
    final written = provider.commitInlineManipulation(lease, {
      WebsiteBlockMetaFields.spacingAfter.key: gap?.clamp(
        WebsitePageComposition.minimumSpacing,
        WebsitePageComposition.maximumSpacing,
      ),
    });
    if (!written) provider.cancelInlineManipulation(lease);
    return written;
  }

  /// The field the Text's sides drag in the page: its «Ancho máximo».
  static const _widthKey = 'maxWidth';

  /// A width as both renderers draw it: a number (or its text) inside the
  /// field's range; `null` for none, the text as wide as its column.
  static double? _drawnWidth(WebsiteBlockFieldSchema field, Object? raw) {
    final parsed = switch (raw) {
      final num value => value.toDouble(),
      final String value => double.tryParse(value.trim()),
      _ => null,
    };
    if (parsed == null || !parsed.isFinite) return null;
    return parsed
        .clamp(
          field.min?.toDouble() ?? parsed,
          field.max?.toDouble() ?? parsed,
        )
        .toDouble();
  }

  /// The Text's «Ancho máximo» where it is drawn (stage 5, 2026-12-10): its
  /// field (range, step, default), its value there and the one every size
  /// has (`null`: none, the text as wide as its column, as both renderers
  /// draw a block without one) and the scope a drag of its sides writes;
  /// `null` for a block without one, or not drawn yet.
  ({
    WebsiteBlockFieldSchema field,
    double? value,
    double? base,
    WebsiteWriteScope scope,
  })? get widthState {
    final state = fieldState(_widthKey);
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (state == null || viewport == null) return null;
    return (
      field: state.field,
      value: _drawnWidth(state.field, _value(null, state.field.key, viewport)),
      base: _drawnWidth(state.field, _data[state.field.key]),
      scope: state.scope,
    );
  }

  /// The Text's width, leased now for one drag of its sides, as the panel's
  /// «Ancho máximo» leases it; `null` for a block without one, not drawn
  /// yet or not picked.
  WebsiteInlineManipulationLease? beginWidth() {
    final field = schemaFieldFor(null, const [_widthKey]);
    if (field == null) return null;
    final target = targetFor(null, [
      WebsiteInlineManipulationProperty.fromSchema(field),
    ]);
    return target == null ? null : provider.beginInlineManipulation(target);
  }

  /// Writes [width] with [lease], as one step of the history: inside the
  /// field's range and on its step, as the panel's control writes it;
  /// `false` when the draft changed under it.
  bool commitWidth(WebsiteInlineManipulationLease lease, double width) {
    final field = schemaFieldFor(null, const [_widthKey]);
    final written = field != null &&
        width.isFinite &&
        provider.commitInlineManipulation(lease, {
          field.key: _snapped(field, width),
        });
    if (!written) provider.cancelInlineManipulation(lease);
    return written;
  }

  /// The Text's width back one level, as one step of the history: for one
  /// size, to what every size has (its override cleared); for every size,
  /// to its default, the width a new Text takes (800).
  bool resetWidth() {
    final field = schemaFieldFor(null, const [_widthKey]);
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (field == null || viewport == null) return false;
    if (viewport.supportsOverride &&
        _scopeOf(field) == WebsiteWriteScope.viewport) {
      return _clearOverrides([field], viewport);
    }
    final fallback = _drawnWidth(field, field.defaultValue);
    if (fallback == null) return false;
    final lease = beginWidth();
    return lease != null && commitWidth(lease, fallback);
  }

  /// The sizes of the block's design that a person changes
  /// ([WebsiteBlockMeasure]), as the block is drawn now: the gallery's
  /// «Ancho del texto» only as a ribbon.
  List<WebsiteBlockFieldSchema> get measures => [
        if (registeredType case final type?)
          for (final field in WebsiteBlockRegistry.definitionFor(type).fields)
            if (field.measure != null && field.appliesTo(_data)) field,
      ];

  WebsiteBlockFieldSchema? _measureField(String key) {
    for (final field in measures) {
      if (field.key == key) return field;
    }
    return null;
  }

  /// The value of the size [key] where the block is drawn (`null`: the
  /// design's) and the scope a drag of it writes; `null` for a size that is
  /// not the block's, or one not drawn yet.
  ({WebsiteBlockFieldSchema field, double? value, WebsiteWriteScope scope})?
      measureState(String key) {
    final field = _measureField(key);
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (field == null || viewport == null) return null;
    final scope = _scopeOf(field);
    if (scope == null) return null;
    return (
      field: field,
      value: websiteBlockMeasureValue(field, {
        ..._data,
        field.key: _value(null, field.key, viewport),
      }),
      scope: scope,
    );
  }

  /// The size [key], leased now for one drag of its handle; `null` for one
  /// that is not the block's, a block not drawn yet or not picked.
  WebsiteInlineManipulationLease? beginMeasure(String key) {
    final field = _measureField(key);
    if (field == null) return null;
    final target = targetFor(null, [
      WebsiteInlineManipulationProperty.fromSchema(field),
    ]);
    return target == null ? null : provider.beginInlineManipulation(target);
  }

  /// Writes [value] (`null`: the design's again) to the size [key] with
  /// [lease], inside the field's range and on its step, as one step of the
  /// history; `false` when the draft changed under it.
  bool commitMeasure(
    WebsiteInlineManipulationLease lease,
    String key,
    double? value,
  ) {
    final field = _measureField(key);
    final written = field != null &&
        (value == null || value.isFinite) &&
        provider.commitInlineManipulation(lease, {
          field.key: value == null ? null : _snapped(field, value),
        });
    if (!written) provider.cancelInlineManipulation(lease);
    return written;
  }

  /// The size [key] back one level, as one step of the history: for one
  /// device, to what every device has (its override cleared); for all of
  /// them, to the design's.
  bool resetMeasure(String key) {
    final field = _measureField(key);
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (field == null || viewport == null) return false;
    if (viewport.supportsOverride &&
        _scopeOf(field) == WebsiteWriteScope.viewport) {
      return _clearOverrides([field], viewport);
    }
    final lease = beginMeasure(key);
    return lease != null && commitMeasure(lease, key, null);
  }

  /// Starts writing the text field of [keys] (of [item], for one in a list)
  /// where it is drawn, as the canvas's `InlineEditableTextV2` does: one
  /// transaction leased now and written once, as one step of the history.
  /// Only a text field the block's schema declares, in the band the block
  /// is drawn in, with the block picked; `null` otherwise.
  WebsiteInlineTextWrite? beginText(
    WebsiteInlineRepeaterTarget? item,
    List<String> keys,
  ) {
    final schema = schemaFieldFor(item, keys);
    final viewport = provider.renderedBlockViewportFor(blockId);
    if (schema == null ||
        viewport == null ||
        (schema.type != WebsiteBlockFieldType.text &&
            schema.type != WebsiteBlockFieldType.textarea)) {
      return null;
    }
    final property = propertyFor(item, keys);
    final text = textValue(item, keys, viewport);
    // The text's formatting travels in the same transaction, under the
    // text's policy, as the canvas's toolbar writes it.
    final formattingKey =
        schema.supportsFormatting ? schema.resolvedFormattingKey : null;
    final formattingProperty = formattingKey == null
        ? null
        : propertyFor(item, [formattingKey], policyKeys: keys);
    final target = property == null
        ? null
        : targetFor(item, [
            property,
            if (formattingProperty != null) formattingProperty,
          ]);
    final lease =
        target == null ? null : provider.beginInlineManipulation(target);
    if (property == null || text == null || lease == null) return null;
    final formatting = formattingProperty == null
        ? null
        : switch (_value(item, formattingProperty.canonicalKey, viewport)) {
            final Map<dynamic, dynamic> stored => <String, Object?>{
                for (final MapEntry(:key, :value) in stored.entries)
                  key.toString(): value,
              },
            _ => <String, Object?>{},
          };
    return WebsiteInlineTextWrite._(
      provider,
      property.canonicalKey,
      lease,
      text,
      formattingKey: formattingProperty?.canonicalKey,
      formatting: formatting,
    );
  }
}

/// The fields of one button ([WebsiteInlineFieldBinding.actionFields]).
class WebsiteInlineActionFields {
  const WebsiteInlineActionFields._({
    required this.label,
    required this.href,
    required this.variant,
    required this.actions,
    required this.actionsKey,
    this.size,
    this.look,
  });

  final WebsiteInlineManipulationProperty? label;
  final WebsiteInlineManipulationProperty? href;
  final WebsiteInlineManipulationProperty? variant;
  final WebsiteInlineManipulationProperty? actions;

  /// Where its size is kept; `null` for a button drawn at one size.
  final WebsiteInlineManipulationProperty? size;

  /// Where what it changes of the design is kept ([WebsiteButtonLook]).
  final WebsiteInlineManipulationProperty? look;

  /// Where the block's primary action is mirrored; `null` for a button that
  /// is not it, which never writes over the primary there.
  final String? actionsKey;

  /// What a write leases.
  List<WebsiteInlineManipulationProperty> get properties => [
        if (label case final property?) property,
        if (href case final property?) property,
        if (variant case final property?) property,
        if (size case final property?) property,
        if (look case final property?) property,
        if (actions case final property?) property,
      ];

  /// The values that write [action], merged into [owner]'s `actions` for
  /// the primary one; `null` when a field the button needs is not there.
  Map<String, Object?>? changes(
    WebsiteActionValue action,
    Map<dynamic, dynamic>? owner,
  ) {
    final label = this.label;
    final href = this.href;
    final variant = this.variant;
    final actions = this.actions;
    final actionsKey = this.actionsKey;
    if (label == null ||
        href == null ||
        (actionsKey != null && actions == null)) {
      return null;
    }
    final size = this.size;
    final look = this.look;
    final looks = action.look;
    return <String, Object?>{
      label.canonicalKey: action.label,
      href.canonicalKey: action.href,
      if (variant != null) variant.canonicalKey: action.variant.storageValue,
      if (size != null) size.canonicalKey: action.size?.storageValue,
      if (look != null && looks != null) look.canonicalKey: looks.toStorage(),
      if (actions != null && actionsKey != null)
        actions.canonicalKey: WebsiteActionValue.mergePrimary(
          owner?[actionsKey],
          action,
        ),
    };
  }
}

/// A photo as the page works it ([WebsiteInlineFieldBinding.photo]).
class WebsiteInlinePhoto {
  const WebsiteInlinePhoto({
    required this.url,
    required this.alt,
    required this.framed,
    this.label = 'Foto',
  });

  /// Its name, as the panel's field says it («Imagen de fondo»).
  final String label;

  /// Its address, as the block is drawn now.
  final String url;

  /// Its description, or `null` for a photo whose schema keeps none.
  final String? alt;

  /// Whether its framing (its focal point) is the operator's to move.
  final bool framed;
}

/// A photo being replaced where the page draws it
/// ([WebsiteInlineFieldBinding.beginImage]).
class WebsiteInlineImageWrite {
  WebsiteInlineImageWrite._(
    this._provider,
    this._key,
    this.target,
    this._lease,
    this.url,
  );

  final WebsiteEditModeProvider _provider;
  final String _key;
  final WebsiteInlineManipulationLease _lease;

  /// What the write leases: the picker's asynchronous guard is built on it.
  final WebsiteInlineManipulationTarget target;

  /// The photo's address as the draft held it when the replacing began.
  final String url;

  /// Writes [next] as one step of the history: changed, unchanged (the same
  /// photo) or refused (the draft changed since the replacing began; nothing
  /// is written then).
  WebsiteInlineMutationResult commit(String next) {
    if (next.trim() == url) return WebsiteInlineMutationResult.unchanged;
    return _provider.commitInlineMutation(_lease, {_key: next.trim()});
  }
}

/// A button being edited where the page draws it: a block's
/// ([WebsiteInlineButtonWrite]), or one of a page that is not made of
/// blocks (`WebsitePartButtonWrite`).
abstract interface class WebsiteButtonWrite {
  /// The button as the draft held it when the editing began.
  WebsiteActionValue get value;

  /// Writes [action] as one step of the history; `false` when it changes
  /// nothing or the draft changed since the editing began (nothing is
  /// written then).
  bool commit(WebsiteActionValue action);
}

/// A button of a block being edited where the page draws it
/// ([WebsiteInlineFieldBinding.beginButton]).
class WebsiteInlineButtonWrite implements WebsiteButtonWrite {
  WebsiteInlineButtonWrite._(
    this._provider,
    this._fields,
    this._lease,
    this.value, {
    required this.destinationHelp,
    required Map<dynamic, dynamic>? Function() owner,
  }) : _owner = owner;

  final WebsiteEditModeProvider _provider;
  final WebsiteInlineActionFields _fields;
  final WebsiteInlineManipulationLease _lease;
  final Map<dynamic, dynamic>? Function() _owner;

  @override
  final WebsiteActionValue value;

  /// What an empty destination does, as the block's schema says it.
  final String? destinationHelp;

  @override
  bool commit(WebsiteActionValue action) {
    if (action.sameAs(value)) return false;
    final changes = _fields.changes(action, _owner());
    if (changes == null) return false;
    return _provider.commitInlineMutation(_lease, changes).accepted;
  }
}

/// A text being written, or formatted, where it is drawn: a block's
/// ([WebsiteInlineTextWrite]), or one of a page that is not made of blocks
/// (`WebsitePartTextWrite`).
abstract class WebsiteTextWrite {
  const WebsiteTextWrite();

  /// The text as drawn, when the writing began.
  String get text;

  /// Its formatting as drawn when the writing began (`TextFormatting`'s
  /// JSON); `null` for a text without one.
  Map<String, Object?>? get formatting;

  /// [formatting] with [changes] applied (see
  /// [WebsiteInlineTextWrite.acceptsFormattingChanges]), or `null` when they
  /// change nothing.
  Map<String, Object?>? formattingWith(Map<String, Object?> changes) {
    final current = formatting;
    if (current == null ||
        changes.isEmpty ||
        !WebsiteInlineTextWrite.acceptsFormattingChanges(changes)) {
      return null;
    }
    final next = Map<String, Object?>.of(current);
    for (final MapEntry(:key, :value) in changes.entries) {
      if (value == null || value == false) {
        next.remove(key);
      } else {
        // A color and a weight are read back as whole numbers.
        next[key] = switch (value) {
          final num number when key == 'textColor' || key == 'fontWeight' =>
            number.toInt(),
          final num number => number.toDouble(),
          _ => value,
        };
      }
    }
    final same = next.length == current.length &&
        next.entries.every((entry) => current[entry.key] == entry.value);
    return same ? null : next;
  }

  /// Writes [value], and [formatting] if given, as one step; `false` when
  /// the draft changed under it (nothing is written then) or nothing would
  /// change.
  bool commit(String value, {Map<String, Object?>? formatting});

  /// Leaves the text as it was.
  void cancel();
}

/// A text of a block being written where it is drawn
/// ([WebsiteInlineFieldBinding.beginText]).
class WebsiteInlineTextWrite extends WebsiteTextWrite {
  WebsiteInlineTextWrite._(
    this._provider,
    this.key,
    this._lease,
    this.text, {
    this.formattingKey,
    this.formatting,
  });

  final WebsiteEditModeProvider _provider;

  /// The field's canonical key.
  final String key;
  final WebsiteInlineManipulationLease _lease;

  @override
  final String text;

  /// Where its formatting is kept, for a text that has one.
  final String? formattingKey;

  @override
  final Map<String, Object?>? formatting;

  /// The formatting a toolbar may change, each a value or `null` for
  /// none: bold, italic, underline and the size; the theme's style and
  /// color, a color of its own, the alignment, the link and how wide its
  /// box is (2026-12-10); and, to clear them when a theme style takes their
  /// place, the text's line, spacing, weight and family. Anything else
  /// keeps what [formatting] has.
  static const formattingChanges = {
    'bold',
    'italic',
    'underline',
    'fontSize',
    WebsiteTextFormattingKeys.textStyle,
    WebsiteTextFormattingKeys.colorRole,
    'textAlign',
    'linkUrl',
    WebsiteTextFormattingKeys.boxWidth,
    'textColor',
    'lineHeight',
    'letterSpacing',
    'fontWeight',
    'fontFamily',
  };

  /// Whether [changes] are ones a toolbar may make: [formattingChanges]
  /// only, of their kinds — a size between 6 and 200, a style and a color
  /// the theme has or any opaque color, an alignment the store draws, a link
  /// of up to 2.048 characters, a box between 60 and 2.400 px, a weight; the
  /// text's line, spacing and family only cleared.
  static bool acceptsFormattingChanges(Map<String, Object?> changes) =>
      changes.entries.every(
        (entry) => switch ((entry.key, entry.value)) {
          ('bold' || 'italic' || 'underline', bool() || null) => true,
          ('fontSize', null) => true,
          ('fontSize', final num size) =>
            size.isFinite && size >= 6 && size <= 200,
          (WebsiteTextFormattingKeys.textStyle, null) => true,
          (WebsiteTextFormattingKeys.textStyle, final String style) =>
            WebsiteTextStyle.fromStorage(style) != null,
          (WebsiteTextFormattingKeys.colorRole, null) => true,
          (WebsiteTextFormattingKeys.colorRole, final String role) =>
            WebsiteTextColorRole.fromStorage(role) != null,
          ('textAlign', null) => true,
          ('textAlign', 'left' || 'center' || 'right' || 'justify') => true,
          ('linkUrl', null) => true,
          ('linkUrl', final String href) => _linkable(href),
          (WebsiteTextFormattingKeys.boxWidth, null) => true,
          (WebsiteTextFormattingKeys.boxWidth, final num width) =>
            width.isFinite &&
                width >= WebsiteTextFormattingKeys.boxWidthMin &&
                width <= WebsiteTextFormattingKeys.boxWidthMax,
          ('textColor', final num color) => color == color.roundToDouble() &&
              color >= 0xFF000000 &&
              color <= 0xFFFFFFFF,
          ('fontWeight', final num weight) =>
            weight == weight.roundToDouble() && weight >= 0 && weight < 9,
          (
            'textColor' ||
                'lineHeight' ||
                'letterSpacing' ||
                'fontWeight' ||
                'fontFamily',
            null
          ) =>
            true,
          _ => false,
        },
      );

  /// A link the store may draw: a path of the site, a section, a web
  /// address, mail or phone — never a script nor data.
  static bool _linkable(String href) {
    final value = href.trim();
    return value.isNotEmpty &&
        value.length <= 2048 &&
        (value.startsWith('/') ||
            value.startsWith('#') ||
            value.startsWith('https://') ||
            value.startsWith('http://') ||
            value.startsWith('mailto:') ||
            value.startsWith('tel:'));
  }

  @override
  bool commit(String value, {Map<String, Object?>? formatting}) {
    final formattingKey = this.formattingKey;
    final written = _provider.commitInlineManipulation(_lease, {
      key: value,
      if (formatting != null && formattingKey != null)
        formattingKey: formatting,
    });
    if (!written) cancel();
    return written;
  }

  @override
  void cancel() => _provider.cancelInlineManipulation(_lease);
}
