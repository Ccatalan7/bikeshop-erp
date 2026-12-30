import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:vinabike_erp/shared/utils/row_search.dart';

import '../config/bike_colors.dart';
import '../config/bike_intake_answers.dart';
import '../config/bike_sheet_options.dart';
import '../config/brake_canonical_data.dart';
import '../config/bottom_bracket_canonical_data.dart';
import '../config/drivetrain_canonical_data.dart';
import '../config/wheel_canonical_data.dart';
import '../models/bikeshop_models.dart';
import '../models/bike_fact_origin.dart';
import '../services/bike_edits_join.dart';
import '../services/bike_identity_draft.dart'
    show BikeIdentityDraft, bikeImageExtension, kBikeImagesBucket;
import '../services/bikeshop_service.dart';
import '../services/bike_model_link.dart';
import '../services/bike_photo_analysis.dart';
import '../services/bike_type_review.dart';
import '../services/bike_intake_photos.dart';
import '../services/phone_handoff.dart';
import '../widgets/bike_color_field.dart';
import '../widgets/bike_intake_card.dart';
import '../widgets/bike_model_versions.dart';
import '../widgets/bike_photo_capture.dart';
import 'bike_guided_camera_page.dart';
import '../services/workshop_command_notices.dart';
import '../services/workshop_command_outbox.dart';
import '../widgets/bike_system_controller.dart';
import '../../../shared/services/image_service.dart';
import '../../../shared/services/bike_catalog_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/form_draft_scope.dart';
import '../../../shared/utils/error_words.dart';

enum _BikeAggregateLoadState {
  creating,
  loading,
  loadedWithoutProfile,
  loadedWithProfile,
  failed,
  conflicted,
  outcomeUnknown,
}

enum _BikeMobileAction { next, quickSave, delete }

bool _isKnownAxleInterface(String? value) =>
    value != null && kAxleInterfaceLabels.containsKey(value);

/// La fila «Otra medida…» de «Llanta (BSD)»: no es un BSD (ninguno es
/// negativo); elegirla muestra la tabla ISO entera.
const int _kOtherWheelBsd = -1;

const List<int> kBikeRotorSizeOptions = [140, 160, 180, 203, 220];
const List<int> kBikeFrontChainringCountOptions = [1, 2, 3];
const List<int> kBikeFrontHubSpacingOptions = [74, 100, 110, 135, 150];
const List<int> kBikeSpokeHoleOptions = [20, 24, 28, 32, 36, 40, 48];

class _DrivetrainBreakdown {
  final int frontChainringCount;
  final int rearCogCount;

  const _DrivetrainBreakdown({
    required this.frontChainringCount,
    required this.rearCogCount,
  });

  int get totalSpeeds => frontChainringCount * rearCogCount;

  String get configValue {
    if (frontChainringCount == 1 && rearCogCount == 1) {
      return 'singlespeed';
    }
    return '${frontChainringCount}x$rearCogCount';
  }
}

class _BikeTypeKernelDefaults {
  final String? suspensionLayout;
  final List<String>? allowedSuspensionLayouts;
  final String? drivetrainConfig;
  final String? freehubType;

  const _BikeTypeKernelDefaults({
    this.suspensionLayout,
    this.allowedSuspensionLayouts,
    this.drivetrainConfig,
    this.freehubType,
  });
}

/// Keeps the technical map square while allowing it to yield vertical space
/// inside the bounded desktop preview pane.
class BikeTechnicalNavigatorController extends StatelessWidget {
  final Widget child;
  final bool fitControllerToAvailableHeight;

  const BikeTechnicalNavigatorController({
    super.key,
    required this.child,
    this.fitControllerToAvailableHeight = false,
  });

  @override
  Widget build(BuildContext context) {
    final controller = AspectRatio(aspectRatio: 1, child: child);
    if (fitControllerToAvailableHeight) {
      return Flexible(child: controller);
    }
    return controller;
  }
}

class BikeFormDialog extends StatefulWidget {
  final String customerId;
  final Bike? bike; // Null for new bike, existing bike for edit
  final bool isEmbedded;
  final ValueChanged<Bike>? onSaved;
  final VoidCallback? onCanceled;
  final List<Bike> bikePickerOptions;
  final Future<bool> Function(Bike bike)? onBikePickerSelected;

  /// El catálogo de modelos; sólo las pruebas lo reemplazan.
  final BikeCatalogService? catalogService;
  final BikeIntakeSession? intakeSession;

  /// «Seguir en el celular». Lo pone quien abre el formulario cuando lo sigue
  /// usando después (el ingreso de un trabajo); si no, es del formulario.
  final PhoneHandoffSession? phone;

  /// Al guardar la bici se guarda también su trabajo: en el celular se puede
  /// pedir el diagnóstico.
  final bool canReviewOnPhone;

  /// Se abrió para sacarle la foto a una bici que ya estaba: en un celular parte
  /// en la cámara, sin pedir el mismo toque dos veces.
  final bool startPhoto;

  const BikeFormDialog({
    super.key,
    required this.customerId,
    this.bike,
    this.isEmbedded = false,
    this.onSaved,
    this.onCanceled,
    this.bikePickerOptions = const [],
    this.onBikePickerSelected,
    @visibleForTesting this.catalogService,
    @visibleForTesting this.intakeSession,
    this.phone,
    this.canReviewOnPhone = false,
    this.startPhoto = false,
  });

  @override
  State<BikeFormDialog> createState() => _BikeFormDialogState();
}

class _BikeFormDialogState extends State<BikeFormDialog> {
  static const int _technicalStepIndex = 2;

  final _formKey = GlobalKey<FormState>();

  /// El salvado automático de lo que se escribe en la ficha: si se cierra sin
  /// guardar, vuelve al abrirla, con «Deshacer». La ficha guardada ya va por la
  /// bandeja del taller; esto es lo de antes de «Guardar».
  final _draftScope = GlobalKey<FormDraftScopeState>();

  String get _bikeDraftKey => widget.bike?.id != null
      ? 'bici:${widget.bike!.id}'
      : 'bici:nueva:${widget.customerId}';

  /// La versión de fábrica de la bici, en el catálogo de modelos.
  late final _modelLink = BikeModelLink(
    form: _intakeForm,
    fill: _fillFromPhoto,
    fromSheet: _isFromSheet,
    clear: _emptyField,
    catalog: widget.catalogService,
  );

  // Controllers
  late TextEditingController _yearController;
  late TextEditingController _serialNumberController;
  String? _color;
  late TextEditingController _frameSizeController;
  late TextEditingController _wheelSizeController;
  late TextEditingController _frontHubSpacingController;
  late TextEditingController _rearHubSpacingController;
  late TextEditingController _frontSpokeHolesController;
  late TextEditingController _rearSpokeHolesController;
  late TextEditingController _notesController;

  // Brand and model selection
  BikeBrand? _selectedBrand;
  BikeModel? _selectedModel;
  List<BikeBrand> _brands = [];
  List<BikeModel> _models = [];
  bool _loadingBrands = false;
  bool _loadingModels = false;

  // Keys for resetting fields programmatically
  Key _brandFieldKey = UniqueKey(); // Used if we need to reset brand field
  Key _modelFieldKey =
      UniqueKey(); // Used to reset model field when brand changes

  BikeType _selectedType = BikeType.other;
  bool _typeProvided = false;
  String _typedBrand = '', _typedModel = '';

  /// Las fotos con que se ingresa la bici y lo que se lee en ellas.
  late final _intake = widget.intakeSession ?? BikeIntakeSession();

  /// El ingreso que sigue en el celular. Sus fotos llenan este formulario.
  late final _phone = widget.phone ?? PhoneHandoffSession();
  String? _phoneSetId;
  bool _phoneAskedToSave = false, _savedHere = false;

  /// La foto que alguien quiere dejar en la ficha, desde «Notas y fotos».
  final _photos = BikePhotoSession();

  /// En el teléfono, con la foto a la vista los campos quedan guardados detrás
  /// de «Editar datos» (lámina 2 de GPT).
  bool _showFields = false;
  DateTime? _purchaseDate;
  DateTime? _warrantyUntil;

  // Image handling
  List<String> _imageUrls = [];
  final List<({Uint8List bytes, String name})> _newImages = [];
  final Set<String> _pendingUploadedImageUrls = {};
  bool _isUploadingImage = false;

  /// Taller y persona con que se anotaron las fotos subidas, para liberarlas
  /// al cerrar sin guardar.
  WorkshopCommandScope? _imageScope;

  /// Un guardado anterior de esta bici que quedó en la bandeja del equipo sin
  /// confirmar (la app se cerró sin respuesta). Se reenvía tal cual; los
  /// campos del formulario no son su contenido.
  String? _restoredPendingOperationKey;

  /// Este formulario, como dueño de las fotos que sube: al cerrarse libera
  /// sólo las suyas, no las de otro formulario abierto de la misma bici.
  final String _formInstanceId = const Uuid().v4();

  /// Bicis nuevas de este cliente que quedaron pendientes en el equipo, para
  /// no crear la misma otra vez (revisión de Codex, 2026-09-28).
  List<({String bikeId, String label})> _pendingCreations = const [];

  List<String> get _pendingCreationLabels =>
      _pendingCreations.map((creation) => creation.label).toList();

  /// Por qué el formulario no deja editar aunque la ficha pudiera cargar: no
  /// se pudo leer lo pendiente de esta bici en el equipo, o hay un comando
  /// suyo que esta versión no sabe leer.
  String? _pendingBlockMessage;

  BikeProfile? _existingProfile;
  Bike? _authoritativeBike;

  /// La bici como quedó en el formulario al abrirla, antes de tocar nada: lo que
  /// después sea distinto lo cambió alguien aquí.
  BikeAggregate? _opened;
  _BikeAggregateLoadState _aggregateLoadState =
      _BikeAggregateLoadState.creating;
  late final String _draftBikeId;
  String? _pendingSaveOperationKey;
  String? _pendingSaveContentSignature;
  DateTime? _pendingSaveConfirmedAt;
  bool _pendingSaveIsQuick = false;
  bool _isChangingJobBike = false;

  String? _suspensionLayout;
  String? _brakeType;
  String? _rimBrakeFamily;
  String? _freehubType;
  String? _valveType;
  String? _bottomBracketFamily;
  String? _bbShellWidthValue;
  String? _bbShellDiameterValue;
  String? _spindleInterface;
  int? _frontRotorSizeMm;
  int? _rearRotorSizeMm;

  /// El diámetro real de cada llanta (BSD, ISO 5775; 20260928110000): lo
  /// anota el neumático instalado y lo corrige aquí el mecánico.
  int? _frontWheelBsdMm;
  int? _rearWheelBsdMm;

  /// La rueda en la que se pidió «Otra medida…»: su lista pasa a ser la tabla
  /// ISO entera (`kIsoWheelBsdOptions`) en vez de las del taller.
  bool _frontWheelBsdShowsAll = false;
  bool _rearWheelBsdShowsAll = false;
  // Paso F.2: códigos del registro (`fluid_type`, `axle_type`).
  String? _frontBrakeFluidType;
  String? _rearBrakeFluidType;
  String? _frontAxleInterface;
  String? _rearAxleInterface;

  /// El anclaje del rotor de cada rueda (6 pernos o Center Lock): lo pone la
  /// maza (20260928130000). Es de la maza, no del freno: no se borra al
  /// cambiar a freno de llanta.
  String? _frontRotorMount;
  String? _rearRotorMount;
  int? _frontChainringCount;
  int? _rearCogCount;
  String? _legacyDrivetrainConfig;
  int? _legacyDrivetrainSpeeds;
  String? _acquisitionCondition;
  String? _maintenanceHistory;
  String? _primaryUse;
  String? _usageFrequency;
  String? _accidentHistory;
  String? _storageCondition;
  String? _weatherExposure;
  String? _transportMethod;
  Map<String, String> _technicalSources = {};
  Map<String, bool> _technicalConfirmed = {};

  bool _isSaving = false;
  int _currentStep = 0;
  String? _selectedTechnicalSystemKey;
  bool _showCompactTechnicalMap = false;
  final PageController _pageController = PageController();

  @override
  void initState() {
    super.initState();

    _draftBikeId = widget.bike?.id ?? const Uuid().v4();
    if (widget.bike?.id == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadPendingCreations();
      });
    }
    _authoritativeBike = widget.bike;
    _aggregateLoadState = widget.bike?.id == null
        ? _BikeAggregateLoadState.creating
        : _BikeAggregateLoadState.loading;

    // Initialize controllers with existing bike data if editing
    _yearController =
        TextEditingController(text: widget.bike?.year?.toString() ?? '');
    _serialNumberController =
        TextEditingController(text: widget.bike?.serialNumber);
    _color = widget.bike?.color;
    _frameSizeController = TextEditingController(text: widget.bike?.frameSize);
    _wheelSizeController = TextEditingController(text: widget.bike?.wheelSize);
    _frontHubSpacingController = TextEditingController(
        text: widget.bike?.frontHubSpacingMm?.toString() ?? '');
    _rearHubSpacingController = TextEditingController(
        text: widget.bike?.rearHubSpacingMm?.toString() ?? '');
    final spokeCountText = widget.bike?.spokeCount?.toString() ?? '';
    _frontSpokeHolesController = TextEditingController(text: spokeCountText);
    _rearSpokeHolesController = TextEditingController(text: spokeCountText);
    _notesController = TextEditingController(text: widget.bike?.notes);

    if (widget.bike != null) {
      _typeProvided = widget.bike!.bikeType != null;
      _selectedType = widget.bike!.bikeType ?? BikeType.other;
      _purchaseDate = widget.bike!.purchaseDate;
      _warrantyUntil = widget.bike!.warrantyUntil;
      _imageUrls = BikeIdentityDraft.photosOf(widget.bike!);
      _applyBikeTypeDefaults();
    } else {
      _applyBikeTypeDefaults();
    }

    BikeCameraSwitch.instance.addListener(_cameraSwitched);
    _phone.addListener(_phoneMoved);
    _intake
      ..addListener(_phoneMoved)
      ..addListener(_intakeMoved);
    _cameraSwitched();
    unawaited(BikeCameraSwitch.instance.load());
    if (widget.bike?.id != null) {
      _loadBikeAggregate();
    } else {
      // New bicycles have no aggregate to hydrate before reference data loads.
      _loadNewBikeReferences();
    }
  }

  bool get _aggregateLoadBlocksEditing =>
      _aggregateLoadState == _BikeAggregateLoadState.loading ||
      _aggregateLoadState == _BikeAggregateLoadState.failed ||
      _aggregateLoadState == _BikeAggregateLoadState.conflicted ||
      _aggregateLoadState == _BikeAggregateLoadState.outcomeUnknown;

  /// Sólo para el aviso de arriba: la decisión de crear vuelve a leer la
  /// bandeja al guardar ([_confirmCreationDespitePending]).
  Future<void> _loadPendingCreations() async {
    try {
      final state = await context
          .read<BikeshopService>()
          .pendingBikeCreations(widget.customerId);
      if (!mounted) return;
      setState(() => _pendingCreations = state.creations);
    } catch (error) {
      debugPrint('No se leyeron las bicis nuevas pendientes: $error');
    }
  }

  /// Reenvía ahora las altas pendientes de este cliente.
  Future<void> _retryPendingCreations() async {
    final service = context.read<BikeshopService>();
    final messenger = ScaffoldMessenger.of(context);
    final notices = <String>[];
    for (final creation in _pendingCreations) {
      try {
        final runs =
            await service.resumePendingBikeCommands(bikeId: creation.bikeId);
        notices.addAll(runs
            .map((run) => workshopCommandNotice(run, includeOffline: true))
            .whereType<String>());
      } catch (error) {
        notices.add(
            '${creation.label}: no se pudo reenviar. ${errorSentence(error)}');
      }
    }
    await _loadPendingCreations();
    if (notices.isNotEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(notices.join('\n')),
          duration: const Duration(seconds: 8),
        ),
      );
    }
  }

  bool _checkingPendingCreations = false;

  /// Las altas pendientes que el mecánico vio al decidir crear otra bici. La
  /// bandeja las vuelve a comprobar al respaldar el alta: otra pestaña pudo
  /// dejar una mientras subían las fotos.
  Set<String> _acknowledgedPendingCreations = const {};

  /// Con una bici nueva de este cliente pendiente en el equipo, crear otra es
  /// una decisión explícita: si es la misma, se guarda sola y no se duplica.
  /// La bandeja se lee aquí, al guardar, y no de lo que se leyó al abrir: otra
  /// pestaña pudo dejar un alta después, o esa lectura falló o no terminó. Si
  /// no se puede leer, no se crea (revisión del 2026-09-28).
  Future<bool> _confirmCreationDespitePending() async {
    if (widget.bike?.id != null) return true;
    if (_checkingPendingCreations) return false;
    _checkingPendingCreations = true;
    try {
      return await _decideCreationAgainstPending();
    } finally {
      _checkingPendingCreations = false;
    }
  }

  Future<bool> _decideCreationAgainstPending() async {
    final messenger = ScaffoldMessenger.of(context);
    final ({
      List<({String bikeId, String label})> creations,
      bool unreadable,
    }) state;
    try {
      state = await context
          .read<BikeshopService>()
          .pendingBikeCreations(widget.customerId);
    } catch (error) {
      messenger.showSnackBar(SnackBar(
        content: Text(
          'No se pudo revisar si en este equipo quedó pendiente una bicicleta '
          'nueva de este cliente, así que no se crea otra todavía. Vuelve a '
          'guardar en un momento. (${errorWords(error)})',
        ),
        duration: const Duration(seconds: 8),
      ));
      return false;
    }
    if (!mounted) return false;
    setState(() => _pendingCreations = state.creations);
    if (state.unreadable) {
      messenger.showSnackBar(const SnackBar(
        content: Text(
          'En este equipo quedó un cambio pendiente de este cliente que esta '
          'versión de la app no sabe leer; puede ser esta misma bicicleta. '
          'Actualiza la app antes de crear otra.',
        ),
        duration: Duration(seconds: 8),
      ));
      return false;
    }
    if (state.creations.isEmpty) {
      _acknowledgedPendingCreations = const {};
      return true;
    }
    final createAnother = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Es otra bicicleta?'),
        // Sin tope, un AlertDialog toma el ancho de su línea más larga.
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(
            'En este equipo quedó pendiente una bicicleta nueva de este '
            'cliente (${_pendingCreationLabels.join(', ')}), sin respuesta '
            'del servidor. Si es la misma, no la crees de nuevo: se guarda '
            'sola, o usa Reintentar en el aviso.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Es la misma'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Es otra, crearla'),
          ),
        ],
      ),
    );
    if (createAnother != true) return false;
    _acknowledgedPendingCreations = {
      for (final creation in state.creations) creation.bikeId,
    };
    return true;
  }

  /// Un alta con resultado incierto no se cierra: otra alta crearía otra bici
  /// con otro id aunque la primera sí haya llegado. Una bici que ya existe se
  /// puede cerrar, porque su guardado queda en la bandeja con su llave.
  bool get _closingBlocked =>
      _isSaving ||
      (_aggregateLoadState == _BikeAggregateLoadState.outcomeUnknown &&
          widget.bike?.id == null);

  /// Antes de leer la ficha se resuelve lo que un guardado anterior de esta
  /// bici dejó en la bandeja del equipo (ítem 3): el formulario muestra lo que
  /// quedó de verdad. Si sigue sin respuesta, se bloquea la edición encima de
  /// él y «Confirmar guardado» lo reenvía tal como se respaldó.
  Future<void> _loadBikeAggregate() async {
    _photos.invalidate();
    if (widget.bike?.id == null) return;

    setState(() {
      _aggregateLoadState = _BikeAggregateLoadState.loading;
      _pendingBlockMessage = null;
    });
    final service = context.read<BikeshopService>();
    final notices = <String>[];
    String? stillPending;
    try {
      final runs =
          await service.resumePendingBikeCommands(bikeId: widget.bike!.id!);
      for (final run in runs) {
        final notice = workshopCommandNotice(run, includeOffline: true);
        if (notice != null) notices.add(notice);
      }
      final pendingState = await service.pendingBikeSaveState(widget.bike!.id!);
      stillPending = pendingState.pendingSaveKey;
      if (pendingState.unreadable) {
        throw StateError(
          'Hay un cambio pendiente de esta bicicleta que esta versión de la '
          'app no sabe leer (quizá lo dejó una versión más nueva). Actualiza '
          'la app o ábrela donde se hizo el cambio.',
        );
      }
    } catch (error) {
      // Sin saber qué quedó pendiente, editar podría guardar encima de un
      // cambio sin confirmar (revisión del 2026-09-28).
      debugPrint('No se pudo retomar lo pendiente de la bici: $error');
      if (!mounted) return;
      setState(() {
        _pendingBlockMessage = error is StateError
            ? error.message
            : 'No se pudo leer lo que esta bicicleta dejó pendiente en este '
                'equipo. El formulario queda bloqueado para no guardar encima '
                'de un cambio sin confirmar.';
        _aggregateLoadState = _BikeAggregateLoadState.failed;
      });
      return;
    }
    if (!mounted) return;

    await _loadBikeAggregateFromServer(service);
    if (!mounted) return;
    final loaded =
        _aggregateLoadState == _BikeAggregateLoadState.loadedWithProfile ||
            _aggregateLoadState == _BikeAggregateLoadState.loadedWithoutProfile;
    if (stillPending != null && loaded) {
      setState(() {
        _restoredPendingOperationKey = stillPending;
        _aggregateLoadState = _BikeAggregateLoadState.outcomeUnknown;
      });
    } else if (loaded &&
        widget.startPhoto &&
        !_photoStarted &&
        BikeCameraSwitch.instance.on &&
        BikeGuidedCameraPage.opensAlone) {
      _photoStarted = true;
      unawaited(_photographBike());
    }
    if (notices.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(notices.join('\n')),
          duration: const Duration(seconds: 8),
        ),
      );
    }
  }

  Future<void> _loadBikeAggregateFromServer(BikeshopService service) async {
    try {
      final aggregate = await service.getBikeAggregate(widget.bike!.id!);
      if (!mounted) return;

      final profile = aggregate.profile;
      if (profile == null) {
        setState(() {
          _authoritativeBike = aggregate.bike;
          _hydrateBikeIdentity(aggregate.bike);
          _existingProfile = null;
        });
        unawaited(_modelLink.open(null));
        await _loadBrands(
          propagateErrors: true,
          resetSelection: true,
        );
        if (!mounted) return;
        setState(() {
          _aggregateLoadState = _BikeAggregateLoadState.loadedWithoutProfile;
          _opened = _asWritten(aggregate.bike.tenantId);
        });
        return;
      }

      final technicalValues = profile.technicalValues;
      final intakeValues = profile.intakeProfile;

      setState(() {
        _authoritativeBike = aggregate.bike;
        _hydrateBikeIdentity(aggregate.bike);
        _existingProfile = profile;
        _droppedObservations.clear();
        _suspensionLayout = technicalValues['suspensionLayout']?.toString();
        _brakeType = technicalValues['brakeType']?.toString();
        _rimBrakeFamily = _brakeType == 'rim'
            ? technicalValues['rimBrakeFamily']?.toString()
            : null;
        _freehubType = technicalValues['freehubType']?.toString();
        _valveType = technicalValues['valveType']?.toString();
        _bottomBracketFamily = canonicalBottomBracketFamilyValue(
              technicalValues['bottomBracketFamily']?.toString(),
            ) ??
            technicalValues['bottomBracketFamily']?.toString();
        _bbShellWidthValue = _formatMeasurementSelection(
          technicalValues['bbShellWidthMm'] ??
              technicalValues['bb_shell_width_mm'],
        );
        _bbShellDiameterValue = _formatMeasurementSelection(
          technicalValues['bbShellDiameterMm'] ??
              technicalValues['bb_shell_diameter_mm'],
        );
        _spindleInterface = canonicalBottomBracketSpindleInterfaceValue(
              technicalValues['spindleInterface']?.toString() ??
                  technicalValues['spindle_interface']?.toString(),
            ) ??
            technicalValues['spindleInterface']?.toString() ??
            technicalValues['spindle_interface']?.toString();
        _frontBrakeFluidType = canonicalBrakeFluidTypeValue(
          technicalValues['frontBrakeFluidType']?.toString(),
        );
        _rearBrakeFluidType = canonicalBrakeFluidTypeValue(
          technicalValues['rearBrakeFluidType']?.toString(),
        );
        _frontAxleInterface = technicalValues['frontAxleInterface']?.toString();
        _rearAxleInterface = technicalValues['rearAxleInterface']?.toString();
        _frontRotorMount = technicalValues['frontRotorMount']?.toString();
        _rearRotorMount = technicalValues['rearRotorMount']?.toString();
        _frontRotorSizeMm = !_isDiscBrakeType(_brakeType)
            ? null
            : _parseNullableIntValue(technicalValues['frontRotorSizeMm']);
        _rearRotorSizeMm = !_isDiscBrakeType(_brakeType)
            ? null
            : _parseNullableIntValue(technicalValues['rearRotorSizeMm']);
        _frontWheelBsdMm =
            _parseNullableIntValue(technicalValues['frontWheelBsdMm']);
        _rearWheelBsdMm =
            _parseNullableIntValue(technicalValues['rearWheelBsdMm']);
        _frontSpokeHolesController.text =
            technicalValues['frontSpokeHoles']?.toString() ??
                aggregate.bike.spokeCount?.toString() ??
                '';
        _rearSpokeHolesController.text =
            technicalValues['rearSpokeHoles']?.toString() ??
                aggregate.bike.spokeCount?.toString() ??
                '';
        _hydrateDrivetrainState(
          configRaw: technicalValues['drivetrainConfig']?.toString(),
          totalSpeeds:
              _parseNullableIntValue(technicalValues['drivetrainSpeeds']),
        );
        _acquisitionCondition =
            intakeValues['acquisitionCondition']?.toString();
        _maintenanceHistory =
            intakeValues['declaredMaintenanceHistory']?.toString();
        _primaryUse = intakeValues['primaryUse']?.toString();
        _usageFrequency = intakeValues['usageFrequency']?.toString();
        _accidentHistory = intakeValues['accidentHistory']?.toString();
        _storageCondition = intakeValues['storageCondition']?.toString();
        _weatherExposure = intakeValues['weatherExposure']?.toString();
        _transportMethod = intakeValues['transportMethod']?.toString();
        _technicalSources = profile.technicalSources.map(
          (key, value) => MapEntry(key.toString(), value.toString()),
        );
        _technicalConfirmed = profile.technicalConfirmed.map(
          (key, value) => MapEntry(key.toString(), value == true),
        );
        _applyBikeTypeDefaults();
      });

      await _loadBrands(
        propagateErrors: true,
        resetSelection: true,
      );
      if (!mounted) return;
      // Con la bici ya a la vista: si el catálogo no contesta, no falta nada.
      unawaited(_modelLink.open(profile.catalogBikeId));
      setState(() {
        _aggregateLoadState = _BikeAggregateLoadState.loadedWithProfile;
        _opened = _asWritten(aggregate.bike.tenantId);
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _aggregateLoadState = _BikeAggregateLoadState.failed;
        });
      }
      debugPrint('Error loading bike aggregate: $e');
    }
  }

  Future<void> _loadNewBikeReferences() async {
    setState(() {
      _aggregateLoadState = _BikeAggregateLoadState.loading;
    });
    try {
      await _loadBrands(
        propagateErrors: true,
        resetSelection: true,
      );
      if (!mounted) return;
      setState(() {
        _aggregateLoadState = _BikeAggregateLoadState.creating;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _aggregateLoadState = _BikeAggregateLoadState.failed;
      });
      debugPrint('Error loading new bicycle reference data: $e');
    }
  }

  void _hydrateBikeIdentity(Bike bike) {
    _yearController.text = bike.year?.toString() ?? '';
    _serialNumberController.text = bike.serialNumber ?? '';
    _color = bike.color;
    _frameSizeController.text = bike.frameSize ?? '';
    _wheelSizeController.text = bike.wheelSize ?? '';
    _frontHubSpacingController.text = bike.frontHubSpacingMm?.toString() ?? '';
    _rearHubSpacingController.text = bike.rearHubSpacingMm?.toString() ?? '';
    final spokeCountText = bike.spokeCount?.toString() ?? '';
    _frontSpokeHolesController.text = spokeCountText;
    _rearSpokeHolesController.text = spokeCountText;
    _notesController.text = bike.notes ?? '';
    _typeProvided = bike.bikeType != null;
    _selectedType = bike.bikeType ?? BikeType.other;
    _purchaseDate = bike.purchaseDate;
    _warrantyUntil = bike.warrantyUntil;
    _imageUrls = <String>{
      ...BikeIdentityDraft.photosOf(bike),
      ..._pendingUploadedImageUrls,
    }.toList();
    _applyBikeTypeDefaults();
  }

  void _markTechnicalFieldManual(String key) {
    _technicalSources[key] = 'mechanic';
    _technicalConfirmed[key] = true;
  }

  /// Los datos base que viven en `bikes` (año, aro, tipo, espaciados de maza) y
  /// que el modelo del catálogo copia: su origen va en la ficha con la misma
  /// clave que lee la ficha de la bici.
  static const Set<String> _baseFactKeys = {
    'year',
    'wheelSize',
    'bikeType',
    'frontHubSpacingMm',
    'rearHubSpacingMm',
  };

  /// El mecánico lo eligió: la misma regla que los datos técnicos. Si lo
  /// vació, no queda origen de un dato que ya no está.
  void _markBaseFactEdited(String key, {required bool hasValue}) {
    if (hasValue) {
      _markTechnicalFieldManual(key);
    } else {
      _technicalSources.remove(key);
      _technicalConfirmed.remove(key);
    }
  }

  /// El modelo que sembró la ficha, sólo desde la entrada del catálogo que la
  /// bici enlaza: marca, modelo y año de la bici son editables y no prueban de
  /// dónde vinieron los datos.
  String? get _catalogOriginModel => switch (_modelLink.model) {
        null => null,
        final entry => bikeCatalogModelLabel(
            brand: entry.brand,
            model: entry.modelName,
            year: entry.modelYear,
          ),
      };

  /// De dónde vino el dato del campo y si falta confirmarlo. Varias claves (el
  /// desglose de la transmisión) cuentan como un dato: confirmado si alguna
  /// lo está. Un origen desconocido no se muestra.
  String? _technicalOriginCaption(List<String>? keys) {
    if (keys == null || keys.isEmpty) return null;
    String? source;
    var confirmed = false;
    for (final key in keys) {
      source ??= _technicalSources[key];
      confirmed = confirmed || _technicalConfirmed[key] == true;
    }
    return bikeFactOriginCaption(
      source,
      confirmed: confirmed,
      catalogModel: source == 'catalog' ? _catalogOriginModel : null,
    );
  }

  _BikeTypeKernelDefaults _kernelDefaultsForBikeType(BikeType type) {
    switch (type) {
      case BikeType.mountain:
        return const _BikeTypeKernelDefaults(
          suspensionLayout: 'full_suspension',
        );
      case BikeType.mountainHardtail:
        return const _BikeTypeKernelDefaults(
          suspensionLayout: 'front_suspension',
          allowedSuspensionLayouts: kHardtailSuspensionLayouts,
        );
      case BikeType.road:
      case BikeType.gravel:
      case BikeType.folding:
        return const _BikeTypeKernelDefaults(
          suspensionLayout: 'rigid',
        );
      case BikeType.bmx:
        return const _BikeTypeKernelDefaults(
          suspensionLayout: 'rigid',
          allowedSuspensionLayouts: kBmxSuspensionLayouts,
          drivetrainConfig: 'singlespeed',
          freehubType: 'bmx_driver',
        );
      // Una híbrida o una de paseo viene de las dos formas: no se supone.
      case BikeType.hybrid:
      case BikeType.cruiser:
      case BikeType.paseo:
      case BikeType.electric:
      case BikeType.fixie:
      case BikeType.child:
      case BikeType.other:
        return const _BikeTypeKernelDefaults();
    }
  }

  bool _canReplaceBikeTypeSuggestion(String key, String currentValue) {
    if (currentValue.trim().isEmpty) return true;
    final source = _technicalSources[key];
    final confirmed = _technicalConfirmed[key] == true;
    return !confirmed && source == 'bike_type';
  }

  Map<String, String> _suspensionLayoutOptionsForBikeType(BikeType type) {
    final allowed = _kernelDefaultsForBikeType(type).allowedSuspensionLayouts;
    if (allowed == null || allowed.isEmpty) {
      return kBikeSuspensionLayoutOptions;
    }

    return Map.fromEntries(
      kBikeSuspensionLayoutOptions.entries.where(
        (entry) => allowed.contains(entry.key),
      ),
    );
  }

  bool _isSuspensionLayoutAllowedForBikeType(BikeType type, String? value) {
    if (value == null || value.trim().isEmpty) {
      return true;
    }

    final allowed = _kernelDefaultsForBikeType(type).allowedSuspensionLayouts;
    if (allowed == null || allowed.isEmpty) {
      return true;
    }

    return allowed.contains(value);
  }

  void _enforceBikeTypeTechnicalConstraints() {
    final defaults = _kernelDefaultsForBikeType(_selectedType);
    if (!_isSuspensionLayoutAllowedForBikeType(
      _selectedType,
      _suspensionLayout,
    )) {
      final fallbackValue = defaults.suspensionLayout ??
          (defaults.allowedSuspensionLayouts?.isNotEmpty == true
              ? defaults.allowedSuspensionLayouts!.first
              : null);
      _suspensionLayout = fallbackValue;
      if (fallbackValue == null) {
        _technicalSources.remove('suspensionLayout');
        _technicalConfirmed.remove('suspensionLayout');
      } else {
        _technicalSources['suspensionLayout'] = 'bike_type';
        _technicalConfirmed['suspensionLayout'] = false;
      }
    }
  }

  void _applySuggestedTechnicalValue({
    required String key,
    required String? suggestedValue,
    required String currentValue,
    required ValueChanged<String?> apply,
  }) {
    final source = _technicalSources[key];
    final confirmed = _technicalConfirmed[key] == true;
    final normalizedCurrent = currentValue.trim();

    if (suggestedValue == null || suggestedValue.isEmpty) {
      if (!confirmed && source == 'bike_type' && normalizedCurrent.isNotEmpty) {
        apply(null);
        _technicalSources.remove(key);
        _technicalConfirmed.remove(key);
      }
      return;
    }

    if (_canReplaceBikeTypeSuggestion(key, normalizedCurrent)) {
      apply(suggestedValue);
      _technicalSources[key] = 'bike_type';
      _technicalConfirmed[key] = false;
    }
  }

  void _applyBikeTypeDefaults() {
    final defaults = _kernelDefaultsForBikeType(_selectedType);

    _applySuggestedTechnicalValue(
      key: 'suspensionLayout',
      suggestedValue: defaults.suspensionLayout,
      currentValue: _suspensionLayout?.trim() ?? '',
      apply: (value) => _suspensionLayout = value,
    );

    _applySuggestedDrivetrainConfig(defaults.drivetrainConfig);
    _applySuggestedTechnicalValue(
      key: 'freehubType',
      suggestedValue: defaults.freehubType,
      currentValue: _freehubType?.trim() ?? '',
      apply: (value) => _freehubType = value,
    );

    _enforceBikeTypeTechnicalConstraints();
  }

  void _clearRotorSizeTechnicalValues() {
    _frontRotorSizeMm = null;
    _rearRotorSizeMm = null;
    _technicalSources.remove('frontRotorSizeMm');
    _technicalConfirmed.remove('frontRotorSizeMm');
    _technicalSources.remove('rearRotorSizeMm');
    _technicalConfirmed.remove('rearRotorSizeMm');
  }

  void _clearRimBrakeFamilyTechnicalValue() {
    _rimBrakeFamily = null;
    _technicalSources.remove('rimBrakeFamily');
    _technicalConfirmed.remove('rimBrakeFamily');
  }

  /// Sin un tipo elegido por alguien, lo propone lo que ya está escrito:
  /// «Rutera», «Bici niño», un aro 16. Se cambia como cualquier otro y no toca
  /// el que eligió una persona, el catálogo o la foto.
  void _suggestType() {
    final suggested = _technicalSources['bikeType'] == 'record';
    if (_typeProvided && !suggested) return;
    final hint = bikeTypeHint(
      brand: _selectedBrand?.name,
      model: _selectedModel?.name,
      wheelSize: _wheelSizeController.text,
    );
    if (hint == null && !suggested) return;
    _typeProvided = hint != null;
    _selectedType = hint?.type ?? BikeType.other;
    if (hint == null) {
      _technicalSources.remove('bikeType');
      _technicalConfirmed.remove('bikeType');
    } else {
      _technicalSources['bikeType'] = 'record';
      _technicalConfirmed['bikeType'] = false;
    }
    _applyBikeTypeDefaults();
  }

  void _handleBikeTypeChanged(BikeType value) {
    setState(() {
      _intake.edited(PhotoField.type);
      _typeProvided = true;
      _selectedType = value;
      _markBaseFactEdited('bikeType', hasValue: true);
      _applyBikeTypeDefaults();
    });
  }

  void _handleBrakeTypeChanged(String? value) {
    setState(() {
      _intake.edited(PhotoField.brakes);
      _brakeType = value;
      _markTechnicalFieldManual('brakeType');
      if (value == 'rim') {
        _clearRotorSizeTechnicalValues();
      } else if (_isDiscBrakeType(value)) {
        _clearRimBrakeFamilyTechnicalValue();
      } else {
        _clearRotorSizeTechnicalValues();
        _clearRimBrakeFamilyTechnicalValue();
      }
      // El fluido de cada freno no se borra al cambiar el tipo de la bici
      // entera: queda a la vista mientras tenga valor, y lo quita el mecánico
      // (Codex, revisión del paso F.2: se perdía el del otro freno).
    });
  }

  int? _parseNullableIntText(String rawValue) {
    final normalized = rawValue.trim();
    if (normalized.isEmpty) return null;
    return int.tryParse(normalized);
  }

  int? _parseNullableIntValue(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim());
  }

  double? _parseNullableDoubleValue(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    return double.tryParse(value.toString().trim());
  }

  String? _formatMeasurementSelection(dynamic value) {
    final parsedValue = _parseNullableDoubleValue(value);
    if (parsedValue == null) {
      return null;
    }

    if (parsedValue == parsedValue.roundToDouble()) {
      return parsedValue.toInt().toString();
    }

    return parsedValue.toStringAsFixed(1);
  }

  _DrivetrainBreakdown? _parseDrivetrainBreakdown({
    String? configRaw,
    int? totalSpeeds,
  }) {
    final normalized = configRaw?.trim().toLowerCase().replaceAll(' ', '');
    if (normalized == null || normalized.isEmpty) {
      return null;
    }

    if (normalized == 'singlespeed' ||
        normalized == 'single_speed' ||
        normalized == 'single-speed' ||
        normalized.contains('fixie')) {
      return const _DrivetrainBreakdown(
        frontChainringCount: 1,
        rearCogCount: 1,
      );
    }

    final fullMatch = RegExp(r'^(\d+)x(\d+)$').firstMatch(normalized);
    if (fullMatch != null) {
      return _DrivetrainBreakdown(
        frontChainringCount: int.parse(fullMatch.group(1)!),
        rearCogCount: int.parse(fullMatch.group(2)!),
      );
    }

    final partialMatch = RegExp(r'^(\d+)x$').firstMatch(normalized);
    if (partialMatch != null && totalSpeeds != null) {
      final frontCount = int.parse(partialMatch.group(1)!);
      if (frontCount > 0 && totalSpeeds % frontCount == 0) {
        return _DrivetrainBreakdown(
          frontChainringCount: frontCount,
          rearCogCount: totalSpeeds ~/ frontCount,
        );
      }
    }

    return null;
  }

  void _hydrateDrivetrainState({
    String? configRaw,
    int? totalSpeeds,
  }) {
    final parsed = _parseDrivetrainBreakdown(
      configRaw: configRaw,
      totalSpeeds: totalSpeeds,
    );

    _frontChainringCount = parsed?.frontChainringCount;
    _rearCogCount = parsed?.rearCogCount;
    _legacyDrivetrainConfig = parsed == null
        ? (configRaw?.trim().isEmpty ?? true ? null : configRaw?.trim())
        : null;
    _legacyDrivetrainSpeeds = parsed == null ? totalSpeeds : null;
  }

  _DrivetrainBreakdown? get _currentDrivetrainBreakdown {
    if (_frontChainringCount == null || _rearCogCount == null) {
      return null;
    }

    return _DrivetrainBreakdown(
      frontChainringCount: _frontChainringCount!,
      rearCogCount: _rearCogCount!,
    );
  }

  String? get _effectiveDrivetrainConfig {
    return _currentDrivetrainBreakdown?.configValue ??
        (_legacyDrivetrainConfig?.trim().isEmpty ?? true
            ? null
            : _legacyDrivetrainConfig?.trim());
  }

  int? get _effectiveDrivetrainSpeeds {
    return _currentDrivetrainBreakdown?.totalSpeeds ?? _legacyDrivetrainSpeeds;
  }

  void _setDrivetrainTechnicalSource(
    String source, {
    required bool confirmed,
  }) {
    _technicalSources['drivetrainConfig'] = source;
    _technicalConfirmed['drivetrainConfig'] = confirmed;
    _technicalSources['drivetrainSpeeds'] = source;
    _technicalConfirmed['drivetrainSpeeds'] = confirmed;
  }

  void _clearDrivetrainTechnicalSource() {
    _technicalSources.remove('drivetrainConfig');
    _technicalConfirmed.remove('drivetrainConfig');
    _technicalSources.remove('drivetrainSpeeds');
    _technicalConfirmed.remove('drivetrainSpeeds');
  }

  bool _canReplaceDrivetrainSuggestion() {
    final currentConfig = _effectiveDrivetrainConfig?.trim() ?? '';
    final currentSpeeds = _effectiveDrivetrainSpeeds;
    if (currentConfig.isEmpty && currentSpeeds == null) {
      return true;
    }

    final source = _technicalSources['drivetrainConfig'] ??
        _technicalSources['drivetrainSpeeds'];
    final confirmed = _technicalConfirmed['drivetrainConfig'] == true ||
        _technicalConfirmed['drivetrainSpeeds'] == true;
    return !confirmed && source == 'bike_type';
  }

  void _applySuggestedDrivetrainConfig(String? suggestedValue) {
    if (suggestedValue == null || suggestedValue.isEmpty) {
      if (_canReplaceDrivetrainSuggestion()) {
        _frontChainringCount = null;
        _rearCogCount = null;
        _legacyDrivetrainConfig = null;
        _legacyDrivetrainSpeeds = null;
        _clearDrivetrainTechnicalSource();
      }
      return;
    }

    if (!_canReplaceDrivetrainSuggestion()) {
      return;
    }

    _hydrateDrivetrainState(configRaw: suggestedValue);
    _setDrivetrainTechnicalSource('bike_type', confirmed: false);
  }

  void _commitDrivetrainBreakdownEdit() {
    if (_currentDrivetrainBreakdown != null) {
      _legacyDrivetrainConfig = null;
      _legacyDrivetrainSpeeds = null;
      _setDrivetrainTechnicalSource('mechanic', confirmed: true);
      return;
    }

    if (_legacyDrivetrainConfig == null && _legacyDrivetrainSpeeds == null) {
      _clearDrivetrainTechnicalSource();
    }
  }

  void _handleFrontChainringCountChanged(int? value) {
    setState(() {
      _frontChainringCount = value;
      _commitDrivetrainBreakdownEdit();
    });
  }

  void _handleRearCogCountChanged(int? value) {
    setState(() {
      _rearCogCount = value;
      _commitDrivetrainBreakdownEdit();
    });
  }

  List<int> _resolvedRotorSizeOptions(int? currentValue) {
    return _resolvedIntOptions(kBikeRotorSizeOptions, currentValue);
  }

  List<int> _resolvedIntOptions(List<int> defaults, int? currentValue) {
    final values = {
      ...defaults,
      if (currentValue != null) currentValue,
    }.toList()
      ..sort();
    return values;
  }

  int? _parseNullableWholeNumberText(String rawValue) {
    final normalized = rawValue.trim();
    if (normalized.isEmpty) return null;
    final numericValue = double.tryParse(normalized);
    if (numericValue == null) return null;
    return numericValue.round();
  }

  int? _deriveBikeSpokeCount() {
    final front = _parseNullableIntText(_frontSpokeHolesController.text);
    final rear = _parseNullableIntText(_rearSpokeHolesController.text);
    if (front != null && rear != null && front == rear) {
      return front;
    }
    return front ?? rear;
  }

  bool _isDiscBrakeType(String? rawValue) {
    return rawValue == 'mechanical_disc' || rawValue == 'hydraulic_disc';
  }

  bool get _showRimBrakeFamilyField => _brakeType == 'rim';

  bool get _showRotorSizeFields => _isDiscBrakeType(_brakeType);

  /// El fluido de cada freno se pregunta con disco hidráulico; con otro freno
  /// se muestra sólo si la ficha ya lo tiene (un freno de llanta hidráulico),
  /// para no esconder un dato guardado.
  bool _showBrakeFluidField({required bool isFront}) =>
      _brakeType == 'hydraulic_disc' ||
      (isFront ? _frontBrakeFluidType : _rearBrakeFluidType) != null;

  bool get _showBottomBracketShellWidthField =>
      isKnownBottomBracketFamily(_bottomBracketFamily);

  bool get _showBottomBracketShellDiameterField =>
      bottomBracketFamilyUsesShellDiameter(_bottomBracketFamily);

  bool get _showBottomBracketSpindleInterfaceField =>
      isKnownBottomBracketFamily(_bottomBracketFamily);

  Map<String, String> _resolvedLabeledOptions(
    Map<String, String> defaults,
    String? currentValue,
  ) {
    final resolved = Map<String, String>.from(defaults);
    if (currentValue != null &&
        currentValue.trim().isNotEmpty &&
        !resolved.containsKey(currentValue)) {
      resolved[currentValue] = currentValue;
    }
    return resolved;
  }

  void _clearBottomBracketTechnicalField(String key, VoidCallback clearValue) {
    clearValue();
    _technicalSources.remove(key);
    _technicalConfirmed.remove(key);
  }

  void _sanitizeBottomBracketTechnicalState() {
    final allowedShellWidthOptions =
        bottomBracketShellWidthOptionsForFamily(_bottomBracketFamily);
    final allowedShellDiameterOptions =
        bottomBracketShellDiameterOptionsForFamily(_bottomBracketFamily);
    final allowedSpindleOptions =
        bottomBracketSpindleInterfaceOptionsForFamily(_bottomBracketFamily);

    if (!_showBottomBracketShellWidthField ||
        (_bbShellWidthValue != null &&
            !allowedShellWidthOptions.containsKey(_bbShellWidthValue))) {
      _clearBottomBracketTechnicalField(
        'bbShellWidthMm',
        () => _bbShellWidthValue = null,
      );
    }

    if (!_showBottomBracketShellDiameterField ||
        (_bbShellDiameterValue != null &&
            !allowedShellDiameterOptions.containsKey(_bbShellDiameterValue))) {
      _clearBottomBracketTechnicalField(
        'bbShellDiameterMm',
        () => _bbShellDiameterValue = null,
      );
    }

    if (!_showBottomBracketSpindleInterfaceField ||
        (_spindleInterface != null &&
            !allowedSpindleOptions.containsKey(_spindleInterface))) {
      _clearBottomBracketTechnicalField(
        'spindleInterface',
        () => _spindleInterface = null,
      );
    }
  }

  String? _identityMinimumValidationMessage() {
    if (_selectedBrand == null) {
      return 'Falta la marca';
    }

    if (_selectedModel == null) {
      return 'Falta el modelo';
    }

    final yearError = _yearValidationMessage(_yearController.text);
    if (yearError != null) {
      return 'Año inválido';
    }

    return null;
  }

  String? _yearValidationMessage(String? value) {
    final normalized = value?.trim() ?? '';
    if (normalized.isEmpty) {
      return null;
    }

    final year = int.tryParse(normalized);
    if (year == null || year < 1900 || year > DateTime.now().year + 1) {
      return 'Año inválido';
    }

    return null;
  }

  void _focusStepWithMessage(int stepIndex, String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();

    if (_currentStep != stepIndex) {
      setState(() {
        _currentStep = stepIndex;
      });
      _pageController.animateToPage(
        stepIndex,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  void _focusIdentityStepWithMessage(String message) {
    _focusStepWithMessage(0, message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _currentStep != 0) {
        return;
      }
      _formKey.currentState?.validate();
    });
  }

  String get _rearDriverFieldLabel {
    return _rearCogCount == 1 ? 'Núcleo o piñón' : 'Núcleo trasero';
  }

  Future<void> _loadBrands({
    bool propagateErrors = false,
    bool resetSelection = false,
  }) async {
    setState(() => _loadingBrands = true);
    try {
      final service = context.read<BikeshopService>();
      final sourceBike = _authoritativeBike ?? widget.bike;
      if (resetSelection) {
        _selectedBrand = null;
        _selectedModel = null;
        _models = [];
      }

      _brands = await service.getBikeBrands(activeOnly: true);
      if (!mounted) return;

      final sourceBrandId = sourceBike?.brandId;
      if (sourceBrandId != null &&
          !_brands.any((brand) => brand.id == sourceBrandId)) {
        final persistedBrand = await service.getBikeBrandById(sourceBrandId);
        if (!mounted) return;
        if (persistedBrand != null) {
          _brands.add(persistedBrand);
          _brands.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
        }
      }

      // Existing editors resolve selections from the authoritative aggregate,
      // never from the potentially stale list-row snapshot passed by a host.
      if (sourceBike != null) {
        for (final brand in _brands) {
          final matches = sourceBike.brandId != null
              ? brand.id == sourceBike.brandId
              : sourceBike.brand != null &&
                  brand.name.toLowerCase() == sourceBike.brand!.toLowerCase();
          if (matches) {
            _selectedBrand = brand;
            break;
          }
        }

        if (_selectedBrand == null &&
            sourceBike.brand?.trim().isNotEmpty == true) {
          _selectedBrand = BikeBrand(
              tenantId: sourceBike.tenantId,
              name: sourceBike.brand!,
              id: sourceBike.brandId);
        }
        if (_selectedBrand?.id != null) {
          await _loadModels(
            _selectedBrand!.id!,
            persistedModelId: sourceBike.modelId,
            propagateErrors: propagateErrors,
          );
          if (!mounted) return;
          for (final model in _models) {
            final matches = sourceBike.modelId != null
                ? model.id == sourceBike.modelId
                : sourceBike.model != null &&
                    model.name.toLowerCase() == sourceBike.model!.toLowerCase();
            if (matches) {
              _selectedModel = model;
              break;
            }
          }
        }
        if (_selectedModel == null &&
            sourceBike.model?.trim().isNotEmpty == true) {
          _selectedModel = BikeModel(
              tenantId: sourceBike.tenantId,
              brandId: sourceBike.brandId ?? '',
              name: sourceBike.model!,
              id: sourceBike.modelId);
        }
      }
    } catch (e) {
      debugPrint('Error loading brands: $e');
      if (propagateErrors) rethrow;
    } finally {
      if (mounted) {
        setState(() {
          _brandFieldKey = UniqueKey();
          _modelFieldKey = UniqueKey();
          _loadingBrands = false;
        });
      }
    }
  }

  Future<void> _loadModels(
    String brandId, {
    String? persistedModelId,
    bool propagateErrors = false,
  }) async {
    setState(() => _loadingModels = true);
    try {
      final service = context.read<BikeshopService>();
      final fetched =
          await service.getBikeModels(brandId: brandId, activeOnly: true);
      if (!mounted || _selectedBrand?.id != brandId) return;
      _models = fetched;
      // A photo may have supplied the name before this brand finished loading.
      final proposed = _selectedModel;
      if (proposed != null &&
          proposed.id == null &&
          _intake.applied.contains(PhotoField.model) &&
          !_isSaving) {
        final exact = bikeNamed(
            fetched.where((model) => model.brandId == brandId),
            (model) => model.name,
            proposed.name);
        if (exact != null) {
          _selectedModel = exact;
          _modelFieldKey = UniqueKey();
        }
      }
      if (persistedModelId != null &&
          !_models.any((model) => model.id == persistedModelId)) {
        final persistedModel = await service.getBikeModelById(persistedModelId);
        if (persistedModel != null && persistedModel.brandId == brandId) {
          _models.add(persistedModel);
          _models.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
        }
      }
    } catch (e) {
      debugPrint('Error loading models: $e');
      if (propagateErrors) rethrow;
    } finally {
      if (mounted &&
          (_selectedBrand == null || _selectedBrand?.id == brandId)) {
        setState(() => _loadingModels = false);
      }
    }
  }

  Future<String?> _requestNewReferenceName({
    required String title,
    required String label,
    required String hint,
  }) async {
    if (ResponsiveViewport.usesCompactShell(context)) {
      return showModalBottomSheet<String>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _BikeReferenceNameSheet(
          title: title,
          label: label,
          hint: hint,
        ),
      );
    }

    return showDialog<String>(
      context: context,
      builder: (_) => _BikeReferenceNameDialog(
        title: title,
        label: label,
        hint: hint,
      ),
    );
  }

  Future<void> _showQuickAddBrandDialog() async {
    final brandName = await _requestNewReferenceName(
      title: 'Nueva marca',
      label: 'Nombre de la marca',
      hint: 'Trek, Giant, Specialized...',
    );
    if (!mounted || brandName == null || brandName.isEmpty) return;

    final service = context.read<BikeshopService>();
    final tenantService = context.read<TenantService>();
    final messenger = ScaffoldMessenger.of(context);
    final errorColor = Theme.of(context).colorScheme.error;

    try {
      final tenantId = await tenantService.getTenantId();
      if (!mounted) return;
      if (tenantId == null || tenantId.isEmpty) {
        throw Exception('No se pudo obtener el tenant_id del usuario');
      }

      final existingBrand = _brands.firstWhere(
        (b) => b.name.toLowerCase() == brandName.toLowerCase(),
        orElse: () => BikeBrand(tenantId: tenantId, name: '', isActive: true),
      );

      if (existingBrand.id != null) {
        messenger.showSnackBar(
          SnackBar(content: Text('La marca "$brandName" ya existe')),
        );
        return;
      }

      final created = await service.createBikeBrand(
        BikeBrand(
          tenantId: tenantId,
          name: brandName,
          isActive: true,
        ),
      );

      await _loadBrands();
      final createdBrand = _brands.firstWhere(
        (b) => b.id == created.id,
        orElse: () => created,
      );

      setState(() {
        _intake.edited(PhotoField.brand);
        _typedModel = '';
        _selectedBrand = createdBrand;
        _selectedModel = null;
        _models = [];
        _brandFieldKey = UniqueKey();
        _modelFieldKey = UniqueKey();
      });

      if (createdBrand.id != null) {
        await _loadModels(createdBrand.id!);
      }

      messenger.showSnackBar(
        SnackBar(content: Text('Marca "${created.name}" creada')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'No se pudo: ${e.toString().contains('duplicate') ? 'la marca ya existe' : errorWords(e)}',
          ),
          backgroundColor: errorColor,
        ),
      );
    }
  }

  // Quick-add model dialog
  Future<void> _showQuickAddModelDialog() async {
    if (_selectedBrand?.id == null) return;

    final modelName = await _requestNewReferenceName(
      title: 'Nuevo modelo · ${_selectedBrand!.name}',
      label: 'Nombre del modelo',
      hint: 'Marlin 7, Escape 3...',
    );
    if (!mounted || modelName == null || modelName.isEmpty) return;

    final service = context.read<BikeshopService>();
    final tenantService = context.read<TenantService>();
    final messenger = ScaffoldMessenger.of(context);
    final errorColor = Theme.of(context).colorScheme.error;

    try {
      final tenantId = await tenantService.getTenantId();
      if (!mounted) return;
      if (tenantId == null || tenantId.isEmpty) {
        throw Exception('No se pudo obtener el tenant_id del usuario');
      }

      final existingModel = _models.firstWhere(
        (m) => m.name.toLowerCase() == modelName.toLowerCase(),
        orElse: () => BikeModel(
          tenantId: tenantId,
          brandId: '',
          name: '',
          isActive: true,
        ),
      );

      if (existingModel.id != null) {
        messenger.showSnackBar(
          SnackBar(content: Text('El modelo "$modelName" ya existe')),
        );
        return;
      }

      final created = await service.createBikeModel(
        BikeModel(
          tenantId: tenantId,
          brandId: _selectedBrand!.id!,
          name: modelName,
          isActive: true,
        ),
      );

      await _loadModels(_selectedBrand!.id!);
      final createdModel = _models.firstWhere(
        (m) => m.id == created.id,
        orElse: () => created,
      );

      setState(() {
        _intake.edited(PhotoField.model);
        _selectedModel = createdModel;
        _modelFieldKey = UniqueKey();
        _suggestType();
      });

      messenger.showSnackBar(
        SnackBar(content: Text('Modelo "${created.name}" creado')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'No se pudo: ${e.toString().contains('duplicate') ? 'el modelo ya existe' : errorWords(e)}',
          ),
          backgroundColor: errorColor,
        ),
      );
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    BikeCameraSwitch.instance.removeListener(_cameraSwitched);
    _phone.removeListener(_phoneMoved);
    _intake
      ..removeListener(_phoneMoved)
      ..removeListener(_intakeMoved);
    if (widget.phone == null) {
      _phone
        ..close(saved: _savedHere)
        ..dispose();
    }
    _intake.dispose();
    _modelLink.dispose();
    // Fotos subidas que ningún guardado se llevó: nadie más las reclama. Las
    // que van en un guardado pendiente se quedan con él en la bandeja.
    final imageScope = _imageScope;
    if (imageScope != null && _pendingUploadedImageUrls.isNotEmpty) {
      unawaited(
        WorkshopCommandOutbox.shared
            .releaseImages(imageScope, ownerForm: _formInstanceId)
            .catchError((Object error) {
          debugPrint('No se liberaron las fotos sin guardar: $error');
        }),
      );
    }
    _yearController.dispose();
    _serialNumberController.dispose();
    _frameSizeController.dispose();
    _wheelSizeController.dispose();
    _frontHubSpacingController.dispose();
    _rearHubSpacingController.dispose();
    _frontSpokeHolesController.dispose();
    _rearSpokeHolesController.dispose();
    _notesController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  bool _hasProfileData() {
    return _intake.observations.isNotEmpty ||
        _technicalSources.containsValue('photo') ||
        _technicalSources.containsValue('catalog') ||
        _modelLink.id != null ||
        _suspensionLayout != null ||
        _brakeType != null ||
        _rimBrakeFamily != null ||
        _freehubType != null ||
        _valveType != null ||
        _bottomBracketFamily != null ||
        (_bbShellWidthValue?.trim().isNotEmpty ?? false) ||
        (_bbShellDiameterValue?.trim().isNotEmpty ?? false) ||
        (_spindleInterface?.trim().isNotEmpty ?? false) ||
        _frontSpokeHolesController.text.trim().isNotEmpty ||
        _rearSpokeHolesController.text.trim().isNotEmpty ||
        _frontRotorSizeMm != null ||
        _rearRotorSizeMm != null ||
        _frontWheelBsdMm != null ||
        _rearWheelBsdMm != null ||
        _frontBrakeFluidType != null ||
        _rearBrakeFluidType != null ||
        _frontAxleInterface != null ||
        _rearAxleInterface != null ||
        _frontRotorMount != null ||
        _rearRotorMount != null ||
        _effectiveDrivetrainSpeeds != null ||
        (_effectiveDrivetrainConfig?.isNotEmpty ?? false) ||
        _acquisitionCondition != null ||
        _maintenanceHistory != null ||
        _primaryUse != null ||
        _usageFrequency != null ||
        _accidentHistory != null ||
        _storageCondition != null ||
        _weatherExposure != null ||
        _transportMethod != null;
  }

  BikeProfile? _buildBikeProfileForSave(
    Bike savedBike,
    String tenantId, {
    required DateTime confirmedAt,
  }) {
    if (!_hasProfileData() && _existingProfile == null) {
      return null;
    }

    const managedIntakeKeys = <String>{
      'acquisitionCondition',
      'declaredMaintenanceHistory',
      'primaryUse',
      'usageFrequency',
      'accidentHistory',
      'storageCondition',
      'weatherExposure',
      'transportMethod',
    };
    final intakeProfile = Map<String, dynamic>.from(
      _existingProfile?.intakeProfile ?? const {},
    )..removeWhere((key, _) => managedIntakeKeys.contains(key));
    intakeProfile.addAll(<String, dynamic>{
      if (_acquisitionCondition != null)
        'acquisitionCondition': _acquisitionCondition,
      if (_maintenanceHistory != null)
        'declaredMaintenanceHistory': _maintenanceHistory,
      if (_primaryUse != null) 'primaryUse': _primaryUse,
      if (_usageFrequency != null) 'usageFrequency': _usageFrequency,
      if (_accidentHistory != null) 'accidentHistory': _accidentHistory,
      if (_storageCondition != null) 'storageCondition': _storageCondition,
      if (_weatherExposure != null) 'weatherExposure': _weatherExposure,
      if (_transportMethod != null) 'transportMethod': _transportMethod,
    });

    const managedTechnicalKeys = <String>{
      'suspensionLayout',
      'brakeType',
      'rimBrakeFamily',
      'freehubType',
      'valveType',
      'bottomBracketFamily',
      'bbShellWidthMm',
      'bb_shell_width_mm',
      'bbShellDiameterMm',
      'bb_shell_diameter_mm',
      'spindleInterface',
      'spindle_interface',
      'frontSpokeHoles',
      'rearSpokeHoles',
      'frontRotorSizeMm',
      'rearRotorSizeMm',
      'frontWheelBsdMm',
      'rearWheelBsdMm',
      'frontBrakeFluidType',
      'rearBrakeFluidType',
      'frontAxleInterface',
      'rearAxleInterface',
      'frontRotorMount',
      'rearRotorMount',
      'drivetrainSpeeds',
      'drivetrainConfig',
    };
    final technicalValues = Map<String, dynamic>.from(
      _existingProfile?.technicalValues ?? const {},
    )..removeWhere((key, _) => managedTechnicalKeys.contains(key));
    technicalValues.addAll(<String, dynamic>{
      if (_suspensionLayout != null) 'suspensionLayout': _suspensionLayout,
      if (_brakeType != null) 'brakeType': _brakeType,
      if (_showRimBrakeFamilyField && _rimBrakeFamily != null)
        'rimBrakeFamily': _rimBrakeFamily,
      if (_freehubType != null) 'freehubType': _freehubType,
      if (_valveType != null) 'valveType': _valveType,
      if (_bottomBracketFamily != null)
        'bottomBracketFamily': _bottomBracketFamily,
      if (_showBottomBracketShellWidthField &&
          _parseNullableDoubleValue(_bbShellWidthValue) != null)
        'bbShellWidthMm': _parseNullableDoubleValue(_bbShellWidthValue),
      if (_showBottomBracketShellDiameterField &&
          _parseNullableDoubleValue(_bbShellDiameterValue) != null)
        'bbShellDiameterMm': _parseNullableDoubleValue(_bbShellDiameterValue),
      if (_showBottomBracketSpindleInterfaceField && _spindleInterface != null)
        'spindleInterface': _spindleInterface,
      if (_frontSpokeHolesController.text.trim().isNotEmpty)
        'frontSpokeHoles': int.tryParse(_frontSpokeHolesController.text.trim()),
      if (_rearSpokeHolesController.text.trim().isNotEmpty)
        'rearSpokeHoles': int.tryParse(_rearSpokeHolesController.text.trim()),
      if (_showRotorSizeFields && _frontRotorSizeMm != null)
        'frontRotorSizeMm': _frontRotorSizeMm,
      if (_showRotorSizeFields && _rearRotorSizeMm != null)
        'rearRotorSizeMm': _rearRotorSizeMm,
      if (_frontWheelBsdMm != null) 'frontWheelBsdMm': _frontWheelBsdMm,
      if (_rearWheelBsdMm != null) 'rearWheelBsdMm': _rearWheelBsdMm,
      if (_frontBrakeFluidType != null)
        'frontBrakeFluidType': _frontBrakeFluidType,
      if (_rearBrakeFluidType != null)
        'rearBrakeFluidType': _rearBrakeFluidType,
      if (_frontAxleInterface != null)
        'frontAxleInterface': _frontAxleInterface,
      if (_rearAxleInterface != null) 'rearAxleInterface': _rearAxleInterface,
      if (_frontRotorMount != null) 'frontRotorMount': _frontRotorMount,
      if (_rearRotorMount != null) 'rearRotorMount': _rearRotorMount,
      if (_effectiveDrivetrainSpeeds != null)
        'drivetrainSpeeds': _effectiveDrivetrainSpeeds,
      if (_effectiveDrivetrainConfig != null &&
          _effectiveDrivetrainConfig!.isNotEmpty)
        'drivetrainConfig': _effectiveDrivetrainConfig,
    });

    // Los datos base viven en `bikes`: su origen sólo si el dato quedó.
    final baseFactPresent = <String, bool>{
      'year': savedBike.year != null,
      'wheelSize': savedBike.wheelSize?.trim().isNotEmpty ?? false,
      'bikeType': savedBike.bikeType != null,
      'frontHubSpacingMm': savedBike.frontHubSpacingMm != null,
      'rearHubSpacingMm': savedBike.rearHubSpacingMm != null,
    };
    bool baseFactGone(String key) =>
        _baseFactKeys.contains(key) && baseFactPresent[key] != true;
    final technicalSources = Map<String, dynamic>.from(_technicalSources)
      ..removeWhere((key, _) =>
          (managedTechnicalKeys.contains(key) &&
              !technicalValues.containsKey(key)) ||
          baseFactGone(key));
    // «Desconocido» queda guardado como revisado por el mecánico, pero nunca
    // confirmado: no es un dato de la bici y el próximo servicio lo vuelve a
    // preguntar (2026-09-27; `patch_bike_technical_facts_v1` no lo escribe).
    final technicalConfirmed = Map<String, dynamic>.from(_technicalConfirmed)
      ..removeWhere((key, _) =>
          (managedTechnicalKeys.contains(key) &&
              (!technicalValues.containsKey(key) ||
                  technicalValues[key] == 'unknown' ||
                  technicalValues[key] == kRegistryUnknownCode)) ||
          baseFactGone(key));

    final summarySnapshot = <String, dynamic>{
      ...?_existingProfile?.summarySnapshot,
      ...BikeProfileSummaryBuilder.buildSummarySnapshot(
        bike: savedBike,
        intakeProfile: intakeProfile,
        technicalValues: technicalValues,
        lastConfirmedAt: confirmedAt,
      ),
    };

    final technicalProfile = Map<String, dynamic>.from(
      _existingProfile?.technicalProfile ?? const {},
    )
      ..['values'] = technicalValues
      ..['sources'] = technicalSources
      ..['confirmed'] = technicalConfirmed;
    if (_intake.observations.isNotEmpty || _droppedObservations.isNotEmpty) {
      technicalProfile.addAll(storedObservations(_existingProfile,
          seen: _intake.observations,
          fromSheet: _intake.fromSheet,
          confirmed: {for (final field in _intake.confirmed) field.code},
          without: _droppedObservations));
    }

    return BikeProfile(
      id: _existingProfile?.id,
      tenantId: tenantId,
      bikeId: savedBike.id!,
      catalogBikeId: _modelLink.id,
      intakeProfile: intakeProfile,
      technicalProfile: technicalProfile,
      summarySnapshot: summarySnapshot,
      lastConfirmedAt: confirmedAt,
      createdAt: _existingProfile?.createdAt,
      updatedAt: _existingProfile?.updatedAt,
    );
  }

  /// La bici como está escrita aquí.
  Bike _bikeAsWritten(String tenantId, List<String> photos) {
    final baseBike = _authoritativeBike ?? widget.bike;
    return Bike(
      id: _draftBikeId,
      tenantId: tenantId,
      customerId: widget.customerId,
      brandId: _selectedBrand?.id,
      modelId: _selectedModel?.id,
      brand: _selectedBrand?.name ?? '',
      model: _selectedModel?.name ?? '',
      year: int.tryParse(_yearController.text.trim()),
      bikeType: _typeProvided ? _selectedType : null,
      serialNumber: _serialNumberController.text.trim().isEmpty
          ? null
          : _serialNumberController.text.trim(),
      color: _color?.trim().isEmpty ?? true ? null : _color!.trim(),
      frameSize: _frameSizeController.text.trim().isEmpty
          ? null
          : _frameSizeController.text.trim(),
      wheelSize: _wheelSizeController.text.trim().isEmpty
          ? null
          : _wheelSizeController.text.trim(),
      frontHubSpacingMm: _frontHubSpacingController.text.trim().isEmpty
          ? null
          : double.tryParse(_frontHubSpacingController.text.trim()),
      rearHubSpacingMm: _rearHubSpacingController.text.trim().isEmpty
          ? null
          : double.tryParse(_rearHubSpacingController.text.trim()),
      spokeCount: _deriveBikeSpokeCount(),
      factoryRimId: baseBike?.factoryRimId,
      purchaseDate: _purchaseDate,
      purchasePrice: baseBike?.purchasePrice,
      warrantyUntil: _warrantyUntil,
      qrCode: baseBike?.qrCode,
      notes: _notesController.text.trim().isEmpty
          ? null
          : _notesController.text.trim(),
      imageUrl: photos.firstOrNull,
      imageUrls: photos,
      isActive: baseBike?.isActive ?? true,
      createdAt: baseBike?.createdAt,
      updatedAt: baseBike?.updatedAt,
    );
  }

  BikeAggregate _asWritten(String tenantId) {
    final bike = _bikeAsWritten(tenantId, _imageUrls);
    return BikeAggregate(
        bike: bike,
        profile: _buildBikeProfileForSave(bike, tenantId,
            confirmedAt: DateTime.now().toUtc()));
  }

  String _operationKeyForSave(Bike bike, BikeProfile? profile) {
    final bikePayload = Map<String, dynamic>.from(bike.toJson())
      ..remove('id')
      ..remove('tenant_id')
      ..remove('customer_id')
      ..remove('created_at')
      ..remove('updated_at');
    final profileSignature = profile == null
        ? null
        : <String, dynamic>{
            'id': profile.id,
            'catalog_bike_id': profile.catalogBikeId,
            'intake_profile': profile.intakeProfile,
            'technical_profile': profile.technicalProfile,
          };
    final signature = jsonEncode(<String, dynamic>{
      'bike_id': bike.id,
      'customer_id': bike.customerId,
      'expected_bike_updated_at':
          _authoritativeBike?.updatedAt.toUtc().toIso8601String(),
      'expected_profile_updated_at':
          _existingProfile?.updatedAt.toUtc().toIso8601String(),
      'bike': bikePayload,
      'profile': profileSignature,
    });

    if (_pendingSaveOperationKey == null ||
        _pendingSaveContentSignature != signature) {
      _pendingSaveOperationKey = const Uuid().v4();
      _pendingSaveContentSignature = signature;
      _pendingSaveConfirmedAt = profile?.lastConfirmedAt;
    }
    return _pendingSaveOperationKey!;
  }

  Future<void> _selectDate(BuildContext context, bool isPurchaseDate) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: isPurchaseDate
          ? (_purchaseDate ?? DateTime.now())
          : (_warrantyUntil ?? DateTime.now().add(const Duration(days: 365))),
      firstDate: DateTime(2000),
      lastDate: DateTime(2030),
      // Removed locale parameter - it can cause freezes on web
    );

    if (picked != null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            if (isPurchaseDate) {
              _purchaseDate = picked;
            } else {
              _warrantyUntil = picked;
            }
          });
        }
      });
    }
  }

  /// Lo escrito en el formulario, con las claves de la lectura.
  Map<String, String> _intakeForm() => {
        for (final seen in photoObservations(_existingProfile).entries)
          if (!_droppedObservations.contains(seen.key)) seen.key: seen.value,
        ..._intake.observations,
        PhotoField.brand.code: _selectedBrand?.name ?? _typedBrand,
        PhotoField.model.code: _selectedModel?.name ?? _typedModel,
        if (_yearController.text.isNotEmpty)
          PhotoField.years.code: _yearController.text,
        // Un tipo supuesto por el nombre o el aro no frena al que vio la foto.
        if (_typeProvided && _technicalSources['bikeType'] != 'record')
          PhotoField.type.code: _selectedType.dbValue,
        PhotoField.color.code: _color ?? '',
        PhotoField.wheel.code: _wheelSizeController.text,
        if (_brakeType != null) PhotoField.brakes.code: _brakeType!,
        if (_technicalSources['drivetrainConfig'] != 'bike_type' &&
            _effectiveDrivetrainConfig != null)
          PhotoField.speeds.code: _effectiveDrivetrainConfig!,
      };

  /// Pone en su campo un dato leído en la foto. Lo que no tiene campo propio
  /// queda en la ficha como visto en la foto.
  bool _fillFromPhoto(BikePhotoFact fact) {
    if (!mounted || _isSaving || _aggregateLoadBlocksEditing) return false;
    final text = fact.value;
    var filled = true;
    _draftScope.currentState?.beforeFilling();
    final source = fact.fromSheet ? 'catalog' : 'photo';
    void origin(String key) {
      _technicalSources[key] = source;
      _technicalConfirmed[key] = false;
    }

    setState(() {
      switch (fact.field) {
        case PhotoField.brand:
          final found = bikeNamed(_brands, (brand) => brand.name, text);
          _selectedBrand = found ??
              BikeBrand(tenantId: widget.bike?.tenantId ?? '', name: text);
          _brandFieldKey = UniqueKey();
          _models = [];
          if (found?.id != null) unawaited(_loadModels(found!.id!));
        case PhotoField.model:
          final brand = _selectedBrand;
          if (brand == null) {
            filled = false;
            return;
          }
          _selectedModel = bikeNamed(
                  _models.where((model) => model.brandId == brand.id),
                  (model) => model.name,
                  text) ??
              BikeModel(
                  tenantId: brand.tenantId,
                  brandId: brand.id ?? '',
                  name: text);
          _modelFieldKey = UniqueKey();
        case PhotoField.years when !fact.range:
          _yearController.text = text;
          origin('year');
        case PhotoField.color:
          _color = text;
        case PhotoField.wheel:
          _wheelSizeController.text = text;
          origin('wheelSize');
        case PhotoField.type when fact.persistableType != null:
          _selectedType = fact.persistableType!;
          _typeProvided = true;
          origin('bikeType');
        case PhotoField.brakes when fact.canonicalBrake:
          _brakeType = text;
          origin('brakeType');
        case PhotoField.speeds when text.contains('x'):
          final [front, rear] = text.split('x').map(int.parse).toList();
          _frontChainringCount = front;
          _rearCogCount = rear;
          _legacyDrivetrainConfig = null;
          _legacyDrivetrainSpeeds = null;
          _setDrivetrainTechnicalSource(source, confirmed: false);
        case PhotoField.forkTravel:
          _intake.observe(fact);
          // Una horquilla con recorrido manda sobre lo que se supone por el tipo.
          if (forkTravelOf(text) > 0 &&
              _canReplaceBikeTypeSuggestion(
                  'suspensionLayout', _suspensionLayout ?? '')) {
            _suspensionLayout = 'front_suspension';
            origin('suspensionLayout');
          }
        default:
          _intake.observe(fact);
      }
      _suggestType();
    });
    return filled;
  }

  /// «Confirmar»: lo leído es de verdad lo que tiene la bici.
  void _confirmFromPhoto(PhotoField field) {
    final value = _intakeForm()[field.code];
    if (value == null) return;
    setState(() {
      if (!_intake.observations.containsKey(field.code)) {
        if (_ownField[field] case final key?) _markTechnicalFieldManual(key);
        if (field == PhotoField.speeds) {
          _markTechnicalFieldManual('drivetrainSpeeds');
        }
      }
      _intake.say(field, value);
    });
  }

  /// Una pieza corregida a mano, o quitada.
  void _writePart(PhotoField field, String value) => setState(() {
        _intake.say(field, value);
        if (value.isEmpty) _droppedObservations.add(field.code);
      });

  /// Lo que se confirmó o se corrigió en el celular, con la bici al frente.
  void _hearPhone(PhotoField field, String value) {
    if (!field.hasBox) return _writePart(field, value);
    if (_fillFromPhoto(BikePhotoFact(field, value, true, ''))) {
      _confirmFromPhoto(field);
    }
  }

  /// Dónde va cada dato leído, cuando tiene campo propio.
  static const _ownField = {
    PhotoField.years: 'year',
    PhotoField.wheel: 'wheelSize',
    PhotoField.type: 'bikeType',
    PhotoField.brakes: 'brakeType',
    PhotoField.speeds: 'drivetrainConfig',
  };

  /// Lo guardado sin campo propio que se fue con la ficha de otro modelo.
  final _droppedObservations = <String>{};

  bool _isFromSheet(PhotoField field) =>
      switch (_ownField[field]) {
        final key? => _technicalSources[key] == 'catalog' &&
            _technicalConfirmed[key] != true,
        null => false,
      } ||
      _intake.fromSheet.contains(field.code) ||
      !_intake.observations.containsKey(field.code) &&
          !_droppedObservations.contains(field.code) &&
          sheetObservations(_existingProfile).contains(field.code);

  /// Deja sin llenar lo que había puesto la ficha de un modelo.
  void _emptyField(PhotoField field) {
    if (!mounted || _isSaving) return;
    setState(() {
      final key = _ownField[field];
      if (key != null && _technicalSources[key] == 'catalog') {
        switch (field) {
          case PhotoField.years:
            _yearController.clear();
          case PhotoField.wheel:
            _wheelSizeController.clear();
          case PhotoField.type:
            _typeProvided = false;
            _selectedType = BikeType.other;
          case PhotoField.brakes:
            _brakeType = null;
          default:
            _frontChainringCount = null;
            _rearCogCount = null;
            _legacyDrivetrainConfig = null;
            _legacyDrivetrainSpeeds = null;
            _clearDrivetrainTechnicalSource();
        }
        _technicalSources.remove(key);
        _technicalConfirmed.remove(key);
      }
      _intake.unobserve(field);
      _droppedObservations.add(field.code);
      _suggestType();
    });
  }

  void _intakeMoved() {
    if (mounted) _modelLink.hear(_intake);
  }

  void _readPhotos(BikeCapture capture) {
    setState(() => _showFields = false);
    unawaited(_intake.begin(capture,
        bikeId: _draftBikeId, form: _intakeForm, fill: _fillFromPhoto));
  }

  /// Sin cámara que guiar, la foto se saca con el celular.
  void _cameraSwitched() {
    if (BikeCameraSwitch.instance.on &&
        !BikeGuidedCameraPage.supported &&
        !_phone.loaded) {
      unawaited(_phone.loadTargets());
    }
    _refresh();
  }

  void _sendToPhone(PhoneTarget to) => unawaited(_phone.send(to,
      bikeId: _draftBikeId,
      customerId: widget.customerId,
      canReview: widget.canReviewOnPhone));

  /// El celular sacó la foto: se llena esto. Si pidió el diagnóstico, nadie está
  /// aquí: se guarda solo cuando termina de leerse.
  void _phoneMoved() {
    if (!mounted) return;
    final now = _phone.current;
    if (now == null || now.bikeId != _draftBikeId) return;
    if (now.setId case final set? when set != _phoneSetId) {
      _phoneSetId = set;
      unawaited(_intake.follow(set, form: _intakeForm, fill: _fillFromPhoto));
    }
    _intake.hear(now.said, _hearPhone);
    if (now.state == PhoneHandoffState.review &&
        now.jobBikeId == null &&
        !_phoneAskedToSave &&
        !_isSaving &&
        _phoneSetId != null &&
        _intake.step == BikeIntakeStep.done) {
      _phoneAskedToSave = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_saveBike(quick: true));
        }
      });
    }
  }

  /// La cámara se abre sola una vez: recargar la ficha no la vuelve a abrir.
  bool _photoStarted = false;

  Future<void> _photographBike() async {
    final capture = await BikeGuidedCameraPage.open(context);
    if (capture != null && mounted) _readPhotos(capture);
  }

  Future<void> _pickBikePhoto() async {
    final photo = await BikeIntakeSession.pick();
    if (photo != null && mounted) _readPhotos(BikeCapture.single(photo));
  }

  /// [beside]: las cajas de la bici están al lado, a la vista.
  Widget _intakeCard({bool roomy = false, bool beside = false}) =>
      BikeIntakeCard(
        session: _intake,
        roomy: roomy,
        facts: beside ? IntakeFacts.parts : IntakeFacts.all,
        form: _intakeForm(),
        enabled: !_isSaving && !_aggregateLoadBlocksEditing,
        onCamera: BikeGuidedCameraPage.supported ? _photographBike : null,
        phone: _phone,
        onPhone: _sendToPhone,
        onConfirm: _confirmFromPhoto,
        onWrite: _writePart,
        onPick: _pickBikePhoto,
        onRetry: () {
          final capture = _intake.capture;
          if (capture != null) _readPhotos(capture);
        },
      );

  Widget _photoCapture() => BikePhotoCapture(
        session: _photos,
        remove: _photos.photo == null
            ? null
            : () {
                final index = _newImages.indexWhere(
                    (entry) => identical(entry.bytes, _photos.photo));
                if (index >= 0) _removeImage(index, true);
              },
        disabled: _isSaving || _isUploadingImage || _aggregateLoadBlocksEditing,
        pick: (camera) => _photos.pick(
          camera: camera,
          refresh: _refresh,
          current: () => mounted && !_isSaving && !_aggregateLoadBlocksEditing,
          attach: (bytes) =>
              _newImages.add((bytes: bytes, name: 'bicicleta.jpg')),
        ),
      );

  void _removeImage(int index, bool isNew) {
    setState(() {
      if (isNew) {
        if (identical(_newImages[index].bytes, _photos.photo)) {
          _photos.invalidate();
        }
        _newImages.removeAt(index);
      } else {
        final removedUrl = _imageUrls.removeAt(index);
        _pendingUploadedImageUrls.remove(removedUrl);
      }
    });
  }

  Future<void> _saveBike({
    bool quick = false,
    bool retryingUnknownOutcome = false,
  }) async {
    if (_photos.preparing) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Preparando foto…')));
      return;
    }
    if (_aggregateLoadBlocksEditing) {
      final message = switch (_aggregateLoadState) {
        _BikeAggregateLoadState.loading =>
          'Espera a que termine de cargar la ficha antes de guardar.',
        _BikeAggregateLoadState.conflicted =>
          'La bicicleta cambió desde que abriste el formulario. Recarga los datos antes de volver a guardar.',
        _BikeAggregateLoadState.outcomeUnknown =>
          'Primero confirma la operación pendiente; no cambies los datos mientras su resultado sea incierto.',
        _ =>
          'No se puede guardar porque la ficha no se cargó. Reintenta la carga primero.',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
      return;
    }

    if (quick) {
      final identityValidationMessage = _identityMinimumValidationMessage();
      if (identityValidationMessage != null) {
        _focusIdentityStepWithMessage(identityValidationMessage);
        return;
      }
    } else if (!_formKey.currentState!.validate()) {
      if (_currentStep != 0) {
        _focusIdentityStepWithMessage(
          'Falta un dato obligatorio',
        );
      }
      return;
    }

    if (!retryingUnknownOutcome && !await _confirmCreationDespitePending()) {
      return;
    }
    if (!mounted) return;

    final bikeshopService =
        Provider.of<BikeshopService>(context, listen: false);
    final tenantService = Provider.of<TenantService>(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    setState(() {
      _isSaving = true;
    });

    var aggregateCommandWasSent = false;
    try {
      // Upload new images to Supabase Storage
      List<String> uploadedUrls = List.from(_imageUrls);

      if (_newImages.isNotEmpty) {
        setState(() {
          _isUploadingImage = true;
        });

        // Cada foto va en <taller>/<bici>/<nombre al azar> y se anota en la
        // bandeja antes de subirla: si la bici no se guarda, o la app se
        // cierra a mitad, la próxima sesión borra la que nadie reclama.
        final imageScope =
            _imageScope ??= await bikeshopService.workshopCommandScope();
        final pendingImages = List.of(_newImages);
        for (final imageData in pendingImages) {
          try {
            final objectPath = '${imageScope.tenantId}/$_draftBikeId/'
                '${const Uuid().v4()}${bikeImageExtension(imageData.name)}';
            final publicUrl =
                ImageService.publicUrlFor(kBikeImagesBucket, objectPath);
            await WorkshopCommandOutbox.shared.recordImageIntent(
              imageScope,
              PendingBikeImage(
                bucket: kBikeImagesBucket,
                objectPath: objectPath,
                publicUrl: publicUrl,
                bikeId: _draftBikeId,
                createdAt: DateTime.now().toUtc(),
                ownerForm: _formInstanceId,
              ),
            );
            final upload = await ImageService.uploadBytesToPath(
              bytes: imageData.bytes,
              bucket: kBikeImagesBucket,
              objectPath: objectPath,
            );
            await WorkshopCommandOutbox.shared
                .markImageUploaded(imageScope, objectPath);
            final url = upload.publicUrl;

            uploadedUrls.add(url);
            if (mounted) {
              setState(() {
                _imageUrls.add(url);
                _pendingUploadedImageUrls.add(url);
                _newImages.remove(imageData);
              });
            }
          } catch (e) {
            debugPrint('Error uploading image: $e');
            throw Exception(
              'No se pudo guardar la foto ${imageData.name}. La bicicleta aún no fue enviada.',
            );
          }
        }

        setState(() {
          _isUploadingImage = false;
        });
      }

      // Get tenant ID from auth context
      final tenantId = await tenantService.getTenantId();
      if (!mounted) return;

      if (tenantId == null || tenantId.isEmpty) {
        throw Exception('User does not have a tenant_id. Cannot create bike.');
      }

      final bike = _bikeAsWritten(tenantId, uploadedUrls);

      var profile = _buildBikeProfileForSave(
        bike,
        tenantId,
        confirmedAt: DateTime.now().toUtc(),
      );
      final operationKey = _operationKeyForSave(bike, profile);
      if (profile != null) {
        // A transport retry must resend byte-for-byte equivalent persisted
        // profile truth for the same operation key. Keep the confirmation
        // timestamp stable until this command is confirmed or the form content
        // changes and a new operation key is minted.
        profile = _buildBikeProfileForSave(
          bike,
          tenantId,
          confirmedAt: _pendingSaveConfirmedAt ?? profile.lastConfirmedAt!,
        );
      }
      _pendingSaveIsQuick = quick;

      BikeAggregateSaveResult? saveResult;
      Object? saveError;
      try {
        aggregateCommandWasSent = true;
        // La bandeja respalda el comando antes de enviarlo; si la conexión
        // se pierde después de escribir, busca el recibo antes de volver, y
        // si no hay respuesta el comando queda pendiente con su llave aunque
        // la app se cierre.
        saveResult = await bikeshopService.saveBikeAggregate(
          bike: bike,
          profile: profile,
          operationKey: operationKey,
          expectedBikeUpdatedAt: _authoritativeBike?.updatedAt,
          expectedProfileUpdatedAt: _existingProfile?.updatedAt,
          trigger: retryingUnknownOutcome
              ? WorkshopCommandTrigger.retry
              : WorkshopCommandTrigger.save,
          acknowledgedPendingCreations:
              widget.bike?.id == null ? _acknowledgedPendingCreations : null,
        );
      } catch (e) {
        saveError = e;
      }

      // Otra persona la guardó con esta ficha abierta (en el celular, sacándole
      // la foto): queda lo de las dos.
      BikeEditsJoin? join;
      if ((saveError, _authoritativeBike, _opened)
          case (final PostgrestException conflict, final seen?, final opened?)
          when _isAggregateConflict(conflict)) {
        final joined = await saveJoinedBike(
          bikeshopService,
          conflict: conflict,
          seen: BikeAggregate(bike: seen, profile: _existingProfile),
          opened: opened,
          mine: BikeAggregate(bike: bike, profile: profile),
        );
        (saveResult, join) = (joined.saved, joined.join);
      }

      if (saveResult == null) {
        throw saveError ?? Exception('No se pudo confirmar el guardado');
      }

      final savedBike = saveResult.bike;
      _savedHere = true;
      unawaited(_intake.attach(_draftBikeId));
      _authoritativeBike = savedBike;
      _existingProfile = saveResult.profile;
      _pendingUploadedImageUrls.clear();
      _pendingSaveOperationKey = null;
      _pendingSaveContentSignature = null;
      _pendingSaveConfirmedAt = null;

      // Guardado: el borrador ya no tiene nada que ofrecer.
      unawaited(FormDraftScope.forget(_bikeDraftKey));
      _draftScope.currentState?.markSaved();
      if (widget.isEmbedded) {
        widget.onSaved?.call(savedBike);
      } else {
        navigator.pop(savedBike); // Return the saved bike
      }
      messenger.showSnackBar(
        SnackBar(
          content: Text(join?.notice ??
              (widget.bike == null
                  ? 'Bicicleta creada exitosamente'
                  : 'Bicicleta actualizada exitosamente')),
          duration: Duration(seconds: join == null ? 4 : 8),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final isConflict = _isAggregateConflict(e);
      // Otra alta de este cliente apareció mientras se guardaba: ésta no se
      // respaldó ni se envió, así que no hay resultado incierto.
      final isPendingCreation = e is WorkshopPendingCreationException;
      if (isPendingCreation) unawaited(_loadPendingCreations());
      // Una foto subida que la bandeja ya borró (la ventana estuvo inactiva
      // y otra la dio por abandonada) o que es de otra bici: no se respaldó
      // nada. Sale de la lista para volver a subirla, en vez de guardar un
      // enlace roto (carrera del barrido, 2026-09-29).
      final unavailable = e is WorkshopImageUnavailableException ? e : null;
      final isOutcomeUnknown = aggregateCommandWasSent &&
          e is! WorkshopOutboxPersistenceException &&
          !isPendingCreation &&
          unavailable == null &&
          classifyWorkshopCommandError(e) == WorkshopCommandOutcome.offline;
      setState(() {
        _isSaving = false;
        _isUploadingImage = false;
        if (unavailable != null) {
          final gone = {
            ...unavailable.removedUrls,
            ...unavailable.foreignUrls,
          };
          _imageUrls.removeWhere(gone.contains);
          _pendingUploadedImageUrls.removeAll(gone);
        }
        if (isConflict && _opened == null) {
          _aggregateLoadState = _BikeAggregateLoadState.conflicted;
        } else if (isOutcomeUnknown) {
          _aggregateLoadState = _BikeAggregateLoadState.outcomeUnknown;
        }
      });

      messenger.showSnackBar(
        SnackBar(
          content: Text(isConflict
              ? _opened != null
                  ? 'Otra persona guardó esta bici y no se pudo leer lo suyo. No se guardó nada: vuelve a guardar.'
                  : 'Otra persona o proceso cambió esta bicicleta. El guardado fue rechazado para proteger la ficha; recarga los datos antes de intentarlo otra vez.'
              : isPendingCreation
                  ? '${errorSentence(e)}\nNo se creó nada: vuelve a guardar para decidir si es '
                      'la misma bicicleta.'
                  : e is PostgrestException
                      ? 'El servidor rechazó el guardado y no aplicó cambios. ${errorSentence(e)}'
                      : isOutcomeUnknown
                          ? 'No se pudo confirmar el guardado. Quedó respaldado en este equipo con la misma operación y se reintenta solo; también puedes usar Confirmar guardado. No se duplicará la bicicleta.\n${errorWords(e)}'
                          : 'No se pudo completar el guardado. ${errorSentence(e)}'),
          backgroundColor: Theme.of(context).colorScheme.error,
          duration: const Duration(seconds: 8),
        ),
      );
    }
  }

  bool _isAggregateConflict(Object error) {
    return error is PostgrestException &&
        classifyWorkshopCommandError(error) == WorkshopCommandOutcome.stale;
  }

  void _retryUnknownSaveOutcome() {
    final restoredKey = _restoredPendingOperationKey;
    if (restoredKey != null) {
      _retryRestoredPendingSave(restoredKey);
      return;
    }
    setState(() {
      _aggregateLoadState = widget.bike?.id == null
          ? _BikeAggregateLoadState.creating
          : _existingProfile == null
              ? _BikeAggregateLoadState.loadedWithoutProfile
              : _BikeAggregateLoadState.loadedWithProfile;
    });
    _saveBike(
      quick: _pendingSaveIsQuick,
      retryingUnknownOutcome: true,
    );
  }

  /// Reenvía el guardado que otra sesión dejó pendiente, con lo que se
  /// respaldó. Con una respuesta definitiva se vuelve a leer la ficha.
  Future<void> _retryRestoredPendingSave(String operationKey) async {
    final service = context.read<BikeshopService>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isSaving = true);
    WorkshopCommandRun? run;
    Object? failure;
    try {
      run = await service.retryPendingBikeCommand(operationKey);
    } catch (error) {
      failure = error;
    }
    if (!mounted) return;
    setState(() => _isSaving = false);
    final notice = run == null
        ? 'No se pudo reenviar el guardado pendiente; sigue en este equipo. '
            '$failure'
        : workshopCommandNotice(run, includeOffline: true);
    // Un error local no resuelve nada: la llave y el bloqueo se quedan.
    if (run != null && run.outcome.isFinal) {
      _restoredPendingOperationKey = null;
      await _loadBikeAggregate();
    }
    if (notice != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(notice), duration: const Duration(seconds: 8)),
      );
    }
  }

  Future<void> _confirmConflictReload() async {
    final shouldReload = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Recargar datos más nuevos'),
        content: const Text(
          'Recargar reemplazará los cambios locales que todavía no se guardaron. La operación rechazada no modificó la base de datos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Conservar por ahora'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Recargar'),
          ),
        ],
      ),
    );
    if (shouldReload == true && mounted) {
      await _loadBikeAggregate();
    }
  }

  Future<void> _confirmDelete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar eliminación'),
        content: Text(
            '¿Está seguro que desea eliminar la bicicleta "${_selectedBrand?.name ?? ''} ${_selectedModel?.name ?? ''}"?\n\nEsta acción no se puede deshacer.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirm == true && widget.bike?.id != null) {
      if (!mounted) return;

      final bikeshopService =
          Provider.of<BikeshopService>(context, listen: false);
      final navigator = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);

      setState(() => _isSaving = true);

      try {
        await bikeshopService.deleteBike(widget.bike!.id!);
        if (!mounted) return;

        if (widget.isEmbedded) {
          widget.onSaved?.call(widget.bike!);
        } else {
          navigator.pop(null); // Return null to indicate deletion
        }
        messenger.showSnackBar(
          const SnackBar(content: Text('Bicicleta eliminada exitosamente')),
        );
      } catch (e) {
        if (!mounted) return;
        setState(() => _isSaving = false);

        messenger.showSnackBar(
          SnackBar(
            content: Text('Error al eliminar bicicleta: ${errorWords(e)}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Widget _buildSectionCard({
    required String title,
    required IconData icon,
    bool heading = true,
    required Widget child,
  }) {
    final theme = Theme.of(context);
    final isPhone = ResponsiveViewport.widthOf(context) <
        ResponsiveViewport.phoneMaxExclusive;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (heading) ...[
          Row(
            children: [
              SizedBox(
                width: isPhone ? 28 : 52,
                height: isPhone ? 32 : 52,
                child: Icon(
                  icon,
                  size: isPhone ? 22 : 26,
                  color: theme.colorScheme.primary,
                ),
              ),
              SizedBox(width: isPhone ? 10 : 16),
              Expanded(
                child: Text(
                  title,
                  style: (isPhone
                          ? theme.textTheme.titleMedium
                          : theme.textTheme.headlineSmall)
                      ?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: isPhone ? 0 : -0.5,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: isPhone ? 10 : 14),
        ],
        Expanded(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(
              bottom: 24 + keyboardInset,
              right: isPhone ? 0 : 8,
              left: isPhone ? 0 : 4,
            ),
            child: child,
          ),
        ),
      ],
    );
  }

  Widget _buildAdaptiveFields(
    List<Widget> children, {
    double minItemWidth = 240,
    double spacing = 16,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        final columns = (maxWidth / minItemWidth).floor().clamp(1, 4);
        final itemWidth =
            (maxWidth - (spacing * (columns - 1))) / columns.toDouble();

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children)
              SizedBox(
                width: itemWidth,
                child: child,
              ),
          ],
        );
      },
    );
  }

  Widget _buildDateField({
    required String label,
    required IconData icon,
    required DateTime? value,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          prefixIcon: Icon(icon),
        ),
        child: Text(
          value != null
              ? DateFormat('dd/MM/yyyy').format(value)
              : 'Seleccionar fecha',
          style: TextStyle(
            color: value != null ? null : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _buildBrandField() {
    if (_loadingBrands) {
      return _buildReferenceFieldLoading(
        key: const ValueKey('bike-brand-field-loading'),
        label: 'Cargando marcas…',
        semanticsLabel: 'Cargando marcas de bicicleta',
        icon: Icons.branding_watermark_outlined,
      );
    }

    return Autocomplete<BikeBrand>(
      key: _brandFieldKey,
      initialValue: TextEditingValue(text: _selectedBrand?.name ?? ''),
      optionsBuilder: (TextEditingValue textEditingValue) {
        final search = RowSearch(textEditingValue.text);
        if (search.isEmpty) return const Iterable<BikeBrand>.empty();
        return _brands.where((option) => search.matches([option.name]));
      },
      displayStringForOption: (BikeBrand option) => option.name,
      onSelected: (BikeBrand selection) async {
        setState(() {
          _intake.edited(PhotoField.brand);
          _intake.edited(PhotoField.model);
          _typedModel = '';
          _selectedBrand = selection;
          _selectedModel = null;
          _models = [];
          _modelFieldKey = UniqueKey();
          _suggestType();
        });
        if (selection.id != null) {
          try {
            await _loadModels(
              selection.id!,
              propagateErrors: true,
            );
          } catch (e) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'No se pudieron cargar los modelos. Revisa la conexión e intenta seleccionar la marca nuevamente. ${errorSentence(e)}',
                ),
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
            );
          }
        }
      },
      fieldViewBuilder: (
        BuildContext context,
        TextEditingController fieldTextEditingController,
        FocusNode fieldFocusNode,
        VoidCallback onFieldSubmitted,
      ) {
        return TextFormField(
          controller: fieldTextEditingController,
          focusNode: fieldFocusNode,
          decoration: InputDecoration(
            labelText: 'Marca *',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.branding_watermark_outlined),
            suffixIcon: IconButton(
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'Agregar nueva marca',
              onPressed: _showQuickAddBrandDialog,
            ),
          ),
          validator: (value) {
            if (_selectedBrand == null) {
              return 'Elegir una marca de la lista';
            }
            if (value == null || value.isEmpty) {
              return 'La marca es requerida';
            }
            if (value != _selectedBrand!.name) {
              return 'Elegir una marca de la lista';
            }
            return null;
          },
          onChanged: (text) {
            _typedBrand = text;
            _intake.edited(PhotoField.brand);
            if (_selectedBrand != null && text != _selectedBrand!.name) {
              _typedModel = '';
              setState(() {
                _selectedBrand = null;
                _selectedModel = null;
                _models = [];
                _modelFieldKey = UniqueKey();
              });
            }
          },
        );
      },
    );
  }

  Widget _buildModelField() {
    if (_loadingModels) {
      return _buildReferenceFieldLoading(
        key: const ValueKey('bike-model-field-loading'),
        label: 'Cargando modelos…',
        semanticsLabel: 'Cargando modelos de bicicleta',
        icon: Icons.directions_bike_outlined,
      );
    }

    return Autocomplete<BikeModel>(
      key: _modelFieldKey,
      initialValue: TextEditingValue(text: _selectedModel?.name ?? ''),
      optionsBuilder: (TextEditingValue textEditingValue) {
        final search = RowSearch(textEditingValue.text);
        if (search.isEmpty) return const Iterable<BikeModel>.empty();
        return _models.where((option) => search.matches([option.name]));
      },
      displayStringForOption: (BikeModel option) => option.name,
      onSelected: (BikeModel selection) {
        setState(() {
          _intake.edited(PhotoField.model);
          _selectedModel = selection;
          _suggestType();
        });
      },
      fieldViewBuilder: (
        BuildContext context,
        TextEditingController fieldTextEditingController,
        FocusNode fieldFocusNode,
        VoidCallback onFieldSubmitted,
      ) {
        return TextFormField(
          controller: fieldTextEditingController,
          focusNode: fieldFocusNode,
          enabled: _selectedBrand != null,
          decoration: InputDecoration(
            labelText: 'Modelo *',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.directions_bike_outlined),
            suffixIcon: _selectedBrand?.id != null
                ? IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    tooltip: 'Agregar nuevo modelo',
                    onPressed: _showQuickAddModelDialog,
                  )
                : null,
          ),
          validator: (value) {
            if (_selectedBrand == null) return null;
            if (_selectedModel == null) {
              return 'Falta el modelo';
            }
            if (value == null || value.isEmpty) {
              return 'El modelo es requerido';
            }
            if (value != _selectedModel!.name) {
              return 'Elegir un modelo de la lista';
            }
            return null;
          },
          onChanged: (text) {
            _typedModel = text;
            _intake.edited(PhotoField.model);
            if (_selectedBrand != null && _selectedBrand!.id == null) {
              setState(() {
                _selectedModel = text.trim().isEmpty
                    ? null
                    : BikeModel(
                        tenantId: _selectedBrand!.tenantId,
                        brandId: '',
                        name: text);
                _suggestType();
              });
              return;
            }
            if (_selectedModel != null && text != _selectedModel!.name) {
              setState(() {
                _selectedModel = null;
              });
            }
          },
        );
      },
    );
  }

  Widget _buildReferenceFieldLoading({
    required Key key,
    required String label,
    required String semanticsLabel,
    required IconData icon,
  }) {
    final theme = Theme.of(context);

    return Semantics(
      key: key,
      container: true,
      liveRegion: true,
      label: semanticsLabel,
      child: ExcludeSemantics(
        child: SizedBox(
          height: 56,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 56,
                  child: Icon(
                    icon,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14),
                  child: SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFieldGroupHeader(String title) {
    final isPhone = ResponsiveViewport.widthOf(context) <
        ResponsiveViewport.phoneMaxExclusive;

    return Padding(
      padding: EdgeInsets.only(
        top: isPhone ? 22 : 32,
        bottom: isPhone ? 12 : 20,
      ),
      child: Text(
        title,
        style: (isPhone
                ? Theme.of(context).textTheme.titleSmall
                : Theme.of(context).textTheme.titleMedium)
            ?.copyWith(
          color: Theme.of(context).colorScheme.onSurface,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _buildTechnicalKernelGroup({
    required String title,
    required IconData icon,
    required List<Widget> fields,
    double minItemWidth = 220,
  }) {
    final theme = Theme.of(context);
    final isPhone = ResponsiveViewport.widthOf(context) <
        ResponsiveViewport.phoneMaxExclusive;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isPhone ? 14 : 18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(isPhone ? 14 : 18),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildAdaptiveFields(fields, minItemWidth: minItemWidth),
        ],
      ),
    );
  }

  Widget _buildFrameSizeField() {
    return Autocomplete<String>(
      initialValue: TextEditingValue(text: _frameSizeController.text),
      optionsBuilder: (TextEditingValue textEditingValue) {
        if (textEditingValue.text.isEmpty) {
          return kBikeFrameSizeOptions;
        }
        final search = RowSearch(textEditingValue.text);
        return kBikeFrameSizeOptions
            .where((option) => search.matches([option]));
      },
      onSelected: (String selection) {
        _frameSizeController.text = selection;
      },
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        if (controller.text != _frameSizeController.text) {
          controller.text = _frameSizeController.text;
        }
        return TextFormField(
          controller: controller,
          focusNode: focusNode,
          decoration: const InputDecoration(
            labelText: 'Talla del cuadro',
            hintText: 'M, L, 54 cm...',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.straighten_outlined),
          ),
          onChanged: (val) => _frameSizeController.text = val,
        );
      },
    );
  }

  Widget _buildWheelSizeField() {
    final currentValue = _wheelSizeController.text.trim();
    final resolvedOptions = {
      ...kBikeWheelSizeOptions,
      if (currentValue.isNotEmpty) currentValue,
    }.toList();

    return _buildStringValueDropdown(
      value: currentValue.isEmpty ? null : currentValue,
      label: 'Aro',
      icon: Icons.tire_repair_outlined,
      options: resolvedOptions,
      originKeys: const ['wheelSize'],
      onChanged: (value) {
        setState(() {
          _intake.edited(PhotoField.wheel);
          _wheelSizeController.text = value ?? '';
          _markBaseFactEdited(
            'wheelSize',
            hasValue: (value ?? '').trim().isNotEmpty,
          );
          _suggestType();
        });
      },
    );
  }

  Widget _buildIdentitySection({required bool compact}) {
    final camera = BikeCameraSwitch.instance.on;
    final folded = _fieldsFolded(compact);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (camera && compact) ...[
          _intakeCard(),
          if (folded)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('bike-form-show-fields'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 52)),
                onPressed: () => setState(() => _showFields = true),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Editar datos'),
              ),
            )
          else
            const SizedBox(height: 12),
        ],
        if (!folded) ..._identityFields(compact: compact),
      ],
    );
  }

  /// Los campos se guardan sólo si la foto ya dijo qué bici es, o lo está
  /// leyendo: sin marca o modelo hay que escribirlos.
  bool _fieldsFolded(bool compact) =>
      compact &&
      !_showFields &&
      BikeCameraSwitch.instance.on &&
      _intake.photo != null &&
      (_intake.working || _knowsBike);

  bool get _knowsBike => _selectedBrand != null && _selectedModel != null;

  List<Widget> _identityFields({required bool compact}) => [
        _buildFieldGroupHeader('Ficha Principal'),
        _buildAdaptiveFields(
          [
            _buildBrandField(),
            _buildModelField(),
            TextFormField(
              controller: _yearController,
              onChanged: (_) => setState(() {
                _intake.edited(PhotoField.years);
                _technicalSources.remove('year');
                _technicalConfirmed.remove('year');
              }),
              decoration: const InputDecoration(
                labelText: 'Año',
                hintText: '2024',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.calendar_today_outlined),
              ),
              keyboardType: TextInputType.number,
              validator: _yearValidationMessage,
            ),
          ],
          minItemWidth: 220,
        ),
        BikeModelVersions(
            link: _modelLink,
            enabled: !_isSaving && !_aggregateLoadBlocksEditing),
        _buildFieldGroupHeader('Características Básicas'),
        _buildAdaptiveFields(
          [
            if (compact) _buildBikeTypePreviewDropdown(),
            _buildFrameSizeField(),
            _buildWheelSizeField(),
            BikeColorField(
              value: _color,
              onChanged: (color) => setState(() {
                _intake.edited(PhotoField.color);
                _color = color;
              }),
              icon: Icons.palette_outlined,
              decoration: const InputDecoration(
                labelText: 'Color',
                border: OutlineInputBorder(),
              ),
            ),
          ],
          minItemWidth: 220,
        ),
        _buildFieldGroupHeader('Registro y Garantía'),
        _buildAdaptiveFields(
          [
            TextFormField(
              controller: _serialNumberController,
              decoration: const InputDecoration(
                labelText: 'Número de serie',
                hintText: 'ABC-12345',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.qr_code_2_outlined),
              ),
            ),
            _buildDateField(
              label: 'Fecha de compra',
              icon: Icons.shopping_cart_outlined,
              value: _purchaseDate,
              onTap: () => _selectDate(context, true),
            ),
            _buildDateField(
              label: 'Garantía hasta',
              icon: Icons.verified_user_outlined,
              value: _warrantyUntil,
              onTap: () => _selectDate(context, false),
            ),
          ],
          minItemWidth: 220,
        ),
      ];

  Bike _buildTechnicalPreviewBike() {
    final year = int.tryParse(_yearController.text.trim());
    final frontSpacing = _parseNullableWholeNumberText(
      _frontHubSpacingController.text,
    );
    final rearSpacing = _parseNullableWholeNumberText(
      _rearHubSpacingController.text,
    );
    final frontSpokes = _parseNullableIntText(_frontSpokeHolesController.text);
    final rearSpokes = _parseNullableIntText(_rearSpokeHolesController.text);
    final resolvedSpokeCount =
        frontSpokes != null && rearSpokes != null && frontSpokes == rearSpokes
            ? frontSpokes
            : widget.bike?.spokeCount;

    return Bike(
      id: widget.bike?.id,
      tenantId: widget.bike?.tenantId ?? '',
      customerId: widget.customerId,
      brandId: _selectedBrand?.id ?? widget.bike?.brandId,
      modelId: _selectedModel?.id ?? widget.bike?.modelId,
      brand: _selectedBrand?.name ?? widget.bike?.brand,
      model: _selectedModel?.name ?? widget.bike?.model,
      year: year ?? widget.bike?.year,
      serialNumber: _serialNumberController.text.trim().isEmpty
          ? widget.bike?.serialNumber
          : _serialNumberController.text.trim(),
      color:
          _color?.trim().isEmpty ?? true ? widget.bike?.color : _color!.trim(),
      frameSize: _frameSizeController.text.trim().isEmpty
          ? widget.bike?.frameSize
          : _frameSizeController.text.trim(),
      wheelSize: _wheelSizeController.text.trim().isEmpty
          ? widget.bike?.wheelSize
          : _wheelSizeController.text.trim(),
      bikeType: _selectedType,
      frontHubSpacingMm:
          frontSpacing?.toDouble() ?? widget.bike?.frontHubSpacingMm,
      rearHubSpacingMm:
          rearSpacing?.toDouble() ?? widget.bike?.rearHubSpacingMm,
      spokeCount: resolvedSpokeCount,
      imageUrl: widget.bike?.imageUrl,
      imageUrls: widget.bike?.imageUrls ?? const [],
    );
  }

  BikeSystemOverallStatus _statusFromCompleteness({
    required int knownCount,
    required int totalCount,
  }) {
    if (knownCount <= 0) {
      return BikeSystemOverallStatus.critical;
    }
    if (knownCount < totalCount) {
      return BikeSystemOverallStatus.attention;
    }
    return BikeSystemOverallStatus.ok;
  }

  BikeSystemOverallStatus _technicalBrakeSystemStatus({
    required bool isFront,
  }) {
    final brakeTypeKnown = _brakeType != null && _brakeType!.isNotEmpty;
    final rimFamilyResolved = _brakeType != 'rim' ||
        (_rimBrakeFamily != null &&
            _rimBrakeFamily!.isNotEmpty &&
            _rimBrakeFamily != 'unknown');
    final rotorResolved = !_isDiscBrakeType(_brakeType) ||
        (isFront ? _frontRotorSizeMm != null : _rearRotorSizeMm != null);
    final fluidResolved = _brakeType != 'hydraulic_disc' ||
        (isFront ? _frontBrakeFluidType : _rearBrakeFluidType) != null;

    final knownCount = [
      brakeTypeKnown,
      rimFamilyResolved,
      rotorResolved,
      fluidResolved,
    ].where((value) => value).length;

    return _statusFromCompleteness(knownCount: knownCount, totalCount: 4);
  }

  BikeSystemOverallStatus _technicalSystemStatus(String systemKey) {
    switch (systemKey) {
      case 'cockpit':
        return BikeSystemOverallStatus.unknown;
      case 'suspension':
        return _statusFromCompleteness(
          knownCount:
              (_suspensionLayout != null && _suspensionLayout!.isNotEmpty)
                  ? 1
                  : 0,
          totalCount: 1,
        );
      case 'front_brake':
        return _technicalBrakeSystemStatus(isFront: true);
      case 'rear_brake':
        return _technicalBrakeSystemStatus(isFront: false);
      case 'front_wheel':
        final knownCount = [
          _wheelSizeController.text.trim().isNotEmpty,
          _isKnownAxleInterface(_frontAxleInterface),
          _parseNullableWholeNumberText(_frontHubSpacingController.text) !=
              null,
          _parseNullableIntText(_frontSpokeHolesController.text) != null,
          _valveType != null && _valveType!.isNotEmpty,
        ].where((value) => value).length;
        return _statusFromCompleteness(knownCount: knownCount, totalCount: 5);
      case 'drivetrain':
        final knownCount = [
          _effectiveDrivetrainConfig != null &&
              _effectiveDrivetrainConfig!.isNotEmpty,
          _effectiveDrivetrainSpeeds != null,
          _freehubType != null && _freehubType!.isNotEmpty,
        ].where((value) => value).length;
        return _statusFromCompleteness(knownCount: knownCount, totalCount: 3);
      case 'bottom_bracket':
        final knownCount = [
          _bottomBracketFamily != null && _bottomBracketFamily!.isNotEmpty,
          !_showBottomBracketShellWidthField ||
              (_bbShellWidthValue != null && _bbShellWidthValue!.isNotEmpty),
          !_showBottomBracketShellDiameterField ||
              (_bbShellDiameterValue != null &&
                  _bbShellDiameterValue!.isNotEmpty),
          !_showBottomBracketSpindleInterfaceField ||
              (_spindleInterface != null && _spindleInterface!.isNotEmpty),
        ].where((value) => value).length;
        final totalCount = 1 +
            (_showBottomBracketShellWidthField ? 1 : 0) +
            (_showBottomBracketShellDiameterField ? 1 : 0) +
            (_showBottomBracketSpindleInterfaceField ? 1 : 0);
        return _statusFromCompleteness(
          knownCount: knownCount,
          totalCount: totalCount,
        );
      case 'rear_wheel':
        final knownCount = [
          _wheelSizeController.text.trim().isNotEmpty,
          _isKnownAxleInterface(_rearAxleInterface),
          _parseNullableWholeNumberText(_rearHubSpacingController.text) != null,
          _parseNullableIntText(_rearSpokeHolesController.text) != null,
          _valveType != null && _valveType!.isNotEmpty,
        ].where((value) => value).length;
        return _statusFromCompleteness(knownCount: knownCount, totalCount: 5);
      case 'wheels':
        final knownCount = [
          _wheelSizeController.text.trim().isNotEmpty,
          _parseNullableWholeNumberText(_frontHubSpacingController.text) !=
              null,
          _parseNullableWholeNumberText(_rearHubSpacingController.text) != null,
          _parseNullableIntText(_frontSpokeHolesController.text) != null,
          _parseNullableIntText(_rearSpokeHolesController.text) != null,
          _valveType != null && _valveType!.isNotEmpty,
        ].where((value) => value).length;
        return _statusFromCompleteness(knownCount: knownCount, totalCount: 6);
      default:
        return BikeSystemOverallStatus.unknown;
    }
  }

  String _activeTechnicalSystemKey() {
    final selected = _selectedTechnicalSystemKey;
    if (selected != null && selected.isNotEmpty) {
      return selected;
    }

    const preferredOrder = <String>[
      'suspension',
      'front_brake',
      'front_wheel',
      'drivetrain',
      'bottom_bracket',
      'rear_wheel',
      'rear_brake',
      'cockpit',
    ];

    for (final key in preferredOrder) {
      if (_technicalSystemStatus(key) != BikeSystemOverallStatus.ok) {
        return key;
      }
    }

    return 'drivetrain';
  }

  Widget _buildTechnicalSchemaNavigator(
    ThemeData theme, {
    required String activeSystemKey,
    bool fitControllerToAvailableHeight = false,
  }) {
    final previewBike = _buildTechnicalPreviewBike();
    final activeSpec = bikeSystemControllerSpecFor(activeSystemKey);
    final summaryParts = <String>[
      _selectedType.displayName,
      if (_wheelSizeController.text.trim().isNotEmpty)
        'Aro ${_wheelSizeController.text.trim()}',
      if (_brakeType != null && _brakeType!.isNotEmpty)
        'Freno ${_formatBrakeSystemDetail(_brakeType, _rimBrakeFamily)}',
      if (activeSpec != null) activeSpec.label,
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Mapa técnico',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          BikeTechnicalNavigatorController(
            fitControllerToAvailableHeight: fitControllerToAvailableHeight,
            child: BikeSystemController(
              bike: previewBike,
              entries: kBikeSystemControllerSpecs
                  .map(
                    (spec) => BikeSystemControllerEntry(
                      spec: spec,
                      status: _technicalSystemStatus(spec.systemKey),
                    ),
                  )
                  .toList(growable: false),
              selectedSystemKey: activeSystemKey,
              onSystemSelected: (systemKey) {
                setState(() {
                  _selectedTechnicalSystemKey = systemKey;
                });
              },
              idleHintText: 'Elegir sistema',
              selectedHintText: 'Elegir sistema',
            ),
          ),
          const SizedBox(height: 12),
          Text(
            summaryParts.join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTechnicalPlaceholderCard(
    ThemeData theme, {
    required String title,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.18),
        ),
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
          const SizedBox(height: 8),
          Text(
            'Sin campos en la ficha',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  String _formatBrakeSystemDetail(String? brakeType, String? rimBrakeFamily) {
    if (brakeType == null || brakeType.isEmpty) {
      return 'sin confirmar';
    }

    if (brakeType == 'rim') {
      final rimLabel = rimBrakeFamily == null || rimBrakeFamily.isEmpty
          ? null
          : kRimBrakeFamilyOptions[rimBrakeFamily] ?? rimBrakeFamily;
      if (rimLabel != null && rimLabel.isNotEmpty) {
        return 'de llanta ($rimLabel)';
      }
    }

    return kBikeProfileBrakeTypeOptions[brakeType] ?? brakeType;
  }

  String _bikePreviewTitle(bool isEditing) {
    final identityParts = <String>[
      if (_selectedBrand?.name.isNotEmpty == true) _selectedBrand!.name,
      if (_selectedModel?.name.isNotEmpty == true) _selectedModel!.name,
    ];

    if (identityParts.isNotEmpty) {
      return identityParts.join(' ');
    }

    return isEditing ? 'Editar bicicleta' : 'Nueva bicicleta';
  }

  List<Bike> _bikePickerOptions() {
    final unique = <String, Bike>{};
    final currentBike = widget.bike;
    if (currentBike?.id != null && currentBike!.id!.isNotEmpty) {
      unique[currentBike.id!] = currentBike;
    }

    for (final bike in widget.bikePickerOptions) {
      final id = bike.id;
      if (id == null || id.isEmpty) continue;
      unique[id] = bike;
    }

    final options = unique.values.toList()
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
    if (currentBike?.id != null && currentBike!.id!.isNotEmpty) {
      final currentIndex =
          options.indexWhere((bike) => bike.id == currentBike.id);
      if (currentIndex > 0) {
        final current = options.removeAt(currentIndex);
        options.insert(0, current);
      }
    }
    return options;
  }

  String _bikePickerSubtitle(Bike bike) {
    final details = <String>[];
    if (bike.serialNumber != null && bike.serialNumber!.trim().isNotEmpty) {
      details.add('Serie ${bike.serialNumber!.trim()}');
    }
    if (bikeColorLabel(bike.color) case final color?) details.add(color);
    if (bike.year != null) {
      details.add(bike.year.toString());
    }
    return details.join(' · ');
  }

  Future<void> _handleBikePickerChanged(String? bikeId) async {
    final onBikePickerSelected = widget.onBikePickerSelected;
    final currentBikeId = widget.bike?.id;
    if (bikeId == null ||
        bikeId.isEmpty ||
        bikeId == currentBikeId ||
        onBikePickerSelected == null) {
      return;
    }

    Bike? selectedBike;
    for (final bike in _bikePickerOptions()) {
      if (bike.id == bikeId) {
        selectedBike = bike;
        break;
      }
    }
    if (selectedBike == null) return;
    final confirmedBike = selectedBike;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Deseas cambiar la bicicleta para este trabajo?'),
        content: Text(
          'El trabajo quedará vinculado a ${confirmedBike.displayName}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Cambiar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isChangingJobBike = true);
    try {
      final changed = await onBikePickerSelected(confirmedBike);
      if (!mounted) return;
      if (changed) {
        Navigator.of(context).pop(confirmedBike);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error al cambiar bicicleta: ${errorWords(e)}'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isChangingJobBike = false);
      }
    }
  }

  Widget _buildBikePreviewTitleControl(
    ThemeData theme, {
    required bool isEditing,
    bool compact = false,
  }) {
    final pickerOptions = _bikePickerOptions();
    final canPickBike = widget.onBikePickerSelected != null &&
        widget.bike?.id != null &&
        pickerOptions.length > 1;

    final titleStyle =
        (compact ? theme.textTheme.titleLarge : theme.textTheme.headlineSmall)
            ?.copyWith(
      fontWeight: FontWeight.w800,
      letterSpacing: 0,
      height: compact ? 1.1 : 1.05,
    );

    if (!canPickBike) {
      return Text(
        _bikePreviewTitle(isEditing),
        style: titleStyle,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }

    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: widget.bike!.id,
        isExpanded: true,
        borderRadius: BorderRadius.circular(12),
        icon: _isChangingJobBike
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                Icons.keyboard_arrow_down_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
        selectedItemBuilder: (context) => pickerOptions
            .map(
              (bike) => Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  bike.displayName,
                  style: titleStyle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
            .toList(),
        items: pickerOptions.map((bike) {
          final subtitle = _bikePickerSubtitle(bike);
          return DropdownMenuItem<String>(
            value: bike.id,
            child: Row(
              children: [
                const Icon(Icons.pedal_bike, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        bike.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
        }).toList(),
        onChanged: _isChangingJobBike ? null : _handleBikePickerChanged,
      ),
    );
  }

  String? _bikePreviewSubtitle({required bool showTechnicalControls}) {
    if (showTechnicalControls) return null;

    if (_newImages.isNotEmpty || _imageUrls.isNotEmpty) {
      return 'Foto de la bici';
    }
    if (_modelLink.model?.imageUrl?.isNotEmpty == true) {
      return 'Imagen referencial';
    }

    return null;
  }

  Uint8List? _resolvedPreviewImageBytes() {
    if (_newImages.isEmpty) {
      return null;
    }
    return _newImages.first.bytes;
  }

  String? _resolvedPreviewImageUrl() {
    if (_imageUrls.isNotEmpty) {
      return _imageUrls.first;
    }
    return _modelLink.model?.imageUrl;
  }

  Widget _buildBikeTypePreviewDropdown() {
    return DropdownButtonFormField<BikeType>(
      // El modelo del catálogo puede cambiar el tipo después de abrir.
      key: ValueKey<String>('bike-type-dropdown:${_selectedType.name}'),
      initialValue: _typeProvided ? _selectedType : null,
      hint: const Text('Sin definir'),
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Tipo de bicicleta',
        border: const OutlineInputBorder(),
        prefixIcon: const Icon(Icons.category_outlined),
        helperText: _technicalOriginCaption(const ['bikeType']),
        helperMaxLines: 2,
      ),
      items: BikeType.values.map((type) {
        return DropdownMenuItem(
          value: type,
          child: Text(
            type.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      }).toList(),
      onChanged: (value) {
        if (value != null) {
          _handleBikeTypeChanged(value);
        }
      },
    );
  }

  /// En el computador, la foto del ingreso va donde se espera ver la bici. Si la
  /// ficha ya tiene imagen, se ve la suya y la foto se pide debajo.
  Widget _previewSurface(ThemeData theme) {
    final hasImage = _resolvedPreviewImageBytes() != null ||
        (_resolvedPreviewImageUrl()?.isNotEmpty ?? false);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!BikeCameraSwitch.instance.on ||
              hasImage && _intake.photo == null)
            _buildStaticBikePreviewSurface(theme),
          if (BikeCameraSwitch.instance.on) ...[
            if (hasImage && _intake.photo == null) const SizedBox(height: 12),
            _intakeCard(roomy: !hasImage, beside: true),
          ],
        ],
      ),
    );
  }

  Widget _buildStaticBikePreviewSurface(ThemeData theme) {
    final previewImageBytes = _resolvedPreviewImageBytes();
    final previewImageUrl = _resolvedPreviewImageUrl();

    Widget buildEmptyState() {
      return Semantics(
        key: const ValueKey('bike-preview-empty-state'),
        container: true,
        label: 'La bicicleta todavía no tiene una foto',
        child: ExcludeSemantics(
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(
              minHeight: 148,
              maxHeight: 176,
            ),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.add_a_photo_outlined,
                  size: 30,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 10),
                Text(
                  'Sin foto por ahora',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Foto opcional · Vista lateral',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (previewImageBytes == null &&
        (previewImageUrl == null || previewImageUrl.isEmpty)) {
      return buildEmptyState();
    }

    return Container(
      key: const ValueKey('bike-preview-media'),
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 360),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: AspectRatio(
        aspectRatio: 3 / 2,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ColoredBox(
            color: theme.colorScheme.surfaceContainerLowest,
            child: previewImageBytes != null
                ? Image.memory(
                    previewImageBytes,
                    fit: BoxFit.contain,
                  )
                : Image.network(
                    previewImageUrl!,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) =>
                        buildEmptyState(),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildBikePreviewPane(
    ThemeData theme, {
    required bool isEditing,
    required bool showTechnicalControls,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border(
          right: BorderSide(
            color: theme.dividerColor.withValues(alpha: 0.15),
          ),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildBikePreviewTitleControl(
            theme,
            isEditing: isEditing,
          ),
          if (_bikePreviewSubtitle(showTechnicalControls: showTechnicalControls)
              case final subtitle?) ...[
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 18),
          _buildBikeTypePreviewDropdown(),
          const SizedBox(height: 18),
          if (showTechnicalControls)
            Expanded(
              child: _buildTechnicalSchemaNavigator(
                theme,
                activeSystemKey: _activeTechnicalSystemKey(),
                fitControllerToAvailableHeight: true,
              ),
            )
          else
            Expanded(child: _previewSurface(theme)),
        ],
      ),
    );
  }

  Future<void> _showCompactTechnicalSystemPicker() async {
    final selectedKey = _activeTechnicalSystemKey();

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final sheetTheme = Theme.of(sheetContext);

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.82,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  'Sistema de la bicicleta',
                  style: sheetTheme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: kBikeSystemControllerSpecs.length,
                  separatorBuilder: (context, index) => Divider(
                    height: 1,
                    indent: 20,
                    endIndent: 20,
                    color: sheetTheme.colorScheme.outlineVariant
                        .withValues(alpha: 0.42),
                  ),
                  itemBuilder: (context, index) {
                    final spec = kBikeSystemControllerSpecs[index];
                    final isSelected = spec.systemKey == selectedKey;

                    return Semantics(
                      key: ValueKey(
                        'bike-technical-system-option-${spec.systemKey}',
                      ),
                      button: true,
                      selected: isSelected,
                      label: spec.label,
                      child: InkWell(
                        onTap: () {
                          setState(() {
                            _selectedTechnicalSystemKey = spec.systemKey;
                          });
                          Navigator.of(sheetContext).pop();
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 64),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 40,
                                  height: 48,
                                  child: Icon(
                                    spec.icon,
                                    color: isSelected
                                        ? sheetTheme.colorScheme.primary
                                        : sheetTheme
                                            .colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        spec.label,
                                        style: sheetTheme.textTheme.bodyLarge
                                            ?.copyWith(
                                          fontWeight: isSelected
                                              ? FontWeight.w700
                                              : FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        spec.diagnosisSubtitle,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: sheetTheme.textTheme.bodySmall
                                            ?.copyWith(
                                          color: sheetTheme
                                              .colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 32,
                                  child: isSelected
                                      ? Icon(
                                          Icons.check_rounded,
                                          color: sheetTheme.colorScheme.primary,
                                        )
                                      : const Icon(
                                          Icons.chevron_right_rounded,
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCompactTechnicalSystemSelector(ThemeData theme) {
    final activeSpec =
        bikeSystemControllerSpecFor(_activeTechnicalSystemKey()) ??
            kBikeSystemControllerSpecs.first;

    return Semantics(
      key: const ValueKey('bike-technical-system-picker'),
      button: true,
      label: 'Sistema técnico: ${activeSpec.label}',
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _showCompactTechnicalSystemPicker,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    height: 48,
                    child: Icon(
                      activeSpec.icon,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sistema',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          activeSpec.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactTechnicalMapDisclosure(
    ThemeData theme, {
    required String activeSystemKey,
  }) {
    return Column(
      children: [
        Semantics(
          key: const ValueKey('bike-technical-map-disclosure'),
          button: true,
          expanded: _showCompactTechnicalMap,
          label: _showCompactTechnicalMap
              ? 'Ocultar mapa técnico'
              : 'Ver mapa técnico',
          child: Material(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                setState(() {
                  _showCompactTechnicalMap = !_showCompactTechnicalMap;
                });
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.account_tree_outlined,
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _showCompactTechnicalMap
                              ? 'Ocultar mapa técnico'
                              : 'Ver mapa técnico',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(
                        _showCompactTechnicalMap
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_showCompactTechnicalMap) ...[
          const SizedBox(height: 12),
          _buildTechnicalSchemaNavigator(
            theme,
            activeSystemKey: activeSystemKey,
          ),
        ],
      ],
    );
  }

  Widget _buildTechnicalSection({bool showInlineNavigator = true}) {
    final theme = Theme.of(context);
    final suspensionField = _buildCodeDropdown(
      value: _suspensionLayout,
      label: 'Suspensión',
      options: _suspensionLayoutOptionsForBikeType(_selectedType),
      icon: Icons.timeline_outlined,
      originKeys: const ['suspensionLayout'],
      onChanged: (value) {
        setState(() {
          _suspensionLayout = value;
          _markTechnicalFieldManual('suspensionLayout');
        });
      },
    );

    final brakeTypeField = _buildCodeDropdown(
      value: _brakeType,
      label: 'Tipo de freno',
      options: kBikeProfileBrakeTypeOptions,
      icon: Icons.disc_full,
      originKeys: const ['brakeType'],
      onChanged: _handleBrakeTypeChanged,
    );

    final rimBrakeFamilyField = _buildCodeDropdown(
      value: _rimBrakeFamily,
      label: 'Familia freno de llanta',
      options: kRimBrakeFamilyOptions,
      icon: Icons.settings_input_component_outlined,
      originKeys: const ['rimBrakeFamily'],
      onChanged: (value) {
        setState(() {
          _rimBrakeFamily = value;
          _markTechnicalFieldManual('rimBrakeFamily');
        });
      },
    );

    final frontRotorField = _buildIntDropdown(
      value: _frontRotorSizeMm,
      label: 'Disco delantero',
      icon: Icons.radio_button_checked,
      unit: 'mm',
      originKeys: const ['frontRotorSizeMm'],
      options: _resolvedRotorSizeOptions(_frontRotorSizeMm),
      onChanged: (value) {
        setState(() {
          _frontRotorSizeMm = value;
          _markTechnicalFieldManual('frontRotorSizeMm');
        });
      },
    );

    final rearRotorField = _buildIntDropdown(
      value: _rearRotorSizeMm,
      label: 'Disco trasero',
      icon: Icons.radio_button_checked,
      unit: 'mm',
      originKeys: const ['rearRotorSizeMm'],
      options: _resolvedRotorSizeOptions(_rearRotorSizeMm),
      onChanged: (value) {
        setState(() {
          _rearRotorSizeMm = value;
          _markTechnicalFieldManual('rearRotorSizeMm');
        });
      },
    );

    final frontChainringField = _buildIntDropdown(
      value: _frontChainringCount,
      label: 'Platos delanteros',
      icon: Icons.tune_outlined,
      originKeys: const ['drivetrainConfig', 'drivetrainSpeeds'],
      options: kBikeFrontChainringCountOptions,
      onChanged: _handleFrontChainringCountChanged,
    );

    final rearCogField = _buildIntDropdown(
      value: _rearCogCount,
      label: 'Piñones traseros',
      icon: Icons.linear_scale_outlined,
      originKeys: const ['drivetrainConfig', 'drivetrainSpeeds'],
      options: kBikeRearCogCountOptions,
      onChanged: _handleRearCogCountChanged,
    );

    final drivetrainSpeedsField = _buildDerivedTechnicalField(
      label: 'Velocidades totales',
      icon: Icons.speed_outlined,
      value: _effectiveDrivetrainSpeeds != null
          ? '${_effectiveDrivetrainSpeeds}v'
          : 'Pendiente',
      supportingText: _currentDrivetrainBreakdown != null
          ? 'Resultado de $_frontChainringCount × $_rearCogCount.'
          : (_legacyDrivetrainSpeeds != null
              ? 'Valor heredado. Confirma ambos selectores para recalcularlo.'
              : 'Se calcula automáticamente desde el desglose delantero y trasero.'),
    );

    final drivetrainConfigField = _buildDerivedTechnicalField(
      label: 'Configuración',
      icon: Icons.settings_input_component_outlined,
      value: _effectiveDrivetrainConfig ?? 'Pendiente',
      supportingText: _currentDrivetrainBreakdown != null
          ? 'Se genera automáticamente desde platos x piñones.'
          : (_legacyDrivetrainConfig != null &&
                  _legacyDrivetrainConfig!.isNotEmpty
              ? 'Valor heredado. Confirma ambos selectores para reemplazarlo.'
              : 'Se calculará cuando confirmes ambos selectores.'),
    );

    final freehubField = _buildCodeDropdown(
      value: _freehubType,
      label: _rearDriverFieldLabel,
      options: kDrivetrainFreehubTypeOptions,
      icon: Icons.hub_outlined,
      originKeys: const ['freehubType'],
      onChanged: (value) {
        setState(() {
          _freehubType = value;
          _markTechnicalFieldManual('freehubType');
        });
      },
    );

    final bottomBracketField = _buildCodeDropdown(
      value: _bottomBracketFamily,
      label: 'Tipo de motor',
      options: kBottomBracketFamilyOptions,
      icon: Icons.settings_input_component_outlined,
      originKeys: const ['bottomBracketFamily'],
      onChanged: (value) {
        setState(() {
          _bottomBracketFamily = canonicalBottomBracketFamilyValue(value);
          _markTechnicalFieldManual('bottomBracketFamily');
          _sanitizeBottomBracketTechnicalState();
        });
      },
    );

    final bottomBracketShellWidthField = _buildCodeDropdown(
      value: _bbShellWidthValue,
      label: 'Ancho de la caja',
      originKeys: const ['bbShellWidthMm'],
      options: _resolvedLabeledOptions(
        bottomBracketShellWidthOptionsForFamily(_bottomBracketFamily),
        _bbShellWidthValue,
      ),
      icon: Icons.straighten_outlined,
      onChanged: (value) {
        setState(() {
          _bbShellWidthValue = value;
          _markTechnicalFieldManual('bbShellWidthMm');
        });
      },
    );

    final bottomBracketShellDiameterField = _buildCodeDropdown(
      value: _bbShellDiameterValue,
      label: 'Diámetro de la caja',
      originKeys: const ['bbShellDiameterMm'],
      options: _resolvedLabeledOptions(
        bottomBracketShellDiameterOptionsForFamily(_bottomBracketFamily),
        _bbShellDiameterValue,
      ),
      icon: Icons.donut_large_outlined,
      onChanged: (value) {
        setState(() {
          _bbShellDiameterValue = value;
          _markTechnicalFieldManual('bbShellDiameterMm');
        });
      },
    );

    final spindleInterfaceField = _buildCodeDropdown(
      value: _spindleInterface,
      label: 'Interfaz del eje',
      originKeys: const ['spindleInterface'],
      options: _resolvedLabeledOptions(
        bottomBracketSpindleInterfaceOptionsForFamily(_bottomBracketFamily),
        _spindleInterface,
      ),
      icon: Icons.settings_ethernet_outlined,
      onChanged: (value) {
        setState(() {
          _spindleInterface =
              canonicalBottomBracketSpindleInterfaceValue(value);
          _markTechnicalFieldManual('spindleInterface');
        });
      },
    );

    final frontHubSpacingField = _buildIntDropdown(
      value: _parseNullableWholeNumberText(_frontHubSpacingController.text),
      label: 'Espaciado maza delantera',
      icon: Icons.swap_horiz_outlined,
      unit: 'mm',
      originKeys: const ['frontHubSpacingMm'],
      options: _resolvedIntOptions(
        kBikeFrontHubSpacingOptions,
        _parseNullableWholeNumberText(_frontHubSpacingController.text),
      ),
      onChanged: (value) {
        setState(() {
          _frontHubSpacingController.text = value?.toString() ?? '';
          _markBaseFactEdited('frontHubSpacingMm', hasValue: value != null);
        });
      },
    );

    final rearHubSpacingField = _buildIntDropdown(
      value: _parseNullableWholeNumberText(_rearHubSpacingController.text),
      label: 'Espaciado maza trasera',
      icon: Icons.swap_horiz_outlined,
      unit: 'mm',
      originKeys: const ['rearHubSpacingMm'],
      options: _resolvedIntOptions(
        kBikeRearHubSpacingOptions,
        _parseNullableWholeNumberText(_rearHubSpacingController.text),
      ),
      onChanged: (value) {
        setState(() {
          _rearHubSpacingController.text = value?.toString() ?? '';
          _markBaseFactEdited('rearHubSpacingMm', hasValue: value != null);
        });
      },
    );

    final frontSpokeHolesField = _buildIntDropdown(
      value: _parseNullableIntText(_frontSpokeHolesController.text),
      label: 'Rayos delanteros',
      icon: Icons.blur_on_outlined,
      originKeys: const ['frontSpokeHoles'],
      options: _resolvedIntOptions(
        kBikeSpokeHoleOptions,
        _parseNullableIntText(_frontSpokeHolesController.text),
      ),
      onChanged: (value) {
        setState(() {
          _frontSpokeHolesController.text = value?.toString() ?? '';
          _markTechnicalFieldManual('frontSpokeHoles');
        });
      },
    );

    final rearSpokeHolesField = _buildIntDropdown(
      value: _parseNullableIntText(_rearSpokeHolesController.text),
      label: 'Rayos traseros',
      icon: Icons.blur_on_outlined,
      originKeys: const ['rearSpokeHoles'],
      options: _resolvedIntOptions(
        kBikeSpokeHoleOptions,
        _parseNullableIntText(_rearSpokeHolesController.text),
      ),
      onChanged: (value) {
        setState(() {
          _rearSpokeHolesController.text = value?.toString() ?? '';
          _markTechnicalFieldManual('rearSpokeHoles');
        });
      },
    );

    // El diámetro real de la llanta: lo que un neumático tiene que calzar.
    // El aro escrito de la bici puede ser varios (26″); éste es uno. En el
    // grupo de cada rueda el título ya la nombra, como en «Aro»; sólo la
    // vista agregada la dice («Diámetro de llanta delanter…» se cortaba en la
    // grilla de dos columnas, 2026-09-28).
    //
    // Se ofrecen las llantas del taller; las otras de la tabla ISO, sólo
    // después de pedir «Otra medida…» (2026-11-25: las 46 a la vista eran
    // «todas las medidas habidas y por haber»).
    Widget wheelBsdField({required bool isFront, bool named = false}) {
      final value = isFront ? _frontWheelBsdMm : _rearWheelBsdMm;
      final showsAll = isFront ? _frontWheelBsdShowsAll : _rearWheelBsdShowsAll;
      return _buildIntDropdown(
        value: value,
        label: !named
            ? 'Llanta (BSD)'
            : isFront
                ? 'Llanta delantera (BSD)'
                : 'Llanta trasera (BSD)',
        icon: Icons.trip_origin,
        originKeys: [isFront ? 'frontWheelBsdMm' : 'rearWheelBsdMm'],
        options: [
          ...wheelBsdChoices(current: value, all: showsAll),
          if (!showsAll) _kOtherWheelBsd,
        ],
        optionLabel: (bsd) =>
            bsd == _kOtherWheelBsd ? 'Otra medida…' : isoWheelBsdLabel(bsd),
        onChanged: (selected) {
          if (selected == _kOtherWheelBsd) {
            // Pedir otra medida no cambia la llanta: la lista crece y el
            // campo vuelve a mostrar lo que tenía (su llave cambia con ella).
            setState(() {
              if (isFront) {
                _frontWheelBsdShowsAll = true;
              } else {
                _rearWheelBsdShowsAll = true;
              }
            });
            return;
          }
          setState(() {
            if (isFront) {
              _frontWheelBsdMm = selected;
            } else {
              _rearWheelBsdMm = selected;
            }
            _markTechnicalFieldManual(
              isFront ? 'frontWheelBsdMm' : 'rearWheelBsdMm',
            );
          });
        },
      );
    }

    final valveTypeField = _buildCodeDropdown(
      value: _valveType,
      label: 'Tipo de válvula',
      originKeys: const ['valveType'],
      options: kBikeValveTypeOptions,
      icon: Icons.radio_button_checked,
      onChanged: (value) {
        setState(() {
          _valveType = value;
          _markTechnicalFieldManual('valveType');
        });
      },
    );

    // Paso F.2: fluido de cada freno y eje de cada rueda, con los códigos del
    // registro que usan los servicios y las fichas del inventario.
    Widget brakeFluidField({required bool isFront}) {
      final value = isFront ? _frontBrakeFluidType : _rearBrakeFluidType;
      return _buildCodeDropdown(
        value: value,
        label: 'Fluido de freno',
        originKeys: [isFront ? 'frontBrakeFluidType' : 'rearBrakeFluidType'],
        options: _resolvedLabeledOptions(kBrakeFluidTypeOptions, value),
        selectedLabels: kBrakeFluidTypeLabels,
        icon: Icons.water_drop_outlined,
        onChanged: (selected) {
          setState(() {
            if (isFront) {
              _frontBrakeFluidType = selected;
            } else {
              _rearBrakeFluidType = selected;
            }
            _markTechnicalFieldManual(
              isFront ? 'frontBrakeFluidType' : 'rearBrakeFluidType',
            );
          });
        },
      );
    }

    Widget axleField({required bool isFront}) {
      final value = isFront ? _frontAxleInterface : _rearAxleInterface;
      return _buildCodeDropdown(
        value: value,
        label: isFront ? 'Eje delantero' : 'Eje trasero',
        originKeys: [isFront ? 'frontAxleInterface' : 'rearAxleInterface'],
        options: _resolvedLabeledOptions(kBikeAxleInterfaceOptions, value),
        icon: Icons.settings_ethernet_outlined,
        onChanged: (selected) {
          setState(() {
            if (isFront) {
              _frontAxleInterface = selected;
            } else {
              _rearAxleInterface = selected;
            }
            _markTechnicalFieldManual(
              isFront ? 'frontAxleInterface' : 'rearAxleInterface',
            );
          });
        },
      );
    }

    // El anclaje del rotor lo pone la maza de esa rueda y el rotor tiene que
    // calzar con él (20260928130000). Se pide con freno de disco; si ya lo
    // dice la ficha (una maza de disco en una bici de llanta), se muestra.
    bool showsRotorMount({required bool isFront}) =>
        _showRotorSizeFields ||
        (isFront ? _frontRotorMount : _rearRotorMount) != null;

    Widget rotorMountField({required bool isFront}) {
      final value = isFront ? _frontRotorMount : _rearRotorMount;
      return _buildCodeDropdown(
        value: value,
        // La tarjeta ya dice la rueda: el rótulo corto cabe sin cortarse.
        label: 'Anclaje del disco',
        originKeys: [isFront ? 'frontRotorMount' : 'rearRotorMount'],
        options: _resolvedLabeledOptions(kBikeRotorMountChoiceOptions, value),
        icon: Icons.settings_outlined,
        onChanged: (selected) {
          setState(() {
            if (isFront) {
              _frontRotorMount = selected;
            } else {
              _rearRotorMount = selected;
            }
            _markTechnicalFieldManual(
              isFront ? 'frontRotorMount' : 'rearRotorMount',
            );
          });
        },
      );
    }

    final activeSystemKey = _activeTechnicalSystemKey();
    final isCompact = ResponsiveViewport.usesCompactShell(context);

    final activeSystemCard = switch (activeSystemKey) {
      'suspension' => _buildTechnicalKernelGroup(
          title: 'Suspensión',
          icon: Icons.timeline_outlined,
          fields: [suspensionField],
          minItemWidth: 260,
        ),
      'front_brake' => _buildTechnicalKernelGroup(
          title: 'Freno delantero',
          icon: Icons.radio_button_checked,
          fields: [
            brakeTypeField,
            if (_showRimBrakeFamilyField) rimBrakeFamilyField,
            if (_showRotorSizeFields) frontRotorField,
            if (_showBrakeFluidField(isFront: true))
              brakeFluidField(isFront: true),
          ],
          minItemWidth: 220,
        ),
      'rear_brake' => _buildTechnicalKernelGroup(
          title: 'Freno trasero',
          icon: Icons.adjust,
          fields: [
            brakeTypeField,
            if (_showRimBrakeFamilyField) rimBrakeFamilyField,
            if (_showRotorSizeFields) rearRotorField,
            if (_showBrakeFluidField(isFront: false))
              brakeFluidField(isFront: false),
          ],
          minItemWidth: 220,
        ),
      'drivetrain' => _buildTechnicalKernelGroup(
          title: 'Transmisión',
          icon: Icons.settings_input_component_outlined,
          fields: [
            frontChainringField,
            rearCogField,
            drivetrainSpeedsField,
            drivetrainConfigField,
            freehubField,
          ],
          minItemWidth: 220,
        ),
      'front_wheel' => _buildTechnicalKernelGroup(
          title: 'Rueda delantera',
          icon: Icons.tire_repair_outlined,
          fields: [
            _buildWheelSizeField(),
            wheelBsdField(isFront: true),
            axleField(isFront: true),
            frontHubSpacingField,
            if (showsRotorMount(isFront: true)) rotorMountField(isFront: true),
            frontSpokeHolesField,
            valveTypeField,
          ],
          minItemWidth: 220,
        ),
      'bottom_bracket' => _buildTechnicalKernelGroup(
          title: 'Motor',
          icon: Icons.hub_outlined,
          fields: [
            bottomBracketField,
            if (_showBottomBracketShellWidthField) bottomBracketShellWidthField,
            if (_showBottomBracketShellDiameterField)
              bottomBracketShellDiameterField,
            if (_showBottomBracketSpindleInterfaceField) spindleInterfaceField,
          ],
          minItemWidth: 220,
        ),
      'rear_wheel' => _buildTechnicalKernelGroup(
          title: 'Rueda trasera',
          icon: Icons.tire_repair_outlined,
          fields: [
            _buildWheelSizeField(),
            wheelBsdField(isFront: false),
            axleField(isFront: false),
            rearHubSpacingField,
            if (showsRotorMount(isFront: false))
              rotorMountField(isFront: false),
            rearSpokeHolesField,
            valveTypeField,
          ],
          minItemWidth: 220,
        ),
      'wheels' => _buildTechnicalKernelGroup(
          title: 'Ruedas',
          icon: Icons.tire_repair_outlined,
          fields: [
            _buildWheelSizeField(),
            wheelBsdField(isFront: true, named: true),
            wheelBsdField(isFront: false, named: true),
            axleField(isFront: true),
            axleField(isFront: false),
            frontHubSpacingField,
            rearHubSpacingField,
            frontSpokeHolesField,
            rearSpokeHolesField,
            valveTypeField,
          ],
          minItemWidth: 220,
        ),
      'cockpit' => _buildTechnicalPlaceholderCard(
          theme,
          title: 'Cockpit / dirección',
        ),
      _ => _buildTechnicalPlaceholderCard(
          theme,
          title: 'Otro sistema',
        ),
    };

    return _buildSectionCard(
      title: 'Ficha técnica',
      icon: Icons.tune,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isCompact) ...[
            _buildCompactTechnicalSystemSelector(theme),
            const SizedBox(height: 16),
            activeSystemCard,
            const SizedBox(height: 12),
            _buildCompactTechnicalMapDisclosure(
              theme,
              activeSystemKey: activeSystemKey,
            ),
          ] else ...[
            if (showInlineNavigator)
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 720) {
                    return Column(
                      children: [
                        _buildTechnicalSchemaNavigator(
                          theme,
                          activeSystemKey: activeSystemKey,
                        ),
                        const SizedBox(height: 16),
                        activeSystemCard,
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 320,
                        child: _buildTechnicalSchemaNavigator(
                          theme,
                          activeSystemKey: activeSystemKey,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(child: activeSystemCard),
                    ],
                  );
                },
              )
            else
              activeSystemCard,
          ],
        ],
      ),
    );
  }

  Widget _buildIntakeSection() {
    return _buildSectionCard(
      title: 'Ingreso inicial',
      icon: Icons.assignment_outlined,
      child: _buildAdaptiveFields(
        [
          _buildCodeDropdown(
            value: _acquisitionCondition,
            label: '¿Fue comprada nueva o usada?',
            options: kBikeIntakeAnswers['acquisitionCondition']!.options,
            icon: Icons.sell_outlined,
            onChanged: (value) => setState(() => _acquisitionCondition = value),
          ),
          _buildCodeDropdown(
            value: _maintenanceHistory,
            label: '¿Se le han hecho mantenciones?',
            options: kBikeIntakeAnswers['declaredMaintenanceHistory']!.options,
            icon: Icons.build_circle_outlined,
            onChanged: (value) => setState(() => _maintenanceHistory = value),
          ),
          _buildCodeDropdown(
            value: _primaryUse,
            label: '¿Para qué la usas principalmente?',
            options: kBikeIntakeAnswers['primaryUse']!.options,
            icon: Icons.route_outlined,
            onChanged: (value) => setState(() => _primaryUse = value),
          ),
          _buildCodeDropdown(
            value: _usageFrequency,
            label: '¿Con qué frecuencia la usas?',
            options: kBikeIntakeAnswers['usageFrequency']!.options,
            icon: Icons.event_repeat_outlined,
            onChanged: (value) => setState(() => _usageFrequency = value),
          ),
          _buildCodeDropdown(
            value: _accidentHistory,
            label: '¿Ha tenido choques fuertes?',
            options: kBikeIntakeAnswers['accidentHistory']!.options,
            icon: Icons.warning_amber_outlined,
            onChanged: (value) => setState(() => _accidentHistory = value),
          ),
          _buildCodeDropdown(
            value: _storageCondition,
            label: '¿Dónde se guarda habitualmente?',
            options: kBikeIntakeAnswers['storageCondition']!.options,
            icon: Icons.home_work_outlined,
            onChanged: (value) => setState(() => _storageCondition = value),
          ),
          _buildCodeDropdown(
            value: _weatherExposure,
            label: '¿Se expone a lluvia o sol?',
            options: kBikeIntakeAnswers['weatherExposure']!.options,
            icon: Icons.cloud_outlined,
            onChanged: (value) => setState(() => _weatherExposure = value),
          ),
          _buildCodeDropdown(
            value: _transportMethod,
            label: '¿Cómo la transportas usualmente?',
            options: kBikeIntakeAnswers['transportMethod']!.options,
            icon: Icons.emoji_transportation,
            onChanged: (value) => setState(() => _transportMethod = value),
          ),
        ],
        minItemWidth: 260,
      ),
    );
  }

  Widget _buildNotesAndPhotosSection() {
    final theme = Theme.of(context);

    return _buildSectionCard(
      title: 'Notas y fotos',
      icon: Icons.note_alt_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_imageUrls.isNotEmpty || _newImages.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: theme.dividerColor.withValues(alpha: 0.18),
                ),
              ),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  ..._imageUrls.asMap().entries.map((entry) {
                    final index = entry.key;
                    final url = entry.value;
                    return Stack(
                      children: [
                        Container(
                          width: 124,
                          height: 124,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant,
                            ),
                            image: DecorationImage(
                              image: NetworkImage(url),
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          right: 0,
                          child: IconButton(
                            tooltip: 'Quitar foto',
                            onPressed: () => _removeImage(index, false),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              backgroundColor: theme.colorScheme.errorContainer,
                              foregroundColor:
                                  theme.colorScheme.onErrorContainer,
                            ),
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ),
                      ],
                    );
                  }),
                  ..._newImages.asMap().entries.map((entry) {
                    final index = entry.key;
                    final imageData = entry.value;
                    return Stack(
                      children: [
                        Container(
                          width: 124,
                          height: 124,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: theme.colorScheme.primary,
                              width: 2,
                            ),
                            image: DecorationImage(
                              image: MemoryImage(imageData.bytes),
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        Positioned(
                          top: 0,
                          right: 0,
                          child: IconButton(
                            tooltip: 'Quitar foto nueva',
                            onPressed: () => _removeImage(index, true),
                            style: IconButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              backgroundColor: theme.colorScheme.errorContainer,
                              foregroundColor:
                                  theme.colorScheme.onErrorContainer,
                            ),
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ),
                        Positioned(
                          bottom: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Nueva',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  }),
                ],
              ),
            ),
          if (_imageUrls.isNotEmpty || _newImages.isNotEmpty)
            const SizedBox(height: 14),
          _photoCapture(),
          const SizedBox(height: 16),
          TextFormField(
            controller: _notesController,
            decoration: const InputDecoration(
              labelText: 'Notas generales de la bicicleta',
              hintText:
                  'Estado visual, particularidades, piezas montadas o antecedentes que conviene recordar para futuras visitas.',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.note_outlined),
            ),
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
          ),
        ],
      ),
    );
  }

  Widget _buildCodeDropdown({
    required String? value,
    required String label,
    required Map<String, String> options,
    required IconData icon,
    required ValueChanged<String?> onChanged,
    // Lo que se lee en el campo ya elegido, cuando la opción de la lista
    // lleva una ayuda que no cabe (el fluido con sus marcas).
    Map<String, String>? selectedLabels,
    // Las claves de ficha del campo: su origen y si falta confirmarlo.
    List<String>? originKeys,
  }) {
    final origin = _technicalOriginCaption(originKeys);
    return DropdownButtonFormField<String>(
      key: ValueKey<String>(
        'code-dropdown:$label:${value ?? ''}:${options.keys.join('|')}',
      ),
      isExpanded: true,
      initialValue: value,
      selectedItemBuilder: selectedLabels == null
          ? null
          : (context) => [
                for (final entry in options.entries)
                  Text(
                    selectedLabels[entry.key] ?? entry.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        prefixIcon: Icon(icon),
        helperText: origin,
        helperMaxLines: 2,
      ),
      items: options.entries
          .map(
            (entry) => DropdownMenuItem<String>(
              value: entry.key,
              child: Text(
                entry.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }

  Widget _buildStringValueDropdown({
    required String? value,
    required String label,
    required IconData icon,
    required List<String> options,
    required ValueChanged<String?> onChanged,
    List<String>? originKeys,
  }) {
    final origin = value == null ? null : _technicalOriginCaption(originKeys);
    return DropdownButtonFormField<String>(
      key: ValueKey<String>(
        'string-dropdown:$label:${value ?? ''}:${options.join('|')}',
      ),
      isExpanded: true,
      initialValue: value,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        prefixIcon: Icon(icon),
        helperText: origin,
        helperMaxLines: 2,
      ),
      items: options
          .map(
            (option) => DropdownMenuItem<String>(
              value: option,
              child: Text(
                option,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }

  Widget _buildIntDropdown({
    required int? value,
    required String label,
    required IconData icon,
    required List<int> options,
    required ValueChanged<int?> onChanged,
    String? unit,
    String Function(int option)? optionLabel,
    List<String>? originKeys,
  }) {
    final origin = _technicalOriginCaption(originKeys);
    return DropdownButtonFormField<int>(
      key: ValueKey<String>(
        'int-dropdown:$label:${value?.toString() ?? ''}:${options.join('|')}',
      ),
      isExpanded: true,
      initialValue: value,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        prefixIcon: Icon(icon),
        suffixText: unit,
        helperText: origin,
        helperMaxLines: 2,
      ),
      items: options
          .map(
            (option) => DropdownMenuItem<int>(
              value: option,
              child: Text(
                optionLabel?.call(option) ??
                    (unit == null ? '$option' : '$option $unit'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: onChanged,
    );
  }

  Widget _buildDerivedTechnicalField({
    required String label,
    required IconData icon,
    required String value,
    String? supportingText,
  }) {
    final theme = Theme.of(context);

    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        prefixIcon: Icon(icon),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: value == 'Pendiente'
                  ? theme.colorScheme.onSurfaceVariant
                  : theme.colorScheme.onSurface,
            ),
          ),
          if (supportingText != null && supportingText.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              supportingText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAggregateLoadStatus(ThemeData theme) {
    switch (_aggregateLoadState) {
      case _BikeAggregateLoadState.loading:
        return const LinearProgressIndicator();
      case _BikeAggregateLoadState.failed:
      case _BikeAggregateLoadState.conflicted:
        final isConflict =
            _aggregateLoadState == _BikeAggregateLoadState.conflicted;
        final isNewBikeReferenceFailure =
            !isConflict && widget.bike?.id == null;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: theme.colorScheme.errorContainer,
          child: Row(
            children: [
              Icon(
                isConflict
                    ? Icons.sync_problem_outlined
                    : Icons.cloud_off_outlined,
                size: 20,
                color: theme.colorScheme.onErrorContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isConflict
                      ? 'La bicicleta cambió mientras este formulario estaba abierto. El guardado fue bloqueado para no sobrescribir datos más nuevos; recarga antes de continuar.'
                      : _pendingBlockMessage != null
                          ? _pendingBlockMessage!
                          : isNewBikeReferenceFailure
                              ? 'No se pudieron cargar las marcas y modelos. El formulario queda bloqueado para no confundir una falla de conexión con listas vacías.'
                              : 'No se pudo cargar la ficha técnica. Los campos no se muestran como vacíos y el guardado queda bloqueado hasta recuperar la información.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              TextButton.icon(
                onPressed: isConflict
                    ? _confirmConflictReload
                    : isNewBikeReferenceFailure
                        ? _loadNewBikeReferences
                        : _loadBikeAggregate,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(isConflict ? 'Recargar' : 'Reintentar'),
              ),
            ],
          ),
        );
      case _BikeAggregateLoadState.outcomeUnknown:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: theme.colorScheme.tertiaryContainer,
          child: Row(
            children: [
              Icon(
                Icons.cloud_sync_outlined,
                size: 20,
                color: theme.colorScheme.onTertiaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _restoredPendingOperationKey != null
                      ? 'Un guardado anterior de esta bicicleta quedó pendiente en este equipo, sin respuesta del servidor. Se reintenta solo; los campos quedan bloqueados para no guardar encima de él.'
                      : 'La conexión se perdió durante el guardado. Quedó respaldado en este equipo y se reintenta solo; los campos quedan bloqueados para conservar exactamente el mismo reintento.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onTertiaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              TextButton.icon(
                onPressed: _retryUnknownSaveOutcome,
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('Confirmar guardado'),
              ),
            ],
          ),
        );
      case _BikeAggregateLoadState.loadedWithoutProfile:
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: theme.colorScheme.surfaceContainerHighest,
          child: Text(
            'Sin ficha técnica',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        );
      case _BikeAggregateLoadState.creating:
        if (_pendingCreationLabels.isEmpty) return const SizedBox.shrink();
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          color: theme.colorScheme.tertiaryContainer,
          child: Row(
            children: [
              Icon(
                Icons.cloud_sync_outlined,
                size: 20,
                color: theme.colorScheme.onTertiaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'En este equipo quedó pendiente una bicicleta nueva de este cliente (${_pendingCreationLabels.join(', ')}). Se guarda sola al volver la respuesta del servidor; no la vuelvas a crear si es la misma.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onTertiaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              TextButton.icon(
                onPressed: _isSaving ? null : _retryPendingCreations,
                icon: const Icon(Icons.sync, size: 18),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        );
      case _BikeAggregateLoadState.loadedWithProfile:
        return const SizedBox.shrink();
    }
  }

  Widget _buildMobileActionRow(ThemeData theme, int stepCount) {
    // Cerrar no espera al guardado incierto de una bici que ya existe: está
    // respaldado en la bandeja del equipo y se reintenta solo (ítem 3). Un
    // alta incierta sí espera (ver [_closingBlocked]).
    final navigationBlocked = _closingBlocked;
    final editingBlocked = _isSaving || _aggregateLoadBlocksEditing;
    final isLastStep = _currentStep == stepCount - 1;
    // Con la foto, la ficha ya se llenó: se guarda sin pasar por los otros tres
    // pasos, que siguen en el menú.
    final photographed = _currentStep == 0 && _intake.photo != null;

    void cancelOrGoBack() {
      if (_currentStep > 0) {
        setState(() {
          _currentStep--;
          _pageController.previousPage(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        });
        return;
      }

      if (widget.isEmbedded) {
        widget.onCanceled?.call();
      } else {
        Navigator.of(context).pop();
      }
    }

    void advance() {
      if (_currentStep == 0 && !_formKey.currentState!.validate()) {
        return;
      }
      setState(() {
        _currentStep++;
        _pageController.nextPage(
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      });
    }

    Widget buildSecondaryActions() {
      if (widget.bike == null && isLastStep) {
        return const SizedBox.shrink();
      }

      return Semantics(
        container: true,
        button: true,
        label: 'Más acciones de bicicleta',
        child: PopupMenuButton<_BikeMobileAction>(
          tooltip: '',
          enabled: !editingBlocked,
          constraints: const BoxConstraints(
            minWidth: 260,
            maxWidth: 320,
          ),
          onSelected: (action) {
            switch (action) {
              case _BikeMobileAction.next:
                advance();
                break;
              case _BikeMobileAction.quickSave:
                _saveBike(quick: true);
                break;
              case _BikeMobileAction.delete:
                _confirmDelete();
                break;
            }
          },
          itemBuilder: (context) => [
            if (!isLastStep)
              PopupMenuItem(
                value: photographed
                    ? _BikeMobileAction.next
                    : _BikeMobileAction.quickSave,
                height: 56,
                child: Row(
                  children: [
                    Icon(photographed
                        ? Icons.arrow_forward
                        : Icons.flash_on_outlined),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        photographed ? 'Siguiente' : 'Guardar rápido',
                        maxLines: 2,
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.bike != null)
              PopupMenuItem(
                value: _BikeMobileAction.delete,
                height: 56,
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_outline,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Eliminar bicicleta',
                        maxLines: 2,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          child: const Tooltip(
            message: 'Más acciones de bicicleta',
            excludeFromSemantics: true,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(Icons.more_horiz),
            ),
          ),
        ),
      );
    }

    Widget buildPrimaryAction() {
      if (!isLastStep && !photographed) {
        return FilledButton(
          onPressed: editingBlocked ? null : advance,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'Siguiente',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        );
      }

      return FilledButton(
        onPressed:
            editingBlocked || photographed && _intake.working && !_knowsBike
                ? null
                : () => _saveBike(quick: photographed),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          _isSaving ? 'Guardando...' : 'Guardar',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      );
    }

    return SafeArea(
      key: const ValueKey('bike-form-mobile-actions'),
      top: false,
      minimum: const EdgeInsets.all(8),
      child: Row(
        children: [
          if (widget.bike != null || !isLastStep) ...[
            buildSecondaryActions(),
            const SizedBox(width: 2),
          ],
          Expanded(
            child: TextButton(
              onPressed: navigationBlocked ? null : cancelOrGoBack,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(
                _currentStep > 0 ? 'Atrás' : 'Cancelar',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: buildPrimaryAction(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.bike != null;
    final theme = Theme.of(context);
    final viewportWidth = ResponsiveViewport.widthOf(context);
    final usesCompactHost = ResponsiveViewport.usesCompactShell(context);
    final isPhoneHost = viewportWidth < ResponsiveViewport.phoneMaxExclusive;
    final useDesktopPreviewShell = !usesCompactHost && viewportWidth >= 1100;
    final dialogRadius = usesCompactHost ? 18.0 : 28.0;

    final steps = [
      {
        'title': 'Identidad y Base',
        'icon': Icons.pedal_bike,
        'builder': () => _buildSectionCard(
              title: 'Identidad de la bicicleta',
              icon: Icons.pedal_bike,
              heading: useDesktopPreviewShell || _intake.photo == null,
              child: _buildIdentitySection(compact: !useDesktopPreviewShell),
            ),
      },
      {
        'title': 'Ingreso',
        'icon': Icons.assignment_outlined,
        'builder': () => _buildIntakeSection(),
      },
      {
        'title': 'Ficha Técnica',
        'icon': Icons.tune,
        'builder': () => _buildTechnicalSection(
              showInlineNavigator: !useDesktopPreviewShell,
            ),
      },
      {
        'title': 'Notas y Fotos',
        'icon': Icons.note_alt_outlined,
        'builder': () => _buildNotesAndPhotosSection(),
      },
    ];

    void selectStep(int index) {
      if (index == _currentStep) return;
      setState(() {
        _currentStep = index;
        _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      });
    }

    Future<void> showPhoneStepPicker() async {
      final selectedIndex = await showModalBottomSheet<int>(
        context: context,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) {
          final sheetTheme = Theme.of(sheetContext);

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Text(
                  'Ir a sección',
                  style: sheetTheme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              for (var index = 0; index < steps.length; index++)
                Semantics(
                  key: ValueKey('bike-form-step-option-$index'),
                  button: true,
                  selected: index == _currentStep,
                  label: steps[index]['title'] as String,
                  child: InkWell(
                    onTap: () => Navigator.of(sheetContext).pop(index),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 40,
                              height: 40,
                              child: Icon(
                                steps[index]['icon'] as IconData,
                                color: index == _currentStep
                                    ? sheetTheme.colorScheme.primary
                                    : sheetTheme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                steps[index]['title'] as String,
                                style: sheetTheme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: index == _currentStep
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                ),
                              ),
                            ),
                            if (index == _currentStep)
                              Icon(
                                Icons.check_rounded,
                                color: sheetTheme.colorScheme.primary,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
          );
        },
      );

      if (selectedIndex != null && mounted) {
        selectStep(selectedIndex);
      }
    }

    Widget buildPhoneStepPicker() {
      final activeStep = steps[_currentStep];

      return Semantics(
        key: const ValueKey('bike-form-step-picker'),
        button: true,
        label:
            'Sección ${_currentStep + 1} de ${steps.length}: ${activeStep['title']}',
        child: Material(
          color: theme.colorScheme.surfaceContainerLow,
          child: InkWell(
            onTap: showPhoneStepPicker,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 40,
                      height: 48,
                      child: Icon(
                        activeStep['icon'] as IconData,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_currentStep + 1} de ${steps.length}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            activeStep['title'] as String,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget buildStepTabs({bool desktop = false}) {
      return Container(
        height: desktop ? 72 : 64,
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLowest,
          border: Border(
            bottom: BorderSide(
              color: theme.dividerColor.withValues(alpha: 0.15),
            ),
          ),
        ),
        child: Row(
          children: [
            for (var index = 0; index < steps.length; index++)
              Expanded(
                child: Semantics(
                  key: ValueKey('bike-form-step-tab-$index'),
                  button: true,
                  selected: _currentStep == index,
                  label: steps[index]['title'] as String,
                  child: InkWell(
                    onTap: () => selectStep(index),
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: _currentStep == index
                                ? theme.colorScheme.primary
                                : Colors.transparent,
                            width: 3,
                          ),
                        ),
                        color: _currentStep == index
                            ? theme.colorScheme.primary.withValues(alpha: 0.05)
                            : Colors.transparent,
                      ),
                      child: Text(
                        steps[index]['title'] as String,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: (desktop
                                ? theme.textTheme.titleSmall
                                : theme.textTheme.bodyMedium)
                            ?.copyWith(
                          fontWeight: _currentStep == index
                              ? FontWeight.w700
                              : FontWeight.w600,
                          color: _currentStep == index
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    Widget content = LayoutBuilder(
      builder: (context, constraints) {
        final showDesktopPreviewPane =
            !usesCompactHost && useDesktopPreviewShell;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showDesktopPreviewPane)
              Expanded(
                flex: 4,
                child: _buildBikePreviewPane(
                  theme,
                  isEditing: isEditing,
                  showTechnicalControls: _currentStep == _technicalStepIndex,
                ),
              ),
            Expanded(
              flex: showDesktopPreviewPane ? 6 : 1,
              child: Column(
                children: [
                  if (!usesCompactHost)
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        showDesktopPreviewPane ? 24 : 32,
                        12,
                        12,
                        0,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: buildStepTabs(desktop: true)),
                          if (!widget.isEmbedded)
                            Padding(
                              padding: const EdgeInsets.only(left: 8, top: 6),
                              child: IconButton(
                                // Como en teléfono: sin nombre, el lector
                                // anunciaba «botón» (C1/C4 web, 2026-09-30).
                                tooltip: 'Cerrar editor',
                                icon: Icon(
                                  Icons.close,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                onPressed: _closingBlocked
                                    ? null
                                    : () {
                                        if (widget.isEmbedded) {
                                          widget.onCanceled?.call();
                                        } else {
                                          Navigator.of(context).pop();
                                        }
                                      },
                              ),
                            ),
                        ],
                      ),
                    ),

                  if (usesCompactHost)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            isPhoneHost ? 14 : 20,
                            8,
                            widget.isEmbedded ? (isPhoneHost ? 14 : 20) : 8,
                            8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _buildBikePreviewTitleControl(
                                  theme,
                                  isEditing: isEditing,
                                  compact: true,
                                ),
                              ),
                              if (!widget.isEmbedded ||
                                  widget.onCanceled != null) ...[
                                const SizedBox(width: 8),
                                IconButton(
                                  key: const ValueKey(
                                    'bike-form-compact-exit',
                                  ),
                                  tooltip: widget.isEmbedded
                                      ? 'Volver a trabajos'
                                      : 'Cerrar editor',
                                  constraints: const BoxConstraints.tightFor(
                                    width: 48,
                                    height: 48,
                                  ),
                                  icon: Icon(
                                    Icons.close,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                  onPressed: _closingBlocked
                                      ? null
                                      : () {
                                          if (widget.isEmbedded) {
                                            widget.onCanceled?.call();
                                          } else {
                                            Navigator.of(context).pop();
                                          }
                                        },
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (isPhoneHost)
                          buildPhoneStepPicker()
                        else
                          buildStepTabs(desktop: false),
                      ],
                    ),

                  _buildAggregateLoadStatus(theme),

                  // Content Area
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        isPhoneHost
                            ? 12
                            : (usesCompactHost
                                ? 20
                                : (showDesktopPreviewPane ? 24 : 40)),
                        usesCompactHost ? 12 : 20,
                        isPhoneHost
                            ? 12
                            : (usesCompactHost
                                ? 20
                                : (showDesktopPreviewPane ? 24 : 36)),
                        0,
                      ),
                      child: AbsorbPointer(
                        absorbing: _aggregateLoadBlocksEditing,
                        child: FormDraftScope(
                          key: _draftScope,
                          draftKey: _bikeDraftKey,
                          ready: !_aggregateLoadBlocksEditing,
                          bannerAtBottom: true,
                          child: Form(
                            key: _formKey,
                            child: PageView.builder(
                              physics: const NeverScrollableScrollPhysics(),
                              controller: _pageController,
                              itemCount: steps.length,
                              itemBuilder: (context, index) {
                                final builder = steps[index]['builder']
                                    as Widget Function();
                                return builder();
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Bottom Action Bar
                  Container(
                    padding: usesCompactHost
                        ? EdgeInsets.zero
                        : const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 20,
                          ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      border: Border(
                        top: BorderSide(
                          color: theme.dividerColor.withValues(alpha: 0.12),
                        ),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color:
                              theme.colorScheme.shadow.withValues(alpha: 0.04),
                          blurRadius: 16,
                          offset: const Offset(0, -8),
                        ),
                      ],
                    ),
                    child: usesCompactHost
                        ? _buildMobileActionRow(theme, steps.length)
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // Left side buttons
                              Row(
                                children: [
                                  if (widget.bike != null)
                                    TextButton.icon(
                                      onPressed: _isSaving ||
                                              _aggregateLoadBlocksEditing
                                          ? null
                                          : _confirmDelete,
                                      icon: Icon(
                                        Icons.delete_outline,
                                        color: theme.colorScheme.error,
                                      ),
                                      label: Text(
                                        'Eliminar',
                                        style: TextStyle(
                                          color: theme.colorScheme.error,
                                        ),
                                      ),
                                    )
                                  else
                                    const SizedBox.shrink(),
                                ],
                              ),
                              // Right side buttons reflow when desktop text
                              // scale or the preview pane reduces this column.
                              Flexible(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Wrap(
                                    alignment: WrapAlignment.end,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 12,
                                    runSpacing: 8,
                                    children: [
                                      if (_currentStep > 0)
                                        TextButton(
                                          onPressed: _isSaving ||
                                                  _aggregateLoadBlocksEditing
                                              ? null
                                              : () {
                                                  setState(() {
                                                    _currentStep--;
                                                    _pageController
                                                        .previousPage(
                                                      duration: const Duration(
                                                          milliseconds: 350),
                                                      curve:
                                                          Curves.easeOutCubic,
                                                    );
                                                  });
                                                },
                                          child: const Text('Atrás',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w600)),
                                        )
                                      else
                                        TextButton(
                                          onPressed: _closingBlocked
                                              ? null
                                              : () {
                                                  if (widget.isEmbedded) {
                                                    widget.onCanceled?.call();
                                                  } else {
                                                    Navigator.of(context).pop();
                                                  }
                                                },
                                          child: const Text('Cancelar',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w600)),
                                        ),
                                      if (_currentStep < steps.length - 1) ...[
                                        FilledButton.tonalIcon(
                                          onPressed: _isSaving ||
                                                  _aggregateLoadBlocksEditing
                                              ? null
                                              : () {
                                                  _saveBike(
                                                    quick: true,
                                                  );
                                                },
                                          icon: const Icon(Icons.flash_on),
                                          label: const Text('Guardar rápido',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w700)),
                                          style: FilledButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 20, vertical: 16),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12)),
                                          ),
                                        ),
                                        FilledButton.icon(
                                          onPressed: _isSaving ||
                                                  _aggregateLoadBlocksEditing
                                              ? null
                                              : () {
                                                  // Validate before proceeding from Identidad
                                                  if (_currentStep == 0) {
                                                    if (!_formKey.currentState!
                                                        .validate()) {
                                                      return;
                                                    }
                                                  }
                                                  setState(() {
                                                    _currentStep++;
                                                    _pageController.nextPage(
                                                      duration: const Duration(
                                                          milliseconds: 350),
                                                      curve:
                                                          Curves.easeOutCubic,
                                                    );
                                                  });
                                                },
                                          icon: const Icon(Icons.arrow_forward),
                                          label: const Text('Siguiente',
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w700)),
                                          style: FilledButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 24, vertical: 16),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12)),
                                          ),
                                        )
                                      ] else
                                        FilledButton.icon(
                                          onPressed: _isSaving ||
                                                  _aggregateLoadBlocksEditing
                                              ? null
                                              : _saveBike,
                                          icon: _isSaving
                                              ? SizedBox(
                                                  width: 16,
                                                  height: 16,
                                                  child:
                                                      CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                          color: theme
                                                              .colorScheme
                                                              .onPrimary),
                                                )
                                              : const Icon(Icons.save),
                                          label: Text(
                                              _isSaving
                                                  ? 'Guardando...'
                                                  : 'Guardar',
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w700)),
                                          style: FilledButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 28, vertical: 16),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12)),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );

    if (widget.isEmbedded) {
      return Material(
        key: const ValueKey('bike-form-embedded-surface'),
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(usesCompactHost ? 0 : 24),
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }

    return PopScope(
      canPop: !_closingBlocked,
      child: Dialog(
        insetPadding: usesCompactHost
            ? const EdgeInsets.all(8)
            : const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        backgroundColor: Colors.transparent,
        child: ConstrainedBox(
          key: const ValueKey('bike-form-dialog-surface'),
          constraints: BoxConstraints(
            maxWidth: 1240,
            maxHeight:
                usesCompactHost ? MediaQuery.sizeOf(context).height - 16 : 860,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(dialogRadius),
              boxShadow: [
                BoxShadow(
                  color: theme.colorScheme.shadow.withValues(alpha: 0.12),
                  blurRadius: 40,
                  offset: const Offset(0, 16),
                ),
                BoxShadow(
                  color: theme.colorScheme.shadow.withValues(alpha: 0.08),
                  blurRadius: 100,
                  spreadRadius: 20,
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(dialogRadius),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

class _BikeReferenceNameSheet extends StatefulWidget {
  const _BikeReferenceNameSheet({
    required this.title,
    required this.label,
    required this.hint,
  });

  final String title;
  final String label;
  final String hint;

  @override
  State<_BikeReferenceNameSheet> createState() =>
      _BikeReferenceNameSheetState();
}

class _BikeReferenceNameSheetState extends State<_BikeReferenceNameSheet> {
  final TextEditingController _controller = TextEditingController();

  bool get _canSubmit => _controller.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleTextChanged);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_handleTextChanged)
      ..dispose();
    super.dispose();
  }

  void _handleTextChanged() => setState(() {});

  void _submit() {
    final value = _controller.text.trim();
    if (value.isNotEmpty) {
      Navigator.of(context).pop(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return AnimatedPadding(
      key: const ValueKey('bike-reference-name-sheet'),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + keyboardInset),
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('bike-reference-name-field'),
              controller: _controller,
              decoration: InputDecoration(
                labelText: widget.label,
                hintText: widget.hint,
                border: const OutlineInputBorder(),
              ),
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('Cancelar'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: _canSubmit ? _submit : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('Crear'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BikeReferenceNameDialog extends StatefulWidget {
  const _BikeReferenceNameDialog({
    required this.title,
    required this.label,
    required this.hint,
  });

  final String title;
  final String label;
  final String hint;

  @override
  State<_BikeReferenceNameDialog> createState() =>
      _BikeReferenceNameDialogState();
}

class _BikeReferenceNameDialogState extends State<_BikeReferenceNameDialog> {
  final TextEditingController _controller = TextEditingController();

  bool get _canSubmit => _controller.text.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleTextChanged);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_handleTextChanged)
      ..dispose();
    super.dispose();
  }

  void _handleTextChanged() => setState(() {});

  void _submit() {
    final value = _controller.text.trim();
    if (value.isNotEmpty) {
      Navigator.of(context).pop(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: _controller,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
            border: const OutlineInputBorder(),
          ),
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _canSubmit ? _submit : null,
          child: const Text('Crear'),
        ),
      ],
    );
  }
}
