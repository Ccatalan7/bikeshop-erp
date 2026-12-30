import 'dart:convert';

import 'package:vinabike_erp/shared/services/form_drafts/document_draft_store.dart';

/// Lo que quedaría en el equipo, sin equipo. Pasa por texto como el de verdad.
class MemoryDocumentDrafts implements DocumentDraftStore {
  final Map<String, Map<String, dynamic>> saved = {};

  DocumentDraft? of(String userId, String key) =>
      DocumentDraft.fromJson(saved['$userId|$key']);

  @override
  Future<DocumentDraft?> read(String userId, String key) async =>
      of(userId, key);

  @override
  Future<List<DocumentDraft>> list(String userId, String keyPrefix) async => [
        for (final raw in saved.values)
          if (DocumentDraft.fromJson(raw) case final draft?)
            if (draft.userId == userId && draft.key.startsWith(keyPrefix))
              draft,
      ];

  @override
  Future<void> write(DocumentDraft draft) async =>
      saved['${draft.userId}|${draft.key}'] =
          jsonDecode(jsonEncode(draft.toJson())) as Map<String, dynamic>;

  @override
  Future<void> remove(String userId, String key) async =>
      saved.remove('$userId|$key');
}
