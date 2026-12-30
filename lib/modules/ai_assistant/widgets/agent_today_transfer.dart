import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/unsaved_work.dart';
import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../accounting/models/cash_count_copy.dart'
    show cashMoney, cashPlainDay;
import '../../bikeshop/models/job_parts_copy.dart' show jobPartShortDay;
import '../../messaging/models/chat_attachment_draft.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../messaging/services/messaging_service.dart';
import '../../purchases/models/supplier_due.dart';
import '../../purchases/models/supplier_due_copy.dart';
import '../../purchases/models/supplier_quote.dart';
import '../../purchases/models/supplier_quote_copy.dart';
import '../../purchases/models/supplier_transfer.dart';
import '../../purchases/models/supplier_transfer_copy.dart';
import '../../purchases/services/supplier_dues_service.dart';
import '../../purchases/services/supplier_transfer_service.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../models/agent_today_sheet_copy.dart';
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart';
import 'agent_today_sheet_parts.dart';
import 'agent_today_sheet_view.dart';
import 'agent_today_transfer_parts.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart' show AILink;

/// El comprobante que eligió una persona.
typedef TransferProof = ({Uint8List bytes, String name});

/// De dónde sale el comprobante. Una prueba pone el suyo.
@visibleForTesting
Future<TransferProof?> Function() pickTransferProof = pickTransferProofFile;

/// Una foto o un PDF del equipo.
Future<TransferProof?> pickTransferProofFile() async {
  final result = await FilePicker.platform.pickFiles(
    withData: true,
    type: FileType.custom,
    allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'heic', 'pdf'],
  );
  final file = result?.files.firstOrNull;
  final bytes = file?.bytes;
  return file == null || bytes == null ? null : (bytes: bytes, name: file.name);
}

/// «Transferir a un proveedor», entera: cuánto y a quién, qué mirar antes, y
/// dejarla anotada con de dónde salió, cuándo y su comprobante (dueño,
/// 2026-12-29: «¿qué es lo que ejecutaría el botón de ya transferí?»).
///
/// La plata la mueve una persona en su banco. «Anotar» deja el asiento, saca lo
/// que debía el proveedor si se descontó, y la compra que llegue después la usa
/// sola. Se deshace mientras la cartola no la haya mostrado.
///
/// Si ya salió una imagen por su chat ([AgentTodayKind.orderNote]), la ficha
/// parte de ella: se mira, y con un toque queda anotada con ese comprobante, o
/// se dice que era otra cosa y vuelve a estar por transferir.
class AgentTodayTransfer extends StatefulWidget {
  const AgentTodayTransfer({super.key, required this.item, required this.now});

  final AgentTodayItem item;
  final DateTime now;

  @override
  State<AgentTodayTransfer> createState() => _AgentTodayTransferState();
}

/// Lo que se va llenando. Vive en la ficha y no en la pantalla: abrir el chat
/// para preguntar algo y volver no pierde nada.
class _Draft {
  /// La misma en cada reintento.
  String operationKey = _newKey();
  SupplierTransferSheet? sheet;
  final Set<String> discounted = {};

  /// Lo último que se llevó copiado al banco. Si después cambia el descuento,
  /// lo copiado ya no es lo que hay que transferir.
  int? copied;

  /// Escrito a mano. Nulo: lo que pide, menos lo que se descuenta.
  int? amount;
  SupplierTransferSource source = SupplierTransferSource.bank;

  /// Nulo: hoy, o el día en que salió la imagen.
  DateTime? on;
  TransferProof? proof;

  /// Lo que quedó anotado, o la compra en que ya estaba pagada.
  SupplierAdvance? noted;
  SupplierPaidPurchase? paid;
  bool proofFailed = false;

  static String _newKey() => 'supplier-transfer:${const Uuid().v4()}';

  /// Se deshizo: lo elegido queda, y es otra anotación.
  void again() => operationKey = _newKey();
}

class _AgentTodayTransferState extends State<AgentTodayTransfer>
    with HoldsUnsavedWork {
  late final AgentTodayController _today = context.read<AgentTodayController>();
  late final _Draft _draft;
  final _amountField = TextEditingController();

  bool _failed = false;
  bool _noting = false;

  /// Los renglones abiertos.
  final Set<String> _opened = {};

  /// Lo recién copiado: `monto` o `cuenta`.
  String? _copied;
  Timer? _copiedTimer;

  bool _proofBusy = false;

  SupplierTransferService get _service => SupplierTransferService.shared;
  AgentTodaySheet get _sheet => _today.sheet;
  SupplierTransferSheet? get _data => _draft.sheet;

  @override
  bool get holdsUnsavedWork =>
      _proofBusy ||
      (_draft.noted == null && _draft.proof != null) ||
      _opened.contains(_amountRow);

  static const _amountRow = 'monto';
  static const _sourceRow = 'salio';
  static const _dayRow = 'fecha';

  @override
  void initState() {
    super.initState();
    _draft = _sheet.draft<_Draft>() ?? _Draft();
    _sheet.keepDraft(_draft);
    unawaited(_load());
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _amountField.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final sheet = await _service.sheet(widget.item.key);
      if (!mounted) return;
      setState(() {
        _draft.sheet = sheet;
        _failed = sheet == null;
        final still = {for (final due in sheet?.discounts ?? const []) due.id};
        _draft.discounted.removeWhere((id) => !still.contains(id));
      });
      // Otra persona la anotó mientras se miraba.
      final advance = sheet?.advance;
      if (advance != null && _draft.noted == null && _sheet.outcome == null) {
        _finish(advance, byOther: true);
      } else if (advance != null) {
        setState(() => _draft.noted = advance);
      }
    } on SupplierTransferException {
      if (mounted) setState(() => _failed = true);
    }
  }

  // ── Lo que se decide ────────────────────────────────────────────────────

  String get _supplier =>
      _data?.supplier ?? widget.item.order?.supplier ?? 'el proveedor';

  /// Lo que pide el proveedor.
  int get _asked => _data?.total ?? widget.item.order?.total?.round() ?? 0;

  int get _discount => [
        for (final due in _data?.discounts ?? const <SupplierDue>[])
          if (_draft.discounted.contains(due.id)) due.amount ?? 0,
      ].fold(0, (sum, amount) => sum + amount);

  int get _amount => _draft.amount ?? (_asked - _discount).clamp(0, _asked);

  /// Se pregunta por una imagen que ya salió.
  bool get _asksProof => widget.item.kind == AgentTodayKind.orderNote;
  SupplierTransferProof? get _sent => _asksProof ? _data?.proof : null;

  /// Quien manda el comprobante acaba de transferir.
  DateTime get _on => _draft.on ?? supplierTransferDay(_sent?.at ?? widget.now);

  /// Sin su ficha, o con el interruptor apagado, sólo sale de la lista.
  bool get _canNote => _data?.isOn ?? false;

  void _toggleDiscount(SupplierDue due) => setState(() {
        if (!_draft.discounted.remove(due.id)) _draft.discounted.add(due.id);
        _draft.amount = null;
      });

  Future<void> _copy(String text, {required String what}) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = what);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  void _copyAmount() {
    _draft.copied = _amount;
    unawaited(_copy(supplierTransferCopyAmount(_amount), what: 'monto'));
  }

  /// Un renglón se abre o se cierra. Al anotar, de a uno: lo abierto se elige y
  /// se guarda.
  void _toggle(String row) => setState(() {
        if (!_opened.remove(row)) _opened.add(row);
      });

  void _toggleData(String row) {
    final opens = !_opened.contains(row);
    if (_opened.contains(_amountRow)) _keepAmount();
    setState(() {
      _opened.removeAll(const [_amountRow, _sourceRow, _dayRow]);
      if (opens) _opened.add(row);
    });
    if (opens && row == _amountRow) {
      _amountField.value = const ClpAmountInputFormatter().formatEditUpdate(
          TextEditingValue.empty, TextEditingValue(text: '$_amount'));
    }
  }

  void _pick(VoidCallback change) => setState(() {
        change();
        _opened.removeAll(const [_sourceRow, _dayRow]);
      });

  // ── Escribirle ──────────────────────────────────────────────────────────

  /// Deja escrito en su chat un solo mensaje con todo lo que falta: lo que no
  /// viene en esta cotización y las piezas que quedaron de antes. Lo manda una
  /// persona. Si ya tenía algo escrito ahí, se suma.
  Future<void> _ask() async {
    final sheet = _data;
    final chatId = sheet?.chatId;
    if (sheet == null || chatId == null) return;
    final chats = context.read<ChatProvider>();
    final toolbar = context.read<RightToolbarService>();
    final greeting = await _greeting();
    if (!mounted) return;
    final before = chats.getConversationDraft(chatId)?.body.trim() ?? '';
    final text = supplierTransferQuestion(
      quote: sheet.quote,
      pieces: sheet.pieces,
      greeting: greeting,
      greeted: before.isNotEmpty,
    );
    if (text == null) return;
    // Volver a tocarlo no lo escribe dos veces: con o sin el saludo es lo mismo.
    final isThere = before.contains(text) ||
        before ==
            supplierTransferQuestion(
              quote: sheet.quote,
              pieces: sheet.pieces,
              greeting: greeting,
            );
    if (!isThere) {
      chats.setConversationDraft(
        chatId,
        before.isEmpty ? text : '$before\n\n$text',
        title: 'Para $_supplier',
        subtitle: 'Sin enviar',
      );
    }
    toolbar.openChat(chatId, supplier: true);
  }

  Future<String?> _greeting() async {
    final supplierId = _data?.supplierId;
    if (supplierId == null) return null;
    try {
      return await context
          .read<MessagingService>()
          .getSupplierPrimaryContactGreeting(supplierId);
    } catch (error) {
      debugPrint('[AgentToday] supplier greeting: $error');
      return null;
    }
  }

  void _openChat() {
    final chatId = _data?.chatId ?? widget.item.conversationId;
    if (chatId != null) {
      context.read<RightToolbarService>().openChat(chatId, supplier: true);
    }
  }

  // ── Anotarla ────────────────────────────────────────────────────────────

  Future<void> _pickDay() async {
    final today = supplierTransferDay(widget.now);
    final picked = await showDatePicker(
      context: context,
      initialDate: _on,
      firstDate: supplierTransferDay(widget.now, daysAgo: 120),
      lastDate: today,
    );
    if (picked != null && mounted) _pick(() => _draft.on = picked);
  }

  Future<void> _pickProof() async {
    final TransferProof? proof;
    try {
      proof = await pickTransferProof();
    } catch (error) {
      debugPrint('[AgentToday] transfer proof: $error');
      _say('No se pudo abrir el archivo');
      return;
    }
    if (proof == null || !mounted) return;
    setState(() {
      _draft.proof = proof;
      _draft.proofFailed = false;
    });
    if (_draft.noted case final advance?) unawaited(_saveProof(advance));
  }

  void _keepAmount() {
    final typed = int.tryParse(_amountField.text.replaceAll(RegExp(r'\D'), ''));
    setState(() {
      _opened.remove(_amountRow);
      if (typed != null && typed > 0) {
        _draft.amount = typed == _asked - _discount ? null : typed;
      }
    });
  }

  Future<void> _note({bool again = false}) async {
    if (_noting) return;
    if (_opened.contains(_amountRow)) _keepAmount();
    if (_amount <= 0) return;
    _say(null);
    setState(() => _noting = true);
    try {
      final answer = await _service.note(
        operationKey: _draft.operationKey,
        key: widget.item.key,
        amount: _amount,
        on: _on,
        source: _draft.source,
        dues: _draft.discounted.toList(),
        again: again,
      );
      if (answer.advance case final advance?) {
        _finish(advance, byOther: advance.wasNoted);
        if (mounted && _draft.proof != null && !advance.wasNoted) {
          unawaited(_saveProof(advance));
        }
      } else if (answer.paid case final paid?) {
        _draft.paid = paid;
        _today.settle(widget.item);
        unawaited(_today.mark(widget.item, AgentTodayDecision.done));
        _sheet.finish(AgentTodayOutcome(
          'Ya estaba pagada',
          detail: [
            if (paid.number != null) 'Factura ${paid.number}',
            cashMoney(paid.amount),
            cashPlainDay(paid.on, now: widget.now),
          ].join(' · '),
        ));
      }
    } on SupplierTransferException catch (error) {
      if (error.problem == SupplierTransferProblem.dueGone) {
        // Lo que debía cambió en otra pantalla: se vuelve a leer y a mirar.
        _sheet.showStep(null);
        unawaited(_load());
      }
      _say(error.problem.label);
    } finally {
      if (mounted) setState(() => _noting = false);
    }
  }

  void _finish(SupplierAdvance advance, {required bool byOther}) {
    _draft.noted = advance;
    _today.settle(widget.item);
    final detail =
        agentTodaySentence(supplierAdvanceDetail(advance, now: widget.now));
    _sheet.finish(byOther
        ? AgentTodayOutcome(
            'Ya estaba anotada: ${cashMoney(advance.amount)}',
            detail: [detail, if (advance.by != null) advance.by!].join(' · '),
          )
        // No «Transferido»: la plata la movió una persona en su banco.
        : AgentTodayOutcome(
            'Pago anotado · ${cashMoney(advance.amount)}',
            detail: detail,
            undo: () => _undo(advance),
          ));
  }

  Future<String?> _undo(SupplierAdvance advance) async {
    try {
      await _service.undo(advance.id);
    } on SupplierTransferException catch (error) {
      return error.problem.label;
    }
    _draft
      ..noted = null
      ..again();
    // La fila ya está de vuelta cuando la ficha se reabre.
    await _today.refresh(quiet: true);
    return null;
  }

  Future<void> _saveProof(SupplierAdvance advance) async {
    final proof = _draft.proof;
    if (proof == null || _proofBusy) return;
    setState(() {
      _proofBusy = true;
      _draft.proofFailed = false;
    });
    try {
      final fileId = await _service.saveProof(
        bytes: proof.bytes,
        fileName: proof.name,
        supplierId: advance.supplierId,
        supplier: _supplier,
      );
      final saved = await _service.attachProof(advance.id, fileId);
      if (mounted) setState(() => _draft.noted = saved);
    } on SupplierTransferException {
      if (mounted) setState(() => _draft.proofFailed = true);
    } finally {
      if (mounted) setState(() => _proofBusy = false);
    }
  }

  /// El comprobante, puesto en su chat y sin mandar.
  Future<void> _sendProof(SupplierAdvance advance) async {
    final chatId = _data?.chatId;
    if (chatId == null || _proofBusy) return;
    final chats = context.read<ChatProvider>();
    final toolbar = context.read<RightToolbarService>();
    setState(() => _proofBusy = true);
    try {
      final proof = _draft.proof ??
          (advance.proofFileId == null
              ? null
              : await _service.proof(advance.proofFileId!));
      if (proof == null) return _say('No se encontró el comprobante');
      final greeting = await _greeting();
      final extension = proof.name.split('.').last.toLowerCase();
      chats.offerComposerAttachments(
        chatId,
        [
          PendingChatAttachment(
            id: 'supplier-transfer-${advance.id}',
            fileName: proof.name,
            bytes: proof.bytes,
            extension: extension,
            isImage: extension != 'pdf',
          ),
        ],
        text: supplierTransferProofText(
          advance,
          discounted: [
            for (final due in _data?.discounts ?? const <SupplierDue>[])
              if (_draft.discounted.contains(due.id)) due,
          ],
          greeting: greeting,
        ),
      );
      toolbar.openChat(chatId, supplier: true);
    } on SupplierTransferException {
      _say('No se encontró el comprobante');
    } finally {
      if (mounted) setState(() => _proofBusy = false);
    }
  }

  /// Como antes de poder anotarla: sale de la lista y se deshace.
  void _justMark() {
    final item = widget.item;
    _sheet.finish(AgentTodayOutcome('Fuera de la lista', undo: () async {
      if (await _today.mark(item, AgentTodayDecision.back) != null) {
        return 'No se pudo deshacer';
      }
      await _today.refresh(quiet: true);
      return null;
    }));
    unawaited(() async {
      if (await _today.mark(item, AgentTodayDecision.done) != null) {
        _sheet.takeBack(item.key);
        _say('No se pudo guardar');
      }
    }());
  }

  /// La imagen era otra cosa: la base la descarta y vuelve «Transferir a …».
  void _notProof() {
    final item = widget.item;
    // Es la que sigue, en cuanto la lista la traiga de vuelta.
    _sheet.putNext(item.key.replaceFirst(RegExp(r':note$'), ':pay'));
    _sheet.finish(AgentTodayOutcome(
      'Sigue por transferir',
      detail: 'La imagen era otra cosa',
      undo: () async {
        if (await _today.mark(item, AgentTodayDecision.back) != null) {
          return 'No se pudo deshacer';
        }
        await _today.refresh(quiet: true);
        return null;
      },
    ));
    unawaited(() async {
      final error = await _today.markAll([item], AgentTodayDecision.dismissed,
          note: agentTodayNotProof);
      if (error != null) {
        _sheet.takeBack(item.key);
        _say('No se pudo guardar');
        return;
      }
      // «Transferir a …» vuelve a la lista al tiro.
      await _today.refresh(quiet: true);
    }());
  }

  /// Una cotización que no se compra se descarta también en su chat.
  Future<Future<void> Function()?> _dismissed(String reason) async {
    final quote = _data?.quote;
    if (reason != agentTodayNotBuying || quote == null) return null;
    final dues = SupplierDuesService.shared;
    if (!await dues.dropQuote(quote)) return null;
    return () => dues.dropQuote(quote, back: true);
  }

  void _say(String? problem) {
    if (mounted && _sheet.item?.key == widget.item.key) {
      _sheet.showProblem(problem);
    }
  }

  // ── Lo que se ve ────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final step = context.watch<AgentTodayController>().sheet.step;
    final noting = _asksProof || step == AgentTodaySheetStep.note;
    final loading = _data == null && !_failed;
    return AgentTodaySheetFrame(
      item: widget.item,
      now: widget.now,
      action: noting
          ? AgentTodaySheetAction(
              'Anotar ${cashMoney(_amount)}',
              _amount > 0 && _canNote ? (_) => unawaited(_note()) : null,
              busy: _noting || loading,
            )
          : AgentTodaySheetAction(
              'Ya transferí',
              (_) => _canNote
                  ? _sheet.showStep(AgentTodaySheetStep.note)
                  : _justMark(),
              busy: loading,
            ),
      onDismissed: _dismissed,
      after: _after(context),
      children: [
        if (_asksProof) ..._sentProof(context) else if (!noting) _hero(context),
        if (noting && _data != null) _payment(context),
        if (_failed)
          AgentTodaySheetCard(children: [
            AgentTodaySheetRow(
              title: 'No cargó el detalle',
              trailing: AgentTodaySheetButton(
                label: 'Reintentar',
                onPressed: () => unawaited(_load()),
              ),
            ),
          ])
        else if (loading)
          const AgentTodaySheetLoading()
        else if (!noting)
          ..._details(context),
      ],
    );
  }

  TextStyle _muted(BuildContext context) => TextStyle(
        fontSize: 13.5,
        height: 1.4,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// A lo que se vino: cuánto, con «Copiar» al lado, a quién en su banco, y lo
  /// único que cambia ese monto.
  Widget _hero(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = _muted(context);
    final ref = _data?.ref ?? widget.item.order?.ref;
    final at = _data?.at ?? widget.item.chat?.at;
    final copied = _draft.copied;
    final account = _data?.account;
    final bankName = _data?.bankName;
    final funds = _data?.bankFunds;
    return AgentTodaySheetCard(marks: true, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(
            AISurface.inset, 14, AISurface.inset - AILink.padding, 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                if (_data?.isQuote ?? widget.item.key.startsWith('quote:'))
                  ref == null ? 'Cotización' : 'Cotización $ref'
                else
                  ref == null ? 'Pedido' : 'Pedido $ref',
                if (at != null) agentTodayWhen(at, now: widget.now),
              ].join(' · '),
              style: muted,
            ),
            Row(children: [
              Expanded(
                child: Text(
                  cashMoney(_amount),
                  key: const ValueKey('agent-today-transfer-amount'),
                  style: TextStyle(
                    fontSize: 33,
                    height: 1.25,
                    letterSpacing: -0.9,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TransferCopyLink(
                key: const ValueKey('agent-today-transfer-copy'),
                what: 'el monto',
                isDone: _copied == _amountRow,
                onPressed: _copyAmount,
              ),
            ]),
            if (copied != null && copied != _amount)
              Text(
                'Copiaste ${cashMoney(copied)}',
                style: muted.copyWith(
                  fontWeight: FontWeight.w600,
                  color: agentTodayUrgentInk(context),
                ),
              )
            else if (_amount != _asked)
              Text(
                _discount > 0 && _amount == _asked - _discount
                    ? '${cashMoney(_asked)} menos ${cashMoney(_discount)} '
                        'a favor'
                    : 'Pidió ${cashMoney(_asked)}',
                style: muted,
              ),
            if (bankName != null)
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: 'En el banco: ', style: muted),
                  TextSpan(
                    text: bankName,
                    style: muted.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ]),
              ),
          ],
        ),
      ),
      // Lo que detiene un pago no se guarda en una línea que se abre.
      if (funds != null && funds < _amount)
        AgentTodaySheetRow(
          title: 'No alcanza en el banco',
          warns: true,
          value: 'hay ${cashMoney(funds)}',
        ),
      // Cambió, o nunca se le ha transferido: sus datos van a la vista.
      if (account != null && (account.isChanged || bankName == null))
        _accountFold(account, startsOpen: true),
      ..._discounts(),
      if (_mismatch() case final mismatch?) mismatch,
    ]);
  }

  List<Widget> _discounts() => [
        for (final due in _data?.discounts ?? const <SupplierDue>[])
          AgentTodaySheetCheck(
            key: ValueKey('agent-today-discount-${due.id}'),
            title: 'Descontar ${supplierDueTitle(due)}',
            detail: _dueWhere(due),
            isOn: _draft.discounted.contains(due.id),
            onTap: () => _toggleDiscount(due),
          ),
      ];

  Widget _accountFold(
    SupplierBankAccount account, {
    bool startsOpen = false,
  }) {
    final isOpen = _opened.contains('cuenta') != startsOpen;
    return AgentTodaySheetFold(
      key: const ValueKey('agent-today-transfer-account'),
      title: account.isChanged ? 'Su cuenta cambió' : 'Su cuenta',
      detail: account.isChanged ? 'Antes mandó otros números' : null,
      warns: account.isChanged,
      isOpen: isOpen,
      onTap: () => _toggle('cuenta'),
      child: TransferAccount(
        account: account,
        when: agentTodaySentence(agentTodayWhen(account.at, now: widget.now)),
        isCopied: _copied == 'cuenta',
        onCopy: () => unawaited(_copy(account.text, what: 'cuenta')),
      ),
    );
  }

  /// Lo que no calza con lo pedido, en una sola línea que se abre: qué no viene,
  /// qué subió y qué quedó debiendo de antes. Adentro, la única pregunta que
  /// hay que hacerle.
  Widget? _mismatch() {
    final sheet = _data;
    if (sheet == null) return null;
    final quote = sheet.quote;
    final gap = [...?quote?.missing, ...?quote?.less];
    final raised = quote?.raised ?? const <SupplierQuoteLine>[];
    final pieces = sheet.pieces;
    final hasGap = quote?.hasGap ?? false;
    final said = [
      if (gap.isNotEmpty)
        '${gap.length} de ${quote!.asked} '
            '${gap.length == 1 ? 'incompleto' : 'incompletos'}'
      else if (hasGap)
        '${cashMoney(quote!.under!)} menos que lo pedido',
      if (raised.isNotEmpty)
        '${raised.length} ${raised.length == 1 ? 'subió' : 'subieron'} '
            'de precio',
      if (pieces.length == 1)
        'nos falta ${supplierDueTitle(pieces.single)}'
      else if (pieces.isNotEmpty)
        'nos faltan ${pieces.length} cosas de antes',
    ];
    if (said.isEmpty) return null;
    return AgentTodaySheetFold(
      key: const ValueKey('agent-today-transfer-mismatch'),
      title: agentTodaySentence(said.first),
      detail: said.length == 1 ? null : said.skip(1).join(' · '),
      warns: true,
      isOpen: _opened.contains('falta'),
      onTap: () => _toggle('falta'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TransferLines(lines: [
            for (final line in gap)
              (name: line.name, note: supplierQuoteLineLack(line)),
            for (final line in raised)
              (name: line.name, note: supplierQuoteLineRise(line)),
            for (final due in pieces)
              (
                name: agentTodaySentence(supplierDueTitle(due)),
                note: switch (due.since) {
                  final since? =>
                    'falta desde ${jobPartShortDay(since, now: widget.now)}',
                  null => 'falta de antes',
                },
              ),
          ]),
          if ((hasGap || pieces.isNotEmpty) && sheet.chatId != null)
            AgentTodaySheetRow(
              key: const ValueKey('agent-today-transfer-ask'),
              title: 'Preguntar por lo que falta',
              trailing: const AgentTodaySheetMark.goes(),
              onTap: () => unawaited(_ask()),
            ),
        ],
      ),
    );
  }

  /// La fecha no se parte en dos renglones.
  String? _dueWhere(SupplierDue due) {
    final where = supplierDueWhere(due, now: widget.now)
        .replaceAll(RegExp(r'(?<=\d) (?=[a-z]{3}\b)'), '\u00A0');
    return where.isEmpty ? null : agentTodaySentence(where);
  }

  /// Lo que casi nunca se mira, un renglón cada cosa.
  List<Widget> _details(BuildContext context) {
    final sheet = _data!;
    final lines = sheet.lines;
    final account = sheet.account;
    final paid = sheet.lastAmount;
    final funds = sheet.bankFunds;
    final message = sheet.message;
    final said =
        message?.text ?? (message?.isImage == true ? 'Una foto' : null);
    final rows = [
      if (lines.isNotEmpty)
        AgentTodaySheetFold(
          key: const ValueKey('agent-today-transfer-products'),
          title: 'Qué trae',
          value: lines.length == 1 ? '1 producto' : '${lines.length} productos',
          isOpen: _opened.contains('trae'),
          onTap: () => _toggle('trae'),
          child: TransferProducts(lines: lines),
        ),
      if (paid != null)
        AgentTodaySheetRow(
          title: 'Último pago',
          value: [
            cashMoney(paid),
            if (sheet.lastOn case final on?)
              jobPartShortDay(on, now: widget.now),
          ].join(' · '),
        ),
      if (funds != null && funds >= _amount)
        AgentTodaySheetRow(
            title: 'Disponible en el banco', value: cashMoney(funds)),
      if (account != null && !account.isChanged && sheet.bankName != null)
        _accountFold(account),
      if (sheet.chatId != null || widget.item.conversationId != null)
        AgentTodaySheetRow(
          key: const ValueKey('agent-today-transfer-chat'),
          title: 'Su chat',
          detail: said,
          detailLines: 2,
          trailing: const AgentTodaySheetMark.goes(),
          onTap: _openChat,
        ),
    ];
    return [
      if (rows.isNotEmpty) AgentTodaySheetCard(marks: true, children: rows),
    ];
  }

  /// La imagen que salió, y decir que no era.
  List<Widget> _sentProof(BuildContext context) {
    final sent = _sent;
    if (sent == null) return const [];
    return [
      AgentTodaySheetCard(marks: true, children: [
        TransferSentProof(
          proof: sent,
          chatId: _data?.chatId ?? widget.item.conversationId,
          when: 'Enviada ${agentTodayWhen(sent.at, now: widget.now)}',
          onChat: _openChat,
        ),
        AgentTodaySheetRow(
          key: const ValueKey('agent-today-transfer-not-proof'),
          title: agentTodayNotProof,
          trailing: const AgentTodaySheetMark.goes(),
          onTap: _notProof,
        ),
      ]),
    ];
  }

  /// Los datos del pago, ya puestos en lo de siempre: se tocan para cambiarlos.
  Widget _payment(BuildContext context) {
    final proof = _draft.proof;
    final today = supplierTransferDay(widget.now);
    final yesterday = supplierTransferDay(widget.now, daysAgo: 1);
    final other = _on != today && _on != yesterday;
    final day = _on == today
        ? 'Hoy'
        : _on == yesterday
            ? 'Ayer'
            : agentTodaySentence(jobPartShortDay(_on, now: widget.now));
    final ref = _data?.ref;
    return AgentTodaySheetCard(marks: true, children: [
      if (_asksProof) ..._discounts(),
      AgentTodaySheetFold(
        key: const ValueKey('agent-today-transfer-amount-row'),
        title: 'Monto',
        // La imagen no se lee: es lo que pidió, y se compara mirándola.
        detail: _amount != _asked
            ? 'Pidió ${cashMoney(_asked)}'
            : _asksProof
                ? ref == null
                    ? 'Lo que pidió'
                    : 'Lo que pidió en la $ref'
                : null,
        value: cashMoney(_amount),
        isDatum: true,
        isOpen: _opened.contains(_amountRow),
        onTap: () => _toggleData(_amountRow),
        child:
            TransferAmountField(controller: _amountField, onDone: _keepAmount),
      ),
      AgentTodaySheetFold(
        key: const ValueKey('agent-today-transfer-source'),
        title: 'Salió',
        value: supplierTransferSourceLabel(_draft.source),
        isOpen: _opened.contains(_sourceRow),
        onTap: () => _toggleData(_sourceRow),
        child: TransferChoices(children: [
          for (final source in SupplierTransferSource.values)
            AgentTodaySheetChip(
              label: supplierTransferSourceLabel(source),
              selected: _draft.source == source,
              onTap: () => _pick(() => _draft.source = source),
            ),
        ]),
      ),
      AgentTodaySheetFold(
        key: const ValueKey('agent-today-transfer-day'),
        title: 'Fecha',
        value: day,
        isOpen: _opened.contains(_dayRow),
        onTap: () => _toggleData(_dayRow),
        child: TransferChoices(children: [
          AgentTodaySheetChip(
            label: 'Hoy',
            selected: _on == today,
            onTap: () => _pick(() => _draft.on = today),
          ),
          AgentTodaySheetChip(
            label: 'Ayer',
            selected: _on == yesterday,
            onTap: () => _pick(() => _draft.on = yesterday),
          ),
          AgentTodaySheetChip(
            label: other ? day : 'Otro día',
            selected: other,
            onTap: () => unawaited(_pickDay()),
          ),
        ]),
      ),
      if (!_asksProof)
        AgentTodaySheetRow(
          key: const ValueKey('agent-today-transfer-proof'),
          title: 'Comprobante',
          detail: proof?.name,
          value: proof == null ? 'Agregar' : 'Quitar',
          isDatum: true,
          trailing: const AgentTodaySheetMark.goes(),
          onTap: proof == null
              ? () => unawaited(_pickProof())
              : () => setState(() => _draft.proof = null),
        ),
    ]);
  }

  /// Lo que queda después de anotarla.
  List<Widget> _after(BuildContext context) {
    if (_draft.paid != null) {
      return [
        AgentTodaySheetCard(children: [
          AgentTodaySheetRow(
            title: 'Es otra transferencia',
            trailing: AgentTodaySheetButton(
              label: 'Anotarla',
              busy: _noting,
              onPressed: () {
                _draft.paid = null;
                unawaited(_note(again: true));
              },
            ),
          ),
        ]),
      ];
    }
    final advance = _draft.noted;
    if (advance == null) return const [];
    final hasProof = advance.proofFileId != null;
    final canSend = hasProof && _data?.chatId != null;
    final sentAt = advance.sentAt;
    return [
      AgentTodaySheetCard(marks: true, children: [
        if (sentAt != null)
          AgentTodaySheetRow(
            title: 'Comprobante',
            value: 'Enviado ${agentTodayWhen(sentAt, now: widget.now)}',
          )
        else
          AgentTodaySheetRow(
            key: const ValueKey('agent-today-transfer-proof'),
            title: 'Comprobante',
            detail: _draft.proofFailed
                ? 'No se pudo guardar'
                : canSend
                    ? 'Guardado'
                    : null,
            urgent: _draft.proofFailed,
            value: _draft.proofFailed
                ? 'Reintentar'
                : canSend
                    ? 'Ponerlo en su chat'
                    : hasProof
                        ? 'Guardado'
                        : 'Agregar',
            isDatum: true,
            trailing: _proofBusy
                ? const AgentTodaySheetMark.busy()
                : hasProof && !canSend
                    ? null
                    : const AgentTodaySheetMark.goes(),
            onTap: _proofBusy || (hasProof && !canSend)
                ? null
                : () => unawaited(_draft.proofFailed
                    ? _saveProof(advance)
                    : canSend
                        ? _sendProof(advance)
                        : _pickProof()),
          ),
        AgentTodaySheetRow(
          title: 'Compra',
          quiet: advance.invoice == null,
          value: switch (advance.invoice) {
            null => 'Por ingresar',
            SupplierAdvancePurchase(:final number?) => 'Factura $number',
            _ => 'Ingresada',
          },
        ),
        if (advance.source == SupplierTransferSource.bank)
          AgentTodaySheetRow(
            title: 'Cartola',
            quiet: advance.bankOn == null,
            value: advance.bankOn == null
                ? 'Por llegar'
                : agentTodaySentence(
                    jobPartShortDay(advance.bankOn!, now: widget.now)),
          ),
      ]),
    ];
  }
}
