import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/models/record_change.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark.dart';
import '../models/hr_models.dart';
import '../models/payroll_voucher.dart';
import '../payroll/payroll_draft_editor_adapter.dart';
import '../payroll/surfaces/payroll_generation_surface.dart';
import '../services/hr_service.dart';
import '../services/payroll_voucher_service.dart';
import '../widgets/attendance_week_calendar.dart';
import '../widgets/attendance_compact_actions.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/utils/error_words.dart';

enum TimeView { day, week, month, quarter, year }

enum AttendanceDisplayTimeZone { local, chile }

// Color palette for attendance blocks (Odoo-style)
const List<Color> _employeeColors = [
  Color(0xFF4A90E2), // Blue
  Color(0xFF50C878), // Green
  Color(0xFFF39C12), // Orange
  Color(0xFF9B59B6), // Purple
  Color(0xFFE74C3C), // Red
  Color(0xFF1ABC9C), // Teal
  Color(0xFFE67E22), // Dark Orange
  Color(0xFF3498DB), // Light Blue
];

Color _getEmployeeColor(int index) {
  return _employeeColors[index % _employeeColors.length];
}

class AttendancesPage extends StatefulWidget {
  const AttendancesPage({
    super.key,
    this.initialView,
    this.initialDate,
    this.initialEmployeeId,
    this.initialAttendanceId,
    this.initialOpenRequestId,
  });

  final String? initialView;
  final DateTime? initialDate;
  final String? initialEmployeeId;
  final String? initialAttendanceId;
  final String? initialOpenRequestId;

  @override
  State<AttendancesPage> createState() => _AttendancesPageState();
}

class _AttendancesPageState extends State<AttendancesPage> {
  TimeView _currentView = TimeView.week;
  DateTime _selectedDate = DateTime.now();
  List<Employee> _employees = [];
  Map<String, List<Attendance>> _attendancesByEmployee = {};
  bool _isLoading = true;
  Timer? _refreshTimer;
  String? _handledInitialAttendanceRequestKey;

  AttendanceDisplayTimeZone _displayTimeZone = AttendanceDisplayTimeZone.chile;

  void _setDisplayTimeZone(AttendanceDisplayTimeZone value) {
    setState(() => _displayTimeZone = value);
  }

  String _displayTimeZoneName() => switch (_displayTimeZone) {
        AttendanceDisplayTimeZone.local => 'Este equipo',
        AttendanceDisplayTimeZone.chile => 'Chile',
      };

  IconData _displayTimeZoneIcon() {
    switch (_displayTimeZone) {
      case AttendanceDisplayTimeZone.local:
        return Icons.location_on;
      case AttendanceDisplayTimeZone.chile:
        return Icons.flag;
    }
  }

  Widget _buildTimeZoneSelector({required bool compact}) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;

    return PopupMenuButton<AttendanceDisplayTimeZone>(
      tooltip: 'Zona horaria',
      onSelected: _setDisplayTimeZone,
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: AttendanceDisplayTimeZone.chile,
          child: Row(
            children: [
              Icon(Icons.flag, size: 18),
              SizedBox(width: 8),
              Text('Hora de Chile'),
            ],
          ),
        ),
        PopupMenuItem(
          value: AttendanceDisplayTimeZone.local,
          child: Row(
            children: [
              Icon(Icons.location_on, size: 18),
              SizedBox(width: 8),
              Text('Hora de este equipo'),
            ],
          ),
        ),
      ],
      icon: compact ? Icon(_displayTimeZoneIcon(), color: accent) : null,
      child: compact
          ? null
          : Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                border: Border.all(color: accent),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_displayTimeZoneIcon(), size: 18, color: accent),
                  const SizedBox(width: 8),
                  Text(
                    _currentTimeInSelectedZone(),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.bold,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _displayTimeZoneName(),
                    style: theme.textTheme.labelMedium?.copyWith(color: accent),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.arrow_drop_down, size: 20, color: accent),
                ],
              ),
            ),
    );
  }

  DateTime _toDisplayTimeZone(DateTime dateTime) {
    switch (_displayTimeZone) {
      case AttendanceDisplayTimeZone.local:
        return dateTime;
      case AttendanceDisplayTimeZone.chile:
        return tz.TZDateTime.from(dateTime.toUtc(), shopLocation());
    }
  }

  String _formatTime(DateTime dateTime, {required bool withSeconds}) {
    final dt = _toDisplayTimeZone(dateTime);
    return DateFormat(withSeconds ? 'HH:mm:ss' : 'HH:mm').format(dt);
  }

  /// Returns the current time formatted for the selected timezone
  String _currentTimeInSelectedZone() {
    final now = DateTime.now();
    final dt = _toDisplayTimeZone(now);
    return DateFormat('HH:mm').format(dt);
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialView == 'day') {
      _currentView = TimeView.day;
    }
    final initialDate = widget.initialDate;
    if (initialDate != null) {
      _selectedDate = initialDate;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData();
    });
    // Refresh every second to update clock and ongoing attendance times
    _refreshTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() {}); // Trigger rebuild to update clock and elapsed times
      }
    });
  }

  @override
  void didUpdateWidget(covariant AttendancesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialAttendanceId == widget.initialAttendanceId &&
        oldWidget.initialEmployeeId == widget.initialEmployeeId &&
        oldWidget.initialDate == widget.initialDate &&
        oldWidget.initialView == widget.initialView &&
        oldWidget.initialOpenRequestId == widget.initialOpenRequestId) {
      return;
    }

    if (widget.initialView == 'day') {
      _currentView = TimeView.day;
    }
    if (widget.initialDate != null) {
      _selectedDate = widget.initialDate!;
    }
    unawaited(_loadData());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);

    try {
      final hrService = context.read<HRService>();
      final dateRange = _getDateRangeForView();

      final employees =
          await hrService.getEmployees(status: EmployeeStatus.active);
      final attendances = await hrService.getAttendances(
        startDate: dateRange.start,
        endDate: dateRange.end,
      );

      // Group attendances by employee
      final Map<String, List<Attendance>> grouped = {};
      for (final attendance in attendances) {
        if (!grouped.containsKey(attendance.employeeId)) {
          grouped[attendance.employeeId] = [];
        }
        grouped[attendance.employeeId]!.add(attendance);
      }

      if (!mounted) return;

      if (kDebugMode) {
        print(
            '📊 Loaded ${attendances.length} attendances for ${employees.length} employees');
      }

      setState(() {
        _employees = employees;
        _attendancesByEmployee = grouped;
        _isLoading = false;
      });
      unawaited(_openRequestedAttendance(hrService));
    } catch (e) {
      if (!mounted) return;

      setState(() => _isLoading = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo: ${errorWords(e)}'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _openRequestedAttendance(HRService hrService) async {
    final attendanceId = widget.initialAttendanceId?.trim();
    final requestKey = _currentInitialAttendanceRequestKey();
    if (attendanceId == null ||
        attendanceId.isEmpty ||
        requestKey == _handledInitialAttendanceRequestKey ||
        !mounted) {
      return;
    }

    Attendance? attendance;
    for (final entries in _attendancesByEmployee.values) {
      for (final candidate in entries) {
        if (candidate.id == attendanceId) {
          attendance = candidate;
          break;
        }
      }
      if (attendance != null) break;
    }
    attendance ??= await hrService.getAttendanceById(attendanceId);
    if (!mounted || _currentInitialAttendanceRequestKey() != requestKey) {
      return;
    }

    final employeeId = widget.initialEmployeeId?.trim();
    if (attendance == null ||
        (employeeId != null &&
            employeeId.isNotEmpty &&
            attendance.employeeId != employeeId)) {
      _handledInitialAttendanceRequestKey = requestKey;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo encontrar esa marcación de asistencia.'),
        ),
      );
      return;
    }

    _handledInitialAttendanceRequestKey = requestKey;
    final selectedAttendance = attendance;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _currentInitialAttendanceRequestKey() != requestKey) {
        return;
      }
      _showAttendanceDetailDialog(selectedAttendance);
    });
  }

  String _currentInitialAttendanceRequestKey() {
    return '${widget.initialAttendanceId?.trim()}:'
        '${widget.initialOpenRequestId?.trim() ?? ''}';
  }

  DateTimeRange _getDateRangeForView() {
    switch (_currentView) {
      case TimeView.day:
        final start = DateTime(
            _selectedDate.year, _selectedDate.month, _selectedDate.day);
        return DateTimeRange(start: start, end: start);

      case TimeView.week:
        final weekStart =
            _selectedDate.subtract(Duration(days: _selectedDate.weekday - 1));
        final start = DateTime(weekStart.year, weekStart.month, weekStart.day);
        return DateTimeRange(
            start: start, end: start.add(const Duration(days: 6)));

      case TimeView.month:
        final start = DateTime(_selectedDate.year, _selectedDate.month, 1);
        final end = DateTime(_selectedDate.year, _selectedDate.month + 1, 0);
        return DateTimeRange(start: start, end: end);

      case TimeView.quarter:
        final quarter = ((_selectedDate.month - 1) ~/ 3) + 1;
        final startMonth = (quarter - 1) * 3 + 1;
        final start = DateTime(_selectedDate.year, startMonth, 1);
        final end = DateTime(_selectedDate.year, startMonth + 3, 0);
        return DateTimeRange(start: start, end: end);

      case TimeView.year:
        final start = DateTime(_selectedDate.year, 1, 1);
        final end = DateTime(_selectedDate.year, 12, 31);
        return DateTimeRange(start: start, end: end);
    }
  }

  void _changeView(TimeView view) {
    setState(() => _currentView = view);
    _loadData();
  }

  void _navigatePrevious() {
    setState(() {
      switch (_currentView) {
        case TimeView.day:
          _selectedDate = _selectedDate.subtract(const Duration(days: 1));
          break;
        case TimeView.week:
          _selectedDate = _selectedDate.subtract(const Duration(days: 7));
          break;
        case TimeView.month:
          _selectedDate = DateTime(_selectedDate.year, _selectedDate.month - 1);
          break;
        case TimeView.quarter:
          _selectedDate = DateTime(_selectedDate.year, _selectedDate.month - 3);
          break;
        case TimeView.year:
          _selectedDate = DateTime(_selectedDate.year - 1, _selectedDate.month);
          break;
      }
    });
    _loadData();
  }

  void _navigateNext() {
    setState(() {
      switch (_currentView) {
        case TimeView.day:
          _selectedDate = _selectedDate.add(const Duration(days: 1));
          break;
        case TimeView.week:
          _selectedDate = _selectedDate.add(const Duration(days: 7));
          break;
        case TimeView.month:
          _selectedDate = DateTime(_selectedDate.year, _selectedDate.month + 1);
          break;
        case TimeView.quarter:
          _selectedDate = DateTime(_selectedDate.year, _selectedDate.month + 3);
          break;
        case TimeView.year:
          _selectedDate = DateTime(_selectedDate.year + 1, _selectedDate.month);
          break;
      }
    });
    _loadData();
  }

  void _navigateToday() {
    setState(() => _selectedDate = DateTime.now());
    _loadData();
  }

  Future<void> _openPayrollGeneration() async {
    final service = context.read<PayrollVoucherService>();
    final initialWeek = PayrollGenerationWeek.containing(_selectedDate);
    PayrollVoucher? generatedVoucher;

    final createdVoucherId = await showGeneralDialog<String>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierLabel: 'Cerrar preparación de nómina',
      barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.46),
      transitionDuration: const Duration(milliseconds: 180),
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
        child: child,
      ),
      pageBuilder: (dialogContext, _, __) => PayrollGenerationSurface(
        initialWeek: initialWeek,
        onGeneratePreview: (week) async {
          final voucher = await service.generatePreview(
            week.start,
            week.end,
            periodLabel: '${week.title} · ${week.rangeLabel}',
          );
          generatedVoucher = voucher.copyWith(
            lines: <PayrollVoucherLine>[
              for (final line in voucher.lines)
                line.copyWith(isIncluded: line.totalHours > 0),
            ],
          );
          return payrollGenerationPreviewFromVoucher(
            voucher: generatedVoucher!,
            sourceSnapshotLabel:
                'Asistencias consultadas · ${DateFormat('dd/MM HH:mm').format(DateTime.now())}',
          );
        },
        createOperationKey: () =>
            'payroll_draft_from_attendance_${const Uuid().v4()}',
        onSaveDraft: (request) async {
          final source = generatedVoucher;
          if (source == null) {
            throw StateError('No hay un preview de nómina para guardar.');
          }
          final editedVoucher = applyPayrollGenerationPreviewToVoucher(
            voucher: source,
            preview: request.preview,
          );
          final voucherId = await service.saveDraft(
            editedVoucher,
            operationKey: request.operationKey,
          );
          return PayrollGenerationSaveResult(draftId: voucherId);
        },
        onClose: () => Navigator.of(dialogContext, rootNavigator: true).pop(),
        onOpenSavedDraft: (result) => Navigator.of(
          dialogContext,
          rootNavigator: true,
        ).pop(result.draftId),
      ),
    );

    if (!mounted || createdVoucherId == null || createdVoucherId.isEmpty) {
      return;
    }
    await context.push(
      Uri(
        path: '/hr/payroll',
        queryParameters: <String, String>{'voucher': createdVoucherId},
      ).toString(),
    );
  }

  String _getDateRangeLabel() {
    final DateFormat dayFormat = DateFormat('d MMM', 'es');
    final DateFormat monthFormat = DateFormat('MMMM yyyy', 'es');
    final DateFormat yearFormat = DateFormat('yyyy');

    switch (_currentView) {
      case TimeView.day:
        return dayFormat.format(_selectedDate);

      case TimeView.week:
        final range = _getDateRangeForView();
        return 'Semana, de ${dayFormat.format(range.start)} a ${dayFormat.format(range.end.subtract(const Duration(days: 1)))}';

      case TimeView.month:
        return monthFormat.format(_selectedDate);

      case TimeView.quarter:
        final quarter = ((_selectedDate.month - 1) ~/ 3) + 1;
        return 'Trimestre $quarter ${_selectedDate.year}';

      case TimeView.year:
        return yearFormat.format(_selectedDate);
    }
  }

  void _showAttendanceDetailDialog(Attendance attendance) {
    // Find the employee for this attendance
    final employee = _employees.firstWhere(
      (e) => e.id == attendance.employeeId,
      orElse: () => Employee(
        tenantId: '', // Display-only fallback
        employeeNumber: 'Unknown',
        firstName: 'Trabajador',
        lastName: 'Desconocido',
        jobTitle: 'N/A',
      ),
    );

    showDialog(
      context: context,
      builder: (context) => _AttendanceDetailDialog(
        attendance: attendance,
        employee: employee,
        onSave: (updatedAttendance) async {
          try {
            final hrService = context.read<HRService>();
            await hrService.updateAttendance(updatedAttendance);
            if (!context.mounted) return;
            Navigator.of(context).pop();
            _loadData(); // Refresh data
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Asistencia actualizada correctamente'),
                backgroundColor: Colors.green,
              ),
            );
          } catch (e) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Error al actualizar: ${errorWords(e)}'),
                backgroundColor: Colors.red,
              ),
            );
          }
        },
        onDelete: () async {
          try {
            final hrService = context.read<HRService>();
            final messenger = ScaffoldMessenger.of(context);
            final navigator = Navigator.of(context);

            await hrService.deleteAttendance(attendance.id!);

            // Close dialog first
            navigator.pop();

            // Reload data
            if (!context.mounted) return;
            await _loadData();

            // Show success message
            messenger.showSnackBar(
              const SnackBar(
                content: Text('Asistencia eliminada correctamente'),
                backgroundColor: Colors.orange,
              ),
            );
          } catch (e) {
            if (!context.mounted) return;
            final messenger = ScaffoldMessenger.of(context);
            messenger.showSnackBar(
              SnackBar(
                content: Text('Error al eliminar: ${errorWords(e)}'),
                backgroundColor: Colors.red,
              ),
            );
          }
        },
        onApprove: () async {
          try {
            final hrService = context.read<HRService>();
            // TODO: Get current user ID properly
            await hrService.approveAttendance(
                attendance.id!, 'current-user-id');
            if (!context.mounted) return;
            Navigator.of(context).pop();
            _loadData(); // Refresh data
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Asistencia aprobada'),
                backgroundColor: Colors.green,
              ),
            );
          } catch (e) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Error al aprobar: ${errorWords(e)}'),
                backgroundColor: Colors.red,
              ),
            );
          }
        },
        onReject: () async {
          try {
            final hrService = context.read<HRService>();
            // TODO: Get current user ID properly
            await hrService.rejectAttendance(attendance.id!, 'current-user-id');
            if (!context.mounted) return;
            Navigator.of(context).pop();
            _loadData(); // Refresh data
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Asistencia rechazada'),
                backgroundColor: Colors.orange,
              ),
            );
          } catch (e) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Error al rechazar: ${errorWords(e)}'),
                backgroundColor: Colors.red,
              ),
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canAccessPayroll = context
            .watch<CurrentUserProfileService?>()
            ?.profile
            ?.canAccessAccounting ==
        true;
    return MainLayout(
      title: 'Asistencias',
      child: Column(
        children: [
          _buildToolbar(canAccessPayroll: canAccessPayroll),
          Expanded(
            child: _isLoading
                ? const Center(child: BrandedLoading())
                : _buildAttendanceGrid(),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar({required bool canAccessPayroll}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 600) {
            // Mobile Layout
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Scrollable View Toggles
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _ViewButton(
                        label: 'Día',
                        isSelected: _currentView == TimeView.day,
                        onTap: () => _changeView(TimeView.day),
                      ),
                      const SizedBox(width: 8),
                      _ViewButton(
                        label: 'Semana',
                        isSelected: _currentView == TimeView.week,
                        onTap: () => _changeView(TimeView.week),
                      ),
                      const SizedBox(width: 8),
                      _ViewButton(
                        label: 'Mes',
                        isSelected: _currentView == TimeView.month,
                        onTap: () => _changeView(TimeView.month),
                      ),
                      const SizedBox(width: 8),
                      _ViewButton(
                        label: 'Trimestre',
                        isSelected: _currentView == TimeView.quarter,
                        onTap: () => _changeView(TimeView.quarter),
                      ),
                      const SizedBox(width: 8),
                      _ViewButton(
                        label: 'Año',
                        isSelected: _currentView == TimeView.year,
                        onTap: () => _changeView(TimeView.year),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Navigation & Label
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left),
                      onPressed: _navigatePrevious,
                      tooltip: 'Período anterior',
                    ),
                    Expanded(
                      child: Text(
                        _getDateRangeLabel(),
                        textAlign: TextAlign.center,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right),
                      onPressed: _navigateNext,
                      tooltip: 'Período siguiente',
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _navigateToday,
                        child: const Text('Hoy'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildTimeZoneSelector(compact: true),
                  ],
                ),
                const SizedBox(height: 8),
                AttendanceCompactActions(
                  canAccessPayroll: canAccessPayroll,
                  onOpenPayroll: () => context.push('/hr/payroll'),
                  onGeneratePayroll: _openPayrollGeneration,
                ),
              ],
            );
          }

          // El computador, y la misma página con un panel abierto al lado: lo
          // que no cabe en la línea baja, no se corta.
          return Column(
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (label, view) in const [
                          ('Día', TimeView.day),
                          ('Semana', TimeView.week),
                          ('Mes', TimeView.month),
                          ('Trimestre', TimeView.quarter),
                          ('Año', TimeView.year),
                        ])
                          _ViewButton(
                            label: label,
                            isSelected: _currentView == view,
                            onTap: () => _changeView(view),
                          ),
                        _buildTimeZoneSelector(compact: false),
                      ],
                    ),
                    if (canAccessPayroll)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.history_edu),
                            label: const Text('Nóminas'),
                            onPressed: () => context.push('/hr/payroll'),
                          ),
                          AppButton(
                            text: 'Preparar nómina',
                            onPressed: _openPayrollGeneration,
                            icon: Icons.payments,
                            type: ButtonType.secondary,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    onPressed: _navigatePrevious,
                    tooltip: 'Período anterior',
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _navigateToday,
                    child: const Text('Hoy'),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _navigateNext,
                    tooltip: 'Período siguiente',
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      _getDateRangeLabel(),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAttendanceGrid() {
    if (_employees.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.people_outline, size: 64, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              'No hay trabajadores registrados',
              style: TextStyle(fontSize: 16, color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }

    final dateRange = _getDateRangeForView();
    final List<DateTime> days = _getDaysInRange(dateRange);

    if (_currentView == TimeView.week) {
      final workers = _employees.asMap().entries.map((entry) {
        final employee = entry.value;
        return AttendanceWeekWorker(
          id: employee.id ?? '',
          fullName: employee.fullName,
          initials: employee.initials,
          jobTitle: employee.jobTitle,
          photoUrl: employee.photoUrl,
          color: _getEmployeeColor(entry.key),
        );
      }).toList();
      final entriesByWorkerId = <String, List<AttendanceWeekEntry>>{};
      for (final employee in _employees) {
        final employeeId = employee.id ?? '';
        entriesByWorkerId[employeeId] =
            (_attendancesByEmployee[employeeId] ?? const <Attendance>[])
                .map(
                  (attendance) => AttendanceWeekEntry(
                    id: attendance.id ??
                        '${attendance.employeeId}-${attendance.checkIn.toIso8601String()}',
                    workerId: attendance.employeeId,
                    checkIn: attendance.checkIn,
                    checkOut: attendance.checkOut,
                    status: attendance.status.name,
                  ),
                )
                .toList();
      }

      final calendar = AttendanceWeekCalendar(
        weekStart: dateRange.start,
        workers: workers,
        entriesByWorkerId: entriesByWorkerId,
        toDisplayTimeZone: _toDisplayTimeZone,
        onEntryTap: (entry) {
          Attendance? selectedAttendance;
          for (final attendance in _attendancesByEmployee[entry.workerId] ??
              const <Attendance>[]) {
            if (attendance.id == entry.id) {
              selectedAttendance = attendance;
              break;
            }
          }
          if (selectedAttendance != null) {
            _showAttendanceDetailDialog(selectedAttendance);
          }
        },
      );
      return ChangeMarksScope(
        kind: ChangeKind.attendance,
        ids: [
          for (final entries in _attendancesByEmployee.values)
            for (final attendance in entries) attendance.id ?? '',
        ],
        slots: const ['check_out'],
        version: _attendancesByEmployee,
        child: calendar,
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildGridHeader(days),
              const SizedBox(height: 8),
              ..._employees.asMap().entries.map((entry) {
                final index = entry.key;
                final employee = entry.value;
                return _buildEmployeeRow(employee, days, index);
              }),
            ],
          ),
        ),
      ),
    );
  }

  // Get dynamic cell width based on current view
  double _getCellWidth() {
    switch (_currentView) {
      case TimeView.day:
        return 200.0; // Wide cells for day view (showing detailed info)
      case TimeView.week:
        return 140.0; // Medium cells for week view
      case TimeView.month:
        return 100.0; // Medium cells for month view
      case TimeView.quarter:
        return 80.0; // Compact cells for quarter (shows truncated times)
      case TimeView.year:
        return 120.0; // Wide enough for full time details with seconds
    }
  }

  // Get dynamic cell height based on current view
  double _getCellHeight() {
    switch (_currentView) {
      case TimeView.day:
        return 100.0; // Taller for day view
      case TimeView.week:
        return 80.0; // Standard height
      case TimeView.month:
        return 70.0; // Medium height for month view
      case TimeView.quarter:
        return 60.0; // Compact for quarter
      case TimeView.year:
        return 150.0; // Very tall to accommodate many stacked shifts with full details
    }
  }

  List<DateTime> _getDaysInRange(DateTimeRange range) {
    final List<DateTime> days = [];

    // For year view, return first day of each month (12 columns)
    if (_currentView == TimeView.year) {
      for (int month = 1; month <= 12; month++) {
        days.add(DateTime(_selectedDate.year, month, 1));
      }
      return days;
    }

    // El último día va incluido: sin él, «Día» no mostraba ninguno y «Mes» se
    // comía el 31.
    DateTime current = range.start;
    while (!current.isAfter(range.end)) {
      days.add(current);
      current = DateTime(current.year, current.month, current.day + 1);
    }

    return days;
  }

  Widget _buildGridHeader(List<DateTime> days) {
    final cellHeight = _getCellHeight();

    return Row(
      children: [
        Container(
          width: 200,
          height: cellHeight,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border.all(color: Colors.grey[300]!),
          ),
          child: Text(
            _getGridHeaderLabel(),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        ...days.map((day) => _buildDayHeader(day)),
      ],
    );
  }

  String _getGridHeaderLabel() {
    switch (_currentView) {
      case TimeView.day:
        return 'Trabajadores';
      case TimeView.week:
        return 'Días';
      case TimeView.month:
        return 'Días';
      case TimeView.quarter:
        return 'Días';
      case TimeView.year:
        return 'Días'; // Still shows "Días" in Spanish Odoo
    }
  }

  Widget _buildDayHeader(DateTime day) {
    final cellWidth = _getCellWidth();
    final cellHeight = _getCellHeight();

    final isToday = DateTime.now().year == day.year &&
        DateTime.now().month == day.month &&
        DateTime.now().day == day.day;

    // Different header content based on view
    Widget headerContent;
    if (_currentView == TimeView.year) {
      // For year view, show month names (abril, mayo, junio...)
      headerContent = Text(
        DateFormat('MMMM', 'es').format(day), // Full month name
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 11,
          color: Theme.of(context).colorScheme.onSurface,
        ),
        textAlign: TextAlign.center,
      );
    } else if (_currentView == TimeView.quarter ||
        _currentView == TimeView.month) {
      // For quarter/month view, show compact day number
      headerContent = Text(
        DateFormat('d').format(day),
        style: TextStyle(
          fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
          fontSize: 12,
          color: isToday
              ? Theme.of(context).primaryColor
              : Theme.of(context).colorScheme.onSurface,
        ),
        textAlign: TextAlign.center,
      );
    } else {
      // For day/week view, show day name + number
      headerContent = Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            DateFormat('EEE', 'es').format(day),
            style: TextStyle(
              fontWeight: isToday ? FontWeight.bold : FontWeight.normal,
              fontSize: 11,
              color: isToday
                  ? Theme.of(context).primaryColor
                  : Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            DateFormat('d').format(day),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: isToday
                  ? Theme.of(context).primaryColor
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      );
    }

    return Container(
      width: cellWidth,
      height: cellHeight,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isToday
            ? Theme.of(context).primaryColor.withValues(alpha: 0.1)
            : Theme.of(context).colorScheme.surface,
        border: Border.all(
            color:
                isToday ? Theme.of(context).primaryColor : Colors.grey[300]!),
      ),
      child: headerContent,
    );
  }

  String _getWeeklyTotalTooltip(Employee employee, List<DateTime> days) {
    final attendances = _attendancesByEmployee[employee.id] ?? [];

    // Calculate total hours for the current view period
    Duration totalDuration = Duration.zero;

    for (final attendance in attendances) {
      if (attendance.checkOut != null) {
        totalDuration += attendance.checkOut!.difference(attendance.checkIn);
      } else if (attendance.isOngoing) {
        totalDuration += DateTime.now().difference(attendance.checkIn);
      }
    }

    final hours = totalDuration.inHours;
    final minutes = totalDuration.inMinutes % 60;

    String viewPeriod;
    if (_currentView == TimeView.week) {
      viewPeriod = 'Semana';
    } else if (_currentView == TimeView.month) {
      viewPeriod = 'Mes';
    } else {
      viewPeriod = 'Año';
    }

    return '$viewPeriod: ${hours}h ${minutes}m';
  }

  Widget _buildEmployeeRow(
      Employee employee, List<DateTime> days, int employeeIndex) {
    final color = _getEmployeeColor(employeeIndex);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cellHeight = _getCellHeight();

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Tooltip(
            message: _getWeeklyTotalTooltip(employee, days),
            preferBelow: false,
            verticalOffset: 20,
            child: Container(
              width: 200,
              height: cellHeight,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF2C2C2C) : Colors.grey[50],
                border: Border.all(
                    color: isDark ? Colors.grey[800]! : Colors.grey[300]!),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: color,
                    radius: 20,
                    child: employee.photoUrl != null
                        ? ClipOval(
                            child: Image.network(employee.photoUrl!,
                                fit: BoxFit.cover))
                        : Text(
                            employee.initials,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          employee.fullName,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          employee.jobTitle,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ...days.map((day) => _buildAttendanceCell(employee, day, color)),
        ],
      ),
    );
  }

  Widget _buildAttendanceCell(Employee employee, DateTime day, Color color) {
    final cellWidth = _getCellWidth();
    final cellHeight = _getCellHeight();

    final attendances = _attendancesByEmployee[employee.id] ?? [];

    List<Attendance> dayAttendances;

    // For year view, get all attendances in the month (day represents first day of month)
    if (_currentView == TimeView.year) {
      dayAttendances = attendances.where((att) {
        return att.checkIn.year == day.year && att.checkIn.month == day.month;
      }).toList();
    } else {
      // For other views, get attendances for the specific day
      dayAttendances = attendances.where((att) {
        return att.checkIn.year == day.year &&
            att.checkIn.month == day.month &&
            att.checkIn.day == day.day;
      }).toList();
    }

    return Container(
      width: cellWidth,
      height: cellHeight,
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: dayAttendances.isEmpty
          ? const SizedBox.shrink()
          : _currentView == TimeView.year
              ? SingleChildScrollView(
                  child: _buildAttendanceBlocks(dayAttendances, color),
                )
              : _buildAttendanceBlocks(dayAttendances, color),
    );
  }

  Widget _buildAttendanceBlocks(List<Attendance> attendances, Color baseColor) {
    return Padding(
      padding: EdgeInsets.all(_currentView == TimeView.year ? 2 : 4),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: attendances.map((attendance) {
          // Calculate worked duration (this goes OUTSIDE parentheses)
          String workedDuration;
          if (attendance.checkOut != null) {
            // Completed shift: calculate actual time worked
            final duration =
                attendance.checkOut!.difference(attendance.checkIn);
            final hours = duration.inHours;
            final minutes = duration.inMinutes % 60;
            workedDuration = '$hours:${minutes.toString().padLeft(2, '0')}';
          } else if (attendance.isOngoing) {
            // Ongoing shift: calculate time elapsed so far
            final duration = DateTime.now().difference(attendance.checkIn);
            final hours = duration.inHours;
            final minutes = duration.inMinutes % 60;
            workedDuration = '$hours:${minutes.toString().padLeft(2, '0')}';
          } else {
            // No check-out and not ongoing
            workedDuration = '--:--';
          }
          final lacksExit = attendance.status == AttendanceStatus.review &&
              attendance.checkOut == null;

          // Time range (this goes INSIDE parentheses)
          final checkIn = _formatTime(attendance.checkIn, withSeconds: false);
          final checkInWithSeconds =
              _formatTime(attendance.checkIn, withSeconds: true);
          final checkOut = attendance.checkOut != null
              ? _formatTime(attendance.checkOut!, withSeconds: false)
              : '...';
          final checkOutWithSeconds = attendance.checkOut != null
              ? _formatTime(attendance.checkOut!, withSeconds: true)
              : '...';

          // Color coding based on status
          Color blockColor;
          Color borderColor;
          Color textColor;

          if (attendance.isOngoing) {
            blockColor = Colors.green.shade100;
            borderColor = Colors.green.shade700;
            textColor = Colors.green.shade900;
          } else if (attendance.status == AttendanceStatus.approved) {
            blockColor = Colors.green.shade50;
            borderColor = Colors.green.shade300;
            textColor = Colors.green.shade800;
          } else if (attendance.status == AttendanceStatus.rejected) {
            blockColor = Colors.red.shade100;
            borderColor = Colors.red.shade700;
            textColor = Colors.red.shade900;
          } else if (lacksExit) {
            blockColor = Colors.orange.shade50;
            borderColor = Colors.orange.shade700;
            textColor = Colors.orange.shade900;
          } else {
            blockColor = Colors.grey.shade200;
            borderColor = Colors.grey.shade500;
            textColor = Colors.grey.shade900;
          }

          // Adapt display based on view mode
          String displayText;
          double fontSize;
          EdgeInsets padding;

          if (_currentView == TimeView.quarter) {
            // Quarter view: "11:08 (...)" - duration + truncated times
            displayText = '$workedDuration (...)';
            fontSize = 9;
            padding = const EdgeInsets.symmetric(horizontal: 3, vertical: 2);
          } else if (_currentView == TimeView.month) {
            // Month view: try to fit, truncate if needed
            // Try: "11:08 (14:00-23:08)" or "11:08 (...)" if too long
            final fullText = '$workedDuration ($checkIn-$checkOut)';
            displayText =
                fullText.length > 20 ? '$workedDuration (...)' : fullText;
            fontSize = 9;
            padding = const EdgeInsets.symmetric(horizontal: 4, vertical: 3);
          } else if (_currentView == TimeView.week) {
            // Week view: "11:08 (14:00-23:08)" - duration + HH:mm times
            displayText = '$workedDuration ($checkIn-$checkOut)';
            fontSize = 10;
            padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 4);
          } else if (_currentView == TimeView.year) {
            // Year view: "07:42 (11:00:00-19:42:14)" - duration + full times with SECONDS
            displayText =
                '$workedDuration ($checkInWithSeconds-$checkOutWithSeconds)';
            fontSize = 8;
            padding = const EdgeInsets.symmetric(horizontal: 2, vertical: 2);
          } else {
            // Day view: "11:08 (14:00-23:08)" - duration + times
            displayText = '$workedDuration ($checkIn-$checkOut)';
            fontSize = 11;
            padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 4);
          }
          if (lacksExit) {
            displayText = _currentView == TimeView.quarter
                ? 'Sin salida'
                : 'Sin salida ($checkIn)';
          }

          return GestureDetector(
            onTap: () => _showAttendanceDetailDialog(attendance),
            child: Tooltip(
              message: lacksExit
                  ? 'Entrada: $checkIn\nSalida: sin marcar'
                  : 'Duración: $workedDuration\nEntrada: $checkIn\nSalida: $checkOut',
              child: Container(
                margin: EdgeInsets.only(
                    bottom: _currentView == TimeView.year ? 1 : 3),
                padding: padding,
                decoration: BoxDecoration(
                  color: blockColor,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(
                    color: borderColor,
                    width: 1,
                  ),
                ),
                child: Text(
                  displayText,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: fontSize,
                    color: textColor,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.left,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _ViewButton extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _ViewButton({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: isSelected ? scheme.primary : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              color: isSelected ? scheme.onPrimary : scheme.onSurface,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
        ),
      ),
    );
  }
}

/// Quién puso la salida y cuándo, si no se marcó en el momento. Una marcada al
/// irse no lleva nada.
class _ExitPutLater extends StatelessWidget {
  const _ExitPutLater(this.attendanceId);

  final String attendanceId;

  @override
  Widget build(BuildContext context) => ChangeMarksScope(
        kind: ChangeKind.attendance,
        ids: [attendanceId],
        slots: const ['check_out'],
        child: Builder(builder: (context) {
          if (ChangeMarksScope.maybeOf(context)
                  ?.of(attendanceId)['check_out'] ==
              null) {
            return const SizedBox.shrink();
          }
          return ChangeMark(
            recordId: attendanceId,
            slot: 'check_out',
            showWhat: true,
            fallback: ChangeHistoryButton(
              kind: ChangeKind.attendance,
              recordId: attendanceId,
              title: 'Salida',
            ),
          );
        }),
      );
}

// Attendance Detail Dialog (Odoo-style)
class _AttendanceDetailDialog extends StatefulWidget {
  final Attendance attendance;
  final Employee employee;
  final Function(Attendance) onSave;
  final VoidCallback onDelete;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  const _AttendanceDetailDialog({
    required this.attendance,
    required this.employee,
    required this.onSave,
    required this.onDelete,
    required this.onApprove,
    required this.onReject,
  });

  @override
  State<_AttendanceDetailDialog> createState() =>
      _AttendanceDetailDialogState();
}

class _AttendanceDetailDialogState extends State<_AttendanceDetailDialog> {
  late DateTime _checkIn;
  late DateTime? _checkOut;
  late String _notes;

  @override
  void initState() {
    super.initState();
    _checkIn = widget.attendance.checkIn;
    _checkOut = widget.attendance.checkOut;
    _notes = widget.attendance.notes ?? '';
  }

  /// Otro día se fue sin marcar y falta su hora.
  bool get _lacksExit =>
      widget.attendance.status == AttendanceStatus.review && _checkOut == null;

  Future<void> _pickDateTime(bool isCheckIn) async {
    // La salida que falta es de ese día, no de hoy. Se lee y se escribe en la
    // hora del taller, esté donde esté el equipo.
    final DateTime initialDate = shopTime(isCheckIn
        ? _checkIn
        : (_checkOut ?? (_lacksExit ? _checkIn : DateTime.now())));

    // Show date picker
    final DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );

    if (pickedDate == null) return;

    if (!mounted) return;

    // Show time picker with 24-hour format
    final TimeOfDay? pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initialDate),
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );

    if (pickedTime == null) return;

    final DateTime combined = shopClockToUtc(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );

    setState(() {
      if (isCheckIn) {
        _checkIn = combined;
      } else {
        _checkOut = combined;
      }
    });
  }

  Duration? get _workedDuration {
    if (_checkOut == null) return null;
    return _checkOut!.difference(_checkIn);
  }

  String get _workedHoursDisplay {
    if (_lacksExit) return '--:--';
    if (_checkOut == null) {
      final ongoing = DateTime.now().difference(_checkIn);
      final hours = ongoing.inHours;
      final minutes = ongoing.inMinutes % 60;
      return '$hours:${minutes.toString().padLeft(2, '0')}';
    }
    final duration = _workedDuration!;
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;
    return '$hours:${minutes.toString().padLeft(2, '0')}';
  }

  void _save() {
    final updatedAttendance = widget.attendance.copyWith(
      checkIn: _checkIn,
      checkOut: _checkOut,
      // Vacía también se guarda: si no, una nota borrada seguía puesta.
      notes: _notes.trim().isEmpty && widget.attendance.notes == null
          ? null
          : _notes.trim(),
    );
    widget.onSave(updatedAttendance);
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < 520;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF2C2C2C) : Colors.white;
    final textColor = isDark ? Colors.white : Colors.black87;
    final labelColor = isDark ? Colors.grey[400]! : Colors.grey[700]!;
    final inputBgColor = isDark ? const Color(0xFF3C3C3C) : Colors.grey[100]!;

    return Dialog(
      backgroundColor: bgColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 700),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header with status workflow
            Container(
              padding: EdgeInsets.all(isCompact ? 16 : 24),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E1E1E) : Colors.grey[100],
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(12)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Abierto',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: textColor,
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close, color: textColor),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildStatusWorkflow(),
                ],
              ),
            ),

            // Content
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(isCompact ? 16 : 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Employee info
                    Row(
                      children: [
                        CircleAvatar(
                          backgroundColor:
                              Theme.of(context).colorScheme.primary,
                          radius: 24,
                          child: widget.employee.photoUrl != null
                              ? ClipOval(
                                  child: Image.network(
                                    widget.employee.photoUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => Text(
                                      widget.employee.initials,
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onPrimary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                )
                              : Text(
                                  widget.employee.initials,
                                  style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.onPrimary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Trabajador',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: labelColor,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                widget.employee.fullName,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: textColor,
                                ),
                              ),
                              Text(
                                widget.employee.jobTitle,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: labelColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // Check-in time
                    Text(
                      'Entrada',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () => _pickDateTime(true),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          border: Border.all(
                              color: isDark
                                  ? Colors.grey[700]!
                                  : Colors.grey[400]!),
                          borderRadius: BorderRadius.circular(8),
                          color: inputBgColor,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                DateFormat('dd/MM/yyyy HH:mm')
                                    .format(shopTime(_checkIn)),
                                style: TextStyle(
                                  fontSize: 16,
                                  color: textColor,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Icon(Icons.edit,
                                size: 20,
                                color: isDark ? Colors.blue[300] : Colors.blue),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Check-out time
                    Row(
                      children: [
                        Text(
                          'Salida',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: textColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: _ExitPutLater(widget.attendance.id ?? ''),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () => _pickDateTime(false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          border: Border.all(
                              color: isDark
                                  ? Colors.grey[700]!
                                  : Colors.grey[400]!),
                          borderRadius: BorderRadius.circular(8),
                          color: inputBgColor,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                _checkOut != null
                                    ? DateFormat('dd/MM/yyyy HH:mm')
                                        .format(shopTime(_checkOut!))
                                    : 'No registrado',
                                style: TextStyle(
                                  fontSize: 16,
                                  color: textColor,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Icon(Icons.edit,
                                size: 20,
                                color: isDark ? Colors.blue[300] : Colors.blue),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Worked time
                    Text(
                      'Tiempo trabajado',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: inputBgColor,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Text(
                            _workedHoursDisplay,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                              color: textColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Notes
                    Text(
                      'Notas',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: TextEditingController(text: _notes),
                      onChanged: (value) => _notes = value,
                      maxLines: 3,
                      style: TextStyle(
                        fontSize: 16,
                        color: textColor,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Agregar notas...',
                        hintStyle: TextStyle(color: labelColor),
                        filled: true,
                        fillColor: inputBgColor,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                              color: isDark
                                  ? Colors.grey[700]!
                                  : Colors.grey[400]!),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                              color: isDark
                                  ? Colors.grey[700]!
                                  : Colors.grey[400]!),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Footer buttons
            Container(
              padding: EdgeInsets.all(isCompact ? 12 : 16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E1E1E) : Colors.grey[100],
                borderRadius:
                    const BorderRadius.vertical(bottom: Radius.circular(12)),
              ),
              child: isCompact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.of(context).pop(),
                                child: const Text('Descartar'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: _save,
                                child: const Text('Guardar'),
                              ),
                            ),
                          ],
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.delete),
                          label: const Text('Eliminar asistencia'),
                          onPressed: _confirmDelete,
                        ),
                      ],
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.delete),
                          label: const Text('Eliminar'),
                          onPressed: _confirmDelete,
                        ),
                        Row(
                          children: [
                            OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('Descartar'),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              onPressed: _save,
                              child: const Text('Guardar y cerrar'),
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDelete() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirmar eliminación'),
        content: const Text(
          '¿Está seguro que desea eliminar esta asistencia?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              widget.onDelete();
            },
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusWorkflow() {
    final status = widget.attendance.status;
    final steps = <Widget>[
      _buildStatusChip(
        status == AttendanceStatus.review ? 'Por revisar' : 'Por aprobar',
        status == AttendanceStatus.ongoing ||
            status == AttendanceStatus.completed ||
            status == AttendanceStatus.review,
        tone: status == AttendanceStatus.review
            ? VinabikeThemeRoles.of(context).warning
            : null,
      ),
      _buildStatusChip('Aprobada', status == AttendanceStatus.approved),
      _buildStatusChip('Rechazado', status == AttendanceStatus.rejected),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 430) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: steps,
          );
        }
        return Row(
          children: [
            steps[0],
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, color: Colors.grey),
            const SizedBox(width: 8),
            steps[1],
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, color: Colors.grey),
            const SizedBox(width: 8),
            steps[2],
          ],
        );
      },
    );
  }

  Widget _buildStatusChip(
    String label,
    bool isActive, {
    VinabikeSemanticTone? tone,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final (fill, border, ink) = switch (tone) {
      _ when !isActive => (
          scheme.surface,
          scheme.outlineVariant,
          scheme.onSurfaceVariant
        ),
      null => (scheme.primary, scheme.primary, scheme.onPrimary),
      final tone => (tone.container, tone.border, tone.onContainer),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: ink,
          fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
        ),
      ),
    );
  }
}
