import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthApiException;

import '../services/auth_service.dart';
import '../utils/auth_input_validation.dart';
import '../utils/error_words.dart';
import '../widgets/vb_button.dart';
import '../widgets/vb_notice.dart';
import 'sign_in_frame.dart';

enum _Door { enter, create, forgot }

/// Entrar al ERP. Crear la cuenta de una tienda y recuperar la contraseña pasan
/// en el mismo lugar.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.forgot = false});

  /// Parte en «Recuperar la contraseña».
  final bool forgot;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  final _shopNameController = TextEditingController();
  late _Door _door = widget.forgot ? _Door.forgot : _Door.enter;
  bool _isLoading = false;
  bool _obscurePassword = true;
  VbNotice? _notice;
  AuthService? _authService;
  bool _isClosing = false;

  bool get _isRegisterMode => _door == _Door.create;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Uri.base.queryParameters['error'] == 'access_denied') {
        _fail(_noAccess);
      }
      _handleAccessDeniedSession();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final authService = context.read<AuthService>();
    if (identical(authService, _authService)) return;
    _authService?.removeListener(_handleAccessDeniedSession);
    _authService = authService..addListener(_handleAccessDeniedSession);
  }

  @override
  void dispose() {
    _authService?.removeListener(_handleAccessDeniedSession);
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _shopNameController.dispose();
    super.dispose();
  }

  void _start() => setState(() {
        _isLoading = true;
        _notice = null;
      });

  void _fail(
    String title, {
    String? body,
    Widget? action,
    bool stuck = false,
  }) {
    if (!mounted) return;
    setState(() {
      _isLoading = stuck;
      _notice = VbNotice(
        title: title,
        body: body,
        action: action,
        tone: VbNoticeTone.danger,
      );
    });
  }

  void _go(_Door door, {VbNotice? notice}) {
    FocusScope.of(context).unfocus();
    // Reiniciar el formulario borra lo escrito: el correo sirve en las tres.
    final email = _emailController.text;
    _formKey.currentState?.reset();
    setState(() {
      _door = door;
      _emailController.text = email;
      _isLoading = false;
      _notice = notice;
      _passwordController.clear();
      _confirmPasswordController.clear();
      if (!_isRegisterMode) _shopNameController.clear();
    });
  }

  static const _noAccess = 'Esa cuenta no tiene acceso al ERP';

  /// Entró una cuenta que no es del equipo, con su contraseña o con Google. Se
  /// mira la sesión y no la dirección: con la contraseña correcta la entrada
  /// quedaba girando, y en la app no decía nada (2026-12-30).
  Future<void> _handleAccessDeniedSession() async {
    final authService = _authService;
    if (!mounted || _isClosing || authService == null) return;
    final hasUnassignedSession = authService.currentSession != null &&
        authService.isAccessProfileLoaded &&
        !authService.isStaff &&
        !authService.isWorker;
    if (!hasUnassignedSession) return;

    if (authService.accessError case final error?) {
      // Sin haber podido leer quién es, no se la saca.
      _fail(
        'No se pudo comprobar la cuenta',
        body: errorSentence(error),
        action: TextButton(
          onPressed: _checkAgain,
          child: const Text('Reintentar'),
        ),
      );
      return;
    }

    _isClosing = true;
    _start();
    try {
      // Google may authenticate an identity that has no active ERP/worker
      // membership. Clear it before allowing another login or owner signup.
      await authService.signOut();
    } catch (_) {
      // Abierta, volvería a entrar con la cuenta sin acceso.
      _fail('No se pudo cerrar la sesión de esa cuenta',
          body: 'Hay que recargar la aplicación antes de entrar con otra.',
          stuck: true);
      return;
    } finally {
      _isClosing = false;
    }

    _fail(_noAccess);
  }

  /// Si ahora se sabe quién es, el router abre el ERP.
  void _checkAgain() {
    _start();
    _authService?.refreshStaffProfile();
  }

  void _submit() {
    if (_isLoading || !_formKey.currentState!.validate()) return;
    switch (_door) {
      case _Door.enter:
        _signIn();
      case _Door.create:
        _register();
      case _Door.forgot:
        _sendResetEmail();
    }
  }

  Future<void> _signIn() async {
    final authService = context.read<AuthService>();
    _start();
    try {
      await authService.signInWithEmailAndPassword(
        _emailController.text.trim(),
        _passwordController.text,
      );

      // Con la clave correcta, el teléfono ofrece guardarla.
      TextInput.finishAutofillContext();
      if (mounted) context.go('/dashboard');
    } catch (error) {
      _fail('No se pudo entrar: ${errorWords(error)}');
    }
  }

  Future<void> _register() async {
    final authService = context.read<AuthService>();
    final email = _emailController.text.trim();
    final shopName = _shopNameController.text.trim();
    _start();
    try {
      // Auth signup is the only client write. The database trigger owns the
      // tenant, staff profile, role metadata, and initial tenant data.
      final response = await authService.signUpTenantOwner(
        email: email,
        password: _passwordController.text,
        shopName: shopName,
        subdomain: AuthInputValidation.tenantSubdomain(shopName),
      );
      if (!mounted) return;
      if (response.user == null) {
        _fail('No se pudo crear la cuenta', body: 'Falta probar otro correo.');
      } else if (response.session != null) {
        context.go('/dashboard');
      } else {
        _emailController.clear();
        _go(
          _Door.enter,
          notice: VbNotice(
            title: 'Falta confirmar el correo',
            body: 'El enlace va a $email. Al abrirlo, la tienda queda lista.',
          ),
        );
      }
    } catch (error) {
      _fail('No se pudo crear la cuenta: ${errorWords(error)}');
    }
  }

  Future<void> _signInWithGoogle() async {
    final authService = context.read<AuthService>();
    _start();
    try {
      // En la web, Google reemplaza esta página. En la app se abre el navegador
      // y ésta queda detrás: a quien vuelve sin haber entrado le tiene que servir.
      await authService.signInWithGoogle();
      if (!kIsWeb && mounted) setState(() => _isLoading = false);
    } catch (error) {
      _fail('No se pudo entrar con Google: ${errorWords(error)}');
    }
  }

  Future<void> _sendResetEmail() async {
    final authService = context.read<AuthService>();
    final email = _emailController.text.trim();
    _start();
    try {
      await authService.sendPasswordResetEmail(email);
    } catch (error) {
      // Lo que el servidor contesta sobre ese correo no se dice: serviría para
      // averiguar quién tiene cuenta.
      final aboutTheEmail = error is AuthApiException &&
          !error.message.toLowerCase().contains('rate limit');
      if (!aboutTheEmail) {
        _fail('No se pudo enviar el enlace: ${errorWords(error)}');
        return;
      }
    }
    if (!mounted) return;
    _go(
      _Door.enter,
      notice: VbNotice(
        title: 'Enlace enviado',
        body:
            'Si existe una cuenta asociada a $email, ahí llega el enlace para '
            'poner otra contraseña.',
        tone: VbNoticeTone.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      // El teléfono reconoce los campos y los llena con Face ID o huella: quien
      // agrega el ERP a la pantalla de inicio de su iPhone entra de nuevo ahí.
      child: AutofillGroup(
        child: SignInFrame(
          title: switch (_door) {
            _Door.enter => 'Entrar',
            _Door.create => 'Crear una cuenta',
            _Door.forgot => 'Recuperar la contraseña',
          },
          notice: _notice,
          children: [
            if (_isRegisterMode) ...[
              TextFormField(
                key: const ValueKey('signup-shop-name'),
                controller: _shopNameController,
                textInputAction: TextInputAction.next,
                decoration:
                    const InputDecoration(labelText: 'Nombre de la tienda'),
                validator: (value) => _isRegisterMode
                    ? AuthInputValidation.validateShopName(value)
                    : null,
              ),
              const SizedBox(height: 14),
            ],
            TextFormField(
              key: const ValueKey('auth-email'),
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: _door == _Door.forgot
                  ? TextInputAction.done
                  : TextInputAction.next,
              onFieldSubmitted: _door == _Door.forgot ? (_) => _submit() : null,
              autocorrect: false,
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email,
              ],
              decoration: const InputDecoration(labelText: 'Correo'),
              validator: AuthInputValidation.validateEmail,
            ),
            if (_door != _Door.forgot) ...[
              const SizedBox(height: 14),
              PasswordField(
                key: ValueKey(
                  _isRegisterMode ? 'signup-password' : 'login-password',
                ),
                controller: _passwordController,
                isNew: _isRegisterMode,
                isHidden: _obscurePassword,
                onHide: (hidden) => setState(() => _obscurePassword = hidden),
                onDone: _isRegisterMode ? null : _submit,
                validator: (value) => AuthInputValidation.validatePassword(
                  value,
                  isNewPassword: _isRegisterMode,
                ),
              ),
            ],
            if (_isRegisterMode) ...[
              const SizedBox(height: 14),
              PasswordField(
                key: const ValueKey('signup-password-confirmation'),
                label: 'Contraseña, otra vez',
                controller: _confirmPasswordController,
                isHidden: _obscurePassword,
                onDone: _submit,
                validator: (value) => !_isRegisterMode
                    ? null
                    : AuthInputValidation.validatePasswordConfirmation(
                        value,
                        password: _passwordController.text,
                      ),
              ),
            ],
            const SizedBox(height: 22),
            SignInButton(
              label: switch (_door) {
                _Door.enter => 'Entrar',
                _Door.create => 'Crear la cuenta',
                _Door.forgot => 'Enviar el enlace',
              },
              busy: _isLoading,
              onPressed: _submit,
            ),
            // Google sirve a quien ya tiene su cuenta en el ERP. Una tienda
            // nueva se crea con el formulario: el servidor necesita su nombre.
            if (_door == _Door.enter) ...[
              const SizedBox(height: 12),
              _GoogleButton(onPressed: _isLoading ? null : _signInWithGoogle),
            ],
            SignInLinks([
              if (_door == _Door.enter) ...[
                (
                  'Olvidé mi contraseña',
                  _isLoading ? null : () => _go(_Door.forgot)
                ),
                ('Crear cuenta', _isLoading ? null : () => _go(_Door.create)),
              ] else
                ('Volver a entrar', _isLoading ? null : () => _go(_Door.enter)),
            ]),
          ],
        ),
      ),
    );
  }
}

class _GoogleButton extends StatelessWidget {
  const _GoogleButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return OutlinedButton.icon(
      key: const ValueKey('existing-account-google-login'),
      onPressed: onPressed,
      icon: SvgPicture.asset(
        'assets/icons/google_g.svg',
        width: 18,
        height: 18,
      ),
      label: const Text('Entrar con Google'),
      style: OutlinedButton.styleFrom(
        foregroundColor: theme.colorScheme.onSurface,
        side: BorderSide(color: theme.colorScheme.outlineVariant),
        minimumSize: const Size(double.infinity, 48),
        textStyle: theme.textTheme.labelLarge?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VbButton.radius),
        ),
      ),
    );
  }
}
