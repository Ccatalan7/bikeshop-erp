import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:vinabike_erp/modules/hr/payroll/surfaces/payroll_queue_surface.dart';
import 'package:vinabike_erp/modules/hr/payroll/theme/payroll_tokens.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';
import 'package:vinabike_erp/shared/widgets/vb_notice.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  PayrollWeekCardVM week() => PayrollWeekCardVM(
        name: 'Semana 28',
        range: '07 – 13 jul',
        amountLabel: r'$267.875',
        amountCaption: 'por pagar',
        statusLabel: 'CONFIRMADA',
        tone: PayrollStateTone.neutral,
        selected: true,
        onTap: () {},
      );

  PayrollPersonRowVM row(
    int index, {
    PayrollRowStatus status = PayrollRowStatus.pendingTransfer,
    String statusLabel = 'Por pagar',
    String actionLabel = 'Pagar',
    PayrollRowActionMode actionMode = PayrollRowActionMode.direct,
    VoidCallback? onAction,
    VoidCallback? onToggle,
    bool expanded = false,
    String blockedReason = '',
    PayrollRowDestinationVM? destination,
    List<PayrollRowShortcutVM> shortcuts = const <PayrollRowShortcutVM>[],
  }) =>
      PayrollPersonRowVM(
        personId: 'employee-$index',
        name: 'Persona de prueba $index',
        initials: 'P$index',
        method: status == PayrollRowStatus.pendingCash
            ? 'Efectivo'
            : 'Transferencia bancaria',
        methodIsCash: status == PayrollRowStatus.pendingCash,
        earned: r'$172.875',
        advances: '—',
        newMoney: r'$172.875',
        paid: '—',
        status: status,
        statusLabel: statusLabel,
        statusMeta: '',
        actionLabel: actionLabel,
        actionMode: actionMode,
        blockedReason: blockedReason,
        hours: '38,5 h',
        rate: r'$4.490 / h',
        paymentsSummary: 'Sin pagos registrados',
        expanded: expanded,
        destination: destination,
        shortcuts: shortcuts,
        onToggle: onToggle ?? () {},
        onAction: onAction ?? () {},
      );

  const totals = PayrollWeekTotalsVM(
    title: 'Semana 28 · 07 – 13 jul',
    equation: r'total $487.250 − anticipos $40.000 − pagado $179.375',
    remaining: r'$267.875',
    showCommitAction: false,
    canConfirm: false,
    blockedReason:
        'S28 pasa a Pagada automáticamente cuando sus saldos lleguen a \$0.',
    nextActionLabel: 'Pagar nómina',
  );

  Future<void> pumpQueue(
    WidgetTester tester, {
    required double width,
    required double height,
    required List<PayrollPersonRowVM> rows,
    required bool dense,
    PayrollWeekTotalsVM value = totals,
    String? excludedNote,
    String? blockedNote,
    VoidCallback? onOpenAttendance,
    VoidCallback? onEditDraft,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        // La cola monta `E-04 · VbNotice`, que exige `VinabikeThemeRoles`: un
        // `MaterialApp` pelado la revienta con `roles != null`. El tema se
        // construye por `AppTheme`, igual que en la app.
        theme: AppTheme.resolve(
          preset: AppearancePresets.vinabike,
          brightness: Brightness.light,
        ),
        home: Scaffold(
          body: PayrollQueueSurface(
            weeks: <PayrollWeekCardVM>[week()],
            rows: rows,
            totals: value,
            dense: dense,
            excludedNote: excludedNote,
            blockedNote: blockedNote,
            onOpenAttendance: onOpenAttendance ?? () {},
            onConfirmWeek: () {},
            onNextAction: () {},
            onEditDraft: onEditDraft,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('semana confirmada nunca ofrece un segundo cierre manual',
      (tester) async {
    await pumpQueue(
      tester,
      width: 1040,
      height: 620,
      rows: <PayrollPersonRowVM>[
        row(
          1,
          status: PayrollRowStatus.paid,
          statusLabel: 'Pagado',
          actionLabel: 'Ver pago',
          actionMode: PayrollRowActionMode.paidDetails,
        ),
      ],
      dense: false,
      value: const PayrollWeekTotalsVM(
        title: 'Semana 28 · 07 – 13 jul',
        equation: r'total $172.875 − anticipos $0 − pagado $172.875',
        remaining: r'$0',
        showCommitAction: false,
        canConfirm: false,
        blockedReason:
            r'Todos los saldos están en $0; la semana pasa a Pagada automáticamente.',
        nextActionLabel: '',
      ),
    );

    expect(
      find.byKey(const ValueKey<String>('payroll-confirm-week')),
      findsNothing,
    );
    expect(find.textContaining('automáticamente'), findsOneWidget);
  });

  testWidgets('dense queue keeps one intrinsic decision without scaling',
      (tester) async {
    await pumpQueue(
      tester,
      width: 680,
      height: 620,
      dense: true,
      rows: <PayrollPersonRowVM>[
        row(
          1,
          status: PayrollRowStatus.pendingCash,
          statusLabel: 'Efectivo pendiente',
          actionLabel: 'Confirmar efectivo',
        ),
      ],
    );

    final actionGroup =
        find.byKey(const ValueKey('payroll-row-actions-Persona de prueba 1'));
    expect(actionGroup, findsOneWidget);
    expect(
      find.descendant(of: actionGroup, matching: find.byType(FittedBox)),
      findsNothing,
    );

    expect(
      find.descendant(
        of: actionGroup,
        matching: find.text('Efectivo pendiente'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: actionGroup,
        matching: find.text('Confirmar efectivo'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('payroll-queue-last-resort-scroll')),
      findsNothing,
    );
    expect(
      // `5b` retira la franja en la banda comprimida; su presencia se afirma
      // en la banda ancha y su ausencia a 1116 tiene contrato propio.
      find.byKey(const ValueKey('payroll-attendance-strip')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing method is one anchored status menu', (tester) async {
    var configureCount = 0;
    await pumpQueue(
      tester,
      width: 1116,
      height: 620,
      dense: true,
      rows: <PayrollPersonRowVM>[
        row(
          1,
          status: PayrollRowStatus.pendingTransfer,
          statusLabel: 'Sin método',
          actionLabel: 'Configurar método',
          actionMode: PayrollRowActionMode.menu,
          onAction: () => configureCount++,
        ),
      ],
    );

    final status = find.text('Sin método');
    final menu = find.byKey(
      const ValueKey('payroll-method-menu-Persona de prueba 1'),
    );

    expect(status, findsOneWidget);
    expect(find.text('Configurar método'), findsNothing);
    expect(menu, findsOneWidget);

    await tester.tap(menu);
    await tester.pumpAndSettle();

    expect(find.text('Configurar método'), findsOneWidget);
    await tester.tap(find.text('Configurar método'));
    await tester.pumpAndSettle();

    expect(configureCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('paid status itself opens payment details', (tester) async {
    var paymentCount = 0;
    await pumpQueue(
      tester,
      width: 1116,
      height: 620,
      dense: true,
      rows: <PayrollPersonRowVM>[
        row(
          1,
          status: PayrollRowStatus.paid,
          statusLabel: 'Pagado',
          actionLabel: 'Ver pago',
          actionMode: PayrollRowActionMode.paidDetails,
          onAction: () => paymentCount++,
        ),
      ],
    );

    final paid = find.byKey(
      const ValueKey('payroll-paid-status-Persona de prueba 1'),
    );
    expect(paid, findsOneWidget);
    expect(find.text('Pagado'), findsOneWidget);
    expect(find.text('Ver pago'), findsNothing);

    await tester.tap(paid);
    await tester.pump();

    expect(paymentCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('queue exposes one real attendance action', (tester) async {
    var openCount = 0;
    // `5b` oculta la franja a 1116, así que la salida permanente se afirma en
    // la banda ancha; que a 1116 NO esté es su propio contrato, más abajo.
    await pumpQueue(
      tester,
      width: 1440,
      height: 620,
      dense: false,
      rows: <PayrollPersonRowVM>[row(1)],
      onOpenAttendance: () => openCount++,
    );

    expect(find.text('Abrir Asistencias ↗'), findsOneWidget);
    expect(find.text('Ver asistencia ↗'), findsNothing);
    expect(find.text('Ver asistencia de la semana ↗'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('payroll-open-attendance-action')),
    );
    await tester.pump();

    expect(openCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('2026-08-11: week card keeps its explicit status in dense mode',
      (tester) async {
    await pumpQueue(
      tester,
      width: 1116,
      height: 620,
      dense: true,
      rows: <PayrollPersonRowVM>[row(1)],
    );

    final card = find.byKey(const ValueKey('payroll-week-card-Semana 28'));
    expect(card, findsOneWidget);
    final inkWell = tester.widget<InkWell>(card);
    expect(inkWell.mouseCursor, SystemMouseCursors.click);
    expect(inkWell.hoverColor, isNotNull);
    expect(inkWell.focusColor, isNotNull);
    expect(find.text('CONFIRMADA'), findsOneWidget);
  });

  testWidgets('many workers use one bounded vertical scroll without overflow',
      (tester) async {
    await pumpQueue(
      tester,
      width: 1116,
      height: 560,
      dense: true,
      rows: <PayrollPersonRowVM>[
        for (var index = 1; index <= 24; index++) row(index),
      ],
    );

    final queue = find.byKey(const ValueKey('payroll-queue-vertical-scroll'));
    expect(queue, findsOneWidget);
    await tester.drag(queue, const Offset(0, -2400));
    await tester.pumpAndSettle();

    expect(find.text('Persona de prueba 24'), findsOneWidget);
    expect(
      // `5b` retira la franja en la banda comprimida; su presencia se afirma
      // en la banda ancha y su ausencia a 1116 tiene contrato propio.
      find.byKey(const ValueKey('payroll-attendance-strip')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('horizontal scroll appears only below the readable table floor',
      (tester) async {
    await pumpQueue(
      tester,
      width: 576,
      height: 620,
      dense: true,
      rows: <PayrollPersonRowVM>[
        row(
          1,
          status: PayrollRowStatus.pendingCash,
          statusLabel: 'Efectivo pendiente',
          actionLabel: 'Confirmar efectivo',
        ),
      ],
    );

    expect(
      find.byKey(const ValueKey('payroll-queue-last-resort-scroll')),
      findsOneWidget,
    );
    expect(find.text('Confirmar efectivo'), findsWidgets);
    expect(find.text('Efectivo pendiente'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '7a · ↑/↓ mueven el foco de fila y ↵ abre la enfocada, una a la vez',
      (tester) async {
    final toggled = <int>[];
    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[
        for (var i = 0; i < 3; i++) row(i, onToggle: () => toggled.add(i)),
      ],
    );

    // El foco entra en la tabla por la primera fila.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();

    Finder rowFinder(int index) => find.ancestor(
          of: find.text('Persona de prueba $index'),
          matching: find.byType(FocusableActionDetector),
        );
    bool focused(int index) => tester
        .widget<FocusableActionDetector>(rowFinder(index).first)
        .focusNode!
        .hasFocus;

    // Puede entrar en cualquier control; se ancla en la fila 0 a mano y desde
    // ahí se mide la conducta, que es lo que el contrato promete.
    tester
        .widget<FocusableActionDetector>(rowFinder(0).first)
        .focusNode!
        .requestFocus();
    await tester.pumpAndSettle();
    expect(focused(0), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused(1), isTrue, reason: '↓ baja una fila');
    expect(focused(0), isFalse);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused(2), isTrue);

    // El borde inferior no envuelve: la última fila se queda donde está.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(focused(2), isTrue, reason: 'no hay wrap-around');

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(focused(1), isTrue, reason: '↑ sube una fila');

    // ↵ abre exactamente la fila enfocada, y ninguna otra.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(toggled, <int>[1]);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(toggled, <int>[1, 1], reason: '↵ también cierra: es el mismo verbo');
    expect(tester.takeException(), isNull);
  });

  testWidgets('7a · la pista de teclado sólo aparece en la fila abierta',
      (tester) async {
    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[row(0), row(1)],
    );
    expect(
      find.byKey(const ValueKey<String>('payroll-row-keyboard-hint')),
      findsNothing,
    );

    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[
        row(
          0,
          expanded: true,
          shortcuts: <PayrollRowShortcutVM>[
            PayrollRowShortcutVM(label: 'Ver historial', onTap: () {}),
          ],
        ),
        row(1),
      ],
    );
    expect(
      find.byKey(const ValueKey<String>('payroll-row-keyboard-hint')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '7a · PAGOS DE ESTA SEMANA nombra la cuenta DESTINO, nunca la contable',
      (tester) async {
    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[
        row(
          0,
          expanded: true,
          destination: const PayrollRowDestinationVM.known(
            'Banco Estado · Cuenta Vista · •••• 4821',
          ),
        ),
      ],
    );

    expect(
      find.byKey(const ValueKey<String>('payroll-row-destination')),
      findsOneWidget,
    );
    expect(
        find.text('Banco Estado · Cuenta Vista · •••• 4821'), findsOneWidget);
    // El número entero jamás se dibuja.
    expect(find.textContaining('124821'), findsNothing);

    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[
        row(0,
            expanded: true,
            destination: const PayrollRowDestinationVM.missing()),
      ],
    );
    expect(
      find.byKey(const ValueKey<String>('payroll-row-destination-missing')),
      findsOneWidget,
    );
    expect(find.text('Sin cuenta de destino registrada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'la salida a Asistencias nunca desaparece: con gente fuera del cálculo, '
      'la nota la ofrece con su razón', (tester) async {
    await pumpQueue(
      tester,
      width: 1116,
      height: 700,
      dense: true,
      rows: <PayrollPersonRowVM>[row(0)],
      excludedNote: '1 persona queda fuera del cálculo: Rocío · horas sin '
          'cerrar en Asistencias',
      onOpenAttendance: () {},
    );
    expect(find.textContaining('fuera del cálculo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // ── `5c` · gramática de decisión ─────────────────────────────────────────
  Finder decisionOf(String name) =>
      find.byKey(ValueKey<String>('payroll-row-actions-$name'));

  testWidgets(
      '2026-08-11: efectivo y transferencia comparten una acción secundaria',
      (tester) async {
    await pumpQueue(
      tester,
      width: 1360,
      height: 620,
      dense: false,
      rows: <PayrollPersonRowVM>[
        row(1),
        row(2, status: PayrollRowStatus.pendingCash),
      ],
    );

    Material actionFor(String name) => tester.widget<Material>(
          find.byKey(ValueKey<String>('payroll-row-action-$name')),
        );
    final transfer = actionFor('Persona de prueba 1');
    final cash = actionFor('Persona de prueba 2');
    expect(transfer.color, cash.color);
    expect(transfer.shape, cash.shape);
  });

  PayrollPersonRowVM blockedRow(
    int index, {
    String reason = '',
    bool expanded = false,
    List<PayrollRowShortcutVM> shortcuts = const <PayrollRowShortcutVM>[],
  }) =>
      row(
        index,
        status: PayrollRowStatus.weekNotConfirmed,
        statusLabel: 'Semana sin confirmar',
        actionLabel: '',
        actionMode: PayrollRowActionMode.none,
        blockedReason: reason,
        expanded: expanded,
        shortcuts: shortcuts,
      );

  testWidgets(
      '5c · la forma pasiva es texto, no una píldora: sin control ni cursor de '
      'acción', (tester) async {
    await pumpQueue(
      tester,
      width: 1360,
      height: 620,
      dense: false,
      rows: <PayrollPersonRowVM>[blockedRow(1, reason: 'La semana no cerró.')],
    );

    final cell = decisionOf('Persona de prueba 1');
    expect(cell, findsOneWidget);

    // «texto pasivo, sin falsa acción»: ni Material ni InkWell dentro de la
    // celda. Una píldora tonal usa los dos, así que devolverla rompe acá.
    expect(
      find.descendant(of: cell, matching: find.byType(Material)),
      findsNothing,
      reason: 'la forma pasiva no lleva superficie propia',
    );
    expect(
      find.descendant(of: cell, matching: find.byType(InkWell)),
      findsNothing,
      reason: 'la forma pasiva no es un control',
    );

    final text = tester.widget<Text>(
      find.descendant(of: cell, matching: find.text('Semana sin confirmar')),
    );
    // `7a`, literal del canvas: `font:400 11px … color:#7E8A94` (= inkFaint).
    expect(text.style?.fontSize, decisionLabelSize);
    expect(text.style?.fontWeight, FontWeight.w400);
    expect(
      text.style?.color,
      PayrollVisualTokens.of(tester.element(cell)).inkFaint,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('5c · el bloqueo nunca aparece sin su motivo', (tester) async {
    const reason = 'La semana está en borrador: confirmarla es el paso que '
        'falta.';
    await pumpQueue(
      tester,
      width: 1360,
      height: 620,
      dense: false,
      rows: <PayrollPersonRowVM>[blockedRow(1, reason: reason)],
    );

    final cell = decisionOf('Persona de prueba 1');
    // El motivo NO puede viajar en un `Tooltip`: con la semana en borrador hay
    // uno por fila, y varios `OverlayPortal` reentrantes en el mismo relayout
    // de banda tumbaron el módulo en la app viva
    // (`overlay.dart:1258 · '!_skipMarkNeedsLayout'`).
    expect(
      find.descendant(of: cell, matching: find.byType(Tooltip)),
      findsNothing,
    );

    // Viaja como propiedad semántica: `aria-disabled` + el motivo, en
    // un nodo PROPIO. Si se funde con el de la fila hereda el botón del caret
    // y el lector anuncia la fila entera como deshabilitada, que es falso.
    final node = tester.getSemantics(
      find.byKey(
        const ValueKey<String>('payroll-row-blocked-Persona de prueba 1'),
      ),
    );
    expect(node.label, contains(reason));
    expect(node.tooltip, reason);
    // `aria-disabled` son DOS hechos, no uno: que el control TIENE estado de
    // habilitación y que está apagado. Con el `hasFlag` viejo había que
    // afirmarlos por separado —y afirmar sólo `!isEnabled` no probaba nada,
    // porque un nodo que nunca declaró el estado también da falso—. El
    // `Tristate` los dice juntos: `isFalse` ≠ `none`.
    expect(
      node.flagsCollection.isEnabled,
      Tristate.isFalse,
      reason: 'declara estado de habilitación Y que está apagado',
    );
    expect(
      node.flagsCollection.isButton,
      isFalse,
      reason: 'un bloqueo no se anuncia como botón: no hay nada que pulsar',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('5c · el anillo de foco aparece con teclado y NO con el clic',
      (tester) async {
    await pumpQueue(
      tester,
      width: 1360,
      height: 620,
      dense: false,
      rows: <PayrollPersonRowVM>[row(1)],
    );

    const ring = ValueKey<String>('payroll-decision-focus-ring');
    expect(find.byKey(ring), findsNothing);

    // Un clic de puntero no deja anillo: en Material el `InkWell` no mueve el
    // foco al tocarlo, y el anillo se cuelga de ese foco y de ninguna otra
    // cosa. Si alguien lo ata al hover o al `onTap`, esta línea lo caza.
    await tester.tap(find.byKey(
      const ValueKey<String>('payroll-row-action-tap-Persona de prueba 1'),
    ));
    await tester.pumpAndSettle();
    expect(
      find.byKey(ring),
      findsNothing,
      reason: 'visible con teclado, no con clic',
    );

    // Con el teclado sí: se recorre el orden de tabulación hasta el control.
    var appeared = false;
    for (var i = 0; i < 8 && !appeared; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      appeared = find.byKey(ring).evaluate().isNotEmpty;
    }
    expect(appeared, isTrue, reason: 'el foco de teclado sí dibuja el anillo');
    expect(tester.takeException(), isNull);
  });

  testWidgets('5c · «Sin método» es un bloqueo, y se pinta como tal',
      (tester) async {
    await pumpQueue(
      tester,
      width: 1360,
      height: 620,
      dense: false,
      rows: <PayrollPersonRowVM>[
        row(
          1,
          statusLabel: 'Sin método',
          actionLabel: 'Configurar método',
          actionMode: PayrollRowActionMode.menu,
        ),
      ],
    );

    final chip = find.byKey(
      const ValueKey<String>('payroll-method-menu-Persona de prueba 1'),
    );
    final visual = PayrollVisualTokens.of(tester.element(chip));
    final material = tester.widget<Material>(chip);
    expect(
      material.color,
      visual.danger.soft,
      reason: '`7a` lo dibuja en danger; heredar el tono de la fila lo pintaba '
          'igual que «falta confirmar», que sí se puede pagar',
    );
    expect(material.color, isNot(visual.warning.soft));

    // Envoltura compartida de `7a`: radio 8 y alto 28, no cápsula.
    final shape = material.shape;
    expect(shape, isA<RoundedRectangleBorder>());
    expect(
      (shape! as RoundedRectangleBorder).borderRadius,
      BorderRadius.circular(PayrollTokens.rField),
    );
    expect(
      tester.getSize(chip).height,
      greaterThanOrEqualTo(decisionCellHeight),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '5c · el motivo del bloqueo se VE, en la franja del pie, cuando todas '
      'las filas lo comparten', (tester) async {
    // Reproducido en proceso limpio (PID 65685, sin hot reload): un `Tooltip`
    // **visible** dentro del `LayoutBuilder` de esta tabla revienta al cambiar
    // de banda. El vehículo seguro es el que dibuja el propio `7a` —«la franja
    // del pie manda a Asistencias»— con el dueño canónico `E-04 · VbNotice`,
    // que es en línea y no monta nada sobre el overlay.
    const reason = 'La semana está en borrador: hasta confirmarla las horas no '
        'quedan fijas.';
    await pumpQueue(
      tester,
      width: 1360,
      height: 760,
      dense: false,
      rows: <PayrollPersonRowVM>[
        blockedRow(1, reason: reason),
        blockedRow(2, reason: reason),
      ],
      blockedNote: reason,
    );

    final note = find.byKey(const ValueKey<String>('payroll-blocked-note'));
    expect(note, findsOneWidget);
    expect(
      find.descendant(of: note, matching: find.byType(VbNotice)),
      findsOneWidget,
      reason: 'el aviso en línea es del dueño canónico E-04, no uno local',
    );
    expect(
      find.descendant(of: note, matching: find.text(reason)),
      findsOneWidget,
      reason: 'el motivo se lee con el ojo, no sólo con lector de pantalla',
    );
    // Y **ninguna parte** de la cola monta un `Tooltip`. No es una regla de la
    // celda de decisión: es de la tabla entera. Se comprobó en proceso limpio
    // que el tooltip del caret —anterior a `5c`— tumba el módulo igual, así
    // que el contrato cubre toda la superficie o no cubre nada.
    expect(find.byType(Tooltip), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '5c · con motivos distintos la franja calla y cada fila abierta lleva el '
      'suyo', (tester) async {
    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[
        blockedRow(1, reason: 'La semana está en borrador.'),
        blockedRow(2,
            reason: 'Asistencias no cerró sus horas.', expanded: true),
      ],
      // El host devuelve `null` cuando los motivos no coinciden: una sola
      // franja no puede hablar por dos razones sin mentirle a una.
    );

    expect(
      find.byKey(const ValueKey<String>('payroll-blocked-note')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>(
        'payroll-disclosure-blocked-Persona de prueba 2',
      )),
      findsOneWidget,
      reason: 'la fila abierta explica su propio bloqueo',
    );
    expect(find.text('POR QUÉ NO SE PUEDE PAGAR'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '5c · cuando la franja YA dice el motivo, la fila abierta no lo repite',
      (tester) async {
    // `7a` dibuja la fila abierta con TRES paneles. Un cuarto que copia
    // palabra por palabra un aviso visible más abajo no es redundancia
    // inofensiva: aprieta la grilla y le quita jerarquía a los tres que sí
    // aportan.
    const reason = 'La semana está en borrador.';
    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[
        blockedRow(
          1,
          reason: reason,
          expanded: true,
          shortcuts: <PayrollRowShortcutVM>[
            PayrollRowShortcutVM(label: 'Ver historial', onTap: () {}),
          ],
        ),
      ],
      blockedNote: reason,
    );

    expect(
      find.byKey(const ValueKey<String>('payroll-blocked-note')),
      findsOneWidget,
    );
    expect(
      find.text('POR QUÉ NO SE PUEDE PAGAR'),
      findsNothing,
      reason: 'la franja del pie ya lo dice; el panel sobra',
    );
    // Y los tres paneles de `7a` siguen ahí.
    expect(find.text('CÓMO SE CALCULÓ'), findsOneWidget);
    expect(find.text('PAGOS DE ESTA SEMANA'), findsOneWidget);
    expect(find.text('ATAJOS'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // `_totals()` emite DOS estados reales y excluyentes: borrador →
  // `showCommitAction: true` con `nextActionLabel` vacío; confirmada →
  // `showCommitAction: false` con acción-siguiente. Los dos se apilan; la
  // combinación «confirmar + siguiente» que probaba antes **el producto no la
  // puede producir**, así que medía un caso imposible.
  const soloConfirmar = PayrollWeekTotalsVM(
    title: 'Semana 27',
    equation: '',
    remaining: r'$225.000',
    showCommitAction: true,
    canConfirm: false,
    blockedReason: 'La semana está en borrador.',
    nextActionLabel: '',
  );

  const soloSiguiente = PayrollWeekTotalsVM(
    title: 'Semana 27',
    equation: '',
    remaining: r'$225.000',
    showCommitAction: false,
    canConfirm: false,
    blockedReason:
        r'S27 pasa a Pagada automáticamente cuando sus saldos lleguen a $0.',
    nextActionLabel: 'Pagar nómina',
  );

  testWidgets(
      '2026-08-11: la acción siguiente queda al borde derecho en modo denso',
      (tester) async {
    await pumpQueue(
      tester,
      width: 1116,
      height: 700,
      dense: true,
      rows: <PayrollPersonRowVM>[row(0)],
      value: soloSiguiente,
    );

    expect(find.text('Pagar nómina'), findsOneWidget);
    final bar = tester.getRect(
      find.byKey(const ValueKey<String>('payroll-money-bar')),
    );
    final action = tester.getRect(
      find.byKey(const ValueKey<String>('payroll-next-week-action')),
    );
    expect(bar.right - action.right, closeTo(16, 0.01));
  });

  testWidgets(
      'Editar borrador aparece e invoca sólo con callback y semana borrador',
      (tester) async {
    var edits = 0;
    const editKey = ValueKey<String>('payroll-edit-draft');

    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[row(0)],
      value: soloConfirmar,
      onEditDraft: () => edits += 1,
    );

    expect(find.byKey(editKey), findsOneWidget);
    expect(find.text('Editar borrador'), findsOneWidget);
    await tester.tap(find.byKey(editKey));
    await tester.pump();
    expect(edits, 1);

    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[row(0)],
      value: soloSiguiente,
      onEditDraft: () => edits += 1,
    );
    expect(
      find.byKey(editKey),
      findsNothing,
      reason: 'Un callback no convierte una semana confirmada en borrador.',
    );

    await pumpQueue(
      tester,
      width: 1360,
      height: 900,
      dense: false,
      rows: <PayrollPersonRowVM>[row(0)],
      value: soloConfirmar,
    );
    expect(
      find.byKey(editKey),
      findsNothing,
      reason: 'La acción no debe prometer edición sin callback.',
    );
    expect(edits, 1);
    expect(tester.takeException(), isNull);
  });
}
