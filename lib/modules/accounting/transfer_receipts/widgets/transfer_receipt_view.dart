import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../../shared/themes/vinabike_theme_roles.dart';
import '../../../../shared/utils/row_search.dart';
import '../../../../shared/utils/shop_time.dart';
import '../../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../models/cash_count_copy.dart' show cashMoney;
import '../models/receipt_option.dart';
import '../models/transfer_receipt.dart';
import '../models/transfer_receipt_copy.dart';
import '../services/transfer_receipt_controller.dart';
import '../services/transfer_receipt_matcher.dart';

/// Una opción del «⋯» que pone quien muestra el comprobante.
typedef ReceiptMenuItem = ({
  String label,
  IconData icon,
  VoidCallback onSelected
});

/// A quién, cuánto y a qué corresponde un comprobante, con su botón abajo. El
/// mismo en el menú Compartir del teléfono, en «Hoy» y en el asistente.
class TransferReceiptView extends StatefulWidget {
  const TransferReceiptView({
    super.key,
    required this.controller,
    required this.onClose,
    this.onOpenPayroll,
    this.onExpenseForm,
    this.onSend,
    this.menu = const [],
    this.compact = false,
    this.viewerId,
    this.today,
  });

  final TransferReceiptController controller;
  final VoidCallback onClose;
  final VoidCallback? onOpenPayroll;

  /// La forma de Gastos, con la imagen: para lo que salió de otra cuenta.
  final VoidCallback? onExpenseForm;

  /// Mandárselo a esa persona. Se abre su chat con la imagen puesta: no sale
  /// sola.
  final ValueChanged<NotedReceipt>? onSend;
  final List<ReceiptMenuItem> menu;

  /// Dentro de una conversación: todo en una tarjeta, sin repetir la imagen, que
  /// está arriba.
  final bool compact;

  /// Quien está mirando: a uno mismo no se le ofrece mandárselo.
  final String? viewerId;

  /// El día del taller; una prueba pone el suyo.
  final DateTime? today;

  @override
  State<TransferReceiptView> createState() => _TransferReceiptViewState();
}

class _TransferReceiptViewState extends State<TransferReceiptView> {
  bool _showsOthers = false;
  bool _showsAccounts = false;
  bool _showsAllAccounts = false;
  bool _showsParties = false;

  TransferReceiptController get _it => widget.controller;

  DateTime get _today {
    if (widget.today ?? _it.sheet?.today case final today?) return today;
    final now = shopTime(DateTime.now());
    return DateTime.utc(now.year, now.month, now.day);
  }

  void _choose(ReceiptOption option) {
    _it.choose(option);
    setState(() {
      _showsOthers = false;
      // De qué es el gasto se dice ahí mismo.
      _showsAccounts = option is ExpenseOption;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _it,
        builder: (context, _) {
          final parts = switch (_it.stage) {
            TransferReceiptStage.ready => _ready(),
            TransferReceiptStage.noted => _noted(),
            TransferReceiptStage.reading => [
                _beside(const ReceiptReading()),
              ],
            TransferReceiptStage.unread => [
                _beside(ReceiptUnread(onRetry: _it.read)),
              ],
            TransferReceiptStage.other => [
                _beside(const _Says('No es una transferencia')),
              ],
            TransferReceiptStage.none => const <Widget>[],
          };
          final bar = switch (_it.stage) {
            TransferReceiptStage.ready => _readyBar(),
            TransferReceiptStage.noted => _notedBar(),
            TransferReceiptStage.other when widget.onExpenseForm != null =>
              _Button(
                key: const ValueKey('transfer-receipt-as-expense'),
                label: 'Registrar un gasto',
                onPressed: widget.onExpenseForm,
              ),
            _ => null,
          };
          return widget.compact ? _card(parts, bar) : _page(parts, bar);
        },
      );

  Widget _page(List<Widget> parts, Widget? bar) => Column(children: [
        Expanded(
          child: ListView(
            key: const PageStorageKey('transfer-receipt'),
            padding: const EdgeInsets.all(12),
            children: [
              for (final (index, part) in parts.indexed) ...[
                if (index > 0) const SizedBox(height: 12),
                part is _Notice ? part : AISurface(child: part),
              ],
            ],
          ),
        ),
        if (bar != null) _Bar(child: bar),
      ]);

  Widget _card(List<Widget> parts, Widget? bar) => AISurface.rows(children: [
        for (final (index, part) in parts.indexed)
          if (part is _Notice)
            Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4), child: part)
          else ...[
            if (index > 0 && parts[index - 1] is! _Notice)
              const AISurfaceRule.inner(),
            part,
          ],
        if (bar != null)
          Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12), child: bar),
      ]);

  /// La imagen en chico y, a su lado, en qué va.
  Widget _beside(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AISurface.inset, vertical: 14),
        child: Row(children: [
          if (_it.image case final image?) ...[
            _Thumbnail(
                bytes: image.bytes,
                isImage: image.mimeType != 'application/pdf'),
            const SizedBox(width: 16),
          ],
          Expanded(child: child),
        ]),
      );

  Widget _hero(
          {required String who, required int amount, required String detail}) =>
      _Hero(
        who: who,
        amount: amount,
        detail: detail,
        isSmall: widget.compact,
        image: widget.compact ? null : _it.image?.bytes,
        isImage: _it.image?.mimeType != 'application/pdf',
      );

  // Sin anotar ----------------------------------------------------------------

  List<Widget> _ready() {
    final reading = _it.reading!;
    final match = _it.match!;
    final option = _it.option;
    final isOpen = match.answer == ReceiptAnswer.choose;
    final options = isOpen
        ? [
            ...match.options,
            // Elegida desde «Otra opción»: sube con las demás.
            if (option != null && !match.options.contains(option)) option,
          ]
        : [if (option != null) option];
    final others = [
      for (final other in [
        ...match.options,
        if (match.chosen != null) match.chosen!,
        ...match.others,
      ])
        if (!options.contains(other)) other,
    ];
    return [
      _hero(
        who: match.party?.name ?? reading.payee,
        amount: reading.amount,
        detail: [
          receiptWhen(reading.on, today: _today, time: reading.time),
          if (receiptOtherName(reading, match.party?.name) case final name?)
            name,
        ].join(' · '),
      ),
      if (match.answer == ReceiptAnswer.registered &&
          option is RegisteredOption)
        const _Notice(
          key: ValueKey('transfer-receipt-registered'),
          icon: Icons.check,
          title: 'Ya estaba anotado',
          detail: 'Sin comprobante',
        ),
      if (_it.isForeign)
        const _Notice(
          key: ValueKey('transfer-receipt-foreign'),
          title: 'No salió de la cuenta del taller',
          detail: 'La cartola no la va a mostrar',
          warns: true,
        ),
      if (_it.problem case final problem?)
        _Notice(
          key: const ValueKey('transfer-receipt-problem'),
          title: problem.label,
          warns: true,
        ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Heading('Corresponde a'),
          for (final (index, one) in options.indexed) ...[
            if (index > 0) const AISurfaceRule.inner(),
            _Line(
              key: ValueKey('transfer-receipt-option-${one.key}'),
              title: receiptOptionTitle(one),
              detail: receiptOptionDetail(one, reading,
                  among: isOpen, who: _whose(one)),
              isBig: !isOpen,
              selected: isOpen ? one == option : null,
              isOpen: isOpen ? null : _showsOthers,
              onTap: isOpen
                  ? () => _choose(one)
                  : () => setState(() => _showsOthers = !_showsOthers),
            ),
          ],
          if (isOpen) ...[
            const AISurfaceRule.inner(),
            _Line(
              key: const ValueKey('transfer-receipt-others'),
              title: 'Otra opción',
              isQuiet: true,
              isOpen: _showsOthers,
              onTap: () => setState(() => _showsOthers = !_showsOthers),
            ),
          ],
          if (_showsOthers) ...[
            for (final other in others) ...[
              const AISurfaceRule.inner(),
              _Line(
                key: ValueKey('transfer-receipt-option-${other.key}'),
                title: receiptOptionTitle(other),
                detail: receiptOptionDetail(other, reading,
                    among: true, who: _whose(other)),
                selected: false,
                onTap: () => _choose(other),
              ),
            ],
            const AISurfaceRule.inner(),
            _Line(
              key: const ValueKey('transfer-receipt-parties'),
              title: match.party == null ? 'Elegir a quién' : 'Es otra persona',
              isQuiet: true,
              isOpen: _showsParties,
              onTap: () => setState(() => _showsParties = !_showsParties),
            ),
            if (_showsParties)
              _PartyPicker(
                parties: _it.sheet!.parties,
                onChosen: (party) {
                  _it.chooseParty(party);
                  setState(() {
                    _showsOthers = false;
                    _showsParties = false;
                    _showsAccounts = false;
                  });
                },
              ),
          ],
        ],
      ),
      if (option is ExpenseOption && !_it.isForeign) _accounts(option),
    ];
  }

  /// De quién es una opción, si no es de quien dice el comprobante.
  String? _whose(ReceiptOption option) {
    final party = _it.match?.party;
    final parties = _it.sheet!.parties;
    String? of(ReceiptPartyKind kind, String? id) => party?.id == id
        ? null
        : parties
            .where((one) => one.kind == kind && one.id == id)
            .firstOrNull
            ?.name;
    return switch (option) {
      WagesOption(:final week) => party?.id == week.employee ? null : week.name,
      SupplyOption(:final supply) =>
        of(ReceiptPartyKind.supplier, supply.supplier),
      BillOption(:final bill) =>
        bill.payee == null || party != null ? null : bill.payee,
      _ => null,
    };
  }

  /// De qué es el gasto. Lo que más se usa, a la vista.
  Widget _accounts(ExpenseOption option) {
    final all = _it.sheet!.accounts;
    final chosen = option.account;
    final isOpen = _showsAccounts || chosen == null;
    final usual = all.where((account) => account.uses > 0).take(6).toList();
    final shown = _showsAllAccounts || usual.isEmpty ? all : usual;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading('Categoría'),
        if (!isOpen)
          _Line(
            key: const ValueKey('transfer-receipt-account'),
            title: chosen.name,
            isBig: true,
            isOpen: false,
            onTap: () => setState(() => _showsAccounts = true),
          )
        else ...[
          for (final (index, account) in shown.indexed) ...[
            if (index > 0) const AISurfaceRule.inner(),
            _Line(
              key: ValueKey('transfer-receipt-account-${account.id}'),
              title: account.name,
              selected: account.id == chosen?.id,
              onTap: () {
                _it.choose(option.of(account));
                setState(() => _showsAccounts = false);
              },
            ),
          ],
          if (shown.length < all.length) ...[
            const AISurfaceRule.inner(),
            _Line(
              key: const ValueKey('transfer-receipt-all-accounts'),
              title: 'Todas las categorías',
              isQuiet: true,
              isOpen: false,
              onTap: () => setState(() => _showsAllAccounts = true),
            ),
          ],
        ],
      ],
    );
  }

  Widget _readyBar() {
    final reading = _it.reading!;
    final option = _it.option;
    final amount = cashMoney(reading.amount);
    final (String label, VoidCallback? onPressed) = switch (option) {
      _ when _it.isForeign => ('Completar el gasto', widget.onExpenseForm),
      PayrollOption() => ('Abrir Nóminas', widget.onOpenPayroll),
      RegisteredOption() => (
          'Guardar el comprobante',
          _it.canNote ? _it.note : null
        ),
      _ => ('Anotar $amount', _it.canNote ? _it.note : null),
    };
    return _Button(
      key: const ValueKey('transfer-receipt-note'),
      label: label,
      busy: _it.isBusy,
      onPressed: onPressed,
      menu: [
        if (_it.isForeign)
          (
            label: 'Anotarlo igual',
            icon: Icons.edit_note,
            onSelected: _it.noteAnyway,
          ),
        ...widget.menu,
      ],
    );
  }

  // Anotado -------------------------------------------------------------------

  List<Widget> _noted() {
    final receipt = _it.noted!;
    final headline = notedReceiptHeadline(receipt, today: _today);
    return [
      _Notice(
        key: const ValueKey('transfer-receipt-noted'),
        icon: Icons.check,
        title: headline.title,
        detail: headline.detail,
        isDone: !receipt.already,
        action: receipt.already || receipt.bankOn != null ? null : 'Deshacer',
        busy: _it.isBusy,
        onAction: _it.undo,
      ),
      if (_it.problem case final problem?)
        _Notice(
          key: const ValueKey('transfer-receipt-problem'),
          title: problem.label,
          warns: true,
        ),
      if (receipt.already)
        _hero(
          who: receipt.party ?? receipt.payee,
          amount: receipt.amount,
          detail: receiptWhen(receipt.on, today: _today, time: receipt.time),
        ),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Datum(notedReceiptTitle(receipt), 'Pagado'),
        const AISurfaceRule.inner(),
        switch (_it.imageState) {
          ReceiptImageState.failed => _Datum(
              'Comprobante',
              'Reintentar',
              key: const ValueKey('transfer-receipt-image-retry'),
              onTap: _it.retryImage,
            ),
          ReceiptImageState.saving => const _Datum('Comprobante', 'Subiendo…'),
          _ => _Datum('Comprobante',
              receipt.fileId == null ? 'Sin imagen' : 'Guardado'),
        },
        const AISurfaceRule.inner(),
        _Datum('Cartola', notedReceiptBank(receipt),
            isQuiet: receipt.bankOn == null),
      ]),
    ];
  }

  Widget? _notedBar() {
    final receipt = _it.noted!;
    final send = widget.onSend;
    final canSend = send != null &&
        (receipt.sendToChat != null ||
            receipt.sendToUser != null &&
                receipt.sendToUser != widget.viewerId);
    final name = (receipt.party ?? receipt.payee).trim();
    // «Mandárselo a Tomás»; un proveedor va con su nombre entero.
    final who = receipt.partyKind == ReceiptPartyKind.employee
        ? name.split(' ').first
        : name;
    // En una conversación no hay qué cerrar.
    if (!canSend && widget.compact) return null;
    return _Button(
      key: const ValueKey('transfer-receipt-done'),
      label: canSend ? 'Mandárselo a $who' : 'Listo',
      onPressed: canSend ? () => send(receipt) : widget.onClose,
    );
  }
}

/// La barra de abajo, fuera del alcance de los gestos del teléfono.
class _Bar extends StatelessWidget {
  const _Bar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const AISurfaceRule(),
            Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: child),
          ]),
        ),
      );
}

/// El botón de la pantalla, y a su lado lo demás.
class _Button extends StatelessWidget {
  const _Button({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.menu = const [],
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final List<ReceiptMenuItem> menu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isOff = onPressed == null || busy;
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    return Row(children: [
      Expanded(
        child: Semantics(
          container: true,
          button: true,
          enabled: !isOff,
          child: Material(
            color: isOff && !busy
                ? scheme.surfaceContainerHigh
                : scheme.inverseSurface,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: isOff ? null : onPressed,
              child: Container(
                height: 50,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: busy
                    ? SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: scheme.onInverseSurface,
                        ),
                      )
                    : Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: isOff
                              ? scheme.onSurfaceVariant
                              : scheme.onInverseSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
      if (menu.isNotEmpty) ...[
        const SizedBox(width: 8),
        PopupMenuButton<int>(
          key: const ValueKey('transfer-receipt-more'),
          tooltip: 'Más opciones',
          enabled: !busy,
          onSelected: (index) => menu[index].onSelected(),
          itemBuilder: (context) => [
            for (final (index, item) in menu.indexed)
              PopupMenuItem(
                value: index,
                height: 48,
                child: Row(children: [
                  Icon(item.icon, size: 20, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Flexible(child: Text(item.label)),
                ]),
              ),
          ],
          child: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.more_horiz, color: scheme.onSurface),
          ),
        ),
      ],
    ]);
  }
}

/// A quién, cuánto y cuándo, con su comprobante en chico.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.who,
    required this.amount,
    required this.detail,
    this.image,
    this.isImage = true,
    this.isSmall = false,
  });

  final String who;
  final int amount;
  final String detail;
  final Uint8List? image;
  final bool isImage;
  final bool isSmall;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: AISurface.inset, vertical: 14),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'A $who',
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.3,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  cashMoney(amount),
                  style: TextStyle(
                    fontSize: isSmall ? 28 : 34,
                    height: 1.12,
                    letterSpacing: -.6,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (image case final bytes?) ...[
          const SizedBox(width: 14),
          _Thumbnail(bytes: bytes, isImage: isImage),
        ],
      ]),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.bytes, required this.isImage});

  final Uint8List bytes;
  final bool isImage;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final picture = isImage
        ? Image.memory(
            bytes,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            cacheWidth: (96 * MediaQuery.devicePixelRatioOf(context)).round(),
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const Icon(Icons.receipt_long),
          )
        : Icon(Icons.picture_as_pdf_outlined, color: scheme.onSurfaceVariant);
    return Semantics(
      container: true,
      button: isImage,
      label: isImage ? 'Ver el comprobante' : 'Comprobante en PDF',
      onTap: isImage ? () => _open(context) : null,
      child: ExcludeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: isImage ? () => _open(context) : null,
          child: Container(
            width: 48,
            height: 78,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
              border:
                  Border.all(color: VinabikeThemeRoles.of(context).hairline),
            ),
            child: picture,
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context) => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.all(20),
          child: Stack(children: [
            InteractiveViewer(child: Image.memory(bytes)),
            Positioned(
              top: 6,
              right: 6,
              child: IconButton.filledTonal(
                tooltip: 'Cerrar',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ),
          ]),
        ),
      );
}

/// Se está leyendo.
class ReceiptReading extends StatelessWidget {
  const ReceiptReading({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Says('Leyendo…', key: ValueKey('transfer-receipt-reading')),
            SizedBox(height: 10),
            LinearProgressIndicator(
              minHeight: 4,
              borderRadius: BorderRadius.all(Radius.circular(2)),
            ),
          ],
        ),
      );
}

/// No se pudo leer, y se puede intentar otra vez.
class ReceiptUnread extends StatelessWidget {
  const ReceiptUnread({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(children: [
        const Expanded(child: _Says('No se pudo leer')),
        FilledButton.tonalIcon(
          key: const ValueKey('transfer-receipt-read-again'),
          onPressed: onRetry,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Reintentar'),
        ),
      ]);
}

class _Says extends StatelessWidget {
  const _Says(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: Theme.of(context)
            .textTheme
            .bodyLarge
            ?.copyWith(fontWeight: FontWeight.w500),
      );
}

/// Qué pasó, o qué hay que mirar antes de seguir.
class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.title,
    this.detail,
    this.icon,
    this.isDone = false,
    this.warns = false,
    this.action,
    this.onAction,
    this.busy = false,
  });

  final String title;
  final String? detail;
  final IconData? icon;
  final bool isDone;
  final bool warns;
  final String? action;
  final VoidCallback? onAction;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final tone = isDone
        ? roles.success
        : warns
            ? roles.warning
            : roles.info;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AISurface.inset, vertical: 12),
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(children: [
          if (icon case final icon?) ...[
            Icon(icon, size: 24, color: tone.onContainer),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: tone.onContainer,
                  ),
                ),
                if (detail case final detail? when detail.isNotEmpty)
                  Text(
                    detail,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: tone.onContainer,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
          if (action case final action?) ...[
            const SizedBox(width: 8),
            TextButton(
              key: const ValueKey('transfer-receipt-undo'),
              onPressed: busy ? null : onAction,
              style: TextButton.styleFrom(
                foregroundColor: tone.onContainer,
                minimumSize: const Size(48, 48),
              ),
              child: Text(action,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ]),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 13, AISurface.inset, 1),
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
}

/// Un renglón que se elige o que se abre.
class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.title,
    this.detail,
    this.selected,
    this.isOpen,
    this.isBig = false,
    this.isQuiet = false,
    required this.onTap,
  });

  final String title;
  final String? detail;

  /// Es una entre varias: elegida o no.
  final bool? selected;

  /// Se abre ahí mismo: abierto o no.
  final bool? isOpen;
  final bool isBig;
  final bool isQuiet;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: selected == null,
      inMutuallyExclusiveGroup: selected != null,
      checked: selected,
      expanded: isOpen,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: isBig ? 58 : 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AISurface.inset, vertical: 9),
            child: Row(children: [
              if (selected case final selected?) ...[
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      width: selected ? 6 : 1.8,
                      color: selected ? scheme.onSurface : scheme.outline,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: isBig ? 16 : 14.5,
                        height: 1.3,
                        fontWeight: isBig ? FontWeight.w600 : FontWeight.w500,
                        color: isQuiet
                            ? scheme.onSurfaceVariant
                            : scheme.onSurface,
                      ),
                    ),
                    if (detail case final detail?)
                      Text(
                        detail,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),
              if (isOpen case final isOpen?)
                Icon(isOpen ? Icons.expand_less : Icons.expand_more,
                    size: 22, color: scheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Un dato: su nombre callado y lo que vale.
class _Datum extends StatelessWidget {
  const _Datum(this.title, this.value,
      {super.key, this.isQuiet = false, this.onTap});

  final String title;
  final String value;
  final bool isQuiet;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AISurface.inset, vertical: 10),
        child: Row(children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                  fontSize: 14.5, height: 1.3, color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.3,
              fontWeight: onTap == null ? FontWeight.w500 : FontWeight.w700,
              color: isQuiet ? scheme.onSurfaceVariant : scheme.onSurface,
            ),
          ),
        ]),
      ),
    );
    return onTap == null
        ? row
        : Semantics(
            container: true,
            button: true,
            child: InkWell(onTap: onTap, child: row),
          );
  }
}

/// A quién fue, entre toda la gente a la que se le ha pagado.
class _PartyPicker extends StatefulWidget {
  const _PartyPicker({required this.parties, required this.onChosen});

  final List<ReceiptParty> parties;
  final ValueChanged<ReceiptParty> onChosen;

  @override
  State<_PartyPicker> createState() => _PartyPickerState();
}

class _PartyPickerState extends State<_PartyPicker> {
  static const _shown = 8;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final search = RowSearch(_query);
    final found = [
      for (final party in widget.parties)
        if (search.matches(party.names.isEmpty ? [party.name] : party.names))
          party,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding:
              const EdgeInsets.fromLTRB(AISurface.inset, 0, AISurface.inset, 8),
          child: TextField(
            key: const ValueKey('transfer-receipt-party-search'),
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Trabajador, proveedor u otro',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        for (final party in found.take(_shown)) ...[
          const AISurfaceRule.inner(),
          _Line(
            key: ValueKey('transfer-receipt-party-${party.id ?? party.name}'),
            title: party.name,
            detail: switch (party.kind) {
              ReceiptPartyKind.employee => 'Del equipo',
              ReceiptPartyKind.supplier => 'Proveedor',
              ReceiptPartyKind.payee => 'De los gastos',
            },
            onTap: () => widget.onChosen(party),
          ),
        ],
      ],
    );
  }
}
