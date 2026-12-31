import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/unsaved_work.dart';
import '../models/store_photos.dart';
import 'store_photos_service.dart';

/// Lo que se está mandando: la foto a la vista, y si no llegó.
typedef StorePhotoSending = ({Uint8List jpeg, bool failed});

/// Las fotos que le faltan a la tienda: las de hoy y lo que va subiendo.
///
/// Vive fuera de la página: quien sale con una sin subir la encuentra al volver,
/// con su «Reintentar».
class StorePhotosController extends ChangeNotifier {
  StorePhotosController({StorePhotosService? service})
      : _service = service ?? StorePhotosService() {
    UnsavedWork.watch(
        this, () => _parcels.isNotEmpty || _shopSending.isNotEmpty,
        lostAs: () => 'Fotos para la tienda');
  }

  /// La de quien está usando este equipo.
  static StorePhotosController get shared {
    String? account;
    try {
      account = Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      // Sin sesión todavía.
    }
    return _byAccount.putIfAbsent(account, StorePhotosController.new);
  }

  static final _byAccount = <String?, StorePhotosController>{};

  final StorePhotosService _service;
  StorePhotoList? _list;
  Object? _error;
  bool _loading = false, _loadingMore = false, _more = false;
  bool _disposed = false;
  int _reads = 0;

  /// En el orden en que aparecieron: la que se resuelve no salta de lugar.
  final _items = <String, StorePhotoItem>{};
  final _parcels = <String, StorePhotoParcel>{};
  final _failed = <String>{};

  /// «No está» o «Deshacer» en camino.
  final _marking = <String>{};

  Map<ShopPhoto, String> _shop = const {};
  final _shopTaken = <ShopPhoto, Uint8List>{};
  final _shopSending = <ShopPhoto, StorePhotoSending>{};

  bool get isLoading => _loading;
  bool get isLoadingMore => _loadingMore;

  /// Por qué no hay nada que mostrar.
  Object? get error => _list == null ? _error : null;
  bool get isReady => _list != null;
  List<StorePhotoItem> get items => _items.values.toList();
  int get waiting => _list?.waiting ?? 0;
  bool get offersShop => _list?.offersShop ?? false;

  /// Cuántas quedan de las que están a la vista.
  int get left => _items.values
      .where((item) => item.outcome == null && !_parcels.containsKey(item.id))
      .length;

  /// Cuántas más hay para quien quiera seguir.
  int get others => waiting - left < 0 ? 0 : waiting - left;

  StorePhotoSending? sendingOf(StorePhotoItem item) =>
      switch (_parcels[item.id]) {
        final parcel? => (jpeg: parcel.jpeg, failed: _failed.contains(item.id)),
        null => null,
      };
  bool isMarking(StorePhotoItem item) => _marking.contains(item.id);

  String? shopPhotoOf(ShopPhoto photo) => _shop[photo];
  Uint8List? shopTakenOf(ShopPhoto photo) => _shopTaken[photo];
  StorePhotoSending? shopSendingOf(ShopPhoto photo) => _shopSending[photo];

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    UnsavedWork.release(this);
    super.dispose();
  }

  Future<void> load() async {
    final read = ++_reads;
    _loading = true;
    _notify();
    try {
      final list = await _service.load(more: _more);
      if (read != _reads || _disposed) return;
      _put(list, asked: !_more);
      _error = null;
      if (list.offersShop && _shop.isEmpty) unawaited(_loadShop());
    } catch (error) {
      if (read != _reads || _disposed) return;
      debugPrint('[StorePhotos] $error');
      _error = error;
    }
    _loading = false;
    _notify();
  }

  /// Otras, para quien terminó las de hoy y quiere seguir.
  Future<bool> more() async {
    if (_loadingMore) return true;
    final read = ++_reads;
    _loadingMore = true;
    _notify();
    var loaded = true;
    try {
      final list = await _service.load(more: true);
      if (read == _reads && !_disposed) {
        _more = true;
        _put(list, asked: true);
      }
    } catch (error) {
      debugPrint('[StorePhotos] more: $error');
      loaded = false;
    }
    _loadingMore = false;
    _notify();
    return loaded;
  }

  /// [asked] es que alguien abrió la página o pidió otras. Al ponerse al día sola,
  /// una lista que ya se está trabajando no crece.
  void _put(StorePhotoList list, {required bool asked}) {
    _list = list;
    final taken = {for (final item in list.taken) item.id: item};
    final waiting = {for (final item in list.items) item.id: item};
    _items.removeWhere((id, _) =>
        !taken.containsKey(id) &&
        !waiting.containsKey(id) &&
        !_parcels.containsKey(id));
    for (final item in [...list.taken, ...list.items]) {
      if (!asked &&
          !taken.containsKey(item.id) &&
          !_items.containsKey(item.id)) {
        continue;
      }
      final here = _items[item.id]?.outcome;
      _items[item.id] =
          here?.taken != null && here?.imageUrl == item.outcome?.imageUrl
              ? item.withOutcome(item.outcome!.takenHere(here!.taken!))
              : item;
    }
  }

  void _resolve(StorePhotoItem item, StorePhotoOutcome? outcome) {
    final before = _items[item.id]?.outcome;
    _items[item.id] = item.withOutcome(outcome);
    final list = _list;
    if (list == null || (before == null) == (outcome == null)) return;
    final waiting = list.waiting + (outcome == null ? 1 : -1);
    _list = StorePhotoList(
      items: list.items,
      taken: list.taken,
      waiting: waiting < 0 ? 0 : waiting,
      offersShop: list.offersShop,
    );
  }

  /// La que se eligió: sube sola, y mientras tanto se puede sacar la que sigue.
  Future<void> use(StorePhotoItem item, Uint8List jpeg) {
    _parcels[item.id] =
        StorePhotoParcel(jpeg, replaces: item.outcome?.imageUrl);
    return _send(item);
  }

  Future<void> retry(StorePhotoItem item) =>
      _failed.contains(item.id) ? _send(item) : Future.value();

  Future<void> _send(StorePhotoItem item) async {
    final parcel = _parcels[item.id];
    if (parcel == null) return;
    _failed.remove(item.id);
    _notify();
    try {
      final outcome = await _service.save(item, parcel);
      if (!identical(_parcels[item.id], parcel)) return;
      _parcels.remove(item.id);
      _resolve(
          item, outcome.hadPhoto ? outcome : outcome.takenHere(parcel.jpeg));
    } catch (error) {
      debugPrint('[StorePhotos] ${item.id}: $error');
      if (!identical(_parcels[item.id], parcel)) return;
      _failed.add(item.id);
    }
    _notify();
  }

  /// «No está», o «Deshacer». Falso si no se anotó.
  Future<bool> markMissing(StorePhotoItem item, {bool missing = true}) async {
    if (!_marking.add(item.id)) return true;
    _notify();
    var marked = true;
    try {
      await _service.markMissing(item, missing: missing);
      _resolve(item, missing ? const StorePhotoOutcome.missing() : null);
    } catch (error) {
      debugPrint('[StorePhotos] missing ${item.id}: $error');
      marked = false;
    }
    _marking.remove(item.id);
    _notify();
    return marked;
  }

  // ── El local ──────────────────────────────────────────────────────────────

  Future<void> _loadShop() async {
    try {
      final found = await _service.shopPhotos();
      _shop = {...found, ..._shop};
      _notify();
    } catch (error) {
      // Se puede sacar igual: sólo no se ve la que hay.
      debugPrint('[StorePhotos] shop: $error');
    }
  }

  Future<void> useShop(ShopPhoto photo, Uint8List bytes) async {
    if (_shopSending[photo] case final sending? when !sending.failed) return;
    _shopSending[photo] = (jpeg: bytes, failed: false);
    _notify();
    try {
      final url = await _service.saveShopPhoto(photo, bytes);
      _shop = {..._shop, photo: url};
      _shopTaken[photo] = bytes;
      _shopSending.remove(photo);
    } catch (error) {
      debugPrint('[StorePhotos] ${photo.fileStem}: $error');
      _shopSending[photo] = (jpeg: bytes, failed: true);
    }
    _notify();
  }

  /// Avisa cuando algo cambia en los productos: en el computador, lo que se saca
  /// con el teléfono aparece solo.
  Future<AsyncCallback> follow() => _service.follow(() {
        if (!_loading && !_loadingMore) unawaited(load());
      });
}
