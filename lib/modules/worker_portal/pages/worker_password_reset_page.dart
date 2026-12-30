import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/screens/sign_in_frame.dart';
import '../../../shared/services/auth_service.dart';
import '../../../shared/utils/auth_input_validation.dart';
import '../../../shared/utils/error_words.dart';
import '../../../shared/widgets/vb_notice.dart';

/// La contraseña con que se entrega la cuenta es temporal: antes de abrir el
/// portal, cada persona pone la suya.
class WorkerPasswordResetPage extends StatefulWidget {
  const WorkerPasswordResetPage({super.key});

  @override
  State<WorkerPasswordResetPage> createState() =>
      _WorkerPasswordResetPageState();
}

class _WorkerPasswordResetPageState extends State<WorkerPasswordResetPage> {
  final _formKey = GlobalKey<FormState>();
  final _passwordController = TextEditingController();
  final _confirmationController = TextEditingController();
  bool _isSubmitting = false;
  bool _obscurePassword = true;
  VbNotice? _notice;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  void _start() => setState(() {
        _isSubmitting = true;
        _notice = null;
      });

  void _fail(String what, Object error) {
    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      _notice = VbNotice(
        title: what,
        body: errorSentence(error),
        tone: VbNoticeTone.danger,
      );
    });
  }

  Future<void> _completeReset() async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;
    final authService = context.read<AuthService>();
    _start();
    try {
      await authService.completeWorkerPasswordReset(
        _passwordController.text,
      );
      await authService.signOut();
      if (mounted) {
        context.go('/worker/login?password_reset=complete');
      }
    } catch (error) {
      _fail('No se pudo cambiar la contraseña', error);
    }
  }

  Future<void> _signOut() async {
    final authService = context.read<AuthService>();
    _start();
    try {
      await authService.signOut();
      if (mounted) context.go('/worker/login');
    } catch (error) {
      _fail('No se pudo cerrar la sesión', error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: SignInFrame(
        title: 'Contraseña nueva',
        notice: _notice ??
            const VbNotice(title: 'La que venía con la cuenta es temporal'),
        children: [
          PasswordField(
            key: const ValueKey('worker-new-password'),
            controller: _passwordController,
            isNew: true,
            helper: AuthInputValidation.adminManagedPasswordHelper,
            isHidden: _obscurePassword,
            onHide: (hidden) => setState(() => _obscurePassword = hidden),
            validator: AuthInputValidation.validateAdminManagedPassword,
          ),
          const SizedBox(height: 14),
          PasswordField(
            key: const ValueKey('worker-new-password-confirmation'),
            label: 'Contraseña, otra vez',
            controller: _confirmationController,
            isHidden: _obscurePassword,
            onDone: _completeReset,
            validator: (value) =>
                AuthInputValidation.validateAdminManagedPassword(value) ??
                AuthInputValidation.validatePasswordConfirmation(
                  value,
                  password: _passwordController.text,
                ),
          ),
          const SizedBox(height: 22),
          SignInButton(
            key: const ValueKey('complete-worker-password-reset'),
            label: 'Guardar',
            busy: _isSubmitting,
            onPressed: _completeReset,
          ),
          SignInLinks([
            ('Cerrar sesión', _isSubmitting ? null : _signOut),
          ]),
        ],
      ),
    );
  }
}
