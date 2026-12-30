import 'dart:async';

import 'package:flutter/material.dart';

import '../models/shop_computer.dart';
import '../services/phone_sign_in_gateway.dart';
import 'shop_device_rows.dart';

/// En «Mi perfil»: con qué teléfono entra esta persona al computador del taller, para
/// sacarlo si lo cambió o lo perdió. Sin ninguno, no ocupa lugar.
class MySignInPhones extends StatefulWidget {
  const MySignInPhones({
    super.key,
    this.gateway = const SupabasePhoneSignInGateway(),
    this.now = DateTime.now,
  });

  final PhoneSignInGateway gateway;
  final DateTime Function() now;

  @override
  State<MySignInPhones> createState() => _MySignInPhonesState();
}

class _MySignInPhonesState extends State<MySignInPhones> {
  List<ShopPhone> _mine = const [];
  String? _removing;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final devices = await widget.gateway.devices();
      if (mounted) setState(() => _mine = devices.mine);
    } on Object catch (error) {
      // El resto del perfil no depende de esto.
      debugPrint('No se leyeron los teléfonos: ${error.runtimeType}');
    }
  }

  Future<void> _remove(ShopPhone phone) async {
    if (!await confirmShopRemoval(
        context, 'Quitar ${phone.name ?? 'el teléfono'}')) {
      return;
    }
    if (!mounted) return;
    setState(() => _removing = phone.id);
    try {
      await widget.gateway.removePhone(phone.id);
    } on Object catch (error) {
      debugPrint('No se quitó el teléfono: ${error.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se guardó el cambio')));
      }
    }
    await _load();
    if (mounted) setState(() => _removing = null);
  }

  @override
  Widget build(BuildContext context) {
    if (_mine.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Entrada al computador del taller',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        ShopPhoneCard(
          phones: _mine,
          now: widget.now(),
          busy: _removing,
          onRemove: (phone) => unawaited(_remove(phone)),
        ),
      ],
    );
  }
}
