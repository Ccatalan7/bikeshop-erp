import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/access/erp_permissions.dart';
import '../../../shared/screens/sign_in_frame.dart';
import '../../../shared/services/auth_service.dart';
import '../../../shared/utils/auth_input_validation.dart';
import '../../../shared/utils/error_words.dart';
import '../../../shared/widgets/vb_notice.dart';

/// Lo que la base sabe de una invitación, y aceptarla.
class InvitationDesk {
  const InvitationDesk();

  SupabaseClient get _client => Supabase.instance.client;

  String? get signedInEmail => _client.auth.currentUser?.email;

  Future<Map<String, dynamic>?> lookUp(String token) async {
    final found = await _client.rpc(
      'lookup_user_invitation_identity',
      params: {'p_token': token},
    ).maybeSingle();
    return found == null ? null : Map<String, dynamic>.from(found as Map);
  }

  Future<void> accept(String token) async {
    final accepted = await _client.rpc(
      'accept_user_invitation',
      params: {'p_token': token},
    );
    if (accepted != true) {
      throw const AuthException('La invitación ya no sirve.');
    }
  }
}

enum _Step {
  checking,

  /// Venció, ya se usó o el enlace llegó cortado.
  stale,

  /// No se pudo preguntar.
  unanswered,

  /// Este equipo tiene abierta la cuenta de otra persona.
  otherAccount,

  /// La cuenta invitada ya está abierta: falta aceptar.
  accept,
  enter,
  create,

  /// Creada; el correo todavía no se confirma.
  confirm,
  created,
}

/// La cuenta que recibe quien se suma al equipo.
/// `/accept-invitation#token=xxx` (o en la dirección, en los correos antiguos).
class AcceptInvitationPage extends StatefulWidget {
  const AcceptInvitationPage({
    super.key,
    required this.token,
    this.desk = const InvitationDesk(),
  });

  final String token;
  final InvitationDesk desk;

  @override
  State<AcceptInvitationPage> createState() => _AcceptInvitationPageState();
}

class _AcceptInvitationPageState extends State<AcceptInvitationPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  late final String _token = widget.token.trim();

  _Step _step = _Step.checking;
  bool _isSubmitting = false;
  bool _obscurePassword = true;
  bool _accountExists = false;
  String _shopName = '';
  String _role = '';
  VbNotice? _notice;

  @override
  void initState() {
    super.initState();
    _loadInvitation();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _show(_Step step) {
    if (!mounted) return;
    setState(() {
      _step = step;
      _isSubmitting = false;
    });
  }

  Future<void> _loadInvitation() async {
    if (_step != _Step.checking) {
      setState(() {
        _step = _Step.checking;
        _notice = null;
      });
    }
    if (_token.isEmpty) return _show(_Step.stale);
    try {
      final invitation = await widget.desk.lookUp(_token);
      if (!mounted) return;
      final email = invitation?['email']?.toString().trim() ?? '';
      if (invitation == null || email.isEmpty) return _show(_Step.stale);

      _emailController.text = email;
      // La base ya sabe si ese correo tiene cuenta: no hay que preguntarlo.
      _accountExists = invitation['account_exists'] == true;
      _shopName = invitation['shop_name']?.toString().trim() ?? '';
      _role = invitation['role']?.toString() ?? '';
      final signedIn = widget.desk.signedInEmail?.trim().toLowerCase() ?? '';
      _show(switch (signedIn) {
        '' => _withPassword,
        final open when open == email.toLowerCase() => _Step.accept,
        _ => _Step.otherAccount,
      });
    } catch (error) {
      if (!mounted) return;
      _notice = VbNotice(
        title: 'No se pudo leer la invitación: ${errorWords(error)}',
        tone: VbNoticeTone.danger,
      );
      _show(_Step.unanswered);
    }
  }

  _Step get _withPassword => _accountExists ? _Step.enter : _Step.create;

  Future<void> _run(String failure, Future<void> Function() action) async {
    if (_isSubmitting || !_formKey.currentState!.validate()) return;
    setState(() {
      _isSubmitting = true;
      _notice = null;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _notice = VbNotice(
          title: '$failure: ${errorWords(error, const [
                // El correo viene con la invitación: no es lo que falla.
                ('nvalid login', 'la contraseña no corresponde'),
              ])}',
          tone: VbNoticeTone.danger,
        );
      });
    }
  }

  Future<void> _closeTheOther() =>
      _run('No se pudo cerrar esa cuenta', () async {
        await context.read<AuthService>().signOut();
        _show(_withPassword);
      });

  Future<void> _accept() => _run('No se pudo aceptar la invitación', () async {
        await _claim(context.read<AuthService>());
      });

  Future<void> _enter() => _run('No se pudo entrar', () async {
        final authService = context.read<AuthService>();
        final email = _emailController.text.trim();
        final user = await authService.signInWithEmailAndPassword(
          email,
          _passwordController.text,
        );
        if (user.email?.trim().toLowerCase() != email.toLowerCase()) {
          await authService.signOut();
          throw const AuthException('La cuenta no es la de esta invitación.');
        }
        await _claim(authService);
      });

  Future<void> _claim(AuthService authService) async {
    await widget.desk.accept(_token);
    await authService.refreshSession();
    if (mounted) context.go('/dashboard');
  }

  Future<void> _create() => _run('No se pudo crear la cuenta', () async {
        final authService = context.read<AuthService>();
        final authResponse = await authService.signUpStaffInvitation(
          email: _emailController.text.trim(),
          password: _passwordController.text,
          invitationToken: _token,
        );
        if (authResponse.user == null) {
          throw const AuthException('La invitación ya no sirve.');
        }
        // Con el correo por confirmar, la base la asigna al abrir el enlace. Si
        // la cuenta partió abierta, se cierra: se entra desde la puerta.
        if (authResponse.session != null) {
          await authService.signOut();
        }
        _show(authResponse.session == null ? _Step.confirm : _Step.created);
      });

  @override
  Widget build(BuildContext context) {
    final email = _emailController.text;
    return Form(
      key: _formKey,
      child: AutofillGroup(
        child: SignInFrame(
          title: switch (_step) {
            _Step.checking => 'Invitación',
            _Step.unanswered => 'Invitación',
            _Step.stale => 'La invitación ya no sirve',
            _Step.confirm => 'Falta confirmar el correo',
            _Step.created => 'Cuenta creada',
            _ => _shopName.isEmpty ? 'Invitación' : 'Equipo de $_shopName',
          },
          subtitle: switch (_step) {
            _Step.otherAccount ||
            _Step.accept ||
            _Step.enter ||
            _Step.create when _role.isNotEmpty =>
              'Cuenta de ${erpRoleLabel(_role).toLowerCase()}',
            _ => null,
          },
          notice: _notice ??
              (_step == _Step.otherAccount
                  ? const VbNotice(
                      title: 'En este equipo hay otra cuenta abierta',
                      tone: VbNoticeTone.warning,
                    )
                  : null),
          children: switch (_step) {
            _Step.checking => const [
                LinearProgressIndicator(
                    semanticsLabel: 'Revisando la invitación'),
              ],
            _Step.unanswered => [
                SignInButton(label: 'Reintentar', onPressed: _loadInvitation),
              ],
            _Step.stale => [
                const _Says('Venció, o ya se usó. El administrador puede '
                    'enviar otra.'),
                _toTheDoor,
              ],
            _Step.confirm => [
                _Says('El enlace va a $email. Al abrirlo, la cuenta queda '
                    'lista.'),
                _toTheDoor,
              ],
            _Step.created => [_toTheDoor],
            _Step.otherAccount => [
                _email,
                const SizedBox(height: 22),
                SignInButton(
                  label: 'Cerrar la otra cuenta',
                  busy: _isSubmitting,
                  onPressed: _closeTheOther,
                ),
              ],
            _Step.accept => [
                _email,
                const SizedBox(height: 22),
                SignInButton(
                  label: 'Aceptar la invitación',
                  busy: _isSubmitting,
                  onPressed: _accept,
                ),
              ],
            _Step.enter => [
                _email,
                const SizedBox(height: 14),
                PasswordField(
                  key: const ValueKey('invitation-password'),
                  controller: _passwordController,
                  isHidden: _obscurePassword,
                  onHide: (hidden) => setState(() => _obscurePassword = hidden),
                  onDone: _enter,
                  validator: (value) => AuthInputValidation.validatePassword(
                    value,
                    isNewPassword: false,
                  ),
                ),
                const SizedBox(height: 22),
                SignInButton(
                  label: 'Entrar',
                  busy: _isSubmitting,
                  onPressed: _enter,
                ),
              ],
            _Step.create => [
                _email,
                const SizedBox(height: 14),
                PasswordField(
                  key: const ValueKey('invitation-new-password'),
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
                  key: const ValueKey('invitation-password-confirmation'),
                  label: 'Contraseña, otra vez',
                  controller: _confirmPasswordController,
                  isHidden: _obscurePassword,
                  onDone: _create,
                  validator: (value) =>
                      AuthInputValidation.validatePasswordConfirmation(
                    value,
                    password: _passwordController.text,
                  ),
                ),
                const SizedBox(height: 22),
                SignInButton(
                  label: 'Crear la cuenta',
                  busy: _isSubmitting,
                  onPressed: _create,
                ),
              ],
          },
        ),
      ),
    );
  }

  /// Con qué correo se entra después. Va como campo para que el teléfono guarde
  /// la contraseña con él.
  Widget get _email => TextFormField(
        controller: _emailController,
        readOnly: true,
        autofillHints: const [AutofillHints.username],
        decoration: const InputDecoration(labelText: 'Correo'),
      );

  Widget get _toTheDoor => SignInButton(
        label: 'Entrar',
        onPressed: () => context.go('/login'),
      );
}

class _Says extends StatelessWidget {
  const _Says(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
      );
}
