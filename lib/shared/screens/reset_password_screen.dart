import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../services/auth_service.dart';
import '../utils/auth_input_validation.dart';
import '../utils/error_words.dart';
import '../widgets/vb_notice.dart';
import 'sign_in_frame.dart';

enum _Step { checking, stale, form, done }

/// Poner otra contraseña, desde el enlace que llegó al correo.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, this.isSpent = false});

  /// El propio enlace dice que venció: no hay nada que esperar.
  final bool isSpent;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  late _Step _step = widget.isSpent ? _Step.stale : _Step.checking;
  bool _isLoading = false;
  bool _obscurePassword = true;
  VbNotice? _notice;
  AuthService? _authService;
  Timer? _recoveryTimeout;
  Timer? _leaving;

  @override
  void initState() {
    super.initState();
    _recoveryTimeout = Timer(const Duration(seconds: 4), () {
      if (mounted && _step == _Step.checking) {
        setState(() => _step = _Step.stale);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final authService = context.read<AuthService>();
    if (identical(authService, _authService)) return;
    _authService?.removeListener(_handleAuthStateChanged);
    _authService = authService;
    _authService!.addListener(_handleAuthStateChanged);
    _handleAuthStateChanged();
  }

  void _handleAuthStateChanged() {
    if (!mounted || _authService?.isPasswordRecovery != true) return;
    _recoveryTimeout?.cancel();
    if (_step == _Step.checking || _step == _Step.stale) {
      setState(() => _step = _Step.form);
    }
  }

  @override
  void dispose() {
    _recoveryTimeout?.cancel();
    _leaving?.cancel();
    _authService?.removeListener(_handleAuthStateChanged);
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _resetPassword() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    final authService = context.read<AuthService>();
    setState(() {
      _isLoading = true;
      _notice = null;
    });
    try {
      await authService.updatePassword(_passwordController.text);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _step = _Step.done;
      });
      _leaving = Timer(const Duration(seconds: 2), () {
        if (mounted) context.go('/dashboard');
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _notice = VbNotice(
          title: 'No se pudo cambiar la contraseña',
          body: errorSentence(error, const [
            ('ame password', 'tiene que ser distinta de la anterior'),
            ('should be different', 'tiene que ser distinta de la anterior'),
          ]),
          tone: VbNoticeTone.danger,
        );
      });
    }
  }

  /// El enlace ya abrió una sesión, y mientras dure siempre se vuelve aquí:
  /// irse sin cambiar la contraseña es cerrarla.
  Future<void> _leave() async {
    setState(() => _isLoading = true);
    try {
      await context.read<AuthService>().signOut();
    } catch (_) {
      // Sin conexión igual se cierra en este equipo.
    }
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: SignInFrame(
        title: switch (_step) {
          _Step.checking || _Step.form => 'Contraseña nueva',
          _Step.stale => 'El enlace ya no sirve',
          _Step.done => 'Contraseña cambiada',
        },
        notice: _notice,
        children: switch (_step) {
          _Step.checking => const [
              LinearProgressIndicator(semanticsLabel: 'Revisando el enlace'),
            ],
          _Step.stale => [
              Text(
                'Venció, ya se usó o se pidió en otro equipo.',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 22),
              SignInButton(
                label: 'Pedir otro',
                onPressed: () => context.go('/login?recuperar=1'),
              ),
            ],
          _Step.form => [
              PasswordField(
                controller: _passwordController,
                isNew: true,
                isHidden: _obscurePassword,
                onHide: (hidden) => setState(() => _obscurePassword = hidden),
                validator: (value) => AuthInputValidation.validatePassword(
                  value,
                  isNewPassword: true,
                ),
              ),
              const SizedBox(height: 14),
              PasswordField(
                label: 'Contraseña, otra vez',
                controller: _confirmPasswordController,
                isHidden: _obscurePassword,
                onDone: _resetPassword,
                validator: (value) =>
                    AuthInputValidation.validatePasswordConfirmation(
                  value,
                  password: _passwordController.text,
                ),
              ),
              const SizedBox(height: 22),
              SignInButton(
                label: 'Guardar',
                busy: _isLoading,
                onPressed: _resetPassword,
              ),
              SignInLinks([('Volver a entrar', _isLoading ? null : _leave)]),
            ],
          _Step.done => [
              SignInButton(
                label: 'Abrir el ERP',
                onPressed: () => context.go('/dashboard'),
              ),
            ],
        },
      ),
    );
  }
}
