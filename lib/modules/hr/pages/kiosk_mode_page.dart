import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';
import 'package:vinabike_erp/shared/utils/shop_time.dart';
import 'dart:async';

import '../models/staff_clock.dart';
import '../services/hr_service.dart';
import '../widgets/forgotten_exit_dialog.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../ai_assistant/services/agent_today_controller.dart';
import '../../shop_computer/services/shop_computer_controller.dart';
import '../../shop_computer/widgets/shop_clock_panel.dart';
import '../../tasks/widgets/today_check_out_dialog.dart';

/// El reloj control: tocar a la persona marca su entrada o su salida.
///
/// Sirve con la cuenta de cualquiera del taller, en el computador o en su
/// teléfono. A quién puede marcar cada una lo decide la base
/// (`staff_clock_v1`), y la hora también.
class KioskModePage extends StatefulWidget {
  final bool embedded;
  final bool compact;
  final VoidCallback? onClose;

  const KioskModePage({
    super.key,
    this.embedded = false,
    this.compact = false,
    this.onClose,
  });

  @override
  State<KioskModePage> createState() => _KioskModePageState();
}

class _KioskModePageState extends State<KioskModePage> {
  List<ClockPerson> _people = const [];
  bool _isLoading = true;
  bool _failed = false;
  bool _marking = false;
  String _searchQuery = '';
  StreamSubscription<void>? _changes;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Antes se releía cada minuto, con la lista en blanco mientras tanto.
      _changes = context.read<HRService>().clockChanges().listen((_) {
        if (mounted) unawaited(_load());
      });
      unawaited(_load());
    });
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final people = await context.read<HRService>().getClockPeople();
      if (!mounted) return;
      setState(() {
        _people = people;
        _isLoading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      // Con la lista a la vista se sigue pudiendo marcar.
      setState(() {
        _isLoading = false;
        _failed = _people.isEmpty;
      });
    }
  }

  void _retry() {
    setState(() {
      _isLoading = true;
      _failed = false;
    });
    unawaited(_load());
  }

  void _say(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        persist: false,
        action: action,
        duration: Duration(seconds: action == null ? 3 : 8),
      ));
  }

  Future<void> _handleTap(ClockPerson person) async {
    // No marcó su salida otro día: se cierra con la entrada de hoy.
    if (person.forgot case final forgot?) {
      final answer = await askForgottenExit(
        context,
        name: person.firstName,
        forgot: forgot,
      );
      if (answer == null || !mounted) return;
      await _mark(person, leaving: false, leftAt: answer.leftAt);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _ConfirmationDialog(
        person: person,
        isCheckingOut: person.isIn,
      ),
    );
    if (confirmed != true || !mounted) return;
    await _mark(person, leaving: person.isIn);
  }

  Future<void> _mark(
    ClockPerson person, {
    required bool leaving,
    DateTime? leftAt,
  }) async {
    if (_marking) return;
    setState(() => _marking = true);
    final ClockMark mark;
    try {
      mark = await context
          .read<HRService>()
          .markClock(person.employeeId, leaving: leaving, leftAt: leftAt);
    } catch (_) {
      if (!mounted) return;
      _say(
        leaving ? 'No se registró la salida' : 'No se registró la entrada',
        action: SnackBarAction(
          label: 'Reintentar',
          onPressed: () {
            if (mounted) {
              unawaited(_mark(person, leaving: leaving, leftAt: leftAt));
            }
          },
        ),
      );
      return;
    } finally {
      if (mounted) setState(() => _marking = false);
    }
    if (!mounted) return;

    final at = mark.at?.toLocal();
    if (at == null) {
      _say('${person.firstName} no tenía la entrada marcada');
    } else if (leaving) {
      // Lo que queda se le deja a quien sigue, con la salida ya marcada.
      if (TodayCheckOutDialog.isOffered(context, person.employeeId)) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => TodayCheckOutDialog(
            employeeId: person.employeeId,
            name: person.name,
            at: at,
          ),
        );
      } else {
        await _showSuccessDialog(person, at, checkedIn: false);
      }
    } else {
      await _showSuccessDialog(
        person,
        at,
        checkedIn: true,
        before: mark.leftSaid(DateTime.now()),
      );
      if (!mounted) return;
      // El día parte con la lista de lo que hay que hacer (dueño,
      // 2026-12-16: «en la mañana en la apertura… registra la entrada un
      // coworker, que se active el sidebar, que le dé un saludo, que le
      // presente las tareas»).
      context.read<AgentTodayController?>()?.welcome(person.firstName);
      context
          .read<RightToolbarService?>()
          ?.openAssistant(tab: AssistantTab.today);
    }
    if (mounted) await _load();
  }

  Future<void> _showSuccessDialog(
    ClockPerson person,
    DateTime at, {
    required bool checkedIn,
    String? before,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtitleColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              checkedIn ? Icons.check_circle : Icons.logout,
              color: checkedIn ? Colors.green : Colors.blue,
              size: 80,
            ),
            const SizedBox(height: 24),
            Text(
              checkedIn ? 'Entrada registrada' : 'Salida registrada',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Text(
              person.name,
              style: TextStyle(fontSize: 20, color: textColor),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              DateFormat('HH:mm - dd/MM/yyyy').format(shopTime(at)),
              style: TextStyle(
                fontSize: 16,
                color: subtitleColor,
              ),
            ),
            if (before != null) ...[
              const SizedBox(height: 16),
              Text(
                before,
                style: TextStyle(fontSize: 16, color: textColor),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => Navigator.pop(context),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
              ),
              child: const Text(
                'OK',
                style: TextStyle(fontSize: 18),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<ClockPerson> get _filteredPeople {
    final search = RowSearch(_searchQuery);
    if (search.isEmpty) return _people;
    return _people
        .where((person) => search.matches([person.name, person.jobTitle ?? '']))
        .toList();
  }

  void _handleClose() {
    if (widget.onClose != null) {
      widget.onClose!();
      return;
    }

    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }

    context.go('/hr/attendances');
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: const Text('Registro de Asistencia'),
      centerTitle: true,
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: _retry,
          tooltip: 'Actualizar',
        ),
        IconButton(
          icon: const Icon(Icons.close),
          onPressed: _handleClose,
          tooltip: 'Salir del modo kiosko',
        ),
      ],
    );
  }

  Widget _buildEmbeddedHeader(Color cardBgColor, Color borderColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: cardBgColor,
        border: Border(
          bottom: BorderSide(color: borderColor),
        ),
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Modo Kiosko',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 2),
              Text(
                'Registro rápido de entradas y salidas',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.7),
                    ),
              ),
            ],
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _retry,
            tooltip: 'Actualizar',
          ),
          IconButton(
            icon: const Icon(Icons.close),
            onPressed: _handleClose,
            tooltip: 'Cerrar kiosko',
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(Color cardBgColor, bool isDark) {
    return Container(
      padding: EdgeInsets.all(widget.compact ? 12 : 16),
      color: cardBgColor,
      child: TextField(
        style: TextStyle(color: isDark ? Colors.white : Colors.black87),
        decoration: InputDecoration(
          hintText: 'Buscar trabajador...',
          hintStyle:
              TextStyle(color: isDark ? Colors.grey[500] : Colors.grey[600]),
          prefixIcon: Icon(
            Icons.search,
            color: isDark ? Colors.grey[400] : Colors.grey[600],
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          filled: true,
          fillColor: isDark ? const Color(0xFF3C3C3C) : Colors.grey[50],
          contentPadding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: widget.compact ? 10 : 14,
          ),
        ),
        onChanged: (value) => setState(() => _searchQuery = value),
      ),
    );
  }

  Widget _buildEmptyState() {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            _failed ? Icons.cloud_off_outlined : Icons.people_outline,
            size: 56,
            color: muted,
          ),
          const SizedBox(height: 16),
          Text(
            _failed ? 'Sin conexión' : 'Nadie por marcar',
            style: TextStyle(fontSize: 18, color: muted),
          ),
          if (_failed) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _retry, child: const Text('Reintentar')),
          ],
        ],
      ),
    );
  }

  Widget _buildEmployeeList() {
    if (_isLoading) {
      return const Center(child: BrandedLoading());
    }

    final people = _filteredPeople;
    if (people.isEmpty) return _buildEmptyState();

    if (widget.compact) {
      return ListView.separated(
        padding: const EdgeInsets.all(12),
        itemCount: people.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) => _CompactEmployeeTile(
          person: people[index],
          onTap: () => _handleTap(people[index]),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 1400
            ? 4
            : constraints.maxWidth >= 1000
                ? 3
                : constraints.maxWidth >= 320
                    ? 2
                    : 1;
        // El alto es el de lo que dice cada una: con una proporción quedaban casi
        // vacías y en un teléfono no se veía a todos.
        final letters = MediaQuery.textScalerOf(context).scale(90);

        return GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisExtent: 120 + letters,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: people.length,
          itemBuilder: (context, index) => _EmployeeCard(
            person: people[index],
            onTap: () => _handleTap(people[index]),
          ),
        );
      },
    );
  }

  Widget _buildBody(Color bgColor, Color cardBgColor, bool isDark) {
    return Container(
      color: bgColor,
      child: Column(
        children: [
          // Con la gente a la vista no hay qué buscar.
          if (_people.length > 6) _buildSearchBar(cardBgColor, isDark),
          SizedBox(
            height: 2,
            child:
                _marking ? const LinearProgressIndicator(minHeight: 2) : null,
          ),
          Expanded(child: _buildEmployeeList()),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF1E1E1E) : Colors.grey[100]!;
    final cardBgColor = isDark ? const Color(0xFF2C2C2C) : Colors.white;
    final borderColor = isDark ? const Color(0xFF383838) : Colors.grey[300]!;

    // El computador del taller, cuando la cuenta cambia con el turno.
    final shop = context.watch<ShopComputerController?>();
    final body = shop != null && shop.works
        ? ShopClockPanel(shop: shop)
        : _buildBody(bgColor, cardBgColor, isDark);

    if (!widget.embedded) {
      return Scaffold(
        backgroundColor: bgColor,
        appBar: _buildAppBar(),
        body: body,
      );
    }

    return Column(
      children: [
        if (!widget.compact) _buildEmbeddedHeader(cardBgColor, borderColor),
        Expanded(child: body),
      ],
    );
  }
}

/// Adentro, desde cuándo; si no, su cargo, o qué día no marcó su salida. Una
/// entrada de otro día lleva la fecha: también es una salida que se olvidó.
String _underName(ClockPerson person) {
  if (person.forgot case final forgot?) {
    return 'Sin salida ${forgot.day(DateTime.now())}';
  }
  final since = person.since;
  if (since == null) return person.jobTitle ?? '';
  final at = shopTime(since);
  final now = shopTime(DateTime.now());
  final today =
      at.year == now.year && at.month == now.month && at.day == now.day;
  return 'Entró ${DateFormat(today ? 'H:mm' : 'dd-MM H:mm').format(at)}';
}

class _EmployeeCard extends StatelessWidget {
  final ClockPerson person;
  final VoidCallback onTap;

  const _EmployeeCard({required this.person, required this.onTap});

  bool get isCheckedIn => person.isIn;

  Color _getAvatarColor() {
    final colors = [
      Colors.blue,
      Colors.green,
      Colors.orange,
      Colors.purple,
      Colors.red,
      Colors.teal,
      Colors.indigo,
      Colors.pink,
    ];
    return colors[person.name.hashCode % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBgColor = isDark ? const Color(0xFF2C2C2C) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtitleColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;

    return Card(
      elevation: 4,
      color: cardBgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isCheckedIn
              ? Colors.green
              : (isDark ? Colors.grey[700]! : Colors.grey[300]!),
          width: 2,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Status badge
              if (isCheckedIn)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.green,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'En el lugar',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              if (isCheckedIn) const SizedBox(height: 6),
              // Avatar
              CircleAvatar(
                radius: 32,
                backgroundColor: _getAvatarColor(),
                child: person.photoUrl != null
                    ? ClipOval(
                        child: Image.network(
                          person.photoUrl!,
                          fit: BoxFit.cover,
                          width: 64,
                          height: 64,
                        ),
                      )
                    : Text(
                        person.initials,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
              const SizedBox(height: 8),
              // Name
              Text(
                person.name,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              // Job title
              Text(
                _underName(person),
                style: TextStyle(
                  fontSize: 11,
                  color: subtitleColor,
                ),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const Spacer(),
              // Action label
              Text(
                isCheckedIn ? 'Toca para salir' : 'Toca para entrar',
                style: TextStyle(
                  fontSize: 11,
                  color: isCheckedIn ? Colors.green : Colors.blue,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ConfirmationDialog extends StatelessWidget {
  final ClockPerson person;
  final bool isCheckingOut;

  const _ConfirmationDialog({
    required this.person,
    required this.isCheckingOut,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : Colors.black87;
    final subtitleColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;

    return AlertDialog(
      backgroundColor: isDark ? const Color(0xFF2C2C2C) : Colors.white,
      title: Text(
        isCheckingOut ? 'Registrar Salida' : 'Registrar Entrada',
        style: TextStyle(fontSize: 24, color: textColor),
        textAlign: TextAlign.center,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isCheckingOut ? Icons.logout : Icons.login,
            size: 64,
            color: isCheckingOut ? Colors.blue : Colors.green,
          ),
          const SizedBox(height: 16),
          Text(
            person.name,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            person.jobTitle ?? '',
            style: TextStyle(
              fontSize: 16,
              color: subtitleColor,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            DateFormat('HH:mm - dd/MM/yyyy').format(shopTime(DateTime.now())),
            style: TextStyle(fontSize: 16, color: textColor),
          ),
        ],
      ),
      actions: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.all(16),
                ),
                child: const Text(
                  'Cancelar',
                  style: TextStyle(fontSize: 16),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton(
                onPressed: () => Navigator.pop(context, true),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.all(16),
                  backgroundColor: isCheckingOut ? Colors.blue : Colors.green,
                ),
                child: Text(
                  isCheckingOut ? 'Salir' : 'Entrar',
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CompactEmployeeTile extends StatelessWidget {
  final ClockPerson person;
  final VoidCallback onTap;

  const _CompactEmployeeTile({required this.person, required this.onTap});

  bool get isCheckedIn => person.isIn;

  Color _getAvatarColor() {
    final colors = [
      Colors.blue,
      Colors.green,
      Colors.orange,
      Colors.purple,
      Colors.red,
      Colors.teal,
      Colors.indigo,
      Colors.pink,
    ];
    return colors[person.name.hashCode % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final subtitleColor = isDark ? Colors.grey[400]! : Colors.grey[600]!;

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isCheckedIn
              ? Colors.green
              : (isDark ? const Color(0xFF3A3A3A) : Colors.grey[300]!),
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: _getAvatarColor(),
                child: person.photoUrl != null
                    ? ClipOval(
                        child: Image.network(
                          person.photoUrl!,
                          fit: BoxFit.cover,
                          width: 44,
                          height: 44,
                        ),
                      )
                    : Text(
                        person.initials,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _underName(person),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: subtitleColor,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Icon(
                    isCheckedIn ? Icons.logout : Icons.login,
                    color: isCheckedIn ? Colors.green : Colors.blue,
                    size: 20,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isCheckedIn ? 'Salir' : 'Entrar',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: isCheckedIn ? Colors.green : Colors.blue,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
