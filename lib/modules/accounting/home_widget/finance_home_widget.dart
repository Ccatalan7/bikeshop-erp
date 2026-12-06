import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/current_user_profile_service.dart';
import '../models/dashboard_metrics.dart';
import '../services/financial_projection_refresh_coordinator.dart';
import '../services/financial_reports_service.dart';

/// El widget de Vinabike en la pantalla de inicio del teléfono: lo que entró
/// y lo que salió en el mes en curso, y los últimos 12 meses en barras.
///
/// En Android lo dibuja `FinanceWidget.kt` con lo que la app le pasa por el
/// canal `com.vinabike.erp/home_widget`; en las demás plataformas no hay.
abstract class FinanceHomeWidget {
  /// Le pasa al widget [snapshot], el JSON de [financeWidgetSnapshot]; null
  /// lo vacía (sesión cerrada o sin acceso a la contabilidad).
  Future<void> show(String? snapshot);

  /// Si la pantalla de inicio acepta que la app le ofrezca el widget.
  Future<bool> canPin();

  /// Le pide a la pantalla de inicio agregar el widget; ella lo confirma.
  Future<bool> pin();
}

/// El lado del teléfono, por el canal que responde `MainActivity.kt`.
class PlatformFinanceHomeWidget implements FinanceHomeWidget {
  static const channelName = 'com.vinabike.erp/home_widget';
  static const _channel = MethodChannel(channelName);

  @override
  Future<void> show(String? snapshot) =>
      _channel.invokeMethod<void>('show', snapshot);

  @override
  Future<bool> canPin() => _asks('canPin');

  @override
  Future<bool> pin() => _asks('pin');

  Future<bool> _asks(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// El widget de esta plataforma, o null donde no hay (web, escritorio, iOS).
FinanceHomeWidget? financeHomeWidgetForPlatform() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? PlatformFinanceHomeWidget()
        : null;

const _monthNames = <String>[
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

const _monthShort = <String>[
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// Pesos en corto para un widget: «$31,5 M», «$850 mil», «$4.500».
String compactClp(num value) {
  final negative = value < 0;
  final magnitude = value.abs();
  String body;
  if (magnitude >= 999500) {
    final millions = magnitude / 1000000;
    final decimals = millions >= 100 ? 0 : 1;
    body = '\$${millions.toStringAsFixed(decimals).replaceAll('.', ',')} M';
    body = body.replaceAll(',0 M', ' M');
  } else if (magnitude >= 1000) {
    body = '\$${(magnitude / 1000).round()} mil';
  } else {
    body = '\$${_thousands(magnitude.round())}';
  }
  return negative ? '−$body' : body;
}

String _thousands(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

/// «+$720 mil», «−$110 mil».
String _signed(num value) =>
    value >= 0 ? '+${compactClp(value)}' : compactClp(value);

/// Lo que el widget muestra, armado acá para que el lado nativo sólo dibuje.
///
/// [series] son los meses del gráfico del Inicio con su base por defecto
/// (`get_income_expense_timeseries`, 12 meses, flujo de efectivo); el último
/// es el mes en curso. Las claves las lee `FinanceSnapshot.parse` en
/// `FinanceWidget.kt`; la prueba `finance_home_widget_test.dart` las mantiene
/// iguales en los dos lados.
Map<String, Object?> financeWidgetSnapshot(
  List<MonthlyIncomeExpensePoint> series, {
  required DateTime now,
}) {
  final months = [...series]
    ..sort((a, b) => a.periodStart.compareTo(b.periodStart));
  final income = months.fold<double>(0, (sum, m) => sum + m.income);
  final expense = months.fold<double>(0, (sum, m) => sum + m.expense);
  final net = income - expense;
  final current = months.isEmpty ? null : months.last;
  final name =
      current == null ? '' : _monthNames[current.periodStart.month - 1];
  final label =
      name.isEmpty ? '' : '${name[0].toUpperCase()}${name.substring(1)}';
  final monthIncome = current?.income ?? 0;
  final monthExpense = current?.expense ?? 0;
  final monthNet = monthIncome - monthExpense;
  final span = 'Últimos ${months.length} meses';
  return {
    'v': 2,
    'at': _isoWithOffset(now),
    'label': label,
    'net_text': _signed(monthNet),
    'sub': 'Entró ${compactClp(monthIncome)} · '
        'Salió ${compactClp(monthExpense)}',
    'year_label': span,
    'year': [
      {'v': compactClp(income), 'l': 'Entró'},
      {'v': compactClp(expense), 'l': 'Salió'},
      if (net >= 0)
        {'v': _signed(net), 'l': 'Quedó'}
      else
        {'v': compactClp(net.abs()), 'l': 'Faltó'},
    ],
    'described': '$label: entró ${compactClp(monthIncome)} y salió '
        '${compactClp(monthExpense)}, resultado ${_signed(monthNet)}. '
        '$span: entró ${compactClp(income)} y salió ${compactClp(expense)}.',
    'words': {
      'in': 'Entró',
      'out': 'Salió',
      'yesterday': 'ayer',
      'month_short': _monthShort,
    },
    'months': [
      for (final month in months)
        {
          's': _monthNames[month.periodStart.month - 1][0].toUpperCase(),
          'i': month.income.roundToDouble(),
          'e': month.expense.roundToDouble(),
        },
    ],
  };
}

String _isoWithOffset(DateTime value) {
  final offset = value.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final hours = offset.inHours.abs().toString().padLeft(2, '0');
  final minutes = (offset.inMinutes.abs() % 60).toString().padLeft(2, '0');
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
      '${two(local.day)}T${two(local.hour)}:${two(local.minute)}:'
      '${two(local.second)}$sign$hours:$minutes';
}

/// Mantiene el widget al día desde cualquier pantalla: al abrir la app, al
/// volver a ella, y cuando cambia una venta, un gasto o un pago (los mismos
/// avisos que refrescan el Inicio). Lo vacía al cerrar la sesión o si la
/// cuenta no tiene acceso a la contabilidad.
class FinanceHomeWidgetSync extends StatefulWidget {
  const FinanceHomeWidgetSync({
    super.key,
    required this.child,
    this.homeWidget,
  });

  final Widget child;

  /// El widget a mantener; por defecto el de la plataforma (Android).
  final FinanceHomeWidget? homeWidget;

  @override
  State<FinanceHomeWidgetSync> createState() => _FinanceHomeWidgetSyncState();
}

class _FinanceHomeWidgetSyncState extends State<FinanceHomeWidgetSync>
    with WidgetsBindingObserver {
  /// Un cambio de plata espera esto antes de releer, por si vienen varios.
  static const _settle = Duration(seconds: 8);

  /// Al volver a la app no se relee si lo último tiene menos que esto.
  static const _fresh = Duration(minutes: 10);

  FinanceHomeWidget? _home;
  StreamSubscription<AuthState>? _auth;
  StreamSubscription<FinancialProjectionRefreshSignal>? _signals;
  Timer? _pending;
  DateTime? _lastRead;
  String? _written;
  bool _wroteOnce = false;
  bool _reading = false;
  bool _readAgain = false;

  @override
  void initState() {
    super.initState();
    _home = widget.homeWidget ?? financeHomeWidgetForPlatform();
    if (_home == null) return;
    WidgetsBinding.instance.addObserver(this);
    try {
      _auth = Supabase.instance.client.auth.onAuthStateChange.listen((state) {
        if (state.event == AuthChangeEvent.signedOut) {
          _clear();
        } else if (state.event == AuthChangeEvent.signedIn) {
          _schedule(const Duration(seconds: 4));
        }
      });
    } catch (_) {
      // Sin Supabase (pruebas): sólo los avisos de plata.
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _signals = context
            .read<FinancialProjectionRefreshCoordinator>()
            .signals
            .listen((_) => _schedule(_settle));
      } on ProviderNotFoundException {
        // Sin coordinador no hay avisos: queda abrir y volver a la app.
      }
      _schedule(const Duration(seconds: 6));
    });
  }

  @override
  void dispose() {
    _pending?.cancel();
    _auth?.cancel();
    _signals?.cancel();
    if (_home != null) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final last = _lastRead;
    if (last == null || DateTime.now().difference(last) >= _fresh) {
      _schedule(const Duration(seconds: 2));
    }
  }

  void _schedule(Duration delay) {
    _pending?.cancel();
    _pending = Timer(delay, _read);
  }

  Future<void> _read() async {
    if (!mounted || _home == null) return;
    if (_reading) {
      _readAgain = true;
      return;
    }
    if (!_signedIn()) {
      await _clear();
      return;
    }
    if (_profileDenies()) {
      await _clear();
      return;
    }
    _reading = true;
    try {
      final series = await context
          .read<FinancialReportsService>()
          .getIncomeExpenseTimeseries(months: 12, isCashFlow: true);
      _lastRead = DateTime.now();
      if (series.isEmpty) return;
      await _write(
          jsonEncode(financeWidgetSnapshot(series, now: DateTime.now())));
    } on PostgrestException catch (error) {
      if (error.code == '42501') await _clear();
    } on ProviderNotFoundException {
      // La app sin reportes financieros (pruebas): nada que mostrar.
    } catch (error) {
      debugPrint('📱 [FinanceHomeWidget] No se pudo leer: $error');
    } finally {
      _reading = false;
      if (_readAgain) {
        _readAgain = false;
        _schedule(_settle);
      }
    }
  }

  bool _signedIn() {
    try {
      return Supabase.instance.client.auth.currentSession != null;
    } catch (_) {
      return false;
    }
  }

  bool _profileDenies() {
    try {
      final profile = context.read<CurrentUserProfileService>().profile;
      return profile != null && !profile.canAccessAccounting;
    } on ProviderNotFoundException {
      return false;
    }
  }

  Future<void> _write(String? snapshot) async {
    final home = _home;
    if (home == null || (_wroteOnce && snapshot == _written)) return;
    try {
      await home.show(snapshot);
      _written = snapshot;
      _wroteOnce = true;
    } catch (error) {
      debugPrint('📱 [FinanceHomeWidget] No se pudo pasar al widget: $error');
    }
  }

  Future<void> _clear() async {
    _pending?.cancel();
    _lastRead = null;
    await _write(null);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
