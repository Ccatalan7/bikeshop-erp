import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/utils/row_search.dart';
import '../../inventory/models/brand_directory.dart';
import '../../inventory/services/brand_directory_service.dart';
import 'website_editor_host_theme.dart';
import 'website_editor_look.dart';

/// The brands a menu item can lead to (2026-11-21, «Menús» › «Marca»): every
/// active brand of the shop and of the shared catalog, with its logo and how
/// many products it has in the store, the ones on sale first. A search
/// narrows the list. With [multiple] a tap adds or removes a brand (a new
/// item adds every brand checked, in the order they were checked); without
/// it a tap chooses the one brand.
///
/// The logo is the one «Inventario › Marcas» keeps: a brand without one
/// shows its initials here and in the store's menu.
class NavigationBrandPicker extends StatefulWidget {
  const NavigationBrandPicker({
    super.key,
    required this.selected,
    required this.multiple,
    required this.onToggle,
    this.source,
  });

  /// The chosen brands' ids, in the order they were chosen.
  final List<String> selected;
  final bool multiple;
  final ValueChanged<BrandDirectoryEntry> onToggle;

  /// Where the brands come from; the shop's brand directory by default.
  final BrandDirectorySource? source;

  static const searchKey = ValueKey<String>('navigation-brand-search');
  static ValueKey<String> rowKey(String id) =>
      ValueKey<String>('navigation-brand-$id');

  @override
  State<NavigationBrandPicker> createState() => _NavigationBrandPickerState();
}

class _NavigationBrandPickerState extends State<NavigationBrandPicker> {
  static const double _height = 288;

  final _search = TextEditingController();
  List<BrandDirectoryEntry>? _brands;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final all = await (widget.source ?? BrandDirectoryService()).directory();
      if (!mounted) return;
      setState(() {
        _failed = false;
        _brands = [
          for (final brand in all)
            if (brand.isActive) brand,
        ]..sort((a, b) {
            final byWeb = b.onWeb.compareTo(a.onWeb);
            return byWeb != 0
                ? byWeb
                : a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
      });
    } catch (error) {
      debugPrint('No se leyeron las marcas: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: NavigationBrandPicker.searchKey,
            controller: _search,
            style: WebsiteEditorLook.value(context),
            decoration: WebsiteEditorLook.search(context, hint: 'Buscar marca'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 6),
          SizedBox(height: _height, child: _list()),
        ],
      );

  Widget _list() {
    if (_failed) {
      return Center(
        child: OutlinedButton(
          onPressed: () {
            setState(() => _failed = false);
            unawaited(_load());
          },
          child: const Text('Reintentar'),
        ),
      );
    }
    final brands = _brands;
    if (brands == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final query = RowSearch(_search.text);
    final shown = [
      for (final brand in brands)
        if (query.isEmpty || query.matches([brand.name])) brand,
    ];
    if (shown.isEmpty) {
      return Center(
        child: Text('Sin resultados', style: WebsiteEditorLook.label(context)),
      );
    }
    return ListView.builder(
      itemCount: shown.length,
      itemBuilder: (context, index) => _row(shown[index]),
    );
  }

  Widget _row(BrandDirectoryEntry brand) {
    final position = widget.selected.indexOf(brand.id.trim().toLowerCase());
    final chosen = position >= 0;
    return WebsiteEditorRow(
      key: NavigationBrandPicker.rowKey(brand.id),
      title: brand.name,
      detail: switch (brand.onWeb) {
        0 => 'Sin productos en la tienda',
        1 => '1 producto',
        final count => '$count productos',
      },
      selected: chosen,
      leading: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: _BrandLogo(brand: brand),
      ),
      mark: !chosen
          ? null
          : widget.multiple
              ? _Turn(position + 1)
              : Icon(
                  Icons.check_rounded,
                  size: 18,
                  color: websiteEditorAccent(context),
                ),
      onTap: () => widget.onToggle(brand),
    );
  }
}

/// Its turn among the chosen ones.
class _Turn extends StatelessWidget {
  const _Turn(this.number);

  final int number;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.onSurface,
        shape: BoxShape.circle,
      ),
      child: Text(
        '$number',
        style: TextStyle(
          color: colors.surface,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// The brand's logo on a white tile, as the store's menu shows it, or its
/// initials.
class _BrandLogo extends StatelessWidget {
  const _BrandLogo({required this.brand});

  final BrandDirectoryEntry brand;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final logo = brand.logoUrl?.trim() ?? '';
    final initials = brand.name.trim().isEmpty
        ? '?'
        : brand.name.trim().substring(0, 1).toUpperCase();
    return Container(
      width: 44,
      height: 30,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        // The logos are drawn for a light ground, in both themes.
        color: Colors.white,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: scheme.outlineVariant),
      ),
      alignment: Alignment.center,
      child: logo.isEmpty
          ? Text(
              initials,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E293B),
              ),
            )
          : Image.network(
              logo,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => Text(
                initials,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
            ),
    );
  }
}
