import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/services/tenant_service.dart';
import '../models/bikeshop_models.dart';
import '../services/bike_model_link.dart';
import '../services/bikeshop_service.dart';
import '../widgets/bike_factory_sheet.dart';
import '../widgets/bike_model_image_editor.dart';
import '../../../shared/models/bike_catalog_models.dart';
import '../../../shared/services/bike_catalog_service.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../../shared/utils/error_words.dart';

class BikeBrandsPage extends StatefulWidget {
  const BikeBrandsPage({super.key, @visibleForTesting this.factory});

  /// Las fichas de fábrica; sólo las pruebas lo reemplazan.
  final BikeCatalogService? factory;

  @override
  State<BikeBrandsPage> createState() => _BikeBrandsPageState();
}

class _BikeBrandsPageState extends State<BikeBrandsPage> {
  final TextEditingController _searchController = TextEditingController();
  String? _expandedBrandId;
  bool _showInactive = false;

  @override
  void initState() {
    super.initState();
    _catalog = _readCatalog();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  late Future<(List<BikeBrand>, List<BikeModel>)> _catalog;
  Future<(List<BikeBrand>, List<BikeModel>)> _readCatalog() {
    final service = context.read<BikeshopService>();
    return (
      service.getBikeBrands(activeOnly: false),
      service.getBikeModels(activeOnly: false)
    ).wait;
  }

  void _loadBrands() => setState(() => _catalog = _readCatalog());

  late final _factory = widget.factory ?? BikeCatalogService();
  final _sheets = <String, Future<List<BikeCatalogEntry>>>{};

  /// Las fichas de fábrica que se conocen de una marca. Si no se pueden leer, la
  /// lista del taller sigue igual.
  Widget _withSheets(BikeBrand brand, List<BikeModel> models,
          Widget Function(List<BikeCatalogEntry> Function(BikeModel?)) build) =>
      FutureBuilder(
        future: _sheets[brand.id!] ??=
            _factory.versionsOf(brand.name).catchError((Object error) {
          debugPrint('No se leyeron las fichas de fábrica: $error');
          return const <BikeCatalogEntry>[];
        }),
        builder: (context, state) {
          final of = sheetsByModel(state.data ?? const [], models);
          return build((model) => of[model?.id] ?? const []);
        },
      );

  Widget _versions(List<BikeCatalogEntry> sheets, {String? model}) => Wrap(
        spacing: 8,
        children: [
          for (final sheet in sheets)
            ActionChip(
              key: ValueKey('bike-factory-${sheet.id}'),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              avatar: const Icon(Icons.article_outlined, size: 18),
              label: Text(versionLabel(sheet, model)),
              onPressed: () => showBikeFactorySheet(context, sheet),
            ),
        ],
      );

  void _showBrandDialog({BikeBrand? brand}) async {
    final result = await showDialog<BikeBrand>(
      context: context,
      builder: (context) => _BrandDialog(brand: brand),
    );

    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(brand == null
              ? 'Marca creada exitosamente'
              : 'Marca actualizada exitosamente'),
          backgroundColor: Theme.of(context).colorScheme.inverseSurface,
        ),
      );
    }
    if (mounted) _loadBrands();
  }

  void _showModelDialog(String brandId, {BikeModel? model}) async {
    final result = await showDialog<BikeModel>(
      context: context,
      builder: (context) => _ModelDialog(brandId: brandId, model: model),
    );

    if (result != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(model == null
              ? 'Modelo creado exitosamente'
              : 'Modelo actualizado exitosamente'),
          backgroundColor: Theme.of(context).colorScheme.inverseSurface,
        ),
      );
    }
    if (mounted) _loadBrands();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return MainLayout(
      title: 'Marcas y modelos',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(builder: (context, box) {
              final search = TextField(
                controller: _searchController,
                key: const ValueKey('bike-model-search'),
                decoration: InputDecoration(
                  hintText: 'Buscar marca o modelo',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: colors.surface,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onChanged: (_) => setState(() => _expandedBrandId = null),
              );
              final controls = Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                        label: const Text('Inactivos'),
                        visualDensity: VisualDensity.standard,
                        selected: _showInactive,
                        materialTapTargetSize: MaterialTapTargetSize.padded,
                        onSelected: (value) =>
                            setState(() => _showInactive = value)),
                    VbButton(
                        icon: Icons.add,
                        label: 'Nueva marca',
                        density: VbDensity.touch,
                        onPressed: () => _showBrandDialog()),
                  ]);
              return box.maxWidth >= 660
                  ? Row(children: [
                      Expanded(child: search),
                      const SizedBox(width: 12),
                      controls
                    ])
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [search, const SizedBox(height: 8), controls]);
            })),
        Expanded(
            child: FutureBuilder<(List<BikeBrand>, List<BikeModel>)>(
                future: _catalog,
                builder: (context, state) {
                  if (state.hasError) {
                    return Center(
                        child: VbButton(
                            label: 'Reintentar', onPressed: _loadBrands));
                  }
                  if (!state.hasData) {
                    return const Center(child: BrandedLoading());
                  }
                  final (brands, models) = state.requireData;
                  final search = RowSearch(_searchController.text);
                  final byBrand = <String, List<BikeModel>>{};
                  for (final model in models) {
                    if (model.isActive || _showInactive) {
                      (byBrand[model.brandId] ??= []).add(model);
                    }
                  }
                  final results =
                      <({BikeBrand brand, List<BikeModel> models})>[];
                  for (final brand in brands) {
                    if (!brand.isActive && !_showInactive) continue;
                    final matches = (byBrand[brand.id] ?? const <BikeModel>[])
                        .where(
                            (m) => search.matches([brand.name, m.displayName]))
                        .toList();
                    if (matches.isNotEmpty || search.matches([brand.name])) {
                      results.add((brand: brand, models: matches));
                    }
                  }
                  if (results.isEmpty) {
                    return const Center(child: Text('Sin marcas ni modelos'));
                  }
                  return ListView.builder(
                      key: ValueKey((_searchController.text, _showInactive)),
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                      itemCount: results.length,
                      itemBuilder: (context, i) {
                        final (:brand, :models) = results[i];
                        final expanded = _expandedBrandId == brand.id ||
                            (_expandedBrandId == null &&
                                search.isNotEmpty &&
                                results.length == 1);
                        void toggle() => setState(
                            () => _expandedBrandId = expanded ? '' : brand.id);
                        return Card(
                          color: colors.surface,
                          elevation: 0,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: colors.outlineVariant)),
                          child: Column(children: [
                            ListTile(
                              onTap: toggle,
                              title: Text(brand.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800)),
                              subtitle: Text([
                                if (!brand.isActive) 'Inactiva',
                                if (brand.country != null) brand.country!,
                                models.length == 1
                                    ? '1 modelo'
                                    : '${models.length} modelos'
                              ].join(' · ')),
                              trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                        tooltip: 'Editar marca',
                                        onPressed: () =>
                                            _showBrandDialog(brand: brand),
                                        style: IconButton.styleFrom(
                                            minimumSize: const Size.square(48)),
                                        icon: const Icon(Icons.edit_outlined,
                                            size: 20)),
                                    IconButton(
                                        tooltip: 'Ver modelos',
                                        onPressed: toggle,
                                        style: IconButton.styleFrom(
                                            minimumSize: const Size.square(48)),
                                        icon: Icon(expanded
                                            ? Icons.expand_less
                                            : Icons.expand_more)),
                                  ]),
                            ),
                            if (expanded && brand.id != null)
                              Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(12, 0, 12, 12),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        if (brand.description?.isNotEmpty ==
                                            true)
                                          Text(brand.description!,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis),
                                        _withSheets(
                                            brand,
                                            byBrand[brand.id] ?? const [],
                                            (sheets) => Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      for (final model
                                                          in models) ...[
                                                        const Divider(
                                                            height: 12),
                                                        _modelRow(brand, model,
                                                            sheets(model)),
                                                      ],
                                                      if (search.isEmpty &&
                                                          sheets(null)
                                                              .isNotEmpty) ...[
                                                        const Divider(
                                                            height: 12),
                                                        _versions(sheets(null)),
                                                      ],
                                                    ])),
                                        const SizedBox(height: 10),
                                        Align(
                                            alignment: Alignment.centerLeft,
                                            child: VbButton(
                                                label: 'Añadir modelo',
                                                density: VbDensity.touch,
                                                icon: Icons.add,
                                                onPressed: () =>
                                                    _showModelDialog(
                                                        brand.id!))),
                                      ])),
                          ]),
                        );
                      });
                })),
      ]),
    );
  }

  /// Un modelo del taller y las versiones de fábrica que se conocen de él: al lado
  /// del nombre, o debajo donde no caben.
  Widget _modelRow(
          BikeBrand brand, BikeModel model, List<BikeCatalogEntry> sheets) =>
      Row(children: [
        Expanded(
          child: Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                    style: TextButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        visualDensity: VisualDensity.standard,
                        minimumSize: const Size(48, 48)),
                    onPressed: () => _showModelDialog(brand.id!, model: model),
                    child: Text(
                        '${model.displayName}${model.isActive ? "" : " · Inactivo"}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis)),
                if (sheets.isNotEmpty) _versions(sheets, model: model.name),
              ]),
        ),
        VbButton(
            label: 'Imágenes',
            icon: Icons.photo_outlined,
            semanticLabel: 'Imágenes de ${brand.name} ${model.name}',
            density: VbDensity.touch,
            variant: VbButtonVariant.secondary,
            onPressed:
                model.id == null ? null : () => _openImages(brand, model)),
      ]);

  Future<void> _openImages(BikeBrand brand, BikeModel model) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => BikeModelImageEditor(model: model, brand: brand.name),
    );
    if (mounted && saved == true) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Imagen guardada')));
    }
  }
}
// ============================================================
// BRAND DIALOG
// ============================================================

class _BrandDialog extends StatefulWidget {
  final BikeBrand? brand;

  const _BrandDialog({this.brand});

  @override
  State<_BrandDialog> createState() => _BrandDialogState();
}

class _BrandDialogState extends State<_BrandDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _countryController;
  late TextEditingController _websiteController;
  late TextEditingController _descriptionController;
  bool _isActive = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.brand?.name);
    _countryController = TextEditingController(text: widget.brand?.country);
    _websiteController = TextEditingController(text: widget.brand?.website);
    _descriptionController =
        TextEditingController(text: widget.brand?.description);
    _isActive = widget.brand?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _countryController.dispose();
    _websiteController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final service = context.read<BikeshopService>();
      final tenantService = context.read<TenantService>();
      final tenantId = await tenantService.getTenantId();

      if (tenantId == null) {
        throw Exception('No se pudo obtener el tenant ID');
      }

      final brand = BikeBrand(
        id: widget.brand?.id,
        tenantId: tenantId,
        name: _nameController.text.trim(),
        country: _countryController.text.trim().isEmpty
            ? null
            : _countryController.text.trim(),
        website: _websiteController.text.trim().isEmpty
            ? null
            : _websiteController.text.trim(),
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        isActive: _isActive,
      );

      BikeBrand savedBrand;
      if (widget.brand == null) {
        savedBrand = await service.createBikeBrand(brand);
      } else {
        savedBrand = await service.updateBikeBrand(brand);
      }

      if (mounted) {
        Navigator.of(context).pop(savedBrand);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo: ${errorWords(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar eliminación'),
        content: Text(
            '¿Está seguro que desea eliminar la marca "${_nameController.text}"?\n\nEsto también eliminará todos sus modelos asociados.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (mounted && confirm == true && widget.brand?.id != null) {
      setState(() => _isSaving = true);

      try {
        final service = context.read<BikeshopService>();
        await service.deleteBikeBrand(widget.brand!.id!);

        if (mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Marca eliminada exitosamente'),
              backgroundColor: Theme.of(context).colorScheme.inverseSurface,
            ),
          );
        }
      } catch (e) {
        if (!mounted) return;
        setState(() => _isSaving = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error al eliminar: ${errorWords(e)}'),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.brand != null;

    return AlertDialog(
      title: Text(isEditing ? 'Editar Marca' : 'Nueva Marca'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Nombre *',
                  hintText: 'Trek, Giant, Specialized...',
                  prefixIcon: Icon(Icons.branding_watermark),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'El nombre es requerido';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _countryController,
                decoration: const InputDecoration(
                  labelText: 'País',
                  hintText: 'EE.UU., Italia, Alemania...',
                  prefixIcon: Icon(Icons.flag),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _websiteController,
                decoration: const InputDecoration(
                  labelText: 'Sitio Web',
                  hintText: 'https://...',
                  prefixIcon: Icon(Icons.link),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _descriptionController,
                decoration: const InputDecoration(
                  labelText: 'Descripción',
                  prefixIcon: Icon(Icons.description),
                ),
                maxLines: 3,
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                title: const Text('Activo'),
                value: _isActive,
                onChanged: (value) => setState(() => _isActive = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (isEditing)
          TextButton(
            onPressed: _isSaving ? null : _delete,
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Eliminar'),
          ),
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(isEditing ? 'Guardar' : 'Crear'),
        ),
      ],
    );
  }
}

// ============================================================
// MODEL DIALOG
// ============================================================

class _ModelDialog extends StatefulWidget {
  final String brandId;
  final BikeModel? model;

  const _ModelDialog({required this.brandId, this.model});

  @override
  State<_ModelDialog> createState() => _ModelDialogState();
}

class _ModelDialogState extends State<_ModelDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _yearController;
  late TextEditingController _descriptionController;
  bool _isActive = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.model?.name);
    _yearController =
        TextEditingController(text: widget.model?.year?.toString());
    _descriptionController =
        TextEditingController(text: widget.model?.description);
    _isActive = widget.model?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _yearController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      final service = context.read<BikeshopService>();
      final tenantService = context.read<TenantService>();
      final tenantId = await tenantService.getTenantId();

      if (tenantId == null) {
        throw Exception('No se pudo obtener el tenant ID');
      }

      final model = BikeModel(
        id: widget.model?.id,
        tenantId: tenantId,
        brandId: widget.brandId,
        name: _nameController.text.trim(),
        year: int.tryParse(_yearController.text.trim()),
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        isActive: _isActive,
      );

      BikeModel savedModel;
      if (widget.model == null) {
        savedModel = await service.createBikeModel(model);
      } else {
        savedModel = await service.updateBikeModel(model);
      }

      if (mounted) {
        Navigator.of(context).pop(savedModel);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo: ${errorWords(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar eliminación'),
        content: Text(
            '¿Está seguro que desea eliminar el modelo "${_nameController.text}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (mounted && confirm == true && widget.model?.id != null) {
      setState(() => _isSaving = true);

      try {
        final service = context.read<BikeshopService>();
        await service.deleteBikeModel(widget.model!.id!);

        if (mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Modelo eliminado exitosamente'),
              backgroundColor: Theme.of(context).colorScheme.inverseSurface,
            ),
          );
        }
      } catch (e) {
        if (!mounted) return;
        setState(() => _isSaving = false);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error al eliminar: ${errorWords(e)}'),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.model != null;

    return AlertDialog(
      title: Text(isEditing ? 'Editar Modelo' : 'Nuevo Modelo'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Nombre *',
                  hintText: 'Marlin, Domane, Stumpjumper...',
                  prefixIcon: Icon(Icons.bike_scooter),
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'El nombre es requerido';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _yearController,
                decoration: const InputDecoration(
                  labelText: 'Año',
                  hintText: '2024',
                  prefixIcon: Icon(Icons.calendar_today),
                ),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _descriptionController,
                decoration: const InputDecoration(
                  labelText: 'Descripción',
                  prefixIcon: Icon(Icons.description),
                ),
                maxLines: 3,
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                title: const Text('Activo'),
                value: _isActive,
                onChanged: (value) => setState(() => _isActive = value),
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (isEditing)
          TextButton(
            onPressed: _isSaving ? null : _delete,
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Eliminar'),
          ),
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        ElevatedButton(
          onPressed: _isSaving ? null : _save,
          child: _isSaving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(isEditing ? 'Guardar' : 'Crear'),
        ),
      ],
    );
  }
}
