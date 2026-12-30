import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../../shared/screens/sign_in_frame.dart';
import '../../../shared/services/auth_service.dart';
import '../../../shared/utils/error_words.dart';
import '../../../shared/widgets/vb_notice.dart';

class WorkerLoginPage extends StatefulWidget {
  const WorkerLoginPage({super.key});

  @override
  State<WorkerLoginPage> createState() => _WorkerLoginPageState();
}

class _WorkerLoginPageState extends State<WorkerLoginPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _storeController;
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  VbNotice? _notice;

  @override
  void initState() {
    super.initState();
    final asked = Uri.base.queryParameters;
    final queryStore = asked['store']?.trim();
    _storeController = TextEditingController(
      text: queryStore?.isNotEmpty == true ? queryStore! : 'vinabike',
    );
    if (asked['password_reset'] == 'complete') {
      _notice = const VbNotice(
        title: 'Contraseña cambiada',
        body: 'Falta entrar con la nueva.',
        tone: VbNoticeTone.success,
      );
    }
  }

  @override
  void dispose() {
    _storeController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    final authService = context.read<AuthService>();
    setState(() {
      _isLoading = true;
      _notice = null;
    });

    try {
      await authService.signInWorkerWithUsername(
        tenant: _storeController.text,
        username: _usernameController.text,
        password: _passwordController.text,
      );

      if (!authService.isWorker) {
        await authService.signOut();
        throw const AuthException('Este usuario no tiene acceso trabajador.');
      }

      if (mounted) {
        context.go(
          authService.workerMustResetPassword
              ? '/worker/password-reset'
              : '/worker',
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _notice = VbNotice(
          title: 'No se pudo entrar',
          body: errorSentence(error, const [
            ('nvalid login', 'el usuario o la contraseña no corresponden'),
          ]),
          tone: VbNoticeTone.danger,
        );
      });
    }
  }

  static FormFieldValidator<String> _needs(String what) =>
      (value) => value == null || value.trim().isEmpty ? what : null;

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: SignInFrame(
        title: 'Entrar como trabajador',
        notice: _notice,
        children: [
          TextFormField(
            controller: _storeController,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Tienda'),
            validator: _needs('Falta la tienda'),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _usernameController,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.username],
            decoration: const InputDecoration(labelText: 'Usuario'),
            validator: _needs('Falta el usuario'),
          ),
          const SizedBox(height: 14),
          PasswordField(
            controller: _passwordController,
            isHidden: _obscurePassword,
            onHide: (hidden) => setState(() => _obscurePassword = hidden),
            onDone: _signIn,
            validator: _needs('Falta la contraseña'),
          ),
          const SizedBox(height: 22),
          SignInButton(label: 'Entrar', busy: _isLoading, onPressed: _signIn),
          SignInLinks([
            (
              'Entrar con correo',
              _isLoading ? null : () => context.go('/login')
            ),
          ]),
        ],
      ),
    );
  }
}
