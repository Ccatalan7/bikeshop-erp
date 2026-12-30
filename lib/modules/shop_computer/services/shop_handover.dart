import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/auth_service.dart';
import '../../../shared/services/network/connection_status.dart';
import '../../../shared/services/network/unsaved_changes_journal.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/unsaved_work.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/widgets/quick_sale_panel.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../pos/services/pos_service.dart';
import '../models/shop_computer.dart';
import 'shop_computer_controller.dart';

/// Se está cobrando una venta: la cuenta no cambia a la mitad.
class ShopStillSaving implements Exception {
  const ShopStillSaving();
}

/// El ERP cuando el computador del taller cambia de persona: lo de quien se va queda
/// guardado a su nombre, y vuelve cuando entra de nuevo.
class ErpShopHandover implements ShopHandover {
  ErpShopHandover(this._context);

  final BuildContext _context;

  /// Cuánto se espera a que termine lo que se está guardando, y a que la app sepa qué
  /// puede hacer quien entró.
  static const patience = Duration(seconds: 12);
  static const _quiet = Duration(milliseconds: 400);

  /// La barra derecha como la dejó cada uno, mientras la app siga abierta.
  final Map<String, RightToolbarPlace> _places = {};

  @override
  List<String> wouldLose() => UnsavedWork.namesLost;

  @override
  Future<void> leave(String userId) async {
    final workspaces = _context.read<WorkspaceManager>();
    await _untilSaved(_context.read<POSService>());
    await workspaces.rememberForShift();
    AuthService.changingShift = true;
  }

  /// Un guardado de varios pasos que terminara con la otra cuenta quedaría a medias o a
  /// nombre de quien no fue.
  Future<void> _untilSaved(POSService register) async {
    final give = DateTime.now().add(patience);
    DateTime? quietSince;
    while (true) {
      final charging = register.isProcessingSale || QuickSalePanel.isCharging;
      final busy = charging ||
          UnsavedChangesJournal.instance.hasWritesInFlight ||
          ConnectionStatus.instance.writesInFlight > 0;
      final now = DateTime.now();
      if (busy) {
        quietSince = null;
      } else {
        quietSince ??= now;
        if (now.difference(quietSince) >= _quiet) return;
      }
      if (now.isAfter(give)) {
        // Lo que no llega por un corte queda en «Sin guardar», a su nombre. Una venta a
        // medio cobrar, no.
        if (charging) throw const ShopStillSaving();
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
  }

  @override
  Future<void> left(String userId) async {
    if (!_context.mounted) return;
    _places[userId] = _context.read<RightToolbarService>().takePlace();
    await _context.read<POSService>().keepFor(userId);
  }

  @override
  Future<void> settle(String userId) async {
    final auth = _context.read<AuthService>();
    final workspaces = _context.read<WorkspaceManager>();
    final register = _context.read<POSService>();
    final give = DateTime.now().add(patience);
    while (!auth.isReadyFor(userId) && DateTime.now().isBefore(give)) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    AuthService.changingShift = false;
    try {
      await register.bringBack(userId);
    } catch (error) {
      // Un carrito que no se pudo leer no deja a nadie afuera.
      debugPrint('No volvió el carrito: ${error.runtimeType}');
    }
    await workspaces.setSessionIdentity(userId);
    await workspaces.browserSessionReady;
  }

  @override
  void arrive(ShopPerson person, ShopEntry how) {
    if (!_context.mounted) return;
    final toolbar = _context.read<RightToolbarService>();
    final place = _places.remove(person.userId);
    if (place != null) toolbar.restorePlace(place);
    final tool = place?.tool;
    if (how == ShopEntry.touch && tool != null && tool != ToolbarTool.kiosk) {
      return;
    }
    // Quien llega parte por lo que hay que hacer.
    if (how != ShopEntry.touch) {
      _context.read<AgentTodayController?>()?.welcome(person.firstName);
    }
    toolbar.openAssistant(tab: AssistantTab.today);
  }

  @override
  void stay() => AuthService.changingShift = false;
}
