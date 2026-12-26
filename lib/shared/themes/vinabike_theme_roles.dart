import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Semantic state colors resolved for one preset and brightness.
///
/// Components consume the meaning of the tone instead of choosing shades.
@immutable
class VinabikeSemanticTone {
  const VinabikeSemanticTone({
    required this.accent,
    required this.onAccent,
    required this.container,
    required this.onContainer,
    required this.border,
  });

  final Color accent;
  final Color onAccent;
  final Color container;
  final Color onContainer;
  final Color border;

  VinabikeSemanticTone lerp(VinabikeSemanticTone other, double t) {
    return VinabikeSemanticTone(
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      container: Color.lerp(container, other.container, t)!,
      onContainer: Color.lerp(onContainer, other.onContainer, t)!,
      border: Color.lerp(border, other.border, t)!,
    );
  }
}

/// Semantic roles painted directly on authenticated workspace chrome.
@immutable
class VinabikeShellRoles {
  const VinabikeShellRoles({
    required this.canvas,
    required this.raised,
    required this.edge,
    required this.foreground,
    required this.mutedForeground,
    required this.accent,
    required this.onAccent,
    required this.dirty,
    required this.attention,
    required this.onAttention,
    required this.positive,
    required this.positiveContainer,
    required this.glyph,
  });

  final Color canvas;
  final Color raised;
  final Color edge;
  final Color foreground;
  final Color mutedForeground;
  final Color accent;
  final Color onAccent;
  final Color dirty;
  final Color attention;
  final Color onAttention;

  /// A done or paid fact painted on the chrome itself (the order's band):
  /// the content `success` green is designed for the light page and reads
  /// dark-on-navy there.
  final Color positive;
  final Color positiveContainer;

  /// Un ícono sobre el cromo que acompaña a un texto (la franja del Inicio):
  /// más suave que [accent], que marca lo elegido.
  final Color glyph;

  VinabikeShellRoles lerp(VinabikeShellRoles other, double t) {
    return VinabikeShellRoles(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      edge: Color.lerp(edge, other.edge, t)!,
      foreground: Color.lerp(foreground, other.foreground, t)!,
      mutedForeground: Color.lerp(mutedForeground, other.mutedForeground, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      dirty: Color.lerp(dirty, other.dirty, t)!,
      attention: Color.lerp(attention, other.attention, t)!,
      onAttention: Color.lerp(onAttention, other.onAttention, t)!,
      positive: Color.lerp(positive, other.positive, t)!,
      positiveContainer:
          Color.lerp(positiveContainer, other.positiveContainer, t)!,
      glyph: Color.lerp(glyph, other.glyph, t)!,
    );
  }
}

/// Los colores de los datos en un gráfico, resueltos para claro y oscuro.
///
/// Un gráfico de operación separa de quién es cada hora: del taller o del
/// cliente (métricas del taller, 20261210081853). Los dos tonos son una
/// pareja: se distinguen entre sí, contra la superficie (3:1 o más para la
/// marca) y en su tinta de texto (4,5:1 o más). [neutral] es la serie única
/// de un gráfico de una sola idea (entregas por semana) y [shared] lo que no
/// se puede repartir entre los dos dueños.
@immutable
class VinabikeChartRoles {
  const VinabikeChartRoles({
    required this.workshop,
    required this.workshopInk,
    required this.customer,
    required this.customerInk,
    required this.neutral,
    required this.shared,
    required this.sales,
    required this.salesDeep,
    required this.spend,
    required this.spendDeep,
    required this.categories,
  });

  /// La marca de lo que es tiempo del taller (barra, punto, leyenda).
  final Color workshop;

  /// El texto del taller sobre la superficie.
  final Color workshopInk;

  /// La marca de lo que es tiempo del cliente.
  final Color customer;

  /// El texto del cliente sobre la superficie.
  final Color customerInk;

  /// La serie única de un gráfico sin dueños.
  final Color neutral;

  /// Lo que no se puede repartir entre el taller y el cliente.
  final Color shared;

  /// Lo que entra (ventas, cobros): la punta de la barra y su leyenda.
  /// Cada tema trae su pareja de ventas y gastos elegida a mano, que se
  /// distingue también para un daltónico (dueño, 2026-12-18).
  final Color sales;

  /// El mismo tono, más hondo, donde la barra nace.
  final Color salesDeep;

  /// Lo que sale (gastos, pagos).
  final Color spend;
  final Color spendDeep;

  /// Las partes de un todo (las categorías de gasto), en orden: la primera
  /// es la más grande. Siempre ocho.
  final List<Color> categories;

  /// La categoría [index]; las que pasan de ocho repiten desde la primera.
  Color category(int index) => categories[index % categories.length];

  VinabikeChartRoles lerp(VinabikeChartRoles other, double t) {
    return VinabikeChartRoles(
      workshop: Color.lerp(workshop, other.workshop, t)!,
      workshopInk: Color.lerp(workshopInk, other.workshopInk, t)!,
      customer: Color.lerp(customer, other.customer, t)!,
      customerInk: Color.lerp(customerInk, other.customerInk, t)!,
      neutral: Color.lerp(neutral, other.neutral, t)!,
      shared: Color.lerp(shared, other.shared, t)!,
      sales: Color.lerp(sales, other.sales, t)!,
      salesDeep: Color.lerp(salesDeep, other.salesDeep, t)!,
      spend: Color.lerp(spend, other.spend, t)!,
      spendDeep: Color.lerp(spendDeep, other.spendDeep, t)!,
      categories: [
        for (var i = 0; i < categories.length; i++)
          Color.lerp(categories[i], other.category(i), t)!,
      ],
    );
  }
}

/// Product-wide roles that do not fit directly into Material [ColorScheme].
///
/// This extension is the shared boundary for shell, semantic states and
/// interaction feedback. It contains resolved values only; presets and feature
/// widgets remain on opposite sides of this boundary.
@immutable
class VinabikeThemeRoles extends ThemeExtension<VinabikeThemeRoles> {
  const VinabikeThemeRoles({
    required this.presetCode,
    required this.brightness,
    required this.shell,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.neutral,
    required this.rating,
    required this.selectionContainer,
    required this.onSelectionContainer,
    required this.hairline,
    required this.accentBorder,
    required this.faintForeground,
    required this.focusRing,
    required this.disabledForeground,
    required this.scrim,
    required this.shadow,
    required this.avatarA,
    required this.onAvatarA,
    required this.avatarB,
    required this.onAvatarB,
    required this.avatarC,
    required this.onAvatarC,
    required this.avatarD,
    required this.onAvatarD,
    required this.avatarSoftA,
    required this.avatarSoftB,
    required this.avatarSoftC,
    required this.avatarSoftD,
    required this.chart,
  });

  final String presetCode;
  final Brightness brightness;
  final VinabikeShellRoles shell;
  final VinabikeSemanticTone success;
  final VinabikeSemanticTone warning;

  /// Irreversible or failed outcomes: cancelled, overdue, returned unserviced.
  ///
  /// Distinct from [warning], which asks for attention on something still
  /// recoverable. A surface that means "this went wrong" must not borrow the
  /// warning tone: the two have to stay tellable apart at a glance.
  final VinabikeSemanticTone danger;
  final VinabikeSemanticTone info;
  final VinabikeSemanticTone neutral;

  /// Las estrellas de una calificación. No es [warning]: cinco estrellas no
  /// piden atención, y su tinta oscura las volvía café.
  final Color rating;
  final Color selectionContainer;
  final Color onSelectionContainer;

  /// Separador interno más tenue que `outlineVariant`: divide filas **dentro**
  /// de una superficie sin dibujar el contorno de otra caja.
  ///
  /// `outlineVariant` delimita un objeto; una lista de filas dentro de ese
  /// objeto necesita una línea que se lea como pausa, no como borde. Sin este
  /// rol la única salida era bajarle la opacidad a un borde, que el contrato de
  /// paletas prohíbe.
  final Color hairline;

  /// Borde del acento para un contenedor ya teñido con `selectionContainer`.
  ///
  /// El relleno solo no basta cuando el bloque tiene que leerse como elegido o
  /// como propio del operador: necesita cerrar con un borde de la misma familia,
  /// más presente que el relleno y más suave que el acento pleno.
  final Color accentBorder;

  /// Tercer nivel de tinta: lo prescindible —etiquetas de columna, unidades,
  /// atajos de teclado—, por debajo de `mutedForeground` y por encima de
  /// `disabledForeground`.
  ///
  /// No es lo mismo que deshabilitado: esto se lee, sólo que último. La
  /// distinción importa porque `mutedForeground` carga los caveats que cambian
  /// una decisión; si lo prescindible usa ese mismo tono, el caveat deja de
  /// destacar y la jerarquía se aplana.
  final Color faintForeground;
  final Color focusRing;
  final Color disabledForeground;
  final Color scrim;
  final Color shadow;
  final Color avatarA;
  final Color onAvatarA;
  final Color avatarB;
  final Color onAvatarB;
  final Color avatarC;
  final Color onAvatarC;
  final Color avatarD;
  final Color onAvatarD;

  /// Fondo suave de cada identidad, con `avatarX` como tinta encima: el ícono
  /// teñido de una categoría (el método de un cobro: tarjeta, transferencia,
  /// efectivo) o la etiqueta que la nombra. Existe para dar color sin el
  /// «hack» de bajarle la opacidad al avatar, que el contrato de paletas
  /// prohíbe; el resolver lo diseña para claro y oscuro.
  final Color avatarSoftA;
  final Color avatarSoftB;
  final Color avatarSoftC;
  final Color avatarSoftD;

  /// Los colores de los datos en un gráfico (ver [VinabikeChartRoles]).
  final VinabikeChartRoles chart;

  static VinabikeThemeRoles of(BuildContext context) {
    final roles = maybeOf(context);
    assert(
      roles != null,
      'VinabikeThemeRoles is missing. Build the app theme through AppTheme.',
    );
    return roles!;
  }

  static VinabikeThemeRoles? maybeOf(BuildContext context) {
    return Theme.of(context).extension<VinabikeThemeRoles>();
  }

  @override
  VinabikeThemeRoles copyWith({
    String? presetCode,
    Brightness? brightness,
    VinabikeShellRoles? shell,
    VinabikeSemanticTone? success,
    VinabikeSemanticTone? warning,
    VinabikeSemanticTone? danger,
    VinabikeSemanticTone? info,
    VinabikeSemanticTone? neutral,
    Color? rating,
    Color? selectionContainer,
    Color? onSelectionContainer,
    Color? hairline,
    Color? accentBorder,
    Color? faintForeground,
    Color? focusRing,
    Color? disabledForeground,
    Color? scrim,
    Color? shadow,
    Color? avatarA,
    Color? onAvatarA,
    Color? avatarB,
    Color? onAvatarB,
    Color? avatarC,
    Color? onAvatarC,
    Color? avatarD,
    Color? onAvatarD,
    Color? avatarSoftA,
    Color? avatarSoftB,
    Color? avatarSoftC,
    Color? avatarSoftD,
    VinabikeChartRoles? chart,
  }) {
    return VinabikeThemeRoles(
      presetCode: presetCode ?? this.presetCode,
      brightness: brightness ?? this.brightness,
      shell: shell ?? this.shell,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      info: info ?? this.info,
      neutral: neutral ?? this.neutral,
      rating: rating ?? this.rating,
      selectionContainer: selectionContainer ?? this.selectionContainer,
      onSelectionContainer: onSelectionContainer ?? this.onSelectionContainer,
      hairline: hairline ?? this.hairline,
      accentBorder: accentBorder ?? this.accentBorder,
      faintForeground: faintForeground ?? this.faintForeground,
      focusRing: focusRing ?? this.focusRing,
      disabledForeground: disabledForeground ?? this.disabledForeground,
      scrim: scrim ?? this.scrim,
      shadow: shadow ?? this.shadow,
      avatarA: avatarA ?? this.avatarA,
      onAvatarA: onAvatarA ?? this.onAvatarA,
      avatarB: avatarB ?? this.avatarB,
      onAvatarB: onAvatarB ?? this.onAvatarB,
      avatarC: avatarC ?? this.avatarC,
      onAvatarC: onAvatarC ?? this.onAvatarC,
      avatarD: avatarD ?? this.avatarD,
      onAvatarD: onAvatarD ?? this.onAvatarD,
      avatarSoftA: avatarSoftA ?? this.avatarSoftA,
      avatarSoftB: avatarSoftB ?? this.avatarSoftB,
      avatarSoftC: avatarSoftC ?? this.avatarSoftC,
      avatarSoftD: avatarSoftD ?? this.avatarSoftD,
      chart: chart ?? this.chart,
    );
  }

  @override
  VinabikeThemeRoles lerp(
    covariant VinabikeThemeRoles other,
    double t,
  ) {
    return VinabikeThemeRoles(
      presetCode: t < 0.5 ? presetCode : other.presetCode,
      brightness: t < 0.5 ? brightness : other.brightness,
      shell: shell.lerp(other.shell, t),
      success: success.lerp(other.success, t),
      warning: warning.lerp(other.warning, t),
      danger: danger.lerp(other.danger, t),
      info: info.lerp(other.info, t),
      neutral: neutral.lerp(other.neutral, t),
      rating: Color.lerp(rating, other.rating, t)!,
      selectionContainer:
          Color.lerp(selectionContainer, other.selectionContainer, t)!,
      onSelectionContainer:
          Color.lerp(onSelectionContainer, other.onSelectionContainer, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      accentBorder: Color.lerp(accentBorder, other.accentBorder, t)!,
      faintForeground: Color.lerp(faintForeground, other.faintForeground, t)!,
      focusRing: Color.lerp(focusRing, other.focusRing, t)!,
      disabledForeground:
          Color.lerp(disabledForeground, other.disabledForeground, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      avatarA: Color.lerp(avatarA, other.avatarA, t)!,
      onAvatarA: Color.lerp(onAvatarA, other.onAvatarA, t)!,
      avatarB: Color.lerp(avatarB, other.avatarB, t)!,
      onAvatarB: Color.lerp(onAvatarB, other.onAvatarB, t)!,
      avatarC: Color.lerp(avatarC, other.avatarC, t)!,
      onAvatarC: Color.lerp(onAvatarC, other.onAvatarC, t)!,
      avatarD: Color.lerp(avatarD, other.avatarD, t)!,
      onAvatarD: Color.lerp(onAvatarD, other.onAvatarD, t)!,
      avatarSoftA: Color.lerp(avatarSoftA, other.avatarSoftA, t)!,
      avatarSoftB: Color.lerp(avatarSoftB, other.avatarSoftB, t)!,
      avatarSoftC: Color.lerp(avatarSoftC, other.avatarSoftC, t)!,
      avatarSoftD: Color.lerp(avatarSoftD, other.avatarSoftD, t)!,
      chart: chart.lerp(other.chart, t),
    );
  }
}

/// La barra de estado del sistema, teñida con el color que hay justo debajo.
///
/// **Por qué existe.** En el teléfono la barra del sistema —reloj, wifi,
/// batería— quedaba blanca pegada encima de un header navy: una franja que no
/// pertenecía a la app. En Android 15+ la barra es transparente y la app pinta
/// detrás de ella; este estilo mantiene la compatibilidad anterior y decide el
/// brillo de iconos contra el canvas real. El host debe conservar el inset
/// superior hasta el AppBar en vez de consumirlo con un SafeArea exterior.
///
/// El brillo de los iconos **se calcula contra el fondo real** en vez de fijarse
/// en claro: un preset puede traer un chrome claro, y ahí unos iconos blancos
/// serían invisibles. El umbral es el mismo que usa el chrome para decidir su
/// propio brillo, así que las dos decisiones no pueden separarse.
///
/// Se le pasa el color que la pantalla pinta arriba —no «el navy»—, porque una
/// barra navy encima de un AppBar blanco es el mismo defecto al revés.
SystemUiOverlayStyle vinabikeSystemOverlayStyleFor(Color background) {
  final isDark = background.computeLuminance() < 0.35;
  return SystemUiOverlayStyle(
    statusBarColor: background,
    // Android nombra el brillo del ICONO; iOS nombra el del FONDO. Son
    // opuestos, y confundirlos deja una de las dos plataformas ilegible.
    statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
    statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
    systemNavigationBarColor: background,
    systemNavigationBarIconBrightness:
        isDark ? Brightness.light : Brightness.dark,
  );
}
