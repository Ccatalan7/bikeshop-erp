import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../themes/vinabike_theme_roles.dart';
import '../utils/auth_input_validation.dart';
import '../widgets/vb_button.dart';
import '../widgets/vb_notice.dart';
import '../widgets/vb_segmented.dart' show VbDensity;

/// La puerta del ERP: la marca, y lo que hay que llenar para entrar. En un
/// computador van lado a lado; en un teléfono, la marca arriba.
class SignInFrame extends StatelessWidget {
  const SignInFrame({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.notice,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  /// Por qué no se pudo entrar, sobre los campos: ahí se corrige.
  final VbNotice? notice;

  static const double _besideFrom = 900;

  @override
  Widget build(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    final scheme = Theme.of(context).colorScheme;
    final form = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: TextStyle(
              fontSize: 28,
              height: 1.15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: scheme.onSurface,
            ),
          ),
        ),
        if (subtitle case final subtitle?)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              subtitle,
              style: TextStyle(
                fontSize: 16,
                height: 1.3,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(height: 22),
        if (notice case final notice?) ...[
          notice,
          const SizedBox(height: 16),
        ],
        ...children,
      ],
    );

    return Scaffold(
      backgroundColor: scheme.surface,
      body: LayoutBuilder(
        builder: (context, box) {
          final beside = box.maxWidth >= _besideFrom;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: vinabikeSystemOverlayStyleFor(shell.canvas),
            child: beside
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Expanded(flex: 11, child: _Brand(beside: true)),
                      Expanded(
                        flex: 10,
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(48),
                            child: SizedBox(width: 380, child: form),
                          ),
                        ),
                      ),
                    ],
                  )
                : SingleChildScrollView(
                    child: Column(
                      children: [
                        SizedBox(
                          height:
                              (box.maxHeight * 0.34).clamp(180, 320).toDouble(),
                          child: const _Brand(beside: false),
                        ),
                        SafeArea(
                          top: false,
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 460),
                            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                            child: form,
                          ),
                        ),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
  }
}

/// La acción de la puerta: una sola, a todo el ancho.
class SignInButton extends StatelessWidget {
  const SignInButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => VbButton(
        label: label,
        onPressed: onPressed,
        busy: busy,
        prominent: true,
        expand: true,
        density: VbDensity.touch,
      );
}

/// Las otras salidas de la puerta, bajo su acción: dos van a los lados, y una
/// sola al medio.
class SignInLinks extends StatelessWidget {
  const SignInLinks(this.links, {super.key});

  /// Qué dice cada una y qué hace; sin acción mientras algo va en camino.
  final List<(String, VoidCallback?)> links;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: links.length == 1
                ? WrapAlignment.center
                : WrapAlignment.spaceBetween,
            children: [
              for (final (label, onPressed) in links)
                VbButton(
                  label: label,
                  variant: VbButtonVariant.text,
                  prominent: true,
                  density: VbDensity.touch,
                  onPressed: onPressed,
                ),
            ],
          ),
        ),
      );
}

class PasswordField extends StatelessWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.validator,
    required this.isHidden,
    this.label = 'Contraseña',
    this.isNew = false,
    this.helper,
    this.onHide,
    this.onDone,
  });

  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final String label;
  final bool isNew;
  final String? helper;
  final bool isHidden;

  /// Con ella el campo trae su ojo. La que se repite sigue al de la primera.
  final ValueChanged<bool>? onHide;

  /// Es el último campo: Enter sigue de largo.
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: isHidden,
      textInputAction:
          onDone == null ? TextInputAction.next : TextInputAction.done,
      onFieldSubmitted: onDone == null ? null : (_) => onDone!(),
      autofillHints: [
        isNew ? AutofillHints.newPassword : AutofillHints.password,
      ],
      decoration: InputDecoration(
        labelText: label,
        helperText:
            helper ?? (isNew ? AuthInputValidation.strongPasswordHelper : null),
        helperMaxLines: 3,
        suffixIcon: onHide == null
            ? null
            : IconButton(
                tooltip: isHidden ? 'Mostrar contraseña' : 'Ocultar contraseña',
                icon: Icon(
                  isHidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: () => onHide!(!isHidden),
              ),
      ),
      validator: validator,
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.beside});

  final bool beside;

  @override
  Widget build(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    return ColoredBox(
      color: shell.canvas,
      child: ClipRect(
        child: LayoutBuilder(
          builder: (context, box) {
            final wheel = beside
                ? math.max(box.maxWidth, box.maxHeight) * 0.92
                : box.maxHeight * 1.35;
            return Stack(
              children: [
                Positioned(
                  right: -wheel * (beside ? 0.42 : 0.36),
                  bottom: -wheel * (beside ? 0.34 : 0.3),
                  child: ExcludeSemantics(
                    // La rueda ocupa 465 de los 768 puntos de la imagen.
                    child: SizedBox(
                      width: wheel,
                      height: wheel,
                      child: OverflowBox(
                        maxWidth: wheel * 768 / 465,
                        maxHeight: wheel * 768 / 465,
                        child: Image.asset(
                          'assets/images/bike_profile_wheel.webp',
                          width: wheel * 768 / 465,
                          color: shell.foreground.withValues(alpha: 0.09),
                          colorBlendMode: BlendMode.srcIn,
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  bottom: false,
                  child: Align(
                    alignment:
                        beside ? Alignment.centerLeft : Alignment.bottomLeft,
                    child: Padding(
                      padding: beside
                          ? const EdgeInsets.only(left: 64, right: 32)
                          : const EdgeInsets.fromLTRB(24, 16, 24, 26),
                      // La imagen trae un margen de 158 de 3.300 puntos: la V
                      // queda justo sobre el borde de los campos.
                      child: FractionalTranslation(
                        translation: const Offset(-158 / 3300, 0),
                        child: Image.asset(
                          'assets/images/vinabike_logo_dark_pacific.png',
                          width: beside
                              ? math.min(box.maxWidth * 0.62, 400)
                              : math.min(box.maxWidth * 0.62, 260),
                          filterQuality: FilterQuality.high,
                          semanticLabel: 'Viñabike',
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
