import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_edit_dock.dart';
import '../../../shared/widgets/vb_sub_tabs.dart';
import '../../website/services/website_service.dart';
import '../services/business_hours_service.dart';
import '../services/workshop_calendar_service.dart';
import '../widgets/business_hours_places_card.dart';
import '../widgets/business_hours_week_card.dart';
import '../widgets/workshop_closed_days_panel.dart';

/// Ajustes › Horario de atención: el horario que manda en el negocio y todos
/// los lugares que lo muestran (dueño, 2026-12-25: «ese horario es el que
/// debería mandar y propagarse para todo el resto»). Guardar lo publica donde
/// se puede; un lugar que cambia por su cuenta se ve aquí y avisa.
class BusinessHoursSettingsPage extends StatefulWidget {
  const BusinessHoursSettingsPage({
    super.key,
    this.service,
    this.calendarService,
    this.openLink,
  });

  final BusinessHoursService? service;
  final WorkshopCalendarService? calendarService;
  final Future<bool> Function(Uri url)? openLink;

  @override
  State<BusinessHoursSettingsPage> createState() =>
      _BusinessHoursSettingsPageState();
}

class _BusinessHoursSettingsPageState extends State<BusinessHoursSettingsPage>
    with WidgetsBindingObserver {
  late final BusinessHoursService _service =
      widget.service ?? BusinessHoursService();

  BusinessHoursBoard? _board;

  /// La semana como la está dejando la persona.
  late BusinessHoursWeek _draft;
  bool _failed = false;
  bool _saving = false;

  /// Un comando sobre un lugar va en camino.
  bool _acting = false;

  /// La persona salió a Google a dar el permiso: al volver se lee de nuevo.
  bool _connecting = false;
  Timer? _follow;
  int _looks = 0;

  /// En pantalla angosta, qué mitad se ve: la semana o los días cerrados.
  bool _showClosedDays = false;

  static const _empty = <BusinessHoursSpan>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _follow?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_connecting) return;
    _connecting = false;
    _refresh();
  }

  /// Cuántos días cambió la persona sin guardar.
  int get _changes => [
        for (var day = 1; day <= 7; day++)
          if (!businessHoursSame(_draft[day]!, _board?.week?[day] ?? _empty))
            day,
      ].length;

  bool get _valid =>
      _draft.values.every((spans) => spans.every((span) => span.valid));

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      _take(await _service.load(), draft: true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Relee qué muestra cada lugar sin tocar lo que la persona esté escribiendo.
  Future<void> _refresh() async {
    try {
      _take(await _service.load());
    } catch (_) {
      // La siguiente lectura lo intenta de nuevo; lo que se ve sigue siendo
      // lo último leído.
      _scheduleLook();
    }
  }

  static BusinessHoursWeek _weekOf(BusinessHoursBoard board) => {
        for (var day = 1; day <= 7; day++) day: board.week?[day] ?? _empty,
      };

  void _take(BusinessHoursBoard board, {bool draft = false}) {
    if (!mounted) return;
    setState(() {
      final untouched = _board != null && _changes == 0;
      _board = board;
      if (draft || untouched) _draft = _weekOf(board);
    });
    if (board.working) {
      _scheduleLook();
    } else {
      _looks = 0;
    }
  }

  /// Mientras se publica, mira cada dos segundos, hasta un minuto.
  void _scheduleLook() {
    _follow?.cancel();
    if (!mounted || ++_looks > 30) return;
    _follow = Timer(const Duration(seconds: 2), _refresh);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      _looks = 0;
      _take(await _service.save(_draft), draft: true);
      _say('Horario guardado');
      // El editor del sitio y nóminas leen el horario de los ajustes en
      // memoria: quedan al día sin reabrir la app.
      if (mounted) {
        unawaited(context.read<WebsiteService?>()?.loadSettings());
      }
    } catch (error) {
      _say(error is BusinessHoursException
          ? error.label
          : 'No se guardó el horario');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _act(
    BusinessHoursPlace place,
    BusinessHoursPlaceAction action,
  ) async {
    if (action == BusinessHoursPlaceAction.openPages) {
      unawaited(context.push('/website/pages'));
      return;
    }
    if (action == BusinessHoursPlaceAction.copyText) {
      await Clipboard.setData(ClipboardData(text: place.suggestedText!));
      _say('Texto copiado');
      return;
    }
    await _run(() async {
      if (action == BusinessHoursPlaceAction.connect) {
        final url = await _service.googleConnectionUrl();
        _connecting = await (widget.openLink ?? _openOutside)(url);
        return;
      }
      _take(
        await _service.command(
          switch (action) {
            BusinessHoursPlaceAction.useErp => 'use_erp',
            BusinessHoursPlaceAction.usePlace => 'use_place',
            _ => 'confirm',
          },
          place: place.kind,
        ),
        draft: action == BusinessHoursPlaceAction.usePlace,
      );
    });
  }

  Future<void> _check() =>
      _run(() async => _take(await _service.command('check')));

  Future<void> _run(Future<void> Function() command) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      _looks = 0;
      await command();
    } catch (error) {
      _say(error is BusinessHoursException
          ? error.label
          : 'Sin respuesta del servidor');
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  static Future<bool> _openOutside(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final board = _board;
    return Scaffold(
      appBar: AppBar(title: const Text('Horario de atención')),
      body: board == null
          ? Center(child: _failed ? _retry() : const BrandedLoading())
          : LayoutBuilder(builder: (context, constraints) {
              final changes = _changes;
              final edge = constraints.maxWidth >= 600 ? 20.0 : 12.0;
              return VbEditDockLayer(
                dock: changes == 0
                    ? null
                    : VbEditDock(
                        changeCount: changes,
                        saveLabel: 'Guardar horario',
                        busy: _saving,
                        notice: _valid ? null : 'Cierra antes de abrir',
                        onCancel: () => setState(() => _draft = _weekOf(board)),
                        onSave: _valid ? _save : null,
                      ),
                child: SingleChildScrollView(
                  // Lo último de la hoja queda sobre la barra.
                  padding: EdgeInsets.all(edge)
                      .copyWith(bottom: changes == 0 ? edge : 110),
                  child: _sections(board, constraints.maxWidth),
                ),
              );
            }),
    );
  }

  Widget _retry() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('No se pudo leer el horario'),
          const SizedBox(height: 12),
          VbButton(label: 'Reintentar', onPressed: _load),
        ],
      );

  Widget _sections(BusinessHoursBoard board, double width) {
    final week = BusinessHoursWeekCard(
      week: _draft,
      canEdit: board.canEdit && !_saving,
      onChanged: (week) => setState(() => _draft = week),
    );
    final places = board.enabled
        ? BusinessHoursPlacesCard(
            board: board,
            busy: _acting || _saving,
            onAction: _act,
            onCheck: _check,
          )
        : null;
    final closed = WorkshopClosedDaysPanel(service: widget.calendarService);
    const gap = SizedBox(width: 18, height: 18);

    if (width >= 1080) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 11, child: week),
              if (places != null) ...[
                gap,
                Expanded(flex: 10, child: places),
              ],
            ],
          ),
          gap,
          closed,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VbSubTabs<bool>(
          tabs: const [
            VbSubTab(value: false, label: 'Semana'),
            VbSubTab(value: true, label: 'Días cerrados'),
          ],
          value: _showClosedDays,
          onChanged: (value) => setState(() => _showClosedDays = value),
          density: VbSubTabsDensity.comfortable,
        ),
        gap,
        if (_showClosedDays)
          closed
        else ...[
          week,
          if (places != null) ...[gap, places],
        ],
      ],
    );
  }
}
