import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/ai_assistant_usage.dart';
import '../services/ai_assistant_session_service.dart';

/// El crédito de Claude del taller, arriba del chat. Sólo lo ve quien
/// administra. La cifra grande es lo que de verdad le queda al ERP: el menor
/// entre lo que queda del crédito del plan y lo que queda del tope del mes del
/// espacio en la Consola, porque Claude se detiene en el primero de los dos.
/// Se despliega en el mismo lugar: lo gastado por fuente, el tope, el saldo de
/// la Consola para anotarlo y el plan.
class AIAssistantCreditMeter extends StatefulWidget {
  const AIAssistantCreditMeter({super.key});

  @override
  State<AIAssistantCreditMeter> createState() => _AIAssistantCreditMeterState();
}

class _AIAssistantCreditMeterState extends State<AIAssistantCreditMeter> {
  final TextEditingController _anchor = TextEditingController();
  final TextEditingController _monthly = TextEditingController();
  final TextEditingController _day = TextEditingController();
  final TextEditingController _cap = TextEditingController();
  bool _expanded = false;
  bool _editingAnchor = false;
  bool _editingPlan = false;
  bool _editingCap = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _anchor.dispose();
    _monthly.dispose();
    _day.dispose();
    _cap.dispose();
    super.dispose();
  }

  Future<void> _save(Future<String?> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await action();
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
      if (error == null) {
        _editingAnchor = false;
        _editingPlan = false;
        _editingCap = false;
      }
    });
  }

  void _saveAnchor(AIAssistantSessionService session) {
    final value = parseUsdInput(_anchor.text);
    if (value == null) {
      setState(
          () => _error = 'Escribe el saldo en dólares, por ejemplo 98,60.');
      return;
    }
    unawaited(_save(() => session.setCreditAnchor(value)));
  }

  void _saveCap(AIAssistantSessionService session) {
    final value = parseUsdInput(_cap.text);
    if (value == null || value <= 0) {
      setState(() => _error = 'Escribe el tope en dólares, por ejemplo 60.');
      return;
    }
    unawaited(_save(() => session.setWorkspaceCap(value)));
  }

  void _savePlan(AIAssistantSessionService session) {
    final monthly = parseUsdInput(_monthly.text);
    final day = int.tryParse(_day.text.trim());
    if (monthly == null || day == null || day < 1 || day > 31) {
      setState(() => _error =
          'Escribe el crédito en dólares y un día del mes entre 1 y 31.');
      return;
    }
    unawaited(_save(() => session.setCreditPlan(monthly, day)));
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<AIAssistantSessionService>();
    // El medidor pide su cifra cuando se dibuja y falta o está vieja; el panel
    // en sí no hace trabajo al abrirse.
    if (session.canSeeCredit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) session.ensureFreshCredit();
      });
    }
    final status = session.creditStatus;
    if (!session.canSeeCredit || status == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.maybeOf(context);
    final muted = scheme.onSurfaceVariant;
    final hairline = roles?.hairline ?? scheme.outlineVariant;
    final summary = _CreditSummary.of(status);
    // La barra mide lo que manda: el tope si se acaba primero, si no el
    // crédito.
    final capBinds = status.capBinds;
    final used =
        capBinds ? status.workspaceCap!.usedFraction : status.usedFraction;
    final stopped = status.exhausted || (status.workspaceCap?.reached ?? false);
    final barColor = stopped
        ? (roles?.danger.accent ?? scheme.error)
        : (used ?? 0) >= 0.8
            ? (roles?.warning.accent ?? scheme.tertiary)
            : (roles?.success.accent ?? scheme.primary);
    const tabular = <FontFeature>[FontFeature.tabularFigures()];

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            button: true,
            expanded: _expanded,
            label: 'Créditos de Claude: ${summary.headline}'
                '${summary.of == null ? '' : ' ${summary.of}'}. '
                '${_expanded ? 'Ocultar' : 'Ver'} el detalle',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey<String>('ai-credit-meter'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => setState(() {
                _expanded = !_expanded;
                _error = null;
              }),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            'Créditos de Claude',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          _expanded
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          size: 18,
                          color: muted,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    // La cifra va en su propia línea y se acomoda sola: en un
                    // teléfono o con letra grande no cabe al lado del rótulo.
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: <Widget>[
                        Text(
                          summary.headline,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: tabular,
                            color: stopped
                                ? (roles?.danger.accent ?? scheme.error)
                                : scheme.onSurface,
                          ),
                        ),
                        if (summary.of != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              summary.of!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: muted,
                                fontFeatures: tabular,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (used != null) ...<Widget>[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: stopped ? 1 : used,
                          minHeight: 6,
                          color: barColor,
                          backgroundColor: hairline,
                          semanticsLabel:
                              capBinds ? 'Tope del mes usado' : 'Crédito usado',
                          semanticsValue: '${(used * 100).round()} %',
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      summary.caption,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: muted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            // Desplegado no puede empujar el chat fuera de la pantalla: tiene
            // un alto máximo y se desplaza solo.
            child: _expanded
                ? ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.4,
                    ),
                    child: SingleChildScrollView(
                      child: _details(context, session, status, muted, tabular),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _details(
    BuildContext context,
    AIAssistantSessionService session,
    ClaudeCreditStatus status,
    Color muted,
    List<FontFeature> tabular,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.maybeOf(context);
    Widget source(String title, String note, int microusd,
        {bool total = false}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: total ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  if (note.isNotEmpty)
                    Text(
                      note,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formatUsd(microusd),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: tabular,
              ),
            ),
          ],
        ),
      );
    }

    final anchorBalance = status.anchorBalanceMicrousd;
    final anchorAt = status.anchorAt;
    final since = status.countedSince;
    return Padding(
      key: const ValueKey<String>('ai-credit-details'),
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (status.configured) ...<Widget>[
            Text(
              since == null
                  ? 'Gastado'
                  : 'Gastado desde el ${formatShortDateTime(since)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: muted,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
            source('Asistente', 'Las respuestas de este panel',
                status.spentAssistantMicrousd),
            source('Claude en los chats', 'Las revisiones de WhatsApp',
                status.spentChatsMicrousd),
            source(
                'Correos, documentos y fichas',
                'Borradores, lectura de documentos y fichas de proveedor',
                status.spentErpTasksMicrousd),
            Divider(height: 8, color: roles?.hairline ?? scheme.outlineVariant),
            source('Total', '', status.spentTotalMicrousd, total: true),
            const SizedBox(height: 4),
            Text(
              'Cada llamada se anota con el precio publicado de su modelo: '
              'entrada, caché y salida por separado. No cuenta lo que se use '
              'con la misma cuenta de Claude fuera del ERP. Esto lo ve sólo '
              'quien administra el taller.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: muted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 12),
            _capSection(context, session, status, muted, tabular),
            const SizedBox(height: 8),
            if (_editingAnchor) ...<Widget>[
              Text(
                'El saldo está en platform.claude.com › Billing › Promotional '
                'credits. Desde que lo anotas, el medidor resta cada llamada.',
                style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
              ),
              const SizedBox(height: 8),
              _AmountRow(
                fieldKey: const ValueKey<String>('ai-credit-anchor-input'),
                controller: _anchor,
                label: 'Saldo de la Consola',
                prefix: 'US\$ ',
                saving: _saving,
                onSave: () => _saveAnchor(session),
                onCancel: () => setState(() {
                  _editingAnchor = false;
                  _error = null;
                }),
              ),
            ] else
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 4,
                children: <Widget>[
                  if (anchorBalance != null && anchorAt != null)
                    Text(
                      'Saldo anotado: ${formatUsd(anchorBalance)} el '
                      '${formatShortDateTime(anchorAt)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontFeatures: tabular,
                      ),
                    ),
                  TextButton(
                    key: const ValueKey<String>('ai-credit-anchor-edit'),
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              _editingAnchor = true;
                              _editingPlan = false;
                              _editingCap = false;
                              _error = null;
                              _anchor.clear();
                            }),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    child: const Text('Anotar el saldo de la Consola'),
                  ),
                  if (anchorBalance != null)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => unawaited(
                                _save(() => session.setCreditAnchor(null)),
                              ),
                      style:
                          TextButton.styleFrom(minimumSize: const Size(0, 44)),
                      child: const Text('Borrar'),
                    ),
                ],
              ),
          ],
          const SizedBox(height: 4),
          if (_editingPlan || !status.configured) ...<Widget>[
            Text(
              status.configured
                  ? 'El crédito mensual del plan y el día del mes en que llega.'
                  : 'Anota el crédito mensual del plan de Claude y el día del '
                      'mes en que llega para ver cuánto queda.',
              style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const ValueKey<String>('ai-credit-plan-monthly'),
                    controller: _monthly,
                    enabled: !_saving,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Crédito al mes',
                      prefixText: 'US\$ ',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 96,
                  child: TextField(
                    key: const ValueKey<String>('ai-credit-plan-day'),
                    controller: _day,
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Día',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                if (status.configured)
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                              _editingPlan = false;
                              _error = null;
                            }),
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    child: const Text('Cancelar'),
                  ),
                const SizedBox(width: 4),
                FilledButton(
                  key: const ValueKey<String>('ai-credit-plan-save'),
                  onPressed: _saving ? null : () => _savePlan(session),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  child: const Text('Guardar'),
                ),
              ],
            ),
          ] else
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: <Widget>[
                Text(
                  'Plan: ${formatUsd(status.monthlyCreditMicrousd)} al mes, '
                  'llega el día ${_creditDayOf(status)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFeatures: tabular,
                  ),
                ),
                TextButton(
                  key: const ValueKey<String>('ai-credit-plan-edit'),
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                            _editingPlan = true;
                            _editingAnchor = false;
                            _editingCap = false;
                            _error = null;
                            _monthly.text =
                                formatUsd(status.monthlyCreditMicrousd)
                                    .replaceFirst('US\$', '');
                            _day.text = '${_creditDayOf(status) ?? ''}';
                          }),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  child: const Text('Cambiar'),
                ),
              ],
            ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: roles?.danger.accent ?? scheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _capSection(
    BuildContext context,
    AIAssistantSessionService session,
    ClaudeCreditStatus status,
    Color muted,
    List<FontFeature> tabular,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.maybeOf(context);
    final cap = status.workspaceCap;
    final resets = cap?.resetsAt;
    final month = cap?.monthStart == null
        ? 'Este mes'
        : _monthNames[cap!.monthStart!.toUtc().month - 1];
    return Column(
      key: const ValueKey<String>('ai-credit-cap'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          'Tope del espacio en la Consola',
          style: theme.textTheme.labelSmall?.copyWith(
            color: muted,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 4),
        if (cap != null) ...<Widget>[
          Text(
            '$month: ${formatUsd(cap.spentMicrousd)} de '
            '${formatUsd(cap.capMicrousd)}'
            '${resets == null ? '' : ' · se reinicia el ${formatComeback(resets)}'}',
            style: theme.textTheme.bodySmall?.copyWith(fontFeatures: tabular),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: cap.reached ? 1 : cap.usedFraction,
              minHeight: 4,
              color: cap.reached
                  ? (roles?.danger.accent ?? scheme.error)
                  : cap.usedFraction >= 0.8
                      ? (roles?.warning.accent ?? scheme.tertiary)
                      : (roles?.success.accent ?? scheme.primary),
              backgroundColor: roles?.hairline ?? scheme.outlineVariant,
              semanticsLabel: 'Tope del mes usado',
              semanticsValue: '${(cap.usedFraction * 100).round()} %',
            ),
          ),
        ] else
          Text(
            'Sin anotar. Claude se detiene en el primero de los dos: el '
            'crédito del plan o el tope del espacio.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: muted,
              height: 1.4,
            ),
          ),
        const SizedBox(height: 4),
        if (_editingCap) ...<Widget>[
          Text(
            'El tope está en platform.claude.com › Spend limits › Workspace '
            'limits, en el espacio que usa el ERP. Cuenta todo lo que el ERP '
            'gasta en el mes.',
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 8),
          _AmountRow(
            fieldKey: const ValueKey<String>('ai-credit-cap-input'),
            saveKey: const ValueKey<String>('ai-credit-cap-save'),
            controller: _cap,
            label: 'Tope del mes',
            prefix: 'US\$ ',
            saving: _saving,
            onSave: () => _saveCap(session),
            onCancel: () => setState(() {
              _editingCap = false;
              _error = null;
            }),
          ),
        ] else
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: <Widget>[
              TextButton(
                key: const ValueKey<String>('ai-credit-cap-edit'),
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          _editingCap = true;
                          _editingAnchor = false;
                          _editingPlan = false;
                          _error = null;
                          _cap.text = cap == null
                              ? ''
                              : formatUsd(cap.capMicrousd)
                                  .replaceFirst('US\$', '');
                        }),
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                child: Text(cap == null ? 'Anotar el tope' : 'Cambiar el tope'),
              ),
              if (cap != null)
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => unawaited(
                            _save(() => session.setWorkspaceCap(null)),
                          ),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                  child: const Text('Borrar'),
                ),
            ],
          ),
      ],
    );
  }

  static const List<String> _monthNames = <String>[
    'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', //
    'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
  ];

  static int? _creditDayOf(ClaudeCreditStatus status) =>
      status.creditDay ?? status.nextCreditAt?.day;
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.fieldKey,
    this.saveKey = const ValueKey<String>('ai-credit-anchor-save'),
    required this.controller,
    required this.label,
    required this.prefix,
    required this.saving,
    required this.onSave,
    required this.onCancel,
  });

  final Key fieldKey;
  final Key saveKey;
  final TextEditingController controller;
  final String label;
  final String prefix;
  final bool saving;
  final VoidCallback onSave;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: fieldKey,
          controller: controller,
          enabled: !saving,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onSubmitted: (_) => onSave(),
          decoration: InputDecoration(
            labelText: label,
            prefixText: prefix,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TextButton(
              onPressed: saving ? null : onCancel,
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              child: const Text('Cancelar'),
            ),
            const SizedBox(width: 4),
            FilledButton(
              key: saveKey,
              onPressed: saving ? null : onSave,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
              child: const Text('Guardar'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Lo que dice la línea del medidor según de dónde sale la cifra.
class _CreditSummary {
  const _CreditSummary(this.headline, this.of, this.caption);

  factory _CreditSummary.of(ClaudeCreditStatus status) {
    if (!status.configured) {
      return const _CreditSummary(
        'sin configurar',
        null,
        'Anota el crédito mensual del plan para ver cuánto queda.',
      );
    }
    final cap = status.workspaceCap;
    if (cap != null && cap.reached) {
      final resets = cap.resetsAt;
      return _CreditSummary(
        'tope del mes alcanzado',
        null,
        resets == null
            ? 'Claude no contesta hasta que se reinicie el tope del espacio.'
            : 'Claude no contesta hasta el ${formatComeback(resets)}, salvo '
                'que se suba el tope del espacio en la Consola.',
      );
    }
    final next = status.nextCreditAt;
    final nextCredit = next == null
        ? ''
        : 'nuevo crédito de ${formatUsd(status.monthlyCreditMicrousd)} el '
            '${formatShortDate(next)}';
    final remaining = status.remainingMicrousd;
    final reference = status.referenceMicrousd;
    if (status.exhausted) {
      return _CreditSummary(
        'sin crédito',
        null,
        next == null
            ? 'Claude no contesta hasta el crédito siguiente.'
            : 'Claude no contesta hasta el ${formatShortDate(next)}, salvo que '
                'se compren créditos en la Consola.',
      );
    }
    // El tope del espacio se acaba primero, o el saldo del crédito todavía no
    // se sabe: manda el tope, que sí se sabe exacto.
    if (cap != null && status.capBinds) {
      final resets = cap.resetsAt;
      return _CreditSummary(
        'quedan ${formatUsd(cap.remainingMicrousd)}',
        'de ${formatUsd(cap.capMicrousd)} este mes',
        <String>[
          if (resets != null)
            'Tope del espacio, se reinicia el ${formatComeback(resets)}',
          if (status.basis == ClaudeCreditBasis.unknown)
            next == null
                ? 'el crédito del plan, al anotar el saldo de la Consola'
                : 'el crédito del plan, exacto desde el ${formatShortDate(next)}',
        ].join(' · '),
      );
    }
    switch (status.basis) {
      case ClaudeCreditBasis.monthly:
        final start = status.cycleStart;
        final end = next?.subtract(const Duration(days: 1));
        return _CreditSummary(
          'quedan ${formatUsd(remaining ?? 0)}',
          reference == null ? null : 'de ${formatUsd(reference)}',
          <String>[
            if (start != null && end != null)
              'Ciclo ${formatShortDate(start)} – ${formatShortDate(end)}',
            if (nextCredit.isNotEmpty) nextCredit,
          ].join(' · '),
        );
      case ClaudeCreditBasis.anchor:
        // Medido contra el saldo anotado: «de» esa misma cifra no dice nada
        // nuevo; la línea de abajo dice desde cuándo se cuenta.
        final anchorAt = status.anchorAt;
        return _CreditSummary(
          'quedan ${formatUsd(remaining ?? 0)}',
          null,
          <String>[
            if (anchorAt != null)
              'Desde el saldo de la Consola del ${formatShortDateTime(anchorAt)}',
            if (nextCredit.isNotEmpty) nextCredit,
          ].join(' · '),
        );
      case ClaudeCreditBasis.unknown:
        final since = status.countedSince;
        return _CreditSummary(
          '${formatUsd(status.spentTotalMicrousd)} gastados',
          null,
          <String>[
            if (since != null) 'Desde el ${formatShortDateTime(since)}',
            next == null
                ? 'el saldo exacto, al anotar el de la Consola'
                : 'el saldo exacto desde el ${formatShortDate(next)} o al '
                    'anotar el de la Consola',
          ].join(' · '),
        );
    }
  }

  final String headline;
  final String? of;
  final String caption;
}

/// Un monto en dólares como lo escribe una persona: «98,60», «98.60»,
/// «US$ 1.234,56». Null si no es un monto.
double? parseUsdInput(String raw) {
  var text = raw
      .trim()
      .replaceAll(RegExp(r'(US\$|\$|USD|\s)', caseSensitive: false), '');
  if (text.isEmpty || !RegExp(r'^[0-9.,]+$').hasMatch(text)) return null;
  final lastComma = text.lastIndexOf(',');
  final lastDot = text.lastIndexOf('.');
  if (lastComma >= 0 && lastDot >= 0) {
    final decimal = lastComma > lastDot ? ',' : '.';
    final thousands = decimal == ',' ? '.' : ',';
    text = text.replaceAll(thousands, '').replaceAll(decimal, '.');
  } else if (lastComma >= 0) {
    final decimals = text.length - lastComma - 1;
    text = decimals == 3 && text.indexOf(',') == lastComma && text.length > 4
        ? text.replaceAll(',', '')
        : text.replaceAll(',', '.');
  } else if (lastDot >= 0) {
    final decimals = text.length - lastDot - 1;
    if (decimals == 3 && text.indexOf('.') == lastDot && text.length > 4) {
      text = text.replaceAll('.', '');
    }
  }
  if ('.'.allMatches(text).length > 1) return null;
  final value = double.tryParse(text);
  if (value == null || value < 0 || value > 100000) return null;
  return value;
}
