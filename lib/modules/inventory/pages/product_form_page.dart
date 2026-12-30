import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:vinabike_public_core/public_store/models/public_size_guide.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

import '../../../shared/access/erp_access.dart';
import '../../../shared/constants/storage_constants.dart';
import '../../../shared/models/product_tax_treatment.dart';
import '../../../shared/models/stock_adjustment_origin.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../../shared/services/image_service.dart';
import '../../../shared/services/inventory_service.dart' as shared_inventory;
import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/services/authority_scoped_cache.dart';
import '../../../shared/services/error_reporting_service.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/utils/gtin_utils.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/branded_loading.dart';
import '../../../shared/widgets/erp_frame.dart';
import '../../../shared/models/supplier.dart';
import '../../../public_store/models/public_commerce_product_projection.dart';
import '../../../public_store/models/public_product_seo_copy.dart';
import '../../purchases/services/purchase_service.dart';
import '../../crm/widgets/customer_picker.dart';
import '../../crm/models/crm_models.dart' as crm;
import '../../website/models/website_seo_settings_aliases.dart';
import '../../website/services/website_service.dart';
import '../../website/catalog/catalog_hide_band.dart';
import '../../website/catalog/catalog_web_models.dart'
    show CatalogHiddenReason, CatalogSimilarItem;
import '../../website/catalog/catalog_web_service.dart';
import '../models/category_models.dart' as category_models;
import '../models/brand_models.dart';
import '../models/inventory_models.dart';
import '../models/product_removal.dart';
import '../../../shared/models/product.dart' show PurchaseTreatment, SetType;
import '../services/category_service.dart';
import '../services/product_merge_service.dart';
import '../services/brand_service.dart';
import '../services/inventory_service.dart' as inventory_services;
import '../services/product_code_scan_reader.dart';
import '../services/product_image_fingerprint_service.dart';
import '../services/product_on_order_terms_service.dart';
import '../services/product_sheet_service.dart';
import '../widgets/set_configuration_widget.dart';
import '../widgets/product_set_conversion_panel.dart';
import '../widgets/product_store_state.dart';
import '../models/product_set_conversion.dart';
import 'product_set_conversion_page.dart';
import '../widgets/product_sku_field_row.dart';
import '../widgets/product_on_order_terms_editor.dart';
import '../models/product_model_draft.dart';
import '../models/product_size_guide.dart';
import '../widgets/product_model_section.dart';
import '../utils/product_spec_inference_utils.dart';
import '../utils/product_store_page.dart';
import '../../../shared/services/barcode_scanner_service.dart';
import '../services/spec_engine_service.dart';
import '../models/product_spec_contract.dart';
import '../models/product_spec_proposal.dart';
import '../models/product_spec_rows.dart';
import '../models/product_spec_number.dart';
import '../models/product_spec_member_draft.dart';
import '../models/product_spec_member_profile.dart';
import '../models/product_spec_value_origin.dart';
import '../widgets/product_spec_rows_field.dart';
import '../widgets/product_spec_member_editor.dart';
import '../utils/spec_rule_evaluator.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../../../shared/widgets/vb_form_section.dart';
import '../../../shared/widgets/vb_searchable_select.dart';
import '../../../shared/widgets/vb_short_select.dart';
import '../widgets/product_spec_boolean_field.dart';
import '../widgets/product_sheet_reading_bar.dart';
import '../widgets/product_spec_field_row.dart';
import '../widgets/hub_measure_guide.dart';
import '../services/whatsapp_catalog_sync_service.dart';
import '../../ai_assistant/services/ai_service.dart';
import '../../bikeshop/config/brake_canonical_data.dart';
import '../../bikeshop/config/drivetrain_canonical_data.dart';
import '../../bikeshop/models/bikeshop_models.dart';
import '../../bikeshop/services/service_wizard_service.dart';
import '../../bikeshop/widgets/service_wizard_dialog.dart';
import '../../../shared/widgets/form_draft_scope.dart';

enum ProductFormSection { general, website, sheet }

/// What the delete dialog asked for; the removal runs after it closes.
enum _ProductRemovalChoice { productOnly, withComponents }

class ProductFormPage extends StatefulWidget {
  final String? productId;
  final bool showInDialog; // Without the ERP frame when true
  final ProductType initialProductType;
  final bool lockProductType;
  final ProductFormSection initialSection;
  final List<ProductSpecProposal> specProposals;

  /// Seed for a product created from another document — a purchase line that
  /// only carries text. Ignored when [productId] is set.
  final String? initialName;
  final String? initialSku;
  final String? initialSupplierCode;
  final double? initialCost;
  final String? initialSupplierId;

  /// La foto de la publicación en que se compró.
  final String? initialImageUrl;

  /// La marca con la que nace un producto nuevo: «Nuevo producto» desde la
  /// página de una marca (2026-11-15) lo crea ya con ella.
  final String? initialBrandId;

  /// Receives the saved product before the form closes, so a host that
  /// created it can link its own line without re-reading the catalog.
  final ValueChanged<Product>? onSaved;

  const ProductFormPage({
    super.key,
    this.productId,
    this.showInDialog = false,
    this.initialProductType = ProductType.product,
    this.lockProductType = false,
    this.initialSection = ProductFormSection.general,
    this.specProposals = const [],
    this.initialName,
    this.initialSku,
    this.initialSupplierCode,
    this.initialCost,
    this.initialSupplierId,
    this.initialImageUrl,
    this.initialBrandId,
    this.onSaved,
  });

  @override
  State<ProductFormPage> createState() => _ProductFormPageState();
}

class _RestoreProductConversionOptions {
  const _RestoreProductConversionOptions({
    required this.reason,
    required this.restoreInventory,
  });

  final String reason;
  final bool restoreInventory;
}

class _StockAdjustmentReasonOption {
  const _StockAdjustmentReasonOption({
    required this.key,
    required this.label,
    required this.description,
  });

  final String key;
  final String label;
  final String description;
}

class _StockAdjustmentDialogResult {
  const _StockAdjustmentDialogResult({
    required this.quantity,
    required this.type,
    required this.reasonType,
    required this.note,
    required this.effectiveAt,
  });

  final int quantity;
  final String type;
  final String reasonType;
  final String note;
  final DateTime effectiveAt;
}

class _ServiceWorkflowProfile {
  const _ServiceWorkflowProfile({
    required this.id,
    required this.key,
    required this.name,
    required this.serviceFamily,
    this.description,
    this.customerSummaryTemplate,
    this.mechanicSummaryTemplate,
    this.targetFamily,
    this.targetPositionMode,
  });

  final String id;
  final String key;
  final String name;
  final String serviceFamily;
  final String? description;
  final String? customerSummaryTemplate;
  final String? mechanicSummaryTemplate;
  final String? targetFamily;
  final String? targetPositionMode;
}

class _ServiceWizardPreviewConfig {
  const _ServiceWizardPreviewConfig({
    required this.profile,
    required this.initialAnswers,
    required this.hiddenQuestionKeys,
    required this.helperText,
    this.contextSummary,
    this.questionOverrides = const <String, ServiceWizardQuestionOverride>{},
    this.diagnosisLinkedQuestionKeys = const <String>{},
  });

  final ServiceWizardProfile profile;
  final Map<String, dynamic> initialAnswers;
  final Set<String> hiddenQuestionKeys;
  final String? helperText;
  final ServiceWizardContextSummary? contextSummary;
  final Map<String, ServiceWizardQuestionOverride> questionOverrides;
  final Set<String> diagnosisLinkedQuestionKeys;
}

enum _ServiceWizardBackboneBucket {
  upstreamTruth,
  diagnosisTruth,
  targetExecution,
  reviewNeeded,
}

class _ServiceWizardQuestionSemantics {
  const _ServiceWizardQuestionSemantics({
    required this.bucket,
    required this.summary,
    required this.detail,
  });

  final _ServiceWizardBackboneBucket bucket;
  final String summary;
  final String detail;
}

class _SpecInferenceResolution {
  const _SpecInferenceResolution({
    required this.values,
    required this.manualKeys,
    required this.autoDerivedValues,
    required this.guidanceByField,
  });

  final Map<String, dynamic> values;
  final Set<String> manualKeys;
  final Map<String, dynamic> autoDerivedValues;
  final Map<String, String> guidanceByField;
}

final List<ServiceQuestionOption> _serviceWizardPreviewBrakeSymptomOptions =
    kBrakeSymptomLabels.entries
        .map(
          (entry) => ServiceQuestionOption(
            value: entry.key,
            label: entry.value,
          ),
        )
        .toList(growable: false);

const List<_StockAdjustmentReasonOption> _stockAdjustmentReasonOptions = [
  _StockAdjustmentReasonOption(
    key: 'count',
    label: 'Reconteo / reevaluación',
    description: 'Regulariza diferencias detectadas al contar o revisar stock.',
  ),
  _StockAdjustmentReasonOption(
    key: 'loss',
    label: 'Merma',
    description: 'Baja por merma, vencimiento o deterioro no recuperable.',
  ),
  _StockAdjustmentReasonOption(
    key: 'damage',
    label: 'Daño',
    description: 'Baja por producto roto, defectuoso o inutilizable.',
  ),
  _StockAdjustmentReasonOption(
    key: 'theft',
    label: 'Robo / extravío',
    description: 'Baja por robo, pérdida o faltante no localizado.',
  ),
  _StockAdjustmentReasonOption(
    key: 'internal_use',
    label: 'Uso interno / taller',
    description: 'Consumo interno de inventario para operaciones del taller.',
  ),
  _StockAdjustmentReasonOption(
    key: 'found',
    label: 'Hallazgo / recuperación',
    description: 'Alta por unidades recuperadas o detectadas físicamente.',
  ),
  _StockAdjustmentReasonOption(
    key: 'manual',
    label: 'Otro ajuste manual',
    description: 'Uso excepcional cuando ninguna razón estructurada aplica.',
  ),
];

class _ProductFormPageState extends State<ProductFormPage>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();

  late inventory_services.InventoryService _inventoryService;
  late CategoryService _categoryService;
  late PurchaseService _purchaseService;
  late BrandService _brandService;
  late BarcodeScannerService _barcodeScannerService;

  final _nameController = TextEditingController();
  final _skuController = TextEditingController();
  final _supplierCodeController = TextEditingController();
  final _barcodeController = TextEditingController();
  final _gtinController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _websiteDescriptionController = TextEditingController();
  final _websiteNameController = TextEditingController();
  final _websitePriceController = TextEditingController();
  final _websiteSeoTitleController = TextEditingController();
  final _websiteSeoDescriptionController = TextEditingController();
  final _websiteSearchTermsController = TextEditingController();
  final _websiteMerchantTitleController = TextEditingController();
  final _websiteMerchantDescriptionController = TextEditingController();
  final _websiteMerchantBrandController = TextEditingController();
  final _websiteMerchantGtinController = TextEditingController();
  final _websiteMerchantMpnController = TextEditingController();
  final _websiteGoogleProductCategoryController = TextEditingController();
  final _whatsappCatalogTitleController = TextEditingController();
  final _whatsappCatalogDescriptionController = TextEditingController();
  final _whatsappCatalogPriceController = TextEditingController();
  final _brandController = TextEditingController();
  final _modelController = TextEditingController();
  final _specManufacturerSkuController = TextEditingController();
  final _priceController = TextEditingController();
  final _costController = TextEditingController();

  /// El producto ya tiene tarjeta de existencias: su costo es el promedio
  /// ponderado que lleva la base y aquí sólo se lee (20261212000000).
  bool _costFollowsLedger = false;
  final _inventoryQtyController = TextEditingController();
  final _minStockController = TextEditingController();

  // «Cuando no hay stock» (ProductOnOrderTermsEditor): lo guardado y lo que
  // se edita; se guarda con el producto. Las marcas que se cotizan sin stock
  // dicen qué decide «Según la marca».
  late final _onOrderService = ProductOnOrderTermsService();
  ProductOnOrderTerms _onOrderSaved = ProductOnOrderTerms.off;
  SoldOutOffer _soldOutOffer = SoldOutOffer.byBrand;
  Set<String> _soldOutBrandIds = const {};
  String? _onOrderSupplierId;
  final _onOrderMinController = TextEditingController(text: '3');
  final _onOrderMaxController = TextEditingController(text: '5');
  String? _onOrderLoadError;

  String? _selectedCategoryId;
  String? _selectedSupplierId;
  List<category_models.Category> _categories = [];
  List<Supplier> _suppliers = [];
  List<ProductBrand> _brands = [];
  bool _isLoadingBrands = false;
  String? _selectedBrandId;
  ProductBrand? _selectedBrand;
  bool _isActive = true;
  bool _isPublished = false;
  bool _isGoogleMerchant = false;
  bool _isWhatsappCatalog = false;
  bool _storeSettingsLoading = false;
  bool _storeSettingsUnread = false;
  // A new product starts as 19 %, what the base gives one saved without a
  // choice (20261030190000); an existing one shows what it stores.
  ProductTaxTreatment? _selectedTaxTreatment = ProductTaxTreatment.taxable19;
  double? _unrecognizedStoredTaxRate;
  bool _showTaxTreatmentError = false;
  ProductType _selectedProductType = ProductType.product;
  PurchaseTreatment _selectedPurchaseTreatment = PurchaseTreatment.inventory;

  // SET CONFIGURATION STATE
  bool _isSet = false;
  SetType? _setType;
  List<SetComponentDraft> _setComponents = [];
  int? _fullSetsAvailable;
  String _productSetSaveOperationKey =
      'product-set-form-${DateTime.now().microsecondsSinceEpoch}';

  String? _imageUrl;
  String? _imageUrlOptimized; // Optimized WebP version for fast web loading
  String? _websiteImageUrl;
  String? _websiteImageUrlOptimized;
  // --- ARCHITECTURAL FIX ---
  // Do not store XFile in state. Store only pure, platform-agnostic data.
  Uint8List? _selectedImageBytes;
  String? _selectedImageName;
  Uint8List? _selectedWebsiteImageBytes;
  String? _selectedWebsiteImageName;
  final List<String> _additionalImages = [];
  final List<String> _websiteAdditionalImages = [];
  int _websiteSubTabIndex = 0;
  bool _isUploadingGalleryImage = false;
  bool _isUploadingWebsiteGalleryImage = false;
  bool _isLoadingGoogleDiagnostics = false;
  bool _isGeneratingWhatsappDescription = false;
  bool _isRefreshingWhatsappStatus = false;
  String? _whatsappStatusOverride;
  String? _whatsappReviewOverride;
  Map<String, dynamic>? _googleDiagnostics;
  String? _googleDiagnosticsError;
  int _googleDiagnosticsRequestId = 0;

  bool _isLoading = false;
  bool _isSaving = false;
  bool _isApplyingStockAdjustment = false;

  /// «Publicado en la tienda online» turned off on a product with stock:
  /// the row asks why before it goes off (approved 2026-12-11).
  bool _askingWebHide = false;

  /// The reason picked there; noted right after the save hides it.
  CatalogHiddenReason? _pendingWebHiddenReason;
  bool _isGeneratingSku = false;
  String _aliExpressSkuReservationOperationKey =
      'product-form-${DateTime.now().microsecondsSinceEpoch}';
  bool _isLoadingConversionStatus = false;
  bool _isRestoringConversion = false;
  Product? _existingProduct;
  Map<String, dynamic>? _conversionStatus;

  // Debug error tracking
  String? _lastError;
  String? _lastStackTrace;

  StreamSubscription? _scanSubscription;

  // La pistola de códigos (USB o Bluetooth) que teclea en esta ficha.
  late final _codeScans = ProductCodeScanReader(_handleBarcodeScan);

  // ── Ficha Técnica (Spec Engine) ──────────────────────────────────────────
  SpecTemplate? _specTemplate;
  Map<String, String>? _specFamilyLabelsState;
  Map<String, String> get _specFamilyLabels =>
      _specFamilyLabelsState ?? const {};
  Map<String, dynamic> _specValues = {};
  bool _isLoadingSpecs = false;
  String? _specLoadError;
  int _specLoadEpoch = 0;
  int _specDisplayGeneration = 0;
  ErpAuthorityScopeKey? _specAuthority;
  int _specRevision = 0;
  ProductSpecMemberDrafts? _specMemberDrafts;
  List<ProductSpecMemberCollection>? _specMemberCollectionsState;
  List<ProductSpecMemberCollection> get _specMemberCollections =>
      _specMemberCollectionsState ?? const [];
  set _specMemberCollections(List<ProductSpecMemberCollection> value) =>
      _specMemberCollectionsState = value;
  String? _loadedSpecDraftKey;
  // Older open editors survive hot reload without running field initializers.
  List<Map<String, dynamic>>? _unassignedSpecFactsState;
  List<Map<String, dynamic>> get _unassignedSpecFacts =>
      _unassignedSpecFactsState ?? const [];
  set _unassignedSpecFacts(List<Map<String, dynamic>> value) =>
      _unassignedSpecFactsState = value;

  /// Para qué estatura es esta talla, de la guía de «Modelo y variantes»
  /// (20261215201743): es un dato de esta ficha que se escribe allá, una vez
  /// para todos sus colores.
  PublicSizeFit? _sizeGuideFit;
  static const _sizeGuideSpecKeys = {
    'rider_height_min_cm',
    'rider_height_max_cm',
  };
  String? _specBindingSource;
  ProductSpecReference? _specReference;
  List<ProductSpecReference> _specReferences = [];
  final Map<String, _SpecInferenceResolution> _specDrafts = {};
  final Map<String, ProductSpecReference?> _specDraftReferences = {};
  String _productSpecOperationKey =
      'product-spec-${DateTime.now().microsecondsSinceEpoch}';
  final Set<String> _manualSpecOverrideKeys = <String>{};
  final Map<String, dynamic> _autoDerivedSpecValues = <String, dynamic>{};
  Map<String, String> _specFieldGuidance = const <String, String>{};

  /// Hub sheet only: the field the operator is on (focus or tap) and the one
  /// under the pointer. The measure guide lights the hovered one first, then
  /// the focused one, so it answers «this one?» before «where was I?».
  final ValueNotifier<String?> _hubGuideFocusKey = ValueNotifier<String?>(null);
  final ValueNotifier<String?> _hubGuideHoverKey = ValueNotifier<String?>(null);
  final Map<String, GlobalKey> _specFieldAnchors = <String, GlobalKey>{};
  final Set<String> _openSpecSections = <String>{};
  // Where each stored value came from, and the values as stored: the origin
  // is shown only while the draft still holds that value.
  Map<String, ProductSpecValueOrigin> _specValueOrigins = const {};
  Map<String, dynamic> _specStoredValues = const {};

  List<_ServiceWorkflowProfile> _serviceProfiles = [];
  bool _isLoadingServiceProfiles = false;
  String? _selectedServiceProfileId;
  final Map<String, ServiceWizardProfile> _serviceWizardProfileCache = {};
  ServiceWizardProfile? _selectedServiceWizardProfile;
  bool _isLoadingSelectedServiceWizardProfile = false;

  crm.Customer? _selectedWizardPreviewCustomer;
  List<Bike> _wizardPreviewBikes = [];
  String? get _selectedWizardPreviewCustomerId =>
      _selectedWizardPreviewCustomer?.id;
  String? _selectedWizardPreviewBikeId;
  BikeProfile? _selectedWizardPreviewBikeProfile;
  BikeMemoryLocation _selectedWizardPreviewLocation = BikeMemoryLocation.none;
  ServiceWizardResult? _lastServiceWizardPreviewResult;
  bool _isLoadingWizardPreviewBikes = false;
  bool _isLoadingWizardPreviewBikeProfile = false;

  late TabController _tabController;
  final Set<TabController> _retiredTabControllers = <TabController>{};
  int _prevTabIndex = 0;

  @override
  void initState() {
    super.initState();
    _selectedProductType = widget.initialProductType;
    if (_selectedProductType == ProductType.service) {
      _selectedPurchaseTreatment = PurchaseTreatment.inventory;
      _isGoogleMerchant = false;
      _isWhatsappCatalog = false;
    }
    _createTabController(
      initialIndex: widget.initialSection.index,
    );
    _inventoryService = Provider.of<inventory_services.InventoryService>(
        context,
        listen: false);
    _categoryService = Provider.of<CategoryService>(context, listen: false);
    _purchaseService = Provider.of<PurchaseService>(context, listen: false);
    _brandService = Provider.of<BrandService>(context, listen: false);
    _barcodeScannerService = context.read<BarcodeScannerService>();

    _inventoryQtyController.text = '0';
    _minStockController.text = '1';

    _bindSpecIdentityListeners();
    _priceController.addListener(_onPricingChanged);
    _costController.addListener(_onPricingChanged);
    if (widget.productId == null) _applySeed();

    _loadBrands();
    _loadCategories();
    _loadSuppliers();
    unawaited(_loadSoldOutBrands());
    unawaited(_loadServiceBackboneData());
    unawaited(_ensureStoreSettings());

    if (widget.productId != null) {
      _loadProduct();
    } else if (_selectedProductType == ProductType.service) {
      unawaited(_generateSku(autoTriggered: true));
      unawaited(_ensureServiceWizardPreviewSeedData());
    }

    // Remote scans arrive via the unified barcode stream.
    _scanSubscription = _barcodeScannerService.barcodeStream.listen((barcode) {
      if (mounted && ModalRoute.of(context)!.isCurrent) {
        _handleBarcodeScan(barcode);
      }
    });

    // La pistola llena el código también con el cursor en un campo: el lector
    // distingue el código de lo que una persona teclea.
    HardwareKeyboard.instance.addHandler(_hardwareKeyHandler);
  }

  void _bindSpecIdentityListeners() {
    for (final controller in [
      _brandController,
      _modelController,
      _specManufacturerSkuController
    ]) {
      controller.removeListener(_onSpecIdentityChanged);
      controller.addListener(_onSpecIdentityChanged);
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    // A preserved editor predating this contract did not register these
    // listeners in initState. Rebind without restarting or discarding its draft.
    _bindSpecIdentityListeners();
  }

  /// Si el producto tiene movimientos, su costo lo calcula la tarjeta: el
  /// campo muestra el promedio y no se escribe.
  Future<void> _loadCostLedgerState(Product product) async {
    final id = product.id;
    if (id == null || id.isEmpty || !product.tracksInventory || product.isSet) {
      return;
    }
    try {
      final card = await ProductMergeService().loadCostCard(id);
      if (!mounted || !card.hasHistory || card.averageCost == null) return;
      setState(() {
        _costFollowsLedger = true;
        _costController.text = card.averageCost!.toStringAsFixed(0);
      });
    } catch (_) {
      // Sin tarjeta legible, el campo queda como estaba.
    }
  }

  @override
  void dispose() {
    _specLoadEpoch++;
    _hubGuideFocusKey.dispose();
    _hubGuideHoverKey.dispose();
    _tabController.removeListener(_handleTabControllerChanged);
    _tabController.dispose();
    for (final controller in _retiredTabControllers.toList()) {
      controller.dispose();
    }
    _retiredTabControllers.clear();
    _scanSubscription?.cancel();
    HardwareKeyboard.instance.removeHandler(_hardwareKeyHandler);
    _codeScans.dispose();
    _nameController.dispose();
    _skuController.dispose();
    _supplierCodeController.dispose();
    _barcodeController.dispose();
    _gtinController.dispose();
    _descriptionController.dispose();
    _websiteDescriptionController.dispose();
    _websiteNameController.dispose();
    _websitePriceController.dispose();
    _websiteSeoTitleController.dispose();
    _websiteSeoDescriptionController.dispose();
    _websiteSearchTermsController.dispose();
    _websiteMerchantTitleController.dispose();
    _websiteMerchantDescriptionController.dispose();
    _websiteMerchantBrandController.dispose();
    _websiteMerchantGtinController.dispose();
    _websiteMerchantMpnController.dispose();
    _websiteGoogleProductCategoryController.dispose();
    _whatsappCatalogTitleController.dispose();
    _whatsappCatalogDescriptionController.dispose();
    _whatsappCatalogPriceController.dispose();
    _brandController.dispose();
    _modelController.dispose();
    _specManufacturerSkuController.dispose();
    _priceController
      ..removeListener(_onPricingChanged)
      ..dispose();
    _costController
      ..removeListener(_onPricingChanged)
      ..dispose();
    _inventoryQtyController.dispose();
    _minStockController.dispose();
    _onOrderMinController.dispose();
    _onOrderMaxController.dispose();
    super.dispose();
  }

  int get _tabCount => _isServiceForm ? 4 : 3;

  void _createTabController({int initialIndex = 0}) {
    _tabController = TabController(
      length: _tabCount,
      vsync: this,
      initialIndex: initialIndex,
    );
    _prevTabIndex = initialIndex;
    _tabController.addListener(_handleTabControllerChanged);
  }

  void _handleTabControllerChanged() {
    if (_tabController.indexIsChanging) {
      return;
    }

    if (mounted) {
      setState(() => _prevTabIndex = _tabController.index);
    }

    if (_isServiceForm && _tabController.index == 3) {
      unawaited(_ensureServiceWizardPreviewSeedData());
    }
  }

  void _disposeRetiredTabController(TabController controller) {
    if (!_retiredTabControllers.remove(controller)) {
      return;
    }
    controller.dispose();
  }

  void _scheduleRetiredTabControllerDisposal(TabController controller) {
    _retiredTabControllers.add(controller);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _disposeRetiredTabController(controller);
    });
  }

  void _syncTabControllerForCurrentMode() {
    final desiredLength = _tabCount;
    final previousController = _tabController;
    if (previousController.length == desiredLength) {
      return;
    }

    final currentIndex = previousController.index;
    final safeIndex =
        currentIndex >= desiredLength ? desiredLength - 1 : currentIndex;

    previousController.removeListener(_handleTabControllerChanged);

    final nextController = TabController(
      length: desiredLength,
      vsync: this,
      initialIndex: safeIndex,
    );
    nextController.addListener(_handleTabControllerChanged);

    setState(() {
      _tabController = nextController;
      _prevTabIndex = safeIndex;
    });

    _scheduleRetiredTabControllerDisposal(previousController);
  }

  bool _hardwareKeyHandler(KeyEvent event) {
    if (!mounted) return false;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    _codeScans.handle(event);
    return false;
  }

  void _handleBarcodeScan(String barcode) {
    setState(() {
      if (_skuController.text.trim().isEmpty) {
        _skuController.text = barcode;
      }
      _barcodeController.text = barcode;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('✅ Código escaneado: $barcode'),
        backgroundColor: Colors.green,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  void _onPricingChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadCategories() async {
    try {
      final categories = await _categoryService.getCategories(activeOnly: true);
      if (mounted) {
        setState(() {
          _categories = categories;

          if (_selectedProductType == ProductType.service &&
              widget.productId == null &&
              (_selectedCategoryId == null || _selectedCategoryId!.isEmpty)) {
            for (final category in _categories) {
              final name = category.name.trim().toLowerCase();
              if (name == 'servicio' || name == 'servicios') {
                final id = category.id;
                if (id != null && id.isNotEmpty) {
                  _selectedCategoryId = id;
                  break;
                }
              }
            }
          }

          // Validate that selected category exists in loaded categories
          if (_selectedCategoryId != null) {
            final categoryExists =
                _categories.any((c) => c.id == _selectedCategoryId);
            if (!categoryExists) {
              // Category doesn't exist, reset to first available or null
              _selectedCategoryId =
                  _categories.isNotEmpty ? _categories.first.id : null;
              if (kDebugMode) {
                print(
                    'Warning: Product category not found, reset to: ${_categories.firstOrNull?.fullPath}');
              }
            }
          }
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error cargando categorías: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _showCategorySearchDialog(BuildContext context) async {
    final result = await showDialog<category_models.Category>(
      context: context,
      builder: (context) => _CategorySearchDialog(categories: _categories),
    );

    if (result != null) {
      final categoryId = result.id;
      if (categoryId == null || categoryId.isEmpty) {
        return;
      }
      final categoryChanged = _selectedCategoryId != categoryId;
      setState(() => _selectedCategoryId = categoryId);
      if (categoryChanged && !_isServiceForm) {
        unawaited(
          _loadSpecTemplate(categoryId, productId: _existingProduct?.id),
        );
      }
    }
  }

  /// A product created from a purchase line starts with what the line already
  /// knows. The supplier is seeded only when the service has it cached: the
  /// dropdown fixes its value on first build, so a supplier that arrived
  /// later would be saved without ever being shown.
  void _applySeed() {
    final name = widget.initialName?.trim() ?? '';
    if (name.isNotEmpty) _nameController.text = name;
    final sku = widget.initialSku?.trim() ?? '';
    if (sku.isNotEmpty) _skuController.text = sku;
    final code = widget.initialSupplierCode?.trim() ?? '';
    if (code.isNotEmpty) _supplierCodeController.text = code;
    final cost = widget.initialCost;
    if (cost != null && cost > 0) {
      _costController.text = cost.toStringAsFixed(0);
    }
    final image = widget.initialImageUrl?.trim() ?? '';
    if (image.isNotEmpty) _imageUrl = image;
    // La marca se resuelve por id cuando `_loadBrands` termina, que corre
    // justo después de la semilla.
    final brandId = widget.initialBrandId?.trim() ?? '';
    if (brandId.isNotEmpty) _selectedBrandId = brandId;
    final supplierId = widget.initialSupplierId?.trim() ?? '';
    if (supplierId.isEmpty) return;
    final cached = _purchaseService.cachedSuppliers
        .where((supplier) => supplier.isActive)
        .toList(growable: false);
    if (cached.any((supplier) => supplier.id == supplierId)) {
      _suppliers = cached;
      _selectedSupplierId = supplierId;
    }
  }

  Future<void> _loadSuppliers() async {
    try {
      final suppliers = await _purchaseService.getSuppliers(activeOnly: true);
      if (mounted) {
        setState(() => _suppliers = suppliers);
        unawaited(_maybeAutoGenerateSupplierSku());
      }
    } catch (e) {
      // Suppliers are optional, silently fail
      if (!mounted) return;
    }
  }

  Supplier? get _selectedSupplier {
    final selectedSupplierId = _selectedSupplierId;
    if (selectedSupplierId == null || selectedSupplierId.isEmpty) {
      return null;
    }

    for (final supplier in _suppliers) {
      if (supplier.id == selectedSupplierId) {
        return supplier;
      }
    }

    return null;
  }

  bool get _usesAliExpressSkuSequence =>
      _inventoryService.isAliExpressSupplierName(_selectedSupplier?.name);

  bool get _isServiceForm => _selectedProductType == ProductType.service;

  _ServiceWorkflowProfile? get _selectedServiceProfile {
    final selectedServiceProfileId = _selectedServiceProfileId;
    if (selectedServiceProfileId == null || selectedServiceProfileId.isEmpty) {
      return null;
    }

    for (final profile in _serviceProfiles) {
      if (profile.id == selectedServiceProfileId) {
        return profile;
      }
    }

    return null;
  }

  String get _selectedServiceProfileLabel {
    final profile = _selectedServiceProfile;
    if (profile == null) {
      return 'Sin perfil estructurado';
    }

    final family =
        _serviceFamilyLabel(profile.targetFamily ?? profile.serviceFamily);
    return '$family · ${profile.name}';
  }

  String get _defaultServiceClientDescription {
    final profile = _selectedServiceProfile;
    if (profile == null) {
      return _nameController.text.trim();
    }

    final summarized = _resolveServiceTemplate(
      profile.customerSummaryTemplate,
      fallback: profile.description ?? profile.name,
    );
    return summarized.isEmpty ? profile.name : summarized;
  }

  String get _defaultServiceMechanicSummary {
    final profile = _selectedServiceProfile;
    if (profile == null) {
      return _nameController.text.trim();
    }

    final summarized = _resolveServiceTemplate(
      profile.mechanicSummaryTemplate,
      fallback: profile.description ?? profile.name,
    );
    return summarized.isEmpty ? profile.name : summarized;
  }

  String get _defaultServiceWebsiteDescription {
    final profile = _selectedServiceProfile;
    final base = _defaultServiceClientDescription;
    if (profile == null) {
      return base;
    }

    final description = profile.description?.trim();
    if (description == null || description.isEmpty) {
      return base;
    }

    return '$base. $description';
  }

  Future<void> _loadBrands() async {
    if (!mounted) return;
    setState(() => _isLoadingBrands = true);
    try {
      final brands = await _brandService.getBrands();
      if (!mounted) return;
      final matched = _matchBrandSelection(brands);
      setState(() {
        _brands = brands;
        _selectedBrand = matched;
        if (matched != null) {
          _selectedBrandId = matched.id;
          _brandController.text = matched.name;
        }
        _isLoadingBrands = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingBrands = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error cargando marcas: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _ensureBrandsLoaded() async {
    if (_brands.isEmpty && !_isLoadingBrands) {
      await _loadBrands();
    }
  }

  ProductBrand? _matchBrandSelection([List<ProductBrand>? source]) {
    final list = source ?? _brands;
    if (_selectedBrandId != null) {
      for (final brand in list) {
        if (brand.id == _selectedBrandId) {
          return brand;
        }
      }
    }

    final text = _brandController.text.trim();
    if (text.isNotEmpty) {
      final needle = text.toLowerCase();
      for (final brand in list) {
        if (brand.name.toLowerCase() == needle) {
          return brand;
        }
      }
    }

    return null;
  }

  void _syncBrandSelection() {
    if (!mounted) return;
    final matched = _matchBrandSelection();
    setState(() {
      _selectedBrand = matched;
      if (matched != null) {
        _selectedBrandId = matched.id;
        _brandController.text = matched.name;
      }
    });
  }

  Future<void> _openBrandPicker() async {
    await _ensureBrandsLoaded();
    if (!mounted) return;

    final searchController = TextEditingController();
    bool includeInactive = false;

    List<ProductBrand> applyFilter() {
      final search = RowSearch(searchController.text);
      final filtered = _brands.where((brand) {
        if (!includeInactive && !brand.isActive) return false;
        return search.matches(
            [brand.name, brand.description, brand.website, brand.country]);
      }).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return filtered;
    }

    var filteredBrands = applyFilter();

    final result = await showModalBottomSheet<dynamic>(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(context).viewInsets.bottom,
            ),
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.85,
              minChildSize: 0.5,
              maxChildSize: 0.95,
              builder: (context, scrollController) {
                return StatefulBuilder(
                  builder: (context, setModalState) {
                    void refresh() {
                      setModalState(() {
                        filteredBrands = applyFilter();
                      });
                    }

                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Selecciona una marca',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                          ),
                          child: TextField(
                            controller: searchController,
                            decoration: const InputDecoration(
                              labelText: 'Buscar marcas...',
                              prefixIcon: Icon(Icons.search),
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) => refresh(),
                          ),
                        ),
                        SwitchListTile.adaptive(
                          title: const Text('Incluir marcas inactivas'),
                          value: includeInactive,
                          onChanged: (value) {
                            includeInactive = value;
                            refresh();
                          },
                        ),
                        ListTile(
                          leading: const Icon(Icons.add_circle_outline),
                          title: const Text('Crear nueva marca'),
                          onTap: () => Navigator.of(context).pop('_create'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.clear),
                          title: const Text('Sin marca'),
                          onTap: () => Navigator.of(context).pop('_clear'),
                        ),
                        const Divider(height: 1),
                        Expanded(
                          child: filteredBrands.isEmpty
                              ? const Center(
                                  child: Text('No se encontraron marcas'),
                                )
                              : ListView.builder(
                                  controller: scrollController,
                                  itemCount: filteredBrands.length,
                                  itemBuilder: (context, index) {
                                    final brand = filteredBrands[index];
                                    final isSelected =
                                        brand.id == _selectedBrandId;
                                    return ListTile(
                                      leading: Icon(
                                        Icons.workspace_premium_outlined,
                                        color: isSelected
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : null,
                                      ),
                                      title: Text(brand.name),
                                      subtitle: Text(
                                        [
                                          if (brand.country != null &&
                                              brand.country!.isNotEmpty)
                                            brand.country!,
                                          if (brand.website != null &&
                                              brand.website!.isNotEmpty)
                                            brand.website!,
                                        ].join(' • '),
                                      ),
                                      trailing: brand.isActive
                                          ? null
                                          : const Chip(
                                              label: Text('Inactiva'),
                                              avatar: Icon(
                                                Icons.pause_circle_outline,
                                                size: 16,
                                              ),
                                            ),
                                      onTap: () =>
                                          Navigator.of(context).pop(brand),
                                    );
                                  },
                                ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        );
      },
    );

    searchController.dispose();

    if (!mounted) return;

    if (result == '_create') {
      await context.push('/inventory/brands/new');
      if (!mounted) return;
      await _loadBrands();
      await _openBrandPicker();
      return;
    }

    if (result == '_clear') {
      setState(() {
        _selectedBrand = null;
        _selectedBrandId = null;
        _brandController.clear();
      });
      _refreshSpecInference();
      return;
    }

    if (result is ProductBrand) {
      setState(() {
        _selectedBrand = result;
        _selectedBrandId = result.id;
        _brandController.text = result.name;
      });
      _refreshSpecInference();
    }
  }

  Future<void> _loadProduct() async {
    setState(() => _isLoading = true);
    try {
      final product = await _inventoryService.getProductById(widget.productId!);
      if (product != null) {
        _existingProduct = product;
        _nameController.text = product.name;
        _skuController.text = product.sku;
        _supplierCodeController.text = product.supplierCode ?? '';
        _barcodeController.text = product.barcode ?? '';
        _gtinController.text = product.gtin ?? '';
        _descriptionController.text = product.description ?? '';
        _websiteDescriptionController.text = product.websiteDescription ?? '';
        _websiteNameController.text = product.websiteName ?? '';
        _websitePriceController.text =
            product.websitePrice?.toStringAsFixed(0) ?? '';
        _websiteSeoTitleController.text = product.websiteSeoTitle ?? '';
        _websiteSeoDescriptionController.text =
            product.websiteSeoDescription ?? '';
        _websiteSearchTermsController.text =
            product.websiteSearchTerms.join('\n');
        _websiteMerchantTitleController.text =
            product.websiteMerchantTitle ?? '';
        _websiteMerchantDescriptionController.text =
            product.websiteMerchantDescription ?? '';
        _websiteMerchantBrandController.text =
            product.websiteMerchantBrand ?? '';
        _websiteMerchantGtinController.text = product.websiteMerchantGtin ?? '';
        _websiteMerchantMpnController.text = product.websiteMerchantMpn ?? '';
        _websiteGoogleProductCategoryController.text =
            product.websiteGoogleProductCategory ?? '';
        _whatsappCatalogTitleController.text =
            product.whatsappCatalogTitle ?? '';
        _whatsappCatalogDescriptionController.text =
            product.whatsappCatalogDescription ?? '';
        _whatsappCatalogPriceController.text =
            product.whatsappCatalogPrice?.toStringAsFixed(0) ?? '';
        _websiteImageUrl = product.websiteImageUrl;
        _websiteImageUrlOptimized = product.websiteImageUrlOptimized;
        _websiteAdditionalImages
          ..clear()
          ..addAll(product.websiteImageUrls);
        _brandController.text = product.brand ?? '';
        _selectedBrandId = product.brandId;
        _modelController.text = product.model ?? '';
        _specManufacturerSkuController.text = product.manufacturerSku ?? '';
        _priceController.text = product.price.toStringAsFixed(0);
        _costController.text = product.cost.toStringAsFixed(0);
        _loadCostLedgerState(product);
        _inventoryQtyController.text = product.inventoryQty.toString();
        _minStockController.text = product.minStockLevel.toString();
        _selectedCategoryId = product.categoryId;
        _selectedSupplierId = product.supplierId;
        _selectedProductType = product.productType;
        _selectedPurchaseTreatment = product.purchaseTreatment;
        _isActive = product.isActive;
        _isPublished = product.isPublished;
        _selectedTaxTreatment =
            productTaxTreatmentFromStoredRate(product.taxRate);
        _unrecognizedStoredTaxRate =
            product.taxRate != null && _selectedTaxTreatment == null
                ? product.taxRate
                : null;
        _showTaxTreatmentError = false;
        _isGoogleMerchant = product.isGoogleMerchant;
        _isWhatsappCatalog = product.isWhatsappCatalog;
        _imageUrl = product.imageUrl;
        _imageUrlOptimized = product.imageUrlOptimized;
        _additionalImages
          ..clear()
          ..addAll(product.additionalImages);
        _syncBrandSelection();

        // Load set configuration
        _isSet = product.isSet;
        _setType = _parseSetType(product.setType);

        // Load existing components if this is a set
        if (_isSet && product.id != null) {
          await _loadSetComponents(product.id!);
        }

        // Load Ficha Técnica spec template and saved values
        if (product.productType != ProductType.service) {
          _loadSpecTemplate(product.categoryId, productId: product.id);
        } else {
          _specTemplate = null;
          _specValues = {};
          _manualSpecOverrideKeys.clear();
          _autoDerivedSpecValues.clear();
          _specFieldGuidance = const <String, String>{};
        }

        unawaited(_loadConversionStatus(product.id));
        unawaited(
          _loadServiceBackboneData(
            productId: product.id,
            tenantId: product.tenantId,
          ),
        );
        _syncTabControllerForCurrentMode();
        unawaited(_refreshGoogleDiagnostics());
        unawaited(_loadOnOrderTerms(product.id));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error cargando producto: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadOnOrderTerms(String? productId) async {
    if (productId == null || productId.isEmpty) return;
    try {
      final terms = await _onOrderService.fetch(productId);
      if (!mounted) return;
      setState(() {
        _onOrderSaved = terms;
        _soldOutOffer = terms.offer;
        _onOrderSupplierId = terms.supplierId;
        _onOrderMinController.text = '${terms.leadDaysMin}';
        _onOrderMaxController.text = '${terms.leadDaysMax}';
        _onOrderLoadError = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _onOrderLoadError = 'No se pudo leer qué hace la '
            'tienda sin stock. Vuelve a abrir la ficha.');
      }
    }
  }

  /// Sin la lista, «Según la marca» dice que la marca no se cotiza: no
  /// bloquea la ficha, que guarda la decisión igual.
  Future<void> _loadSoldOutBrands() async {
    try {
      final ids = await _onOrderService.fetchSoldOutBrandIds();
      if (mounted) setState(() => _soldOutBrandIds = ids);
    } catch (error, stackTrace) {
      ErrorReportingService.report(
        'Error leyendo las marcas que se cotizan sin stock: $error',
        stackTrace,
      );
    }
  }

  /// Lo que quedaría guardado; null si no cambió nada.
  ProductOnOrderTerms? get _onOrderChange {
    if (_onOrderLoadError != null) return null;
    final edited = ProductOnOrderTerms(
      isActive: false,
      leadDaysMin: int.tryParse(_onOrderMinController.text.trim()) ??
          _onOrderSaved.leadDaysMin,
      leadDaysMax: int.tryParse(_onOrderMaxController.text.trim()) ??
          _onOrderSaved.leadDaysMax,
      supplierId: _onOrderSupplierId,
    ).withOffer(_soldOutOffer);
    return ProductOnOrderTerms.changeBetween(_onOrderSaved, edited);
  }

  void _onSpecIdentityChanged() {
    if (mounted && _specTemplate != null) setState(() {});
  }

  void _cacheCurrentSpecDraft() {
    final previousDraftKey = _loadedSpecDraftKey ??
        (_specTemplate == null
            ? null
            : '${_existingProduct?.id ?? 'new'}:${_specTemplate!.id}');
    if (previousDraftKey != null &&
        _specLoadError == null &&
        !_isLoadingSpecs) {
      _specDrafts[previousDraftKey] = _SpecInferenceResolution(
          values: Map.of(_specValues),
          manualKeys: Set.of(_manualSpecOverrideKeys),
          autoDerivedValues: Map.of(_autoDerivedSpecValues),
          guidanceByField: Map.of(_specFieldGuidance));
      _specDraftReferences[previousDraftKey] = _specReference;
    }
  }

  Future<void> _loadSpecTemplate(String? categoryId,
      {String? productId}) async {
    _cacheCurrentSpecDraft();
    final epoch = ++_specLoadEpoch;
    final user = Supabase.instance.client.auth.currentUser?.id;
    if (mounted)
      setState(() {
        _isLoadingSpecs = true;
        _specLoadError = null;
      });
    try {
      final tenant = await TenantService().getTenantId();
      final authority =
          ErpAuthorityScopeKey.from(userId: user, tenantId: tenant);
      if (authority == null ||
          (_specAuthority != null && _specAuthority != authority)) {
        throw const AuthorityScopeChangedException();
      }
      final context = await SpecEngineService.instance
          .getProductMemberEditorContext(
              productId: productId, categoryId: categoryId);
      final template = context.template;
      final snapshot = context.snapshot;
      var familyLabels = const <String, String>{};
      try {
        familyLabels = await SpecEngineService.instance
            .getFamilyLabels(authority.tenantId);
      } catch (_) {
        // Names are presentation metadata. Do not block the technical editor
        // or narrow its permitted families when this optional read fails.
        debugPrint('[Product specs] Family names unavailable for this load.');
      }
      final draftKey =
          '${productId ?? 'new'}:${template?.id ?? 'unmapped:$categoryId'}';
      final references = template == null
          ? <ProductSpecReference>[]
          : (await SpecEngineService.instance
                  .getReferences(template.technicalFamily))
              .map(ProductSpecReference.fromJson)
              .toList(growable: false);
      if (user != Supabase.instance.client.auth.currentUser?.id ||
          tenant != await TenantService().getTenantId()) {
        throw const AuthorityScopeChangedException();
      }
      if (!mounted ||
          epoch != _specLoadEpoch ||
          _selectedCategoryId != categoryId) return;
      final previousMembers = _specMemberDrafts;
      if (previousMembers != null &&
          (previousMembers.source.productId != productId ||
              previousMembers.source.revision != context.members.revision)) {
        throw const FormatException(
            'El producto cambió en otra edición. Tus cambios se conservan; vuelve a abrirlo para cargar la versión guardada.');
      }
      final draft = _specDrafts[draftKey];
      final referenceId = snapshot['reference_id'] as String?;
      final reference = _specDraftReferences.containsKey(draftKey)
          ? _specDraftReferences[draftKey]
          : references.where((r) => r.id == referenceId).firstOrNull;
      if (referenceId != null &&
          draft == null &&
          reference == null &&
          snapshot['template_id'] == template?.id) {
        throw StateError('No se pudo cargar la referencia guardada.');
      }
      _specReference = reference;
      final storedValues =
          Map<String, dynamic>.from(snapshot['values'] as Map? ?? {});
      final activeKeys =
          template?.fields.map((field) => field.definition?.key).toSet() ??
              <String?>{};
      final values = draft?.values ??
          <String, dynamic>{
            for (final entry in storedValues.entries)
              if (activeKeys.contains(entry.key)) entry.key: entry.value,
          };
      final storedAuto = <String, dynamic>{
        for (final key in (snapshot['catalog_keys'] as List? ?? []))
          if (reference?.facts.containsKey(key) == true)
            key as String: values[key],
      };
      final resolution = _resolveSpecInference(
          template: template,
          baseValues: values,
          manualKeys: draft?.manualKeys ?? const {},
          previousAutoValues: draft?.autoDerivedValues ?? storedAuto);
      setState(() {
        _specTemplate = template;
        _specFamilyLabelsState = familyLabels;
        _specAuthority = authority;
        _specDisplayGeneration++;
        _loadedSpecDraftKey = draftKey;
        _specBindingSource = snapshot['binding_source'] as String? ?? 'none';
        _readSpecFactsApart(snapshot);
        _specReferences = references;
        // A reload of an existing draft must not bless a stale revision.
        if (previousMembers == null && draft == null)
          _specRevision = (snapshot['revision'] as num?)?.toInt() ?? 0;
        _specMemberDrafts ??= ProductSpecMemberDrafts(context.members);
        _specMemberCollections = context.members.collections;
        _specValues = resolution.values;
        _specValueOrigins = ProductSpecValueOrigin.fromSnapshot(snapshot);
        _specStoredValues = {
          for (final entry in storedValues.entries)
            if (activeKeys.contains(entry.key)) entry.key: entry.value,
        };
        _manualSpecOverrideKeys
          ..clear()
          ..addAll(resolution.manualKeys);
        _autoDerivedSpecValues
          ..clear()
          ..addAll(resolution.autoDerivedValues);
        _specFieldGuidance = resolution.guidanceByField;
      });
    } on AuthorityScopeChangedException {
      if (mounted && epoch == _specLoadEpoch) {
        _invalidateSpecAuthority();
      }
    } catch (error) {
      if (mounted && epoch == _specLoadEpoch) {
        setState(() => _specLoadError = error is FormatException
            ? error.message
            : 'No se pudo cargar la ficha. Tus respuestas se conservan.');
        debugPrint('[ProductForm] Specification load failed: $error');
      }
    } finally {
      if (mounted && epoch == _specLoadEpoch)
        setState(() => _isLoadingSpecs = false);
    }
  }

  /// La lectura llenó datos con el producto abierto: se ponen los que siguen
  /// vacíos. La versión con que se abrió no se toca: al guardar, la base suma
  /// lo leído y manda lo que escribió la persona (20261223540000).
  Future<void> _takeSheetReading(ProductSheetReading reading) async {
    final productId = _existingProduct?.id;
    final template = _specTemplate;
    if (productId == null || template == null) return;
    if (reading.model case final String model
        when _modelController.text.trim().isEmpty) {
      _modelController.text = model;
    }
    try {
      final read = await _readMemberSpecs(() => SpecEngineService.instance
          .getProductMemberEditorContext(
              productId: productId, categoryId: _selectedCategoryId));
      if (!mounted ||
          _existingProduct?.id != productId ||
          _specTemplate?.id != template.id) {
        return;
      }
      if (read.template?.id != template.id) {
        // Era otra clase de pieza: pasó a su ficha (20261223570000).
        await _loadSpecTemplate(_selectedCategoryId, productId: productId);
        return;
      }
      final values =
          Map<String, dynamic>.from(read.snapshot['values'] as Map? ?? {});
      setState(() {
        for (final field in template.fields) {
          final key = field.definition?.key;
          if (key == null ||
              !values.containsKey(key) ||
              hasKnownSpecValue(_specValues[key])) {
            continue;
          }
          _specValues[key] = values[key];
          _specStoredValues[key] = values[key];
        }
        _specValueOrigins = ProductSpecValueOrigin.fromSnapshot(read.snapshot);
        _specDisplayGeneration++;
      });
      _refreshSpecInference();
    } on AuthorityScopeChangedException {
      _invalidateSpecAuthority();
    } catch (error) {
      debugPrint('[ProductForm] The reading was not shown: $error');
    }
  }

  /// Los datos de la ficha que su plantilla no pide: las estaturas de la
  /// guía de tallas tienen su lugar; el resto queda por revisar.
  void _readSpecFactsApart(Map<String, dynamic> snapshot) {
    final facts = [
      for (final row in snapshot['unassigned_facts'] as List? ?? const [])
        Map<String, dynamic>.from(row as Map),
    ];
    final values = snapshot['values'] as Map? ?? const {};
    Object? read(String key) =>
        facts.where((fact) => fact['key'] == key).firstOrNull?['value'] ??
        values[key];
    _sizeGuideFit = PublicSizeFit.fromJson({
      'height_min_cm': read('rider_height_min_cm'),
      'height_max_cm': read('rider_height_max_cm'),
    });
    _unassignedSpecFacts = [
      for (final fact in facts)
        if (!_sizeGuideSpecKeys.contains(fact['key'])) fact,
    ];
  }

  bool _isMeaningfulSpecValue(dynamic value) {
    return isMeaningfulProductSpecValue(value);
  }

  _SpecInferenceResolution _resolveSpecInference({
    required SpecTemplate? template,
    required Map<String, dynamic> baseValues,
    required Set<String> manualKeys,
    required Map<String, dynamic> previousAutoValues,
  }) {
    if (template == null) {
      return _SpecInferenceResolution(
        values: Map<String, dynamic>.from(baseValues),
        manualKeys: Set<String>.from(manualKeys),
        autoDerivedValues: const <String, dynamic>{},
        guidanceByField: const <String, String>{},
      );
    }

    final resolvedValues = pruneStaleAutoDerivedProductSpecValues(
      baseValues: baseValues,
      manualKeys: manualKeys,
      previousAutoValues: previousAutoValues,
    );

    final nextAutoDerivedValues = <String, dynamic>{};
    // Only an explicitly selected, versioned reference derives product facts.
    // No speed/width/profile loop and no deletion of contradictory manual facts.
    if (_specReference?.family == template.technicalFamily) {
      for (final entry in _specReference!.facts.entries) {
        if (!template.fields
                .any((field) => field.definition?.key == entry.key) ||
            template.roleFor(entry.key) == 'legacy') continue;
        if (!hasKnownSpecValue(resolvedValues[entry.key])) {
          resolvedValues[entry.key] = entry.value;
          nextAutoDerivedValues[entry.key] = entry.value;
        }
      }
    }
    return _SpecInferenceResolution(
      values: resolvedValues,
      manualKeys: Set.of(manualKeys),
      autoDerivedValues: nextAutoDerivedValues,
      guidanceByField: const {},
    );
  }

  void _updateSpecValue(String key, dynamic value) {
    final nextValues = Map<String, dynamic>.from(_specValues);
    if (_isMeaningfulSpecValue(value)) {
      nextValues[key] = value;
    } else {
      nextValues.remove(key);
    }

    final nextManualKeys = Set<String>.from(_manualSpecOverrideKeys)..add(key);
    final resolution = _resolveSpecInference(
      template: _specTemplate,
      baseValues: nextValues,
      manualKeys: nextManualKeys,
      previousAutoValues: _autoDerivedSpecValues,
    );

    setState(() {
      _manualSpecOverrideKeys
        ..clear()
        ..addAll(resolution.manualKeys);
      _specValues = resolution.values;
      _autoDerivedSpecValues
        ..clear()
        ..addAll(resolution.autoDerivedValues);
      _specFieldGuidance = resolution.guidanceByField;
    });
  }

  void _refreshSpecInference() {
    _specDisplayGeneration++;
    final resolution = _resolveSpecInference(
      template: _specTemplate,
      baseValues: _specValues,
      manualKeys: _manualSpecOverrideKeys,
      previousAutoValues: _autoDerivedSpecValues,
    );

    setState(() {
      _manualSpecOverrideKeys
        ..clear()
        ..addAll(resolution.manualKeys);
      _specValues = resolution.values;
      _autoDerivedSpecValues
        ..clear()
        ..addAll(resolution.autoDerivedValues);
      _specFieldGuidance = resolution.guidanceByField;
    });
  }

  Map<String, dynamic> _specValuesForPersistence() {
    final persistedValues = omitAutoDerivedProductSpecValues(
      values: _specValues,
      autoDerivedValues: _autoDerivedSpecValues,
    );
    final template = _specTemplate;
    if (template == null) {
      return persistedValues;
    }

    final templateFieldKeys = template.fields
        .map((field) => field.definition?.key)
        .whereType<String>()
        .toSet();
    persistedValues.removeWhere(
      (key, _) => !templateFieldKeys.contains(key),
    );
    persistedValues.remove('drivetrain_compatibility_family');

    return persistedValues;
  }

  /// The long explanation of a datum, shown behind its info icon instead of
  /// as a paragraph under every control.
  String? _specInfoForField(
    SpecTemplateField field, {
    bool isAutoLocked = false,
    required SpecTemplate template,
    required ProductSpecReference? reference,
  }) {
    final key = field.definition?.key ?? '';
    if (key == SpecTemplate.specEvidenceSourceKey) {
      return reference != null
          ? 'Puedes anotar el envase o manual que revisaste. Las fuentes del fabricante se conservan en Datos de la referencia.'
          : 'Envase, manual o enlace del fabricante que revisaste. Es una nota privada: no habilita ni bloquea los demás datos.';
    }
    final text = template.helperFor(key) ??
        field.helperText ??
        field.definition?.helpText;
    if (!isAutoLocked) return text;
    return [
      'Dato de la referencia seleccionada.',
      if (text != null && text.trim().isNotEmpty) text,
    ].join(' ');
  }

  DrivetrainProductSpecFieldBehavior _specFieldBehaviorForValues({
    required SpecTemplate template,
    required SpecTemplateField field,
    required Map<String, dynamic> values,
  }) {
    final def = field.definition;
    if (def == null) {
      return const DrivetrainProductSpecFieldBehavior();
    }

    final ready = template.applicabilityFor(field, values) == SpecTruth.yes &&
        template
            .prerequisitesFor(def.key)
            .every((key) => hasKnownSpecValue(values[key]));
    final allowed = template.constrainedOptionsFor(field, values);
    return DrivetrainProductSpecFieldBehavior(
      hidden: template.roleFor(def.key) == 'legacy' &&
          !hasKnownSpecValue(values[def.key]),
      enabled: ready && (allowed == null || allowed.isNotEmpty),
      allowedOptions: allowed?.toList(growable: false),
      helperText: ready
          ? null
          : _specPrerequisiteSentence({
              ...template.prerequisitesFor(def.key),
              ...template.applicabilityDependencies(field)
            }.map(template.labelFor).toList()),
    );
  }

  /// «Se habilita cuando completes «Posición de la maza».» (wording from the
  /// 2026-09-19 correction). The section draws each field right after what it
  /// waits on, so the field named is above it. On 2026-10-01 the named field
  /// was «Fuente del dato», a note at the bottom of the page: the sentence was
  /// right, the prerequisite was not (20261002090000).
  static String _specPrerequisiteSentence(List<String> labels) {
    if (labels.isEmpty)
      return 'Se habilita cuando completes los datos de arriba.';
    final quoted = [for (final label in labels) '«$label»'];
    final joined = quoted.length == 1
        ? quoted.single
        : '${quoted.sublist(0, quoted.length - 1).join(', ')} y ${quoted.last}';
    return 'Se habilita cuando completes $joined.';
  }

  String _normalizedSpecOptionValue(dynamic value) {
    if (value == null) {
      return '';
    }
    final parsed = _specNumericValue(value);
    if (parsed != null) {
      return _formattedSpecNumericValue(parsed);
    }
    return value.toString().trim();
  }

  String _specOptionLabel(SpecDefinition definition, Object? value) =>
      definition.dataType == 'number'
          ? _normalizedSpecOptionValue(value)
          : value?.toString().trim() ?? '';

  SpecRuleDecimal? _specNumericValue(Object? value) => productSpecNumber(value);

  // Keep intermediate text (including a sign or exponent) in the draft.
  // Validation rejects incomplete text; only the writer canonicalizes it.
  String _parsedSpecNumberValue(String value) => value;

  String _formattedSpecNumericValue(SpecRuleDecimal value) => value.canonical;

  int _compareSpecOptionValues(String left, String right) {
    final leftNumber = _specNumericValue(left);
    final rightNumber = _specNumericValue(right);
    if (leftNumber != null && rightNumber != null) {
      return leftNumber.compareTo(rightNumber);
    }
    return left.compareTo(right);
  }

  List<String>? _numberOptionValuesForField({
    required SpecTemplateField field,
    required Map<String, dynamic> values,
  }) {
    final def = field.definition;
    if (def == null || def.options.isEmpty) {
      return null;
    }

    final options = def.options.map((value) => value.trim()).toList();
    if (def.key == 'smallest_cog_teeth') {
      final largestCog = _specNumericValue(values['largest_cog_teeth']);
      if (largestCog != null) {
        options.removeWhere(
          (value) =>
              (_specNumericValue(value) ?? largestCog).compareTo(largestCog) >=
              0,
        );
      }
    } else if (def.key == 'largest_cog_teeth') {
      final smallestCog = _specNumericValue(values['smallest_cog_teeth']);
      if (smallestCog != null) {
        options.removeWhere(
          (value) =>
              (_specNumericValue(value) ?? smallestCog)
                  .compareTo(smallestCog) <=
              0,
        );
      }
    }

    options.sort(_compareSpecOptionValues);
    return options;
  }

  List<String> _specFieldOptions(
    SpecTemplateField field,
    DrivetrainProductSpecFieldBehavior behavior,
    Map<String, dynamic> values,
  ) {
    final def = field.definition;
    if (def == null) {
      return const <String>[];
    }

    if (def.dataType == 'number' && behavior.allowedOptions == null)
      return const [];
    final constrainedOptions = behavior.allowedOptions;
    final options = <String>{
      ...?(constrainedOptions ??
          ((def.dataType == 'number')
              ? _numberOptionValuesForField(field: field, values: values)
              : def.options)),
    };

    final currentValue = values[def.key];
    if (currentValue is List) {
      options.addAll(currentValue.map((value) => _specOptionLabel(def, value)));
    } else if (_isMeaningfulSpecValue(currentValue)) {
      options.add(_specOptionLabel(def, currentValue));
    }

    final sorted = options.where((value) => value.trim().isNotEmpty).toList();
    sorted.sort(_compareSpecOptionValues);
    return sorted;
  }

  String? _validateSpecField(
      SpecTemplateField field, String? rawValue, Map<String, dynamic> values) {
    final def = field.definition;
    final trimmed = rawValue?.trim() ?? '';
    if (def == null || trimmed.isEmpty) {
      return null;
    }

    if (def.dataType != 'number') {
      return null;
    }

    final error = productSpecNumberErrorCode(trimmed, def.validationRules);
    if (error == 'type') return 'Ingresa un número válido.';
    if (error == 'invalid_rules')
      return 'No se pudieron validar los límites de este campo.';
    if (error == 'positive') return 'Ingresa un valor mayor que cero.';
    if (error == 'integer') return 'Ingresa una cantidad entera.';
    if (error == 'min' || error == 'max') {
      final boundary = _specNumericValue(def.validationRules[error]);
      final suffix = def.unit == null ? '' : ' ${def.unit}';
      return '${error == 'min' ? 'Mínimo' : 'Máximo'} ${boundary!.canonical}$suffix';
    }
    final parsed = _specNumericValue(trimmed)!;

    if (def.key == 'smallest_cog_teeth') {
      final largestCog = _specNumericValue(values['largest_cog_teeth']);
      if (largestCog != null && parsed.compareTo(largestCog) >= 0) {
        return 'Debe ser menor que el pinon mayor';
      }
    }

    if (def.key == 'largest_cog_teeth') {
      final smallestCog = _specNumericValue(values['smallest_cog_teeth']);
      if (smallestCog != null && parsed.compareTo(smallestCog) <= 0) {
        return 'Debe ser mayor que el pinon menor';
      }
    }

    return null;
  }

  Future<void> _loadServiceBackboneData({
    String? productId,
    String? tenantId,
  }) async {
    final resolvedTenantId = tenantId ?? await TenantService().getTenantId();
    if (resolvedTenantId == null) {
      return;
    }

    if (mounted) {
      setState(() => _isLoadingServiceProfiles = true);
    }

    try {
      final client = Supabase.instance.client;
      final rawProfiles = await client
          .from('service_profiles')
          .select(
            'id, key, name, service_family, description, customer_summary_template, mechanic_summary_template',
          )
          .or('tenant_id.is.null,tenant_id.eq.$resolvedTenantId')
          .eq('is_active', true)
          .order('service_family', ascending: true)
          .order('name', ascending: true);

      final rawTargets = await client
          .from('service_profile_targets')
          .select('service_profile_id, target_family, target_position_mode')
          .or('tenant_id.is.null,tenant_id.eq.$resolvedTenantId');

      String? mappedProfileId = _selectedServiceProfileId;
      if (productId != null && productId.isNotEmpty) {
        final mapping = await client
            .from('service_product_profile_mappings')
            .select('service_profile_id')
            .eq('tenant_id', resolvedTenantId)
            .eq('product_id', productId)
            .eq('status', 'active')
            .maybeSingle();
        mappedProfileId = mapping?['service_profile_id']?.toString();
      }

      final targetsByProfileId = <String, Map<String, dynamic>>{};
      for (final raw in rawTargets as List) {
        final row = Map<String, dynamic>.from(raw as Map);
        final serviceProfileId = row['service_profile_id']?.toString();
        if (serviceProfileId == null || serviceProfileId.isEmpty) {
          continue;
        }

        targetsByProfileId.putIfAbsent(serviceProfileId, () => row);
      }

      final profiles = (rawProfiles as List)
          .map((raw) {
            final row = Map<String, dynamic>.from(raw as Map);
            final profileId = row['id']?.toString() ?? '';
            final targetRow = targetsByProfileId[profileId];
            return _ServiceWorkflowProfile(
              id: profileId,
              key: row['key']?.toString() ?? '',
              name: row['name']?.toString() ?? '',
              serviceFamily: row['service_family']?.toString() ?? 'general',
              description: row['description']?.toString(),
              customerSummaryTemplate:
                  row['customer_summary_template']?.toString(),
              mechanicSummaryTemplate:
                  row['mechanic_summary_template']?.toString(),
              targetFamily: targetRow?['target_family']?.toString(),
              targetPositionMode:
                  targetRow?['target_position_mode']?.toString(),
            );
          })
          .where((profile) => profile.id.isNotEmpty)
          .toList(growable: false);

      if (!mounted) return;
      setState(() {
        _serviceProfiles = profiles;
        if (mappedProfileId != null && mappedProfileId.isNotEmpty) {
          _selectedServiceProfileId = mappedProfileId;
        } else if (_selectedServiceProfileId != null &&
            !_serviceProfiles.any(
              (profile) => profile.id == _selectedServiceProfileId,
            )) {
          _selectedServiceProfileId = null;
        }
      });

      _syncPreviewLocationForSelectedServiceProfile();
      await _loadSelectedServiceWizardProfile();
    } catch (e) {
      if (kDebugMode) {
        print('Error cargando backbone de servicios: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingServiceProfiles = false);
      }
    }
  }

  Future<void> _loadSelectedServiceWizardProfile() async {
    final workflowProfile = _selectedServiceProfile;
    final profileId = workflowProfile?.id;
    if (profileId == null || profileId.isEmpty) {
      if (mounted) {
        setState(() {
          _selectedServiceWizardProfile = null;
          _resetServiceWizardPreviewResult();
        });
      }
      return;
    }

    final cached = _serviceWizardProfileCache[profileId];
    if (cached != null) {
      if (mounted) {
        setState(() {
          _selectedServiceWizardProfile = cached;
          _resetServiceWizardPreviewResult();
        });
      }
      return;
    }

    if (mounted) {
      setState(() => _isLoadingSelectedServiceWizardProfile = true);
    }

    try {
      final rawQuestions = await Supabase.instance.client
          .from('service_profile_questions')
          .select()
          .eq('service_profile_id', profileId)
          .order('sort_order', ascending: true);

      final fullProfile = ServiceWizardService.normalizeProfile(
        ServiceWizardProfile(
          id: workflowProfile!.id,
          name: workflowProfile.name,
          serviceFamily: workflowProfile.serviceFamily,
          customerSummaryTemplate: workflowProfile.customerSummaryTemplate,
          questions: (rawQuestions as List)
              .map(
                (raw) => ServiceProfileQuestion.fromJson(
                  Map<String, dynamic>.from(raw as Map),
                ),
              )
              .toList(growable: false),
        ),
      );

      if (fullProfile == null) {
        return;
      }

      _serviceWizardProfileCache[profileId] = fullProfile;
      if (!mounted || _selectedServiceProfileId != profileId) {
        return;
      }

      setState(() {
        _selectedServiceWizardProfile = fullProfile;
        _resetServiceWizardPreviewResult();
      });
    } catch (e) {
      if (kDebugMode) {
        print('Error cargando perfil completo del wizard: $e');
      }
    } finally {
      if (mounted && _selectedServiceProfileId == profileId) {
        setState(() => _isLoadingSelectedServiceWizardProfile = false);
      }
    }
  }

  Future<void> _ensureServiceWizardPreviewSeedData() async {
    if (_selectedServiceProfile != null &&
        _selectedServiceWizardProfile == null &&
        !_isLoadingSelectedServiceWizardProfile) {
      await _loadSelectedServiceWizardProfile();
    }
  }

  Future<void> _loadWizardPreviewBikes(String? customerId) async {
    final tenantId = await TenantService().getTenantId();
    if (tenantId == null || customerId == null || customerId.isEmpty) {
      if (mounted) {
        setState(() {
          _wizardPreviewBikes = [];
          _selectedWizardPreviewBikeId = null;
          _selectedWizardPreviewBikeProfile = null;
          _resetServiceWizardPreviewResult();
        });
      }
      return;
    }

    if (mounted) {
      setState(() => _isLoadingWizardPreviewBikes = true);
    }

    try {
      final rawBikes = await Supabase.instance.client
          .from('bikes')
          .select()
          .eq('tenant_id', tenantId)
          .eq('customer_id', customerId)
          .eq('is_active', true)
          .order('created_at', ascending: false);

      final bikes = (rawBikes as List)
          .map(
            (raw) => Bike.fromJson(Map<String, dynamic>.from(raw as Map)),
          )
          .toList(growable: false);

      if (!mounted) {
        return;
      }

      setState(() {
        _wizardPreviewBikes = bikes;
        if (_selectedWizardPreviewBikeId != null &&
            !_wizardPreviewBikes.any(
              (bike) => bike.id == _selectedWizardPreviewBikeId,
            )) {
          _selectedWizardPreviewBikeId = null;
          _selectedWizardPreviewBikeProfile = null;
          _resetServiceWizardPreviewResult();
        }
      });
    } catch (e) {
      if (kDebugMode) {
        print('Error cargando bicicletas para el tester del wizard: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isLoadingWizardPreviewBikes = false);
      }
    }
  }

  Future<void> _loadWizardPreviewBikeProfile(String? bikeId) async {
    if (bikeId == null || bikeId.isEmpty) {
      if (mounted) {
        setState(() {
          _selectedWizardPreviewBikeProfile = null;
          _resetServiceWizardPreviewResult();
        });
      }
      return;
    }

    if (mounted) {
      setState(() => _isLoadingWizardPreviewBikeProfile = true);
    }

    try {
      final rawProfile = await Supabase.instance.client
          .from('bike_profiles')
          .select()
          .eq('bike_id', bikeId)
          .maybeSingle();

      if (!mounted || _selectedWizardPreviewBikeId != bikeId) {
        return;
      }

      setState(() {
        _selectedWizardPreviewBikeProfile = rawProfile == null
            ? null
            : BikeProfile.fromJson(Map<String, dynamic>.from(rawProfile));
        _resetServiceWizardPreviewResult();
      });
    } catch (e) {
      if (kDebugMode) {
        print('Error cargando ficha técnica de la bici del tester: $e');
      }
    } finally {
      if (mounted && _selectedWizardPreviewBikeId == bikeId) {
        setState(() => _isLoadingWizardPreviewBikeProfile = false);
      }
    }
  }

  void _handleWizardPreviewCustomerChanged(crm.Customer? customer) {
    setState(() {
      _selectedWizardPreviewCustomer = customer;
      _wizardPreviewBikes = [];
      _selectedWizardPreviewBikeId = null;
      _selectedWizardPreviewBikeProfile = null;
      _resetServiceWizardPreviewResult();
    });

    unawaited(_loadWizardPreviewBikes(_selectedWizardPreviewCustomerId));
  }

  void _handleWizardPreviewBikeChanged(String? bikeId) {
    final normalizedId = bikeId?.trim();
    setState(() {
      _selectedWizardPreviewBikeId =
          normalizedId == null || normalizedId.isEmpty ? null : normalizedId;
      _selectedWizardPreviewBikeProfile = null;
      _resetServiceWizardPreviewResult();
    });

    unawaited(_loadWizardPreviewBikeProfile(_selectedWizardPreviewBikeId));
  }

  void _handleWizardPreviewLocationChanged(BikeMemoryLocation location) {
    if (_selectedWizardPreviewLocation == location) {
      return;
    }

    setState(() {
      _selectedWizardPreviewLocation = location;
      _resetServiceWizardPreviewResult();
    });
  }

  void _syncPreviewLocationForSelectedServiceProfile() {
    if (_selectedServiceProfile?.targetPositionMode == 'front_rear') {
      return;
    }

    _selectedWizardPreviewLocation = BikeMemoryLocation.none;
  }

  void _resetServiceWizardPreviewResult() {
    _lastServiceWizardPreviewResult = null;
  }

  Future<void> _syncServiceProfileMapping({
    required String tenantId,
    required String productId,
  }) async {
    final client = Supabase.instance.client;
    final selectedProfileId =
        _isServiceForm ? _selectedServiceProfileId?.trim() : null;
    final normalizedSelectedProfileId =
        (selectedProfileId == null || selectedProfileId.isEmpty)
            ? null
            : selectedProfileId;

    final activeRows = await client
        .from('service_product_profile_mappings')
        .select('id, service_profile_id')
        .eq('tenant_id', tenantId)
        .eq('product_id', productId)
        .eq('status', 'active');

    final activeMappings = (activeRows as List)
        .map((raw) => Map<String, dynamic>.from(raw as Map))
        .toList(growable: false);

    var hasActiveSelectedMapping = false;
    for (final mapping in activeMappings) {
      final mappingId = mapping['id']?.toString();
      final mappingProfileId = mapping['service_profile_id']?.toString();
      if (mappingId == null || mappingId.isEmpty) {
        continue;
      }

      if (normalizedSelectedProfileId != null &&
          mappingProfileId == normalizedSelectedProfileId) {
        hasActiveSelectedMapping = true;
        continue;
      }

      await client
          .from('service_product_profile_mappings')
          .update({'status': 'inactive'})
          .eq('id', mappingId)
          .eq('tenant_id', tenantId);
    }

    if (normalizedSelectedProfileId == null || hasActiveSelectedMapping) {
      return;
    }

    final existingInactive = await client
        .from('service_product_profile_mappings')
        .select('id')
        .eq('tenant_id', tenantId)
        .eq('product_id', productId)
        .eq('service_profile_id', normalizedSelectedProfileId)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();

    final inactiveId = existingInactive?['id']?.toString();
    if (inactiveId != null && inactiveId.isNotEmpty) {
      await client
          .from('service_product_profile_mappings')
          .update({'status': 'active'})
          .eq('id', inactiveId)
          .eq('tenant_id', tenantId);
      return;
    }

    await client.from('service_product_profile_mappings').insert({
      'tenant_id': tenantId,
      'product_id': productId,
      'service_profile_id': normalizedSelectedProfileId,
      'status': 'active',
    });
  }

  String _resolveServiceTemplate(String? template, {String fallback = ''}) {
    var text = template?.trim() ?? fallback.trim();
    if (text.isEmpty) {
      return '';
    }

    final targetPositionMode = _selectedServiceProfile?.targetPositionMode;
    final replacements = <String, String>{
      'which_wheel':
          targetPositionMode == 'front_rear' ? 'delantero/trasero' : 'general',
      'brake_type': 'según sistema',
      'fluid_type': 'según sistema',
      'damage_level': 'según diagnóstico',
      'contamination_level': 'según diagnóstico',
      'pad_condition': 'según revisión',
      'symptom': 'según diagnóstico',
      'replace_seals': 'según revisión',
    };

    replacements.forEach((key, value) {
      text = text.replaceAll('{{$key}}', value);
    });
    text = text.replaceAll(RegExp(r'{{[^}]+}}'), '');
    text = text.replaceAll(RegExp(r'\s+'), ' ');
    text = text.replaceAll(RegExp(r'\s+,\s+'), ', ');
    text = text.replaceAll(RegExp(r'\s+\.\s*'), '. ');
    text = text.replaceAll(RegExp(r'\s+·\s+'), ' · ');
    text = text.replaceAll(RegExp(r'\s+:\s+'), ': ');
    text = text.replaceAll(RegExp(r'\s+/\s+'), '/');
    text = text.trim();

    if (text.endsWith(',')) {
      text = text.substring(0, text.length - 1).trim();
    }

    return text;
  }

  String _serviceFamilyLabel(String? value) {
    switch (value) {
      case 'brake':
        return 'Frenos';
      case 'drivetrain':
        return 'Transmisión';
      case 'wheels':
        return 'Ruedas';
      case 'suspension':
        return 'Suspensión';
      case 'cockpit':
        return 'Cockpit';
      case 'general':
      case 'none':
      case null:
      case '':
        return 'General';
      default:
        return value.replaceAll('_', ' ');
    }
  }

  String _servicePositionModeLabel(String? value) {
    switch (value) {
      case 'front_rear':
        return 'Delantero / trasero';
      case 'single':
        return 'Un solo componente';
      case 'none':
      case null:
      case '':
        return 'Sin posición obligatoria';
      default:
        return value.replaceAll('_', ' ');
    }
  }

  String _serviceFamilyCode(String? value) {
    switch (value) {
      case 'brake':
        return 'BRK';
      case 'drivetrain':
        return 'DRT';
      case 'wheels':
        return 'WHL';
      case 'suspension':
        return 'SUS';
      case 'cockpit':
        return 'CKP';
      default:
        return 'GEN';
    }
  }

  String _serviceOperationCode(String key) {
    final parts = key
        .split(RegExp(r'[_\-\s]+'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) {
      return 'GEN';
    }

    final code =
        parts.take(3).map((part) => part.substring(0, 1).toUpperCase()).join();
    return code.padRight(2, 'X');
  }

  String _buildServiceSkuPrefix([_ServiceWorkflowProfile? profile]) {
    final currentProfile = profile ?? _selectedServiceProfile;
    if (currentProfile == null) {
      return 'SRV-GEN-GEN';
    }

    final familyCode = _serviceFamilyCode(
        currentProfile.targetFamily ?? currentProfile.serviceFamily);
    final operationCode = _serviceOperationCode(currentProfile.key);
    return 'SRV-$familyCode-$operationCode';
  }

  bool _looksLikeGeneratedServiceSku(String sku) {
    return RegExp(r'^SRV-[A-Z0-9]+-[A-Z0-9]+-\d{3}$')
        .hasMatch(sku.trim().toUpperCase());
  }

  Future<void> _generateServiceSku({bool autoTriggered = false}) async {
    if (mounted) {
      setState(() => _isGeneratingSku = true);
    }

    try {
      final prefix = _buildServiceSkuPrefix();
      final products = await _inventoryService.getProducts(forceRefresh: true);
      final pattern = RegExp('^${RegExp.escape(prefix)}-(\\d{3})\$');
      var maxSequence = 0;

      for (final product in products) {
        if (product.productType != ProductType.service) {
          continue;
        }

        final match = pattern.firstMatch(product.sku.trim().toUpperCase());
        if (match == null) {
          continue;
        }

        final sequence = int.tryParse(match.group(1) ?? '0') ?? 0;
        if (sequence > maxSequence) {
          maxSequence = sequence;
        }
      }

      if (!mounted) return;
      setState(() {
        _skuController.text =
            '$prefix-${(maxSequence + 1).toString().padLeft(3, '0')}';
      });
    } catch (e) {
      if (!mounted || autoTriggered) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo generar el código del servicio: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isGeneratingSku = false);
      }
    }
  }

  /// Parse set type from string stored in database
  SetType? _parseSetType(String? value) {
    if (value == null || value.isEmpty) return null;
    return SetType.values.firstWhere(
      (t) => t.name == value,
      orElse: () => SetType.custom,
    );
  }

  /// Load existing component products for a set
  Future<void> _loadSetComponents(String parentSetId) async {
    try {
      final snapshot =
          await _inventoryService.getProductSetComposition(parentSetId);
      _fullSetsAvailable = snapshot.fullSetsAvailable;
      _inventoryQtyController.text = snapshot.fullSetsAvailable.toString();
      _setComponents = snapshot.components.map((component) {
        final parentPrice =
            double.tryParse(_priceController.text.replaceAll(',', '.')) ?? 0;
        final parentCost =
            double.tryParse(_costController.text.replaceAll(',', '.')) ?? 0;
        return SetComponentDraft(
          productId: component.id,
          label: component.label,
          name: component.name,
          skuSuffix: _componentSkuSuffix(
            parentSku: _skuController.text,
            componentSku: component.sku,
          ),
          position: component.position,
          quantityInSet: component.quantityInSet,
          costRatio: component.costRatio ??
              (parentCost > 0 ? component.cost / parentCost : null),
          priceRatio: component.priceRatio ??
              (parentPrice > 0 ? component.price / parentPrice : null),
          cost: component.cost,
          price: component.price,
        );
      }).toList(growable: false);
      return;
    } catch (error) {
      if (!_isMissingSetCompositionRpc(error)) rethrow;
      debugPrint(
        '[SET] Composition RPC is not deployed; using compatibility mirror: '
        '$error',
      );
    }

    try {
      // Compatibility fallback for clients running before the composition
      // migration or for legacy rows awaiting its deterministic backfill.
      final allProducts = await _inventoryService.getProducts();

      // Filter to get components of this set
      final components = allProducts
          .where((p) => p.parentSetId == parentSetId)
          .toList()
        ..sort((a, b) =>
            (a.componentPosition ?? 0).compareTo(b.componentPosition ?? 0));

      if (components.isNotEmpty) {
        _fullSetsAvailable = components
            .map((component) => component.inventoryQty)
            .reduce((current, next) => current < next ? current : next)
            .clamp(0, 1 << 31)
            .toInt();
        _inventoryQtyController.text = _fullSetsAvailable.toString();
        // Convert Product objects to SetComponentDraft for the widget
        _setComponents = components.map((comp) {
          // Calculate ratio if we have parent price/cost
          final parentPrice =
              double.tryParse(_priceController.text.replaceAll(',', '.')) ?? 0;
          final parentCost =
              double.tryParse(_costController.text.replaceAll(',', '.')) ?? 0;

          return SetComponentDraft(
            productId: comp.id,
            label: comp.componentLabel ?? comp.name,
            name: comp.name,
            skuSuffix: _componentSkuSuffix(
              parentSku: _skuController.text,
              componentSku: comp.sku,
            ),
            position: comp.componentPosition ?? 1,
            quantityInSet: 1,
            costRatio: parentCost > 0 ? comp.cost / parentCost : null,
            priceRatio: parentPrice > 0 ? comp.price / parentPrice : null,
            cost: comp.cost,
            price: comp.price,
          );
        }).toList();

        debugPrint('[SET] Loaded ${_setComponents.length} existing components');
      }
    } catch (e) {
      debugPrint('[SET] Error loading components: $e');
    }
  }

  bool _isMissingSetCompositionRpc(Object error) {
    return error is PostgrestException &&
        const {'PGRST202', '42883'}.contains(error.code);
  }

  String _componentSkuSuffix({
    required String parentSku,
    required String componentSku,
  }) {
    final prefix = '${parentSku.trim()}-';
    if (prefix.length > 1 && componentSku.startsWith(prefix)) {
      return componentSku.substring(prefix.length);
    }
    return componentSku.split('-').last;
  }

  Future<void> _selectMainImage() async {
    try {
      final result = await ImageService.pickImage();
      if (result != null) {
        print(
            'PRODUCT FORM: Got image result - name: ${result.name}, bytes length: ${result.bytes.length}');
        print('PRODUCT FORM: Bytes type: ${result.bytes.runtimeType}');

        setState(() {
          _selectedImageBytes = result.bytes;
          _selectedImageName = result.name;
        });

        print(
            'PRODUCT FORM: State updated - _selectedImageBytes is null? ${_selectedImageBytes == null}');

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Imagen seleccionada correctamente'),
              backgroundColor: Colors.green,
              duration: Duration(seconds: 1),
            ),
          );
        }
      }
    } catch (e, stackTrace) {
      print('PRODUCT FORM ERROR: $e');
      print('PRODUCT FORM STACK: $stackTrace');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error seleccionando imagen: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _clearMainImage() {
    setState(() {
      _selectedImageBytes = null;
      _selectedImageName = null;
      _imageUrl = null;
      _imageUrlOptimized = null;
    });
  }

  Future<void> _addGalleryImage() async {
    setState(() => _isUploadingGalleryImage = true);
    try {
      final result = await ImageService.pickImage();
      if (result == null) {
        setState(() => _isUploadingGalleryImage = false);
        return;
      }

      final url = await ImageService.uploadBytes(
        bytes: result.bytes,
        fileName: result.name,
        bucket: StorageConfig.defaultBucket,
        folder: StorageFolders.productGallery,
      );

      if (url == null) {
        throw Exception('No se pudo subir la imagen. Intenta nuevamente.');
      }

      if (mounted) {
        setState(() {
          _additionalImages.add(url);
          _isUploadingGalleryImage = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUploadingGalleryImage = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error subiendo imagen adicional: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _removeGalleryImage(String url) {
    setState(() => _additionalImages.remove(url));
  }

  Future<void> _selectWebsiteMainImage() async {
    try {
      final result = await ImageService.pickImage();
      if (result == null) return;

      setState(() {
        _selectedWebsiteImageBytes = result.bytes;
        _selectedWebsiteImageName = result.name;
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Imagen web seleccionada correctamente'),
          backgroundColor: Colors.green,
          duration: Duration(seconds: 1),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error seleccionando imagen web: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _clearWebsiteMainImage() {
    setState(() {
      _selectedWebsiteImageBytes = null;
      _selectedWebsiteImageName = null;
      _websiteImageUrl = null;
      _websiteImageUrlOptimized = null;
    });
  }

  Future<void> _addWebsiteGalleryImage() async {
    setState(() => _isUploadingWebsiteGalleryImage = true);
    try {
      final result = await ImageService.pickImage();
      if (result == null) {
        setState(() => _isUploadingWebsiteGalleryImage = false);
        return;
      }

      final url = await ImageService.uploadBytes(
        bytes: result.bytes,
        fileName: result.name,
        bucket: StorageConfig.defaultBucket,
        folder: StorageFolders.productGallery,
      );

      if (url == null) {
        throw Exception('No se pudo subir la imagen. Intenta nuevamente.');
      }

      if (mounted) {
        setState(() {
          _websiteAdditionalImages.add(url);
          _isUploadingWebsiteGalleryImage = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isUploadingWebsiteGalleryImage = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error subiendo imagen web adicional: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _removeWebsiteGalleryImage(String url) {
    setState(() => _websiteAdditionalImages.remove(url));
  }

  Future<void> _generateSku({bool autoTriggered = false}) async {
    if (_isServiceForm) {
      await _generateServiceSku(autoTriggered: autoTriggered);
      return;
    }

    if (_usesAliExpressSkuSequence) {
      await _generateAliExpressSku(autoTriggered: autoTriggered);
      return;
    }

    _generateDefaultSku();
  }

  Future<void> _generateAliExpressSku({bool autoTriggered = false}) async {
    final supplier = _selectedSupplier;
    if (supplier == null) return;

    if (mounted) {
      setState(() => _isGeneratingSku = true);
    }

    try {
      final nextSku = await _inventoryService.getNextAliExpressSku(
        supplierId: supplier.id,
        supplierName: supplier.name,
      );

      if (!mounted) return;
      setState(() {
        _skuController.text = nextSku;
      });
    } catch (e) {
      if (!mounted || autoTriggered) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo generar el SKU de AliExpress: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isGeneratingSku = false);
      }
    }
  }

  void _generateDefaultSku() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    final brand = _brandController.text.trim();
    final category = _categories.firstWhere(
      (c) => c.id == _selectedCategoryId,
      orElse: () => _categories.isNotEmpty
          ? _categories.first
          : category_models.Category(
              id: null, tenantId: '', name: 'PRD', fullPath: 'PRD'),
    );

    final categorySegment = category.name
        .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
        .padRight(3, 'X')
        .substring(0, 3)
        .toUpperCase();
    final brandSegment = brand.isEmpty
        ? ''
        : '-${brand.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').padRight(3, 'X').substring(0, 3).toUpperCase()}';
    final nameSegment = name
        .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
        .padRight(3, 'X')
        .substring(0, 3)
        .toUpperCase();
    final timestamp =
        DateTime.now().millisecondsSinceEpoch.toString().substring(8);

    setState(() {
      _skuController.text =
          '$categorySegment$brandSegment-$nameSegment-$timestamp';
    });
  }

  Future<void> _handleSupplierChanged(String? value) async {
    if (_selectedSupplierId == value) return;

    setState(() {
      _selectedSupplierId = value;
      _aliExpressSkuReservationOperationKey =
          'product-form-${DateTime.now().microsecondsSinceEpoch}';
    });
    await _maybeAutoGenerateSupplierSku();
  }

  Future<void> _maybeAutoGenerateSupplierSku() async {
    if (widget.productId != null) return;
    if (_skuController.text.trim().isNotEmpty) return;
    if (!_usesAliExpressSkuSequence) return;

    await _generateSku(autoTriggered: true);
  }

  double get _marginPercentage {
    final price =
        double.tryParse(_priceController.text.replaceAll(',', '.')) ?? 0;
    final cost =
        double.tryParse(_costController.text.replaceAll(',', '.')) ?? 0;
    if (cost <= 0) return 0;
    final netPrice = price / 1.19;
    return ((netPrice - cost) / cost) * 100;
  }

  bool get _tracksInventoryInForm =>
      _selectedProductType != ProductType.service &&
      _selectedPurchaseTreatment == PurchaseTreatment.inventory;

  bool get _canAdjustExistingStock =>
      _existingProduct?.id != null &&
      _tracksInventoryInForm &&
      !_isChildProduct &&
      !_isSet;

  int get _existingTrackedStockQuantity {
    final product = _existingProduct;
    if (product == null) return 0;

    return product.inventoryQty;
  }

  double get _existingTrackedInventoryValue {
    final product = _existingProduct;
    if (product == null) return 0;
    return _existingTrackedStockQuantity * product.cost;
  }

  bool get _hasConversionHistory =>
      _conversionStatus?['has_conversion_history'] == true;

  _StockAdjustmentReasonOption _stockAdjustmentOption(String reasonType) {
    return _stockAdjustmentReasonOptions.firstWhere(
      (option) => option.key == reasonType,
      orElse: () => _stockAdjustmentReasonOptions.first,
    );
  }

  List<String> _allowedDirectionsForReason(String reasonType) {
    switch (reasonType) {
      case 'loss':
      case 'damage':
      case 'theft':
      case 'internal_use':
        return const ['OUT'];
      case 'found':
        return const ['IN'];
      default:
        return const ['OUT', 'IN'];
    }
  }

  List<_StockAdjustmentReasonOption> _reasonOptionsForDirection(String type) {
    return _stockAdjustmentReasonOptions
        .where(
            (option) => _allowedDirectionsForReason(option.key).contains(type))
        .toList();
  }

  String _directionLabel(String type) {
    return type == 'IN' ? 'Entrada' : 'Salida';
  }

  String _stockAdjustmentCounterpartPreview(String reasonType, String type) {
    if (type == 'IN') {
      if (reasonType == 'found') {
        return 'Recuperaciones de Inventario (4202)';
      }
      return 'Ajustes Positivos de Inventario (4203)';
    }

    switch (reasonType) {
      case 'internal_use':
        return 'Consumibles de Taller (5101)';
      case 'damage':
        return 'Pérdidas por Daño de Inventario (6196)';
      case 'theft':
        return 'Pérdidas por Robo de Inventario (6197)';
      case 'loss':
        return 'Mermas de Inventario (6195)';
      default:
        return 'Diferencias de Inventario (6198)';
    }
  }

  Future<_StockAdjustmentDialogResult?> _promptStockAdjustment() async {
    final existingProduct = _existingProduct;
    if (existingProduct?.id == null) return null;
    final product = existingProduct!;

    final quantityController = TextEditingController();
    final noteController = TextEditingController();
    final currentUserEmail =
        Supabase.instance.client.auth.currentUser?.email ?? 'Usuario actual';
    var type = 'OUT';
    var reasonType = 'count';
    var effectiveAt = DateTime.now();
    String? validationMessage;

    Future<void> pickDate(
      BuildContext dialogContext,
      void Function(void Function()) setModalState,
    ) async {
      final picked = await showDatePicker(
        context: dialogContext,
        initialDate: effectiveAt,
        firstDate: DateTime(2020),
        lastDate: DateTime.now().add(const Duration(days: 30)),
      );

      if (picked == null) return;
      setModalState(() {
        effectiveAt = DateTime(
          picked.year,
          picked.month,
          picked.day,
          effectiveAt.hour,
          effectiveAt.minute,
        );
      });
    }

    Future<void> pickTime(
      BuildContext dialogContext,
      void Function(void Function()) setModalState,
    ) async {
      final picked = await showTimePicker(
        context: dialogContext,
        initialTime: TimeOfDay.fromDateTime(effectiveAt),
      );

      if (picked == null) return;
      setModalState(() {
        effectiveAt = DateTime(
          effectiveAt.year,
          effectiveAt.month,
          effectiveAt.day,
          picked.hour,
          picked.minute,
        );
      });
    }

    final result = await showDialog<_StockAdjustmentDialogResult>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final reasonOptions = _reasonOptionsForDirection(type);
            if (!reasonOptions.any((option) => option.key == reasonType)) {
              reasonType = reasonOptions.first.key;
            }

            final option = _stockAdjustmentOption(reasonType);
            final quantity = int.tryParse(quantityController.text.trim()) ?? 0;
            final estimatedValue = quantity * product.cost;

            return AlertDialog(
              title: const Text('Registrar ajuste de stock'),
              content: SizedBox(
                width: 560,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                      ),
                      if (product.sku.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          product.sku,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest
                              .withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Stock actual: ${product.inventoryQty} unidades',
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Costo unitario: ${ChileanUtils.formatCurrency(product.cost)}',
                            ),
                            const SizedBox(height: 4),
                            Text('Responsable: $currentUserEmail'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Dirección del movimiento',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: ['OUT', 'IN']
                            .map(
                              (direction) => ChoiceChip(
                                label: Text(_directionLabel(direction)),
                                selected: type == direction,
                                onSelected: (_) {
                                  setModalState(() {
                                    type = direction;
                                    final nextReasonOptions =
                                        _reasonOptionsForDirection(direction);
                                    if (!nextReasonOptions.any(
                                      (option) => option.key == reasonType,
                                    )) {
                                      reasonType = nextReasonOptions.first.key;
                                    }
                                    validationMessage = null;
                                  });
                                },
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: reasonType,
                        decoration: const InputDecoration(
                          labelText: 'Motivo del ajuste',
                        ),
                        items: reasonOptions
                            .map(
                              (reason) => DropdownMenuItem<String>(
                                value: reason.key,
                                child: Text(reason.label),
                              ),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value == null) return;
                          setModalState(() {
                            reasonType = value;
                            validationMessage = null;
                          });
                        },
                      ),
                      const SizedBox(height: 8),
                      Text(
                        option.description,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: quantityController,
                        decoration: const InputDecoration(
                          labelText: 'Cantidad',
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onChanged: (_) {
                          if (validationMessage != null) {
                            setModalState(() => validationMessage = null);
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => pickDate(context, setModalState),
                              icon: const Icon(
                                Icons.calendar_today_outlined,
                                size: 18,
                              ),
                              label: Text(ChileanUtils.formatDate(effectiveAt)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => pickTime(context, setModalState),
                              icon: const Icon(
                                Icons.schedule_outlined,
                                size: 18,
                              ),
                              label: Text(
                                '${effectiveAt.hour.toString().padLeft(2, '0')}:${effectiveAt.minute.toString().padLeft(2, '0')}',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: noteController,
                        minLines: 2,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Detalle / observación',
                          hintText:
                              'Explica el contexto del ajuste para auditoría y contabilidad.',
                        ),
                      ),
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Theme.of(context).dividerColor,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Impacto esperado',
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              type == 'IN'
                                  ? 'Débita Inventario (1105) y acredita ${_stockAdjustmentCounterpartPreview(reasonType, type)}.'
                                  : 'Débita ${_stockAdjustmentCounterpartPreview(reasonType, type)} y acredita Inventario (1105).',
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Valor estimado: ${ChileanUtils.formatCurrency(estimatedValue)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (product.cost <= 0) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Este producto no tiene costo valorizado. El ajuste quedará auditado, pero no generará monto contable hasta que exista costo.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (validationMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          validationMessage!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton.icon(
                  onPressed: () {
                    final quantity =
                        int.tryParse(quantityController.text.trim()) ?? 0;
                    if (quantity <= 0) {
                      setModalState(() {
                        validationMessage =
                            'Ingresa una cantidad mayor a cero.';
                      });
                      return;
                    }

                    if (!_allowedDirectionsForReason(reasonType)
                        .contains(type)) {
                      setModalState(() {
                        validationMessage =
                            'El motivo seleccionado no corresponde a la dirección elegida.';
                      });
                      return;
                    }

                    if (type == 'OUT' && quantity > product.inventoryQty) {
                      setModalState(() {
                        validationMessage =
                            'La salida no puede dejar stock negativo. Stock actual: ${product.inventoryQty}.';
                      });
                      return;
                    }

                    Navigator.of(context).pop(
                      _StockAdjustmentDialogResult(
                        quantity: quantity,
                        type: type,
                        reasonType: reasonType,
                        note: noteController.text.trim(),
                        effectiveAt: effectiveAt,
                      ),
                    );
                  },
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: const Text('Registrar ajuste'),
                ),
              ],
            );
          },
        );
      },
    );

    quantityController.dispose();
    noteController.dispose();
    return result;
  }

  Future<void> _handleStockAdjustment() async {
    final product = _existingProduct;
    if (product?.id == null || _isApplyingStockAdjustment) return;

    final dialogResult = await _promptStockAdjustment();
    if (dialogResult == null) return;
    await _applyStockAdjustment(dialogResult);
  }

  /// Applies [dialogResult] through the canonical adjustment (with its
  /// journal entry) and refreshes the stock of the form; true when it was
  /// registered. The «Ajustar stock» dialog and the count of «Publicado en
  /// la tienda online» both come here.
  Future<bool> _applyStockAdjustment(
      _StockAdjustmentDialogResult dialogResult) async {
    final product = _existingProduct;
    if (product?.id == null || _isApplyingStockAdjustment) return false;

    FocusScope.of(context).unfocus();
    setState(() => _isApplyingStockAdjustment = true);

    try {
      final detail = await _inventoryService.applyStockAdjustment(
        productId: product!.id!,
        quantity: dialogResult.quantity,
        type: dialogResult.type,
        reasonType: dialogResult.reasonType,
        note: dialogResult.note,
        effectiveAt: dialogResult.effectiveAt,
        adjustmentOrigin: StockAdjustmentOrigin.productForm.value,
      );

      Product? refreshed;
      try {
        refreshed = await _inventoryService.getProductById(product.id!);
      } catch (error) {
        debugPrint(
            '[ProductForm] Stock committed; product refresh failed: $error');
      }
      if (!mounted) return true;
      final safeRefresh = refreshed != null &&
          canRefreshProductEditAfterStockAdjustment(product, refreshed);
      setState(() {
        _existingProduct = safeRefresh
            ? refreshed
            : product.copyWith(inventoryQty: detail.stockAfter);
        if (!safeRefresh) {
          _specLoadError =
              'El ajuste quedó registrado. Reabre el producto para recuperar su versión actual antes de guardar la ficha.';
        }
        _inventoryQtyController.text = detail.stockAfter.toString();
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            detail.journalEntryNumber != null &&
                    detail.journalEntryNumber!.isNotEmpty
                ? 'Ajuste ${detail.referenceNumber} registrado. Asiento ${detail.journalEntryNumber} generado.'
                : 'Ajuste ${detail.referenceNumber} registrado correctamente.',
          ),
          backgroundColor: Colors.green,
        ),
      );
      return true;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo registrar el ajuste: $e'),
          backgroundColor: Colors.red,
        ),
      );
      return false;
    } finally {
      if (mounted) {
        setState(() => _isApplyingStockAdjustment = false);
      }
    }
  }

  /// Turning the store off on a saved product with stock asks why first.
  bool get _asksWhyWebHide {
    final product = _existingProduct;
    return product?.id != null &&
        !_isServiceForm &&
        _tracksInventoryInForm &&
        product!.isPublished &&
        product.inventoryQty > 0;
  }

  /// «Corregir stock» of the row: the count through the same adjustment as
  /// «Ajustar stock»; the product stays published (agotado or a pedido).
  Future<void> _correctStockFromWebHide(int count) async {
    final product = _existingProduct;
    if (product == null) return;
    final delta = count - product.inventoryQty;
    if (delta == 0) {
      setState(() => _askingWebHide = false);
      return;
    }
    final done = await _applyStockAdjustment(_StockAdjustmentDialogResult(
      quantity: delta.abs(),
      type: delta > 0 ? 'IN' : 'OUT',
      reasonType: 'count',
      note: 'Conteo al dejar de vender en la web',
      effectiveAt: DateTime.now(),
    ));
    if (done && mounted) setState(() => _askingWebHide = false);
  }

  Future<List<CatalogSimilarItem>> _similarForWebHide() async {
    final sku = _existingProduct?.sku ?? '';
    final tenant = await TenantService().getTenantId();
    if (tenant == null || sku.isEmpty) return const [];
    return CatalogWebService().loadSimilarForSale(tenantId: tenant, sku: sku);
  }

  bool get _canRestoreOriginalState =>
      _conversionStatus?['can_restore'] == true;

  String? get _conversionReference {
    final raw = _conversionStatus?['conversion_reference'];
    if (raw == null) return null;
    final value = raw.toString().trim();
    return value.isEmpty ? null : value;
  }

  int get _conversionOriginalInventoryQty {
    final originalState = _conversionStatus?['original_state'];
    if (originalState is Map && originalState['inventory_qty'] != null) {
      return int.tryParse(originalState['inventory_qty'].toString()) ?? 0;
    }
    return 0;
  }

  double get _conversionInventoryValuePreview {
    final raw = _conversionStatus?['inventory_value'];
    if (raw == null) return 0;
    return double.tryParse(raw.toString()) ?? 0;
  }

  DateTime? _parseStatusDateTime(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  String _formatStatusDateTime(dynamic value) {
    final parsed = _parseStatusDateTime(value);
    if (parsed == null) return '-';
    return ChileanUtils.formatDateTime(parsed.toLocal());
  }

  Future<void> _loadConversionStatus(String? productId) async {
    if (productId == null || productId.isEmpty) {
      if (mounted) {
        setState(() => _conversionStatus = null);
      }
      return;
    }

    if (mounted) {
      setState(() => _isLoadingConversionStatus = true);
    }

    try {
      final status = await _inventoryService.getProductConversionStatus(
        productId: productId,
      );
      if (!mounted) return;
      setState(() => _conversionStatus = status);
    } catch (e) {
      if (!mounted) return;
      setState(() => _conversionStatus = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error cargando historial de conversión: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoadingConversionStatus = false);
      }
    }
  }

  Future<_RestoreProductConversionOptions?> _promptRestoreOptions() async {
    final defaultReason = _conversionOriginalInventoryQty > 0
        ? 'Restauración completa del estado original del producto'
        : 'Restauración de configuración original del producto';
    final controller = TextEditingController(text: defaultReason);
    bool restoreInventory = _conversionOriginalInventoryQty > 0;

    final result = await showDialog<_RestoreProductConversionOptions>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => AlertDialog(
          title: const Text('Restaurar estado original'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Se usará el snapshot guardado en la última conversión para devolver este producto a su estado original.',
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Última conversión: ${_formatStatusDateTime(_conversionStatus?['conversion_created_at'])}',
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Cantidad original: $_conversionOriginalInventoryQty',
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Valor original: ${ChileanUtils.formatCurrency(_conversionInventoryValuePreview)}',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    value: restoreInventory,
                    onChanged: _conversionOriginalInventoryQty <= 0
                        ? null
                        : (value) {
                            setModalState(() => restoreInventory = value);
                          },
                    title: const Text('Restaurar stock y valor contable'),
                    subtitle: Text(
                      _conversionOriginalInventoryQty <= 0
                          ? 'No hay stock original para restaurar.'
                          : 'Si hubo actividad posterior, el sistema bloqueará esta opción para evitar inconsistencias.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Motivo de la restauración',
                      hintText: 'Describe por qué restauras el estado original',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () {
                final reason = controller.text.trim();
                Navigator.of(context).pop(
                  _RestoreProductConversionOptions(
                    reason: reason.isEmpty ? defaultReason : reason,
                    restoreInventory: restoreInventory,
                  ),
                );
              },
              child: const Text('Restaurar'),
            ),
          ],
        ),
      ),
    );

    controller.dispose();
    return result;
  }

  Future<void> _restoreOriginalProductState() async {
    final product = _existingProduct;
    if (product?.id == null || !_canRestoreOriginalState) return;

    final options = await _promptRestoreOptions();
    if (options == null) return;

    FocusScope.of(context).unfocus();
    setState(() => _isRestoringConversion = true);

    try {
      final restoredProduct =
          await _inventoryService.restoreProductConversionState(
        productId: product!.id!,
        reason: options.reason,
        restoreInventory: options.restoreInventory,
        conversionReference: _conversionReference,
      );

      _existingProduct = restoredProduct;
      await _loadProduct();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            options.restoreInventory
                ? 'Estado original restaurado con stock y valor contable.'
                : 'Configuración original restaurada sin reconstruir stock.',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error restaurando estado original: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isRestoringConversion = false);
      }
    }
  }

  Future<void> _showMissingConversionSnapshotInfo() async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sin restauracion automatica'),
        content: const Text(
          'Este producto no tiene una conversion registrada con snapshot. Fue creado como consumible de taller o se modifico antes de implementar el flujo reversible, por eso aqui no aparece el boton de restaurar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  Widget _buildConversionStatusCard() {
    if (_selectedProductType == ProductType.service) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final isWorkshopConsumable =
        _selectedPurchaseTreatment == PurchaseTreatment.workshopConsumable;

    if (_isLoadingConversionStatus) {
      return const Padding(
        padding: EdgeInsets.only(top: 10),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }

    if (!_hasConversionHistory && !isWorkshopConsumable) {
      return const SizedBox.shrink();
    }

    if (!_hasConversionHistory) {
      return const SizedBox.shrink();
    }

    final restored = _conversionStatus?['restored'] == true;
    final convertedQuantity =
        _conversionStatus?['converted_quantity']?.toString() ?? '0';
    final conversionReason = (_conversionStatus?['conversion_reason']
                ?.toString()
                .trim()
                .isNotEmpty ??
            false)
        ? _conversionStatus!['conversion_reason'].toString().trim()
        : 'Sin motivo registrado';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color:
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _canRestoreOriginalState
              ? theme.colorScheme.primary.withValues(alpha: 0.25)
              : theme.dividerColor.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                restored ? Icons.restore : Icons.history,
                size: 18,
                color: restored
                    ? Colors.green.shade700
                    : theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  restored
                      ? 'Última conversión restaurada'
                      : 'Estado original disponible para restaurar',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Conversión: ${_formatStatusDateTime(_conversionStatus?['conversion_created_at'])}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(
            'Cantidad convertida: $convertedQuantity | Valor: ${ChileanUtils.formatCurrency(_conversionInventoryValuePreview)}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(
            'Motivo: $conversionReason',
            style: theme.textTheme.bodySmall,
          ),
          if (restored) ...[
            const SizedBox(height: 4),
            Text(
              'Restaurado: ${_formatStatusDateTime(_conversionStatus?['restored_at'])}',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (_canRestoreOriginalState) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _isRestoringConversion
                    ? null
                    : _restoreOriginalProductState,
                icon: _isRestoringConversion
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.restore_outlined),
                label: Text(
                  _isRestoringConversion
                      ? 'Restaurando...'
                      : 'Restaurar estado original',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConversionJournalPreview(BuildContext context) {
    final theme = Theme.of(context);
    final inventoryValue = _existingTrackedInventoryValue;
    final borderColor = theme.dividerColor.withValues(alpha: 0.35);

    Widget buildHeader() {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: borderColor),
          ),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Text(
                'Cuenta',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            SizedBox(
              width: 110,
              child: Text(
                'Debe',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Colors.green.shade700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 110,
              child: Text(
                'Haber',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Colors.red.shade700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    Widget buildLine({
      required String accountCode,
      required String accountName,
      String? debitAmount,
      String? creditAmount,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: borderColor,
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '$accountCode - $accountName',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            SizedBox(
              width: 110,
              child: Text(
                debitAmount ?? '',
                textAlign: TextAlign.right,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: debitAmount == null ? null : Colors.green.shade700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 110,
              child: Text(
                creditAmount ?? '',
                textAlign: TextAlign.right,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: creditAmount == null ? null : Colors.red.shade700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (inventoryValue <= 0) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color:
              theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          'Preview contable: no se generará asiento porque el costo promedio actual es ${ChileanUtils.formatCurrency(0)}. Solo se descargará el stock físico.',
          style: theme.textTheme.bodySmall,
        ),
      );
    }

    final formattedValue = ChileanUtils.formatCurrency(inventoryValue);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color:
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Text(
              'Preview del asiento contable',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              'Se reclasifica el valor del inventario existente hacia consumo interno.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 8),
          buildHeader(),
          buildLine(
            accountCode: '5101',
            accountName: 'Consumibles de Taller',
            debitAmount: formattedValue,
          ),
          buildLine(
            accountCode: '1105',
            accountName: 'Inventarios',
            creditAmount: formattedValue,
          ),
        ],
      ),
    );
  }

  bool _wouldTrackInventory({
    ProductType? productType,
    PurchaseTreatment? purchaseTreatment,
  }) {
    final nextProductType = productType ?? _selectedProductType;
    final nextPurchaseTreatment =
        purchaseTreatment ?? _selectedPurchaseTreatment;

    return nextProductType != ProductType.service &&
        nextPurchaseTreatment == PurchaseTreatment.inventory;
  }

  bool get _requiresInventoryConversion {
    final product = _existingProduct;
    if (product == null || !product.tracksInventory) {
      return false;
    }

    return _existingTrackedStockQuantity > 0 && !_wouldTrackInventory();
  }

  String _inventoryConversionTargetLabel({
    ProductType? productType,
    PurchaseTreatment? purchaseTreatment,
  }) {
    final nextProductType = productType ?? _selectedProductType;
    final nextPurchaseTreatment =
        purchaseTreatment ?? _selectedPurchaseTreatment;

    if (nextProductType == ProductType.service) {
      return 'servicio';
    }

    if (nextPurchaseTreatment == PurchaseTreatment.workshopConsumable) {
      return 'consumible de taller';
    }

    return 'producto no inventariable';
  }

  Future<String?> _promptInventoryConversionReason() async {
    final targetLabel = _inventoryConversionTargetLabel();
    final defaultReason = _selectedProductType == ProductType.service
        ? 'Conversión interna de inventario a servicio'
        : 'Conversión interna de inventario a consumible de taller';
    final controller = TextEditingController(text: defaultReason);

    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Convertir inventario existente'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Este producto tiene $_existingTrackedStockQuantity unidades en stock. Al guardarlo como $targetLabel se hará la conversión interna automáticamente.',
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          'Unidades a descargar: $_existingTrackedStockQuantity'),
                      const SizedBox(height: 4),
                      Text(
                        'Valor a reclasificar: ${ChileanUtils.formatCurrency(_existingTrackedInventoryValue)}',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _buildConversionJournalPreview(context),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Motivo de la conversión',
                    hintText: 'Describe por qué este stock pasa a uso interno',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final reason = controller.text.trim();
              Navigator.of(context).pop(
                reason.isEmpty ? defaultReason : reason,
              );
            },
            child: const Text('Convertir y guardar'),
          ),
        ],
      ),
    );

    controller.dispose();
    return result;
  }

  void _handleProductTypeChanged(ProductType value) {
    final wasService = _isServiceForm;
    if (!wasService && value == ProductType.service) _cacheCurrentSpecDraft();
    setState(() {
      _selectedProductType = value;
      if (value == ProductType.service) {
        _specLoadEpoch++;
        _isLoadingSpecs = false;
        _selectedPurchaseTreatment = PurchaseTreatment.inventory;
        _specTemplate = null;
        _loadedSpecDraftKey = null;
        _specValues = {};
        _manualSpecOverrideKeys.clear();
        _autoDerivedSpecValues.clear();
        _specFieldGuidance = const <String, String>{};
        _isGoogleMerchant = false;
        _isWhatsappCatalog = false;
        _inventoryQtyController.text = '0';
        _minStockController.text = '0';

        // Default category for services (if tenant has "Servicio/Servicios").
        // Services still need a commercial category for POS + website navigation.
        if ((_selectedCategoryId == null || _selectedCategoryId!.isEmpty) &&
            _categories.isNotEmpty) {
          for (final category in _categories) {
            final name = category.name.trim().toLowerCase();
            if (name == 'servicio' || name == 'servicios') {
              final id = category.id;
              if (id != null && id.isNotEmpty) {
                _selectedCategoryId = id;
                break;
              }
            }
          }
        }
      } else if (_selectedPurchaseTreatment ==
          PurchaseTreatment.workshopConsumable) {
        _inventoryQtyController.text = '0';
        _minStockController.text = '0';
      } else if (_minStockController.text.trim().isEmpty ||
          _minStockController.text.trim() == '0') {
        _minStockController.text = '1';
      }

      if (value != ProductType.service) {
        _resetServiceWizardPreviewResult();
      }
    });

    _syncTabControllerForCurrentMode();

    if (wasService && value != ProductType.service) {
      unawaited(_loadSpecTemplate(_selectedCategoryId,
          productId: _existingProduct?.id));
    }

    if (value == ProductType.service) {
      if (_serviceProfiles.isEmpty && !_isLoadingServiceProfiles) {
        unawaited(_loadServiceBackboneData());
      }
      if (_selectedServiceProfile != null &&
          _descriptionController.text.trim().isEmpty) {
        _descriptionController.text = _defaultServiceClientDescription;
      }
      if (_skuController.text.trim().isEmpty) {
        unawaited(_generateSku(autoTriggered: true));
      }
      unawaited(_ensureServiceWizardPreviewSeedData());
    }
  }

  void _handleServiceProfileChanged(String? value) {
    final normalizedValue = value?.trim();
    final nextValue = (normalizedValue == null || normalizedValue.isEmpty)
        ? null
        : normalizedValue;
    final currentSku = _skuController.text.trim();
    final shouldRefreshSku =
        currentSku.isEmpty || _looksLikeGeneratedServiceSku(currentSku);

    setState(() => _selectedServiceProfileId = nextValue);
    _syncPreviewLocationForSelectedServiceProfile();
    _resetServiceWizardPreviewResult();

    if (_descriptionController.text.trim().isEmpty) {
      _descriptionController.text = _defaultServiceClientDescription;
    }
    if (_websiteDescriptionController.text.trim().isEmpty) {
      _websiteDescriptionController.text = _defaultServiceWebsiteDescription;
    }
    if (shouldRefreshSku) {
      unawaited(_generateSku(autoTriggered: true));
    }

    unawaited(_loadSelectedServiceWizardProfile());
  }

  void _applySuggestedServiceDescription() {
    final suggestion = _defaultServiceClientDescription;
    if (suggestion.isEmpty) {
      return;
    }

    setState(() {
      _descriptionController.text = suggestion;
    });
  }

  void _applySuggestedWebsiteDescription() {
    final suggestion = _defaultServiceWebsiteDescription;
    if (suggestion.isEmpty) {
      return;
    }

    setState(() {
      _websiteDescriptionController.text = suggestion;
    });
  }

  Bike? get _selectedWizardPreviewBike {
    final selectedId = _selectedWizardPreviewBikeId;
    if (selectedId == null || selectedId.isEmpty) {
      return null;
    }

    for (final bike in _wizardPreviewBikes) {
      if (bike.id == selectedId) {
        return bike;
      }
    }

    return null;
  }

  String? _normalizeNullableText(String value) {
    final normalized = value.trim();
    return normalized.isEmpty ? null : normalized;
  }

  List<String> _parseWebsiteSearchTerms(String value) {
    final seen = <String>{};
    final terms = <String>[];
    for (final raw in value.split(RegExp(r'[\n,;]+'))) {
      final term = raw.trim();
      if (term.isEmpty) continue;
      final key = term.toLowerCase();
      if (seen.add(key)) terms.add(term);
    }
    return terms.take(20).toList(growable: false);
  }

  bool _isBrakeServiceFamily(String? family) {
    return family == 'brake' || family == 'brakes';
  }

  bool _isDiscBrakeType(String? rawValue) {
    return rawValue == 'mechanical_disc' || rawValue == 'hydraulic_disc';
  }

  String _formatBrakeType(String rawValue) {
    switch (rawValue) {
      case 'rim':
        return 'llanta';
      case 'mechanical_disc':
        return 'disco mecánico';
      case 'hydraulic_disc':
        return 'disco hidráulico';
      case 'roller_brake':
        return 'roller brake';
      case 'drum_brake':
        return 'tambor';
      case 'coaster_brake':
        return 'contrapedal';
      case 'band_brake':
        return 'banda';
      default:
        return rawValue;
    }
  }

  String? _formatRimBrakeFamily(String? rawValue) {
    switch (rawValue) {
      case 'v_brake':
        return 'V-Brake';
      case 'cantilever':
        return 'Cantilever';
      case 'road_caliper_short_reach':
        return 'caliper ruta corto';
      case 'road_caliper_long_reach':
        return 'caliper ruta largo';
      case 'u_brake':
        return 'U-Brake';
      case 'rod_brake':
        return 'freno de varilla';
      case 'other':
        return 'otro sistema de llanta';
      case 'unknown':
        return 'familia de llanta no confirmada';
      default:
        return rawValue;
    }
  }

  String _formatBrakeSystemDetail(
    String? rawBrakeType,
    String? rawRimBrakeFamily,
  ) {
    if (rawBrakeType == null || rawBrakeType.isEmpty) {
      return 'desconocido';
    }

    if (rawBrakeType == 'rim') {
      final rimBrakeFamily = _formatRimBrakeFamily(rawRimBrakeFamily);
      if (rimBrakeFamily != null && rimBrakeFamily.isNotEmpty) {
        return 'de llanta ($rimBrakeFamily)';
      }
    }

    return _formatBrakeType(rawBrakeType);
  }

  String? _firstMatchingWizardOption(
    ServiceProfileQuestion? question,
    List<String> candidates,
  ) {
    if (question == null) {
      return null;
    }

    final options = question.options.map((option) => option.value).toSet();
    for (final candidate in candidates) {
      if (options.contains(candidate)) {
        return candidate;
      }
    }

    return null;
  }

  String? _wizardLocationAnswer(
    ServiceProfileQuestion? question,
    BikeMemoryLocation location,
  ) {
    switch (location) {
      case BikeMemoryLocation.front:
        return _firstMatchingWizardOption(
          question,
          const ['front', 'delantero'],
        );
      case BikeMemoryLocation.rear:
        return _firstMatchingWizardOption(
          question,
          const ['rear', 'trasero'],
        );
      case BikeMemoryLocation.left:
        return _firstMatchingWizardOption(
          question,
          const ['left', 'izquierdo'],
        );
      case BikeMemoryLocation.right:
        return _firstMatchingWizardOption(
          question,
          const ['right', 'derecho'],
        );
      case BikeMemoryLocation.center:
        return _firstMatchingWizardOption(
          question,
          const ['center', 'centro'],
        );
      case BikeMemoryLocation.none:
        return null;
    }
  }

  String? _mappedRimBrakeFamilyWizardAnswer(
    String? rawRimBrakeFamily,
    ServiceProfileQuestion? question,
  ) {
    if (question == null ||
        rawRimBrakeFamily == null ||
        rawRimBrakeFamily.isEmpty) {
      return null;
    }

    final hints = switch (rawRimBrakeFamily) {
      'v_brake' => const ['v-brake', 'v brake', 'vbrake'],
      'cantilever' => const ['cantilever', 'canti'],
      'road_caliper_short_reach' => const [
          'short reach',
          'caliper corto',
          'caliper',
          'ruta'
        ],
      'road_caliper_long_reach' => const [
          'long reach',
          'caliper largo',
          'caliper',
          'ruta'
        ],
      'u_brake' => const ['u-brake', 'u brake', 'ubrake'],
      'rod_brake' => const ['varilla', 'rod brake'],
      _ => const <String>[],
    };

    if (hints.isEmpty) {
      return null;
    }

    return _firstMatchingWizardOption(question, hints);
  }

  String? _mappedBrakeTypeWizardAnswer(
    String? rawBrakeType,
    String? rawRimBrakeFamily,
    ServiceProfileQuestion? question,
  ) {
    if (question == null || rawBrakeType == null || rawBrakeType.isEmpty) {
      return null;
    }

    switch (rawBrakeType) {
      case 'hydraulic_disc':
        return _firstMatchingWizardOption(question, const ['hidraulico']);
      case 'mechanical_disc':
        return _firstMatchingWizardOption(question, const ['mecanico']);
      case 'rim':
        final exactFamily = _mappedRimBrakeFamilyWizardAnswer(
          rawRimBrakeFamily,
          question,
        );
        if (exactFamily != null) {
          return exactFamily;
        }
        if (rawRimBrakeFamily == null ||
            rawRimBrakeFamily.isEmpty ||
            rawRimBrakeFamily == 'unknown') {
          final genericRim = _firstMatchingWizardOption(
            question,
            const ['llanta', 'rim'],
          );
          if (genericRim != null) {
            return genericRim;
          }
          return _firstMatchingWizardOption(question, const ['mecanico']);
        }
        return null;
      case 'roller_brake':
        return _firstMatchingWizardOption(question, const ['roller']);
      case 'drum_brake':
        return _firstMatchingWizardOption(question, const ['tambor', 'drum']);
      case 'coaster_brake':
        return _firstMatchingWizardOption(
          question,
          const ['contrapedal', 'coaster'],
        );
      case 'band_brake':
        return _firstMatchingWizardOption(question, const ['banda', 'band']);
      default:
        return null;
    }
  }

  String? _mappedMechanicalBrakeTypeWizardAnswer(
    String? rawBrakeType,
    String? rawRimBrakeFamily,
    ServiceProfileQuestion? question,
  ) {
    if (question == null || rawBrakeType == null || rawBrakeType.isEmpty) {
      return null;
    }

    switch (rawBrakeType) {
      case 'mechanical_disc':
        return _firstMatchingWizardOption(
          question,
          const ['disco_mec', 'mecanico'],
        );
      case 'rim':
        return _mappedRimBrakeFamilyWizardAnswer(rawRimBrakeFamily, question);
      default:
        return null;
    }
  }

  bool _needsRimBrakeFamilyConfirmation(
    String? rawBrakeType,
    String? rawRimBrakeFamily,
  ) {
    return rawBrakeType == 'rim' &&
        (rawRimBrakeFamily == null ||
            rawRimBrakeFamily.isEmpty ||
            rawRimBrakeFamily == 'unknown');
  }

  String? _mappedRotorSizeWizardAnswer(
    ServiceProfileQuestion? question,
    Map<String, dynamic> technicalValues,
    BikeMemoryLocation location,
  ) {
    if (question == null) {
      return null;
    }

    final rawValue = switch (location) {
      BikeMemoryLocation.front => technicalValues['frontRotorSizeMm'],
      BikeMemoryLocation.rear => technicalValues['rearRotorSizeMm'],
      _ => null,
    };
    if (rawValue == null) {
      return null;
    }

    final normalized = rawValue.toString().trim();
    return _firstMatchingWizardOption(question, [normalized]);
  }

  List<String>? _mappedDerailleursWizardAnswer(
    String? drivetrainConfig,
    ServiceProfileQuestion? question,
  ) {
    if (question == null || question.questionType != 'multi_select') {
      return null;
    }

    final normalized = drivetrainConfig?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      return null;
    }

    final options = question.options.map((option) => option.value).toSet();
    if (!(options.contains('front') && options.contains('rear'))) {
      return null;
    }

    if (normalized.startsWith('2x') || normalized.startsWith('3x')) {
      return const ['front', 'rear'];
    }

    return null;
  }

  String? _buildDrivetrainProfileHint(Map<String, dynamic> technicalValues) {
    final config = _normalizeNullableText(
      technicalValues['drivetrainConfig']?.toString() ?? '',
    );
    final speeds = _normalizeNullableText(
      technicalValues['drivetrainSpeeds']?.toString() ?? '',
    );

    final parts = <String>[];
    if (config != null) {
      parts.add(config);
    }
    if (speeds != null) {
      parts.add('${speeds}v');
    }

    if (parts.isEmpty) {
      return null;
    }

    return parts.join(' · ');
  }

  _ServiceWizardPreviewConfig? _buildServiceWizardPreviewConfig() {
    final profile = _selectedServiceWizardProfile;
    if (profile == null) {
      return null;
    }

    final bike = _selectedWizardPreviewBike;
    final technicalValues =
        _selectedWizardPreviewBikeProfile?.technicalValues ??
            const <String, dynamic>{};
    final questionsByKey = {
      for (final question in profile.questions) question.key: question,
    };
    final initialAnswers = ServiceWizardService.normalizeAnswersForProfile(
      profile,
      const <String, dynamic>{},
    );
    final hiddenQuestionKeys = <String>{};
    final questionOverrides = <String, ServiceWizardQuestionOverride>{};
    final diagnosisLinkedQuestionKeys = <String>{};
    ServiceWizardContextSummary? contextSummary;

    final wheelAnswer = _wizardLocationAnswer(
      questionsByKey['which_wheel'],
      _selectedWizardPreviewLocation,
    );
    if (wheelAnswer != null) {
      initialAnswers['which_wheel'] = wheelAnswer;
    }

    String? helperText;
    if (_isBrakeServiceFamily(profile.serviceFamily)) {
      diagnosisLinkedQuestionKeys
          .addAll(kDiagnosisLinkedBrakeWizardQuestionKeys);
      if (_selectedWizardPreviewLocation != BikeMemoryLocation.none) {
        hiddenQuestionKeys.add('which_wheel');
      }

      final rawBrakeType = technicalValues['brakeType']?.toString();
      final rawRimBrakeFamily = technicalValues['rimBrakeFamily']?.toString();
      questionOverrides['symptom'] = ServiceWizardQuestionOverride(
        label: 'Síntomas observados',
        helperText:
            'Usa la misma lista del diagnóstico del freno para que el preview replique la base estructurada del taller.',
        options: _serviceWizardPreviewBrakeSymptomOptions,
      );

      final bikeLabel = bike?.displayName ?? 'Sin bici seleccionada';
      final bikeTypeLabel = bike?.bikeType?.displayName;
      final targetLabel = switch (_selectedWizardPreviewLocation) {
        BikeMemoryLocation.front => 'Freno delantero',
        BikeMemoryLocation.rear => 'Freno trasero',
        _ => 'Servicio de freno',
      };
      final needsRimBrakeFamilyConfirmation =
          _needsRimBrakeFamilyConfirmation(rawBrakeType, rawRimBrakeFamily);
      contextSummary = ServiceWizardContextSummary(
        title: bikeLabel,
        subtitle: targetLabel,
        chips: [
          if (bikeTypeLabel != null && bikeTypeLabel.isNotEmpty)
            ServiceWizardContextChip(
              icon: Icons.directions_bike_outlined,
              label: 'Tipo de bici: $bikeTypeLabel',
            ),
          if (rawBrakeType != null && rawBrakeType.isNotEmpty)
            ServiceWizardContextChip(
              icon: Icons.tune_outlined,
              label: needsRimBrakeFamilyConfirmation
                  ? 'Freno confirmado: llanta · falta familia'
                  : 'Freno confirmado: ${_formatBrakeSystemDetail(rawBrakeType, rawRimBrakeFamily)}',
            ),
        ],
      );

      if (needsRimBrakeFamilyConfirmation) {
        final rimFamilyOptions = (questionsByKey['brake_type']?.options ??
                const <ServiceQuestionOption>[])
            .where(
              (option) => kRimBrakeFamilyOptionValues.contains(option.value),
            )
            .toList(growable: false);
        questionOverrides['brake_type'] = ServiceWizardQuestionOverride(
          label: 'Familia de freno de llanta',
          helperText:
              'La plataforma ya viene confirmada desde la ficha de la bici. Aquí solo falta precisar la familia exacta.',
          lockedSelection: const ServiceWizardLockedSelection(
            label: 'Tipo de freno (desde la bicicleta)',
            valueLabel: 'Llanta (rim)',
          ),
          options: rimFamilyOptions,
        );
      }

      final mappedBrakeType = _mappedBrakeTypeWizardAnswer(
        rawBrakeType,
        rawRimBrakeFamily,
        questionsByKey['brake_type'],
      );
      if (mappedBrakeType != null) {
        initialAnswers['brake_type'] = mappedBrakeType;
        if (!needsRimBrakeFamilyConfirmation) {
          hiddenQuestionKeys.add('brake_type');
        }
      }

      final mappedMechanicalBrakeType = _mappedMechanicalBrakeTypeWizardAnswer(
        rawBrakeType,
        rawRimBrakeFamily,
        questionsByKey['brake_type_mech'],
      );
      if (mappedMechanicalBrakeType != null) {
        initialAnswers['brake_type_mech'] = mappedMechanicalBrakeType;
        hiddenQuestionKeys.add('brake_type_mech');
      }

      if (!_isDiscBrakeType(rawBrakeType)) {
        initialAnswers.remove('rotor_size');
        hiddenQuestionKeys.add('rotor_size');
      } else {
        final rotorSize = _mappedRotorSizeWizardAnswer(
          questionsByKey['rotor_size'],
          technicalValues,
          _selectedWizardPreviewLocation,
        );
        if (rotorSize != null) {
          initialAnswers['rotor_size'] = rotorSize;
          hiddenQuestionKeys.add('rotor_size');
        }
      }

      if (_selectedWizardPreviewLocation == BikeMemoryLocation.front) {
        helperText = 'Se actualizará la ficha del freno delantero.';
      } else if (_selectedWizardPreviewLocation == BikeMemoryLocation.rear) {
        helperText = 'Se actualizará la ficha del freno trasero.';
      } else {
        helperText =
            'Para dejarlo ligado a una ficha concreta, usa “Aplica a” y marca Del. o Tras.';
      }

      if (rawBrakeType != null && !_isDiscBrakeType(rawBrakeType)) {
        if (needsRimBrakeFamilyConfirmation) {
          helperText =
              '$helperText La bici ya confirma plataforma llanta. Aquí solo falta precisar la familia exacta, y por eso no se muestran discos.';
        } else {
          final brakeDetail = _formatBrakeSystemDetail(
            rawBrakeType,
            rawRimBrakeFamily,
          );
          helperText =
              '$helperText La bici ya confirma freno $brakeDetail, así que el wizard no repite tipo ni discos.';
        }
      } else if (rawBrakeType != null && rawBrakeType.isNotEmpty) {
        helperText =
            '$helperText La bici ya confirma freno ${_formatBrakeType(rawBrakeType)}.';
      }

      helperText =
          '$helperText Los campos marcados como “Diagnóstico” comparten la misma base que usa la ficha estructurada del freno.';
    } else if (profile.serviceFamily == 'drivetrain') {
      final derailleurs = _mappedDerailleursWizardAnswer(
        technicalValues['drivetrainConfig']?.toString(),
        questionsByKey['derailleurs'],
      );
      if (derailleurs != null) {
        initialAnswers['derailleurs'] = derailleurs;
        hiddenQuestionKeys.add('derailleurs');
      }

      final drivetrainHint = _buildDrivetrainProfileHint(technicalValues);
      helperText = drivetrainHint == null
          ? 'Esta configuración puede actualizar la ficha técnica de transmisión de esta bicicleta.'
          : 'Esta configuración puede actualizar la ficha técnica de transmisión de esta bicicleta. El perfil upstream ya marca $drivetrainHint.';

      if (bike != null) {
        contextSummary = ServiceWizardContextSummary(
          title: bike.displayName,
          subtitle: 'Transmisión',
          chips: [
            if (bike.bikeType != null)
              ServiceWizardContextChip(
                icon: Icons.directions_bike_outlined,
                label: 'Tipo de bici: ${bike.bikeType!.displayName}',
              ),
            if (drivetrainHint != null)
              ServiceWizardContextChip(
                icon: Icons.settings_input_component_outlined,
                label: 'Perfil confirmado: $drivetrainHint',
              ),
          ],
        );
      }
    }

    return _ServiceWizardPreviewConfig(
      profile: profile,
      initialAnswers: initialAnswers,
      hiddenQuestionKeys: hiddenQuestionKeys,
      helperText: helperText,
      contextSummary: contextSummary,
      questionOverrides: questionOverrides,
      diagnosisLinkedQuestionKeys: diagnosisLinkedQuestionKeys,
    );
  }

  Set<BikeMemoryLocation> _resolvePreviewBrakeDiagnosisTargets(
    BikeMemoryLocation location,
    Map<String, dynamic> answers,
  ) {
    if (location == BikeMemoryLocation.front) {
      return {BikeMemoryLocation.front};
    }
    if (location == BikeMemoryLocation.rear) {
      return {BikeMemoryLocation.rear};
    }

    switch (canonicalBrakeWheelValueFromAnswers(answers)) {
      case 'front':
        return {BikeMemoryLocation.front};
      case 'rear':
        return {BikeMemoryLocation.rear};
      case 'both':
        return {BikeMemoryLocation.front, BikeMemoryLocation.rear};
      default:
        return {};
    }
  }

  String _resolveDiagnosisDestinationLabel(
    ServiceWizardProfile profile,
    Map<String, dynamic> answers,
  ) {
    if (_isBrakeServiceFamily(profile.serviceFamily)) {
      final targets = _resolvePreviewBrakeDiagnosisTargets(
        _selectedWizardPreviewLocation,
        answers,
      );
      if (targets.isEmpty) {
        return 'Sin target cerrado todavía. En el trabajo el wizard usará “Aplica a” para decidir si escribe en la ficha del freno delantero, trasero o ambas.';
      }
      if (targets.length == 2) {
        return 'Escribe sobre las fichas de diagnóstico front_brake y rear_brake.';
      }
      if (targets.contains(BikeMemoryLocation.front)) {
        return 'Escribe sobre la ficha de diagnóstico front_brake.';
      }
      return 'Escribe sobre la ficha de diagnóstico rear_brake.';
    }

    if (profile.serviceFamily == 'drivetrain') {
      return 'Escribe sobre la ficha de diagnóstico drivetrain, elevando estado y anexando nota guiada cuando corresponde.';
    }

    return 'No hay sincronización estructurada directa definida para este perfil.';
  }

  Future<void> _openServiceWizardPreviewTester() async {
    final config = _buildServiceWizardPreviewConfig();
    if (config == null) {
      return;
    }

    final productName = _nameController.text.trim().isEmpty
        ? _selectedServiceProfile?.name ?? 'Servicio'
        : _nameController.text.trim();

    final result = await showServiceWizardDialog(
      context,
      productName: productName,
      productIsService: true,
      profile: config.profile,
      initialAnswers: config.initialAnswers,
      contextSummary: config.contextSummary,
      helperText: config.helperText,
      hiddenQuestionKeys: config.hiddenQuestionKeys,
      questionOverrides: config.questionOverrides,
      diagnosisLinkedQuestionKeys: config.diagnosisLinkedQuestionKeys,
    );

    if (result == null || !mounted) {
      return;
    }

    setState(() {
      _lastServiceWizardPreviewResult = result;
    });
  }

  String _resolveWizardPreviewValueLabel(
    ServiceProfileQuestion question,
    dynamic value,
    _ServiceWizardPreviewConfig config,
  ) {
    if (value is bool) {
      return value ? 'Sí' : 'No';
    }

    final overrideOptions = config.questionOverrides[question.key]?.options;
    if (value is List) {
      return value
          .map(
            (raw) => _resolveWizardPreviewSingleValueLabel(
              question,
              raw.toString(),
              overrideOptions,
            ),
          )
          .join(', ');
    }

    return _resolveWizardPreviewSingleValueLabel(
      question,
      value.toString(),
      overrideOptions,
    );
  }

  String _resolveWizardPreviewSingleValueLabel(
    ServiceProfileQuestion question,
    String rawValue,
    List<ServiceQuestionOption>? overrideOptions,
  ) {
    if (overrideOptions != null) {
      for (final option in overrideOptions) {
        if (option.value == rawValue) {
          return option.label;
        }
      }
    }

    return ServiceWizardService.resolveLabel(question, rawValue);
  }

  String _hiddenWizardQuestionReason(String key) {
    switch (key) {
      case 'which_wheel':
        return 'La ubicación ya quedó fijada por el target del servicio.';
      case 'brake_type':
        return 'La bici ya confirmó la plataforma o la familia de freno.';
      case 'brake_type_mech':
        return 'La ficha técnica ya resolvió la variante mecánica.';
      case 'rotor_size':
        return 'No aplica para esta bici o ya viene resuelto desde el perfil upstream.';
      case 'derailleurs':
        return 'La configuración de transmisión ya se dedujo desde drivetrainConfig.';
      default:
        return 'La respuesta ya llega predefinida desde el backbone.';
    }
  }

  void _handlePurchaseTreatmentChanged(PurchaseTreatment value) {
    setState(() {
      _selectedPurchaseTreatment = value;
      if (value == PurchaseTreatment.workshopConsumable) {
        _inventoryQtyController.text = '0';
        _minStockController.text = '0';
      } else if (_selectedProductType != ProductType.service &&
          (_minStockController.text.trim().isEmpty ||
              _minStockController.text.trim() == '0')) {
        _minStockController.text = '1';
      }
    });
  }

  bool get _hasTaxClassification => _selectedTaxTreatment != null;

  void _showTaxClassificationRequired({
    String message =
        'Selecciona si el producto es afecto a IVA 19% o exento antes de publicarlo.',
  }) {
    setState(() => _showTaxTreatmentError = true);
    _tabController.animateTo(0);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.orange.shade800,
        ),
      );
  }

  bool get _isChildProduct => _existingProduct?.parentSetId != null;

  List<ProductSpecIssue> get _specIssues => _specTemplate == null
      ? const []
      : validateProductSpecDraft(
          template: _specTemplate!,
          values: _specValues,
          reference: _specReference,
          brand: _brandController.text,
          model: _modelController.text,
          manufacturerSku: _specManufacturerSkuController.text);

  String? get _specMemberSaveError {
    try {
      _specMemberDrafts?.buildCommand(
          parentTemplate: _specTemplate, parentValues: _specValues);
      return null;
    } on FormatException catch (error) {
      return error.message;
    }
  }

  void _adoptSavedSpecContext(Map<String, dynamic>? context, Product product) {
    if (context == null) return;
    final root = SpecEngineService.decodeProductSpecEditorContext(context);
    final members = decodeProductSpecMemberProfiles(context,
        expectedProductId: product.id, expectedRevision: product.specRevision);
    final referenceId = context['reference_id'] as String?;
    final reference = _specReference?.id == referenceId
        ? _specReference
        : _specReferences.where((r) => r.id == referenceId).firstOrNull;
    final values = Map<String, dynamic>.from(context['values'] as Map);
    _specTemplate = root.template;
    _specValues = values;
    _specReference = reference;
    _specMemberDrafts = ProductSpecMemberDrafts(members);
    _specMemberCollections = members.collections;
    _specRevision = members.revision;
    _specLoadError = null;
    _specDisplayGeneration++;
    _loadedSpecDraftKey =
        '${product.id}:${root.template?.id ?? 'unmapped:${product.categoryId}'}';
    _specBindingSource = context['binding_source'] as String?;
    _readSpecFactsApart(context);
    _specDrafts.clear();
    _specDraftReferences.clear();
    _manualSpecOverrideKeys.clear();
    _autoDerivedSpecValues
      ..clear()
      ..addAll({
        for (final key in context['catalog_keys'] as List? ?? [])
          if (reference?.facts.containsKey(key) == true)
            key as String: values[key]
      });
    _specFieldGuidance = const {};
  }

  Map<String, dynamic> _specSaveCommand() => {
        'p_is_new': _existingProduct == null,
        'p_template_id': _specTemplate?.id,
        'p_contract_version': _specTemplate?.contractVersion,
        'p_values': _specTemplate == null
            ? <String, dynamic>{}
            : SpecEngineService.buildFactPayload(
                _specTemplate!, _specValuesForPersistence()),
        'p_expected_revision': _specRevision,
        'p_expected_updated_at':
            _existingProduct?.updatedAt.toUtc().toIso8601String(),
        'p_reference_id': _specReference?.id,
        if (_specMemberDrafts != null)
          'p_member_profiles': _specMemberDrafts!.buildCommand(
              parentTemplate: _specTemplate, parentValues: _specValues),
      };

  Future<void> _saveProduct() async {
    if (!_isServiceForm && _specAuthority != null) {
      final tenant = await TenantService().getTenantId();
      if (!mounted) return;
      if (_specAuthority !=
          ErpAuthorityScopeKey.from(
              userId: Supabase.instance.client.auth.currentUser?.id,
              tenantId: tenant)) {
        _invalidateSpecAuthority();
      }
    }
    if (!_isServiceForm &&
        (_isLoadingSpecs ||
            _specLoadError != null ||
            _specMemberSaveError != null ||
            _specIssues.any((issue) => issue.blocking))) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_isLoadingSpecs
              ? 'Espera a que termine de cargar la ficha.'
              : _specLoadError ??
                  _specMemberSaveError ??
                  _specIssues.firstWhere((issue) => issue.blocking).message)));
      return;
    }
    if (!_hasTaxClassification && (_isPublished || _isGoogleMerchant)) {
      _showTaxClassificationRequired(
        message:
            'Para mantener la publicación web o Merchant debes definir IVA 19% o Exento. También puedes despublicar y guardar sin clasificar.',
      );
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo guardar. Revisa los campos marcados en rojo.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final wasWhatsappCatalog = _existingProduct?.isWhatsappCatalog ?? false;
    final requiresInventoryConversion = _requiresInventoryConversion;
    String? conversionReason;
    if (requiresInventoryConversion) {
      conversionReason = await _promptInventoryConversionReason();
      if (conversionReason == null) return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    debugPrint("[DIAGNOSTIC] _saveProduct: Save process started.");

    try {
      final tenantId = await TenantService().getTenantId();
      if (tenantId == null) {
        throw Exception('User does not have a tenant_id. Cannot proceed.');
      }

      String? finalImageUrl = _imageUrl;
      String? finalImageUrlOptimized = _imageUrlOptimized;
      String? finalWebsiteImageUrl = _websiteImageUrl;
      String? finalWebsiteImageUrlOptimized = _websiteImageUrlOptimized;

      // --- IMAGE UPLOAD WITH AUTO-OPTIMIZATION ---
      // Use the platform-agnostic bytes and name from the state.
      // Automatically creates both original + optimized WebP version.
      if (_selectedImageBytes != null && _selectedImageName != null) {
        final uploadResult =
            await ImageService.uploadProductImageWithOptimization(
          bytes: _selectedImageBytes!,
          fileName: _selectedImageName!,
        );
        finalImageUrl = uploadResult.originalUrl;
        finalImageUrlOptimized = uploadResult.optimizedUrl;
      }

      if (_selectedWebsiteImageBytes != null &&
          _selectedWebsiteImageName != null) {
        final uploadResult =
            await ImageService.uploadProductImageWithOptimization(
          bytes: _selectedWebsiteImageBytes!,
          fileName: _selectedWebsiteImageName!,
        );
        finalWebsiteImageUrl = uploadResult.originalUrl;
        finalWebsiteImageUrlOptimized = uploadResult.optimizedUrl;
      }

      final imageFingerprintForSave = _selectedImageBytes != null
          ? ProductImageFingerprintService.computeStorageJson(
              _selectedImageBytes!,
            )
          : ((finalImageUrl == null || finalImageUrl.trim().isEmpty) &&
                  (finalImageUrlOptimized == null ||
                      finalImageUrlOptimized.trim().isEmpty)
              ? null
              : _existingProduct?.imageFingerprint);

      // --- SAFEGUARD ---
      // Ensure only valid strings are passed to the model.
      final safeAdditionalImages =
          _additionalImages.whereType<String>().toList(growable: false);
      final safeWebsiteAdditionalImages =
          _websiteAdditionalImages.whereType<String>().toList(growable: false);

      if (_existingProduct == null && _usesAliExpressSkuSequence) {
        final supplier = _selectedSupplier;
        if (supplier == null) {
          throw StateError('Falta resolver el proveedor AliExpress.');
        }
        final reserved = await _inventoryService.reserveAliExpressSkus(
          count: 1,
          operationKey: _aliExpressSkuReservationOperationKey,
          supplierId: supplier.id,
          supplierName: supplier.name,
        );
        _skuController.text = reserved.single;
      }

      final name = _nameController.text.trim();
      final sku = _skuController.text.trim();
      final rawDescription = _descriptionController.text.trim();
      final rawWebsiteDescription = _websiteDescriptionController.text.trim();
      final rawWebsiteName = _websiteNameController.text.trim();
      final rawWebsitePrice = _websitePriceController.text.trim();
      final websiteSeoTitle =
          _normalizeNullableText(_websiteSeoTitleController.text);
      final websiteSeoDescription =
          _normalizeNullableText(_websiteSeoDescriptionController.text);
      final websiteSearchTerms =
          _parseWebsiteSearchTerms(_websiteSearchTermsController.text);
      final websiteMerchantTitle =
          _normalizeNullableText(_websiteMerchantTitleController.text);
      final websiteMerchantDescription =
          _normalizeNullableText(_websiteMerchantDescriptionController.text);
      final websiteMerchantBrand =
          _normalizeNullableText(_websiteMerchantBrandController.text);
      final websiteMerchantGtin =
          _normalizeNullableText(_websiteMerchantGtinController.text);
      final websiteMerchantMpn =
          _normalizeNullableText(_websiteMerchantMpnController.text);
      final websiteGoogleProductCategory =
          _normalizeNullableText(_websiteGoogleProductCategoryController.text);
      final whatsappCatalogTitle =
          _normalizeNullableText(_whatsappCatalogTitleController.text);
      final whatsappCatalogDescription =
          _normalizeNullableText(_whatsappCatalogDescriptionController.text);
      final rawWhatsappCatalogPrice =
          _whatsappCatalogPriceController.text.trim();
      final rawBrand = _brandController.text.trim();
      final rawModel = _modelController.text.trim();
      final potentialBrand = _selectedBrand ?? _matchBrandSelection();
      final categoryIdForSave = _selectedCategoryId;
      final supplierIdForSave =
          _isServiceForm ? _existingProduct?.supplierId : _selectedSupplierId;
      final supplierCodeForSave = _isServiceForm
          ? _existingProduct?.supplierCode
          : (_supplierCodeController.text.trim().isEmpty
              ? null
              : _supplierCodeController.text.trim());
      final normalizedBrandId = (() {
        if (_isServiceForm) return _existingProduct?.brandId;
        final candidate = potentialBrand?.id ?? _selectedBrandId;
        if (candidate == null) return null;
        final trimmed = candidate.trim();
        return trimmed.isEmpty ? null : trimmed;
      })();
      final normalizedBrandName = (() {
        if (_isServiceForm) return _existingProduct?.brand;
        if (potentialBrand != null) {
          final trimmed = potentialBrand.name.trim();
          return trimmed.isEmpty ? null : trimmed;
        }
        return rawBrand.isEmpty ? null : rawBrand;
      })();
      final normalizedModel = _isServiceForm
          ? _existingProduct?.model
          : (rawModel.isEmpty ? null : rawModel);
      final price =
          double.tryParse(_priceController.text.replaceAll(',', '.')) ?? 0;
      final websitePrice = rawWebsitePrice.isEmpty
          ? null
          : double.tryParse(rawWebsitePrice.replaceAll(',', '.'));
      final whatsappCatalogPrice = rawWhatsappCatalogPrice.isEmpty
          ? null
          : double.tryParse(rawWhatsappCatalogPrice.replaceAll(',', '.'));
      final cost =
          double.tryParse(_costController.text.replaceAll(',', '.')) ?? 0;
      final normalizedTaxRate = _selectedTaxTreatment?.normalizedRate;
      final tracksInventory = _tracksInventoryInForm;
      final inventoryQty = tracksInventory
          ? (_existingProduct != null
              ? _existingProduct!.inventoryQty
              : (int.tryParse(_inventoryQtyController.text.trim()) ?? 0))
          : 0;
      final minStockLevel = tracksInventory
          ? (int.tryParse(_minStockController.text.trim()) ?? 1)
          : 0;
      final existingMaxStock = _existingProduct?.maxStockLevel ?? 100;
      final maxStockLevel =
          tracksInventory ? (existingMaxStock > 0 ? existingMaxStock : 100) : 0;

      String? selectedCategoryName;
      for (final category in _categories) {
        if (category.id == categoryIdForSave) {
          selectedCategoryName = category.name;
          break;
        }
      }

      String? selectedSupplierName;
      for (final supplier in _suppliers) {
        if (supplier.id == supplierIdForSave) {
          selectedSupplierName = supplier.name;
          break;
        }
      }

      final normalizedGoogleMerchant =
          _isServiceForm ? false : _isGoogleMerchant;
      final normalizedWhatsappCatalog =
          _isServiceForm ? false : _isWhatsappCatalog;

      if (requiresInventoryConversion &&
          _existingProduct != null &&
          _existingProduct!.id != null &&
          conversionReason != null) {
        final convertedProduct =
            await _inventoryService.convertProductInventoryToNonStock(
          productId: _existingProduct!.id!,
          targetPurchaseTreatment: _selectedPurchaseTreatment,
          targetProductType: _selectedProductType,
          reason: conversionReason,
        );
        _existingProduct = convertedProduct;
        _inventoryQtyController.text = '0';
      }

      final baseProduct = _existingProduct ??
          Product(
            id: null,
            tenantId: tenantId,
            name: name,
            sku: sku,
            description: rawDescription.isEmpty ? null : rawDescription,
            websiteDescription:
                rawWebsiteDescription.isEmpty ? null : rawWebsiteDescription,
            websiteName: rawWebsiteName.isEmpty ? null : rawWebsiteName,
            websitePrice: websitePrice,
            websiteImageUrl: finalWebsiteImageUrl,
            websiteImageUrlOptimized: finalWebsiteImageUrlOptimized,
            websiteImageUrls: safeWebsiteAdditionalImages,
            websiteSeoTitle: websiteSeoTitle,
            websiteSeoDescription: websiteSeoDescription,
            websiteSearchTerms: websiteSearchTerms,
            websiteMerchantTitle: websiteMerchantTitle,
            websiteMerchantDescription: websiteMerchantDescription,
            websiteMerchantBrand: websiteMerchantBrand,
            websiteMerchantGtin: websiteMerchantGtin,
            websiteMerchantMpn: websiteMerchantMpn,
            websiteGoogleProductCategory: websiteGoogleProductCategory,
            isWhatsappCatalog: normalizedWhatsappCatalog,
            whatsappCatalogTitle: whatsappCatalogTitle,
            whatsappCatalogDescription: whatsappCatalogDescription,
            whatsappCatalogPrice: whatsappCatalogPrice,
            categoryId: categoryIdForSave,
            categoryName: selectedCategoryName,
            supplierId: supplierIdForSave,
            supplierName: selectedSupplierName,
            supplierCode: supplierCodeForSave,
            brandId: normalizedBrandId,
            brand: normalizedBrandName,
            model: normalizedModel,
            manufacturerSku: _specManufacturerSkuController.text.trim().isEmpty
                ? null
                : _specManufacturerSkuController.text.trim(),
            barcode: _barcodeController.text.trim().isEmpty
                ? null
                : _barcodeController.text.trim(),
            gtin: _gtinController.text.trim().isEmpty
                ? null
                : _gtinController.text.trim(),
            price: price,
            cost: cost,
            taxRate: normalizedTaxRate,
            inventoryQty: inventoryQty,
            minStockLevel: minStockLevel,
            maxStockLevel: maxStockLevel,
            imageUrl: finalImageUrl,
            imageUrlOptimized: finalImageUrlOptimized,
            imageFingerprint: imageFingerprintForSave,
            additionalImages: safeAdditionalImages,
            isActive: _isActive,
            isPublished: _isPublished,
            isGoogleMerchant: normalizedGoogleMerchant,
            purchaseTreatment: _selectedPurchaseTreatment,
            productType: _selectedProductType,
          );

      final product = baseProduct.copyWith(
        name: name,
        sku: sku,
        description: rawDescription.isEmpty ? null : rawDescription,
        websiteDescription:
            rawWebsiteDescription.isEmpty ? null : rawWebsiteDescription,
        websiteDescriptionHasValue: true,
        websiteName: rawWebsiteName.isEmpty ? null : rawWebsiteName,
        websiteNameHasValue: true,
        websitePrice: websitePrice,
        websitePriceHasValue: true,
        websiteImageUrl: finalWebsiteImageUrl,
        websiteImageUrlHasValue: true,
        websiteImageUrlOptimized: finalWebsiteImageUrlOptimized,
        websiteImageUrlOptimizedHasValue: true,
        websiteImageUrls: safeWebsiteAdditionalImages,
        websiteSeoTitle: websiteSeoTitle,
        websiteSeoTitleHasValue: true,
        websiteSeoDescription: websiteSeoDescription,
        websiteSeoDescriptionHasValue: true,
        websiteSearchTerms: websiteSearchTerms,
        websiteMerchantTitle: websiteMerchantTitle,
        websiteMerchantTitleHasValue: true,
        websiteMerchantDescription: websiteMerchantDescription,
        websiteMerchantDescriptionHasValue: true,
        websiteMerchantBrand: websiteMerchantBrand,
        websiteMerchantBrandHasValue: true,
        websiteMerchantGtin: websiteMerchantGtin,
        websiteMerchantGtinHasValue: true,
        websiteMerchantMpn: websiteMerchantMpn,
        websiteMerchantMpnHasValue: true,
        websiteGoogleProductCategory: websiteGoogleProductCategory,
        websiteGoogleProductCategoryHasValue: true,
        isWhatsappCatalog: normalizedWhatsappCatalog,
        whatsappCatalogTitle: whatsappCatalogTitle,
        whatsappCatalogTitleHasValue: true,
        whatsappCatalogDescription: whatsappCatalogDescription,
        whatsappCatalogDescriptionHasValue: true,
        whatsappCatalogPrice: whatsappCatalogPrice,
        whatsappCatalogPriceHasValue: true,
        categoryId: categoryIdForSave,
        categoryName: selectedCategoryName ?? baseProduct.categoryName,
        supplierId: supplierIdForSave,
        supplierName: selectedSupplierName ?? baseProduct.supplierName,
        supplierCode: supplierCodeForSave,
        brandId: normalizedBrandId,
        brandIdHasValue: true,
        brand: normalizedBrandName,
        brandHasValue: true,
        model: normalizedModel,
        manufacturerSku: _specManufacturerSkuController.text.trim().isEmpty
            ? null
            : _specManufacturerSkuController.text.trim(),
        manufacturerSkuHasValue: true,
        barcode: _barcodeController.text.trim().isEmpty
            ? null
            : _barcodeController.text.trim(),
        barcodeHasValue: true,
        gtin: _gtinController.text.trim().isEmpty
            ? null
            : _gtinController.text.trim(),
        gtinHasValue: true,
        price: price,
        cost: cost,
        taxRate: normalizedTaxRate,
        inventoryQty: inventoryQty,
        minStockLevel: minStockLevel,
        maxStockLevel: maxStockLevel,
        imageUrl: finalImageUrl,
        imageUrlHasValue: true,
        imageUrlOptimized: finalImageUrlOptimized,
        imageUrlOptimizedHasValue: true,
        imageFingerprint: imageFingerprintForSave,
        imageFingerprintHasValue: true,
        additionalImages: safeAdditionalImages,
        isActive: _isActive,
        isPublished: _isPublished,
        isGoogleMerchant: normalizedGoogleMerchant,
        purchaseTreatment: _selectedPurchaseTreatment,
        productType: _selectedProductType,
        // Set configuration
        isSet: _isSet,
        setType: _setType?.name,
        updatedAt: DateTime.now(),
      );

      Product savedProduct;
      if (_isSet) {
        if (_setComponents.isEmpty) {
          throw StateError('Define al menos un componente para el juego.');
        }
        final parentPayload = product.toJson(includeNulls: true)
          ..remove('tenant_id')
          ..remove('inventory_qty')
          ..remove('stock_quantity')
          ..remove('track_stock')
          ..remove('is_service')
          ..remove('is_set')
          ..remove('parent_set_id')
          ..remove('component_label')
          ..remove('component_position')
          ..remove('created_at')
          ..remove('updated_at');
        if (_existingProduct?.id != null) {
          parentPayload['id'] = _existingProduct!.id;
          parentPayload['expected_updated_at'] =
              _existingProduct!.updatedAt.toUtc().toIso8601String();
        } else {
          parentPayload.remove('id');
        }

        final componentPayloads = _setComponents.map((component) {
          return <String, dynamic>{
            if (component.productId != null) 'id': component.productId,
            'sku': component.generateSku(product.sku),
            'name': component.name.trim().isEmpty
                ? '${product.name} - ${component.label.trim()}'
                : component.name.trim(),
            'label': component.label.trim(),
            'position': component.position,
            'quantity_in_set': component.quantityInSet,
            'price': component.price,
            'cost': component.cost,
            if (component.costRatio != null) 'cost_ratio': component.costRatio,
            if (component.priceRatio != null)
              'price_ratio': component.priceRatio,
          };
        }).toList(growable: false);

        final receipt =
            await _inventoryService.saveProductSetAggregateWithContext(
          parent: parentPayload,
          components: componentPayloads,
          operationKey: _productSetSaveOperationKey,
          specCommand: _specSaveCommand(),
        );
        final aggregate = receipt.aggregate;
        savedProduct = aggregate.parent;
        _adoptSavedSpecContext(receipt.editorContext, savedProduct);
        _existingProduct = savedProduct;
        // The same key is retained on rejection or an unknown acknowledgement,
        // but a confirmed receipt starts a fresh edit operation.
        _productSetSaveOperationKey =
            'product-set-form-${DateTime.now().microsecondsSinceEpoch}';
        _fullSetsAvailable = aggregate.composition.fullSetsAvailable;
        _inventoryQtyController.text = _fullSetsAvailable.toString();
        _setComponents = aggregate.composition.components.map((component) {
          return SetComponentDraft(
            productId: component.id,
            label: component.label,
            name: component.name,
            skuSuffix: _componentSkuSuffix(
              parentSku: savedProduct.sku,
              componentSku: component.sku,
            ),
            position: component.position,
            quantityInSet: component.quantityInSet,
            costRatio: component.costRatio,
            priceRatio: component.priceRatio,
            cost: component.cost,
            price: component.price,
          );
        }).toList(growable: false);
      } else if (!_isServiceForm) {
        final receipt = await _inventoryService.saveProductWithSpecsAndContext(
            product: product,
            specCommand: _specSaveCommand(),
            operationKey: _productSpecOperationKey);
        savedProduct = receipt.product;
        _adoptSavedSpecContext(receipt.editorContext, savedProduct);
        _productSpecOperationKey =
            'product-spec-${DateTime.now().microsecondsSinceEpoch}';
      } else if (_existingProduct != null) {
        savedProduct = await _inventoryService.updateProduct(product);
      } else {
        savedProduct = await _inventoryService.createProduct(product);
      }

      _specRevision = savedProduct.specRevision;
      _existingProduct = savedProduct;
      if (savedProduct.id != null) {
        await _syncServiceProfileMapping(
          tenantId: tenantId,
          productId: savedProduct.id!,
        );
      }

      // Por qué salió de la web, elegido en «Publicado en la tienda online»:
      // el guardado lo ocultó y el motivo se anota después (20261211234500).
      final hiddenReason = _pendingWebHiddenReason;
      if (hiddenReason != null &&
          savedProduct.id != null &&
          !savedProduct.isPublished) {
        try {
          await CatalogWebService().noteHiddenReason(
            tenantId: tenantId,
            productId: savedProduct.id!,
            reason: hiddenReason,
          );
          _pendingWebHiddenReason = null;
        } catch (error, stackTrace) {
          ErrorReportingService.report(
            'Error anotando por qué salió de la web: $error',
            stackTrace,
          );
        }
      }

      // «Cuando no hay stock» va con el producto: recién creado, ya tiene id.
      final onOrderChange = _tracksInventoryInForm ? _onOrderChange : null;
      if (onOrderChange != null && savedProduct.id != null) {
        try {
          _onOrderSaved =
              await _onOrderService.save(savedProduct.id!, onOrderChange);
        } catch (error, stackTrace) {
          ErrorReportingService.report(
            'Error guardando «Cuando no hay stock»: $error',
            stackTrace,
          );
          if (!mounted) return;
          _notifySharedInventory();
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Producto guardado, pero no se guardó «Cuando no '
                'hay stock». Inténtalo de nuevo.'),
            backgroundColor: Colors.red,
          ));
          return;
        }
      }

      WhatsAppCatalogSyncResult? whatsappSyncResult;
      String? whatsappSyncError;
      final shouldSyncWhatsappCatalog = !_isServiceForm &&
          savedProduct.id != null &&
          (savedProduct.isWhatsappCatalog || wasWhatsappCatalog);
      if (shouldSyncWhatsappCatalog) {
        try {
          whatsappSyncResult =
              await WhatsAppCatalogSyncService().syncProduct(savedProduct.id!);
        } catch (error, stackTrace) {
          whatsappSyncError = error.toString().replaceFirst('Exception: ', '');
          ErrorReportingService.report(
            'Error sincronizando catálogo WhatsApp: $error',
            stackTrace,
          );
        }
      }

      _notifySharedInventory();
      // Guardado: el borrador ya no tiene nada que ofrecer, aunque la
      // persona haya cerrado la ficha mientras se guardaba.
      unawaited(FormDraftScope.forget(_productDraftKey));
      _draft.currentState?.markSaved();

      if (!mounted) return;
      if (whatsappSyncError != null) {
        _existingProduct = savedProduct;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Producto guardado, pero no se pudo sincronizar con WhatsApp: '
              '$whatsappSyncError',
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      final whatsappSuccessMessage = whatsappSyncResult == null
          ? ''
          : whatsappSyncResult.wasRemoved
              ? ' y retirado de WhatsApp'
              : whatsappSyncResult.isCustomerVisible
                  ? ' y visible en WhatsApp'
                  : whatsappSyncResult.isUnderReview
                      ? ' y enviado a WhatsApp (en revisión)'
                      : whatsappSyncResult.wasPublished
                          ? ' y enviado a WhatsApp'
                          : '';
      if (whatsappSyncResult?.syncStatus != null) {
        _whatsappStatusOverride = whatsappSyncResult!.syncStatus;
        _whatsappReviewOverride = whatsappSyncResult.whatsappReview;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _existingProduct != null
                ? 'Producto actualizado con éxito$whatsappSuccessMessage'
                : 'Producto creado con éxito$whatsappSuccessMessage',
          ),
          backgroundColor: Colors.green,
        ),
      );

      widget.onSaved?.call(savedProduct);
      // Use Navigator.pop() instead of context.pop() to work in dialogs
      Navigator.of(context).pop(true);
    } catch (e, stackTrace) {
      // Log to console immediately
      print('🔴🔴🔴 PRODUCT SAVE ERROR 🔴🔴🔴');
      print('Error: $e');
      print('Error Type: ${e.runtimeType}');
      print('Stack Trace:');
      print(stackTrace.toString());

      // Save error for display
      setState(() {
        _lastError = e.toString();
        _lastStackTrace = stackTrace.toString();
      });
      ErrorReportingService.report('Error guardando producto: $e', stackTrace);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e is PostgrestException
              ? (productSpecServerIssues(e.details).isEmpty
                  ? e.message
                  : productSpecServerIssues(e.details)
                      .map((issue) => productSpecIssueMessage(
                          issue, _specTemplate, _specValues,
                          memberContext: _specIssueMemberContext))
                      .join('\n'))
              : 'No se pudo guardar el producto. Tus respuestas se conservan.'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _notifySharedInventory() {
    try {
      final shared = context.read<shared_inventory.InventoryService>();
      unawaited(shared.refresh());
    } catch (_) {
      // Ignored: shared inventory not available in certain contexts.
    }
  }

  ProductSpecIssueContext? _specIssueMemberContext(String id) {
    final members =
        _specMemberDrafts?.active ?? const <ProductSpecMemberDraft>[];
    final index = members.indexWhere((member) => member.id == id);
    if (index < 0) return null;
    final member = members[index];
    final identity = [
      member.identity['identity_brand'],
      member.identity['identity_model']
    ].whereType<String>().join(' ');
    return ProductSpecIssueContext(
        label: 'Pieza ${index + 1}${identity.isEmpty ? '' : ' · $identity'}',
        template: member.template,
        values: member.values);
  }

  /// Confirms and removes the product: deleted if it has no history,
  /// archived (inactive) if it has (`InventoryService.removeProduct`).
  Future<void> _confirmDeleteProduct() async {
    final product = _existingProduct;
    if (product == null || product.id == null) return;

    // Check if this is a set with components
    final components = await _inventoryService.getSetComponents(product.id!);
    final hasComponents = components.isNotEmpty;
    if (!mounted) return;

    final choice = await showDialog<_ProductRemovalChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          product.isService ? '¿Eliminar servicio?' : '¿Eliminar producto?',
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(
            '${ProductRemoval.confirmation(product.name)}'
            '${hasComponents ? '\n\nEste set tiene ${components.length} '
                'componentes: puedes quitarlos junto con el set o dejarlos '
                'sueltos.' : ''}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          if (hasComponents)
            TextButton(
              onPressed: () => Navigator.of(context)
                  .pop(_ProductRemovalChoice.withComponents),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: const Text('Eliminar set y componentes'),
            ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_ProductRemovalChoice.productOnly),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(hasComponents ? 'Solo eliminar set' : 'Eliminar'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;

    try {
      var archivedComponents = 0;
      if (choice == _ProductRemovalChoice.withComponents) {
        for (final component in components) {
          if (component.id == null) continue;
          final removal = await _inventoryService.removeProduct(component.id!);
          if (removal.archived) archivedComponents++;
        }
      }
      final removal = await _inventoryService.removeProduct(product.id!);
      _notifySharedInventory();
      if (!mounted) return;

      final componentNote = archivedComponents == 0
          ? ''
          : archivedComponents == 1
              ? ' Un componente quedó inactivo por tener historia.'
              : ' $archivedComponents componentes quedaron inactivos por '
                  'tener historia.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${removal.message(name: product.name, isService: product.isService)}'
            '$componentNote',
          ),
          duration: removal.archived || archivedComponents > 0
              ? const Duration(seconds: 6)
              : const Duration(seconds: 4),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('[DELETE] ${product.id}: $e');
      if (!mounted) return;
      final scheme = Theme.of(context).colorScheme;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: scheme.error,
          content: Text(
            'No se pudo eliminar «${product.name}». Revisa la conexión e '
            'intenta de nuevo.',
            style: TextStyle(color: scheme.onError),
          ),
        ),
      );
    }
  }

  /// Lo escrito queda en el equipo hasta guardarlo (2026-11-04). Un producto
  /// nuevo que viene de una factura lleva su código: el borrador de uno no se
  /// ofrece en otro.
  final _draft = GlobalKey<FormDraftScopeState>();

  String get _productDraftKey {
    if (widget.productId != null) return 'producto:${widget.productId}';
    final seed = (widget.initialSupplierCode ??
            widget.initialSku ??
            widget.initialName ??
            '')
        .trim();
    return seed.isEmpty ? 'producto:nuevo' : 'producto:nuevo:$seed';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final form = _isLoading
        ? const Center(child: BrandedLoading())
        : Column(
            children: [
              // Debug error banner
              if (_lastError != null)
                Container(
                  width: double.infinity,
                  color: Colors.red,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ERROR:',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                      SelectableText(_lastError!,
                          style: const TextStyle(color: Colors.white)),
                      const SizedBox(height: 8),
                      const Text('STACK:',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 10)),
                      SelectableText(_lastStackTrace ?? '',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 8)),
                    ],
                  ),
                ),
              _buildHeader(theme),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: _buildForm(theme),
                ),
              ),
            ],
          );

    final content = FormDraftScope(
      key: _draft,
      draftKey: _productDraftKey,
      ready: !_isLoading,
      child: form,
    );

    // No ERP frame inside a dialog
    if (widget.showInDialog) {
      return content;
    }

    return ErpFrame(child: content);
  }

  Widget _buildHeader(ThemeData theme) {
    final openedForWebsite =
        widget.initialSection == ProductFormSection.website;
    final title = _existingProduct != null
        ? openedForWebsite
            ? 'Editar página web del producto'
            : 'Editar producto'
        : 'Nuevo producto';
    // Qué producto es; lo que hace la pantalla ya lo dice su título.
    final description =
        (_existingProduct?.name ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final closeIcon = widget.showInDialog ? Icons.close : Icons.arrow_back;
    final closeTooltip = widget.showInDialog ? 'Cerrar' : 'Volver';
    final isMobile = MediaQuery.of(context).size.width < 600;

    if (isMobile) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: Icon(closeIcon),
                  tooltip: closeTooltip,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (_existingProduct != null)
                  IconButton(
                    onPressed: _isSaving ? null : _confirmDeleteProduct,
                    icon: const Icon(
                      Icons.delete_outline,
                      semanticLabel: 'Eliminar producto',
                    ),
                    tooltip: 'Eliminar producto',
                    color: theme.colorScheme.error,
                  ),
              ],
            ),
            if (description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.percent,
                            size: 16, color: theme.colorScheme.primary),
                        const SizedBox(width: 6),
                        Text(
                          'Margen ${_marginPercentage.toStringAsFixed(1)}%',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                AppButton(
                  text: 'Guardar',
                  icon: Icons.save_outlined,
                  onPressed: _isSaving ? null : _saveProduct,
                  isLoading: _isSaving,
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(closeIcon),
            tooltip: closeTooltip,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              children: [
                Icon(Icons.percent, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text(
                  'Margen ${_marginPercentage.toStringAsFixed(1)}%',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          // Delete button - only for existing products
          if (_existingProduct != null) ...[
            IconButton(
              onPressed: _isSaving ? null : _confirmDeleteProduct,
              icon: const Icon(
                Icons.delete_outline,
                semanticLabel: 'Eliminar producto',
              ),
              tooltip: 'Eliminar producto',
              color: theme.colorScheme.error,
            ),
            const SizedBox(width: 8),
          ],
          AppButton(
            text: 'Guardar',
            icon: Icons.save_outlined,
            onPressed: _isSaving ? null : _saveProduct,
            isLoading: _isSaving,
          ),
        ],
      ),
    );
  }

  Widget _buildForm(ThemeData theme) {
    return Form(
      key: _formKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth > 1080;
          final tabBar = Container(
            color: theme.colorScheme.surface,
            margin: const EdgeInsets.only(bottom: 16),
            child: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: theme.colorScheme.primary,
              unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
              indicatorSize: TabBarIndicatorSize.label,
              tabs: [
                const Tab(
                  icon: Icon(Icons.edit_note),
                  text: 'Detalles Generales',
                ),
                const Tab(
                  icon: Icon(Icons.language),
                  text: 'Tienda Online',
                ),
                Tab(
                  icon: Icon(
                    _isServiceForm ? Icons.alt_route_outlined : Icons.tune,
                  ),
                  text:
                      _isServiceForm ? 'Workflow de Servicio' : 'Ficha Técnica',
                ),
                if (_isServiceForm)
                  const Tab(
                    icon: Icon(Icons.playlist_add_check_circle_outlined),
                    text: 'Wizard y Diagnóstico',
                  ),
              ],
            ),
          );

          final leftContent = ListenableBuilder(
            listenable: _tabController,
            builder: (context, _) {
              final goingRight = _tabController.index >= _prevTabIndex;
              final Widget tabView;
              switch (_tabController.index) {
                case 0:
                  tabView = SingleChildScrollView(
                    key: const ValueKey(0),
                    padding: const EdgeInsets.only(bottom: 100),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildGeneralTabLeft(theme),
                        // On narrow screens, sidebar cards appear inline
                        if (!isWide) ...[
                          const SizedBox(height: 16),
                          _buildRightSidebar(theme),
                        ],
                      ],
                    ),
                  );
                case 1:
                  tabView = _buildWebsiteTab(theme, key: const ValueKey(1));
                case 2:
                  tabView = _isServiceForm
                      ? _buildServiceWorkflowTab(
                          theme,
                          key: const ValueKey(2),
                        )
                      : _buildSpecTab(theme,
                          key: const ValueKey(2), inlineGuide: !isWide);
                case 3:
                  tabView = _buildServiceWizardPreviewTab(
                    theme,
                    key: const ValueKey(3),
                  );
                default:
                  tabView = const SizedBox.shrink(key: ValueKey(-1));
              }
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: Alignment.topLeft,
                  children: [
                    ...previousChildren,
                    if (currentChild != null) currentChild,
                  ],
                ),
                transitionBuilder: (child, animation) {
                  final isEntering =
                      child.key == ValueKey(_tabController.index);
                  final slideIn = Tween<Offset>(
                    begin: isEntering
                        ? Offset(goingRight ? 0.06 : -0.06, 0)
                        : Offset(goingRight ? -0.06 : 0.06, 0),
                    end: Offset.zero,
                  ).animate(CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ));
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(position: slideIn, child: child),
                  );
                },
                child: tabView,
              );
            },
          );

          if (isWide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      tabBar,
                      Expanded(child: leftContent),
                    ],
                  ),
                ),
                const SizedBox(width: 24),
                SizedBox(
                  width: 360,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 100),
                    child: _buildRightSidebar(theme),
                  ),
                ),
              ],
            );
          }

          // Narrow layout: everything stacked, right sidebar inside general tab
          return Column(
            children: [
              tabBar,
              Expanded(child: leftContent),
            ],
          );
        },
      ),
    );
  }

  /// Right sidebar — always visible on wide screens (images, inventory, status).
  Widget _buildRightSidebar(ThemeData theme) {
    return Column(
      children: [
        // The hub measure guide stays beside the sheet while it scrolls.
        ListenableBuilder(
          listenable: _tabController,
          builder: (context, _) {
            if (_tabController.index != 2 || !_hubGuideVisible) {
              return const SizedBox.shrink();
            }
            return Column(children: [
              _buildHubGuideCard(theme),
              const SizedBox(height: 16),
            ]);
          },
        ),
        if (_isServiceForm) ...[
          _buildSectionCard(
            theme,
            icon: Icons.alt_route_outlined,
            title: 'Backbone del servicio',
            children: _buildServiceBackboneFields(theme, compact: true),
          ),
          const SizedBox(height: 16),
        ],
        _buildSectionCard(
          theme,
          icon: Icons.image_outlined,
          title: 'Imágenes',
          children: _buildMediaFields(theme),
        ),
        if (_tracksInventoryInForm) ...[
          const SizedBox(height: 16),
          _buildSectionCard(
            theme,
            icon: Icons.inventory_outlined,
            title: 'Inventario',
            children: _buildInventoryFields(theme),
          ),
        ],
        const SizedBox(height: 16),
        _buildSectionCard(
          theme,
          icon: Icons.settings_outlined,
          title: 'Estado y visibilidad',
          children: _buildStatusFields(theme),
        ),
      ],
    );
  }

  /// Left column content for the General tab (wide layout).
  /// On narrow screens this includes the sidebar cards too (via [_buildGeneralTab]).
  Widget _buildGeneralTabLeft(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Child Product Banner
        if (_isChildProduct)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: theme.colorScheme.tertiary),
            ),
            child: Row(
              children: [
                Icon(Icons.extension,
                    color: theme.colorScheme.onTertiaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Componente de Set',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: theme.colorScheme.onTertiaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Este producto es parte de un set (${_existingProduct?.componentLabel ?? "Componente"}).',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        _buildSectionCard(
          theme,
          icon: Icons.description_outlined,
          title:
              _isServiceForm ? 'Identidad del servicio' : 'Información básica',
          children: _buildBasicInfoFields(theme),
        ),
        const SizedBox(height: 16),
        _buildSectionCard(
          theme,
          icon: Icons.attach_money_outlined,
          title: _isServiceForm ? 'Tarifa y margen' : 'Precios y márgenes',
          children: _buildPricingFields(theme),
        ),
        const SizedBox(height: 16),
        _buildSectionCard(
          theme,
          icon: Icons.text_snippet_outlined,
          title: _isServiceForm
              ? 'Descripción facturable del servicio'
              : 'Descripción del producto',
          children: _buildDescriptionFields(theme),
        ),
        if (_isServiceForm) ...[
          const SizedBox(height: 16),
          _buildSectionCard(
            theme,
            icon: Icons.account_tree_outlined,
            title: 'Resumen estructurado',
            children: _buildServiceSummaryFields(theme),
          ),
        ],
        // Las otras tallas y colores de lo mismo, en una sola ficha de la
        // tienda (20261120230000). Un producto nuevo se agrupa al guardarlo.
        if (!_isServiceForm && !_isChildProduct) ...[
          const SizedBox(height: 16),
          _buildSectionCard(
            theme,
            icon: Icons.layers_outlined,
            title: 'Modelo y variantes',
            children: [_buildProductModelSection(theme)],
          ),
        ],
        // Only show set configuration for products, not services AND not child products
        if (_tracksInventoryInForm && !_isChildProduct) ...[
          const SizedBox(height: 16),
          _buildSectionCard(
            theme,
            icon: Icons.inventory_2_outlined,
            title: 'Juego',
            children: _buildSetConfigurationFields(theme),
          ),
        ],
      ],
    );
  }

  Widget _buildServiceWorkflowTab(ThemeData theme, {Key? key}) {
    return SingleChildScrollView(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionCard(
            theme,
            icon: Icons.alt_route_outlined,
            title: 'Mapa del backbone',
            children: _buildServiceBackboneFields(theme),
          ),
          const SizedBox(height: 16),
          _buildSectionCard(
            theme,
            icon: Icons.summarize_outlined,
            title: 'Resumen cliente e interno',
            children: _buildServiceSummaryFields(theme),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildServiceBackboneFields(
    ThemeData theme, {
    bool compact = false,
  }) {
    if (_isLoadingServiceProfiles && _serviceProfiles.isEmpty) {
      return const [LinearProgressIndicator(minHeight: 2)];
    }

    final profile = _selectedServiceProfile;
    if (profile == null) {
      return [
        Text(
          compact
              ? 'Selecciona un perfil estructurado para que este servicio deje de comportarse como un producto genérico.'
              : 'Selecciona un perfil estructurado en Detalles Generales. Eso conecta el servicio con el wizard, el targeting técnico y los resúmenes que reutiliza el taller.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
      ];
    }

    return [
      Text(
        compact
            ? 'Este servicio ya está vinculado al backbone operativo del taller.'
            : 'El servicio se comportará como una operación estructurada: perfil, target técnico y downstream del taller quedan alineados desde este formulario.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 12),
      _buildServiceFlowNode(
        theme,
        icon: Icons.sell_outlined,
        title: 'Servicio facturable',
        body: _nameController.text.trim().isEmpty
            ? 'Usa un nombre corto y cobrable.'
            : '${_nameController.text.trim()} · ${_skuController.text.trim().isEmpty ? 'Sin código' : _skuController.text.trim()}',
      ),
      _buildServiceFlowArrow(theme),
      _buildServiceFlowNode(
        theme,
        icon: Icons.hub_outlined,
        title: 'Perfil estructurado',
        body: '${profile.name} (${profile.key})',
        chips: [
          _serviceFamilyLabel(profile.serviceFamily),
          if ((profile.targetFamily ?? '').isNotEmpty)
            'Target: ${_serviceFamilyLabel(profile.targetFamily)}',
        ],
      ),
      _buildServiceFlowArrow(theme),
      _buildServiceFlowNode(
        theme,
        icon: Icons.filter_alt_outlined,
        title: 'Target técnico',
        body:
            '${_serviceFamilyLabel(profile.targetFamily ?? profile.serviceFamily)} · ${_servicePositionModeLabel(profile.targetPositionMode)}',
      ),
      _buildServiceFlowArrow(theme),
      _buildServiceFlowNode(
        theme,
        icon: Icons.construction_outlined,
        title: 'Downstream del taller',
        body:
            'Wizard guiado, diagnosis reutilizable, mechanic_job_items y resumen de factura.',
      ),
    ];
  }

  List<Widget> _buildServiceSummaryFields(ThemeData theme) {
    final clientSummary = _defaultServiceClientDescription;
    final mechanicSummary = _defaultServiceMechanicSummary;

    return [
      Text(
        'El resumen cliente debe ser corto y cobrable. El resumen interno puede retener más semántica técnica para el wizard y el equipo del taller.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 12),
      _buildServiceSummaryPreview(
        theme,
        label: 'Resumen sugerido para cliente / factura',
        value: clientSummary.isEmpty ? 'Aún no hay sugerencia.' : clientSummary,
      ),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed:
              clientSummary.isEmpty ? null : _applySuggestedServiceDescription,
          icon: const Icon(Icons.assignment_outlined),
          label: const Text('Usar resumen cliente'),
        ),
      ),
      const SizedBox(height: 16),
      _buildServiceSummaryPreview(
        theme,
        label: 'Resumen interno / operativo',
        value: mechanicSummary.isEmpty
            ? 'Aún no hay sugerencia.'
            : mechanicSummary,
      ),
      const SizedBox(height: 10),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: _defaultServiceWebsiteDescription.isEmpty
              ? null
              : _applySuggestedWebsiteDescription,
          icon: const Icon(Icons.language_outlined),
          label: const Text('Usar texto base en web'),
        ),
      ),
    ];
  }

  Widget _buildServiceFlowArrow(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const SizedBox(width: 16),
          Icon(
            Icons.south,
            size: 18,
            color: theme.colorScheme.primary,
          ),
        ],
      ),
    );
  }

  Widget _buildServiceFlowNode(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required String body,
    List<String> chips = const [],
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color:
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: chips
                  .map(
                    (chip) => Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(chip),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildServiceSummaryPreview(
    ThemeData theme, {
    required String label,
    required String value,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _buildServiceWizardPreviewTab(ThemeData theme, {Key? key}) {
    final previewConfig = _buildServiceWizardPreviewConfig();
    final profile = _selectedServiceWizardProfile;
    final previewAnswers = _lastServiceWizardPreviewResult?.answers ??
        previewConfig?.initialAnswers ??
        const <String, dynamic>{};

    return SingleChildScrollView(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionCard(
            theme,
            icon: Icons.play_arrow_outlined,
            title: 'Tester del wizard',
            children: _buildServiceWizardTesterFields(theme),
          ),
          const SizedBox(height: 16),
          _buildSectionCard(
            theme,
            icon: Icons.view_quilt_outlined,
            title: 'Comportamiento esperado',
            children: _buildServiceWizardBehaviorFields(
              theme,
              previewConfig: previewConfig,
            ),
          ),
          const SizedBox(height: 16),
          _buildSectionCard(
            theme,
            icon: Icons.account_tree_outlined,
            title: 'Semántica del backbone',
            children: _buildServiceBackboneSemanticsFields(
              theme,
              profile: profile,
              previewConfig: previewConfig,
            ),
          ),
          const SizedBox(height: 16),
          _buildSectionCard(
            theme,
            icon: Icons.sync_alt_outlined,
            title: 'Vinculación con diagnóstico',
            children: _buildServiceDiagnosisLinkFields(
              theme,
              profile: profile,
              previewConfig: previewConfig,
              previewAnswers: previewAnswers,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildServiceWizardTesterFields(ThemeData theme) {
    final selectedBike = _selectedWizardPreviewBike;
    final selectedProfile = _selectedServiceProfile;

    return [
      Text(
        'Este tester no guarda nada. Simula cómo abrirá el wizard dentro de un trabajo usando el perfil estructurado del servicio y, si eliges una bici, la verdad upstream de esa bicicleta.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 16),
      if (_isLoadingWizardPreviewBikes ||
          _isLoadingWizardPreviewBikeProfile ||
          _isLoadingSelectedServiceWizardProfile)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: LinearProgressIndicator(minHeight: 2),
        ),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          SizedBox(
            width: 280,
            child: CustomerPickerField(
              label: 'Cliente para la simulación',
              helper: 'Opcional. Filtra las bicicletas del tester.',
              value: _selectedWizardPreviewCustomer?.name,
              activeOnly: true,
              onChanged: _handleWizardPreviewCustomerChanged,
            ),
          ),
          SizedBox(
            width: 320,
            child: DropdownButtonFormField<String>(
              initialValue: _selectedWizardPreviewBikeId,
              decoration: InputDecoration(
                labelText: 'Bicicleta del cliente',
                helperText: _selectedWizardPreviewCustomerId == null
                    ? 'Selecciona un cliente para cargar sus bicicletas.'
                    : 'Sin bici = wizard genérico; con bici = preview adaptado.',
              ),
              items: _wizardPreviewBikes
                  .map(
                    (bike) => DropdownMenuItem<String>(
                      value: bike.id,
                      child: Text(
                          BikeProfileSummaryBuilder.buildIdentityLine(bike)),
                    ),
                  )
                  .toList(growable: false),
              onChanged: _selectedWizardPreviewCustomerId == null
                  ? null
                  : _handleWizardPreviewBikeChanged,
            ),
          ),
          if (selectedProfile?.targetPositionMode == 'front_rear')
            SizedBox(
              width: 320,
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Target técnico para el preview',
                  helperText:
                      'Simula si el ítem ya viene fijado en delantero o trasero.',
                ),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Lo decide el wizard'),
                      selected: _selectedWizardPreviewLocation ==
                          BikeMemoryLocation.none,
                      onSelected: (_) => _handleWizardPreviewLocationChanged(
                        BikeMemoryLocation.none,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Delantero'),
                      selected: _selectedWizardPreviewLocation ==
                          BikeMemoryLocation.front,
                      onSelected: (_) => _handleWizardPreviewLocationChanged(
                        BikeMemoryLocation.front,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Trasero'),
                      selected: _selectedWizardPreviewLocation ==
                          BikeMemoryLocation.rear,
                      onSelected: (_) => _handleWizardPreviewLocationChanged(
                        BikeMemoryLocation.rear,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          FilledButton.icon(
            onPressed: _selectedServiceWizardProfile == null ||
                    _isLoadingSelectedServiceWizardProfile
                ? null
                : _openServiceWizardPreviewTester,
            icon: const Icon(Icons.play_arrow_outlined),
            label: Text(
              selectedBike == null
                  ? 'Probar wizard genérico'
                  : 'Probar con esta bici',
            ),
          ),
          OutlinedButton.icon(
            onPressed: _selectedWizardPreviewCustomerId == null &&
                    _selectedWizardPreviewBikeId == null
                ? null
                : () {
                    setState(() {
                      _selectedWizardPreviewCustomer = null;
                      _selectedWizardPreviewBikeId = null;
                      _wizardPreviewBikes = [];
                      _selectedWizardPreviewBikeProfile = null;
                      _selectedWizardPreviewLocation = BikeMemoryLocation.none;
                      _resetServiceWizardPreviewResult();
                    });
                  },
            icon: const Icon(Icons.layers_clear_outlined),
            label: const Text('Limpiar contexto de bici'),
          ),
        ],
      ),
      if (_selectedWizardPreviewCustomerId != null &&
          !_isLoadingWizardPreviewBikes &&
          _wizardPreviewBikes.isEmpty) ...[
        const SizedBox(height: 12),
        Text(
          'Este cliente no tiene bicicletas activas para usar en la simulación.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
      if (selectedBike != null) ...[
        const SizedBox(height: 16),
        _buildWizardPreviewBikeSummary(theme, selectedBike),
      ],
      if (_lastServiceWizardPreviewResult != null) ...[
        const SizedBox(height: 16),
        _buildServiceSummaryPreview(
          theme,
          label: 'Último resultado probado en el tester',
          value: _lastServiceWizardPreviewResult!.summary.trim().isEmpty
              ? 'El wizard se cerró sin respuestas visibles.'
              : _lastServiceWizardPreviewResult!.summary,
        ),
      ],
    ];
  }

  Widget _buildWizardPreviewBikeSummary(ThemeData theme, Bike bike) {
    final technicalValues =
        _selectedWizardPreviewBikeProfile?.technicalValues ??
            const <String, dynamic>{};
    final technicalHighlights =
        BikeProfileSummaryBuilder.buildTechnicalHighlights(
      bike: bike,
      technicalValues: technicalValues,
    );
    final warnings = BikeProfileSummaryBuilder.buildWarnings(
      bike: bike,
      technicalValues: technicalValues,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color:
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Contexto upstream de la bici seleccionada',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            BikeProfileSummaryBuilder.buildIdentityLine(bike),
            style: theme.textTheme.bodyMedium,
          ),
          if (_selectedWizardPreviewCustomer != null) ...[
            const SizedBox(height: 4),
            Text(
              'Cliente: ${_selectedWizardPreviewCustomer!.name}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (technicalHighlights.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: technicalHighlights
                  .map(
                    (line) => Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(line),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
          if (warnings.isNotEmpty) ...[
            const SizedBox(height: 12),
            ...warnings.map(
              (warning) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_outlined,
                      size: 16,
                      color: theme.colorScheme.tertiary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        warning,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildServiceWizardBehaviorFields(
    ThemeData theme, {
    required _ServiceWizardPreviewConfig? previewConfig,
  }) {
    if (_selectedServiceProfile == null) {
      return [
        Text(
          'Primero asigna un perfil estructurado al servicio. Sin eso no existe wizard real que mostrar.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ];
    }

    if (_isLoadingSelectedServiceWizardProfile && previewConfig == null) {
      return const [LinearProgressIndicator(minHeight: 2)];
    }

    if (previewConfig == null) {
      return [
        Text(
          'No se pudieron cargar las preguntas del wizard para este perfil.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ];
    }

    final visibleQuestions = previewConfig.profile.questions
        .where(
          (question) =>
              !question.isAdvanced &&
              !previewConfig.hiddenQuestionKeys.contains(question.key),
        )
        .toList(growable: false);
    final hiddenQuestions = previewConfig.profile.questions
        .where((question) =>
            previewConfig.hiddenQuestionKeys.contains(question.key))
        .toList(growable: false);

    return [
      Text(
        'La vista usa el mismo perfil del taller y aplica la misma lógica upstream que luego consumirá el trabajo: contexto de bici, preguntas ocultas, bloqueos y prefills.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
      if (previewConfig.contextSummary != null) ...[
        const SizedBox(height: 16),
        _buildWizardContextSummaryCard(theme, previewConfig.contextSummary!),
      ],
      if (previewConfig.helperText != null &&
          previewConfig.helperText!.trim().isNotEmpty) ...[
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            previewConfig.helperText!,
            style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
          ),
        ),
      ],
      const SizedBox(height: 16),
      Text(
        'Preguntas visibles en el wizard',
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 10),
      if (visibleQuestions.isEmpty)
        Text(
          'Con la configuración actual no quedan preguntas visibles. Todo llega resuelto por la ficha técnica o por el target del servicio.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        )
      else
        ...visibleQuestions.map(
          (question) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _buildWizardPreviewQuestionCard(
              theme,
              question: question,
              previewConfig: previewConfig,
            ),
          ),
        ),
      if (hiddenQuestions.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(
          'Preguntas ocultas por contexto upstream',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        ...hiddenQuestions.map(
          (question) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.visibility_off_outlined,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${question.label}: ${_hiddenWizardQuestionReason(question.key)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ];
  }

  Widget _buildWizardContextSummaryCard(
    ThemeData theme,
    ServiceWizardContextSummary contextSummary,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color:
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            contextSummary.title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (contextSummary.subtitle != null &&
              contextSummary.subtitle!.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              contextSummary.subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (contextSummary.chips.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: contextSummary.chips
                  .map(
                    (chip) => Chip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(chip.icon, size: 16),
                      label: Text(chip.label),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildWizardPreviewQuestionCard(
    ThemeData theme, {
    required ServiceProfileQuestion question,
    required _ServiceWizardPreviewConfig previewConfig,
  }) {
    final semantics = _serviceWizardQuestionSemantics(
      previewConfig.profile,
      question,
    );
    final override = previewConfig.questionOverrides[question.key];
    final prefillValue = previewConfig.initialAnswers[question.key];
    final prefillLabel = prefillValue == null
        ? null
        : _resolveWizardPreviewValueLabel(
            question, prefillValue, previewConfig);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  override?.label ?? question.label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                _wizardQuestionTypeLabel(question.questionType),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (question.isRequired)
                const Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('Obligatoria'),
                ),
              Chip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(
                  _serviceWizardBackboneBucketIcon(semantics.bucket),
                  size: 16,
                ),
                label:
                    Text(_serviceWizardBackboneBucketLabel(semantics.bucket)),
              ),
              if (previewConfig.diagnosisLinkedQuestionKeys
                  .contains(question.key))
                const Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(Icons.sync_alt_outlined, size: 16),
                  label: Text('Diagnóstico'),
                ),
              if (prefillLabel != null && prefillLabel.isNotEmpty)
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.auto_awesome_outlined, size: 16),
                  label: Text('Prefill: $prefillLabel'),
                ),
              if (override?.lockedSelection != null)
                Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.lock_outline, size: 16),
                  label: Text(
                    '${override!.lockedSelection!.label}: ${override.lockedSelection!.valueLabel}',
                  ),
                ),
            ],
          ),
          if (override?.helperText != null &&
              override!.helperText!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              override.helperText!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ] else ...[
            const SizedBox(height: 10),
            Text(
              semantics.detail,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _wizardQuestionTypeLabel(String value) {
    switch (value) {
      case 'single_select':
        return 'Selección única';
      case 'multi_select':
        return 'Selección múltiple';
      case 'boolean':
        return 'Sí / No';
      case 'number':
        return 'Número';
      default:
        return 'Texto';
    }
  }

  List<Widget> _buildServiceBackboneSemanticsFields(
    ThemeData theme, {
    required ServiceWizardProfile? profile,
    required _ServiceWizardPreviewConfig? previewConfig,
  }) {
    if (profile == null || previewConfig == null) {
      return [
        Text(
          'Selecciona un perfil estructurado para clasificar cada campo entre verdad upstream, diagnóstico y ejecución.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ];
    }

    final questions = profile.questions
        .where((question) => !question.isAdvanced)
        .toList(growable: false);
    final grouped =
        <_ServiceWizardBackboneBucket, List<ServiceProfileQuestion>>{
      for (final bucket in _ServiceWizardBackboneBucket.values)
        bucket: <ServiceProfileQuestion>[],
    };

    for (final question in questions) {
      final semantics = _serviceWizardQuestionSemantics(profile, question);
      grouped[semantics.bucket]!.add(question);
    }

    final visibleUpstreamQuestions =
        grouped[_ServiceWizardBackboneBucket.upstreamTruth]!
            .where(
              (question) =>
                  !previewConfig.hiddenQuestionKeys.contains(question.key),
            )
            .toList(growable: false);

    final widgets = <Widget>[
      Text(
        'Aquí se separa qué pertenece a la ficha técnica upstream de la bici, qué es verdad diagnóstica de la visita y qué solo vive como target o detalle operativo del servicio.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
    ];

    if (visibleUpstreamQuestions.isNotEmpty) {
      widgets.addAll([
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.errorContainer.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Deriva detectada en este perfil',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onErrorContainer,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Estos campos siguen entrando por el wizard aunque arquitectónicamente pertenecen al backbone upstream. Deberían llegar desde bike profile / compatibilidad y el wizard solo debería consumirlos o confirmarlos.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onErrorContainer,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: visibleUpstreamQuestions
                    .map(
                      (question) => Chip(
                        visualDensity: VisualDensity.compact,
                        avatar:
                            const Icon(Icons.warning_amber_outlined, size: 16),
                        label: Text(question.label),
                      ),
                    )
                    .toList(growable: false),
              ),
            ],
          ),
        ),
      ]);
    }

    for (final bucket in _ServiceWizardBackboneBucket.values) {
      final bucketQuestions = grouped[bucket]!;
      if (bucketQuestions.isEmpty) {
        continue;
      }

      widgets.addAll([
        const SizedBox(height: 16),
        Text(
          _serviceWizardBackboneBucketTitle(bucket),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        ...bucketQuestions.map(
          (question) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildServiceBackboneQuestionRow(
              theme,
              profile: profile,
              question: question,
              previewConfig: previewConfig,
            ),
          ),
        ),
      ]);
    }

    return widgets;
  }

  Widget _buildServiceBackboneQuestionRow(
    ThemeData theme, {
    required ServiceWizardProfile profile,
    required ServiceProfileQuestion question,
    required _ServiceWizardPreviewConfig previewConfig,
  }) {
    final semantics = _serviceWizardQuestionSemantics(profile, question);
    final isHidden = previewConfig.hiddenQuestionKeys.contains(question.key);
    final hasPrefill = previewConfig.initialAnswers.containsKey(question.key);
    final override = previewConfig.questionOverrides[question.key];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color:
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  question.label,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                question.key,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(
                visualDensity: VisualDensity.compact,
                avatar: Icon(
                  _serviceWizardBackboneBucketIcon(semantics.bucket),
                  size: 16,
                ),
                label:
                    Text(_serviceWizardBackboneBucketLabel(semantics.bucket)),
              ),
              if (isHidden)
                const Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(Icons.visibility_off_outlined, size: 16),
                  label: Text('Oculta por upstream'),
                )
              else if (hasPrefill)
                const Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(Icons.auto_awesome_outlined, size: 16),
                  label: Text('Prefill activo'),
                ),
              if (override?.lockedSelection != null)
                const Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(Icons.lock_outline, size: 16),
                  label: Text('Selección bloqueada'),
                ),
              if (previewConfig.diagnosisLinkedQuestionKeys
                  .contains(question.key))
                const Chip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(Icons.sync_alt_outlined, size: 16),
                  label: Text('Sync diagnóstico'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            semantics.detail,
            style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
          ),
        ],
      ),
    );
  }

  _ServiceWizardQuestionSemantics _serviceWizardQuestionSemantics(
    ServiceWizardProfile profile,
    ServiceProfileQuestion question,
  ) {
    final key = question.key;

    if (key == 'which_wheel') {
      return const _ServiceWizardQuestionSemantics(
        bucket: _ServiceWizardBackboneBucket.targetExecution,
        summary: 'Target técnico del ítem',
        detail:
            'No es verdad de la bici. Es metadata de target del servicio y debe salir del “Aplica a” o del contexto del item, no de la ficha técnica.',
      );
    }

    if (_isBrakeServiceFamily(profile.serviceFamily)) {
      if (kDiagnosisLinkedBrakeWizardQuestionKeys.contains(key)) {
        return const _ServiceWizardQuestionSemantics(
          bucket: _ServiceWizardBackboneBucket.diagnosisTruth,
          summary: 'Verdad diagnóstica de la visita',
          detail:
              'Es un hallazgo del estado actual del freno. Debe sincronizar con diagnosis_sheet_data y no vivir solo como resumen del wizard.',
        );
      }

      switch (key) {
        case 'brake_type':
        case 'brake_type_mech':
          return const _ServiceWizardQuestionSemantics(
            bucket: _ServiceWizardBackboneBucket.upstreamTruth,
            summary: 'Spec durable del sistema de freno',
            detail:
                'La plataforma o familia del freno pertenece a la verdad upstream de la bici. El wizard solo debería consumirla o confirmar el faltante, no convertirse en su primer almacenamiento.',
          );
        case 'rotor_size':
          return const _ServiceWizardQuestionSemantics(
            bucket: _ServiceWizardBackboneBucket.upstreamTruth,
            summary: 'Compatibilidad baseline del freno/rueda',
            detail:
                'El diámetro del disco es una spec durable del target técnico. Cuando la bici y la rueda ya están resueltas, este valor debería venir del perfil/catálogo y no entrar como dato nuevo en cada servicio.',
          );
        case 'fluid_type':
          return const _ServiceWizardQuestionSemantics(
            bucket: _ServiceWizardBackboneBucket.upstreamTruth,
            summary: 'Spec durable del sistema hidráulico',
            detail:
                'El tipo de fluido no debería quedar atrapado en un solo purgado o sangrado. Si pasa a ser importante operativamente, debe crecer como verdad upstream del freno hidráulico y reutilizarse en compatibilidad y servicios.',
          );
        case 'piston_count':
          return const _ServiceWizardQuestionSemantics(
            bucket: _ServiceWizardBackboneBucket.upstreamTruth,
            summary: 'Spec durable del caliper',
            detail:
                'La cantidad de pistones describe la plataforma del caliper, no un hallazgo puntual de la visita. Si se vuelve relevante para productos/servicios, debe vivir en la capa upstream.',
          );
        case 'include_pads':
        case 'replace_pads':
        case 'replace_parts':
        case 'replace_seals':
        case 'fluid_check':
        case 'include_housing':
          return const _ServiceWizardQuestionSemantics(
            bucket: _ServiceWizardBackboneBucket.targetExecution,
            summary: 'Detalle operativo del servicio',
            detail:
                'Esto pertenece a cómo se ejecuta o cotiza el trabajo actual. Puede quedarse en el item del servicio o en la nota guiada, pero no debe promoverse a ficha técnica permanente de la bici.',
          );
      }
    }

    if (profile.serviceFamily == 'drivetrain') {
      switch (key) {
        case 'derailleurs':
          return const _ServiceWizardQuestionSemantics(
            bucket: _ServiceWizardBackboneBucket.upstreamTruth,
            summary: 'Layout durable de transmisión',
            detail:
                'Qué desviadores existen se deriva del drivetrainConfig y de la arquitectura upstream de la transmisión. El wizard no debería ser la primera fuente de esa verdad.',
          );
        case 'chain_wear':
        case 'cable_condition':
          return const _ServiceWizardQuestionSemantics(
            bucket: _ServiceWizardBackboneBucket.diagnosisTruth,
            summary: 'Hallazgo de la visita',
            detail:
                'Es estado actual de la transmisión y debe reflejarse en la ficha diagnóstica compartida, no quedarse solo como texto operativo del servicio.',
          );
        case 'lube_type':
        case 'derailleur_check':
        case 'include_housing':
          return const _ServiceWizardQuestionSemantics(
            bucket: _ServiceWizardBackboneBucket.targetExecution,
            summary: 'Detalle operativo del servicio',
            detail:
                'Define cómo se hará el trabajo o qué se incluye en la intervención actual. No es verdad durable de la bici.',
          );
      }
    }

    return const _ServiceWizardQuestionSemantics(
      bucket: _ServiceWizardBackboneBucket.reviewNeeded,
      summary: 'Pendiente de mapear',
      detail:
          'Este campo todavía no tiene una clasificación explícita dentro del backbone. Antes de expandirlo, hay que decidir si es verdad upstream, diagnóstico de visita o ejecución-only.',
    );
  }

  IconData _serviceWizardBackboneBucketIcon(
    _ServiceWizardBackboneBucket bucket,
  ) {
    switch (bucket) {
      case _ServiceWizardBackboneBucket.upstreamTruth:
        return Icons.account_tree_outlined;
      case _ServiceWizardBackboneBucket.diagnosisTruth:
        return Icons.medical_information_outlined;
      case _ServiceWizardBackboneBucket.targetExecution:
        return Icons.build_circle_outlined;
      case _ServiceWizardBackboneBucket.reviewNeeded:
        return Icons.help_outline;
    }
  }

  String _serviceWizardBackboneBucketLabel(
    _ServiceWizardBackboneBucket bucket,
  ) {
    switch (bucket) {
      case _ServiceWizardBackboneBucket.upstreamTruth:
        return 'Upstream / Perfil';
      case _ServiceWizardBackboneBucket.diagnosisTruth:
        return 'Diagnóstico';
      case _ServiceWizardBackboneBucket.targetExecution:
        return 'Target / Ejecución';
      case _ServiceWizardBackboneBucket.reviewNeeded:
        return 'Revisión pendiente';
    }
  }

  String _serviceWizardBackboneBucketTitle(
    _ServiceWizardBackboneBucket bucket,
  ) {
    switch (bucket) {
      case _ServiceWizardBackboneBucket.upstreamTruth:
        return 'Verdad upstream que debe vivir en la bici/perfil';
      case _ServiceWizardBackboneBucket.diagnosisTruth:
        return 'Verdad diagnóstica de la visita';
      case _ServiceWizardBackboneBucket.targetExecution:
        return 'Target o detalle de ejecución';
      case _ServiceWizardBackboneBucket.reviewNeeded:
        return 'Campos todavía sin mapping explícito';
    }
  }

  List<Widget> _buildServiceDiagnosisLinkFields(
    ThemeData theme, {
    required ServiceWizardProfile? profile,
    required _ServiceWizardPreviewConfig? previewConfig,
    required Map<String, dynamic> previewAnswers,
  }) {
    if (profile == null || previewConfig == null) {
      return [
        Text(
          'Selecciona un perfil estructurado para mostrar el wiring entre wizard y diagnóstico.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ];
    }

    final destinationLabel = _resolveDiagnosisDestinationLabel(
      profile,
      previewAnswers,
    );

    return [
      Text(
        'En el trabajo real, el mechanic_job_item abre este wizard, guarda un resumen en el ítem y luego sincroniza parte de las respuestas con diagnosis_sheet_data. Esta pestaña explica esa ruta sin tocar datos reales.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 12),
      _buildServiceFlowNode(
        theme,
        icon: Icons.playlist_add_check_outlined,
        title: '1. Servicio dentro de el trabajo',
        body:
            'El ítem del taller resuelve su perfil y abre el wizard con contexto de bici, target y respuestas iniciales.',
      ),
      _buildServiceFlowArrow(theme),
      _buildServiceFlowNode(
        theme,
        icon: Icons.rule_folder_outlined,
        title: '2. Gating por verdad upstream',
        body:
            'La ficha técnica de la bici decide qué preguntas se esconden, cuáles quedan bloqueadas y qué respuestas llegan predefinidas.',
      ),
      _buildServiceFlowArrow(theme),
      _buildServiceFlowNode(
        theme,
        icon: Icons.receipt_long_outlined,
        title: '3. Resumen persistido',
        body:
            'El wizard devuelve respuestas estructuradas + un resumen legible que queda asociado al ítem del trabajo.',
      ),
      _buildServiceFlowArrow(theme),
      _buildServiceFlowNode(
        theme,
        icon: Icons.medical_information_outlined,
        title: '4. Sync hacia diagnóstico',
        body: destinationLabel,
      ),
      const SizedBox(height: 16),
      Text(
        'Campos que impactan el diagnóstico',
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 10),
      ..._buildDiagnosisLinkRows(theme, profile),
      if (_lastServiceWizardPreviewResult != null) ...[
        const SizedBox(height: 16),
        _buildServiceSummaryPreview(
          theme,
          label: 'Ruta que seguiría el último resultado probado',
          value: _resolveDiagnosisDestinationLabel(
            profile,
            _lastServiceWizardPreviewResult!.answers,
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildDiagnosisLinkRows(
    ThemeData theme,
    ServiceWizardProfile profile,
  ) {
    final rows = <Map<String, String>>[];
    final questionKeys =
        profile.questions.map((question) => question.key).toSet();

    if (_isBrakeServiceFamily(profile.serviceFamily)) {
      if (questionKeys.contains('pad_condition') ||
          questionKeys.contains('pad_contaminated')) {
        rows.add({
          'title': 'Pastillas de freno',
          'body':
              'pad_condition y pad_contaminated alimentan desgaste y contaminación de la hoja front_brake / rear_brake según el target.',
        });
      }
      if (questionKeys.contains('rotor_condition') ||
          questionKeys.contains('damage_level') ||
          questionKeys.contains('contamination_level')) {
        rows.add({
          'title': 'Disco / severidad',
          'body':
              'rotor_condition, damage_level y contamination_level actualizan centrado, contaminación o severidad del disco del mismo freno.',
        });
      }
      if (questionKeys.contains('symptom')) {
        rows.add({
          'title': 'Síntomas del freno',
          'body':
              'symptom se proyecta a symptom_keys para que diagnóstico y wizard hablen el mismo vocabulario.',
        });
      }
    } else if (profile.serviceFamily == 'drivetrain') {
      rows.add({
        'title': 'Estado global de transmisión',
        'body':
            'chain_wear y cable_condition pueden elevar el overallStatus de drivetrain según la severidad elegida.',
      });
      rows.add({
        'title': 'Nota guiada persistente',
        'body':
            'El wizard agrega una nota marcada en drivetrain.notes para que el equipo vea el rastro operativo sin duplicar una verdad paralela.',
      });
    } else {
      rows.add({
        'title': 'Sin sync específico todavía',
        'body':
            'Este perfil todavía no declara una sincronización estructurada explícita hacia diagnosis_sheet_data.',
      });
    }

    return rows
        .map(
          (row) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: 0.18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row['title']!,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    row['body']!,
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                  ),
                ],
              ),
            ),
          ),
        )
        .toList(growable: false);
  }

  // ── Ficha Técnica tab ──────────────────────────────────────────────────

  String _specValueText(dynamic value, [SpecDefinition? definition]) {
    String shown(Object option) =>
        definition?.optionDisplay(option.toString()) ?? option.toString();
    return value is List
        ? value.map((option) => shown(option as Object)).join(', ')
        : value == true
            ? 'Sí'
            : value == false
                ? 'No'
                : value == null
                    ? 'Sin confirmar'
                    : shown(value as Object);
  }

  /// What the sheet is about and where its facts come from: the part, its
  /// model and code, the manufacturer's reference, and the private note of
  /// what was checked. The explanations sit behind the info icons; the old
  /// block had four paragraphs of help under three fields.
  Widget _buildSpecIdentitySection(ThemeData theme) {
    final template = _specTemplate!;
    final modelSuggestions = _modelController.text.trim().isEmpty
        ? suggestProductSpecModels(
            name: _nameController.text,
            brand: _brandController.text,
            family: template.technicalFamily,
            references: _specReferences)
        : const <String>[];
    final choices = _specReferences
        .where((reference) =>
            (reference.brand.toLowerCase() ==
                    _brandController.text.trim().toLowerCase() &&
                reference.model.toLowerCase() ==
                    _modelController.text.trim().toLowerCase()) ||
            reference.id == _specReference?.id)
        .toList(growable: false);
    final sourceField = template.fields
        .where((field) =>
            field.definition?.key == SpecTemplate.specEvidenceSourceKey)
        .firstOrNull;
    final brand = _brandController.text.trim();
    final scheme = theme.colorScheme;

    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _nameController.text,
          style: theme.textTheme.bodyLarge
              ?.copyWith(fontWeight: FontWeight.w500, height: 1.3),
        ),
        const SizedBox(height: 2),
        Text(
          [template.name, if (brand.isNotEmpty) brand].join(' · '),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
    final reload = IconButton(
      key: const ValueKey('product-spec-refresh'),
      tooltip: 'Volver a cargar',
      onPressed: () => _loadSpecTemplate(_selectedCategoryId,
          productId: _existingProduct?.id),
      icon: const Icon(Icons.refresh, size: 20),
    );

    final hairline = VinabikeThemeRoles.of(context).hairline;
    Widget divider() => Divider(height: 29, thickness: 1, color: hairline);

    return VbFormSection(title: 'Identificación', children: [
      if (_existingProduct?.id case final String productId)
        ProductSheetReadingBar(
          productId: productId,
          onRead: _takeSheetReading,
          enabled: !_isSaving && !_isLoadingSpecs,
          title: title,
          trailing: reload,
        )
      else
        Row(children: [Expanded(child: title), reload]),
      const SizedBox(height: 20),
      ProductSpecFieldRow(
        label: 'Modelo del fabricante',
        info:
            'Confirma el modelo antes de elegir su variante. La marca por sí sola no determina compatibilidad.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              label: 'Modelo del fabricante',
              child: TextFormField(
                  key: const ValueKey('product-spec-model'),
                  controller: _modelController,
                  decoration:
                      _specInputDecoration(hint: 'Como lo nombra la marca')),
            ),
            if (modelSuggestions.isNotEmpty)
              Wrap(children: [
                for (final model in modelSuggestions)
                  TextButton(
                      key: ValueKey('product-spec-confirm-model-$model'),
                      onPressed: () => _modelController.text = model,
                      child: Text('Usar $model, del nombre')),
              ]),
          ],
        ),
      ),
      divider(),
      ProductSpecFieldRow(
        label: 'Código del fabricante',
        info:
            'El código que identifica la variante exacta (MPN). Es distinto del SKU de la tienda.',
        child: Semantics(
          label: 'Código del fabricante (MPN)',
          child: TextFormField(
              key: const ValueKey('product-spec-mpn'),
              controller: _specManufacturerSkuController,
              decoration: _specInputDecoration(hint: 'MPN, si lo sabes')),
        ),
      ),
      // Hay referencias de pocas cadenas y conectores: sin una que calce, no se
      // ofrece.
      if (choices.isNotEmpty) ...[
        divider(),
        ProductSpecFieldRow(
          label: 'Referencia del fabricante',
          compact: false,
          info:
              'Una referencia documentada llena la ficha con los datos del fabricante para esta marca y modelo. Revisa si documenta una presentación o sólo el modelo. Al retirarla se quitan sus datos automáticos; tus respuestas manuales se conservan.',
          note: _specReference != null
              ? null
              : 'Elige una variante documentada o completa a mano lo que sabes.',
          child: VbSearchableSelect<String>(
            key: const ValueKey('product-spec-reference'),
            value: _specReference?.id,
            label: 'Referencia del fabricante',
            showLabel: false,
            semanticLabel: 'Referencia del fabricante',
            sheetTitle: 'Elegir referencia del fabricante',
            placeholder: 'Completar a mano',
            allowClear: true,
            clearLabel: 'Sin referencia · completar a mano',
            options: [
              for (final reference in choices)
                VbSearchableSelectOption(
                    value: reference.id,
                    label: '${reference.brand} ${reference.model}',
                    context: reference.label,
                    searchText: reference.manufacturerSku)
            ],
            onChanged: (id) {
              final reference =
                  choices.where((choice) => choice.id == id).firstOrNull;
              setState(() {
                _specReference = reference;
                if (reference?.manufacturerSku != null) {
                  _specManufacturerSkuController.text =
                      reference!.manufacturerSku!;
                }
              });
              _refreshSpecInference();
            },
          ),
        ),
      ],
      if (sourceField != null) ...[
        divider(),
        _buildSpecField(theme: theme, field: sourceField, template: template),
      ],
    ]);
  }

  /// What is still missing, as names you can tap to reach the field. Only a
  /// value that blocks saving gets the red notice; the old yellow wall listed
  /// every pending field as a sentence, far from the field itself.
  List<Widget> _buildSpecIssueSummary(ThemeData theme, SpecTemplate template) {
    final blocking = _specIssues.where((issue) => issue.blocking).toList();
    final pending = <String>[];
    for (final issue in _specIssues.where((issue) => !issue.blocking)) {
      if (!pending.contains(issue.fieldKey)) pending.add(issue.fieldKey);
    }
    if (blocking.isEmpty && pending.isEmpty) return const [];
    final roles = VinabikeThemeRoles.of(context);
    return [
      if (blocking.isNotEmpty) ...[
        VbNotice(
            title: 'Revisa la ficha antes de guardar',
            tone: VbNoticeTone.danger,
            body: blocking.map((issue) => issue.message).join('\n')),
        const SizedBox(height: 12),
      ],
      if (pending.isNotEmpty) ...[
        Container(
          key: const ValueKey('product-spec-pending-summary'),
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: roles.warning.border),
          ),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(
                  pending.length == 1
                      ? 'Falta 1 dato'
                      : 'Faltan ${pending.length} datos',
                  style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: roles.warning.onContainer),
                ),
              ),
              for (final key in pending)
                ActionChip(
                  key: ValueKey('product-spec-pending-$key'),
                  label: Text(template.labelFor(key)),
                  onPressed: () => _scrollToSpecField(key),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }

  Map<String, Map<String, String>> _specRowTokenLabels(
          String fieldKey, ProductSpecRowSchema schema) =>
      {
        for (final column in schema.columns)
          if (fieldKey == 'kit_members' &&
              column.key == 'family' &&
              column.type == 'token')
            column.key: _specFamilyLabels,
      };

  Widget _buildSpecReadOnlyValue(String id, String label, Object? value,
      {ProductSpecRowSchema? schema,
      String? unit,
      String? definitionKey,
      SpecDefinition? definition,
      bool showLabel = true}) {
    if (schema != null) {
      return ProductSpecRowsField(
          key: ValueKey('spec-readonly-$id-$_specDisplayGeneration'),
          fieldKey: id,
          label: label,
          showLabel: showLabel,
          schema: schema,
          tokenLabels: _specRowTokenLabels(definitionKey ?? '', schema),
          value: value,
          onChanged: null);
    }
    if (value is Map) {
      return VbNotice(
          title: label,
          tone: VbNoticeTone.warning,
          body: 'Estos datos se conservan. Falta su esquema para mostrarlos.');
    }
    final text =
        '${_specValueText(value, definition)}${unit == null ? '' : ' $unit'}';
    return Text(showLabel ? '$label: $text' : text);
  }

  Widget _buildSizeGuideFact(ThemeData theme) => VbFormSection(
        title: 'Guía de tallas',
        children: [
          Text('Estatura: ${_sizeGuideFit!.heightLabel}'),
          const SizedBox(height: 4),
          Text(
            'Se edita en «Modelo y variantes»',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );

  Widget _buildUnassignedSpecFacts() => VbFormSection(
        title: 'Datos conservados por revisar',
        children: [
          const Text(
              'Estos datos pertenecían a otra ficha. Se conservan con sus fuentes y no se usan para afirmar compatibilidad.'),
          for (final fact in _unassignedSpecFacts)
            _buildSpecReadOnlyValue(fact['definition_id'] as String,
                fact['label'] as String, fact['value'],
                definitionKey: fact['key'] as String?,
                schema: fact['rows_schema'] is Map
                    ? ProductSpecRowSchema.fromJson(
                        Map<String, dynamic>.from(fact['rows_schema'] as Map))
                    : null),
        ],
      );

  Widget _buildSpecReferenceDetails(ThemeData theme) {
    final reference = _specReference!;
    return VbFormSection(title: 'Datos de la referencia', children: [
      Text(reference.label, style: theme.textTheme.titleSmall),
      for (final entry in reference.facts.entries
          .where((entry) => entry.key != 'spec_evidence_source'))
        _buildSpecReadOnlyValue('reference-${reference.id}-${entry.key}',
            _specTemplate!.labelFor(entry.key), entry.value,
            definitionKey: entry.key,
            definition: _specTemplate!.fields
                .where((field) => field.definition?.key == entry.key)
                .firstOrNull
                ?.definition,
            schema: _specTemplate!.fields
                .where((field) => field.definition?.key == entry.key)
                .firstOrNull
                ?.definition
                ?.rowSchema,
            unit: _specTemplate!.fields
                .where((field) => field.definition?.key == entry.key)
                .firstOrNull
                ?.definition
                ?.unit),
      const SizedBox(height: 16),
      if (reference.claims.isNotEmpty) ...[
        Text('Declaraciones documentadas', style: theme.textTheme.titleSmall),
        for (final claim in reference.claims) ...[
          Text(productSpecClaimSummary(claim)),
          if (claim['note'] is String) Text(claim['note'] as String),
        ],
      ],
      for (final source in reference.sources)
        TextButton(
            onPressed: () => launchUrl(Uri.parse(source),
                mode: LaunchMode.externalApplication),
            child: Text('Fuente: ${Uri.parse(source).host}')),
      if (_specIssues.any((issue) => (issue.code == 'reference_conflict' ||
          issue.code == 'unsupported_declaration')))
        TextButton(
            onPressed: () {
              for (final issue in _specIssues.where((issue) =>
                  (issue.code == 'reference_conflict' ||
                      issue.code == 'unsupported_declaration'))) {
                _specValues.remove(issue.fieldKey);
                _manualSpecOverrideKeys.remove(issue.fieldKey);
              }
              _refreshSpecInference();
            },
            child: const Text('Usar los datos de esta referencia')),
    ]);
  }

  Widget _buildSpecTab(ThemeData theme, {Key? key, bool inlineGuide = false}) {
    if (_specLoadError != null) {
      return Column(
          key: key,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            VbNotice(
                title: 'Ficha pendiente de cargar',
                body: _specLoadError,
                tone: VbNoticeTone.warning),
            TextButton(
                onPressed: () {
                  _loadSpecTemplate(_selectedCategoryId,
                      productId: _existingProduct?.id);
                },
                child: const Text('Reintentar carga')),
          ]);
    }
    if (_isLoadingSpecs) {
      return Center(key: key, child: const CircularProgressIndicator());
    }

    if (_specTemplate == null) {
      return SingleChildScrollView(
        key: key,
        child: Column(children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.tune_outlined,
                      size: 48, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(height: 16),
                  Text(
                    'Sin ficha técnica',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _specBindingSource == 'explicit_unavailable'
                        ? 'La ficha asignada no está disponible. Sus datos se conservan; revisa la asignación antes de guardar.'
                        : 'Este producto todavía no tiene una ficha técnica asignada.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (_sizeGuideFit?.hasHeight ?? false) ...[
                    const SizedBox(height: 16),
                    _buildSizeGuideFact(theme),
                  ],
                  if (_unassignedSpecFacts.isNotEmpty)
                    _buildUnassignedSpecFacts(),
                ],
              ),
            ),
          ),
          if (_specMemberDrafts != null) _buildSpecMemberEditor(theme),
        ]),
      );
    }

    final template = _specTemplate!;
    final sections = template.sections;

    return SingleChildScrollView(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Narrow hosts have no sidebar: the guide opens the sheet instead.
          if (inlineGuide && _hubGuideVisible) ...[
            _buildHubGuideCard(theme),
            const SizedBox(height: 16),
          ],
          _buildSpecIdentitySection(theme),
          if (_sizeGuideFit?.hasHeight ?? false) ...[
            const SizedBox(height: 16),
            _buildSizeGuideFact(theme),
          ],
          if (_unassignedSpecFacts.isNotEmpty) _buildUnassignedSpecFacts(),
          const SizedBox(height: 16),
          ..._buildSpecIssueSummary(theme, template),
          if (_specReference != null) ...[
            _buildSpecReferenceDetails(theme),
            const SizedBox(height: 16),
          ],
          for (final section in sections)
            ..._buildSpecSection(
              theme: theme,
              section: section,
              label: _specSectionLabels[section] ?? section,
              template: template,
            ),
          if (_specMemberDrafts != null) _buildSpecMemberEditor(theme),
        ],
      ),
    );
  }

  // The sheet asks first what decides whether the part fits, and the rest is
  // optional (20261223520000): what is known shows, what is not stays folded
  // (owner, 2026-10-01: the old «Datos básicos del producto» held one
  // secondary yes/no and read as the most important).
  static const _specSectionLabels = <String, String>{
    'primary': 'Lo principal',
    'measurement': 'Otros datos',
    'contents': 'Qué incluye',
    'declaration': 'Lo que declara el fabricante',
    'legacy': 'Datos anteriores por revisar',
    'identification': 'Identificación',
    'compatibility': 'Compatibilidad',
    'specs': 'Especificaciones',
    'hydraulic': 'Sistema Hidráulico',
    'mounting': 'Montaje',
    'range': 'Rango',
    'dimensions': 'Dimensiones',
    'features': 'Características',
    'installation': 'Instalación',
    'general': 'General',
  };

  Future<T> _readMemberSpecs<T>(Future<T> Function() read) async {
    final authority = _specAuthority;
    final tenant = await TenantService().getTenantId();
    if (authority == null ||
        authority !=
            ErpAuthorityScopeKey.from(
                userId: Supabase.instance.client.auth.currentUser?.id,
                tenantId: tenant)) {
      throw const AuthorityScopeChangedException();
    }
    final result = await read();
    if (!mounted ||
        authority != _specAuthority ||
        authority !=
            ErpAuthorityScopeKey.from(
                userId: Supabase.instance.client.auth.currentUser?.id,
                tenantId: await TenantService().getTenantId())) {
      throw const AuthorityScopeChangedException();
    }
    return result;
  }

  void _invalidateSpecAuthority() {
    if (!mounted) return;
    setState(() {
      _specLoadEpoch++;
      _isLoadingSpecs = false;
      _specAuthority = null;
      _specTemplate = null;
      _specFamilyLabelsState = null;
      _specValues = {};
      _specDrafts.clear();
      _loadedSpecDraftKey = null;
      _unassignedSpecFacts = [];
      _sizeGuideFit = null;
      _specReference = null;
      _specReferences = [];
      _specDraftReferences.clear();
      _manualSpecOverrideKeys.clear();
      _autoDerivedSpecValues.clear();
      _specFieldGuidance = const {};
      _specMemberDrafts = null;
      _specMemberCollections = [];
      _specLoadError = 'La sesión cambió. Vuelve a abrir el producto.';
    });
  }

  Widget _buildSpecMemberEditor(ThemeData theme) => ProductSpecMemberEditor(
      drafts: _specMemberDrafts!,
      parentTemplate: _specTemplate,
      parentValues: _specValues,
      collections: _specMemberCollections,
      enabled: !_isSaving && !_isLoadingSpecs && _specLoadError == null,
      loadTemplate: (
              {required parentTemplateId,
              required collectionDefinitionId,
              required familyKey}) =>
          _readMemberSpecs(() => SpecEngineService.instance
              .getProductMemberTemplate(
                  parentTemplateId: parentTemplateId,
                  collectionDefinitionId: collectionDefinitionId,
                  familyKey: familyKey)),
      loadReferences: (family) => _readMemberSpecs(() async =>
          (await SpecEngineService.instance.getReferences(family))
              .map(ProductSpecReference.fromJson)
              .toList()),
      onChanged: () => setState(() {}),
      onAuthorityChanged: _invalidateSpecAuthority,
      buildFields: (member, generation) => [
            for (final section in member.template.sections)
              ..._buildSpecSection(
                  theme: theme,
                  section: section,
                  label: _specSectionLabels[section] ?? section,
                  template: member.template,
                  member: member,
                  memberGeneration: generation),
          ]);

  List<Widget> _buildSpecSection({
    required ThemeData theme,
    required String section,
    required String label,
    required SpecTemplate template,
    ProductSpecMemberDraft? member,
    int memberGeneration = 0,
  }) {
    final values = member?.values ?? _specValues;
    final reference = member == null ? _specReference : member.reference;
    final issues = member?.validate() ?? _specIssues;
    final fields = template.fieldsForSection(section).where((f) {
      final specKey = f.definition?.key;
      // The root sheet asks for its source note with its identity, at the
      // top; it is not a datum of the sections below.
      if (member == null && specKey == SpecTemplate.specEvidenceSourceKey) {
        return false;
      }
      // Nor the heights of the size guide, written in «Modelo y variantes».
      if (member == null && _sizeGuideSpecKeys.contains(specKey)) {
        return false;
      }
      final hasValue = hasKnownSpecValue(values[specKey]);
      final supplied = specKey != SpecTemplate.specEvidenceSourceKey &&
          reference != null &&
          (reference.facts.containsKey(specKey) ||
              template.roleFor(specKey ?? '') == 'declaration');
      final conflict = issues.any((i) => i.fieldKey == specKey);
      return (!supplied || conflict) &&
          (hasValue ||
              (template.applicabilityFor(f, values) == SpecTruth.yes &&
                  !_specFieldBehaviorForValues(
                          template: template, field: f, values: values)
                      .hidden));
    }).toList();
    if (fields.isEmpty) return [];

    // Each field goes right after what it waits on, so «Se habilita cuando
    // completes X» always names a field above it.
    Set<String> waitsOn(SpecTemplateField field) => {
          ...template.prerequisitesFor(
              field.definition?.key ?? field.specDefinitionId),
          ...template.applicabilityDependencies(field),
        };
    final ordered = <SpecTemplateField>[];
    final visiting = <String>{};
    void visit(SpecTemplateField field) {
      final fieldKey = field.definition?.key ?? field.specDefinitionId;
      if (!visiting.add(fieldKey)) return;
      for (final dependency in {
        ...waitsOn(field),
        ...template.coherence.links
            .where((link) => link.field == fieldKey)
            .map((link) => link.targetField),
      }) {
        final parent = fields
            .where((candidate) => candidate.definition?.key == dependency)
            .firstOrNull;
        if (parent != null) visit(parent);
      }
      ordered.add(field);
    }

    for (final field in fields) {
      visit(field);
    }
    fields
      ..clear()
      ..addAll(ordered);
    // Lo opcional se ve cuando está lleno; lo que falta, a un toque.
    final foldKey = '${member?.id ?? 'root'}-$section';
    final opened = _openSpecSections.contains(foldKey);
    final optional = section != 'measurement'
        ? const <SpecTemplateField>[]
        : fields
            .where((field) =>
                !hasKnownSpecValue(values[field.definition?.key]) &&
                !issues.any((issue) => issue.fieldKey == field.definition?.key))
            .toList();
    if (!opened) fields.removeWhere(optional.contains);

    final shownKeys = {for (final field in fields) field.definition?.key};
    final hairline = VinabikeThemeRoles.of(context).hairline;

    final fieldWidgets = <Widget>[];
    for (int i = 0; i < fields.length; i++) {
      if (i > 0) {
        fieldWidgets.add(Divider(height: 29, thickness: 1, color: hairline));
      }
      fieldWidgets.add(_buildSpecField(
          theme: theme,
          field: fields[i],
          template: template,
          member: member,
          memberGeneration: memberGeneration,
          dependent: waitsOn(fields[i]).any(shownKeys.contains)));
    }

    Widget fold(String text) => Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
              key: ValueKey('product-spec-section-toggle-$foldKey'),
              style: TextButton.styleFrom(
                  padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
              onPressed: () => setState(() => opened
                  ? _openSpecSections.remove(foldKey)
                  : _openSpecSections.add(foldKey)),
              child: Text(text)),
        );

    if (section == 'legacy') {
      // Retired data is kept for review, not worked on: it stays folded.
      return [
        VbFormSection(title: label, children: [
          Text(
              '${fields.length} ${fields.length == 1 ? 'dato' : 'datos'} de una versión anterior de esta ficha. Se conservan y no se usan para afirmar compatibilidad.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          fold(opened ? 'Ocultar' : 'Ver datos'),
          if (opened) ...[const SizedBox(height: 12), ...fieldWidgets],
        ]),
        const SizedBox(height: 16),
      ];
    }

    return [
      VbFormSection(title: label, children: [
        ...fieldWidgets,
        if (optional.isNotEmpty) ...[
          if (fieldWidgets.isNotEmpty) const SizedBox(height: 8),
          fold(opened ? 'Ver menos' : 'Agregar datos (${optional.length})'),
        ],
      ]),
      const SizedBox(height: 16),
    ];
  }

  Widget _buildSpecField({
    required ThemeData theme,
    required SpecTemplateField field,
    required SpecTemplate template,
    ProductSpecMemberDraft? member,
    int memberGeneration = 0,
    bool dependent = false,
  }) {
    final control = _buildSpecFieldControl(
        theme: theme,
        field: field,
        template: template,
        member: member,
        memberGeneration: memberGeneration,
        dependent: dependent);
    final key = field.definition?.key;
    if (member != null || key == null) return control;
    // Every field of the sheet is an anchor: the summary of what is missing
    // and the hub guide scroll to it.
    final anchor = _specFieldAnchors.putIfAbsent(key, GlobalKey.new);
    if (template.technicalFamily != 'hub') {
      return KeyedSubtree(key: anchor, child: control);
    }
    // Hub sheet: hovering, focusing or tapping a field lights its measure on
    // the guide. The Focus node never takes focus itself; it only observes
    // the control underneath.
    return MouseRegion(
      onEnter: (_) => _hubGuideHoverKey.value = key,
      onExit: (_) {
        if (_hubGuideHoverKey.value == key) _hubGuideHoverKey.value = null;
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onFocusChange: (focused) {
          if (focused) _hubGuideFocusKey.value = key;
        },
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _hubGuideFocusKey.value = key,
          child: KeyedSubtree(key: anchor, child: control),
        ),
      ),
    );
  }

  bool get _hubGuideVisible =>
      !_isServiceForm &&
      _specLoadError == null &&
      !_isLoadingSpecs &&
      _specTemplate?.technicalFamily == 'hub' &&
      !_hubGuideConfiguration.isPackageSet;

  HubGuideConfiguration get _hubGuideConfiguration =>
      HubGuideConfiguration.fromSpecValues(_specValues);

  int? get _hubSpokeHoleCount {
    final canonical =
        _specNumericValue(_specValues['spoke_hole_count'])?.canonical;
    return canonical == null ? null : double.tryParse(canonical)?.round();
  }

  /// Hub fields the sheet is showing now, in the guide's measuring order.
  List<String> _hubGuideAvailableKeys(SpecTemplate template) => [
        for (final section in template.sections)
          for (final field in template.fieldsForSection(section))
            if (field.definition?.key case final String key
                when hubGuidePartsForField(key) != null &&
                    template.roleFor(key) != 'legacy' &&
                    template.applicabilityFor(field, _specValues) ==
                        SpecTruth.yes)
              key,
      ];

  /// A measure tapped on the guide scrolls its field into view and marks it.
  void _openHubField(String key) {
    _hubGuideHoverKey.value = null;
    _hubGuideFocusKey.value = key;
    _scrollToSpecField(key);
  }

  void _scrollToSpecField(String key) {
    final target = _specFieldAnchors[key]?.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(target,
        alignment: 0.15,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic);
  }

  Widget _buildHubGuideCard(ThemeData theme) {
    final template = _specTemplate!;
    final available = _hubGuideAvailableKeys(template);
    return _buildSectionCard(
      theme,
      icon: Icons.straighten_outlined,
      title: 'Dónde se mide',
      children: [
        ValueListenableBuilder<String?>(
          valueListenable: _hubGuideHoverKey,
          builder: (context, hover, _) => ValueListenableBuilder<String?>(
            valueListenable: _hubGuideFocusKey,
            builder: (context, focus, _) {
              final key = hover ?? focus;
              return HubMeasureGuidePanel(
                highlightedKey: key,
                labelFor: template.labelFor,
                helperFor: template.helperFor,
                availableKeys: available,
                spokeHoleCount: _hubSpokeHoleCount,
                configuration: _hubGuideConfiguration,
                onSelect: _openHubField,
                showChips: false,
                onExpand: () => showHubMeasureGuideDialog(
                  context,
                  initialKey: key,
                  labelFor: template.labelFor,
                  helperFor: template.helperFor,
                  availableKeys: available,
                  spokeHoleCount: _hubSpokeHoleCount,
                  configuration: _hubGuideConfiguration,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// The issue text without the datum's name, which the row already shows:
  /// «Velocidades: falta confirmar este dato.» → «Falta confirmar este dato.»
  static String _specIssueNote(ProductSpecIssue issue, String label) {
    var text = issue.message.trim();
    for (final prefix in ['$label: ', '${label.replaceAll(' *', '')}: ']) {
      if (text.startsWith(prefix)) {
        text = text.substring(prefix.length);
        break;
      }
    }
    if (text.isEmpty) return text;
    return text[0].toUpperCase() + text.substring(1);
  }

  Widget _buildSpecFieldControl({
    required ThemeData theme,
    required SpecTemplateField field,
    required SpecTemplate template,
    ProductSpecMemberDraft? member,
    int memberGeneration = 0,
    bool dependent = false,
  }) {
    final values = member?.values ?? _specValues;
    final issues = member?.validate() ?? _specIssues;
    final reference = member == null ? _specReference : member.reference;
    final scope = member == null ? '' : 'member-${member.id}-';
    final displayKey = member == null
        ? '$_loadedSpecDraftKey-$_specDisplayGeneration'
        : '${member.id}-$memberGeneration';
    void change(String key, dynamic value) {
      if (member == null) {
        _updateSpecValue(key, value);
      } else {
        setState(() =>
            member.setValue(key, _isMeaningfulSpecValue(value) ? value : null));
      }
    }

    final def = field.definition;
    if (def == null) return const SizedBox.shrink();

    final behavior = _specFieldBehaviorForValues(
        template: template, field: field, values: values);
    final currentValue = values[def.key];
    final currentValueText =
        def.dataType == 'json' ? '' : _specOptionLabel(def, currentValue);
    final label = _specDisplayLabel(def, template);
    final isSource = def.key == SpecTemplate.specEvidenceSourceKey;
    final isAutoLocked = !isSource &&
        (member?.isCatalogValue(def.key) ??
            _autoDerivedSpecValues.containsKey(def.key));
    final isEnabled = behavior.enabled && !isAutoLocked && !_isSaving;
    final issue = issues.where((i) => i.fieldKey == def.key).firstOrNull;
    final info = _specInfoForField(field,
        isAutoLocked: isAutoLocked, template: template, reference: reference);

    // One short line under the control, only when something needs doing.
    final String? note;
    final ProductSpecFieldNoteTone noteTone;
    if (issue != null && issue.blocking) {
      note = _specIssueNote(issue, label);
      noteTone = ProductSpecFieldNoteTone.blocking;
    } else if (!behavior.enabled && behavior.helperText != null) {
      note = behavior.helperText;
      noteTone = ProductSpecFieldNoteTone.pending;
    } else if (issue != null) {
      note = _specIssueNote(issue, label);
      noteTone = ProductSpecFieldNoteTone.pending;
    } else {
      // Nothing to finish: say where the value came from, while it is still
      // the stored one.
      note = member == null
          ? ProductSpecValueOrigin.noteFor(_specValueOrigins[def.key],
              currentValue, _specStoredValues[def.key])
          : null;
      noteTone = ProductSpecFieldNoteTone.neutral;
    }

    final proposal = widget.specProposals.isEmpty ||
            member != null ||
            _specStoredValues.isNotEmpty ||
            !isEnabled ||
            isSource ||
            hasKnownSpecValue(currentValue) ||
            template.roleFor(def.key) == 'legacy'
        ? null
        : widget.specProposals.where((p) => p.key == def.key).firstOrNull;
    final offered = proposal?.forControl(
        def.dataType, def.unit, _specFieldOptions(field, behavior, values));

    Widget row(Widget child, {bool compact = true, String? rowNote}) =>
        ProductSpecFieldRow(
          key: ValueKey('product-spec-row-$scope${def.key}'),
          label: label,
          info: info,
          note: rowNote ?? note,
          noteTone:
              rowNote != null ? ProductSpecFieldNoteTone.neutral : noteTone,
          compact: compact,
          dependent: dependent,
          child: offered == null
              ? child
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  child,
                  TextButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    onPressed: () {
                      change(def.key, offered);
                      setState(() => _specDisplayGeneration++);
                    },
                    label: Text(
                        'Usar $offered ${proposal!.unit} · ${proposal.citation}'),
                  ),
                ]),
        );

    if (template.roleFor(def.key) == 'legacy') {
      return row(
          _buildSpecReadOnlyValue(
              '${scope}legacy-${def.id}', label, currentValue,
              schema: def.rowSchema,
              unit: def.unit,
              definitionKey: def.key,
              definition: def,
              showLabel: false),
          compact: false,
          rowNote:
              'Se conserva para revisión y no se usa para afirmar compatibilidad.');
    }
    if (!behavior.enabled &&
        hasKnownSpecValue(currentValue) &&
        def.rowSchema == null) {
      // A value whose requirement is still open stays readable, with the
      // requirement named under it and a way to take the value back out.
      return row(
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Text(
                  '${_specValueText(currentValue, def)}${def.unit == null ? '' : ' ${def.unit}'}',
                  style: theme.textTheme.bodyLarge),
              TextButton(
                  onPressed: _isSaving || isAutoLocked
                      ? null
                      : () => change(def.key, null),
                  child: const Text('Quitar este valor')),
            ],
          ),
          compact: false);
    }
    final options = _specFieldOptions(field, behavior, values);
    final disabledReason = isEnabled ? null : note;

    switch (def.dataType) {
      case 'boolean':
        return row(ProductSpecBooleanField(
            key: ValueKey('spec-$scope${def.key}'),
            label: label,
            showLabel: false,
            value: currentValue is bool ? currentValue : null,
            helperText: disabledReason,
            allowedValues: behavior.allowedOptions == null
                ? null
                : {
                    if (behavior.allowedOptions!.contains('true')) true,
                    if (behavior.allowedOptions!.contains('false')) false,
                  },
            onChanged: isEnabled ? (value) => change(def.key, value) : null));

      case 'json':
        final schema = def.rowSchema;
        if (schema == null) {
          return row(
              VbNotice(
                  title: label,
                  tone: VbNoticeTone.warning,
                  body:
                      'Falta el esquema de estas configuraciones. Sus datos se conservan.'),
              compact: false);
        }
        return row(
            ProductSpecRowsField(
                key: ValueKey('spec-$scope${def.key}-$displayKey'),
                fieldKey: def.key,
                label: label,
                showLabel: false,
                schema: schema,
                tokenLabels: _specRowTokenLabels(def.key, schema),
                value: currentValue,
                itemLabel: def.validationRules['row_label'] as String? ??
                    'Configuración',
                conditions: template.rowConditions.fields[def.key],
                referenceOptions: template.coherence
                    .optionsFor(def.key, values, template.labelFor),
                onChanged:
                    isEnabled ? (value) => change(def.key, value) : null),
            compact: false);

      case 'single_select':
        return row(
            _buildSpecScalarSelect(
                scope: scope,
                field: field,
                value: currentValueText,
                options: options,
                label: label,
                showLabel: false,
                helper: null,
                error: null,
                onChanged:
                    isEnabled ? (value) => change(def.key, value) : null),
            compact: !_specSelectNeedsSearch(
                options.map(def.optionDisplay).toList()));

      case 'multi_select':
        final selected = (currentValue is List)
            ? Set<String>.from(
                currentValue.map((value) => _specOptionLabel(def, value)))
            : (currentValue != null
                ? {_specOptionLabel(def, currentValue)}
                : <String>{});
        if (def.key == 'drivetrain_declared_compatible_ecosystems') {
          return row(
              _buildDropdownMultiSelectSpecField(
                onChanged: (value) => change(def.key, value),
                theme: theme,
                specKey: def.key,
                label: label,
                menuTitle: label.replaceAll(' *', ''),
                options: options,
                selected: selected,
                helperText: null,
                isEnabled: isEnabled,
                placeholderText: 'Seleccionar declaraciones...',
                showLabel: false,
                display: def.optionDisplay,
              ),
              compact: false);
        }
        return row(
            Semantics(
              label: label,
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: options.map((o) {
                  final isSelected = selected.contains(o);
                  return FilterChip(
                    key: ValueKey('product-spec-$scope${def.key}-option-$o'),
                    label: Text(def.optionDisplay(o)),
                    selected: isSelected,
                    onSelected: (!isAutoLocked && (isEnabled || isSelected))
                        ? (v) {
                            final next = Set<String>.from(selected);
                            if (v) {
                              next.add(o);
                            } else {
                              next.remove(o);
                            }
                            change(def.key, next.toList());
                          }
                        : null,
                  );
                }).toList(),
              ),
            ),
            compact: false);

      case 'number':
        if (options.isNotEmpty) {
          return row(
              _buildSpecScalarSelect(
                  scope: scope,
                  field: field,
                  value: currentValueText,
                  options: options,
                  label: label,
                  showLabel: false,
                  helper: null,
                  error: null,
                  onChanged: isEnabled
                      ? (value) => change(def.key,
                          value == null ? null : _parsedSpecNumberValue(value))
                      : null),
              compact: !_specSelectNeedsSearch(
                  options.map(def.optionDisplay).toList()));
        }

        return row(Semantics(
            key: ValueKey('product-spec-field-$scope${def.key}'),
            label: label,
            child: TextFormField(
              key: ValueKey('spec-$scope${def.key}-$displayKey'),
              enabled: isEnabled,
              initialValue: currentValue?.toString() ?? '',
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              autovalidateMode: AutovalidateMode.onUserInteraction,
              decoration:
                  _specInputDecoration(hint: 'Sin dato', suffix: def.unit),
              validator: (value) => _validateSpecField(field, value, values),
              onChanged: isEnabled
                  ? (v) {
                      change(
                        def.key,
                        v.trim().isEmpty ? null : _parsedSpecNumberValue(v),
                      );
                    }
                  : null,
            )));

      default: // text
        return row(
            Semantics(
                key: ValueKey('product-spec-field-$scope${def.key}'),
                label: label,
                child: TextFormField(
                  key: ValueKey('spec-$scope${def.key}-$displayKey'),
                  enabled: isEnabled,
                  initialValue: currentValue?.toString() ?? '',
                  decoration: _specInputDecoration(
                      hint: isSource
                          ? 'Envase, manual o enlace (opcional)'
                          : 'Sin dato',
                      suffix: def.unit),
                  validator: (value) =>
                      _validateSpecField(field, value, values),
                  onChanged:
                      isEnabled ? (v) => change(def.key, v.trim()) : null,
                )),
            compact: false);
    }
  }

  /// The sheet's text and number boxes are as tall as its selects.
  static InputDecoration _specInputDecoration({String? hint, String? suffix}) =>
      InputDecoration(
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        hintText: hint,
        suffixText: suffix,
        errorMaxLines: 5,
      );

  static bool _specSelectNeedsSearch(List<String> options) =>
      options.length > VbShortSelect.maxOptions ||
      options.any((option) => option.length > 30);

  Widget _buildSpecScalarSelect(
      {String scope = '',
      required SpecTemplateField field,
      required String value,
      required List<String> options,
      required String label,
      bool showLabel = true,
      required String? helper,
      required String? error,
      required ValueChanged<String?>? onChanged}) {
    final definition = field.definition;
    String shown(String option) => definition?.optionDisplay(option) ?? option;
    if (_specSelectNeedsSearch(options.map(shown).toList())) {
      return VbSearchableSelect<String>(
          key: ValueKey('product-spec-$scope${field.definition?.key}'),
          value: value.isEmpty ? null : value,
          label: label,
          showLabel: showLabel,
          semanticLabel: label,
          sheetTitle: label,
          helperText: helper,
          errorText: error,
          allowClear: true,
          clearLabel: 'Sin confirmar',
          options: [
            for (final option in options)
              VbSearchableSelectOption(value: option, label: shown(option))
          ],
          onChanged: onChanged);
    }
    final select = VbShortSelect<String?>(
        key: ValueKey('product-spec-$scope${field.definition?.key}'),
        semanticLabel: label,
        value: value.isEmpty ? null : value,
        label: showLabel ? label : null,
        sheetTitle: label,
        placeholder: 'Sin dato',
        options: [
          for (final option in options)
            VbShortSelectOption(value: option, label: shown(option))
        ],
        onChanged: onChanged);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(child: select),
        // Taking an answer back is a small action next to the answer, not a
        // link under every select.
        if (value.isNotEmpty && onChanged != null)
          IconButton(
              key:
                  ValueKey('product-spec-$scope${field.definition?.key}-clear'),
              tooltip: 'Dejar sin dato',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: () => onChanged(null),
              icon: const Icon(Icons.close)),
      ]),
      if (error != null || helper != null) ...[
        const SizedBox(height: 5),
        Text(error ?? helper!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: error != null
                    ? Theme.of(context).colorScheme.error
                    : Theme.of(context).colorScheme.onSurfaceVariant)),
      ],
    ]);
  }

  String _specDisplayLabel(SpecDefinition def, SpecTemplate template) {
    // Asked with the identity of the part, as what it is: a note of what was
    // checked, not a «source» the other data wait on.
    if (def.key == SpecTemplate.specEvidenceSourceKey) {
      return 'Dónde lo revisaste';
    }
    // The database owns the name; three names written here once («Modo
    // transmisión», «Familia tecnica / ecosistema principal») overrode it.
    return template.displayLabelFor(def.key) ?? def.label;
  }

  static String _identityOption(String option) => option;

  Widget _buildDropdownMultiSelectSpecField({
    required ThemeData theme,
    required String specKey,
    required String label,
    required String menuTitle,
    required List<String> options,
    required Set<String> selected,
    required String? helperText,
    required bool isEnabled,
    required String placeholderText,
    required ValueChanged<List<String>> onChanged,
    bool showLabel = true,
    String Function(String option) display = _identityOption,
  }) {
    final summaryText = selected.map(display).join(' / ');

    return LayoutBuilder(
      builder: (context, constraints) {
        final menuWidth =
            constraints.maxWidth <= 0 ? 420.0 : constraints.maxWidth;
        return MenuAnchor(
          crossAxisUnconstrained: false,
          style: MenuStyle(
            backgroundColor: WidgetStateProperty.all(theme.colorScheme.surface),
            surfaceTintColor: WidgetStateProperty.all(Colors.transparent),
            elevation: WidgetStateProperty.all(8),
            padding: WidgetStateProperty.all(EdgeInsets.zero),
            shape: WidgetStateProperty.all(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          menuChildren: [
            SizedBox(
              width: menuWidth,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      menuTitle,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 280),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: options
                              .map(
                                (option) => CheckboxListTile(
                                  value: selected.contains(option),
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(display(option)),
                                  onChanged: !isEnabled
                                      ? null
                                      : (checked) {
                                          final next =
                                              Set<String>.from(selected);
                                          if (checked == true) {
                                            next.add(option);
                                          } else {
                                            next.remove(option);
                                          }
                                          onChanged(next.toList()..sort());
                                        },
                                ),
                              )
                              .toList(growable: false),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: !isEnabled
                              ? null
                              : () => onChanged(const <String>[]),
                          child: const Text('Limpiar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          builder: (context, controller, child) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: !isEnabled
                      ? null
                      : () {
                          if (controller.isOpen) {
                            controller.close();
                          } else {
                            controller.open();
                          }
                        },
                  child: InputDecorator(
                    isEmpty: selected.isEmpty,
                    decoration: InputDecoration(
                      labelText: showLabel ? label : null,
                      hintText: placeholderText,
                      helperText: helperText,
                      suffixIcon: Icon(
                        isEnabled
                            ? (controller.isOpen
                                ? Icons.arrow_drop_up
                                : Icons.arrow_drop_down)
                            : Icons.lock_outline,
                      ),
                    ),
                    child: selected.isEmpty
                        ? const SizedBox.shrink()
                        : Text(
                            summaryText,
                            style: theme.textTheme.bodyMedium,
                          ),
                  ),
                ),
                if (selected.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: selected
                        .map(
                          (option) => Chip(
                            label: Text(display(option)),
                            onDeleted: isEnabled
                                ? () {
                                    final next = Set<String>.from(selected)
                                      ..remove(option);
                                    onChanged(next.toList()..sort());
                                  }
                                : null,
                          ),
                        )
                        .toList(growable: false),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildWebsiteTab(ThemeData theme, {Key? key}) {
    final section = switch (_websiteSubTabIndex) {
      1 => (
          icon: Icons.travel_explore_outlined,
          title: 'SEO',
          children: _buildWebsiteSeoFields(theme),
        ),
      2 => (
          icon: Icons.shopping_bag_outlined,
          title: 'Google Merchant',
          children: _buildWebsiteMerchantFields(theme),
        ),
      3 => (
          icon: Icons.chat_outlined,
          title: 'Catálogo WhatsApp',
          children: _buildWhatsappCatalogFields(theme),
        ),
      _ => (
          icon: Icons.language,
          title: 'Tienda Online',
          children: _buildWebsiteGeneralFields(theme),
        ),
    };

    return SingleChildScrollView(
      key: key,
      padding: const EdgeInsets.only(top: 24, bottom: 100),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.tune_outlined),
                label: Text('General'),
              ),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.travel_explore_outlined),
                label: Text('SEO'),
              ),
              ButtonSegment(
                value: 2,
                icon: Icon(Icons.shopping_bag_outlined),
                label: Text('Google Merchant'),
              ),
              ButtonSegment(
                value: 3,
                icon: Icon(Icons.chat_outlined),
                label: Text('WhatsApp'),
              ),
            ],
            selected: {_websiteSubTabIndex},
            onSelectionChanged: (selection) {
              setState(() => _websiteSubTabIndex = selection.first);
            },
          ),
          const SizedBox(height: 16),
          _buildSectionCard(
            theme,
            icon: section.icon,
            title: section.title,
            children: section.children,
          ),
        ],
      ),
    );
  }

  /// «Modelo y variantes» (20261120230000): con el producto guardado; uno
  /// nuevo primero se guarda.
  Widget _buildProductModelSection(ThemeData theme) {
    final product = _existingProduct;
    if (product == null) {
      return Text(
        'Guarda el producto para juntarlo con sus otras tallas o colores.',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    final productId = product.id;
    if (productId == null || productId.isEmpty) {
      return const SizedBox.shrink();
    }
    final image = <String?>[
      product.websiteImageUrlOptimized,
      product.websiteImageUrl,
      product.imageUrl,
      ...product.additionalImages,
    ].firstWhere(
      (url) => url != null && url.trim().isNotEmpty,
      orElse: () => null,
    );
    return ProductModelSection(
      key: ValueKey('product-model-$productId'),
      product: ProductModelMember(
        productId: productId,
        name: product.name,
        sku: product.sku,
        price: product.websitePrice ?? product.price,
        stock: product.inventoryQty,
        trackStock: product.tracksInventory,
        onWebsite: product.isPublished,
        image: image,
        options: const {},
      ),
      onOpenProduct: (id) => context.push('/inventory/products/$id/edit'),
      onSheetsChanged: _followSizeGuideSave,
    );
  }

  /// La guía de tallas se guarda aparte y escribe en la ficha de cada
  /// variante, también en ésta: su versión avanza. Si nadie más la cambió
  /// entremedio, lo que aquí se está editando sigue desde esa versión (si no,
  /// guardar el producto se rechazaría por un cambio propio); si alguien la
  /// cambió, el guardado lo dice como siempre.
  void _followSizeGuideSave(List<ProductSheetChange> sheets) {
    final product = _existingProduct;
    final change =
        sheets.where((sheet) => sheet.productId == product?.id).firstOrNull;
    if (product == null || change == null) return;
    if (change.revisionBefore == _specRevision) {
      const geometryKey = 'frame_geometry_measurements';
      final hasGeometry = _specTemplate?.fields
              .any((field) => field.definition?.key == geometryKey) ??
          false;
      final untouched = jsonEncode(_specValues[geometryKey]) ==
          jsonEncode(_specStoredValues[geometryKey]);
      Map<String, dynamic> withGeometry(
              Map<String, dynamic> values, Map<String, dynamic>? geometry) =>
          {
            for (final entry in values.entries)
              if (entry.key != geometryKey) entry.key: entry.value,
            if (geometry != null) geometryKey: geometry,
          };
      setState(() {
        _specRevision = change.revisionAfter;
        _existingProduct = product.copyWith(specRevision: change.revisionAfter);
        _specMemberDrafts?.adoptRevision(change.revisionAfter);
        if (hasGeometry) {
          _specValues = withGeometry(
            _specValues,
            untouched
                ? change.geometry
                : change.geometryOver(_specValues[geometryKey]),
          );
          _specStoredValues = withGeometry(_specStoredValues, change.geometry);
          _specDisplayGeneration++;
        }
        _sizeGuideFit = change.fit;
      });
    }
    // Su ficha venía en camino: se lee de nuevo, ya con la guía.
    if (_isLoadingSpecs) {
      unawaited(_loadSpecTemplate(_selectedCategoryId, productId: product.id));
    }
  }

  Widget _buildSectionCard(
    ThemeData theme, {
    required IconData icon,
    required String title,
    required List<Widget> children,
  }) {
    return Card(
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor:
                      theme.colorScheme.primary.withValues(alpha: 0.12),
                  child: Icon(icon, color: theme.colorScheme.primary, size: 18),
                ),
                const SizedBox(width: 12),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            ...children,
          ],
        ),
      ),
    );
  }

  List<Widget> _buildBasicInfoFields(ThemeData theme) {
    if (_isServiceForm) {
      return _buildServiceBasicInfoFields(theme);
    }

    return _buildProductBasicInfoFields(theme);
  }

  Widget _buildProductTypeField() {
    if (widget.lockProductType) {
      return const SizedBox.shrink();
    }

    return DropdownButtonFormField<ProductType>(
      initialValue: _selectedProductType,
      decoration: const InputDecoration(
        labelText: 'Tipo de producto',
        helperText:
            'Los productos pueden ser comprados y vendidos, los servicios solo se venden',
        prefixIcon: Icon(Icons.category),
      ),
      items: ProductType.values.map((type) {
        return DropdownMenuItem<ProductType>(
          value: type,
          child: Row(
            children: [
              Icon(
                type == ProductType.product ? Icons.inventory_2 : Icons.build,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(type.displayName),
            ],
          ),
        );
      }).toList(),
      onChanged: (value) {
        if (value != null) {
          _handleProductTypeChanged(value);
        }
      },
    );
  }

  Widget _buildSkuFieldRow({
    required String labelText,
    required String hintText,
    String? helperText,
    required String buttonLabel,
  }) {
    return ProductSkuFieldRow(
      controller: _skuController,
      labelText: labelText,
      hintText: hintText,
      helperText: helperText,
      buttonLabel: buttonLabel,
      isGenerating: _isGeneratingSku,
      onGenerate: _generateSku,
      validator: (value) {
        if (value == null || value.trim().isEmpty) {
          return 'El SKU es requerido';
        }
        return null;
      },
    );
  }

  List<Widget> _buildServiceBasicInfoFields(ThemeData theme) {
    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          'El perfil estructurado conecta este servicio con el wizard y el backbone técnico del taller. La categoría comercial define cómo se ordena en el POS y cómo aparece en la tienda online.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
      ),
      const SizedBox(height: 16),
      if (!widget.lockProductType) ...[
        _buildProductTypeField(),
        const SizedBox(height: 16),
      ],
      TextFormField(
        controller: _nameController,
        decoration: const InputDecoration(
          labelText: 'Nombre facturable del servicio',
          hintText: 'Ej. Regulación de frenos delantero y trasero',
        ),
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return 'Ingresa un nombre válido';
          }
          return null;
        },
      ),
      const SizedBox(height: 16),
      // Searchable Category Selector (commercial grouping)
      InkWell(
        onTap: () => _showCategorySearchDialog(context),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Categoría comercial',
            helperText:
                'Opcional. Organiza servicios en POS y en la tienda online.',
            suffixIcon: const Icon(Icons.arrow_drop_down),
          ),
          child: Text(
            (_selectedCategoryId != null && _selectedCategoryId!.isNotEmpty)
                ? (_categories
                    .firstWhere(
                      (c) => c.id == _selectedCategoryId,
                      orElse: () => category_models.Category(
                        id: '',
                        tenantId: '', // Display-only fallback
                        name: 'Categoría no encontrada',
                        fullPath: 'Categoría no encontrada',
                        createdAt: DateTime.now(),
                        updatedAt: DateTime.now(),
                      ),
                    )
                    .fullPath)
                : 'Seleccione una categoría...',
            style: TextStyle(
              color: (_selectedCategoryId != null &&
                      _selectedCategoryId!.isNotEmpty)
                  ? null
                  : Colors.grey,
            ),
          ),
        ),
      ),
      const SizedBox(height: 16),
      if (_isLoadingServiceProfiles) ...[
        const LinearProgressIndicator(minHeight: 2),
        const SizedBox(height: 16),
      ],
      DropdownButtonFormField<String?>(
        initialValue: _selectedServiceProfileId,
        decoration: const InputDecoration(
          labelText: 'Perfil estructurado de servicio',
          helperText:
              'Conecta este servicio con wizard, targeting técnico y resúmenes downstream.',
          prefixIcon: Icon(Icons.hub_outlined),
        ),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('Sin perfil estructurado'),
          ),
          ..._serviceProfiles.map(
            (profile) => DropdownMenuItem<String?>(
              value: profile.id,
              child: Text(
                '${_serviceFamilyLabel(profile.targetFamily ?? profile.serviceFamily)} · ${profile.name}',
              ),
            ),
          ),
        ],
        onChanged: _handleServiceProfileChanged,
      ),
      if (_selectedServiceProfile != null) ...[
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Chip(label: Text(_selectedServiceProfileLabel)),
            Chip(
              label: Text(
                _servicePositionModeLabel(
                  _selectedServiceProfile?.targetPositionMode,
                ),
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: 16),
      _buildSkuFieldRow(
        labelText: 'Código interno del servicio',
        hintText: 'Ej. ${_buildServiceSkuPrefix()}-001',
        helperText:
            'Se recomienda una secuencia SRV por familia + operación para distinguir servicios de productos físicos.',
        buttonLabel: 'Generar SRV',
      ),
    ];
  }

  List<Widget> _buildProductBasicInfoFields(ThemeData theme) {
    return [
      TextFormField(
        controller: _nameController,
        decoration: const InputDecoration(
          labelText: 'Nombre del producto',
          hintText: 'Ej. Bicicleta Trek Marlin 7',
        ),
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return 'Ingresa un nombre válido';
          }
          return null;
        },
      ),
      const SizedBox(height: 16),
      _buildSkuFieldRow(
        labelText: 'SKU interno',
        hintText: _usesAliExpressSkuSequence
            ? 'Se asigna automáticamente como AE####'
            : 'Ej. BIC-MTB-TRK-001',
        helperText: _usesAliExpressSkuSequence
            ? 'Proveedor AliExpress: usa la secuencia automática AE####.'
            : null,
        buttonLabel: _usesAliExpressSkuSequence ? 'Siguiente AE' : 'Generar',
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: _supplierCodeController,
        decoration: const InputDecoration(
          labelText: 'Código Proveedor',
          hintText: 'Ej. KMC-2025-001',
        ),
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: _barcodeController,
        decoration: const InputDecoration(
          labelText: 'Código de barras',
          hintText: 'Ej. 1234567890123',
          helperText:
              'UPC/EAN o código de inventario del producto (se puede usar para Google Merchant).',
        ),
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: _gtinController,
        decoration: const InputDecoration(
          labelText: 'GTIN',
          hintText: 'Ej. 1234567890123',
          helperText:
              'UPC/EAN correcto para Google Merchant. Si está vacío, el feed puede usar el código de barras cuando sea válido.',
        ),
        keyboardType: TextInputType.number,
        validator: (value) {
          if (value == null || value.trim().isEmpty) return null;
          if (!isValidGtin(value)) {
            return 'GTIN inválido: revisa longitud, checksum y prefijo GS1';
          }
          return null;
        },
      ),
      const SizedBox(height: 16),
      // Searchable Category Selector
      InkWell(
        onTap: () => _showCategorySearchDialog(context),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Categoría',
            helperText: 'Determina reportes y navegación en el POS',
            suffixIcon: const Icon(Icons.arrow_drop_down),
            errorText:
                _selectedCategoryId == null ? 'Seleccione una categoría' : null,
          ),
          child: Text(
            _selectedCategoryId != null
                ? (_categories
                    .firstWhere(
                      (c) => c.id == _selectedCategoryId,
                      orElse: () => category_models.Category(
                        id: '',
                        tenantId: '', // Display-only fallback
                        name: 'Categoría no encontrada',
                        fullPath: 'Categoría no encontrada',
                        createdAt: DateTime.now(),
                        updatedAt: DateTime.now(),
                      ),
                    )
                    .fullPath)
                : 'Seleccione una categoría...',
            style: TextStyle(
              color: _selectedCategoryId != null ? null : Colors.grey,
            ),
          ),
        ),
      ),
      const SizedBox(height: 16),
      if (!widget.lockProductType) ...[
        _buildProductTypeField(),
        const SizedBox(height: 16),
      ],
      if (_selectedProductType != ProductType.service) ...[
        InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Tratamiento de compra',
            helperText:
                'Define si las compras de este producto entran a inventario o se consumen directo en taller',
            prefixIcon: Icon(Icons.build_circle_outlined),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<PurchaseTreatment>(
                segments: const [
                  ButtonSegment<PurchaseTreatment>(
                    value: PurchaseTreatment.inventory,
                    icon: Icon(Icons.inventory_2_outlined),
                    label: Text('Inventario'),
                  ),
                  ButtonSegment<PurchaseTreatment>(
                    value: PurchaseTreatment.workshopConsumable,
                    icon: Icon(Icons.build_outlined),
                    label: Text('Consumible taller'),
                  ),
                ],
                selected: <PurchaseTreatment>{_selectedPurchaseTreatment},
                onSelectionChanged: (selection) {
                  if (selection.isNotEmpty) {
                    _handlePurchaseTreatmentChanged(selection.first);
                  }
                },
                showSelectedIcon: false,
              ),
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHighest
                      .withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color:
                        Theme.of(context).dividerColor.withValues(alpha: 0.1),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      _selectedPurchaseTreatment == PurchaseTreatment.inventory
                          ? Icons.inventory_2_outlined
                          : Icons.build_circle_outlined,
                      size: 16,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurfaceVariant
                          .withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _selectedPurchaseTreatment ==
                                PurchaseTreatment.inventory
                            ? 'Se capitaliza como inventario y requiere control de stock.'
                            : 'Se compra para uso rápido en taller, no sube stock y se reconoce como costo directo.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              height: 1.4,
                            ),
                      ),
                    ),
                    if (_selectedPurchaseTreatment ==
                            PurchaseTreatment.workshopConsumable &&
                        !_hasConversionHistory &&
                        !_isLoadingConversionStatus)
                      Padding(
                        padding: const EdgeInsets.only(left: 8.0),
                        child: Tooltip(
                          message:
                              'Este producto fue creado como consumible o modificado antes de existir el historial.',
                          child: InkWell(
                            onTap: _showMissingConversionSnapshotInfo,
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.all(2.0),
                              child: Icon(
                                Icons.help_outline,
                                size: 18,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_requiresInventoryConversion) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                        color: Colors.orange.withValues(alpha: 0.24)),
                  ),
                  child: Text(
                    'Al guardar se descargará el stock existente y se reclasificará su valor contable automáticamente para convertir este producto en ${_inventoryConversionTargetLabel()}.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
              _buildConversionStatusCard(),
            ],
          ),
        ),
      ] else ...[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Los servicios no manejan stock ni tratamiento de compra.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 16),
      // El producto llega antes que la lista de proveedores: hasta que su
      // proveedor está entre las opciones, el campo no lo nombra (con un valor
      // que no está, el campo fallaba), y se rehace cuando la lista llega.
      DropdownButtonFormField<String?>(
        key: ValueKey('product-supplier-${_suppliers.length}'),
        initialValue: _suppliers.any((s) => s.id == _selectedSupplierId)
            ? _selectedSupplierId
            : null,
        decoration: const InputDecoration(
          labelText: 'Proveedor',
          helperText: 'Proveedor principal de este producto (opcional)',
        ),
        items: [
          const DropdownMenuItem<String?>(
            value: null,
            child: Text('Sin proveedor'),
          ),
          ..._suppliers.map(
            (supplier) => DropdownMenuItem<String?>(
              value: supplier.id,
              child: Text(supplier.name),
            ),
          ),
        ],
        onChanged: _handleSupplierChanged,
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: TextFormField(
              controller: _brandController,
              readOnly: true,
              enableInteractiveSelection: false,
              decoration: InputDecoration(
                labelText: 'Marca',
                hintText: _brands.isEmpty
                    ? 'Toca para seleccionar'
                    : 'Selecciona una marca',
                suffixIcon: _isLoadingBrands
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : SizedBox(
                        // Two 48 px touch targets and the 24 px arrow: at 96
                        // the row overflowed by 24 with a brand chosen.
                        width: _selectedBrand != null ? 120 : 72,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (_selectedBrand != null)
                              IconButton(
                                tooltip: 'Limpiar marca',
                                iconSize: 20,
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  setState(() {
                                    _selectedBrand = null;
                                    _selectedBrandId = null;
                                    _brandController.clear();
                                  });
                                  _refreshSpecInference();
                                },
                              ),
                            IconButton(
                              tooltip: 'Nueva marca',
                              iconSize: 20,
                              icon: const Icon(Icons.add_circle_outline),
                              onPressed: () async {
                                await context.push('/inventory/brands/new');
                                if (!mounted) return;
                                await _loadBrands();
                                await _openBrandPicker();
                              },
                            ),
                            const Icon(Icons.arrow_drop_down),
                          ],
                        ),
                      ),
              ),
              onTap: () async {
                FocusScope.of(context).unfocus();
                await _openBrandPicker();
              },
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: TextFormField(
              controller: _modelController,
              decoration: const InputDecoration(
                labelText: 'Modelo',
                hintText: 'Ej. Marlin 7 2025',
              ),
            ),
          ),
        ],
      ),
    ];
  }

  // ... _buildForm ... (omitted, assuming no changes here, or handled separately)
  // Wait, I need to check where _buildForm ends relative to this replacement.
  // No, I am replacing _buildHeader and subsequent methods. I should break this down.

  // Let's replace _buildHeader separately first to be safe, but since I have a large chunk target,
  // I will just replace the methods I need to change.

  // Actually, I can use LayoutBuilder inside the helper methods _buildPricingFields and _buildInventoryFields.
  // The tool call replaced the content up to line 1862.

  // Re-reading code... I will replace _buildHeader, _buildPricingFields, and _buildInventoryFields.

  Widget _buildTaxTreatmentField(ThemeData theme) {
    final selected = _selectedTaxTreatment;
    final helperText = selected?.description ??
        (_unrecognizedStoredTaxRate != null
            ? 'El valor guardado (${_unrecognizedStoredTaxRate!.toStringAsFixed(4)}) no corresponde a IVA 19% ni exento. Debes reclasificarlo.'
            : 'Requerido para publicar en web o Google Merchant. Un producto que se guarda sin elegir queda con IVA 19%.');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tratamiento tributario *',
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<ProductTaxTreatment>(
          initialValue: selected,
          isExpanded: true,
          decoration: InputDecoration(
            hintText: 'Selecciona el tratamiento tributario',
            helperText: helperText,
            helperMaxLines: 2,
            errorText: _showTaxTreatmentError && selected == null
                ? 'Selecciona una clasificación tributaria.'
                : null,
          ),
          items: ProductTaxTreatment.values
              .map(
                (treatment) => DropdownMenuItem<ProductTaxTreatment>(
                  value: treatment,
                  child: Text(treatment.label),
                ),
              )
              .toList(growable: false),
          onChanged: (value) {
            setState(() {
              _selectedTaxTreatment = value;
              _showTaxTreatmentError = false;
              if (value != null) _unrecognizedStoredTaxRate = null;
            });
          },
        ),
      ],
    );
  }

  /// El precio de un producto que ya existe lo cambia quien tiene «Editar
  /// precios». La base lo exige igual (`product_price_needs_permission`).
  bool get _pricesLocked =>
      _existingProduct != null &&
      !erpCan(
        context.read<CurrentUserProfileService?>()?.profile,
        ErpAccess.prices,
      );

  List<Widget> _buildPricingFields(ThemeData theme) {
    return [
      LayoutBuilder(builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 600;
        final children = [
          Expanded(
            flex: isMobile ? 0 : 1,
            child: TextFormField(
              controller: _priceController,
              readOnly: _pricesLocked,
              decoration: InputDecoration(
                labelText:
                    _isServiceForm ? 'Tarifa al cliente' : 'Precio de venta',
                helperText: _pricesLocked ? 'Sin permiso para cambiarlo' : null,
                prefixText: 'CLP ',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]')),
              ],
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return _isServiceForm
                      ? 'Define la tarifa del servicio'
                      : 'Define el precio de venta';
                }
                return null;
              },
            ),
          ),
          SizedBox(width: 16, height: isMobile ? 16 : 0),
          Expanded(
            flex: isMobile ? 0 : 1,
            child: TextFormField(
              controller: _costController,
              readOnly: _costFollowsLedger,
              decoration: InputDecoration(
                labelText: _isServiceForm
                    ? 'Costo interno estimado'
                    : _costFollowsLedger
                        ? 'Costo promedio'
                        : 'Costo unitario',
                helperText: _costFollowsLedger
                    ? 'Promedio ponderado de sus compras · pestaña Costo'
                    : null,
                prefixText: 'CLP ',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]')),
              ],
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return _isServiceForm
                      ? 'Indica el costo interno del servicio'
                      : 'Indica el costo del producto';
                }
                return null;
              },
            ),
          ),
        ];

        return isMobile
            ? Column(
                children: children
                    .map((w) => w is Expanded
                        ? SizedBox(width: double.infinity, child: w.child)
                        : w)
                    .toList())
            : Row(children: children);
      }),
      const SizedBox(height: 16),
      _buildTaxTreatmentField(theme),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.show_chart, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  _isServiceForm
                      ? 'Margen estimado del servicio'
                      : 'Margen estimado',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
            Text(
              '${_marginPercentage.isFinite ? _marginPercentage.toStringAsFixed(1) : '0.0'}%',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: _marginPercentage < 0
                    ? theme.colorScheme.error
                    : theme.colorScheme.primary,
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildInventoryFields(ThemeData theme) {
    final stockIsDerived = _isSet;
    final stockIsManagedByAdjustments = _canAdjustExistingStock;
    final stockAdjustmentTooltip =
        'Stock valorizado actual: ${ChileanUtils.formatCurrency(_existingTrackedInventoryValue)}\n\n'
        'Cada ajuste queda referenciado en movimientos de stock y, si el producto tiene costo, genera el asiento contable correspondiente.';

    return [
      Text(
        stockIsDerived
            ? 'Disponibilidad calculada desde componentes. El juego no duplica stock físico.'
            : stockIsManagedByAdjustments
                ? 'El stock actual solo cambia mediante ajustes auditables con motivo, fecha, usuario y asiento contable.'
                : 'Controla cantidades disponibles y stock mínimo para alertas.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, constraints) {
          final isMobile = constraints.maxWidth < 600;

          final stockField = TextFormField(
            controller: _inventoryQtyController,
            readOnly: stockIsManagedByAdjustments || stockIsDerived,
            decoration: InputDecoration(
              labelText: stockIsDerived
                  ? 'Juegos completos disponibles'
                  : stockIsManagedByAdjustments
                      ? 'Stock actual'
                      : 'Stock disponible',
              helperText: stockIsDerived
                  ? 'Se actualiza según la pieza más limitada y la cantidad requerida.'
                  : stockIsManagedByAdjustments
                      ? 'Haz clic en el ícono azul para registrar un ajuste.'
                      : null,
              suffixIcon: stockIsDerived
                  ? const Tooltip(
                      message: 'Disponibilidad calculada desde componentes',
                      child: Icon(Icons.account_tree_outlined),
                    )
                  : stockIsManagedByAdjustments
                      ? Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Tooltip(
                            message: stockAdjustmentTooltip,
                            waitDuration: const Duration(milliseconds: 150),
                            showDuration: const Duration(seconds: 6),
                            preferBelow: false,
                            child: Material(
                              color: theme.colorScheme.primary
                                  .withValues(alpha: 0.12),
                              shape: const CircleBorder(),
                              child: IconButton(
                                tooltip: 'Registrar ajuste de stock',
                                onPressed: _isApplyingStockAdjustment
                                    ? null
                                    : _handleStockAdjustment,
                                color: theme.colorScheme.primary,
                                splashRadius: 20,
                                icon: _isApplyingStockAdjustment
                                    ? SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: theme.colorScheme.primary,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.playlist_add_check_circle,
                                        size: 20,
                                      ),
                              ),
                            ),
                          ),
                        )
                      : null,
            ),
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
            ],
          );

          final children = [
            Expanded(
              flex: isMobile ? 0 : 1,
              child: stockField,
            ),
            SizedBox(width: 16, height: isMobile ? 16 : 0),
            Expanded(
              flex: isMobile ? 0 : 1,
              child: TextFormField(
                controller: _minStockController,
                decoration: const InputDecoration(
                  labelText: 'Stock mínimo',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                ],
              ),
            ),
          ];

          return isMobile
              ? Column(
                  children: children
                      .map((w) => w is Expanded
                          ? SizedBox(width: double.infinity, child: w.child)
                          : w)
                      .toList(),
                )
              : Row(children: children);
        },
      ),
      if (!stockIsDerived) ...[
        const SizedBox(height: 20),
        const Divider(height: 1),
        const SizedBox(height: 8),
        ProductOnOrderTermsEditor(
          offer: _soldOutOffer,
          onOfferChanged: (value) => setState(() {
            _soldOutOffer = value;
            // El proveedor del producto es el que lo trae, salvo que se diga
            // otro.
            if (value == SoldOutOffer.onOrder && _onOrderSupplierId == null) {
              _onOrderSupplierId = _selectedSupplierId;
            }
          }),
          brandName: _brandController.text,
          brandQuoted: switch (_matchBrandSelection()) {
            final brand? => _soldOutBrandIds.contains(brand.id),
            null => false,
          },
          suppliers: [
            for (final supplier in _suppliers)
              (id: supplier.id, name: supplier.name),
          ],
          supplierId: _onOrderSupplierId,
          onSupplierChanged: (value) =>
              setState(() => _onOrderSupplierId = value),
          minController: _onOrderMinController,
          maxController: _onOrderMaxController,
          loadError: _onOrderLoadError,
        ),
      ],
    ];
  }

  List<Widget> _buildStatusFields(ThemeData theme) {
    return [
      // Toggle 1: Product Active (base toggle)
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(_isServiceForm ? 'Servicio activo' : 'Producto activo'),
        subtitle: Text(
          _isServiceForm
              ? 'Los servicios inactivos no aparecen en taller, ventas ni catálogos públicos.'
              : 'Los productos inactivos no aparecen en el POS ni en catálogos públicos.',
        ),
        value: _isActive,
        onChanged: (value) {
          setState(() {
            _isActive = value;
            // CASCADE: If deactivating, turn off all dependent toggles
            if (!_isActive) {
              _isPublished = false;
              _isGoogleMerchant = false;
              _isWhatsappCatalog = false;
            }
          });
        },
      ),
    ];
  }

  Widget _buildTaxPublicationWarning(ThemeData theme) {
    final currentlyPublished = _isActive && _isPublished;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        border: Border(
          left: BorderSide(color: Colors.amber.shade800, width: 3),
          top: BorderSide(color: Colors.amber.shade200),
          right: BorderSide(color: Colors.amber.shade200),
          bottom: BorderSide(color: Colors.amber.shade200),
        ),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.warning_amber_rounded,
              size: 19,
              color: Colors.amber.shade900,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Clasificación tributaria pendiente',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: Colors.amber.shade900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  currentlyPublished
                      ? 'Este registro figura publicado. Clasifícalo antes de volver a guardar o despublícalo ahora.'
                      : 'La publicación web permanece bloqueada hasta elegir IVA 19% o Exento en Detalles Generales.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _showTaxClassificationRequired(
              message:
                  'Completa el tratamiento tributario en Detalles Generales.',
            ),
            child: const Text('Clasificar'),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildWebsiteGeneralFields(ThemeData theme) {
    return [
      Text(
        _isServiceForm
            ? 'Configura cómo se presenta este servicio en la vitrina web.'
            : 'Configura la visibilidad y contenido del producto en la tienda online.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 16),
      if (!_hasTaxClassification) ...[
        _buildTaxPublicationWarning(theme),
        const SizedBox(height: 12),
      ],
      // Toggle: Published on Website (requires is_active). Off on a product
      // with stock opens the row that asks why (CatalogHideBand).
      if (_askingWebHide && _existingProduct != null)
        CatalogHideBand(
          title: 'Publicado en la tienda online',
          stock: _existingProduct!.inventoryQty,
          busy: _isApplyingStockAdjustment,
          loadSimilar: _similarForWebHide,
          onCancel: () => setState(() => _askingWebHide = false),
          onCorrect: _correctStockFromWebHide,
          onHide: (reason) => setState(() {
            _askingWebHide = false;
            _isPublished = false;
            _isGoogleMerchant = false;
            _isWhatsappCatalog = false;
            _pendingWebHiddenReason = reason;
          }),
        )
      else
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            _isServiceForm
                ? 'Publicado en el catálogo de servicios'
                : 'Publicado en la tienda online',
            style: TextStyle(
              color: _isActive && (_hasTaxClassification || _isPublished)
                  ? null
                  : theme.disabledColor,
            ),
          ),
          subtitle: Text(
            _isActive && !_isPublished && _pendingWebHiddenReason != null
                ? 'Fuera de la web al guardar · ${_pendingWebHiddenReason!.label}'
                : _isActive
                    ? (!_hasTaxClassification
                        ? (_isPublished
                            ? 'Publicado sin clasificación tributaria. Clasifícalo o despublícalo.'
                            : 'Requiere una clasificación tributaria antes de publicar.')
                        : (_isServiceForm
                            ? 'Muestra este servicio en la web pública.'
                            : 'Muestra este producto en el catálogo web.'))
                    : (_isServiceForm
                        ? 'Requiere que el servicio esté activo.'
                        : 'Requiere que el producto esté activo.'),
            style: TextStyle(
              color: _isActive && (_hasTaxClassification || _isPublished)
                  ? null
                  : theme.disabledColor,
            ),
          ),
          value: _isActive && _isPublished,
          onChanged: _isActive
              ? (value) {
                  if (value && !_hasTaxClassification) {
                    _showTaxClassificationRequired(
                      message:
                          'No se puede publicar sin definir IVA 19% o Exento.',
                    );
                    return;
                  }
                  if (!value && _isPublished && _asksWhyWebHide) {
                    setState(() => _askingWebHide = true);
                    return;
                  }
                  setState(() {
                    _isPublished = value;
                    if (value) _pendingWebHiddenReason = null;
                    // CASCADE: If unpublishing, turn off Google Merchant
                    if (!_isPublished) {
                      _isGoogleMerchant = false;
                      _isWhatsappCatalog = false;
                    }
                  });
                }
              : null,
        ),
      const SizedBox(height: 8),
      _buildStorePageRow(theme, title: 'Página en la tienda'),
      const SizedBox(height: 16),
      if (_isServiceForm) ...[
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            'Los servicios no se envían a Google Merchant. Su publicación web se controla solo con el catálogo público.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
      const Divider(),
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 680;
          final fields = [
            Expanded(
              flex: isNarrow ? 0 : 1,
              child: TextFormField(
                controller: _websiteNameController,
                decoration: InputDecoration(
                  labelText: _isServiceForm
                      ? 'Nombre web del servicio'
                      : 'Nombre web del producto',
                  hintText: _nameController.text.trim().isEmpty
                      ? 'Usa el nombre comercial normal'
                      : _nameController.text.trim(),
                  helperText: 'Vacío = usa el nombre normal.',
                ),
              ),
            ),
            SizedBox(width: 16, height: isNarrow ? 16 : 0),
            Expanded(
              flex: isNarrow ? 0 : 1,
              child: TextFormField(
                controller: _websitePriceController,
                readOnly: _pricesLocked,
                decoration: InputDecoration(
                  labelText: 'Precio web',
                  hintText: _priceController.text.trim().isEmpty
                      ? 'Usa el precio normal'
                      : _priceController.text.trim(),
                  helperText: 'Vacío = usa el precio normal.',
                  prefixText: 'CLP ',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]')),
                ],
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return null;
                  final parsed = double.tryParse(text.replaceAll(',', '.'));
                  if (parsed == null || parsed < 0) {
                    return 'Ingresa un precio web válido';
                  }
                  return null;
                },
              ),
            ),
          ];

          return isNarrow
              ? Column(
                  children: fields
                      .map((widget) => widget is Expanded
                          ? SizedBox(
                              width: double.infinity,
                              child: widget.child,
                            )
                          : widget)
                      .toList(),
                )
              : Row(children: fields);
        },
      ),
      const SizedBox(height: 16),
      _buildWebsiteMediaFields(theme),
      const SizedBox(height: 16),
      TextFormField(
        controller: _websiteDescriptionController,
        decoration: InputDecoration(
          labelText: _isServiceForm
              ? 'Descripción web del servicio'
              : 'Descripción para web',
          hintText: _isServiceForm
              ? 'Explica el alcance comercial del servicio con lenguaje claro.'
              : 'Descripción optimizada para ventas online (SEO, marketing).',
          helperText: _isServiceForm
              ? 'Puedes partir desde el resumen estructurado del servicio y luego ampliarlo para la web.'
              : 'Esta descripción se mostrará en la página del producto en la web.',
        ),
        maxLines: 6,
      ),
    ];
  }

  String _firstNonEmptyText(List<String?> values) {
    for (final value in values) {
      final text = value?.trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  PublicProductSeoCopy _effectiveSeoCopy() {
    final websiteService = context.read<WebsiteService>();
    final storeName = websiteService.getSetting('store_name', 'Vinabike');
    final locality = websiteService.getSetting(
      'seo_address_city',
      websiteService.getSetting('seo_address_locality', ''),
    );
    final titleTemplate = websiteService.getSetting(
      'seo_product_title_template',
      '{product_name} | {store_name}',
    );
    final descriptionTemplate = websiteService.getSetting(
      'seo_product_description_template',
      '{product_description}',
    );
    final commerce = PublicCommerceProductProjection.fromDraft(
      id: _existingProduct?.id ?? '',
      sku: _skuController.text.trim(),
      catalogTitle: _firstNonEmptyText([
        _nameController.text,
        _existingProduct?.name,
        'Producto',
      ]),
      websiteTitle: _websiteNameController.text,
      merchantTitle: _websiteMerchantTitleController.text,
      catalogDescription: _firstNonEmptyText([
        _descriptionController.text,
        _existingProduct?.description,
      ]),
      websiteDescription: _websiteDescriptionController.text,
      merchantDescription: _websiteMerchantDescriptionController.text,
      price: _effectiveWebsitePrice,
      currency: _existingProduct?.priceCurrency ?? 'CLP',
      brand: _effectiveMerchantBrand,
      categoryId: _selectedCategoryId ?? _existingProduct?.categoryId ?? '',
      categoryPath: _effectiveProductCategoryPath,
    );
    return resolvePublicProductSeoCopyFromInput(
      PublicProductSeoCopyInput(
        seoTitleOverride: _websiteSeoTitleController.text,
        seoDescriptionOverride: _websiteSeoDescriptionController.text,
        titleTemplate: titleTemplate,
        descriptionTemplate: descriptionTemplate,
        storeName: storeName,
        locality: locality,
        searchTerms: _parseWebsiteSearchTerms(
          _websiteSearchTermsController.text,
        ),
        product: PublicProductSeoProductInput(
          name: commerce.title,
          sku: commerce.sku,
          price: commerce.price,
          brand: commerce.brand,
          description: commerce.description,
          categoryPath: commerce.categoryPath,
        ),
      ),
    );
  }

  double get _effectiveWebsitePrice {
    final websitePrice =
        double.tryParse(_websitePriceController.text.replaceAll(',', '.'));
    final basePrice =
        double.tryParse(_priceController.text.replaceAll(',', '.')) ?? 0;
    return websitePrice ?? basePrice;
  }

  String get _effectiveMerchantTitle => _firstNonEmptyText([
        _websiteMerchantTitleController.text,
        _websiteNameController.text,
        _nameController.text,
      ]);

  String get _effectiveMerchantDescription => _firstNonEmptyText([
        _websiteMerchantDescriptionController.text,
        _websiteDescriptionController.text,
        _descriptionController.text,
      ]);

  String get _effectiveMerchantBrand => _firstNonEmptyText([
        _websiteMerchantBrandController.text,
        _brandController.text,
        _selectedBrand?.name,
        _existingProduct?.brand,
      ]);

  String get _effectiveMerchantGtin => _firstNonEmptyText([
        _websiteMerchantGtinController.text,
        _existingProduct?.gtin,
        _existingProduct?.barcode,
      ]);

  String get _effectiveMerchantMpn => _firstNonEmptyText([
        _websiteMerchantMpnController.text,
      ]);

  bool get _hasRequiredMerchantIdentifiers =>
      isValidGtin(_effectiveMerchantGtin) ||
      (_effectiveMerchantBrand.isNotEmpty && _effectiveMerchantMpn.isNotEmpty);

  String get _effectiveWhatsappCatalogTitle => _firstNonEmptyText([
        _whatsappCatalogTitleController.text,
        _websiteNameController.text,
        _nameController.text,
        _existingProduct?.name,
      ]);

  String get _effectiveWhatsappCatalogDescription => _firstNonEmptyText([
        _whatsappCatalogDescriptionController.text,
        _websiteDescriptionController.text,
        _descriptionController.text,
        _existingProduct?.description,
      ]);

  double get _effectiveWhatsappCatalogPrice {
    final whatsappPrice = double.tryParse(
      _whatsappCatalogPriceController.text.replaceAll(',', '.'),
    );
    return whatsappPrice ?? _effectiveWebsitePrice;
  }

  String get _effectiveProductCategoryName {
    for (final category in _categories) {
      if (category.id == _selectedCategoryId) return category.name;
    }
    return _existingProduct?.categoryName ?? '';
  }

  String get _effectiveProductCategoryPath {
    for (final category in _categories) {
      if (category.id == _selectedCategoryId) return category.fullPath;
    }
    return _existingProduct?.categoryName ?? '';
  }

  Future<void> _generateWhatsappCatalogDescription() async {
    if (_isGeneratingWhatsappDescription) return;

    final title = _effectiveWhatsappCatalogTitle.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Agrega un nombre de producto antes de usar la IA.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isGeneratingWhatsappDescription = true);
    try {
      final brand = _firstNonEmptyText([
        _brandController.text,
        _selectedBrand?.name,
        _existingProduct?.brand,
      ]);
      final model = _modelController.text.trim();
      final category = _effectiveProductCategoryName;
      final existingDescription = _firstNonEmptyText([
        _websiteDescriptionController.text,
        _descriptionController.text,
        _existingProduct?.description,
      ]);
      final sku = _skuController.text.trim();

      final dataLines = <String>[
        '- Nombre: $title',
        if (sku.isNotEmpty) '- SKU: $sku',
        if (brand.isNotEmpty) '- Marca: $brand',
        if (model.isNotEmpty) '- Modelo: $model',
        if (category.isNotEmpty) '- Categoría: $category',
        if (existingDescription.isNotEmpty)
          '- Descripción existente: $existingDescription',
      ].join('\n');

      final prompt = '''
Eres el vendedor experto de una bicicletería chilena escribiendo la ficha de un producto para el catálogo de Meta usado en WhatsApp y anuncios de catálogo. Tu objetivo es que se lea como si lo escribió una persona que conoce de bicicletas, no una IA.

DATOS REALES (única fuente de verdad):
$dataLines

CÓMO ESCRIBIR (suena humano y profesional):
- Parte directo por el producto y para qué sirve concretamente, no con una frase de relleno.
- Tono cercano pero técnico, como un mecánico que recomienda algo a un cliente.
- Español de Chile, natural, sin sonar a folleto ni a marketing genérico.
- 2 o 3 frases, entre 90 y 320 caracteres.
- Si hay marca o modelo en los datos, menciónalos con naturalidad.
- Prioriza información concreta y útil por sobre adjetivos.

PROHIBIDO (esto delata que lo hizo una IA, NO lo uses):
- Clichés como "solución versátil", "ideal para", "este producto", "perfecto para", "lleva tu bici al siguiente nivel", "no te quedes sin", "calidad premium", "potencia tu experiencia".
- Empezar con "Adapta tu...", "Mejora tu...", "Descubre...", "Presentamos...".
- Signos de exclamación, emojis, hashtags, mayúsculas de grito.
- Inventar materiales, medidas, compatibilidades, pesos, beneficios o certificaciones que no estén en los datos.
- Precio, stock, títulos, listas, comillas, Markdown o cualquier nota tuya.

Responde ÚNICAMENTE con el texto final de la descripción, nada más.
''';

      final generated = await AIAssistantService().generateOneShotText(
        prompt,
        modelName: 'gemini-2.5-flash',
      );
      final description = generated
          .trim()
          .replaceFirst(RegExp(r'^["“”]+'), '')
          .replaceFirst(RegExp(r'["“”]+$'), '')
          .trim();
      if (description.length < 20) {
        throw Exception('La IA devolvió una descripción demasiado corta.');
      }

      _whatsappCatalogDescriptionController.text = description;
      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Descripción WhatsApp generada. Revísala antes de guardar.'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (error, stackTrace) {
      ErrorReportingService.report(
        'Error generando descripción WhatsApp con IA: $error',
        stackTrace,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo generar la descripción: $error'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isGeneratingWhatsappDescription = false);
      }
    }
  }

  /// The tenant's own public origin.
  ///
  /// `store_url` is the single canonical origin owner and the Edge function
  /// validates every `productUrl` against it (`assertStoreUrl`). A hardcoded
  /// domain here made product diagnostics fail for any tenant but one, so an
  /// unset or malformed origin now degrades visibly instead of lying.
  String get _storeOrigin {
    final websiteService = context.read<WebsiteService>();
    return WebsiteSeoSettingsAliases.normalizeHttpsOrigin(
      websiteService.getSetting('store_url', ''),
    );
  }

  /// The product's page as saved, which is the page a customer sees today.
  ///
  /// It used to be composed from the form fields, so an SKU typed and not yet
  /// saved produced an address that did not exist and Google was asked about
  /// it. A name typed and not saved was harmless only because the store
  /// answers a stale slug with a 301.
  Uri? get _storePageUri {
    final product = _existingProduct;
    if (product == null) return null;
    return productStorePageUri(
      storeUrl: _storeOrigin,
      productId: product.id,
      name: product.name,
      websiteName: product.websiteName,
      sku: product.sku,
    );
  }

  String? get _activeProductUrl => _storePageUri?.toString();

  /// The ERP loads the site settings only when their module opens, and
  /// without them `store_url` is empty: the form then had no page link and
  /// previewed Google without the store's name and templates. The form asks
  /// once when nobody loaded them before.
  Future<void> _ensureStoreSettings() async {
    final WebsiteService website;
    try {
      website = context.read<WebsiteService>();
    } on ProviderNotFoundException {
      return;
    }
    if (website.settings.isNotEmpty) return;
    _storeSettingsLoading = true;
    try {
      // A load already in flight is joined, not repeated (WebsiteService).
      await website.loadSettings();
    } finally {
      if (mounted) {
        setState(() {
          _storeSettingsLoading = false;
          // An unread setting is not a missing one: the row must not send
          // anyone to fix a `store_url` that is there.
          _storeSettingsUnread =
              website.settings.isEmpty && website.error != null;
        });
      }
    }
  }

  /// Opens the store in an ERP browser tab, like «Abrir en la tienda» in the
  /// product list. Inside a dialog that tab would open behind the dialog, so
  /// there (and when no more tabs fit) the system browser opens instead.
  Future<void> _openStorePage(Uri url) async {
    if (!widget.showInDialog) {
      String? workspaceId;
      try {
        workspaceId = context
            .read<WorkspaceManager>()
            .openBrowserWorkspace(url.toString(), title: 'Tienda web');
      } on ProviderNotFoundException {
        workspaceId = null;
      }
      if (workspaceId != null) return;
    }
    await _openWebsiteUrl(url.toString());
  }

  /// The page row shared by the General, SEO and WhatsApp tabs: a link only
  /// while the store shows the saved product, because it answers 404 for
  /// anything else; otherwise it says what is missing.
  Widget _buildStorePageRow(ThemeData theme, {required String title}) {
    final saved = _existingProduct;
    final savedLive = saved != null && saved.isActive && saved.isPublished;
    final liveAfterSave = _isActive && _isPublished;
    final item = _isServiceForm ? 'el servicio' : 'el producto';
    return ProductStoreStateBuilder(
      productId: savedLive ? saved.id : null,
      version: saved?.updatedAt,
      builder: (context, store) {
        final asking = store.presence == ProductStorePresence.loading;
        final blocked = store.presence == ProductStorePresence.blocked;
        final url = savedLive && !asking && !blocked ? _storePageUri : null;
        final String emptyText;
        if (saved == null) {
          emptyText = 'Aparece al guardar $item publicado.';
        } else if (!savedLive) {
          emptyText = liveAfterSave
              ? 'Se publica al guardar.'
              : 'Sin página: $item no está publicado.';
        } else if (blocked) {
          emptyText = 'Sin página: ${store.reason}.';
        } else if (asking) {
          emptyText = 'Revisando la tienda…';
        } else if (_storeSettingsLoading) {
          emptyText = 'Buscando la dirección de la tienda…';
        } else if (_storeSettingsUnread) {
          emptyText = 'No se pudo leer la dirección de la tienda; vuelve a '
              'abrir la ficha.';
        } else {
          emptyText = 'Falta la dirección de la tienda en Sitio web › '
              'Configuración.';
        }
        return _buildUrlToolRow(
          theme,
          title: title,
          url: url,
          emptyText: emptyText,
          onOpen: _openStorePage,
          note: url != null && !liveAfterSave
              ? 'Deja de verse al guardar.'
              : null,
        );
      },
    );
  }

  /// The Search Console property, exactly as the backend resolved it.
  ///
  /// The client cannot know whether the tenant's property is a domain or a
  /// URL-prefix property, so it never composes one; it reads the value the
  /// diagnostics response reported and otherwise offers no link.
  String get _reportedSearchConsoleProperty {
    final diagnostics = _googleDiagnostics;
    final searchConsole = diagnostics?['searchConsole'];
    final sitemap = diagnostics?['searchConsoleSitemap'];
    return _firstNonEmptyText([
      searchConsole is Map ? searchConsole['siteUrl']?.toString() : null,
      sitemap is Map ? sitemap['siteUrl']?.toString() : null,
    ]);
  }

  String? get _searchConsoleInspectionUrl {
    final productUrl = _activeProductUrl;
    final property = _reportedSearchConsoleProperty;
    if (productUrl == null || property.isEmpty) return null;
    return 'https://search.google.com/search-console/inspect'
        '?resource_id=${Uri.encodeComponent(property)}'
        '&id=${Uri.encodeComponent(productUrl)}';
  }

  String get _websitePreviewImageUrl {
    if (_selectedWebsiteImageBytes != null) return '';
    return _firstNonEmptyText([
      _websiteImageUrlOptimized,
      _websiteImageUrl,
      _imageUrlOptimized,
      _imageUrl,
      _websiteAdditionalImages.isNotEmpty
          ? _websiteAdditionalImages.first
          : null,
      _additionalImages.isNotEmpty ? _additionalImages.first : null,
    ]);
  }

  Future<void> _copyWebsiteText(String value, String label) async {
    if (value.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copiado'),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Future<void> _openWebsiteUrl(String? value) async {
    if (value == null || value.trim().isEmpty) return;
    final uri = Uri.tryParse(value.trim());
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _refreshGoogleDiagnostics() async {
    final productUrl = _activeProductUrl;
    if (_existingProduct?.id == null || productUrl == null) return;
    if (_isLoadingGoogleDiagnostics) return;
    final requestId = ++_googleDiagnosticsRequestId;
    setState(() {
      _isLoadingGoogleDiagnostics = true;
      _googleDiagnosticsError = null;
    });
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'google-product-diagnostics',
        body: {
          'productId': _existingProduct!.id,
          'productUrl': productUrl,
          'offerId': _existingProduct!.id,
        },
      );
      final data = response.data;
      if (!mounted || requestId != _googleDiagnosticsRequestId) return;
      setState(() {
        _googleDiagnostics = data is Map
            ? Map<String, dynamic>.from(data)
            : <String, dynamic>{'raw': data};
      });
    } catch (e) {
      if (!mounted || requestId != _googleDiagnosticsRequestId) return;
      setState(() => _googleDiagnosticsError = e.toString());
    } finally {
      if (mounted && requestId == _googleDiagnosticsRequestId) {
        setState(() => _isLoadingGoogleDiagnostics = false);
      }
    }
  }

  List<Widget> _buildWebsiteSeoFields(ThemeData theme) {
    final productUrl = _activeProductUrl;
    final seoCopy = _effectiveSeoCopy();
    final title = seoCopy.title;
    final description = seoCopy.description;
    final hasImage = _selectedWebsiteImageBytes != null ||
        _websitePreviewImageUrl.trim().isNotEmpty;

    return [
      Text(
        'Controla cómo debería entender Google este producto. Los campos vacíos usan nombre, descripción e imagen normal del producto.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 16),
      _buildReadinessPanel(
        theme,
        title: 'Preparación SEO',
        checks: [
          (
            ok: _isActive && _isPublished,
            label: 'Publicado',
            detail: 'El producto debe estar activo y visible en la tienda.',
          ),
          (
            ok: title.length >= 20 && title.length <= 120,
            label: 'Título útil',
            detail: 'Ideal: nombre + intención local, sin relleno.',
          ),
          (
            ok: description.length >= 80,
            label: 'Descripción suficiente',
            detail: 'Debe explicar producto, uso y contexto local.',
          ),
          (
            ok: hasImage,
            label: 'Imagen disponible',
            detail: 'Google necesita una imagen rastreable.',
          ),
        ],
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: _websiteSeoTitleController,
        decoration: InputDecoration(
          labelText: 'Título SEO',
          hintText: title,
          helperText: 'Vacío = título generado automáticamente.',
        ),
        maxLength: 120,
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _websiteSeoDescriptionController,
        decoration: InputDecoration(
          labelText: 'Meta descripción SEO',
          hintText: description,
          helperText: 'Vacío = descripción web/normal con refuerzo local.',
        ),
        maxLines: 4,
        maxLength: 320,
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _websiteSearchTermsController,
        decoration: const InputDecoration(
          labelText: 'Búsquedas objetivo',
          hintText: 'camara aro 26 Viña del Mar\ncamara bicicleta aro 26',
          helperText:
              'La primera frase refuerza el texto generado. Las demás quedan como guía editorial y nunca se publican como meta-keywords.',
        ),
        maxLines: 4,
      ),
      const SizedBox(height: 16),
      _buildGoogleSearchPreview(theme, title, description, productUrl),
      const SizedBox(height: 16),
      _buildStorePageRow(theme, title: 'URL pública'),
      const SizedBox(height: 10),
      _buildUrlToolRow(
        theme,
        title: 'Inspección en Search Console',
        url: switch (_searchConsoleInspectionUrl) {
          final inspection? => Uri.tryParse(inspection),
          null => null,
        },
        // The property comes from Google's own answer (see
        // `_reportedSearchConsoleProperty`), so a saved product still needs
        // «Consultar» once; «Guarda el producto» was wrong for it.
        emptyText: _activeProductUrl == null
            ? 'Aparece cuando el producto tiene página en la tienda.'
            : 'Aparece al tocar «Consultar» en Estado en Google APIs.',
        onOpen: (url) => _openWebsiteUrl(url.toString()),
      ),
      const SizedBox(height: 16),
      _buildGoogleDiagnosticsPanel(theme, showMerchant: false),
    ];
  }

  List<Widget> _buildWebsiteMerchantFields(ThemeData theme) {
    if (_isServiceForm) {
      return [
        Text(
          'Los servicios no se envían a Google Merchant. Para servicios, usa la pestaña SEO.',
          style: theme.textTheme.bodyMedium,
        ),
      ];
    }

    final hasImage = _selectedWebsiteImageBytes != null ||
        _websitePreviewImageUrl.trim().isNotEmpty;
    final price = _effectiveWebsitePrice;

    return [
      Text(
        'Estos datos describen la misma oferta que verá el cliente. Si completas '
        'un título o una descripción comercial, se usarán de forma coherente en '
        'la ficha pública, los datos estructurados, el checkout y Google Merchant.',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
      const SizedBox(height: 12),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Row(
          children: [
            const Text('Incluir en Google Merchant Center'),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'Shopping',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
        subtitle: Text(
          !_isActive
              ? 'Requiere que el producto esté activo.'
              : !_isPublished
                  ? 'Requiere que el producto esté publicado.'
                  : !_hasTaxClassification
                      ? 'Requiere clasificar el tratamiento tributario.'
                      : 'Lo añade al feed XML que lee Google Merchant.',
          style: TextStyle(
            color: (_isActive && _isPublished && _hasTaxClassification)
                ? null
                : theme.disabledColor,
          ),
        ),
        value: _isActive && _isPublished && _isGoogleMerchant,
        onChanged: (_isActive && _isPublished)
            ? (value) {
                if (value && !_hasTaxClassification) {
                  _showTaxClassificationRequired(
                    message:
                        'Google Merchant requiere clasificar IVA 19% o Exento.',
                  );
                  return;
                }
                setState(() => _isGoogleMerchant = value);
              }
            : null,
      ),
      const SizedBox(height: 16),
      _buildReadinessPanel(
        theme,
        title: 'Preparación Merchant',
        checks: [
          (
            ok: _isActive && _isPublished && _isGoogleMerchant,
            label: 'En feed',
            detail: 'Debe estar publicado y marcado para Shopping.',
          ),
          (
            ok: _hasTaxClassification,
            label: 'Tratamiento tributario',
            detail: 'Debe estar clasificado como IVA 19% o Exento.',
          ),
          (
            ok: _effectiveMerchantTitle.length >= 10,
            label: 'Título de producto',
            detail: 'Usa marca/modelo/tipo cuando el nombre normal sea débil.',
          ),
          (
            ok: price > 0,
            label: 'Precio válido',
            detail: 'Google necesita un precio final en CLP.',
          ),
          (
            ok: hasImage,
            label: 'Imagen de producto',
            detail: 'Debe ser clara y accesible públicamente.',
          ),
          (
            ok: _hasRequiredMerchantIdentifiers,
            label: 'Identificadores de producto',
            detail: 'Usa un GTIN válido o la combinación marca + MPN.',
          ),
        ],
      ),
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 700;
          final fields = [
            Expanded(
              flex: isNarrow ? 0 : 1,
              child: TextFormField(
                controller: _websiteMerchantTitleController,
                decoration: InputDecoration(
                  labelText: 'Título comercial público',
                  hintText: _effectiveMerchantTitle,
                  helperText:
                      'Vacío = nombre web/normal. También se envía a Merchant.',
                ),
              ),
            ),
            SizedBox(width: 16, height: isNarrow ? 16 : 0),
            Expanded(
              flex: isNarrow ? 0 : 1,
              child: TextFormField(
                controller: _websiteMerchantBrandController,
                decoration: InputDecoration(
                  labelText: 'Marca del fabricante',
                  hintText: _effectiveMerchantBrand,
                  helperText:
                      'Vacío = marca vinculada/normal. No inventes una marca.',
                ),
              ),
            ),
          ];
          return isNarrow
              ? Column(
                  children: fields
                      .map((widget) => widget is Expanded
                          ? SizedBox(
                              width: double.infinity,
                              child: widget.child,
                            )
                          : widget)
                      .toList(),
                )
              : Row(children: fields);
        },
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _websiteMerchantDescriptionController,
        decoration: InputDecoration(
          labelText: 'Descripción comercial pública',
          hintText: _effectiveMerchantDescription,
          helperText:
              'Vacío = descripción web/normal. También se envía a Merchant.',
        ),
        maxLines: 4,
      ),
      const SizedBox(height: 12),
      LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 700;
          final fields = [
            Expanded(
              flex: isNarrow ? 0 : 1,
              child: TextFormField(
                controller: _websiteMerchantGtinController,
                decoration: InputDecoration(
                  labelText: 'GTIN / EAN verificado',
                  hintText: _effectiveMerchantGtin.isEmpty
                      ? 'Opcional si no existe'
                      : _effectiveMerchantGtin,
                  helperText: 'Mejor identificador para Google Shopping.',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return null;
                  if (!isValidGtin(value)) {
                    return 'GTIN inválido: revisa checksum y prefijo GS1';
                  }
                  return null;
                },
              ),
            ),
            SizedBox(width: 16, height: isNarrow ? 16 : 0),
            Expanded(
              flex: isNarrow ? 0 : 1,
              child: TextFormField(
                controller: _websiteMerchantMpnController,
                decoration: InputDecoration(
                  labelText: 'MPN del fabricante',
                  hintText: _effectiveMerchantMpn.isEmpty
                      ? 'Solo si lo asignó el fabricante'
                      : _effectiveMerchantMpn,
                  helperText: 'No uses el SKU interno como MPN.',
                ),
              ),
            ),
            SizedBox(width: 16, height: isNarrow ? 16 : 0),
            Expanded(
              flex: isNarrow ? 0 : 1,
              child: TextFormField(
                controller: _websiteGoogleProductCategoryController,
                decoration: const InputDecoration(
                  labelText: 'Google product category',
                  hintText: '3618',
                  helperText: 'Vacío = categorización automática de Google.',
                ),
              ),
            ),
          ];
          return isNarrow
              ? Column(
                  children: fields
                      .map((widget) => widget is Expanded
                          ? SizedBox(
                              width: double.infinity,
                              child: widget.child,
                            )
                          : widget)
                      .toList(),
                )
              : Row(children: fields);
        },
      ),
      const SizedBox(height: 16),
      _buildMerchantPreview(theme),
      const SizedBox(height: 16),
      // The feed endpoint and the Merchant account are site-level integration
      // targets, not product data. They used to be hardcoded here with this
      // deployment's project reference, domain and account id.
      _buildGoogleDiagnosticsPanel(theme, showMerchant: true),
    ];
  }

  List<Widget> _buildWhatsappCatalogFields(ThemeData theme) {
    if (_isServiceForm) {
      return [
        Text(
          'Los servicios no se publican en el catálogo de productos de Meta. Para servicios, usa la publicación web y los flujos de mensajería interna.',
          style: theme.textTheme.bodyMedium,
        ),
      ];
    }

    final hasImage = _selectedWebsiteImageBytes != null ||
        _websitePreviewImageUrl.trim().isNotEmpty;
    final price = _effectiveWhatsappCatalogPrice;
    final productUrl = _activeProductUrl;

    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            const Text('Publicar en catálogo de Meta'),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'WhatsApp + Meta Ads',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
        subtitle: Text(
          !_isActive
              ? 'Requiere que el producto esté activo.'
              : !_isPublished
                  ? 'Requiere que el producto esté publicado.'
                  : _isWhatsappCatalog
                      ? 'Al guardar, publica o actualiza este producto en el catálogo compartido por WhatsApp y anuncios de Meta.'
                      : _existingProduct?.isWhatsappCatalog == true
                          ? 'Al guardar, retira este producto del catálogo de Meta.'
                          : 'Activa esta opción y guarda para publicar el producto en Meta.',
          style: TextStyle(
            color: (_isActive && _isPublished) ? null : theme.disabledColor,
          ),
        ),
        value: _isActive && _isPublished && _isWhatsappCatalog,
        onChanged: (_isActive && _isPublished)
            ? (value) => setState(() => _isWhatsappCatalog = value)
            : null,
      ),
      const SizedBox(height: 16),
      _buildReadinessPanel(
        theme,
        title: 'Sincronización Meta',
        checks: [
          (
            ok: _isActive && _isPublished && _isWhatsappCatalog,
            label: 'Marcado',
            detail: 'Debe estar activo, publicado y habilitado para Meta.',
          ),
          (
            ok: _effectiveWhatsappCatalogTitle.length >= 10,
            label: 'Título útil',
            detail: 'Debe leerse bien dentro del catálogo móvil.',
          ),
          (
            ok: _effectiveWhatsappCatalogDescription.length >= 20,
            label: 'Descripción clara',
            detail: 'Meta necesita una descripción corta y entendible.',
          ),
          (
            ok: price > 0,
            label: 'Precio válido',
            detail: 'El catálogo necesita un precio final en CLP.',
          ),
          (
            ok: hasImage,
            label: 'Imagen disponible',
            detail: 'Usa la imagen web o principal del producto.',
          ),
          (
            ok: productUrl != null,
            label: 'URL pública',
            detail: 'Guarda el producto para generar su enlace público.',
          ),
        ],
      ),
      const SizedBox(height: 16),
      ..._buildWhatsappStatusSection(theme),
      LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 700;
          final fields = [
            Expanded(
              flex: isNarrow ? 0 : 1,
              child: TextFormField(
                controller: _whatsappCatalogTitleController,
                decoration: InputDecoration(
                  labelText: 'Título de catálogo',
                  hintText: _effectiveWhatsappCatalogTitle,
                  helperText: 'Vacío = nombre web/normal.',
                ),
              ),
            ),
            SizedBox(width: 16, height: isNarrow ? 16 : 0),
            Expanded(
              flex: isNarrow ? 0 : 1,
              child: TextFormField(
                controller: _whatsappCatalogPriceController,
                decoration: InputDecoration(
                  labelText: 'Precio de catálogo',
                  hintText: price > 0 ? price.toStringAsFixed(0) : '0',
                  helperText: 'Vacío = precio web/normal.',
                  prefixText: 'CLP ',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9,.]')),
                ],
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return null;
                  final parsed = double.tryParse(text.replaceAll(',', '.'));
                  if (parsed == null || parsed < 0) {
                    return 'Ingresa un precio de catálogo válido';
                  }
                  return null;
                },
              ),
            ),
          ];
          return isNarrow
              ? Column(
                  children: fields
                      .map((widget) => widget is Expanded
                          ? SizedBox(
                              width: double.infinity,
                              child: widget.child,
                            )
                          : widget)
                      .toList(),
                )
              : Row(children: fields);
        },
      ),
      const SizedBox(height: 12),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Text(
            'Descripción para el catálogo',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          OutlinedButton.icon(
            onPressed: _isGeneratingWhatsappDescription
                ? null
                : _generateWhatsappCatalogDescription,
            icon: _isGeneratingWhatsappDescription
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome_outlined, size: 18),
            label: Text(
              _isGeneratingWhatsappDescription
                  ? 'Generando...'
                  : 'Generar con IA',
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      TextFormField(
        controller: _whatsappCatalogDescriptionController,
        decoration: InputDecoration(
          labelText: 'Descripción de catálogo',
          hintText: _effectiveWhatsappCatalogDescription,
          helperText:
              'Vacío = descripción web/normal. Mínimo 20 caracteres efectivos.',
        ),
        maxLines: 4,
      ),
      const SizedBox(height: 16),
      _buildWhatsappCatalogPreview(theme),
      const SizedBox(height: 16),
      _buildStorePageRow(theme, title: 'URL pública del producto'),
    ];
  }

  /// Honest Meta catalog visibility state. Meta accepts catalog uploads
  /// asynchronously: a product can be uploaded (it has a Meta product id) and
  /// still be hidden from customers until Meta sets its WhatsApp review state
  /// to APPROVED. We therefore never claim "visible" from upload success alone.
  List<Widget> _buildWhatsappStatusSection(ThemeData theme) {
    final product = _existingProduct;
    // Only meaningful for an already-saved product that is (or was) on WhatsApp.
    if (product?.id == null) return const [];
    if (!(product!.isWhatsappCatalog || _whatsappStatusOverride != null)) {
      return const [];
    }

    final status = _whatsappStatusOverride ?? product.whatsappCatalogSyncStatus;
    final review = _whatsappReviewOverride;
    final error = product.whatsappCatalogSyncError;
    final urlMatches = product.whatsappCatalogUrlMatches;
    final syncedUrl = product.whatsappCatalogSyncedUrl;

    final ({Color color, IconData icon, String label, String detail}) info =
        switch (status) {
      'customer_visible' => (
          color: Colors.green,
          icon: Icons.verified_outlined,
          label: 'Sincronizado con Meta',
          detail: 'Meta aprobó el producto para WhatsApp. También puede usarse '
              'en anuncios de catálogo de Instagram y Facebook.',
        ),
      'under_review' => (
          color: Colors.orange,
          icon: Icons.hourglass_top_outlined,
          label: 'En revisión por Meta',
          detail:
              'Meta recibió el producto pero aún no lo muestra a los clientes. '
              'La aprobación es automática y puede tardar. Vuelve a verificar más tarde.',
        ),
      'rejected' => (
          color: theme.colorScheme.error,
          icon: Icons.block_outlined,
          label: 'Rechazado por Meta',
          detail: 'Meta rechazó el producto. Revisa título, descripción, '
              'imagen y precio, y vuelve a sincronizar.',
        ),
      'removed' => (
          color: theme.colorScheme.onSurfaceVariant,
          icon: Icons.remove_circle_outline,
          label: 'Retirado del catálogo',
          detail: 'El producto no está publicado en el catálogo de Meta.',
        ),
      'pending' => (
          color: Colors.orange,
          icon: Icons.cloud_upload_outlined,
          label: 'Pendiente de subir',
          detail: 'Aún no está en el catálogo de Meta. Guarda o sincroniza '
              'para subirlo.',
        ),
      'failed' => (
          color: theme.colorScheme.error,
          icon: Icons.error_outline,
          label: 'Error de sincronización',
          detail: error ?? 'No se pudo sincronizar con Meta.',
        ),
      _ => (
          color: theme.colorScheme.onSurfaceVariant,
          icon: Icons.help_outline,
          label: 'Estado desconocido',
          detail: 'Verifica el estado actual del producto en Meta.',
        ),
    };

    return [
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: info.color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: info.color.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(info.icon, color: info.color, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    info.label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: info.color,
                    ),
                  ),
                ),
                if (review != null && review.isNotEmpty)
                  Text(
                    'Meta: $review',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(info.detail, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  urlMatches == true
                      ? Icons.link_outlined
                      : urlMatches == false
                          ? Icons.link_off_outlined
                          : Icons.help_outline,
                  size: 17,
                  color: urlMatches == true
                      ? Colors.green.shade700
                      : urlMatches == false
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    urlMatches == true
                        ? 'Enlace limpio verificado en Meta.'
                        : urlMatches == false
                            ? 'Meta todavía conserva un enlace distinto. Sincroniza nuevamente.'
                            : 'El enlace guardado en Meta todavía no ha sido verificado.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: urlMatches == false
                          ? theme.colorScheme.error
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            if (syncedUrl != null && syncedUrl.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                syncedUrl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _isRefreshingWhatsappStatus
                    ? null
                    : _refreshWhatsappCatalogStatus,
                icon: _isRefreshingWhatsappStatus
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh, size: 18),
                label: Text(
                  _isRefreshingWhatsappStatus
                      ? 'Verificando...'
                      : 'Re-verificar estado',
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  Future<void> _refreshWhatsappCatalogStatus() async {
    final productId = _existingProduct?.id;
    if (productId == null) return;
    setState(() => _isRefreshingWhatsappStatus = true);
    try {
      final result =
          await WhatsAppCatalogSyncService().refreshStatus(productId);
      if (!mounted) return;
      setState(() {
        _whatsappStatusOverride = result.syncStatus;
        _whatsappReviewOverride = result.whatsappReview;
        if (result.syncStatus != null) {
          _existingProduct = _existingProduct?.copyWith(
            whatsappCatalogSyncStatus: result.syncStatus,
            whatsappCatalogSyncStatusHasValue: true,
            whatsappCatalogSyncedUrl: result.storedUrl,
            whatsappCatalogSyncedUrlHasValue: true,
            whatsappCatalogUrlMatches: result.urlMatches,
            whatsappCatalogUrlMatchesHasValue: true,
            whatsappCatalogVerifiedAt: DateTime.now(),
            whatsappCatalogVerifiedAtHasValue: true,
          );
        }
      });
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isRefreshingWhatsappStatus = false);
    }
  }

  Widget _buildReadinessPanel(
    ThemeData theme, {
    required String title,
    required List<({bool ok, String label, String detail})> checks,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color:
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: checks
                .map(
                  (check) => Tooltip(
                    message: check.detail,
                    child: Chip(
                      visualDensity: VisualDensity.compact,
                      avatar: Icon(
                        check.ok
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        size: 18,
                      ),
                      label: Text(check.label),
                      backgroundColor: check.ok
                          ? Colors.green.withValues(alpha: 0.12)
                          : theme.colorScheme.errorContainer,
                      labelStyle: TextStyle(
                        color: check.ok
                            ? Colors.green.shade800
                            : theme.colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                )
                .toList(growable: false),
          ),
        ],
      ),
    );
  }

  Widget _buildGoogleSearchPreview(
    ThemeData theme,
    String title,
    String description,
    String? productUrl,
  ) {
    // The placeholder must not name another tenant's domain. When the real URL
    // is unavailable the preview says so instead of showing a plausible lie.
    final origin = _storeOrigin;
    final shownUrl = productUrl ??
        (origin.isEmpty
            ? 'Define la URL pública del sitio para ver la ruta real'
            : '$origin/productos/…');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Vista previa en Google',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              color: const Color(0xff1a0dab),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            shownUrl,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: const Color(0xff006621),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.35),
          ),
        ],
      ),
    );
  }

  Widget _buildMerchantPreview(ThemeData theme) {
    final imageUrl = _websitePreviewImageUrl;
    final price = ChileanUtils.formatCurrency(_effectiveWebsitePrice);
    final inStock = !_tracksInventoryInForm ||
        (int.tryParse(_inventoryQtyController.text) ?? 0) > 0;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 92,
              height: 92,
              child: _selectedWebsiteImageBytes != null
                  ? Image.memory(_selectedWebsiteImageBytes!, fit: BoxFit.cover)
                  : ImageService.buildProductImage(
                      imageUrl: imageUrl,
                      size: 92,
                      isListThumbnail: false,
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Vista previa Merchant',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _effectiveMerchantTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$price CLP',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${inStock ? 'En stock' : 'Agotado'} · '
                  '${_effectiveMerchantBrand.isEmpty ? 'Marca pendiente' : _effectiveMerchantBrand}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWhatsappCatalogPreview(ThemeData theme) {
    final imageUrl = _websitePreviewImageUrl;
    final price = ChileanUtils.formatCurrency(_effectiveWhatsappCatalogPrice);
    final description = _effectiveWhatsappCatalogDescription;
    final inStock = !_tracksInventoryInForm ||
        (int.tryParse(_inventoryQtyController.text) ?? 0) > 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 104,
              height: 104,
              child: _selectedWebsiteImageBytes != null
                  ? Image.memory(_selectedWebsiteImageBytes!, fit: BoxFit.cover)
                  : ImageService.buildProductImage(
                      imageUrl: imageUrl,
                      size: 104,
                      isListThumbnail: false,
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.chat_outlined,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Vista previa WhatsApp',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _effectiveWhatsappCatalogTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  price,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.3,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  inStock ? 'Disponible' : 'Agotado',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: inStock
                        ? Colors.green.shade800
                        : theme.colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// An address that reads, copies and opens. It shows without `https://` so
  /// it fits; copying and opening use the full address.
  Widget _buildUrlToolRow(
    ThemeData theme, {
    required String title,
    required Uri? url,
    required String emptyText,
    required Future<void> Function(Uri url) onOpen,
    String? note,
  }) {
    final scheme = theme.colorScheme;
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      height: 1.35,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                if (url == null)
                  Text(emptyText, style: mutedStyle)
                else
                  Semantics(
                    link: true,
                    child: InkWell(
                      onTap: () => onOpen(url),
                      borderRadius: BorderRadius.circular(4),
                      child: Text(
                        '${url.host}${url.path}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.primary,
                          decoration: TextDecoration.underline,
                          decorationColor: scheme.primary,
                        ),
                      ),
                    ),
                  ),
                if (note != null) ...[
                  const SizedBox(height: 4),
                  Text(note, style: mutedStyle),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copiar enlace',
            onPressed: url == null
                ? null
                : () => _copyWebsiteText(url.toString(), 'Enlace'),
            icon: const Icon(Icons.copy_outlined),
          ),
          IconButton(
            tooltip: 'Abrir',
            onPressed: url == null ? null : () => onOpen(url),
            icon: const Icon(Icons.open_in_new_outlined),
          ),
        ],
      ),
    );
  }

  Widget _buildGoogleDiagnosticsPanel(
    ThemeData theme, {
    required bool showMerchant,
  }) {
    final productUrl = _activeProductUrl;
    final diagnostics = _googleDiagnostics;
    final searchConsole = diagnostics?['searchConsole'] is Map
        ? Map<String, dynamic>.from(diagnostics!['searchConsole'] as Map)
        : null;
    final merchant = diagnostics?['merchant'] is Map
        ? Map<String, dynamic>.from(diagnostics!['merchant'] as Map)
        : null;
    final sitemap = diagnostics?['searchConsoleSitemap'] is Map
        ? Map<String, dynamic>.from(diagnostics!['searchConsoleSitemap'] as Map)
        : null;
    final searchConsoleNeedsConnection =
        searchConsole?['connectRequired'] == true ||
            searchConsole?['reconnectRequired'] == true ||
            sitemap?['connectRequired'] == true ||
            sitemap?['reconnectRequired'] == true ||
            (searchConsole?['configured'] == false);
    final serviceAccountAccessRequired =
        searchConsole?['grantServiceAccountRequired'] == true ||
            sitemap?['grantServiceAccountRequired'] == true;
    final serviceAccountEmail = _firstNonEmptyText([
      searchConsole?['serviceAccountEmail']?.toString(),
      sitemap?['serviceAccountEmail']?.toString(),
    ]);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.api_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Estado en Google APIs',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Only product-scoped actions live here. Connecting Search Console,
          // submitting the sitemap and refreshing the Merchant feed act on the
          // whole site, so they belong to the SEO center; offering them inside
          // one product's form made a site operation look product-scoped.
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: productUrl == null || _isLoadingGoogleDiagnostics
                      ? null
                      : _refreshGoogleDiagnostics,
                  icon: _isLoadingGoogleDiagnostics
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_outlined),
                  label: const Text('Consultar'),
                ),
                TextButton.icon(
                  onPressed: () => context.push('/website/seo'),
                  icon: const Icon(Icons.travel_explore_outlined),
                  label: const Text('Operaciones del sitio'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            productUrl == null
                ? _storeOrigin.isEmpty
                    ? 'Define la URL pública en Sitio web > Configuración para '
                        'poder consultar estados reales.'
                    : 'Guarda el producto para consultar estados reales.'
                : searchConsoleNeedsConnection
                    ? 'Search Console no está conectado para esta tienda. La '
                        'conexión se realiza una vez desde el Centro SEO.'
                    : 'Estados reportados por Google para este producto. '
                        'Consultar no solicita rastreo ni indexación.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.35,
            ),
          ),
          if (serviceAccountAccessRequired &&
              serviceAccountEmail.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Search Console no autoriza a la cuenta técnica de esta tienda. '
              'Resuélvelo una vez desde el Centro SEO; este producto no puede '
              'diagnosticarse hasta entonces.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w700,
                height: 1.35,
              ),
            ),
          ],
          if (_googleDiagnosticsError != null) ...[
            const SizedBox(height: 10),
            Text(
              _googleDiagnosticsError!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
          if (_isLoadingGoogleDiagnostics && diagnostics == null) ...[
            const SizedBox(height: 10),
            Text(
              'Consultando estados reales en Google...',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (diagnostics != null) ...[
            const SizedBox(height: 12),
            _buildDiagnosticsStatusLine(
              theme,
              'Search Console',
              searchConsole,
            ),
            _buildDiagnosticsStatusLine(
              theme,
              'Sitemap',
              sitemap,
            ),
            if (showMerchant)
              _buildDiagnosticsStatusLine(
                theme,
                'Merchant',
                merchant,
              ),
          ],
          const SizedBox(height: 12),
          Text(
            'La conexión con Google, el envío del sitemap y la actualización '
            'del feed pertenecen al sitio completo y se operan en el Centro '
            'SEO.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagnosticsStatusLine(
    ThemeData theme,
    String label,
    Map<String, dynamic>? data,
  ) {
    final configured = data?['configured'] == true;
    final ok = data?['ok'] == true;
    final failed = data?['ok'] == false;
    final feedEligibility = data?['feedEligibility'] is Map
        ? Map<String, dynamic>.from(data!['feedEligibility'] as Map)
        : null;
    final feedReasons = feedEligibility?['reasons'] is List
        ? (feedEligibility!['reasons'] as List)
            .map((reason) => reason.toString().trim())
            .where((reason) => reason.isNotEmpty)
            .toList(growable: false)
        : const <String>[];
    final feedWarnings = feedEligibility?['warnings'] is List
        ? (feedEligibility!['warnings'] as List)
            .map((warning) => warning.toString().trim())
            .where((warning) => warning.isNotEmpty)
            .toList(growable: false)
        : const <String>[];
    final status = _firstNonEmptyText([
      _diagnosticsStatusLabel(data?['status']),
      data?['verdict']?.toString(),
      data?['coverageState']?.toString(),
      data?['status']?.toString(),
      ok
          ? 'Conectado'
          : failed
              ? 'Error'
              : configured
                  ? 'Conectado'
                  : 'No conectado',
    ]);
    final error = _firstNonEmptyText([
      data?['error']?.toString(),
      data?['availableSitesError']?.toString(),
      if (data?['canonicalMatches'] == false)
        'Google todavía no eligió la URL limpia como canónica.',
      if (feedReasons.isNotEmpty) feedReasons.join(' '),
    ]);
    final details = <String>[
      ...feedWarnings,
      if (_firstNonEmptyText([data?['googleCanonical']?.toString()]).isNotEmpty)
        'Canónica Google: ${data?['googleCanonical']}',
      if (_firstNonEmptyText([data?['lastCrawlTime']?.toString()]).isNotEmpty)
        'Último rastreo: ${data?['lastCrawlTime']}',
      if (_firstNonEmptyText([data?['lastSubmitted']?.toString()]).isNotEmpty)
        'Sitemap enviado: ${data?['lastSubmitted']}',
      if (_firstNonEmptyText([data?['lastDownloaded']?.toString()]).isNotEmpty)
        'Sitemap leído: ${data?['lastDownloaded']}',
      if (_firstNonEmptyText([data?['serviceAccountEmail']?.toString()])
          .isNotEmpty)
        'Cuenta técnica: ${data?['serviceAccountEmail']}',
    ];
    final availableSites = data?['availableSites'] is List
        ? (data!['availableSites'] as List)
            .whereType<Map>()
            .map((site) => _firstNonEmptyText([
                  site['siteUrl']?.toString(),
                ]))
            .where((siteUrl) => siteUrl.isNotEmpty)
            .take(3)
            .toList(growable: false)
        : const <String>[];
    final iconColor = ok
        ? Colors.green.shade700
        : failed
            ? theme.colorScheme.error
            : theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                ok
                    ? Icons.check_circle_outline
                    : failed
                        ? Icons.error_outline
                        : Icons.info_outline,
                size: 18,
                color: iconColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$label: $status',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: failed ? theme.colorScheme.error : null,
                  ),
                ),
              ),
            ],
          ),
          if (error.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                error,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                  height: 1.35,
                ),
              ),
            ),
          ],
          if (availableSites.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                'Propiedades visibles: ${availableSites.join(', ')}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ),
          ],
          if (details.isNotEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 26),
              child: Text(
                details.join(' · '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String? _diagnosticsStatusLabel(dynamic status) {
    final value = status?.toString().trim();
    if (value == null || value.isEmpty) return null;
    switch (value) {
      case 'not_in_feed':
        return 'No se envia al feed';
      case 'not_found_or_not_ready':
        return 'No encontrado / procesando';
      case 'merchant_access_denied':
        return 'Sin acceso a Merchant Center';
      case 'approved':
        return 'Aprobado';
      case 'disapproved':
        return 'Rechazado';
      case 'pending':
        return 'Pendiente';
      default:
        return null;
    }
  }

  List<Widget> _buildSetConfigurationFields(ThemeData theme) {
    // Una ficha que ya existe y no es juego se convierte con «Convertir en
    // juego» (R-76): la base traspasa sus unidades a las piezas a costo.
    final existing = _existingProduct;
    if (existing?.id != null && !existing!.isSet) {
      if (existing.isMerged) return [_buildMergedIntoRow(theme, existing)];
      return [
        ProductSetConversionPanel(
          productId: existing.id!,
          onConvert: ({String? setId}) => _openSetConversion(setId: setId),
        ),
      ];
    }
    final price =
        double.tryParse(_priceController.text.replaceAll(',', '.')) ?? 0;
    final cost =
        double.tryParse(_costController.text.replaceAll(',', '.')) ?? 0;

    return [
      SetConfigurationWidget(
        isSet: _isSet,
        canChangeSetStatus: _existingProduct == null,
        setType: _setType,
        components: _setComponents,
        onIsSetChanged: _handleSetStatusChanged,
        onSetTypeChanged: (value) => setState(() => _setType = value),
        onComponentsChanged: (value) => setState(() => _setComponents = value),
        parentProductName: _nameController.text.trim(),
        parentProductSku: _skuController.text.trim(),
        parentPrice: price,
        parentCost: cost,
      ),
    ];
  }

  /// Abre «Convertir en juego». Dentro del editor en diálogo se abre encima,
  /// también en diálogo, para no perder lo que la ficha tiene abierto. Si la
  /// conversión pasa, la ficha se vuelve a leer: ahora es el juego o quedó
  /// unida a uno.
  Future<void> _openSetConversion({String? setId}) async {
    final productId = _existingProduct?.id;
    if (productId == null) return;
    Object? result;
    if (widget.showInDialog) {
      result = await showGeneralDialog<Object?>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: false,
        barrierLabel: 'Cerrar convertir en juego',
        barrierColor: Colors.black.withValues(alpha: 0.5),
        pageBuilder: (dialogContext, _, __) => SafeArea(
          minimum: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1440, maxHeight: 940),
              child: Material(
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.circular(14),
                child: ProductSetConversionPage(
                  productId: productId,
                  initialSetId: setId,
                  includeWorkspaceShell: false,
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      final route = productSetConversionRoute(productId, setId: setId);
      WorkspaceManager? workspace;
      try {
        workspace = context.read<WorkspaceManager>();
      } on ProviderNotFoundException {
        workspace = null;
      }
      result = workspace != null
          ? await workspace.pushActiveWorkspace<Object?>(route)
          : await context.push<Object?>(route);
    }
    if (!mounted || result is! ProductSetConversionResult) return;
    await _loadProduct();
  }

  /// Una ficha unida a otra (por «Unir» o al unirse a un juego): su stock y
  /// su historia están en la que quedó.
  Widget _buildMergedIntoRow(ThemeData theme, Product product) {
    final targetId = product.mergedIntoProductId!;
    return Row(
      children: [
        Expanded(
          child: Text(
            'Unida a otra ficha',
            style: theme.textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        OutlinedButton(
          onPressed: () => context.push('/inventory/products/$targetId/edit'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('Abrir la que quedó'),
        ),
      ],
    );
  }

  void _handleSetStatusChanged(bool value) {
    final existing = _existingProduct;
    if (value && existing != null && existing.inventoryQty != 0) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Ajusta el stock de este producto a cero antes de convertirlo en juego.',
            ),
          ),
        );
      return;
    }
    setState(() {
      _isSet = value;
      _fullSetsAvailable = value ? 0 : null;
      if (value) _inventoryQtyController.text = '0';
    });
  }

  List<Widget> _buildDescriptionFields(ThemeData theme) {
    return [
      if (_isServiceForm) ...[
        Text(
          'Piensa este campo como el texto que verá el cliente en la factura. Debe ser breve, preciso y entendible, no una ficha técnica larga.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        _buildServiceSummaryPreview(
          theme,
          label: 'Base sugerida para factura',
          value: _defaultServiceClientDescription.isEmpty
              ? 'Selecciona un perfil estructurado para ver una sugerencia.'
              : _defaultServiceClientDescription,
        ),
        const SizedBox(height: 12),
      ],
      TextFormField(
        controller: _descriptionController,
        decoration: InputDecoration(
          labelText: _isServiceForm
              ? 'Descripción para factura / ventas'
              : 'Descripción detallada',
          hintText: _isServiceForm
              ? 'Ej. Regulación completa de frenos delantero y trasero.'
              : 'Materiales, especificaciones técnicas, beneficios y advertencias.',
        ),
        maxLines: 6,
      ),
      if (_isServiceForm) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _defaultServiceClientDescription.isEmpty
                ? null
                : _applySuggestedServiceDescription,
            icon: const Icon(Icons.assignment_turned_in_outlined),
            label: const Text('Usar sugerencia estructurada'),
          ),
        ),
      ],
    ];
  }

  Widget _buildWebsiteMediaFields(ThemeData theme) {
    final hasWebsiteImage = _selectedWebsiteImageBytes != null ||
        _websiteImageUrl != null ||
        _websiteImageUrlOptimized != null;
    final displayImageUrl = hasWebsiteImage
        ? (_websiteImageUrlOptimized ?? _websiteImageUrl)
        : (_imageUrlOptimized ?? _imageUrl);
    final galleryPreview = _websiteAdditionalImages.isNotEmpty
        ? _websiteAdditionalImages
        : _additionalImages;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 720;
          final preview = SizedBox(
            width: isNarrow ? double.infinity : 220,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: _selectedWebsiteImageBytes != null
                              ? Image.memory(
                                  _selectedWebsiteImageBytes!,
                                  fit: BoxFit.cover,
                                )
                              : ImageService.buildProductImage(
                                  imageUrl: displayImageUrl,
                                  size: double.infinity,
                                  isListThumbnail: false,
                                ),
                        ),
                      ),
                      Positioned(
                        top: 10,
                        left: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: hasWebsiteImage
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            hasWebsiteImage
                                ? 'Imagen web'
                                : 'Usa imagen normal',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: hasWebsiteImage
                                  ? theme.colorScheme.onPrimaryContainer
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      if (hasWebsiteImage)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: Material(
                            color: theme.colorScheme.errorContainer,
                            shape: const CircleBorder(),
                            child: IconButton(
                              onPressed: _clearWebsiteMainImage,
                              icon: Icon(
                                Icons.delete_outline,
                                color: theme.colorScheme.error,
                              ),
                              tooltip: 'Usar imagen normal',
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _selectWebsiteMainImage,
                  icon: const Icon(Icons.upload_outlined),
                  label: Text(
                    hasWebsiteImage
                        ? 'Cambiar imagen web'
                        : 'Definir imagen web',
                  ),
                ),
              ],
            ),
          );

          final controlsContent = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.language_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Imágenes exclusivas para la tienda online',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Si no defines imágenes acá, la web usa la imagen y galería normal del producto.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Galería web',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    _websiteAdditionalImages.isEmpty
                        ? 'Usando galería normal'
                        : '${_websiteAdditionalImages.length} imágenes web',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_isUploadingWebsiteGalleryImage)
                    SizedBox(
                      width: 64,
                      height: 64,
                      child: Card(
                        elevation: 0,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ...galleryPreview.map(
                    (url) => Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Opacity(
                          opacity: _websiteAdditionalImages.isEmpty ? 0.65 : 1,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox(
                              width: 68,
                              height: 68,
                              child: ImageService.buildProductImage(
                                imageUrl: url,
                                size: 68,
                                isListThumbnail: true,
                              ),
                            ),
                          ),
                        ),
                        if (_websiteAdditionalImages.isNotEmpty)
                          Positioned(
                            top: -8,
                            right: -8,
                            child: Material(
                              shape: const CircleBorder(),
                              color: Colors.black.withValues(alpha: 0.6),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => _removeWebsiteGalleryImage(url),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.close,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isUploadingWebsiteGalleryImage
                        ? null
                        : _addWebsiteGalleryImage,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('Agregar foto web'),
                  ),
                  if (_websiteAdditionalImages.isNotEmpty)
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _websiteAdditionalImages.clear()),
                      icon: const Icon(Icons.restore_outlined),
                      label: const Text('Usar galería normal'),
                    ),
                ],
              ),
            ],
          );

          if (isNarrow) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                preview,
                const SizedBox(height: 18),
                controlsContent,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              preview,
              const SizedBox(width: 20),
              Expanded(child: controlsContent),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildMediaFields(ThemeData theme) {
    return [
      AspectRatio(
        aspectRatio: 1,
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: _selectedImageBytes != null
                    ? Image.memory(
                        _selectedImageBytes!,
                        fit: BoxFit.cover,
                      )
                    : ImageService.buildProductImage(
                        imageUrl: _imageUrl,
                        size: double.infinity,
                        isListThumbnail: false,
                      ),
              ),
            ),
            Positioned(
              bottom: 12,
              left: 12,
              right: 12,
              child: FilledButton.icon(
                onPressed: _selectMainImage,
                icon: const Icon(Icons.upload_outlined),
                label: Text(
                  _selectedImageBytes != null || _imageUrl != null
                      ? 'Cambiar imagen principal'
                      : 'Agregar imagen',
                ),
              ),
            ),
            if (_selectedImageBytes != null || _imageUrl != null)
              Positioned(
                top: 8,
                right: 8,
                child: Material(
                  color: theme.colorScheme.errorContainer,
                  shape: const CircleBorder(),
                  child: IconButton(
                    onPressed: _clearMainImage,
                    icon: Icon(Icons.delete_outline,
                        color: theme.colorScheme.error),
                    tooltip: 'Quitar imagen',
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'Galería adicional',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            '${_additionalImages.length} imágenes',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          if (_isUploadingGalleryImage)
            SizedBox(
              width: 64,
              height: 64,
              child: Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
          ..._additionalImages.map(
            (url) => Stack(
              clipBehavior: Clip.none,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 68,
                    height: 68,
                    child: ImageService.buildProductImage(
                      imageUrl: url,
                      size: 68,
                      isListThumbnail: true,
                    ),
                  ),
                ),
                Positioned(
                  top: -8,
                  right: -8,
                  child: Material(
                    shape: const CircleBorder(),
                    color: Colors.black.withValues(alpha: 0.6),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _removeGalleryImage(url),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.close,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: _isUploadingGalleryImage ? null : _addGalleryImage,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Agregar foto'),
          ),
        ],
      ),
    ];
  }
}

// Searchable Category Dialog
class _CategorySearchDialog extends StatefulWidget {
  final List<category_models.Category> categories;

  const _CategorySearchDialog({required this.categories});

  @override
  State<_CategorySearchDialog> createState() => _CategorySearchDialogState();
}

class _CategorySearchDialogState extends State<_CategorySearchDialog> {
  final TextEditingController _searchController = TextEditingController();
  List<category_models.Category> _filteredCategories = [];

  @override
  void initState() {
    super.initState();
    _filteredCategories = widget.categories;
    _searchController.addListener(_filterCategories);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _filterCategories() {
    final query = RowSearch(_searchController.text);
    setState(() {
      if (query.isEmpty) {
        _filteredCategories = widget.categories;
      } else {
        _filteredCategories = widget.categories
            .where((cat) => query.matches([cat.fullPath]))
            .toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final isMobile = MediaQuery.of(context).size.width < 600;

      return Dialog(
        insetPadding: isMobile
            ? const EdgeInsets.all(16)
            : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        child: Container(
          width: isMobile ? double.infinity : 500,
          height: 600,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Seleccionar Categoría',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Search bar
              TextField(
                controller: _searchController,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Buscar categoría',
                  hintText: 'Escriba para filtrar...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchController.clear();
                            _filterCategories();
                          },
                        )
                      : null,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              // Results count
              Text(
                '${_filteredCategories.length} categoría${_filteredCategories.length != 1 ? 's' : ''} encontrada${_filteredCategories.length != 1 ? 's' : ''}',
                style: TextStyle(color: Colors.grey[600], fontSize: 12),
              ),
              const SizedBox(height: 8),
              const Divider(),
              // Category list
              Expanded(
                child: _filteredCategories.isEmpty
                    ? const Center(
                        child: Text(
                          'No se encontraron categorías',
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    : ListView.builder(
                        itemCount: _filteredCategories.length,
                        itemBuilder: (context, index) {
                          final category = _filteredCategories[index];
                          final indent = category.level * 16.0;

                          return ListTile(
                            contentPadding: EdgeInsets.only(
                              left: 16 + indent,
                              right: 16,
                            ),
                            leading: Icon(
                              category.level == 0
                                  ? Icons.folder
                                  : Icons.subdirectory_arrow_right,
                              color: Theme.of(context).primaryColor,
                            ),
                            title: Text(
                              category.name,
                              style: TextStyle(
                                fontWeight: category.level == 0
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            subtitle: category.level > 0
                                ? Text(
                                    category.fullPath,
                                    style: const TextStyle(fontSize: 12),
                                  )
                                : null,
                            onTap: () => Navigator.pop(context, category),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
