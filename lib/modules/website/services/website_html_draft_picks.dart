import 'dart:convert';
import 'dart:typed_data';

import 'package:vinabike_public_core/modules/website/models/website_action.dart';
import 'package:vinabike_public_core/modules/website/models/website_button_look.dart';
import 'package:vinabike_public_core/modules/website/models/website_image_fields.dart';
import 'package:vinabike_public_core/modules/website/models/website_site_texts.dart';

import 'website_html_draft_picks_stub.dart'
    if (dart.library.js_interop) 'website_html_draft_picks_web.dart';

/// The names the page calls the editor by on the desktop and the phone (the
/// web view's handlers), every one [WebsiteHtmlDraftMessage.fromHandler]
/// reads: a name missing here is a message the editor never hears.
const websiteHtmlDraftHandlerNames = <String>[
  'vbDraftPick',
  'vbDraftAction',
  'vbDraftEdit',
  'vbDraftSlide',
  'vbDraftHeight',
  'vbDraftScale',
  'vbDraftMove',
  'vbDraftButton',
  'vbDraftLayer',
  'vbDraftLayerCommand',
  'vbDraftImage',
  'vbDraftLayerDrag',
  'vbDraftLayerSet',
  'vbDraftPadding',
  'vbDraftGap',
  'vbDraftWidth',
  'vbDraftMeasure',
  'vbDraftVisit',
  'vbDraftScroll',
  'vbDraftItem',
  'vbDraftValue',
];

/// What the page of the editor's «Vista HTML» tells the editor: through the
/// web view's handlers on the desktop and the phone, or, on the ERP on the
/// web, where the page is a frame, as messages signed with the view's nonce
/// ([websiteHtmlDraftPicks]).
sealed class WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftMessage();

  /// The message a handler's [name] and [arguments] carry, or `null` for
  /// one the editor does not know.
  static WebsiteHtmlDraftMessage? fromHandler(
    String name,
    List<dynamic> arguments,
  ) {
    Object? at(int index) => index < arguments.length ? arguments[index] : null;
    return fromPost(switch (name) {
      'vbDraftPick' => {'type': 'vb-draft-pick', 'id': at(0)},
      'vbDraftAction' => {
          'type': 'vb-draft-action',
          'id': at(0),
          'action': at(1),
        },
      'vbDraftEdit' => {
          'type': 'vb-draft-edit',
          'id': at(0),
          'field': at(1),
          'phase': at(2),
          'text': at(3),
          'token': at(4),
          'formatting': at(5),
        },
      'vbDraftSlide' => {'type': 'vb-draft-slide', 'id': at(0), 'index': at(1)},
      'vbDraftLayerDrag' => {
          'type': 'vb-draft-layer-drag',
          'id': at(0),
          'slide': at(1),
          'layer': at(2),
          'phase': at(3),
          'mode': at(4),
          'values': at(5),
        },
      'vbDraftImage' => {
          'type': 'vb-draft-image',
          'id': at(0),
          'image': at(1),
          'phase': at(2),
          'token': at(3),
          'value': at(4),
        },
      'vbDraftLayer' => {
          'type': 'vb-draft-layer',
          'id': at(0),
          'slide': at(1),
          'layer': at(2),
        },
      'vbDraftLayerCommand' => {
          'type': 'vb-draft-layer-command',
          'id': at(0),
          'slide': at(1),
          'layer': at(2),
          'command': at(3),
        },
      'vbDraftLayerSet' => {
          'type': 'vb-draft-layer-set',
          'id': at(0),
          'slide': at(1),
          'layer': at(2),
          'phase': at(3),
          'values': at(4),
        },
      'vbDraftButton' => {
          'type': 'vb-draft-button',
          'id': at(0),
          'button': at(1),
          'where': at(2),
          'phase': at(3),
          'token': at(4),
          'value': at(5),
        },
      'vbDraftMove' => {
          'type': 'vb-draft-move',
          'id': at(0),
          'anchor': at(1),
          'side': at(2),
        },
      'vbDraftHeight' => {
          'type': 'vb-draft-height',
          'id': at(0),
          'phase': at(1),
          'value': at(2),
          'words': at(3),
        },
      'vbDraftScale' => {
          'type': 'vb-draft-scale',
          'id': at(0),
          'phase': at(1),
          'value': at(2),
        },
      'vbDraftPadding' => {
          'type': 'vb-draft-padding',
          'id': at(0),
          'phase': at(1),
          'side': at(2),
          'value': at(3),
        },
      'vbDraftGap' => {
          'type': 'vb-draft-gap',
          'id': at(0),
          'phase': at(1),
          'value': at(2),
        },
      'vbDraftWidth' => {
          'type': 'vb-draft-width',
          'id': at(0),
          'phase': at(1),
          'value': at(2),
        },
      'vbDraftMeasure' => {
          'type': 'vb-draft-measure',
          'id': at(0),
          'field': at(1),
          'phase': at(2),
          'value': at(3),
        },
      'vbDraftVisit' => {'type': 'vb-draft-visit', 'href': at(0)},
      'vbDraftScroll' => {'type': 'vb-draft-scroll', 'y': at(0)},
      'vbDraftItem' => {
          'type': 'vb-draft-item',
          'id': at(0),
          'item': at(1),
          'action': at(2),
          'token': at(3),
          'to': at(4),
        },
      'vbDraftValue' => {
          'type': 'vb-draft-value',
          'id': at(0),
          'field': at(1),
          'value': at(2),
          'token': at(3),
          'item': at(4),
        },
      _ => const <String, Object?>{},
    });
  }

  /// The message a frame posted (`{type, id, …, nonce}`, already checked
  /// against the view's nonce), or a handler's as the same map.
  static WebsiteHtmlDraftMessage? fromPost(Map<dynamic, dynamic> data) {
    String? text(String key) => switch (data[key]) {
          final String value when value.isNotEmpty => value,
          _ => null,
        };
    final id = text('id');
    switch (data['type']) {
      case 'vb-draft-ready':
        return const WebsiteHtmlDraftReady();
      case 'vb-draft-result':
        if (data['call'] != 'vbDraftPicked') return null;
        return WebsiteHtmlDraftShown(data['result'] == true);
      case 'vb-draft-pick':
        return WebsiteHtmlDraftPick(id);
      case 'vb-draft-action':
        final action = text('action');
        if (id == null || action == null) return null;
        return WebsiteHtmlDraftAction(id, action);
      case 'vb-draft-edit':
        final field = text('field');
        final parsed =
            field == null ? null : WebsiteHtmlDraftTextField.parse(field);
        final step = switch (data['phase']) {
          'begin' => WebsiteHtmlDraftEditStep.begin,
          'commit' => WebsiteHtmlDraftEditStep.commit,
          'cancel' => WebsiteHtmlDraftEditStep.cancel,
          'link' => WebsiteHtmlDraftEditStep.link,
          'look' => WebsiteHtmlDraftEditStep.look,
          'set' => WebsiteHtmlDraftEditStep.set,
          _ => null,
        };
        final written = data['text'] is String ? data['text'] as String : null;
        if (id == null || parsed == null || step == null) return null;
        if (step == WebsiteHtmlDraftEditStep.commit && written == null) {
          return null;
        }
        // Every edit carries the page's token: without one, an answer for
        // another edit could not be told from this one's.
        final token = text('token');
        if (token == null ||
            token.length > 64 ||
            !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(token)) {
          return null;
        }
        // What the page's toolbar changed: a few keys, each a value or
        // null; the editor applies them to the formatting it keeps (and
        // checks each, `WebsiteInlineTextWrite.acceptsFormattingChanges`).
        final rawFormatting = data['formatting'];
        final formatting = rawFormatting is Map
            ? <String, Object?>{
                for (final MapEntry(:key, :value) in rawFormatting.entries)
                  if (key is String &&
                      (value == null ||
                          value is bool ||
                          value is num ||
                          (value is String && value.length <= 2048)))
                    key: value,
              }
            : null;
        if (rawFormatting is Map &&
            formatting!.length != rawFormatting.length) {
          return null;
        }
        return WebsiteHtmlDraftEdit(
          id,
          parsed,
          step,
          token,
          written,
          formatting,
        );
      case 'vb-draft-layer-drag':
        final layer = text('layer');
        final slide = switch (data['slide']) {
          final num value when value >= -1 && value == value.roundToDouble() =>
            value.toInt(),
          _ => null,
        };
        final step = switch (data['phase']) {
          'begin' => WebsiteHtmlDraftLayerDragStep.begin,
          'commit' => WebsiteHtmlDraftLayerDragStep.commit,
          'cancel' => WebsiteHtmlDraftLayerDragStep.cancel,
          _ => null,
        };
        final mode = switch (data['mode']) {
          'move' => WebsiteHtmlDraftLayerDragMode.move,
          'resize' => WebsiteHtmlDraftLayerDragMode.resize,
          'rotate' => WebsiteHtmlDraftLayerDragMode.rotate,
          _ => null,
        };
        if (id == null ||
            slide == null ||
            step == null ||
            mode == null ||
            layer == null ||
            layer.length > 120 ||
            !RegExp(r'^[A-Za-z0-9_.:-]+$').hasMatch(layer)) {
          return null;
        }
        // A commit carries, in the canvas's units, the layer's new place
        // (x, y), its new size (w, h, and its place too when it is turned:
        // the corner opposite the grip stays put; with the size and the
        // spacing of its letters, for a layer of words) or its new turn
        // (rotation,
        // in degrees), those keys only, each a finite number. A place may
        // be left of or above the canvas when the document lets layers
        // bleed; a size is never empty; a turn is within ±180°.
        Map<String, double>? values;
        if (step == WebsiteHtmlDraftLayerDragStep.commit) {
          final raw = data['values'];
          final shapes = switch (mode) {
            WebsiteHtmlDraftLayerDragMode.move => const [
                ['x', 'y'],
              ],
            WebsiteHtmlDraftLayerDragMode.resize => const [
                ['w', 'h'],
                ['x', 'y', 'w', 'h'],
              ],
            WebsiteHtmlDraftLayerDragMode.rotate => const [
                ['rotation'],
              ],
          };
          const letters = ['fontSize', 'letterSpacing'];
          final resizes = mode == WebsiteHtmlDraftLayerDragMode.resize;
          final matches = raw is Map &&
              raw.values.every((value) => value is num) &&
              shapes.any(
                (shape) =>
                    shape.every(raw.containsKey) &&
                    raw.keys.every(
                      (key) =>
                          shape.contains(key) ||
                          (resizes && letters.contains(key)),
                    ),
              );
          if (raw is! Map || !matches) return null;
          values = {
            for (final MapEntry(:key, :value) in raw.entries)
              '$key': (value as num).toDouble(),
          };
          bool fits(String key, double value) => switch (key) {
                'w' || 'h' => value > 0 && value <= 20000,
                'rotation' => value >= -180 && value <= 180,
                'fontSize' => value >= 1 && value <= 1000,
                'letterSpacing' => value >= -200 && value <= 200,
                _ => value >= -20000 && value <= 20000,
              };
          if (values.entries.any(
            (entry) => !entry.value.isFinite || !fits(entry.key, entry.value),
          )) {
            return null;
          }
        }
        return WebsiteHtmlDraftLayerDrag(
          id,
          slide < 0 ? null : slide,
          layer,
          step,
          mode: mode,
          values: values,
        );
      case 'vb-draft-item':
        // A card of the picked block's list (`categories#2`: its list and
        // where it is stored) and what is done to it.
        final spec = text('item');
        final hash = spec == null || spec.length > 60 ? -1 : spec.indexOf('#');
        if (id == null || hash <= 0) return null;
        final list = spec!.substring(0, hash);
        final index = int.tryParse(spec.substring(hash + 1));
        if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,39}$').hasMatch(list) ||
            index == null ||
            index < 0 ||
            index > 9999) {
          return null;
        }
        final itemAction = switch (data['action']) {
          'move' => WebsiteHtmlDraftItemAction.move,
          'duplicate' => WebsiteHtmlDraftItemAction.duplicate,
          'delete' => WebsiteHtmlDraftItemAction.delete,
          'add' => WebsiteHtmlDraftItemAction.add,
          _ => null,
        };
        final itemToken = text('token');
        if (itemAction == null ||
            itemToken == null ||
            itemToken.length > 64 ||
            !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(itemToken)) {
          return null;
        }
        int? toIndex;
        bool? before;
        if (itemAction == WebsiteHtmlDraftItemAction.move) {
          final to = data['to'];
          final at = to is Map ? to['index'] : null;
          final side = to is Map ? to['side'] : null;
          if (at is! num ||
              !at.isFinite ||
              at != at.roundToDouble() ||
              at < 0 ||
              at > 9999 ||
              (side != 'before' && side != 'after')) {
            return null;
          }
          toIndex = at.toInt();
          before = side == 'before';
        }
        return WebsiteHtmlDraftItem(
          id,
          list,
          index,
          itemAction,
          itemToken,
          to: toIndex,
          before: before,
        );
      case 'vb-draft-value':
        // A choice of the picked block's «Fondo» or «Posición» menus: its
        // section tone, its layer's opacity (of a slide: `slides#2`) or
        // where its words sit (`top-left`).
        final valueField = switch (data['field']) {
          'tone' => WebsiteHtmlDraftValueField.tone,
          'veil' => WebsiteHtmlDraftValueField.veil,
          'position' => WebsiteHtmlDraftValueField.position,
          _ => null,
        };
        final valueToken = text('token');
        final raw = data['value'];
        final Object? value = switch (valueField) {
          WebsiteHtmlDraftValueField.veil
              when raw is num && raw.isFinite && raw >= 0 && raw <= 1 =>
            raw.toDouble(),
          WebsiteHtmlDraftValueField.tone ||
          WebsiteHtmlDraftValueField.position
              when raw is String &&
                  RegExp(r'^[a-z]{1,12}(-[a-z]{1,12})?$').hasMatch(raw) =>
            raw,
          _ => null,
        };
        final itemSpec = text('item');
        final itemMatch = itemSpec == null
            ? null
            : RegExp(r'^([A-Za-z_][A-Za-z0-9_]{0,39})#(\d{1,4})$')
                .firstMatch(itemSpec);
        if (id == null ||
            valueField == null ||
            value == null ||
            valueToken == null ||
            valueToken.length > 64 ||
            !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(valueToken) ||
            (itemSpec != null && itemMatch == null)) {
          return null;
        }
        return WebsiteHtmlDraftValue(
          id,
          valueField,
          value,
          valueToken,
          list: itemMatch?.group(1),
          index: itemMatch == null ? null : int.parse(itemMatch.group(2)!),
        );
      case 'vb-draft-image':
        final spec = text('image');
        final image = spec == null || spec.length > 40
            ? null
            : WebsiteImageFields.parse(spec);
        if (id == null || image == null) return null;
        // A page that works the photo where it is says each step with its
        // token; one without (a store drawn before it) asks for the
        // editor's picker at once.
        final imageStep = switch (data['phase']) {
          null => null,
          'begin' => WebsiteHtmlDraftImageStep.begin,
          'pick' => WebsiteHtmlDraftImageStep.pick,
          'focal' => WebsiteHtmlDraftImageStep.focal,
          'alt' => WebsiteHtmlDraftImageStep.alt,
          'file' => WebsiteHtmlDraftImageStep.file,
          'end' => WebsiteHtmlDraftImageStep.end,
          _ => WebsiteHtmlDraftImageStep.unknown,
        };
        if (imageStep == WebsiteHtmlDraftImageStep.unknown) return null;
        final imageToken = text('token');
        if (imageStep != null &&
            (imageToken == null ||
                imageToken.length > 64 ||
                !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(imageToken))) {
          return null;
        }
        final rawImageValue = data['value'];
        ({double x, double y})? focal;
        String? alt;
        WebsiteHtmlDraftImageFile? file;
        switch (imageStep) {
          case WebsiteHtmlDraftImageStep.focal:
            // A framing is a point of the photo: two fractions.
            final x = rawImageValue is Map ? rawImageValue['x'] : null;
            final y = rawImageValue is Map ? rawImageValue['y'] : null;
            if (x is! num || y is! num || !x.isFinite || !y.isFinite) {
              return null;
            }
            focal = (
              x: x.toDouble().clamp(0.0, 1.0),
              y: y.toDouble().clamp(0.0, 1.0),
            );
          case WebsiteHtmlDraftImageStep.alt:
            if (rawImageValue is! String || rawImageValue.length > 500) {
              return null;
            }
            alt = rawImageValue;
          case WebsiteHtmlDraftImageStep.file:
            file = WebsiteHtmlDraftImageFile.fromPage(rawImageValue);
            if (file == null) return null;
          default:
            break;
        }
        return WebsiteHtmlDraftImage(
          id,
          image.fields,
          image.index,
          step: imageStep,
          token: imageToken,
          focal: focal,
          alt: alt,
          file: file,
        );
      case 'vb-draft-layer':
        final layer = text('layer');
        // A slide's stored position, or -1 for a canvas block's own layers.
        final slide = switch (data['slide']) {
          final num value when value >= -1 && value == value.roundToDouble() =>
            value.toInt(),
          _ => null,
        };
        // None: the one picked is let go.
        if (id != null && slide != null && data['layer'] == null) {
          return WebsiteHtmlDraftLayerLeave(id, slide < 0 ? null : slide);
        }
        if (id == null ||
            slide == null ||
            layer == null ||
            layer.length > 120 ||
            !RegExp(r'^[A-Za-z0-9_.:-]+$').hasMatch(layer)) {
          return null;
        }
        return WebsiteHtmlDraftLayer(id, slide < 0 ? null : slide, layer);
      case 'vb-draft-layer-command':
        final place = WebsiteHtmlDraftMessage.fromPost({
          'type': 'vb-draft-layer',
          'id': data['id'],
          'slide': data['slide'],
          'layer': data['layer'],
        });
        final command = switch (data['command']) {
          'remove' => WebsiteHtmlDraftLayerCommandKind.remove,
          'duplicate' => WebsiteHtmlDraftLayerCommandKind.duplicate,
          'photo' => WebsiteHtmlDraftLayerCommandKind.photo,
          _ => null,
        };
        if (place is! WebsiteHtmlDraftLayer || command == null) return null;
        return WebsiteHtmlDraftLayerCommand(
          place.id,
          place.slide,
          place.layer,
          command,
        );
      case 'vb-draft-layer-set':
        final place = WebsiteHtmlDraftMessage.fromPost({
          'type': 'vb-draft-layer',
          'id': data['id'],
          'slide': data['slide'],
          'layer': data['layer'],
        });
        final step = switch (data['phase']) {
          'begin' => WebsiteHtmlDraftLayerSetStep.begin,
          'commit' => WebsiteHtmlDraftLayerSetStep.commit,
          'cancel' => WebsiteHtmlDraftLayerSetStep.cancel,
          _ => null,
        };
        if (place is! WebsiteHtmlDraftLayer || step == null) return null;
        final values = step == WebsiteHtmlDraftLayerSetStep.commit
            ? websiteHtmlDraftLayerValues(data['values'])
            : null;
        if (step == WebsiteHtmlDraftLayerSetStep.commit && values == null) {
          return null;
        }
        return WebsiteHtmlDraftLayerSet(
          place.id,
          place.slide,
          place.layer,
          step,
          values: values,
        );
      case 'vb-draft-button':
        final spec = text('button');
        final button = spec == null || spec.length > 40
            ? null
            : WebsiteButtonFields.parse(spec);
        // Where the button is, as fractions of the page's window: four
        // finite numbers, or nothing (the editor then places its card
        // itself).
        final raw = data['where'];
        final where = raw is List &&
                raw.length == 4 &&
                raw.every((value) => value is num && value.isFinite)
            ? [for (final value in raw) (value as num).toDouble()]
            : null;
        if (id == null || button == null) return null;
        // A page that writes the button where it is says each step with
        // its token; one without (a store drawn before it) asks for the
        // editor's card.
        final buttonStep = switch (data['phase']) {
          null => null,
          'begin' => WebsiteHtmlDraftButtonStep.begin,
          'look' => WebsiteHtmlDraftButtonStep.look,
          'set' => WebsiteHtmlDraftButtonStep.set,
          'pick' => WebsiteHtmlDraftButtonStep.pick,
          'commit' => WebsiteHtmlDraftButtonStep.commit,
          'cancel' => WebsiteHtmlDraftButtonStep.cancel,
          _ => WebsiteHtmlDraftButtonStep.unknown,
        };
        if (buttonStep == WebsiteHtmlDraftButtonStep.unknown) return null;
        final buttonToken = text('token');
        if (buttonStep != null &&
            (buttonToken == null ||
                buttonToken.length > 64 ||
                !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(buttonToken))) {
          return null;
        }
        final rawValue = data['value'];
        final value = rawValue is Map ? rawValue : const <Object?, Object?>{};
        String? valueText(String key) {
          final raw = value[key];
          return raw is String && raw.length <= 2048 ? raw : null;
        }
        WebsiteActionValue? action;
        if (buttonStep == WebsiteHtmlDraftButtonStep.commit ||
            buttonStep == WebsiteHtmlDraftButtonStep.set) {
          final label = valueText('label');
          final href = valueText('href');
          final variant = valueText('variant');
          if (label == null || href == null || variant == null) return null;
          action = WebsiteActionValue(
            label: label,
            href: href,
            variant: WebsiteActionVariant.fromStorage(variant),
            size: WebsiteActionSize.fromStorage(valueText('size')),
            // A page drawn before a button had one does not say it.
            look: value['look'] is Map
                ? WebsiteButtonLook.fromStorage(value['look'])
                : null,
          );
        }
        return WebsiteHtmlDraftButton(
          id,
          button.fields,
          button.index,
          where == null
              ? null
              : (
                  left: where[0],
                  top: where[1],
                  width: where[2],
                  height: where[3]
                ),
          step: buttonStep,
          token: buttonToken,
          action: action,
          href: buttonStep == WebsiteHtmlDraftButtonStep.pick
              ? valueText('href') ?? ''
              : null,
        );
      case 'vb-draft-slide':
        final slide = switch (data['index']) {
          final num value when value >= 0 && value == value.roundToDouble() =>
            value.toInt(),
          _ => null,
        };
        if (id == null || slide == null) return null;
        return WebsiteHtmlDraftSlide(id, slide);
      case 'vb-draft-move':
        final anchor = text('anchor');
        final side = switch (data['side']) {
          'before' => WebsiteHtmlDraftSide.before,
          'after' => WebsiteHtmlDraftSide.after,
          _ => null,
        };
        if (id == null || anchor == null || side == null) return null;
        return WebsiteHtmlDraftMove(id, anchor, side);
      case 'vb-draft-height':
        final step = _dragStep(data['phase']);
        final value = switch (data['value']) {
          final num value when value.isFinite && value > 0 => value.toDouble(),
          _ => null,
        };
        if (id == null || step == null) return null;
        if (step == WebsiteHtmlDraftHeightStep.commit && value == null) {
          return null;
        }
        // How large its words are at that height, for a block whose words
        // grow with it; a page drawn before they did does not say it.
        final words = switch (data['words']) {
          final num words when words.isFinite && words > 0 && words <= 10 =>
            words.toDouble(),
          _ => null,
        };
        return WebsiteHtmlDraftHeight(id, step, value, words);
      case 'vb-draft-scale':
        final step = _dragStep(data['phase']);
        // The content's size, times its design's: the binding keeps it
        // inside the family's limits.
        final value = switch (data['value']) {
          final num value when value.isFinite && value > 0 && value <= 10 =>
            value.toDouble(),
          _ => null,
        };
        if (id == null || step == null) return null;
        if (step == WebsiteHtmlDraftHeightStep.commit && value == null) {
          return null;
        }
        return WebsiteHtmlDraftScale(id, step, value);
      case 'vb-draft-padding':
        final step = _dragStep(data['phase']);
        final side = switch (data['side']) {
          'top' => WebsiteHtmlDraftPaddingSide.top,
          'bottom' => WebsiteHtmlDraftPaddingSide.bottom,
          'both' => WebsiteHtmlDraftPaddingSide.both,
          _ => null,
        };
        // A side's padding, in CSS px: within what the page's handle and
        // the panel let it be.
        final value = switch (data['value']) {
          final num value when value.isFinite && value >= 0 && value <= 240 =>
            value.toDouble(),
          _ => null,
        };
        if (id == null || step == null || side == null) return null;
        if (step == WebsiteHtmlDraftHeightStep.commit && value == null) {
          return null;
        }
        return WebsiteHtmlDraftPadding(id, step, side, value);
      case 'vb-draft-gap':
        final step = _dragStep(data['phase']);
        final value = switch (data['value']) {
          final num value when value.isFinite && value >= 0 && value <= 200 =>
            value.toDouble(),
          _ => null,
        };
        if (id == null || step == null) return null;
        if (step == WebsiteHtmlDraftHeightStep.commit && value == null) {
          return null;
        }
        return WebsiteHtmlDraftGap(id, step, value);
      case 'vb-draft-width':
        final step = _dragStep(data['phase']);
        // The text's width, in CSS px: the binding keeps it inside the
        // panel's range and on its step.
        final value = switch (data['value']) {
          final num value when value.isFinite && value > 0 && value <= 5000 =>
            value.toDouble(),
          _ => null,
        };
        if (id == null || step == null) return null;
        if (step == WebsiteHtmlDraftHeightStep.commit && value == null) {
          return null;
        }
        return WebsiteHtmlDraftWidth(id, step, value);
      case 'vb-draft-measure':
        final step = _dragStep(data['phase']);
        final field = text('field');
        // A size of the block's design: the binding keeps it inside its
        // field's range.
        final value = switch (data['value']) {
          final num value when value.isFinite && value.abs() <= 100000 =>
            value.toDouble(),
          _ => null,
        };
        if (id == null || field == null || step == null) return null;
        if (step == WebsiteHtmlDraftHeightStep.commit && value == null) {
          return null;
        }
        return WebsiteHtmlDraftMeasure(id, field, step, value);
      case 'vb-draft-visit':
        final href = text('href');
        return href == null || href.length > 2048
            ? null
            : WebsiteHtmlDraftVisit(href);
      case 'vb-draft-scroll':
        return switch (data['y']) {
          final num y when y.isFinite && y >= 0 && y <= 1000000 =>
            WebsiteHtmlDraftScroll(y.round()),
          _ => null,
        };
    }
    return null;
  }
}

/// The page, in a frame on the ERP on the web, is ready to be told things
/// ([websiteHtmlDraftTell]).
final class WebsiteHtmlDraftReady extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftReady();
}

/// Whether the page found the part `vbDraftPicked` named, told as a message
/// on the web.
final class WebsiteHtmlDraftShown extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftShown(this.found);

  final bool found;
}

/// A click on a part of the page ([id]), or on none (`null`).
final class WebsiteHtmlDraftPick extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftPick(this.id);

  final String? id;
}

/// A press on the picked block's bar.
final class WebsiteHtmlDraftAction extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftAction(this.id, this.action);

  final String id;
  final String action;
}

enum WebsiteHtmlDraftLayerDragStep { begin, commit, cancel }

/// What a drag of the picked canvas layer does: moves it (pressed inside
/// it), resizes it (its corner grip) or turns it (its rotation handle).
enum WebsiteHtmlDraftLayerDragMode { move, resize, rotate }

/// The operator dragging the picked canvas layer [layer] (of carousel slide
/// [slide], or of a canvas block's own canvas when `null`): starting, done
/// with its new place, size or turn ([values], in the canvas's units), or
/// leaving it as it was.
final class WebsiteHtmlDraftLayerDrag extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftLayerDrag(
    this.id,
    this.slide,
    this.layer,
    this.step, {
    required this.mode,
    this.values,
  });

  final String id;
  final int? slide;
  final String layer;
  final WebsiteHtmlDraftLayerDragStep step;
  final WebsiteHtmlDraftLayerDragMode mode;
  final Map<String, double>? values;
}

/// One of the picked block's photos ([fields], of the item stored at
/// [index] for a photo of a list), worked where it is: a click alone asks
/// for the editor's picker ([step] `null`, a store drawn before the photo
/// session); otherwise a step of its session, with its [token].
final class WebsiteHtmlDraftImage extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftImage(
    this.id,
    this.fields,
    this.index, {
    this.step,
    this.token,
    this.focal,
    this.alt,
    this.file,
  });

  final String id;
  final WebsiteImageFields fields;
  final int index;
  final WebsiteHtmlDraftImageStep? step;
  final String? token;

  /// Where the photo was framed ([WebsiteHtmlDraftImageStep.focal]): its
  /// focal point, as fractions of the photo.
  final ({double x, double y})? focal;

  /// Its description ([WebsiteHtmlDraftImageStep.alt]).
  final String? alt;

  /// The file dropped on it ([WebsiteHtmlDraftImageStep.file]).
  final WebsiteHtmlDraftImageFile? file;
}

/// A card of the picked block's list worked where the page draws it: the
/// item stored at [index] of [list], moved before or after the one stored
/// at [to] ([before]), duplicated, deleted, or followed by a new one.
final class WebsiteHtmlDraftItem extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftItem(
    this.id,
    this.list,
    this.index,
    this.action,
    this.token, {
    this.to,
    this.before,
  });

  final String id;
  final String list;
  final int index;
  final WebsiteHtmlDraftItemAction action;
  final String token;
  final int? to;
  final bool? before;
}

/// What is done to a card of a list on the page.
enum WebsiteHtmlDraftItemAction { move, duplicate, delete, add }

/// A choice of the picked block's «Fondo» or «Posición» menus on the page
/// (stage 4, 2026-12-10): [value] is a section tone (`band`), a layer's
/// opacity (0–1, of the slide stored at [index] of [list] when given) or a
/// position (`top-left`), written by the panel's own fields.
final class WebsiteHtmlDraftValue extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftValue(
    this.id,
    this.field,
    this.value,
    this.token, {
    this.list,
    this.index,
  });

  final String id;
  final WebsiteHtmlDraftValueField field;
  final Object value;
  final String token;
  final String? list;
  final int? index;
}

/// Which of the block's menus a [WebsiteHtmlDraftValue] comes from.
enum WebsiteHtmlDraftValueField { tone, veil, position }

/// The steps of a photo worked where it is: starting its session, choosing
/// another in the editor's picker, framing it, describing it, replacing it
/// with a file dropped on it, and leaving it.
enum WebsiteHtmlDraftImageStep { begin, pick, focal, alt, file, end, unknown }

/// A picture file dropped on a photo of the page: its name and its bytes.
final class WebsiteHtmlDraftImageFile {
  const WebsiteHtmlDraftImageFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;

  /// The most the page sends: what the store's picker prepares (15 MB).
  static const maxBytes = 15 * 1024 * 1024;

  /// The file the page sent (`{name, data}`, its bytes as a `data:` address
  /// of a picture), or `null` for anything else.
  static WebsiteHtmlDraftImageFile? fromPage(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final data = raw['data'];
    if (name is! String || name.trim().isEmpty || name.length > 200) {
      return null;
    }
    if (data is! String || data.length > maxBytes * 4 ~/ 3 + 128) return null;
    final match = RegExp(
      r'^data:image/(png|jpe?g|webp|gif|avif|heic|heif);base64,',
    ).firstMatch(data);
    if (match == null) return null;
    try {
      final bytes = base64Decode(data.substring(match.end));
      if (bytes.isEmpty || bytes.length > maxBytes) return null;
      return WebsiteHtmlDraftImageFile(name.trim(), bytes);
    } on FormatException {
      return null;
    }
  }
}

/// A click on a canvas layer of the picked block: layer [layer] of carousel
/// slide [slide] (its stored position), or of a canvas block's own canvas
/// (`null`).
final class WebsiteHtmlDraftLayer extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftLayer(this.id, this.slide, this.layer);

  final String id;
  final int? slide;
  final String layer;
}

/// The picked canvas layer let go («Listo» on its toolbar, a click on what
/// is behind it): the block stays picked.
final class WebsiteHtmlDraftLayerLeave extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftLayerLeave(this.id, this.slide);

  final String id;
  final int? slide;
}

enum WebsiteHtmlDraftLayerSetStep { begin, commit, cancel }

/// What the operator changes of the picked canvas layer in the page itself
/// (owner, 2026-12-10: a text of a composed slide gets the toolbar and the
/// writing every other text has): its words starting to be written
/// ([WebsiteHtmlDraftLayerSetStep.begin], for the page not to be drawn
/// under them), [values] to write as one step, or the words left as they
/// were.
final class WebsiteHtmlDraftLayerSet extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftLayerSet(
    this.id,
    this.slide,
    this.layer,
    this.step, {
    this.values,
  });

  final String id;
  final int? slide;
  final String layer;
  final WebsiteHtmlDraftLayerSetStep step;
  final Map<String, Object>? values;
}

/// The properties of a canvas layer a page may set, as it sent them
/// ([raw]): each of the kind the layer keeps it in; `null` if any is not
/// one, or there is none.
Map<String, Object>? websiteHtmlDraftLayerValues(Object? raw) {
  if (raw is! Map || raw.isEmpty || raw.length > 24) return null;
  bool within(Object? value, double low, double high) =>
      value is num && value.isFinite && value >= low && value <= high;
  final color = RegExp(r'^#(?:[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$');
  final values = <String, Object>{};
  for (final MapEntry(:key, :value) in raw.entries) {
    final fits = switch (key) {
      'text' => value is String && value.length <= 4000,
      'label' =>
        value is String && value.trim().isNotEmpty && value.length <= 200,
      'fontSize' => within(value, 1, 1000),
      'letterSpacing' => within(value, -200, 200),
      'lineHeight' => within(value, .5, 4),
      'radius' => within(value, 0, 1000),
      'fontWeight' => const {'w400', 'w500', 'w600', 'w700'}.contains(value),
      'fontStyle' => const {'normal', 'italic'}.contains(value),
      'decoration' => const {'none', 'underline'}.contains(value),
      'fontRole' => const {'heading', 'body'}.contains(value),
      'align' => const {'left', 'center', 'right'}.contains(value),
      'fit' => const {'cover', 'contain'}.contains(value),
      'uppercase' || 'underline' => value is bool,
      'color' ||
      'bgColor' ||
      'fgColor' ||
      'fillColor' =>
        value is String && color.hasMatch(value),
      'x' || 'y' => within(value, -20000, 20000),
      'w' || 'h' => within(value, 1, 20000),
      _ => false,
    };
    if (!fits || key is! String || value is! Object) return null;
    values[key] = value;
  }
  return values;
}

/// What of a layer of each kind a page may set
/// ([websiteHtmlDraftLayerValues]).
const websiteHtmlDraftLayerKeys = <String, Set<String>>{
  'text': {
    'text', 'fontSize', 'letterSpacing', 'lineHeight', 'fontWeight', //
    'fontStyle', 'decoration', 'fontRole', 'align', 'uppercase', 'color',
    'x', 'y', 'w', 'h',
  },
  'button': {
    'label', 'fontSize', 'letterSpacing', 'fontWeight', 'underline', //
    'uppercase', 'bgColor', 'fgColor', 'radius', 'x', 'y', 'w', 'h',
  },
  'shape': {'fillColor', 'radius', 'x', 'y', 'w', 'h'},
  'image': {'fit', 'radius', 'x', 'y', 'w', 'h'},
};

/// What a key does to the picked canvas layer, as on the canvas: Delete
/// removes it, ⌘D (Ctrl+D) duplicates it; or its toolbar: another photo for
/// one that is a photo.
enum WebsiteHtmlDraftLayerCommandKind { remove, duplicate, photo }

/// A key pressed in the page on the picked canvas layer of block [id] (of
/// carousel slide [slide], or the canvas block's own for `null`), for the
/// editor to remove or duplicate it.
final class WebsiteHtmlDraftLayerCommand extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftLayerCommand(
    this.id,
    this.slide,
    this.layer,
    this.command,
  );

  final String id;
  final int? slide;
  final String layer;
  final WebsiteHtmlDraftLayerCommandKind command;
}

/// Where [press] picks a layer of [block] (an editor block row): the
/// carousel slide and how many slides there are, or `slide: null` for a
/// canvas block's own canvas; `null` for a layer the block does not hold.
({int? slide, int count})? websiteHtmlDraftLayerPlace(
  Map<String, dynamic> block,
  WebsiteHtmlDraftLayer press,
) {
  final data = block['block_data'];
  if (data is! Map) return null;
  bool holds(Object? elements) =>
      elements is List &&
      elements.any((element) => element is Map && element['id'] == press.layer);
  switch ((block['block_type'] ?? block['type'] ?? '').toString()) {
    case 'carousel':
      // The slide's place in the stored list, as the page and the canvas's
      // commands address it: an entry that is not a slide keeps its place.
      final slides = data['slides'] is List ? data['slides'] as List : const [];
      final slide = press.slide;
      if (slide == null || slide >= slides.length) return null;
      final stored = slides[slide];
      if (stored is! Map || !holds(stored['elements'])) return null;
      return (slide: slide, count: slides.length);
    case 'canvas':
      if (press.slide != null || !holds(data['elements'])) return null;
      return (slide: null, count: 0);
  }
  return null;
}

/// A press on one of the picked block's buttons: its label, destination and
/// look to edit ([fields], of the item stored at [index] for a button of a
/// list), and where the page draws it, as fractions of its window.
final class WebsiteHtmlDraftButton extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftButton(
    this.id,
    this.fields,
    this.index,
    this.where, {
    this.step,
    this.token,
    this.action,
    this.href,
  });

  final String id;
  final WebsiteButtonFields fields;
  final int index;
  final ({double left, double top, double width, double height})? where;

  /// The step of the button written where it is; `null` for a page that
  /// asks for the editor's card instead.
  final WebsiteHtmlDraftButtonStep? step;

  /// The page's token for this button's session.
  final String? token;

  /// What to write ([WebsiteHtmlDraftButtonStep.commit] and
  /// [WebsiteHtmlDraftButtonStep.set]).
  final WebsiteActionValue? action;

  /// The destination it has now, for the picker
  /// ([WebsiteHtmlDraftButtonStep.pick]).
  final String? href;
}

/// The steps of a button written where it is: starting it, choosing its
/// destination in the editor's picker, writing it, leaving it as it was.
///
/// A button that is only picked (its frame and its toolbar over it) is
/// looked at (`look`: what it holds) and what its toolbar changes is
/// written as it changes (`set`), without holding the page.
enum WebsiteHtmlDraftButtonStep {
  begin,
  look,
  set,
  pick,
  commit,
  cancel,
  unknown
}

/// A carousel of the page turned to slide [index] with its arrows or dots.
final class WebsiteHtmlDraftSlide extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftSlide(this.id, this.index);

  final String id;
  final int index;
}

/// The steps of a text written where it is: starting it, writing it,
/// leaving it as it was, and choosing its link in the editor's picker.
///
/// A text that is only picked (its frame and its toolbar over it) is
/// looked at (`look`: what it holds) and what its toolbar changes is
/// written as it changes (`set`), without holding the page.
enum WebsiteHtmlDraftEditStep { begin, commit, cancel, link, look, set }

/// The steps of a drag of the page's handles (a block's height, a side of
/// its padding, the space after it): starting it, done with a value,
/// leaving it as it was, or a double click that takes it back (the height
/// to its content's, a padding to its default, the space to the theme's).
enum WebsiteHtmlDraftHeightStep { begin, commit, cancel, reset }

WebsiteHtmlDraftHeightStep? _dragStep(Object? phase) => switch (phase) {
      'begin' => WebsiteHtmlDraftHeightStep.begin,
      'commit' => WebsiteHtmlDraftHeightStep.commit,
      'cancel' => WebsiteHtmlDraftHeightStep.cancel,
      'reset' => WebsiteHtmlDraftHeightStep.reset,
      _ => null,
    };

/// Which of the picked block's paddings a drag moves: one side, or both
/// at once (⌥, or Alt).
enum WebsiteHtmlDraftPaddingSide { top, bottom, both }

/// The operator dragging one of the picked block's paddings in the page
/// ([side]; done at [value] CSS px), as the panel's «Relleno» writes it.
final class WebsiteHtmlDraftPadding extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftPadding(this.id, this.step, this.side, [this.value]);

  final String id;
  final WebsiteHtmlDraftHeightStep step;
  final WebsiteHtmlDraftPaddingSide side;
  final double? value;
}

/// The operator dragging the space after the picked block, on its seam in
/// the page (done at [value] CSS px), as the canvas's spacer writes it.
final class WebsiteHtmlDraftGap extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftGap(this.id, this.step, [this.value]);

  final String id;
  final WebsiteHtmlDraftHeightStep step;
  final double? value;
}

/// The operator dragging the picked Text's sides in the page, both at once
/// (done at [value] CSS px), as the panel's «Ancho máximo» writes it (stage
/// 5, 2026-12-10).
final class WebsiteHtmlDraftWidth extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftWidth(this.id, this.step, [this.value]);

  final String id;
  final WebsiteHtmlDraftHeightStep step;
  final double? value;
}

/// The operator dragging one of the sizes of a block's design in the page
/// (`WebsiteBlockMeasure`): its [field], done at [value], as the panel's
/// control of the same field writes it.
final class WebsiteHtmlDraftMeasure extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftMeasure(this.id, this.field, this.step, [this.value]);

  final String id;
  final String field;
  final WebsiteHtmlDraftHeightStep step;
  final double? value;
}

/// A link followed in «Ver como cliente»: where the visitor's browser would
/// go from the page on screen ([href], absolute).
final class WebsiteHtmlDraftVisit extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftVisit(this.href);

  final String href;
}

/// Where the page is scrolled to ([y] CSS px), told on the ERP on the web,
/// where the editor cannot read a frame of another origin: the next
/// drawing of the same page opens there (R-51).
final class WebsiteHtmlDraftScroll extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftScroll(this.y);

  final int y;
}

enum WebsiteHtmlDraftSide { before, after }

/// The picked block dragged in the page to the [side] of block [anchor].
final class WebsiteHtmlDraftMove extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftMove(this.id, this.anchor, this.side);

  final String id;
  final String anchor;
  final WebsiteHtmlDraftSide side;
}

/// The operator dragging the picked block's height handle: starting, done
/// at [value] CSS px (the canvas's logical px), leaving it, or asking for
/// the content's own height back.
final class WebsiteHtmlDraftHeight extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftHeight(this.id, this.step, [this.value, this.words]);

  final String id;
  final WebsiteHtmlDraftHeightStep step;
  final double? value;

  /// The size of the words on a block whose words grow with its height.
  final double? words;
}

/// The operator dragging the edge of a block whose content has a size of
/// its own (logos, tiles, photos, the map): starting, done at [value] times
/// its design's size, leaving it, or asking for the design's size back.
final class WebsiteHtmlDraftScale extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftScale(this.id, this.step, [this.value]);

  final String id;
  final WebsiteHtmlDraftHeightStep step;
  final double? value;
}

/// The operator writing one of block [id]'s texts where it is drawn: asking
/// to start, done with [text], or leaving it as it was.
final class WebsiteHtmlDraftEdit extends WebsiteHtmlDraftMessage {
  const WebsiteHtmlDraftEdit(
    this.id,
    this.field,
    this.step,
    this.token, [
    this.text,
    this.formatting,
  ]);

  final String id;
  final WebsiteHtmlDraftTextField field;
  final WebsiteHtmlDraftEditStep step;
  final String? text;

  /// The page's name for this one edit: the answers carry it back, and a
  /// commit or cancel for another edit is not this one's.
  final String token;

  /// What the page's toolbar changed in the text's formatting, with a
  /// commit (`{bold: true, fontSize: 32}`); `null` when nothing.
  final Map<String, Object?>? formatting;
}

/// One text of a block as the store's HTML server marks it for the editor
/// (`data-edit-text`, `BlockRenderContext.editText`): the keys of its field
/// and, for an item of a list, the list's keys and the item's position —
/// the same field the Flutter canvas's `WebsiteInlineTextSlot` names.
class WebsiteHtmlDraftTextField {
  const WebsiteHtmlDraftTextField({
    required this.spec,
    required this.keys,
    this.collectionKeys = const [],
    this.index = 0,
  });

  /// `title`, `subtitle,description`, `question@items#2`: field keys, then
  /// `@` the list's keys and `#` the item's position; or, of the site's
  /// header and footer, where it is kept (`footLink@menu#…`). Anything else
  /// is not a field (`null`).
  static WebsiteHtmlDraftTextField? parse(String spec) {
    if (spec.length > 200) return null;
    final key = RegExp(r'^[A-Za-z][A-Za-z0-9_]*$');
    List<String>? names(String raw) {
      final parts = raw.split(',');
      return parts.every(key.hasMatch) ? parts : null;
    }

    final at = spec.indexOf('@');
    if (at < 0) {
      final keys = names(spec);
      return keys == null
          ? null
          : WebsiteHtmlDraftTextField(spec: spec, keys: keys);
    }
    // One of the header's or the footer's, with where it is kept.
    if (WebsiteSiteTextPlace.of(spec) != null) {
      final keys = names(spec.substring(0, at));
      return keys == null
          ? null
          : WebsiteHtmlDraftTextField(spec: spec, keys: keys);
    }
    final hash = spec.indexOf('#', at);
    if (hash < 0) return null;
    final keys = names(spec.substring(0, at));
    final collection = names(spec.substring(at + 1, hash));
    final index = int.tryParse(spec.substring(hash + 1));
    if (keys == null || collection == null || index == null || index < 0) {
      return null;
    }
    return WebsiteHtmlDraftTextField(
      spec: spec,
      keys: keys,
      collectionKeys: collection,
      index: index,
    );
  }

  final String spec;
  final List<String> keys;
  final List<String> collectionKeys;
  final int index;
}

/// The page's messages signed with [nonce], the one the view gave its page:
/// a message from any other window is ignored. Empty on the other
/// platforms.
Stream<WebsiteHtmlDraftMessage> websiteHtmlDraftPicks(String nonce) =>
    websiteHtmlDraftPicksImpl(nonce);

/// Calls the page's [call] with [arguments] in the ERP on the web, where the
/// page is a frame of another origin: a message signed with [nonce] to the
/// page that said it is ready. `false` before then, and on other platforms.
bool websiteHtmlDraftTell(String nonce, String call, List<Object?> arguments) =>
    websiteHtmlDraftTellImpl(nonce, call, arguments);

/// Lets the frame [frameId] of the ERP on the web take the pointer, or not.
///
/// Flutter's web engine leaves every platform view open to the pointer
/// (`pointer-events: auto` on its slot), whatever Flutter draws over it: the
/// browser hands a touch or a click to the frame before Flutter sees it.
/// With a sheet, a dialog or a menu of the editor open over the view, a
/// touch there selected a block of the page instead (iPhone Safari,
/// 2026-10-08: the «Vista» sheet could be neither used nor closed). Taken
/// off, the touch falls on the view's slot, reaches Flutter and Flutter
/// hit-tests it like any other. On the desktop and the phone the native view
/// is drawn under Flutter's own layers and nothing is needed.
void websiteHtmlDraftFramePointer(String frameId, {required bool takes}) =>
    websiteHtmlDraftFramePointerImpl(frameId, takes: takes);

/// Where what is dragged from «Agregar» would land on the page of the
/// «Vista HTML», as the page answers it (`vbDraftDrop`): the pointer is the
/// editor's, so it is the editor that asks.
sealed class WebsiteHtmlDraftLanding {
  const WebsiteHtmlDraftLanding();

  /// The page's [answer]; `null` where nothing lands, or for anything else.
  static WebsiteHtmlDraftLanding? parse(Object? answer) {
    if (answer is! String || answer.isEmpty || answer.length > 400) return null;
    final Object? said;
    try {
      said = jsonDecode(answer);
    } on FormatException {
      return null;
    }
    if (said is! Map) return null;
    switch (said['seam']) {
      case [final String anchor, final String side]
          when anchor.isNotEmpty && (side == 'before' || side == 'after'):
        return WebsiteHtmlDraftSeam(anchor, after: side == 'after');
    }
    switch (said['layer']) {
      case [final String id, final Object? slide, final num x, final num y]
          when id.isNotEmpty &&
              (slide == null || slide is int && slide >= 0) &&
              x.isFinite &&
              y.isFinite:
        return WebsiteHtmlDraftPoint(
          id,
          slide as int?,
          x.toDouble(),
          y.toDouble(),
        );
    }
    return null;
  }
}

/// Before or after the section [anchor] of the page.
final class WebsiteHtmlDraftSeam extends WebsiteHtmlDraftLanding {
  const WebsiteHtmlDraftSeam(this.anchor, {required this.after});

  final String anchor;
  final bool after;

  /// Its place among the page's sections, whose ids are [ids] in order; the
  /// end for one that is no longer there.
  int indexIn(List<String> ids) {
    final at = ids.indexOf(anchor);
    return at < 0 ? ids.length : (after ? at + 1 : at);
  }
}

/// A point of the composition of block [id] (of its slide [slide], or a free
/// design's own for `null`), in the units it is designed in.
final class WebsiteHtmlDraftPoint extends WebsiteHtmlDraftLanding {
  const WebsiteHtmlDraftPoint(this.id, this.slide, this.x, this.y);

  final String id;
  final int? slide;
  final double x;
  final double y;
}
