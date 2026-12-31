import 'dart:convert' show jsonDecode;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/models/product.dart';
import '../../../shared/models/product_compatibility.dart';
import '../config/brake_canonical_data.dart';
import '../config/wheel_canonical_data.dart';
import '../models/bikeshop_models.dart';
import '../utils/drivetrain_compatibility_projection.dart';
import 'cockpit_compatibility.dart';

class BikeProductCompatibilityService {
  BikeProductCompatibilityService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;
  final Map<String, _CachedProductSpecs> _productSpecCache = {};

  static const Duration _cacheMaxAge = Duration(minutes: 5);

  // Dispatch by object identity before looking at shared interface fields.
  static const Set<String> _brakeFamilies = {
    'brake',
    'brake_system',
    'brake_caliper',
    'rim_brake',
    'hydraulic_disc_brake',
    'mechanical_disc_brake',
    'disc_brake',
    'disc',
    'brake_pad',
    'brake_lever',
    'brake_fluid',
    'brake_hose',
    'rotor',
    'brake_adapter',
    'brake_cable',
    'brake_housing',
  };

  // Retired keys first, then the successors of the 2026-09 brake templates
  // (piece, lever, rotor, pad and the three complete presentations).
  static const Set<String> _brakeRelevantSpecKeys = {
    'bleed_port',
    'brake_position',
    'brake_system',
    'brake_type',
    'braking_surface',
    'brake_actuation',
    'caliper_hydraulic',
    'compound_type',
    'fluid_type',
    'hose_fitting_type',
    'hose_length_mm',
    'mount_standard',
    'pad_compatibility_note',
    'pad_finned',
    'pad_shape_code',
    'pad_spring_included',
    'piston_count',
    'reach_adjust',
    'rotor_diameter_mm',
    'rotor_diameter_mm_value',
    'rotor_floating',
    'rotor_material',
    'rotor_mount_type',
    'rotor_thickness_mm',
    'tool_size_mm',
    'brake_circuits',
    'brake_conversion_location',
    'brake_fluid_declarations',
    'brake_external_hose_connection',
    'brake_model_fluid_approvals',
    'brake_presentation',
    'cable_pull_required',
    'caliper_mount_interface',
    'compatible_caliper_models',
    'kit_members',
    'lever_cable_interface',
    'lever_cable_pull',
    'lever_hydraulic_role',
    'lever_mount_method',
    'lever_side',
    'pad_compound_restriction',
    'pad_retention',
    'piston_count_value',
    'rim_pad_construction',
    'rim_pad_length_mm',
    'rim_pad_stud_type',
    'rotor_nominal_thickness_mm',
    'rotor_size_recipe',
    'rotor_wear_limit_mm',
  };

  // Successor keys of the 2026-09 wheel templates sit next to the retired
  // ones: the reader excludes `legacy` fields, so a replaced product only
  // carries the successor and the rule must still see it.
  static const Set<String> _wheelRelevantSpecKeys = {
    'bead_seat_diameter_mm',
    'tire_bead_type',
    'tire_etrto',
    'tire_tubeless_ready',
    'tire_width_mm',
    'tube_fit_rows',
    'axle_type',
    'hub_axle_mount_kind',
    'bearing_application',
    'bearing_size_code',
    'bearing_system',
    'freehub_type',
    'headset_standard',
    'hub_drive_receiver_kind',
    'hub_old_mm',
    'hub_package_position',
    'hub_spacing_mm',
    'sealant_volume_ml',
    'spoke_bend_type',
    'spoke_gauge',
    'spoke_gauge_designation',
    'spoke_head_interface',
    'spoke_hole_count',
    'spoke_holes',
    'spoke_length_mm',
    'steerer_type',
    'valve_length_mm',
    'valve_length_mm_value',
    'valve_standard',
    'valve_type',
    'wheel_position',
    'wheel_size',
  };

  /// First present value among a successor key and its retired predecessors.
  dynamic _firstSpecValue(Map<String, dynamic> specValues, List<String> keys) {
    for (final key in keys) {
      final value = specValues[key];
      if (value == null) continue;
      if (value is String && value.trim().isEmpty) continue;
      return value;
    }
    return null;
  }

  /// Rows of a row-shaped successor field. The reader hands the stored JSON
  /// text (`{"schema_version":1,"rows":[{"id","values","sources"}…]}`); a
  /// decoded map or a bare list is accepted too. Each row comes back as its
  /// `values` cells (numeric cells are text) plus `__id` and `__sources`; a
  /// row that already is a flat map is kept as is.
  List<Map<String, dynamic>> _specRows(
      Map<String, dynamic> specValues, String key) {
    dynamic decoded = specValues[key];
    if (decoded is String) {
      final text = decoded.trim();
      if (text.isEmpty) return const [];
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        return const [];
      }
    }
    if (decoded is Map) decoded = decoded['rows'];
    if (decoded is! List) return const [];
    return [
      for (final row in decoded)
        if (row is Map)
          if (row['values'] is Map)
            <String, dynamic>{
              ...Map<String, dynamic>.from(row['values'] as Map),
              '__id': row['id'],
              '__sources': row['sources'],
            }
          else
            Map<String, dynamic>.from(row),
    ];
  }

  /// A declaration row that its source marks as incompatible or excluded.
  bool _rowDeclaresAgainst(Map<String, dynamic> row) {
    final status = _normalizeText(
        (row['status'] ?? row['declaration_result'] ?? row['verdict'] ?? '')
            .toString());
    return status.contains('incompatible') ||
        status.contains('no compatible') ||
        status.contains('excluido');
  }

  Iterable<Map<String, dynamic>> _affirmativeRows(
          Map<String, dynamic> specValues, String key) =>
      _specRows(specValues, key).where((row) => !_rowDeclaresAgainst(row));

  /// A confirmed scalar: present and not the «unknown» option.
  bool _hasConfirmedValue(dynamic raw) {
    if (raw == null) return false;
    final normalized = _normalizeText(raw.toString());
    return normalized.isNotEmpty &&
        normalized != 'unknown' &&
        !normalized.contains('desconoc');
  }

  String? _confirmedText(dynamic raw) =>
      _hasConfirmedValue(raw) ? raw.toString().trim() : null;

  int? _extremeIntInRows(
    Iterable<Map<String, dynamic>> rows,
    String column, {
    required bool largest,
  }) {
    int? result;
    for (final row in rows) {
      final value = _parseIntValue(row[column]);
      if (value == null) continue;
      if (result == null || (largest ? value > result : value < result)) {
        result = value;
      }
    }
    return result;
  }

  /// A declared control interface belongs to a claim aimed at the shifter,
  /// derailleur or its control interface, never at the chain or the cogs.
  bool _isControlClaim(Map<String, dynamic> row) {
    final target = _normalizeText((row['target_component'] ?? '').toString());
    return target.isEmpty ||
        target.contains('mando') ||
        target.contains('cambio') ||
        target.contains('desviador') ||
        target.contains('interfaz');
  }

  Set<String> _shiftActuationsFromSpecs(
    Map<String, dynamic> specValues, {
    required List<String> claimKeys,
    String? ratioKey,
  }) {
    final actuations = <String>{};
    void add(dynamic raw) {
      final canonical = _canonicalShiftActuationFamily(raw);
      if (canonical != null) actuations.add(canonical);
    }

    add(specValues['shift_actuation_family'] ??
        specValues['drivetrain_platform']);
    if (ratioKey != null) add(specValues[ratioKey]);
    for (final key in claimKeys) {
      for (final row in _affirmativeRows(specValues, key)) {
        if (_isControlClaim(row)) add(row['declared_interface']);
      }
    }
    return actuations;
  }

  Set<String> _refusedShiftActuationsFromSpecs(
    Map<String, dynamic> specValues, {
    required List<String> claimKeys,
  }) {
    return {
      for (final key in claimKeys)
        for (final row in _specRows(specValues, key))
          if (_rowDeclaresAgainst(row) &&
              _isControlClaim(row) &&
              _canonicalShiftActuationFamily(row['declared_interface']) != null)
            _canonicalShiftActuationFamily(row['declared_interface'])!,
    };
  }

  String _formatShiftActuationSet(Set<String> actuations) {
    final sorted = actuations.map(_shiftActuationFamilyLabel).toList()..sort();
    return sorted.join('/');
  }

  String _formatFreehubSet(Set<String> freehubs) {
    final sorted = freehubs.map(_freehubTypeLabel).toList()..sort();
    return sorted.join('/');
  }

  /// `shift_technology` names the cog profile, which is the platform of a
  /// cassette: bare HYPERGLIDE is the classic HG/SIS platform, never HG+.
  String? _platformFromShiftTechnology(dynamic raw) {
    if (raw == null) return null;
    final normalized = _normalizeText(raw.toString());
    if (normalized.isEmpty) return null;
    if (normalized.contains('hyperglide+') || normalized.contains('hg+')) {
      return 'shimano_hg_plus';
    }
    if (normalized.contains('hyperglide')) return 'shimano_hg_sis';
    if (normalized.contains('linkglide') || normalized.contains('cues')) {
      return 'shimano_linkglide';
    }
    if (normalized.contains('t-type') ||
        normalized.contains('t type') ||
        normalized.contains('transmission')) {
      return 'sram_t_type';
    }
    if (normalized.contains('eagle')) return 'sram_eagle';
    return null;
  }

  /// Platforms a piece names in its declaration rows (`declared_interface`
  /// or `target_system`), affirmative rows only.
  Set<String> _declaredPlatformsFromRows(
    Map<String, dynamic> specValues,
    List<String> keys,
  ) {
    return {
      for (final key in keys)
        for (final row in _affirmativeRows(specValues, key))
          if (_canonicalDrivetrainPlatform(
                  row['declared_interface'] ?? row['target_system']) !=
              null)
            _canonicalDrivetrainPlatform(
                row['declared_interface'] ?? row['target_system'])!,
    };
  }

  Set<String> _refusedPlatformsFromRows(
    Map<String, dynamic> specValues,
    List<String> keys,
  ) {
    return {
      for (final key in keys)
        for (final row in _specRows(specValues, key))
          if (_rowDeclaresAgainst(row) &&
              _canonicalDrivetrainPlatform(
                      row['declared_interface'] ?? row['target_system']) !=
                  null)
            _canonicalDrivetrainPlatform(
                row['declared_interface'] ?? row['target_system'])!,
    };
  }

  /// Bead seat diameter implied by a bicycle's wheel-size label, only where the
  /// label is unambiguous. `26"`, `24"`, `20"` and `16"` each cover several
  /// ISO diameters, so they resolve to null and stay a caution, never a verdict.
  int? _bsdForWheelSizeLabel(String? canonicalWheelSize) {
    switch (canonicalWheelSize) {
      case '29"':
      case '700c':
        return 622;
      case '27.5"':
        return 584;
      default:
        return null;
    }
  }

  String _wheelSizeForBsd(int bsd) {
    switch (bsd) {
      case 622:
        return '29" / 700c';
      case 584:
        return '27.5" / 650b';
      case 559:
        return '26"';
      case 507:
        return '24"';
      case 406:
        return '20"';
      case 355:
        return '18"';
      case 305:
        return '16"';
      case 451:
        return '20" (451)';
      case 540:
        return '24" (540)';
      case 590:
        return '26" (590)';
      case 630:
        return '27"';
      case 635:
        return '28" (635)';
      default:
        return '$bsd mm';
    }
  }

  static const Set<String> _drivetrainRelevantSpecKeys = {
    'bb_shell_width_mm',
    'bb_shell_diameter_mm',
    'bb_bearing_width_mm',
    'bb_thread_standard',
    'bearing_inner_diameter_mm',
    'bearing_outer_diameter_mm',
    'bearing_size_code',
    'bb_construction',
    'bb_shell_standard',
    'bottom_bracket_family',
    'cassette_cog_sequence',
    'chain_connector_type',
    'chain_directional',
    'chain_ebike_rated',
    'chain_link_pack_qty',
    'chain_link_reusable',
    'chain_connector_target',
    'chain_connector_directional',
    'chain_outer_width_mm',
    'chain_profile_family',
    'chain_speed',
    'chain_speeds',
    'chain_width_family',
    'chainline_mm',
    'chainring_bcd_mm',
    'chainring_bolt_count',
    'chainring_mount_type',
    'chainring_offset_mm',
    'chainring_teeth',
    'crank_arm_length_mm',
    'crank_side',
    'derailleur_cage_length',
    'derailleur_clutch',
    'drivetrain_compatibility_family',
    'drivetrain_declared_compatible_ecosystems',
    'drivetrain_mode',
    'drivetrain_primary_ecosystem',
    'drivetrain_speed',
    'drivetrain_platform',
    'drivetrain_speeds',
    'front_chainring_count',
    'front_derailleur_clamp_mm',
    'front_derailleur_mount_type',
    'front_derailleur_pull_direction',
    'hanger_model_code',
    'largest_cog_teeth',
    'link_count',
    'narrow_wide',
    'pedal_thread',
    'pulley_teeth',
    'quick_link_included',
    'rear_cog_count',
    'rear_derailleur_max_teeth',
    'rear_derailleur_min_teeth',
    'rear_derailleur_mount_type',
    'rear_derailleur_total_capacity_teeth',
    'shift_actuation_family',
    'shifter_position',
    'single_cog_teeth',
    'speed',
    'speed_compatibility',
    'speeds',
    'spindle_diameter_mm',
    'spindle_interface',
    'spindle_interface_accepted',
    'compatible_chainring_counts',
    'spindle_length_mm',
    // Successors of the 2026-09 drivetrain and bottom bracket templates.
    'bb_accepted_spindles',
    'bb_declared_systems',
    'bb_installation_claims',
    'bb_shell_ports',
    'bottom_bracket_required',
    'cassette_spline_standard',
    'chain_application_declarations',
    'chainring_compatibility_claims',
    'chainring_package_kind',
    'chainring_position',
    'chainring_set_member_count',
    'chainring_set_members',
    'chainring_teeth_rows',
    'cog_sequence',
    'cog_thread_standard',
    'connector_target_declarations',
    'connector_reuse_limit',
    'crank_axle_interface_declarations',
    'crankset_bottom_bracket_supplied',
    'crankset_construction',
    'freehub_bodies_accepted',
    'freewheel_thread_standard',
    'front_derailleur_application_configurations',
    'front_derailleur_cable_pull',
    'front_derailleur_clamp_options',
    'front_derailleur_compatibility_claims',
    'front_derailleur_swing',
    'included_chainring_count',
    'rear_derailleur_actuation_ratio_declaration',
    'rear_derailleur_application_configurations',
    'rear_derailleur_compatibility_claims',
    'shift_technology',
    'shifter_actuation_mode',
    'shifter_compatibility_claims',
    'shifter_control_style',
    'shifter_indexed_positions',
    'shifter_unit_compatibility_claims',
    'shifter_unit_count',
    'shifter_units',
    'smallest_cog_teeth',
    'sprocket_count',
    'teeth_count',
  };

  static const Set<String> _drivetrainSpeedSpecKeys = {
    'chain_speed',
    'sprocket_count',
    'chain_speeds',
    'drivetrain_speed',
    'drivetrain_speeds',
    'rear_cog_count',
    'speed',
    'speed_compatibility',
    'speeds',
  };

  Future<Map<String, ProductCompatibilityAssessment>>
      buildAutocompleteAssessments({
    required Bike bike,
    required BikeProfile profile,
    required List<Product> products,
  }) async {
    if (products.isEmpty) {
      return const {};
    }

    final compatibilityContext = _buildCompatibilityContext(
      bike: bike,
      technicalValues: profile.technicalValues,
      technicalConfirmed: profile.technicalConfirmed,
    );
    // Dirección y cockpit se comparan con lo que la ficha dice de ellos (y la
    // zona de mandos con el tipo de bici), aunque la ficha no sepa todavía
    // ruedas ni frenos (20261002170000).
    final cockpitFacts = cockpitFactsKnown(
      profile.technicalValues,
      bikeType: bike.bikeType,
    );
    if (compatibilityContext == null && !cockpitFacts) {
      return const {};
    }

    await _ensureProductSpecs(products.map((product) => product.id));

    final assessments = <String, ProductCompatibilityAssessment>{};
    for (final product in products) {
      final specValues = _productSpecCache[product.id]?.values ?? const {};
      final cockpit = assessCockpitCompatibility(
        templateKey: specValues['__template_key']?.toString(),
        specValues: specValues,
        technicalValues: profile.technicalValues,
        bikeType: bike.bikeType,
      );
      if (compatibilityContext == null) {
        if (cockpit != null) assessments[product.id] = cockpit;
        continue;
      }
      final specIssues =
          (specValues['__spec_issues'] as List? ?? []).whereType<Map>();
      if (_hasBlockingSpecIssues(specValues)) {
        assessments[product.id] = const ProductCompatibilityAssessment.caution(
            detail:
                'Ficha con datos pendientes de revisión; confirma sus requisitos.',
            sortPriority: 36);
        continue;
      }
      final technicalMapping = _technicalMappingForProduct(product);
      final familyAssessment = _assessTechnicalFamilyCompatibility(
        compatibilityContext: compatibilityContext,
        technicalMapping: technicalMapping,
      );
      final detailedAssessment = _assessDetailedCompatibility(
        compatibilityContext: compatibilityContext,
        technicalMapping: technicalMapping,
        specValues: specValues,
      );
      final familyResolved = _mergeAssessments(
        familyAssessment: familyAssessment,
        detailedAssessment: detailedAssessment,
      );
      // Lo de cockpit manda si dice algo más fuerte que la familia: un mando
      // de 22,2 en un manubrio de 23,8 no calza aunque la familia sólo pida
      // revisar.
      final resolvedAssessment = cockpit == null ||
              (familyResolved != null &&
                  familyResolved.level.index >= cockpit.level.index)
          ? familyResolved ?? cockpit
          : cockpit;
      if (resolvedAssessment != null) {
        // Incompleteness cannot erase a known physical contradiction. It also
        // cannot promote a nominal positive while the ficha remains incomplete.
        assessments[product.id] =
            resolvedAssessment.level == ProductCompatibilityLevel.compatible &&
                    specIssues.any((issue) => issue['blocking'] == false)
                ? ProductCompatibilityAssessment.caution(
                    detail:
                        '${resolvedAssessment.detail ?? 'Coincidencia nominal'}. La ficha aún tiene datos pendientes de confirmar.',
                    sortPriority: 36,
                  )
                : resolvedAssessment;
      }
    }

    return assessments;
  }

  bool _hasBlockingSpecIssues(Map<String, dynamic> specValues) =>
      (specValues['__spec_issues'] as List? ?? []).whereType<Map>().any(
            (issue) =>
                issue['code'] == 'template_unavailable' ||
                (issue['code'] != 'unmapped' && issue['blocking'] != false),
          );

  /// La ficha técnica de cada producto como la lee la app
  /// (`get_product_spec_contexts_v1`), con la misma caché que la
  /// compatibilidad. La usa la línea del trabajo para el cambio de ficha que
  /// propone un repuesto (`part_bike_fact_change.dart`).
  Future<Map<String, Map<String, dynamic>>> productSpecValues({
    required List<Product> products,
    required String tenantId,
  }) =>
      specValuesOf([for (final product in products) product.id]);

  /// Lo mismo, sabiendo sólo qué productos son.
  Future<Map<String, Map<String, dynamic>>> specValuesOf(
      Iterable<String> productIds) async {
    if (productIds.isEmpty) return const {};
    await _ensureProductSpecs(productIds);
    return {
      for (final id in productIds)
        id: _productSpecCache[id]?.values ?? const {},
    };
  }

  @visibleForTesting
  void primeCompatibilityCaches({
    Map<String, Map<String, dynamic>> productSpecsByProductId = const {},
    DateTime? fetchedAt,
  }) {
    final resolvedFetchedAt = fetchedAt ?? DateTime.now();

    for (final entry in productSpecsByProductId.entries) {
      _productSpecCache[entry.key] = _CachedProductSpecs(
        values: {'__binding_source': 'explicit', ...entry.value},
        fetchedAt: resolvedFetchedAt,
      );
    }
  }

  /// El taller lo pone la sesión, en la base.
  Future<void> _ensureProductSpecs(Iterable<String> productIds) async {
    final missingIds = productIds.toSet().where((productId) {
      final cached = _productSpecCache[productId];
      return cached == null ||
          !cached.values.containsKey('__binding_source') ||
          !_isCacheFresh(cached.fetchedAt);
    }).toList(growable: false);

    if (missingIds.isEmpty) {
      return;
    }

    final fetchedAt = DateTime.now();
    final valuesByProductId = <String, Map<String, dynamic>>{
      for (final productId in missingIds) productId: <String, dynamic>{},
    };

    final client = _client ?? Supabase.instance.client;
    // The server excludes retired fields and keeps manufacturer claims scoped
    // to the chosen variant. A legacy profile cannot regain authority here.
    // A full inventory is larger than one bounded RPC. Publish the cache only
    // after every batch succeeds so a timeout never looks like absent facts.
    for (var offset = 0; offset < missingIds.length; offset += 50) {
      final batch = missingIds.skip(offset).take(50).toList(growable: false);
      final rows = Map<String, dynamic>.from(await client.rpc(
          'get_product_spec_contexts_v1',
          params: {'p_product_ids': batch}) as Map);
      for (final id in batch) {
        final context = rows[id];
        if (context is Map) {
          valuesByProductId[id] = Map<String, dynamic>.from(context);
        }
      }
    }

    for (final entry in valuesByProductId.entries) {
      _productSpecCache[entry.key] = _CachedProductSpecs(
        values: entry.value,
        fetchedAt: fetchedAt,
      );
    }
  }

  _CategoryTechMapping? _technicalMappingForProduct(Product product) {
    // Family and facts come from the same tenant-guarded snapshot. A missing
    // or unavailable explicit template must not resurrect the category family.
    final values = _productSpecCache[product.id]?.values;
    final family =
        _normalizeSemanticToken(values?['__technical_family']?.toString());
    if (family == null) return null;
    return _CategoryTechMapping(
      technicalFamily: family,
      templateKey:
          _normalizeSemanticToken(values?['__template_key']?.toString()),
    );
  }

  bool _isCacheFresh(DateTime fetchedAt) {
    return DateTime.now().difference(fetchedAt) < _cacheMaxAge;
  }

  ProductCompatibilityAssessment? _mergeAssessments({
    required ProductCompatibilityAssessment? familyAssessment,
    required ProductCompatibilityAssessment? detailedAssessment,
  }) {
    if (familyAssessment?.level == ProductCompatibilityLevel.incompatible) {
      return familyAssessment;
    }

    return detailedAssessment ?? familyAssessment;
  }

  ProductCompatibilityAssessment? _assessTechnicalFamilyCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required _CategoryTechMapping? technicalMapping,
  }) {
    final semanticKeys = _semanticKeysForMapping(technicalMapping);
    if (semanticKeys.isEmpty) {
      return null;
    }

    for (final semanticKey in semanticKeys) {
      switch (semanticKey) {
        case 'rotor':
          return _assessRotorFamilyCompatibility(compatibilityContext);
        case 'hub':
        case 'hub_generic':
        case 'front_hub':
        case 'rear_hub':
          return _assessHubFamilyCompatibility(compatibilityContext);
        case 'rim':
          return _assessRimFamilyCompatibility(compatibilityContext);
        case 'spoke':
          return _assessSpokeFamilyCompatibility(compatibilityContext);
        case 'tube':
        case 'tube_anti_pinchazo':
          return _assessTubeFamilyCompatibility(compatibilityContext);
        case 'rim_strip':
          return _assessRimStripFamilyCompatibility(compatibilityContext);
        case 'tubeless_valve':
          return _assessTubelessValveFamilyCompatibility(
            compatibilityContext,
          );
        case 'tubeless_consumable':
        case 'tubeless_sealant':
          return _assessTubelessConsumableFamilyCompatibility(
            compatibilityContext,
          );
        case 'headset':
          return _assessHeadsetFamilyCompatibility(compatibilityContext);
        case 'bearing':
          return _assessBearingFamilyCompatibility(compatibilityContext);
        case 'bottom_bracket':
          return _assessBottomBracketFamilyCompatibility(
            compatibilityContext,
          );
        case 'rim_brake':
          return _assessRimBrakeFamilyCompatibility(compatibilityContext);
        case 'hydraulic_disc_brake':
          return _assessHydraulicDiscFamilyCompatibility(compatibilityContext);
        case 'mechanical_disc_brake':
          return _assessMechanicalDiscFamilyCompatibility(
            compatibilityContext,
          );
        case 'disc_brake':
        case 'disc':
          return _assessDiscBrakeFamilyCompatibility(compatibilityContext);
        case 'brake_pad':
          return _assessBrakePadFamilyCompatibility(compatibilityContext);
        case 'brake_caliper':
          return const ProductCompatibilityAssessment.caution(
            detail: 'Cáliper de freno; confirma superficie, accionamiento, '
                'montaje y el modelo instalado.',
            sortPriority: 32,
          );
        case 'brake_lever':
          return _assessBrakeLeverFamilyCompatibility(compatibilityContext);
        case 'chain':
        case 'bike_chain':
          return _assessChainFamilyCompatibility(compatibilityContext);
        case 'chain_link':
          return _assessChainLinkFamilyCompatibility(compatibilityContext);
        case 'cassette':
          return _assessCassetteFamilyCompatibility(compatibilityContext);
        case 'freewheel':
          return _assessFreewheelFamilyCompatibility(compatibilityContext);
        case 'fixed_cog':
          return _assessFixedCogFamilyCompatibility(compatibilityContext);
        case 'rear_derailleur':
          return _assessRearDerailleurFamilyCompatibility(
            compatibilityContext,
          );
        case 'front_derailleur':
          return _assessFrontDerailleurFamilyCompatibility(
            compatibilityContext,
          );
        case 'shifter':
          return _assessShifterFamilyCompatibility(compatibilityContext);
        case 'crankset':
        case 'chainring':
          return _assessCrankDriveFamilyCompatibility(
            compatibilityContext,
            label: _drivetrainFamilyLabel(semanticKey),
          );
        case 'drivetrain_kit':
          return _assessDrivetrainKitCompatibility();
        case 'bottom_bracket_axle':
        case 'bottom_bracket_cup':
        case 'bottom_bracket_bearing':
          return _assessBottomBracketFamilyCompatibility(
            compatibilityContext,
          );
        case 'derailleur_hanger':
          return const ProductCompatibilityAssessment.caution(
            detail:
                'Postiza de cambio; confirmar modelo exacto de cuadro y montaje',
            sortPriority: 34,
          );
        case 'derailleur_pulley':
          return const ProductCompatibilityAssessment.caution(
            detail:
                'Roldana de cambio; confirmar dientes, caja y compatibilidad del cambio',
            sortPriority: 34,
          );
        case 'chain_guide':
          return const ProductCompatibilityAssessment.caution(
            detail:
                'Guía de cadena; confirmar montaje, plato y línea de cadena',
            sortPriority: 34,
          );
        case 'cassette_spacer':
          return const ProductCompatibilityAssessment.caution(
            detail:
                'Espaciador de cassette; confirmar núcleo, generación del cuerpo y espesor',
            sortPriority: 34,
          );
      }
    }

    return null;
  }

  List<String> _semanticKeysForMapping(_CategoryTechMapping? technicalMapping) {
    if (technicalMapping == null) {
      return const [];
    }

    return {
      if (technicalMapping.templateKey != null &&
          technicalMapping.templateKey!.isNotEmpty)
        technicalMapping.templateKey!,
      if (technicalMapping.technicalFamily.isNotEmpty)
        technicalMapping.technicalFamily,
    }.toList(growable: false);
  }

  ProductCompatibilityAssessment? _assessDetailedCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required _CategoryTechMapping? technicalMapping,
    required Map<String, dynamic> specValues,
  }) {
    if (specValues.isEmpty) {
      return null;
    }

    final relevantKeys = specValues.keys
        .where(
          (key) =>
              _brakeRelevantSpecKeys.contains(key) ||
              _drivetrainRelevantSpecKeys.contains(key) ||
              _wheelRelevantSpecKeys.contains(key),
        )
        .toSet();
    if (relevantKeys.isEmpty) {
      return null;
    }

    final semanticKeys = _semanticKeysForMapping(technicalMapping);
    if (semanticKeys.any(_brakeFamilies.contains) &&
        relevantKeys.any(_brakeRelevantSpecKeys.contains)) {
      return _assessBrakeCompatibility(
        compatibilityContext: compatibilityContext,
        specValues: specValues,
      );
    }

    if (semanticKeys.isEmpty) {
      return null;
    }

    for (final semanticKey in semanticKeys) {
      switch (semanticKey) {
        case 'hub':
        case 'hub_generic':
        case 'front_hub':
        case 'rear_hub':
          return _assessDetailedHubCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'rim':
          return _assessDetailedRimCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'tube':
        case 'tube_anti_pinchazo':
          return _assessDetailedTubeCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'rim_strip':
          return _assessDetailedRimStripCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'tire':
          return _assessDetailedTireCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'tubeless_valve':
          return _assessDetailedTubelessValveCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'chain':
        case 'bike_chain':
          return _assessDetailedChainCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'chain_link':
          return _assessDetailedChainLinkCompatibility(specValues);
        case 'cassette':
          return _assessDetailedRearCogCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
            familyLabel: 'Cassette',
          );
        case 'freewheel':
          return _assessDetailedRearCogCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
            familyLabel: 'Piñón atornillado',
          );
        case 'fixed_cog':
          return _assessDetailedRearCogCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
            familyLabel: 'Piñón fijo',
          );
        case 'rear_derailleur':
          return _assessDetailedRearDerailleurCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'front_derailleur':
          return _assessDetailedFrontDerailleurCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'shifter':
          return _assessDetailedShifterCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
        case 'bottom_bracket':
        case 'bottom_bracket_axle':
        case 'bottom_bracket_cup':
        case 'bottom_bracket_bearing':
          return _assessDetailedBottomBracketCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
            familyLabel: _drivetrainFamilyLabel(semanticKey),
          );
        case 'crankset':
          return _assessDetailedCranksetCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
            familyLabel: _drivetrainFamilyLabel(semanticKey),
          );
        case 'drivetrain_kit':
          return _assessDrivetrainKitCompatibility();
        case 'chainring':
          return _assessDetailedChainringCompatibility(
            compatibilityContext: compatibilityContext,
            specValues: specValues,
          );
      }
    }

    return null;
  }

  ProductCompatibilityAssessment? _assessChainFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final expectedSpeed = _chainSpeedFromContext(compatibilityContext);
    if (expectedSpeed == null) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'Cadena; falta confirmar velocidad de transmisión de la bici',
        sortPriority: 34,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Cadena; falta confirmar velocidad compatible del producto (${expectedSpeed}v esperada)',
      sortPriority: 28,
    );
  }

  ProductCompatibilityAssessment? _assessDetailedChainCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    if (_hasBlockingSpecIssues(specValues)) {
      return const ProductCompatibilityAssessment.caution(
          detail:
              'Cadena; revisa los conflictos o datos pendientes de su ficha.',
          sortPriority: 36);
    }
    final expectedSpeed = _chainSpeedFromContext(compatibilityContext);
    // Successor rows: the applications the source documents for this chain,
    // each with its rear sprocket count and a verdict.
    const declarationKeys = ['chain_application_declarations'];
    final productSpeeds = <int>{
      ..._chainSpeedsFromSpecs(specValues),
      for (final row in _affirmativeRows(specValues, declarationKeys.first))
        if (_isPlausibleChainSpeed(_parseIntValue(row['rear_sprockets'])))
          _parseIntValue(row['rear_sprockets'])!,
    };
    final bikePlatform = _canonicalDrivetrainPlatform(
        compatibilityContext.drivetrainPlatform ??
            compatibilityContext.shiftActuationFamily);
    final claims =
        (specValues['__reference_claims'] as List? ?? []).whereType<Map>();
    final refusedPlatforms =
        _refusedPlatformsFromRows(specValues, declarationKeys);
    if (expectedSpeed == null) {
      return const ProductCompatibilityAssessment.caution(
          detail: 'Cadena; falta confirmar velocidad de transmisión de la bici',
          sortPriority: 34);
    }
    if (bikePlatform != null && refusedPlatforms.contains(bikePlatform)) {
      return ProductCompatibilityAssessment.incompatible(
          detail:
              'La ficha excluye ${_drivetrainPlatformLabel(bikePlatform)} por declaración del fabricante; la bici declara ese sistema.');
    }
    for (final claim in claims) {
      final platform = _canonicalDrivetrainPlatform(claim['platform']);
      if (claim['exclusive'] == true &&
          platform != null &&
          bikePlatform == null) {
        return ProductCompatibilityAssessment.caution(
            detail:
                'Esta referencia es exclusiva de ${_drivetrainPlatformLabel(platform)}. Confirma ese sistema en la bici antes de elegirla.',
            sortPriority: 35);
      }
      if (claim['exclusive'] == true &&
          platform != null &&
          bikePlatform != null &&
          !_anyDrivetrainPlatformCompatible(
              bikePlatform: bikePlatform, productPlatforms: {platform})) {
        return ProductCompatibilityAssessment.incompatible(
            detail:
                'La referencia declara uso exclusivo con ${_drivetrainPlatformLabel(platform)}; '
                'la bici declara ${_drivetrainPlatformLabel(bikePlatform)}.');
      }
    }
    if (productSpeeds.isEmpty) {
      return ProductCompatibilityAssessment.caution(
          detail:
              'Cadena; falta confirmar las velocidades declaradas del modelo (${expectedSpeed}v esperada). '
              'El ancho por sí solo no las determina.',
          sortPriority: 36);
    }
    if (!productSpeeds.contains(expectedSpeed)) {
      return ProductCompatibilityAssessment.caution(
          detail: 'Cadena declarada para ${_formatSpeedSet(productSpeeds)}; '
              '${expectedSpeed}v queda fuera de la cobertura registrada. Confirma el montaje con su fabricante.',
          sortPriority: 38);
    }
    // Park Tool: matching rear speeds/nominal widths does not verify tooth
    // profiles, front chainrings or connecting links. Never issue a green
    // compatibility verdict while those interfaces remain unconfirmed.
    return ProductCompatibilityAssessment.caution(
        detail:
            'Coinciden ${expectedSpeed}v; confirma el sistema, los platos y el conector '
            '${claims.isEmpty ? 'con la documentación de este modelo' : 'dentro del alcance de su referencia'}.',
        sortPriority: 8);
  }

  ProductCompatibilityAssessment? _assessChainLinkFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    return const ProductCompatibilityAssessment.caution(
      detail: 'Conector; confirma el modelo de la cadena instalada y el '
          'conector admitido por su fabricante. Las velocidades de la bici no bastan.',
      sortPriority: 34,
    );
  }

  ProductCompatibilityAssessment _assessDetailedChainLinkCompatibility(
      Map<String, dynamic> specValues) {
    // A connector mates with an exact chain, not with the cassette. For
    // example SM-CN900-11 fits HG 11-speed / LINKGLIDE chains; the bicycle can
    // have a different rear speed count. The current bike context has no
    // confirmed installed-chain identity, so it cannot certify this joint.
    final documentedTargets = (specValues['__reference_claims'] as List? ?? [])
        .whereType<Map>()
        .where((claim) => claim['interface'] == 'connector_chain')
        .expand(
            (claim) => (claim['targets'] as List? ?? []).whereType<String>())
        .toSet();
    // Successor rows: chains the source admits or excludes for this connector.
    final declarations = _specRows(specValues, 'connector_target_declarations');
    String describeTarget(Map<String, dynamic> row) => <String>[
          for (final column in const [
            'target_brand',
            'target_model',
            'target_generation',
            'target_system',
            'chain_class',
          ])
            if (_confirmedText(row[column]) != null)
              _confirmedText(row[column])!,
        ].join(' ');
    final declaredTargets = <String>{
      for (final row in declarations)
        if (!_rowDeclaresAgainst(row) && describeTarget(row).isNotEmpty)
          describeTarget(row),
    };
    final target = documentedTargets.isNotEmpty || declaredTargets.isNotEmpty
        ? {...documentedTargets, ...declaredTargets}.join(', ')
        : specValues['chain_connector_target']?.toString().trim();
    final reuseLimit = _parseIntValue(specValues['connector_reuse_limit']);
    final reuse = specValues['chain_link_reusable'] == false
        ? ' Es de un solo uso.'
        : reuseLimit != null
            ? ' Admite $reuseLimit usos según el fabricante.'
            : '';
    final exclusions = <String>{
      ...(specValues['__reference_claims'] as List? ?? [])
          .whereType<Map>()
          .where((claim) => claim['interface'] == 'connector_chain')
          .expand((claim) =>
              (claim['excludes'] as List? ?? []).whereType<String>()),
      for (final row in declarations)
        if (_rowDeclaresAgainst(row) && describeTarget(row).isNotEmpty)
          describeTarget(row),
    };
    final excluded = exclusions.isEmpty
        ? ''
        : ' El fabricante excluye: ${exclusions.join(', ')}.';
    return ProductCompatibilityAssessment.caution(
      detail: target == null || target.isEmpty
          ? 'Conector; falta documentar las cadenas admitidas y confirmar '
              'el modelo instalado. Las velocidades de la bici no bastan.$reuse'
          : 'Conector declarado para $target. Confirma que la cadena instalada '
              'corresponde a esa referencia y revisa su montaje.$excluded$reuse',
      sortPriority: 34,
    );
  }

  ProductCompatibilityAssessment? _assessCassetteFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final expectedFreehub =
        _canonicalFreehubType(compatibilityContext.freehubType);
    if (_isThreadedRearCogFamily(expectedFreehub)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Cassette no corresponde a bici con ${_freehubTypeLabel(expectedFreehub!)}',
      );
    }

    final expectedSpeed = _chainSpeedFromContext(compatibilityContext);
    if (expectedFreehub == null || expectedSpeed == null) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'Cassette; falta confirmar núcleo y velocidades',
        sortPriority: 32,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Cassette para ${expectedSpeed}v; confirmar núcleo ${_freehubTypeLabel(expectedFreehub)} y rango',
      sortPriority: 24,
    );
  }

  ProductCompatibilityAssessment? _assessFreewheelFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final expectedFreehub =
        _canonicalFreehubType(compatibilityContext.freehubType);
    if (expectedFreehub != null && _isCassetteDriverFamily(expectedFreehub)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Piñón/rueda libre roscada no corresponde a bici con ${_freehubTypeLabel(expectedFreehub)}',
      );
    }

    final expectedSpeed = _chainSpeedFromContext(compatibilityContext);
    if (expectedFreehub == null || expectedSpeed == null) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'Piñón/rueda libre; falta confirmar rosca/driver y velocidades',
        sortPriority: 32,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Piñón/rueda libre para ${expectedSpeed}v; confirmar rosca y rango',
      sortPriority: 24,
    );
  }

  ProductCompatibilityAssessment? _assessFixedCogFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final expectedFreehub =
        _canonicalFreehubType(compatibilityContext.freehubType);
    if (expectedFreehub != null &&
        expectedFreehub != 'fixed_threaded' &&
        expectedFreehub != 'threaded_freewheel') {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Piñón fijo no corresponde a bici con ${_freehubTypeLabel(expectedFreehub)}',
      );
    }

    return const ProductCompatibilityAssessment.caution(
      detail: 'Piñón fijo; confirmar rosca fija, dientes y ancho de cadena',
      sortPriority: 28,
    );
  }

  ProductCompatibilityAssessment? _assessRearDerailleurFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final expectedSpeed = _chainSpeedFromContext(compatibilityContext);
    if (expectedSpeed == null) {
      return const ProductCompatibilityAssessment.caution(
        detail:
            'Cambio trasero; falta confirmar velocidades de transmisión de la bici',
        sortPriority: 34,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Cambio trasero para ${expectedSpeed}v; confirmar indexado, montaje y piñón máximo',
      sortPriority: 26,
    );
  }

  ProductCompatibilityAssessment? _assessFrontDerailleurFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final frontCount = _frontChainringCountFromContext(compatibilityContext);
    if (frontCount == 1) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'La bici está configurada 1x. Añadir un desviador requiere '
            'definir una conversión y confirmar cuadro, montaje, platos y mando; '
            'la configuración actual no acredita esa conversión.',
      );
    }

    if (frontCount == null) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'Desviador delantero; falta confirmar si la bici es 2x o 3x',
        sortPriority: 34,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Desviador delantero para ${frontCount}x; confirmar abrazadera, tiro e indexado',
      sortPriority: 26,
    );
  }

  ProductCompatibilityAssessment? _assessShifterFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final rearSpeed = _chainSpeedFromContext(compatibilityContext);
    final frontCount = _frontChainringCountFromContext(compatibilityContext);
    if (rearSpeed == null && frontCount == null) {
      return const ProductCompatibilityAssessment.caution(
        detail:
            'Shifter; falta confirmar velocidades y configuración de transmisión',
        sortPriority: 34,
      );
    }

    final parts = <String>[
      if (frontCount != null) '${frontCount}x',
      if (rearSpeed != null) '${rearSpeed}v',
    ];
    return ProductCompatibilityAssessment.caution(
      detail: 'Shifter para ${parts.join(' ')}; confirmar lado e indexado',
      sortPriority: 26,
    );
  }

  ProductCompatibilityAssessment? _assessCrankDriveFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext, {
    required String label,
  }) {
    final frontCount = _frontChainringCountFromContext(compatibilityContext);
    final bottomBracketFamily =
        _canonicalBottomBracketFamily(compatibilityContext.bottomBracketFamily);
    if (frontCount == null && bottomBracketFamily == null) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$label; falta confirmar configuración delantera y motor de la bici',
        sortPriority: 34,
      );
    }

    final parts = <String>[
      if (frontCount != null) '${frontCount}x',
      if (bottomBracketFamily != null)
        _bottomBracketFamilyLabel(bottomBracketFamily),
    ];
    return ProductCompatibilityAssessment.caution(
      detail: '$label ${parts.join(' · ')}; confirmar montaje y medidas',
      sortPriority: 28,
    );
  }

  ProductCompatibilityAssessment? _assessDetailedRearCogCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
    required String familyLabel,
  }) {
    final expectedSpeed = _chainSpeedFromContext(compatibilityContext);
    final productSpeeds = _rearCogSpeedsFromSpecs(specValues);
    final expectedFreehub =
        _canonicalFreehubType(compatibilityContext.freehubType);
    // Successors: the spline standard, the accepted-bodies rows and the
    // thread standards of freewheels and fixed cogs. The retired
    // `freehub_type` is the fallback.
    final productFreehubs = _rearCogDriveInterfacesFromSpecs(specValues);
    final refusedFreehubs = _rearCogRefusedDriveInterfacesFromSpecs(specValues);

    if (expectedSpeed != null &&
        productSpeeds.isNotEmpty &&
        !productSpeeds.contains(expectedSpeed)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            '$familyLabel ${_formatSpeedSet(productSpeeds)} no coincide con la bici (${expectedSpeed}v)',
      );
    }

    if (expectedFreehub != null &&
        refusedFreehubs.any((refused) =>
            _areFreehubTypesCompatible(expectedFreehub, refused))) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            '$familyLabel declarado incompatible por el fabricante con ${_freehubTypeLabel(expectedFreehub)}',
      );
    }

    final freehubMatches = expectedFreehub != null &&
        productFreehubs.any((productFreehub) =>
            _areFreehubTypesCompatible(expectedFreehub, productFreehub));
    if (expectedFreehub != null &&
        productFreehubs.isNotEmpty &&
        !freehubMatches) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            '$familyLabel para ${_formatFreehubSet(productFreehubs)} no coincide con la bici (${_freehubTypeLabel(expectedFreehub)})',
      );
    }

    final bikePlatform = _canonicalDrivetrainPlatform(
      compatibilityContext.drivetrainPlatform ??
          compatibilityContext.shiftActuationFamily,
    );
    final productFamilies =
        _drivetrainCompatibilityFamiliesFromSpecs(specValues);
    final productPlatforms = _drivetrainPlatformsFromSpecs(specValues);
    final productLargestCog = _largestCogFromSpecs(specValues);
    final productSmallestCog = _smallestCogFromSpecs(specValues);
    final rangeLabel = productSmallestCog != null && productLargestCog != null
        ? '$productSmallestCog-${productLargestCog}T'
        : productLargestCog != null
            ? 'mayor ${productLargestCog}T'
            : null;
    final hasFamilyConflict = bikePlatform != null &&
        productFamilies.isNotEmpty &&
        hasExplicitDrivetrainFamilyConflict(
          bikePlatform: bikePlatform,
          productFamilies: productFamilies,
        );
    final hasPlatformMismatch = bikePlatform != null &&
        productPlatforms.isNotEmpty &&
        !_anyDrivetrainPlatformCompatible(
          bikePlatform: bikePlatform,
          productPlatforms: productPlatforms,
        );

    final matchedParts = <String>[];
    final unresolvedParts = <String>[];

    if (expectedSpeed != null) {
      if (productSpeeds.contains(expectedSpeed)) {
        matchedParts.add('${expectedSpeed}v');
      } else {
        unresolvedParts.add('velocidades del producto');
      }
    } else if (productSpeeds.isNotEmpty) {
      unresolvedParts.add('velocidades de la bici');
    }

    if (expectedFreehub != null) {
      if (freehubMatches) {
        matchedParts.add(_freehubTypeLabel(expectedFreehub));
      } else {
        unresolvedParts.add('núcleo del producto');
      }
    } else if (productFreehubs.isNotEmpty) {
      unresolvedParts.add('núcleo de la bici');
    }

    if (bikePlatform != null &&
        productPlatforms.isEmpty &&
        productFamilies.isNotEmpty) {
      unresolvedParts.add('plataforma exacta');
    }

    if (productLargestCog == null) {
      unresolvedParts.add('rango/piñón mayor');
    }

    final matched = matchedParts.join(' · ');
    final range = rangeLabel == null ? '' : ' ($rangeLabel)';

    if (hasFamilyConflict) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$familyLabel coincide en base ($matched)$range, pero revisar ecosistema ${_formatDrivetrainCompatibilityFamilySet(productFamilies)} vs ${_drivetrainPlatformLabel(bikePlatform)}',
        sortPriority: 22,
      );
    }

    if (hasPlatformMismatch) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$familyLabel coincide en base ($matched)$range, pero revisar plataforma ${_formatDrivetrainPlatformSet(productPlatforms)} vs ${_drivetrainPlatformLabel(bikePlatform)}',
        sortPriority: 22,
      );
    }

    if (matchedParts.length >= 2 && unresolvedParts.length == 1) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$familyLabel coincide $matched$range; falta confirmar ${unresolvedParts.join(', ')} y excepciones de cuerpo/espaciadores',
        sortPriority: 18,
      );
    }

    if (matchedParts.length >= 2 && unresolvedParts.isEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$familyLabel coincide $matched$range; revisar rango real, cuerpo exacto y posibles separadores/excepciones del sistema',
        sortPriority: 16,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          '$familyLabel$range; ${matchedParts.isNotEmpty ? 'coincide $matched; ' : ''}falta confirmar ${unresolvedParts.isEmpty ? 'ficha completa' : unresolvedParts.join(', ')}',
      sortPriority: 28,
    );
  }

  Set<int> _rearCogSpeedsFromSpecs(Map<String, dynamic> specValues) {
    final speeds = _drivetrainSpeedsFromSpecs(specValues);
    if (speeds.isEmpty) {
      // One row per cog: the row count is the sprocket count.
      final rows = _specRows(specValues, 'cog_sequence');
      if (_isPlausibleChainSpeed(rows.length)) speeds.add(rows.length);
    }
    return speeds;
  }

  int? _largestCogFromSpecs(Map<String, dynamic> specValues) =>
      _parseIntValue(specValues['largest_cog_teeth']) ??
      _extremeIntInRows(_specRows(specValues, 'cog_sequence'), 'teeth',
          largest: true);

  int? _smallestCogFromSpecs(Map<String, dynamic> specValues) =>
      _parseIntValue(specValues['smallest_cog_teeth']) ??
      _extremeIntInRows(_specRows(specValues, 'cog_sequence'), 'teeth',
          largest: false);

  Set<String> _rearCogDriveInterfacesFromSpecs(
      Map<String, dynamic> specValues) {
    final interfaces = <String>{};
    void add(dynamic raw) {
      final canonical = _canonicalFreehubType(raw);
      if (canonical != null) interfaces.add(canonical);
    }

    add(specValues['cassette_spline_standard']);
    for (final row in _affirmativeRows(specValues, 'freehub_bodies_accepted')) {
      add(row['rear_drive_interface']);
    }
    // A thread standard names the receiver as a thread, whatever its pitch.
    if (_hasConfirmedValue(specValues['freewheel_thread_standard'])) {
      interfaces.add('threaded_freewheel');
    }
    if (_hasConfirmedValue(specValues['cog_thread_standard'])) {
      interfaces.add('fixed_threaded');
    }
    if (interfaces.isEmpty) add(specValues['freehub_type']);
    return interfaces;
  }

  Set<String> _rearCogRefusedDriveInterfacesFromSpecs(
      Map<String, dynamic> specValues) {
    return {
      for (final row in _specRows(specValues, 'freehub_bodies_accepted'))
        if (_rowDeclaresAgainst(row) &&
            _canonicalFreehubType(row['rear_drive_interface']) != null)
          _canonicalFreehubType(row['rear_drive_interface'])!,
    };
  }

  ProductCompatibilityAssessment? _assessDetailedRearDerailleurCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    final expectedSpeed = _chainSpeedFromContext(compatibilityContext);
    final expectedLargestCog = compatibilityContext.largestCogTeeth;
    final expectedFrontCount =
        _frontChainringCountFromContext(compatibilityContext);
    // Successor: one row per documented configuration (speeds, cog range,
    // chainrings). The retired scalars stay as the fallback.
    final configurations = _affirmativeRows(
            specValues, 'rear_derailleur_application_configurations')
        .toList(growable: false);
    final productSpeeds = <int>{
      ..._drivetrainSpeedsFromSpecs(specValues),
      for (final row in configurations)
        if (_isPlausibleChainSpeed(_parseIntValue(row['rear_sprocket_count'])))
          _parseIntValue(row['rear_sprocket_count'])!,
    };
    final productMaxCog =
        _parseIntValue(specValues['rear_derailleur_max_teeth']) ??
            _extremeIntInRows(configurations, 'largest_sprocket_max_teeth',
                largest: true);
    final productTotalCapacity =
        _parseIntValue(specValues['rear_derailleur_total_capacity_teeth']) ??
            _extremeIntInRows(configurations, 'total_capacity_teeth',
                largest: true);
    final bikeActuation = _canonicalShiftActuationFamily(
      compatibilityContext.shiftActuationFamily ??
          compatibilityContext.drivetrainPlatform,
    );
    const claimKeys = ['rear_derailleur_compatibility_claims'];
    final productActuations = _shiftActuationsFromSpecs(
      specValues,
      claimKeys: claimKeys,
      ratioKey: 'rear_derailleur_actuation_ratio_declaration',
    );
    final refusedActuations =
        _refusedShiftActuationsFromSpecs(specValues, claimKeys: claimKeys);
    final productCageLength =
        _normalizeCompatibilityValue(specValues['derailleur_cage_length']);
    final productMount =
        _confirmedText(specValues['rear_derailleur_mount_type']);

    if (expectedSpeed != null &&
        productSpeeds.isNotEmpty &&
        !productSpeeds.contains(expectedSpeed)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Cambio trasero ${_formatSpeedSet(productSpeeds)} no coincide con la bici (${expectedSpeed}v)',
      );
    }

    if (expectedLargestCog != null &&
        productMaxCog != null &&
        productMaxCog < expectedLargestCog) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Cambio trasero soporta máximo ${productMaxCog}T, pero la bici necesita ${expectedLargestCog}T',
      );
    }

    if (bikeActuation != null && refusedActuations.contains(bikeActuation)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Cambio trasero declarado no compatible por el fabricante con ${_shiftActuationFamilyLabel(bikeActuation)}',
      );
    }

    final actuationMatches = bikeActuation != null &&
        productActuations.any((actuation) =>
            _areShiftActuationFamiliesCompatible(bikeActuation, actuation));
    if (bikeActuation != null &&
        productActuations.isNotEmpty &&
        !actuationMatches) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Cambio trasero ${_formatShiftActuationSet(productActuations)} no coincide con la bici (${_shiftActuationFamilyLabel(bikeActuation)})',
      );
    }

    Map<String, dynamic>? fittingConfiguration;
    for (final row in configurations) {
      if (_rearDerailleurConfigurationFits(
        row,
        expectedSpeed: expectedSpeed,
        expectedLargestCog: expectedLargestCog,
        expectedFrontCount: expectedFrontCount,
      )) {
        fittingConfiguration = row;
        break;
      }
    }
    final bikeHasDrivetrainFacts = expectedSpeed != null ||
        expectedLargestCog != null ||
        expectedFrontCount != null;
    if (configurations.isNotEmpty &&
        fittingConfiguration == null &&
        bikeHasDrivetrainFacts) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Cambio trasero: ninguna configuración documentada calza con la bici (${_describeBikeDrivetrain(compatibilityContext)}); documenta ${_describeRearDerailleurConfigurations(configurations)}. Confirma con el fabricante antes de instalarlo.',
        sortPriority: 30,
      );
    }

    final matchedParts = <String>[
      if (expectedSpeed != null && productSpeeds.contains(expectedSpeed))
        '${expectedSpeed}v',
      if (expectedLargestCog != null &&
          productMaxCog != null &&
          productMaxCog >= expectedLargestCog)
        'max ${productMaxCog}T',
      if (actuationMatches)
        _formatShiftActuationSet(productActuations
            .where((actuation) =>
                _areShiftActuationFamiliesCompatible(bikeActuation, actuation))
            .toSet()),
      if (fittingConfiguration != null &&
          expectedFrontCount != null &&
          _parseIntValue(fittingConfiguration['front_chainring_count']) ==
              expectedFrontCount)
        '${expectedFrontCount}x',
    ];
    final reviewParts = <String>[
      if (productCageLength != null)
        'montaje${productMount == null ? '' : ' ${productMount.toLowerCase()}'} y caja ${productCageLength.replaceAll('_', ' ')}'
      else if (productMount != null)
        'caja y montaje ${productMount.toLowerCase()}'
      else
        'caja y montaje',
      if (productTotalCapacity != null)
        'capacidad real (${productTotalCapacity}T)'
      else
        'capacidad total',
    ];

    if (matchedParts.isNotEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Cambio trasero coincide ${matchedParts.join(' · ')}; falta confirmar ${reviewParts.join(' y ')}',
        sortPriority: matchedParts.length >= 2 ? 18 : 22,
      );
    }

    return const ProductCompatibilityAssessment.caution(
      detail:
          'Cambio trasero; falta velocidad estructurada del producto o de la bici',
      sortPriority: 30,
    );
  }

  bool _rearDerailleurConfigurationFits(
    Map<String, dynamic> row, {
    required int? expectedSpeed,
    required int? expectedLargestCog,
    required int? expectedFrontCount,
  }) {
    final rowSpeed = _parseIntValue(row['rear_sprocket_count']);
    if (expectedSpeed != null &&
        rowSpeed != null &&
        rowSpeed != expectedSpeed) {
      return false;
    }
    final rowFront = _parseIntValue(row['front_chainring_count']);
    if (expectedFrontCount != null &&
        rowFront != null &&
        rowFront != expectedFrontCount) {
      return false;
    }
    if (expectedLargestCog != null) {
      final maxLargest = _parseIntValue(row['largest_sprocket_max_teeth']);
      if (maxLargest != null && expectedLargestCog > maxLargest) return false;
      final minLargest = _parseIntValue(row['largest_sprocket_min_teeth']);
      if (minLargest != null && expectedLargestCog < minLargest) return false;
    }
    return true;
  }

  String _describeBikeDrivetrain(_BikeCompatibilityContext context) {
    final speed = _chainSpeedFromContext(context);
    final front = _frontChainringCountFromContext(context);
    final parts = <String>[
      if (front != null || speed != null) '${front ?? '?'}x${speed ?? '?'}',
      if (context.largestCogTeeth != null)
        'piñón mayor ${context.largestCogTeeth}T',
    ];
    return parts.isEmpty ? 'sin datos' : parts.join(', ');
  }

  String _describeRearDerailleurConfigurations(
      List<Map<String, dynamic>> configurations) {
    final descriptions = <String>{};
    for (final row in configurations) {
      final front = _parseIntValue(row['front_chainring_count']);
      final rear = _parseIntValue(row['rear_sprocket_count']);
      final minLargest = _parseIntValue(row['largest_sprocket_min_teeth']);
      final maxLargest = _parseIntValue(row['largest_sprocket_max_teeth']);
      final range = minLargest != null && maxLargest != null
          ? ' (mayor $minLargest-${maxLargest}T)'
          : maxLargest != null
              ? ' (mayor hasta ${maxLargest}T)'
              : '';
      descriptions.add('${front ?? '?'}x${rear ?? '?'}$range');
    }
    return descriptions.join(' · ');
  }

  ProductCompatibilityAssessment? _assessDetailedFrontDerailleurCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    final expectedFrontCount =
        _frontChainringCountFromContext(compatibilityContext);
    if (expectedFrontCount == 1) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'La bici está configurada 1x. Añadir un desviador requiere '
            'definir una conversión y confirmar cuadro, montaje, platos y mando; '
            'la configuración actual no acredita esa conversión.',
      );
    }

    final expectedSpeed = _chainSpeedFromContext(compatibilityContext);
    // Successor rows: one per documented chainring configuration.
    final configurations = _affirmativeRows(
            specValues, 'front_derailleur_application_configurations')
        .toList(growable: false);
    final productFrontCounts = _frontChainringCountsFromSpecs(specValues);
    final productSpeeds = <int>{
      for (final row in configurations)
        if (_isPlausibleChainSpeed(_parseIntValue(row['rear_sprocket_count'])))
          _parseIntValue(row['rear_sprocket_count'])!,
    };
    if (expectedFrontCount != null &&
        productFrontCounts.isNotEmpty &&
        !productFrontCounts.contains(expectedFrontCount)) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Desviador delantero ${_formatFrontCountSet(productFrontCounts)} frente a ${expectedFrontCount}x actuales; '
            'confirma cobertura del modelo y si se modifica el conjunto delantero. No está validado como reemplazo directo.',
      );
    }

    if (expectedSpeed != null &&
        productSpeeds.isNotEmpty &&
        !productSpeeds.contains(expectedSpeed)) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Desviador delantero documentado para ${_formatSpeedSet(productSpeeds)}; la bici es ${expectedSpeed}v. Confirma la cobertura con el fabricante.',
        sortPriority: 26,
      );
    }

    if (expectedFrontCount != null &&
        productFrontCounts.contains(expectedFrontCount)) {
      final knownParts = _frontDerailleurKnownParts(
        specValues,
        configurations,
        expectedFrontCount: expectedFrontCount,
      );
      final speedMatch =
          expectedSpeed != null && productSpeeds.contains(expectedSpeed)
              ? ' · ${expectedSpeed}v'
              : '';
      return ProductCompatibilityAssessment.caution(
        detail:
            'Desviador delantero coincide ${expectedFrontCount}x$speedMatch; ${knownParts.isEmpty ? '' : 'ficha: ${knownParts.join(', ')}; '}falta confirmar abrazadera/montaje, tiro y tamaño del plato grande en la bici',
        sortPriority: 22,
      );
    }

    return const ProductCompatibilityAssessment.caution(
      detail:
          'Desviador delantero; falta cantidad de platos estructurada del producto o de la bici',
      sortPriority: 30,
    );
  }

  List<String> _frontDerailleurKnownParts(
    Map<String, dynamic> specValues,
    List<Map<String, dynamic>> configurations, {
    required int expectedFrontCount,
  }) {
    final pull = _confirmedText(specValues['front_derailleur_cable_pull']);
    final mount = _confirmedText(specValues['front_derailleur_mount_type']);
    final clampDiameters = <String>{
      for (final row in _specRows(specValues, 'front_derailleur_clamp_options'))
        if (_parseDoubleValue(row['direct_tube_diameter_mm']) != null)
          _formatMeasurement(
              _parseDoubleValue(row['direct_tube_diameter_mm'])!),
    };
    final topMaxTeeth = _extremeIntInRows(
      configurations.where((row) =>
          _parseIntValue(row['front_chainring_count']) == expectedFrontCount),
      'top_chainring_max_teeth',
      largest: true,
    );
    return <String>[
      if (pull != null) pull.toLowerCase(),
      if (mount != null) mount.toLowerCase(),
      if (clampDiameters.isNotEmpty)
        'abrazadera ${(clampDiameters.toList()..sort()).join('/')} mm',
      if (topMaxTeeth != null) 'plato grande hasta ${topMaxTeeth}T',
    ];
  }

  ProductCompatibilityAssessment? _assessDetailedShifterCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    // Successor rows: one per shifter in the package, with its own side.
    final units = _specRows(specValues, 'shifter_units');
    final unitSides = <String>{
      for (final unit in units)
        if (_canonicalShifterPosition(unit['unit_side']) != null)
          _canonicalShifterPosition(unit['unit_side'])!,
    };
    var position = _canonicalShifterPosition(specValues['shifter_position']);
    if (unitSides.contains('left') && unitSides.contains('right')) {
      position = 'pair';
    } else if (position == null && unitSides.length == 1) {
      position = unitSides.first;
    }
    if (position == null || position == 'universal') {
      return const ProductCompatibilityAssessment.caution(
        detail:
            'Shifter; confirma el lado de instalación y su tiro/indexado delantero o trasero antes de comparar velocidades.',
        sortPriority: 30,
      );
    }
    final checksRearSide = position == 'right' || position == 'pair';
    final checksFrontSide = position == 'left' || position == 'pair';
    final expectedRearSpeed = _chainSpeedFromContext(compatibilityContext);
    final expectedFrontCount =
        _frontChainringCountFromContext(compatibilityContext);
    final productSpeeds = <int>{
      ..._drivetrainSpeedsFromSpecs(specValues),
      ..._shifterRearSpeedsFromSpecs(specValues, units),
    };
    final productFrontCounts = <int>{
      ..._frontChainringCountsFromSpecs(specValues),
      ..._shifterFrontCountsFromSpecs(specValues, units),
    };
    final bikeActuation = _canonicalShiftActuationFamily(
      compatibilityContext.shiftActuationFamily ??
          compatibilityContext.drivetrainPlatform,
    );
    const claimKeys = [
      'shifter_compatibility_claims',
      'shifter_unit_compatibility_claims',
    ];
    final productActuations = <String>{
      ..._shiftActuationsFromSpecs(specValues, claimKeys: claimKeys),
      // A friction (or switchable) shifter pulls any ratio.
      if (_isFrictionShifter(specValues, units)) 'friction_universal',
    };
    final refusedActuations =
        _refusedShiftActuationsFromSpecs(specValues, claimKeys: claimKeys);
    final actuationMatches = bikeActuation != null &&
        productActuations.any((actuation) =>
            _areShiftActuationFamiliesCompatible(bikeActuation, actuation));

    final checks = <ProductCompatibilityAssessment>[];

    if (checksRearSide &&
        bikeActuation != null &&
        refusedActuations.contains(bikeActuation)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Shifter declarado no compatible por el fabricante con ${_shiftActuationFamilyLabel(bikeActuation)}',
      );
    }

    if (checksRearSide &&
        bikeActuation != null &&
        productActuations.isNotEmpty &&
        !actuationMatches) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Shifter ${_formatShiftActuationSet(productActuations)} no coincide con la bici (${_shiftActuationFamilyLabel(bikeActuation)})',
      );
    }

    if (checksRearSide) {
      if (expectedRearSpeed != null && productSpeeds.isNotEmpty) {
        if (!productSpeeds.contains(expectedRearSpeed)) {
          return ProductCompatibilityAssessment.incompatible(
            detail:
                'Shifter ${_formatSpeedSet(productSpeeds)} no coincide con la bici (${expectedRearSpeed}v)',
          );
        }
        checks.add(ProductCompatibilityAssessment.compatible(
          detail: '${expectedRearSpeed}v',
        ));
      }
    }

    if (checksFrontSide &&
        expectedFrontCount != null &&
        productFrontCounts.isNotEmpty) {
      if (!productFrontCounts.contains(expectedFrontCount)) {
        return ProductCompatibilityAssessment.caution(
          detail:
              'Shifter ${_formatFrontCountSet(productFrontCounts)} frente a ${expectedFrontCount}x actuales; '
              'requiere cobertura explícita del modelo o una conversión validada. No se presume que sobren posiciones.',
        );
      }
      checks.add(ProductCompatibilityAssessment.compatible(
        detail: '${expectedFrontCount}x',
      ));
    }

    if (checksRearSide && actuationMatches) {
      checks.add(ProductCompatibilityAssessment.compatible(
        detail: _formatShiftActuationSet(productActuations
            .where((actuation) =>
                _areShiftActuationFamiliesCompatible(bikeActuation, actuation))
            .toSet()),
      ));
    }

    final style = _confirmedText(specValues['shifter_control_style']);
    final styleSuffix =
        style == null ? '' : ' Manilla: ${style.toLowerCase()}.';

    if (checks.isNotEmpty) {
      final matchedDetails = checks.map((check) => check.detail).join(' · ');
      final exactRearMatch = position == 'right' &&
          expectedRearSpeed != null &&
          productSpeeds.contains(expectedRearSpeed) &&
          actuationMatches;

      if (exactRearMatch) {
        return ProductCompatibilityAssessment.caution(
          detail:
              'Shifter coincide en $matchedDetails; confirma modelo y generación del cambio y su interfaz de control.$styleSuffix',
          sortPriority: 14,
        );
      }

      final reviewParts = <String>[
        if (position == 'right' &&
            (bikeActuation == null || productActuations.isEmpty))
          'familia de indexado exacta',
        if (position == 'left' || position == 'pair') 'tiro/indexado delantero',
      ];

      return ProductCompatibilityAssessment.caution(
        detail:
            'Shifter coincide $matchedDetails; falta confirmar ${reviewParts.isEmpty ? 'ficha completa' : reviewParts.join(', ')}$styleSuffix',
        sortPriority: 22,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Shifter; falta ficha de lado/velocidades o configuración de la bici$styleSuffix',
      sortPriority: 30,
    );
  }

  /// `shifter_indexed_positions` is «Velocidades» for either side: 2 or 3
  /// on a front shifter, 5 to 13 on a rear one. The two ranges never meet,
  /// so the number tells which comparison it belongs to.
  Set<int> _shifterRearSpeedsFromSpecs(
    Map<String, dynamic> specValues,
    List<Map<String, dynamic>> units,
  ) {
    final speeds = <int>{};
    void add(dynamic raw) {
      final value = _parseIntValue(raw);
      if (value != null && value >= 5 && _isPlausibleChainSpeed(value)) {
        speeds.add(value);
      }
    }

    add(specValues['shifter_indexed_positions']);
    for (final unit in units) {
      if (_canonicalShifterPosition(unit['unit_side']) != 'right') continue;
      add(unit['indexed_positions']);
      speeds.addAll(_parseChainSpeedValues(unit['declared_speeds']));
    }
    return speeds;
  }

  Set<int> _shifterFrontCountsFromSpecs(
    Map<String, dynamic> specValues,
    List<Map<String, dynamic>> units,
  ) {
    final counts = <int>{};
    void add(dynamic raw) {
      final value = _parseIntValue(raw);
      if (value != null && value >= 2 && value <= 3) counts.add(value);
    }

    add(specValues['shifter_indexed_positions']);
    for (final unit in units) {
      if (_canonicalShifterPosition(unit['unit_side']) != 'left') continue;
      add(unit['indexed_positions']);
    }
    return counts;
  }

  bool _isFrictionShifter(
    Map<String, dynamic> specValues,
    List<Map<String, dynamic>> units,
  ) {
    bool friction(dynamic raw) {
      if (raw == null) return false;
      final normalized = _normalizeText(raw.toString());
      return normalized.contains('friccion') || normalized.contains('friction');
    }

    return friction(specValues['shifter_actuation_mode']) ||
        units.any((unit) => friction(unit['actuation_mode']));
  }

  ProductCompatibilityAssessment? _assessDetailedBottomBracketCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
    required String familyLabel,
  }) {
    final reading = _readBottomBracket(specValues);
    final expectedFamily =
        _canonicalBottomBracketShell(compatibilityContext.bottomBracketFamily);
    final expectedShellWidth = compatibilityContext.bbShellWidthMm;
    final expectedShellDiameter = compatibilityContext.bbShellDiameterMm;
    final expectedSpindleInterface =
        _canonicalSpindleInterface(compatibilityContext.spindleInterface);

    if (expectedFamily != null &&
        reading.shells.isNotEmpty &&
        reading.shells.every(
            (shell) => _bottomBracketShellsConflict(expectedFamily, shell))) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            '$familyLabel ${_bottomBracketFamilyLabel(reading.shells.first)} no permite montaje directo en la caja ${_bottomBracketFamilyLabel(expectedFamily)}',
      );
    }

    if (expectedFamily != null &&
        reading.refusedShells.contains(expectedFamily) &&
        !reading.shells.contains(expectedFamily)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            '$familyLabel declarado incompatible por el fabricante con la caja ${_bottomBracketFamilyLabel(expectedFamily)}',
      );
    }

    if (expectedSpindleInterface != null &&
        reading.refusedSpindles.contains(expectedSpindleInterface) &&
        !reading.spindles.contains(expectedSpindleInterface)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            '$familyLabel declarado incompatible por el fabricante con eje ${_spindleInterfaceLabel(expectedSpindleInterface)}',
      );
    }

    // A scalar is not an exhaustive list of supported shell configurations.
    // Shimano MAFC002 has 68/73 AND press-fit 89.5/92 spacer configurations.
    final differences = <String>[
      if (expectedShellDiameter != null &&
          reading.diameters.isNotEmpty &&
          !reading.diameters.contains(expectedShellDiameter))
        'diámetro de caja ${reading.diameters.map(_formatMeasurement).join('/')} frente a ${_formatMeasurement(expectedShellDiameter)} mm',
      if (expectedShellWidth != null &&
          reading.hasWidths &&
          !reading.coversWidth(expectedShellWidth))
        'ancho de caja ${reading.describeWidths()} frente a ${_formatMeasurement(expectedShellWidth)} mm',
      if (expectedSpindleInterface != null &&
          reading.spindles.isNotEmpty &&
          !reading.spindles.contains(expectedSpindleInterface))
        'interfaz del eje fuera de la cobertura registrada',
    ];
    if (differences.isNotEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$familyLabel: ${differences.join(' · ')}; confirma medidas, modelo y configuraciones admitidas. No se autoriza un adaptador ni montaje directo.',
        sortPriority: 34,
      );
    }

    final matchedParts = _matchedBottomBracketParts(
      compatibilityContext: compatibilityContext,
      reading: reading,
    );
    final spindleLength = reading.spindleLengthMm == null
        ? ''
        : ' Eje de ${_formatMeasurement(reading.spindleLengthMm!)} mm.';

    if (matchedParts.isNotEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$familyLabel coincide ${matchedParts.join(' · ')}; falta confirmar estándar real del shell, montaje y combinación completa del sistema.$spindleLength',
        sortPriority: matchedParts.length >= 2 ? 18 : 22,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          '$familyLabel; falta el tipo de motor del producto o de la bici.$spindleLength',
      sortPriority: 32,
    );
  }

  ProductCompatibilityAssessment? _assessDetailedCranksetCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
    required String familyLabel,
  }) {
    final expectedSpindle =
        _canonicalSpindleInterface(compatibilityContext.spindleInterface);
    final productSpindles = _crankSpindleInterfacesFromSpecs(specValues);
    final expectedShell =
        _canonicalBottomBracketShell(compatibilityContext.bottomBracketFamily);
    final expectedShellWidth = compatibilityContext.bbShellWidthMm;
    final expectedFrontCount =
        _frontChainringCountFromContext(compatibilityContext);
    final productFrontCounts = _frontChainringCountsFromSpecs(specValues);
    // Successor rows: the bottom bracket this crank needs, combination by
    // combination, and the one it ships with.
    final requiredShells =
        _affirmativeRows(specValues, 'bottom_bracket_required')
            .toList(growable: false);
    if (expectedFrontCount != null &&
        productFrontCounts.isNotEmpty &&
        !productFrontCounts.contains(expectedFrontCount)) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$familyLabel ${_formatFrontCountSet(productFrontCounts)} frente a ${expectedFrontCount}x actuales; '
            'requiere definir la conversión, línea de cadena, cuadro, mando y desviador. No está validado como reemplazo directo.',
      );
    }

    if (expectedSpindle != null &&
        productSpindles.isNotEmpty &&
        !productSpindles.contains(expectedSpindle)) {
      return const ProductCompatibilityAssessment.caution(
        detail:
            'La interfaz del eje difiere del sistema instalado; confirma el motor que necesita, el cuadro y la configuración exacta del crankset.',
        sortPriority: 34,
      );
    }

    Map<String, dynamic>? fittingRequirement;
    var requirementConflicts = false;
    if (expectedShell != null && requiredShells.isNotEmpty) {
      for (final row in requiredShells) {
        final shell = _canonicalBottomBracketShell(row['bb_shell_interface']);
        if (shell == null) continue;
        if (_bottomBracketShellsConflict(expectedShell, shell)) continue;
        final width = _parseDoubleValue(row['bb_shell_width_mm']);
        if (expectedShellWidth != null &&
            width != null &&
            !_sameNumericValue(width, expectedShellWidth)) {
          continue;
        }
        fittingRequirement = row;
        break;
      }
      requirementConflicts = fittingRequirement == null &&
          requiredShells.every((row) {
            final shell =
                _canonicalBottomBracketShell(row['bb_shell_interface']);
            return shell != null &&
                _bottomBracketShellsConflict(expectedShell, shell);
          });
    }
    if (requirementConflicts) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$familyLabel necesita motor ${_describeShellRequirements(requiredShells)}; la bici tiene caja ${_bottomBracketFamilyLabel(expectedShell!)}. Confirma el motor y el cuadro antes de elegirlo.',
        sortPriority: 34,
      );
    }

    final matchedParts = <String>[
      if (expectedSpindle != null && productSpindles.contains(expectedSpindle))
        _spindleInterfaceLabel(expectedSpindle),
      if (expectedFrontCount != null &&
          productFrontCounts.contains(expectedFrontCount))
        '${expectedFrontCount}x',
      if (fittingRequirement != null)
        'motor ${_describeShellRequirements([fittingRequirement])}',
    ];
    final knownParts = _crankKnownParts(specValues);
    final known = knownParts.isEmpty ? '' : ' Ficha: ${knownParts.join(', ')}.';

    if (matchedParts.isNotEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$familyLabel coincide ${matchedParts.join(' · ')}; ${expectedShell == null ? '' : 'cuadro ${_bottomBracketFamilyLabel(expectedShell)}. '}Falta confirmar línea de cadena, largo, montaje y estándar real del crankset.$known',
        sortPriority: 20,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          '$familyLabel; falta la ficha de los platos o del motor, o datos de la bici.$known',
      sortPriority: 32,
    );
  }

  /// The crank's spindle: the retired scalar, then the declared junction rows
  /// (designation, taper standard or geometry), then its construction.
  Set<String> _crankSpindleInterfacesFromSpecs(
      Map<String, dynamic> specValues) {
    final interfaces = <String>{};
    void add(dynamic raw) {
      final canonical = _canonicalSpindleInterface(raw);
      if (canonical != null) interfaces.add(canonical);
    }

    add(specValues['spindle_interface']);
    for (final row
        in _affirmativeRows(specValues, 'crank_axle_interface_declarations')) {
      final before = interfaces.length;
      add(row['designation']);
      if (interfaces.length == before) add(row['taper_standard']);
      if (interfaces.length == before &&
          _normalizeText((row['interface_geometry'] ?? '').toString())
              .contains('cuadrad')) {
        interfaces.add('square_taper');
      }
    }
    if (interfaces.isEmpty) {
      final construction = _normalizeText(
          (specValues['crankset_construction'] ?? '').toString());
      if (construction.contains('una pieza')) interfaces.add('one_piece');
    }
    return interfaces;
  }

  String _describeShellRequirements(List<Map<String, dynamic>> rows) {
    final descriptions = <String>{};
    for (final row in rows) {
      final shell = _canonicalBottomBracketShell(row['bb_shell_interface']);
      final width = _parseDoubleValue(row['bb_shell_width_mm']);
      if (shell == null) continue;
      descriptions.add(
          '${_bottomBracketFamilyLabel(shell)}${width == null ? '' : ' ${_formatMeasurement(width)} mm'}');
    }
    return descriptions.isEmpty ? 'documentado' : descriptions.join('/');
  }

  List<String> _crankKnownParts(Map<String, dynamic> specValues) {
    final armLength = _parseDoubleValue(specValues['crank_arm_length_mm']);
    final rings = _specRows(specValues, 'chainring_teeth_rows');
    final teeth = <int>[
      for (final row in rings)
        if (_parseIntValue(row['teeth']) != null) _parseIntValue(row['teeth'])!,
    ]..sort((a, b) => b.compareTo(a));
    final supplied =
        _affirmativeRows(specValues, 'crankset_bottom_bracket_supplied')
            .toList(growable: false);
    final construction = _confirmedText(specValues['crankset_construction']);
    return <String>[
      if (armLength != null) 'biela ${_formatMeasurement(armLength)} mm',
      if (teeth.isNotEmpty) 'platos ${teeth.join('-')}T',
      if (supplied.isNotEmpty)
        'trae motor ${_describeSuppliedBottomBrackets(supplied)}',
      if (construction != null) construction.toLowerCase(),
    ];
  }

  String _describeSuppliedBottomBrackets(List<Map<String, dynamic>> rows) {
    final descriptions = <String>{};
    for (final row in rows) {
      final shell = _canonicalBottomBracketShell(row['shell_interface']);
      final width = _parseDoubleValue(row['shell_width_mm']);
      final model = _confirmedText(row['bb_model_code']);
      final parts = <String>[
        if (shell != null) _bottomBracketFamilyLabel(shell),
        if (width != null) '${_formatMeasurement(width)} mm',
        if (model != null) model,
      ];
      if (parts.isNotEmpty) descriptions.add(parts.join(' '));
    }
    return descriptions.isEmpty ? 'incluido' : descriptions.join('/');
  }

  List<String> _matchedBottomBracketParts({
    required _BikeCompatibilityContext compatibilityContext,
    required _BottomBracketReading reading,
  }) {
    final expectedFamily =
        _canonicalBottomBracketShell(compatibilityContext.bottomBracketFamily);
    final expectedShellWidth = compatibilityContext.bbShellWidthMm;
    final expectedShellDiameter = compatibilityContext.bbShellDiameterMm;
    final expectedSpindleInterface =
        _canonicalSpindleInterface(compatibilityContext.spindleInterface);

    return <String>[
      if (expectedFamily != null && reading.shells.contains(expectedFamily))
        _bottomBracketFamilyLabel(expectedFamily),
      if (expectedShellWidth != null &&
          reading.hasWidths &&
          reading.coversWidth(expectedShellWidth))
        '${_formatMeasurement(expectedShellWidth)} mm',
      if (expectedShellDiameter != null &&
          reading.diameters.contains(expectedShellDiameter))
        'diam ${_formatMeasurement(expectedShellDiameter)} mm',
      if (expectedSpindleInterface != null &&
          reading.spindles.contains(expectedSpindleInterface))
        _spindleInterfaceLabel(expectedSpindleInterface),
    ];
  }

  /// Everything a bottom bracket piece says about the shell and the spindle,
  /// successors first: `bb_installation_claims` (shell + width per
  /// configuration), `bb_shell_ports` (measured thread or press seat),
  /// `bb_accepted_spindles`, the piece's own `spindle_interface`; then the
  /// retired `bb_shell_standard`, `bottom_bracket_family`, `bb_shell_width_mm`,
  /// `bb_shell_diameter_mm` and `spindle_interface_accepted`.
  _BottomBracketReading _readBottomBracket(Map<String, dynamic> specValues) {
    final shells = <String>{};
    final refusedShells = <String>{};
    final widths = <_WidthRange>[];
    for (final row in _specRows(specValues, 'bb_installation_claims')) {
      final shell = _canonicalBottomBracketShell(row['shell_designation']);
      if (_rowDeclaresAgainst(row)) {
        if (shell != null) refusedShells.add(shell);
        continue;
      }
      if (shell != null) shells.add(shell);
      final exact = _parseDoubleValue(row['width_mm']);
      final min = _parseDoubleValue(row['width_min_mm']);
      final max = _parseDoubleValue(row['width_max_mm']);
      if (exact != null) {
        widths.add(_WidthRange(exact, exact));
      } else if (min != null || max != null) {
        widths.add(_WidthRange(min ?? max!, max ?? min!));
      }
    }
    if (shells.isEmpty) {
      final fromPorts =
          _shellFromPorts(_specRows(specValues, 'bb_shell_ports'));
      if (fromPorts != null) shells.add(fromPorts);
    }
    if (shells.isEmpty) {
      final legacy = _canonicalBottomBracketShell(
          specValues['bb_shell_standard'] ??
              specValues['bottom_bracket_family']);
      if (legacy != null) shells.add(legacy);
    }
    if (widths.isEmpty) {
      final legacy = _parseDoubleValue(specValues['bb_shell_width_mm']);
      if (legacy != null) widths.add(_WidthRange(legacy, legacy));
    }

    final spindles = <String>{};
    final refusedSpindles = <String>{};
    for (final row in _specRows(specValues, 'bb_accepted_spindles')) {
      final spindle = _canonicalSpindleInterface(row['interface']) ??
          _canonicalSpindleInterface(row['standard']);
      if (spindle == null) continue;
      (_rowDeclaresAgainst(row) ? refusedSpindles : spindles).add(spindle);
    }
    final own = _canonicalSpindleInterface(specValues['spindle_interface']);
    if (own != null) spindles.add(own);
    if (spindles.isEmpty) {
      spindles.addAll(_acceptedSpindleInterfaces(specValues));
    }

    final diameter = _parseDoubleValue(specValues['bb_shell_diameter_mm']);
    return _BottomBracketReading(
      shells: shells,
      refusedShells: refusedShells,
      widths: widths,
      diameters: {if (diameter != null) diameter},
      spindles: spindles,
      refusedSpindles: refusedSpindles,
      spindleLengthMm: _parseDoubleValue(specValues['spindle_length_mm']),
    );
  }

  /// The shell family a measured port implies: a 1.37" x 24 tpi thread is
  /// BSA, 36 mm x 24 is Italian, 47 mm is T47; a press seat of 41 mm is
  /// BB86/BB92, 42 mm is BB30, 46 mm is PF30/BB386, 51.5 mm is American.
  String? _shellFromPorts(List<Map<String, dynamic>> rows) {
    for (final row in rows) {
      if (_normalizeText((row['mates_with'] ?? '').toString())
          .contains('otra copa')) {
        continue;
      }
      final designated = _canonicalBottomBracketShell(row['designation']);
      if (designated != null) return designated;
      final form = _normalizeText((row['form'] ?? '').toString());
      var diameter = _parseDoubleValue(row['diameter']);
      if (diameter == null) continue;
      if (_normalizeText((row['diameter_unit'] ?? 'mm').toString()) == 'in') {
        diameter *= 25.4;
      }
      final pitch = _parseDoubleValue(row['pitch']);
      final pitchUnit = _normalizeText((row['pitch_unit'] ?? '').toString());
      if (form.contains('rosca')) {
        if (diameter >= 34.5 && diameter <= 35.0) {
          if (pitch == null || pitchUnit == 'tpi' && pitch == 24) {
            return 'bsa_threaded';
          }
          continue;
        }
        if (diameter > 35.0 && diameter < 35.5) continue; // French or Swiss
        if (diameter >= 35.8 && diameter <= 36.2) return 'italian_threaded';
        if (diameter >= 46.8 && diameter <= 47.2) return 't47_threaded';
        continue;
      }
      if (form.contains('presion')) {
        if (diameter >= 40.8 && diameter <= 41.4) return 'pressfit';
        if (diameter >= 41.8 && diameter <= 42.2) return 'bb30_pf30';
        if (diameter >= 45.8 && diameter <= 46.2) return 'pressfit';
        if (diameter >= 51.0 && diameter <= 52.0) return 'one_piece';
        if (diameter >= 36.8 && diameter <= 37.2) return 'spanish_bmx';
      }
    }
    return null;
  }

  ProductCompatibilityAssessment _assessDrivetrainKitCompatibility() {
    // A package can contain different component families. Neither the bike's
    // current crank system nor unscoped package fields describe its members.
    // Member profiles and the assembly relations must be assessed explicitly.
    return const ProductCompatibilityAssessment.caution(
      detail:
          'Kit de transmisión; falta comprobar la ficha y el montaje de cada componente incluido, además de las uniones del conjunto.',
      sortPriority: 34,
    );
  }

  ProductCompatibilityAssessment? _assessDetailedChainringCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    final expectedSpeed = _chainSpeedFromContext(compatibilityContext);
    final productSpeeds = _drivetrainSpeedsFromSpecs(specValues);
    final expectedWidths = _expectedChainWidthFamilies(compatibilityContext);
    final productWidths = _chainWidthFamiliesFromSpecs(specValues);
    final bikePlatform = _canonicalDrivetrainPlatform(
      compatibilityContext.drivetrainPlatform ??
          compatibilityContext.shiftActuationFamily,
    );
    final productFamilies =
        _drivetrainCompatibilityFamiliesFromSpecs(specValues);
    const claimKeys = ['chainring_compatibility_claims'];
    final productPlatforms = <String>{
      ..._drivetrainPlatformsFromSpecs(specValues),
      ..._declaredPlatformsFromRows(specValues, claimKeys),
    };
    final refusedPlatforms = _refusedPlatformsFromRows(specValues, claimKeys);
    final label = _chainringPieceLabel(specValues);

    if (expectedSpeed != null &&
        productSpeeds.isNotEmpty &&
        !productSpeeds.contains(expectedSpeed)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            '$label ${_formatSpeedSet(productSpeeds)} no coincide con la bici (${expectedSpeed}v)',
      );
    }

    if (expectedWidths.isNotEmpty &&
        productWidths.isNotEmpty &&
        expectedWidths.intersection(productWidths).isEmpty) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            '$label ${_formatChainWidthSet(productWidths)} no coincide con la bici (${_formatChainWidthSet(expectedWidths)})',
      );
    }

    if (bikePlatform != null && refusedPlatforms.contains(bikePlatform)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            '$label declarado no intercambiable por el fabricante con ${_drivetrainPlatformLabel(bikePlatform)}',
      );
    }

    if (bikePlatform != null &&
        productFamilies.isNotEmpty &&
        hasExplicitDrivetrainFamilyConflict(
          bikePlatform: bikePlatform,
          productFamilies: productFamilies,
        )) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$label coincide en base, pero revisar ecosistema ${_formatDrivetrainCompatibilityFamilySet(productFamilies)} vs ${_drivetrainPlatformLabel(bikePlatform)}',
        sortPriority: 22,
      );
    }

    if (bikePlatform != null &&
        productPlatforms.isNotEmpty &&
        !_anyDrivetrainPlatformCompatible(
          bikePlatform: bikePlatform,
          productPlatforms: productPlatforms,
        )) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$label coincide en base, pero revisar plataforma ${_formatDrivetrainPlatformSet(productPlatforms)} vs ${_drivetrainPlatformLabel(bikePlatform)}',
        sortPriority: 22,
      );
    }

    final matchedParts = <String>[
      if (expectedSpeed != null && productSpeeds.contains(expectedSpeed))
        '${expectedSpeed}v',
      if (expectedWidths.isNotEmpty &&
          productWidths.isNotEmpty &&
          expectedWidths.intersection(productWidths).isNotEmpty)
        _formatChainWidthSet(productWidths),
      if (bikePlatform != null &&
          productPlatforms.isNotEmpty &&
          _anyDrivetrainPlatformCompatible(
            bikePlatform: bikePlatform,
            productPlatforms: productPlatforms,
          ))
        _formatDrivetrainPlatformSet(productPlatforms),
    ];
    final knownParts = _chainringKnownParts(specValues);
    final known = knownParts.isEmpty ? '' : 'ficha: ${knownParts.join(', ')}; ';

    if (matchedParts.isNotEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$label coincide ${matchedParts.join(' · ')}; ${known}falta confirmar BCD/montaje de la biela instalada y offset',
        sortPriority: matchedParts.length >= 2 ? 20 : 24,
      );
    }

    if (knownParts.isNotEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '$label; ${known}falta confirmar BCD/montaje de la biela instalada, velocidades y offset',
        sortPriority: 30,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          '$label; falta velocidad o datos de montaje estructurados para confirmar compatibilidad',
      sortPriority: 32,
    );
  }

  String _chainringPieceLabel(Map<String, dynamic> specValues) {
    final kind =
        _normalizeText((specValues['chainring_package_kind'] ?? '').toString());
    if (kind.contains('juego')) {
      final count = _parseIntValue(specValues['chainring_set_member_count']) ??
          _specRows(specValues, 'chainring_set_members').length;
      return count > 0 ? 'Juego de $count platos' : 'Juego de platos';
    }
    return 'Corona/plato';
  }

  List<String> _chainringKnownParts(Map<String, dynamic> specValues) {
    final members = _specRows(specValues, 'chainring_set_members');
    final memberTeeth = <int>[
      for (final row in members)
        if (_parseIntValue(row['teeth']) != null) _parseIntValue(row['teeth'])!,
    ]..sort((a, b) => b.compareTo(a));
    final teeth = _parseIntValue(specValues['teeth_count']);
    final bcd = _parseDoubleValue(specValues['chainring_bcd_mm']) ??
        (members.isEmpty ? null : _parseDoubleValue(members.first['bcd_mm']));
    final mount = _confirmedText(specValues['chainring_mount_type']);
    final position = _confirmedText(specValues['chainring_position']);
    final narrowWide = specValues['narrow_wide'] == true;
    return <String>[
      if (memberTeeth.isNotEmpty)
        'platos ${memberTeeth.join('-')}T'
      else if (teeth != null)
        '${teeth}T',
      if (bcd != null) 'BCD ${_formatMeasurement(bcd)} mm',
      if (mount != null) mount.toLowerCase(),
      if (position != null && memberTeeth.isEmpty)
        'posición ${position.toLowerCase()}',
      if (narrowWide) 'narrow-wide',
    ];
  }

  ProductCompatibilityAssessment? _assessDetailedHubCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    final wheelPosition = _canonicalWheelPosition(_firstSpecValue(
        specValues, const ['hub_package_position', 'wheel_position']));
    final hubSpacingMm = _parseDoubleValue(
        _firstSpecValue(specValues, const ['hub_old_mm', 'hub_spacing_mm']));
    final spokeHoles = _parseIntValue(
        _firstSpecValue(specValues, const ['spoke_hole_count', 'spoke_holes']));
    final freehubType = _canonicalFreehubType(_firstSpecValue(
        specValues, const ['freehub_type', 'hub_drive_receiver_kind']));
    // El eje de la maza con los códigos de la ficha (paso F.2): el tipo y
    // diámetro exactos, o sólo el tipo de montaje de la plantilla sucesora.
    final axleCode = _axleCode(specValues['axle_type']);
    final axleKind = axleCode != null
        ? _axleKindForCode(axleCode)
        : _axleKindFromMountLabel(specValues['hub_axle_mount_kind']);

    if (wheelPosition == null &&
        hubSpacingMm == null &&
        spokeHoles == null &&
        freehubType == null &&
        axleKind == null) {
      return null;
    }

    if (wheelPosition == 'set') {
      // A front + rear package describes each hub in its own row; the single
      // width, count and driver of this rule belong to one hub, not to a set.
      return const ProductCompatibilityAssessment.caution(
        detail:
            'Maza; juego delantero + trasero: revisar cada maza del envase (ancho, perforaciones y núcleo)',
        sortPriority: 20,
      );
    }

    if (wheelPosition == null || wheelPosition == 'both') {
      return const ProductCompatibilityAssessment.caution(
        detail: 'Maza; la ficha debe confirmar si es delantera o trasera',
        sortPriority: 20,
      );
    }

    final isFront = wheelPosition == 'front';
    final expectedSpacing = isFront
        ? compatibilityContext.frontHubSpacingMm
        : compatibilityContext.rearHubSpacingMm;
    final expectedSpokeHoles = isFront
        ? compatibilityContext.frontSpokeHoles
        : compatibilityContext.rearSpokeHoles;
    final expectedFreehubType = isFront
        ? null
        : _canonicalFreehubType(compatibilityContext.freehubType);
    final expectedAxle = isFront
        ? compatibilityContext.frontAxleInterface
        : compatibilityContext.rearAxleInterface;

    if (hubSpacingMm != null &&
        expectedSpacing != null &&
        !_sameNumericValue(hubSpacingMm, expectedSpacing)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Maza ${_wheelPositionLabel(wheelPosition)} ${_formatMeasurement(hubSpacingMm)} mm no coincide con la bici (${_formatMeasurement(expectedSpacing)} mm)',
      );
    }

    // The successor field names the receiver kind (cassette core, freewheel
    // thread, fixed thread, BMX driver) and not the spline. A cassette core
    // refutes a threaded bicycle, but which spline it carries stays open.
    final productHasUnsplinedCore = freehubType == 'cassette_body';
    if (!isFront &&
        productHasUnsplinedCore &&
        expectedFreehubType != null &&
        _isThreadedRearCogFamily(expectedFreehubType)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Maza trasera con núcleo de cassette no coincide con la bici (${_freehubTypeLabel(expectedFreehubType)})',
      );
    }

    if (!isFront &&
        freehubType != null &&
        !productHasUnsplinedCore &&
        expectedFreehubType != null &&
        !_areFreehubTypesCompatible(expectedFreehubType, freehubType)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Maza trasera con núcleo ${_freehubTypeLabel(freehubType)} no coincide con la bici (${_freehubTypeLabel(expectedFreehubType)})',
      );
    }

    final matchedParts = <String>[];
    final unresolvedParts = <String>[];
    final assemblyConditions = <String>[];
    if (!isFront && productHasUnsplinedCore) {
      unresolvedParts.add('estriado del núcleo (HG, Micro Spline, XD)');
    }

    if (hubSpacingMm != null) {
      if (expectedSpacing != null) {
        matchedParts.add('ancho ${_formatMeasurement(hubSpacingMm)} mm');
      } else {
        unresolvedParts.add('ancho del cuadro/horquilla');
      }
    }

    if (spokeHoles != null) {
      if (expectedSpokeHoles == spokeHoles) {
        matchedParts.add('${spokeHoles}H');
      } else if (expectedSpokeHoles != null) {
        // The assembly counterpart is not identified by a bicycle's count.
        assemblyConditions.add(
          'maza ${spokeHoles}H frente a ${expectedSpokeHoles}H registrados en la rueda ${_wheelPositionLabel(wheelPosition)}: confirmar el aro que se usará y el patrón de armado',
        );
      } else {
        unresolvedParts.add('perforaciones de la rueda');
        if (compatibilityContext.aggregateSpokeHoles != null) {
          assemblyConditions.add(
            'maza ${spokeHoles}H; la bici registra ${compatibilityContext.aggregateSpokeHoles}H sin distinguir rueda',
          );
        }
      }
    }

    if (!isFront && freehubType != null && !productHasUnsplinedCore) {
      if (expectedFreehubType != null) {
        matchedParts.add('núcleo ${_freehubTypeLabel(freehubType)}');
      } else {
        unresolvedParts.add('núcleo de la bici');
      }
    }

    // Un eje distinto no descarta la maza: muchas cambian de cierre rápido a
    // pasante con las tapas del fabricante. Se dice como condición.
    var axleMatched = false;
    if (axleKind != null) {
      final expectedKind =
          expectedAxle == null ? null : _axleKindForCode(expectedAxle);
      if (expectedAxle == null) {
        unresolvedParts
            .add('eje de la rueda ${_wheelPositionLabel(wheelPosition)}');
      } else if (axleCode != null && axleCode == expectedAxle) {
        matchedParts.add('eje ${axleInterfaceLabel(axleCode)!.toLowerCase()}');
        axleMatched = true;
      } else if (axleCode == null && axleKind == expectedKind) {
        matchedParts.add('tipo de eje (${_axleKindLabel(axleKind)})');
        assemblyConditions.add(
          'confirmar el diámetro: la bici tiene ${axleInterfaceLabel(expectedAxle)!.toLowerCase()}',
        );
      } else {
        assemblyConditions.add(
          'eje ${axleCode == null ? _axleKindLabel(axleKind) : axleInterfaceLabel(axleCode)!.toLowerCase()} '
          'frente a ${axleInterfaceLabel(expectedAxle)!.toLowerCase()} en la bici: '
          'sólo calza con las tapas o el eje de conversión de esa maza',
        );
      }
    }

    if (!isFront &&
        matchedParts.isNotEmpty &&
        unresolvedParts.isEmpty &&
        assemblyConditions.isEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Maza ${_wheelPositionLabel(wheelPosition)} coincide ${matchedParts.join(' · ')}; revisar generación/largo real del cuerpo${axleMatched ? '' : ', eje'} y estándar del conjunto',
        sortPriority: 16,
      );
    }

    if (matchedParts.isNotEmpty &&
        unresolvedParts.isEmpty &&
        assemblyConditions.isEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Maza ${_wheelPositionLabel(wheelPosition)} coincide en ${matchedParts.join(' · ')}; '
            '${axleMatched ? 'faltan retención y montaje de freno.' : 'faltan eje, retención y montaje de freno.'}',
      );
    }

    final detailParts = <String>[
      'Maza ${_wheelPositionLabel(wheelPosition)}',
      if (matchedParts.isNotEmpty) 'coincide ${matchedParts.join(' · ')}',
      ...assemblyConditions,
      if (unresolvedParts.isNotEmpty)
        'falta confirmar ${unresolvedParts.join(', ')}',
      axleMatched
          ? 'revisar retención y montaje de freno'
          : 'revisar eje, retención y montaje de freno',
    ];

    return ProductCompatibilityAssessment.caution(
      detail: detailParts.join('; '),
      sortPriority: 18,
    );
  }

  ProductCompatibilityAssessment? _assessDetailedRimCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    final productBsd = _parseIntValue(specValues['bead_seat_diameter_mm']);
    final productWheelSize = _canonicalWheelSize(specValues['wheel_size']);
    final bikeWheelSize = _canonicalWheelSize(compatibilityContext.wheelSize);
    final bikeBsd = _bsdForWheelSizeLabel(bikeWheelSize);
    final productSpokeHoles = _parseIntValue(
        _firstSpecValue(specValues, const ['spoke_hole_count', 'spoke_holes']));
    final productValveType = _canonicalValveType(specValues['valve_type']);
    final bikeValveType = _canonicalValveType(compatibilityContext.valveType);

    if (productBsd == null &&
        productWheelSize == null &&
        productSpokeHoles == null &&
        productValveType == null) {
      return null;
    }

    // A measured bead seat diameter against an unambiguous bicycle label is a
    // verdict; a label against a label was only ever a caution.
    if (productBsd != null && bikeBsd != null && productBsd != bikeBsd) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Llanta BSD $productBsd mm (${_wheelSizeForBsd(productBsd)}) no coincide con la bici ($bikeWheelSize = $bikeBsd mm)',
      );
    }

    final matchingSides = <String>[];
    final knownSpokeSides = <String>[];
    if (productSpokeHoles != null) {
      if (compatibilityContext.frontSpokeHoles != null) {
        knownSpokeSides
            .add('delantera ${compatibilityContext.frontSpokeHoles}H');
        if (productSpokeHoles == compatibilityContext.frontSpokeHoles) {
          matchingSides.add('delantera');
        }
      }
      if (compatibilityContext.rearSpokeHoles != null) {
        knownSpokeSides.add('trasera ${compatibilityContext.rearSpokeHoles}H');
        if (productSpokeHoles == compatibilityContext.rearSpokeHoles) {
          matchingSides.add('trasera');
        }
      }
    }

    final matchedParts = <String>[];
    final unresolvedParts = <String>[];
    final cautionParts = <String>[];

    if (productBsd != null) {
      if (bikeBsd != null) {
        matchedParts.add('BSD $productBsd mm');
      } else if (bikeWheelSize != null) {
        cautionParts.add(
          'BSD $productBsd mm (${_wheelSizeForBsd(productBsd)}) frente a rótulo $bikeWheelSize: confirmar el diámetro real de la bici',
        );
      } else {
        unresolvedParts.add('rodado de la bici');
      }
    } else if (productWheelSize != null) {
      if (bikeWheelSize == productWheelSize) {
        matchedParts.add('aro $productWheelSize');
      } else if (bikeWheelSize != null) {
        cautionParts.add(
          'rótulo $productWheelSize frente a $bikeWheelSize: confirmar BSD y neumático',
        );
      } else {
        unresolvedParts.add('rodado de la bici');
      }
    }

    if (productSpokeHoles != null) {
      if (matchingSides.isNotEmpty) {
        final sideHint = matchingSides.length == 2
            ? 'ambas ruedas'
            : 'rueda ${matchingSides.first}';
        matchedParts.add('${productSpokeHoles}H ($sideHint)');
      } else if (knownSpokeSides.isEmpty) {
        unresolvedParts.add('perforaciones de la rueda');
        if (compatibilityContext.aggregateSpokeHoles != null) {
          cautionParts.add(
            'llanta ${productSpokeHoles}H; la bici registra ${compatibilityContext.aggregateSpokeHoles}H sin distinguir rueda',
          );
        }
      } else {
        cautionParts.add(
          'llanta ${productSpokeHoles}H frente a ${knownSpokeSides.join(' / ')}: confirmar la maza que se usará y el patrón de armado',
        );
      }
    }

    if (productValveType != null) {
      if (bikeValveType != null) {
        if (productValveType == bikeValveType) {
          matchedParts.add('válvula ${_valveTypeLabel(productValveType)}');
        } else {
          cautionParts.add(
            'ojo con el taladro de válvula (${_valveTypeLabel(productValveType)} vs ${_valveTypeLabel(bikeValveType)})',
          );
        }
      } else {
        unresolvedParts.add('tipo de válvula de la bici');
      }
    }

    if (matchedParts.length >= 2 &&
        unresolvedParts.isEmpty &&
        cautionParts.isEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Llanta coincide en ${matchedParts.join(' · ')}; confirma asiento del neumático, ancho, presión y sistema de freno.',
      );
    }

    final detailParts = <String>[
      'Llanta',
      if (matchedParts.isNotEmpty) 'coincide ${matchedParts.join(' · ')}',
      if (cautionParts.isNotEmpty) cautionParts.join(' · '),
      if (unresolvedParts.isNotEmpty)
        'falta confirmar ${unresolvedParts.join(', ')}',
      'confirmar asiento del neumático, ancho, presión y sistema de freno',
    ];

    return ProductCompatibilityAssessment.caution(
      detail: detailParts.join('; '),
      sortPriority: 18,
    );
  }

  /// What a tyre, tube or rim strip says about its diameter: the successor
  /// (a measured BSD, or the BSDs of its fit rows) first, then the retired
  /// wheel-size label.
  _WheelDiameterReading _readWheelDiameter(
    Map<String, dynamic> specValues, {
    String? rowsKey,
  }) {
    final bsds = <int>{};
    final scalar = _parseIntValue(specValues['bead_seat_diameter_mm']);
    if (scalar != null) bsds.add(scalar);
    if (rowsKey != null) {
      for (final row in _specRows(specValues, rowsKey)) {
        final bsd = _parseIntValue(row['bead_seat_diameter_mm']);
        if (bsd != null) bsds.add(bsd);
      }
    }
    return _WheelDiameterReading(
      bsds: bsds,
      label:
          bsds.isEmpty ? _canonicalWheelSize(specValues['wheel_size']) : null,
    );
  }

  /// ISO diameters a commercial wheel-size label can mean (ISO 5775).
  Set<int> _bsdCandidatesForWheelSizeLabel(String? canonicalWheelSize) {
    switch (canonicalWheelSize) {
      case '29"':
      case '700c':
        return const {622};
      case '27.5"':
        return const {584};
      case '26"':
        return const {559, 571, 590, 597};
      case '24"':
        return const {507, 520, 540};
      case '20"':
        return const {406, 451};
      case '16"':
        return const {305, 349};
      case '12"':
        return const {203};
      default:
        return const {};
    }
  }

  /// null when either side is unknown; otherwise whether the product's
  /// diameter can be the bicycle's.
  bool? _wheelDiameterMatchesBike(
    _WheelDiameterReading reading,
    String? bikeWheelSize,
  ) {
    if (bikeWheelSize == null || reading.isEmpty) return null;
    if (reading.bsds.isNotEmpty) {
      final candidates = _bsdCandidatesForWheelSizeLabel(bikeWheelSize);
      if (candidates.isEmpty) return null;
      return reading.bsds.any(candidates.contains);
    }
    return reading.label == bikeWheelSize;
  }

  /// A mismatch that no label ambiguity can explain: the bicycle's label is
  /// one ISO diameter and the product measures another.
  bool _wheelDiameterRefutesBike(
    _WheelDiameterReading reading,
    String? bikeWheelSize,
  ) {
    final bikeBsd = _bsdForWheelSizeLabel(bikeWheelSize);
    return bikeBsd != null &&
        reading.bsds.isNotEmpty &&
        !reading.bsds.contains(bikeBsd);
  }

  String _wheelDiameterLabel(_WheelDiameterReading reading) {
    if (reading.bsds.isNotEmpty) {
      final sorted = reading.bsds.toList()..sort();
      return sorted.map(_wheelSizeForBsd).join(' / ');
    }
    return reading.label ?? '';
  }

  ProductCompatibilityAssessment? _assessDetailedTireCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    final reading = _readWheelDiameter(specValues);
    final bikeWheelSize = _canonicalWheelSize(compatibilityContext.wheelSize);
    final width = _parseDoubleValue(specValues['tire_width_mm']);
    final bead = _confirmedText(specValues['tire_bead_type']);
    final tubeless = specValues['tire_tubeless_ready'] == true;
    final knownParts = <String>[
      if (width != null) 'ancho ${_formatMeasurement(width)} mm',
      if (bead != null) 'talón ${bead.toLowerCase()}',
      if (tubeless) 'tubeless ready',
    ];
    final known = knownParts.isEmpty ? '' : ' (${knownParts.join(', ')})';
    if (reading.isEmpty) {
      if (knownParts.isEmpty) return null;
      return ProductCompatibilityAssessment.caution(
        detail:
            'Neumático$known; falta el rodado del neumático para compararlo con la bici',
        sortPriority: 30,
      );
    }

    if (_wheelDiameterRefutesBike(reading, bikeWheelSize)) {
      return ProductCompatibilityAssessment.incompatible(
        detail:
            'Neumático aro ${_wheelDiameterLabel(reading)} no corresponde a la bici $bikeWheelSize',
      );
    }

    final matches = _wheelDiameterMatchesBike(reading, bikeWheelSize);
    if (matches == false) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Neumático aro ${_wheelDiameterLabel(reading)} y bici $bikeWheelSize: confirma el diámetro ISO de la llanta antes de montarlo.',
      );
    }
    if (matches == true) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Neumático coincide en aro ${_wheelDiameterLabel(reading)}$known; confirma el ancho admitido por la llanta y el paso libre del cuadro u horquilla.',
        sortPriority: 16,
      );
    }
    return ProductCompatibilityAssessment.caution(
      detail:
          'Neumático aro ${_wheelDiameterLabel(reading)}$known; falta confirmar el rodado de la bici',
      sortPriority: 24,
    );
  }

  ProductCompatibilityAssessment? _assessDetailedTubeCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    final diameter = _readWheelDiameter(specValues, rowsKey: 'tube_fit_rows');
    final productWheelSize =
        diameter.isEmpty ? null : _wheelDiameterLabel(diameter);
    final bikeWheelSize = _canonicalWheelSize(compatibilityContext.wheelSize);
    final productValveType = _canonicalValveType(
        _firstSpecValue(specValues, const ['valve_standard', 'valve_type']));
    final bikeValveType = _canonicalValveType(compatibilityContext.valveType);
    final widthRange = _tubeWidthRangeLabel(specValues);

    if (productWheelSize == null && productValveType == null) {
      return null;
    }

    if (productWheelSize != null &&
        _wheelDiameterMatchesBike(diameter, bikeWheelSize) == false) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Cámara para aro $productWheelSize y bici $bikeWheelSize: compara el BSD y el intervalo de ancho declarado para ese diámetro.',
      );
    }

    if (productValveType != null &&
        bikeValveType != null &&
        productValveType != bikeValveType) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Cámara ${_valveTypeLabel(productValveType)} y válvula actual ${_valveTypeLabel(bikeValveType)}: confirma agujero de llanta, longitud y adaptación admitida; el tipo actual no mide el agujero.',
      );
    }

    final matchedParts = <String>[];
    final unresolvedParts = <String>[];

    if (productWheelSize != null) {
      if (bikeWheelSize != null) {
        matchedParts.add('aro $productWheelSize$widthRange');
      } else {
        unresolvedParts.add('rodado de la bici');
      }
    }

    if (productValveType != null) {
      if (bikeValveType != null) {
        matchedParts.add('válvula ${_valveTypeLabel(productValveType)}');
      } else {
        unresolvedParts.add('tipo de válvula de la bici');
      }
    }

    if (matchedParts.isNotEmpty && unresolvedParts.isEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Cámara coincide en ${matchedParts.join(' · ')}; confirma el rango de aplicación completo del fabricante y la longitud de válvula.',
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Cámara; coincide ${matchedParts.join(' · ')}${matchedParts.isNotEmpty && unresolvedParts.isNotEmpty ? '; ' : ''}${unresolvedParts.isNotEmpty ? 'falta confirmar ${unresolvedParts.join(', ')}' : ''}',
      sortPriority: 18,
    );
  }

  /// «para neumático 49-54 mm» from the tube's fit rows, when they exist.
  String _tubeWidthRangeLabel(Map<String, dynamic> specValues) {
    double? min;
    double? max;
    for (final row in _specRows(specValues, 'tube_fit_rows')) {
      final lo = _parseDoubleValue(row['width_min_mm']);
      final hi = _parseDoubleValue(row['width_max_mm']);
      if (lo != null && (min == null || lo < min)) min = lo;
      if (hi != null && (max == null || hi > max)) max = hi;
    }
    if (min == null || max == null) return '';
    return ' para neumático ${_formatMeasurement(min)}-${_formatMeasurement(max)} mm';
  }

  ProductCompatibilityAssessment? _assessDetailedRimStripCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    final diameter = _readWheelDiameter(specValues);
    final productWheelSize =
        diameter.isEmpty ? null : _wheelDiameterLabel(diameter);
    final bikeWheelSize = _canonicalWheelSize(compatibilityContext.wheelSize);
    final productValveType = _canonicalValveType(
        _firstSpecValue(specValues, const ['valve_standard', 'valve_type']));
    final bikeValveType = _canonicalValveType(compatibilityContext.valveType);

    if (productWheelSize == null && productValveType == null) {
      return null;
    }

    if (productWheelSize != null &&
        _wheelDiameterMatchesBike(diameter, bikeWheelSize) == false) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Cubre cámara para aro $productWheelSize y bici $bikeWheelSize: confirma diámetro real, ancho y ajuste al canal de la llanta.',
      );
    }

    if (productValveType != null &&
        bikeValveType != null &&
        productValveType != bikeValveType) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Cubre cámara para ${_valveTypeLabel(productValveType)} y válvula actual ${_valveTypeLabel(bikeValveType)}: confirma apertura, ancho y ajuste al canal.',
      );
    }

    final matchedParts = <String>[];
    final unresolvedParts = <String>[];

    if (productWheelSize != null) {
      if (bikeWheelSize != null) {
        matchedParts.add('aro $productWheelSize');
      } else {
        unresolvedParts.add('rodado de la bici');
      }
    }

    if (productValveType != null) {
      if (bikeValveType != null) {
        matchedParts.add('válvula ${_valveTypeLabel(productValveType)}');
      } else {
        unresolvedParts.add('tipo de válvula de la bici');
      }
    }

    if (matchedParts.isNotEmpty && unresolvedParts.isEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Cubre cámara coincide en ${matchedParts.join(' · ')}; confirma ancho, ajuste al canal y uso declarado.',
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Cubre cámara; coincide ${matchedParts.join(' · ')}${matchedParts.isNotEmpty && unresolvedParts.isNotEmpty ? '; ' : ''}${unresolvedParts.isNotEmpty ? 'falta confirmar ${unresolvedParts.join(', ')}' : ''}',
      sortPriority: 20,
    );
  }

  ProductCompatibilityAssessment? _assessDetailedTubelessValveCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    final productValveType = _canonicalValveType(
        _firstSpecValue(specValues, const ['valve_standard', 'valve_type']));
    final bikeValveType = _canonicalValveType(compatibilityContext.valveType);

    if (productValveType == null) {
      return null;
    }

    if (bikeValveType != null && productValveType != bikeValveType) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Válvula tubeless ${_valveTypeLabel(productValveType)} y válvula actual ${_valveTypeLabel(bikeValveType)}: confirma agujero, base de sellado, longitud y llanta objetivo.',
      );
    }

    if (bikeValveType != null) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Válvula ${_valveTypeLabel(productValveType)}; confirma base de sellado, agujero, longitud y llanta objetivo.',
      );
    }

    return const ProductCompatibilityAssessment.caution(
      detail: 'Válvula tubeless; falta confirmar el tipo de válvula de la bici',
      sortPriority: 18,
    );
  }

  ProductCompatibilityAssessment? _assessRotorFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    return const ProductCompatibilityAssessment.caution(
      detail:
          'Disco de freno; confirma rueda, sistema instalado, diámetro y montaje.',
      sortPriority: 30,
    );
  }

  ProductCompatibilityAssessment? _assessHubFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final hasHubFacts = compatibilityContext.frontHubSpacingMm != null ||
        compatibilityContext.rearHubSpacingMm != null ||
        compatibilityContext.frontSpokeHoles != null ||
        compatibilityContext.rearSpokeHoles != null ||
        compatibilityContext.freehubType != null;

    if (!hasHubFacts) {
      return const ProductCompatibilityAssessment.caution(
        detail:
            'Maza; falta confirmar ancho, perforaciones y núcleo de la rueda',
        sortPriority: 36,
      );
    }

    return const ProductCompatibilityAssessment.caution(
      detail:
          'Maza; revisar posición, ancho, perforaciones y compatibilidad del núcleo',
      sortPriority: 26,
    );
  }

  ProductCompatibilityAssessment? _assessRimFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final wheelSize = compatibilityContext.wheelSize;
    if (wheelSize == null) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'Aro; falta confirmar rodado, perforaciones y sistema de freno',
        sortPriority: 36,
      );
    }

    final brakeType = compatibilityContext.brakeType;
    final brakeHint =
        brakeType == null ? 'sistema de freno' : _brakeTypePhrase(brakeType);

    return ProductCompatibilityAssessment.caution(
      detail:
          'Aro $wheelSize; revisar perforaciones y compatibilidad con $brakeHint',
      sortPriority: 24,
    );
  }

  ProductCompatibilityAssessment? _assessSpokeFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final frontSpokeHoles = compatibilityContext.frontSpokeHoles;
    final rearSpokeHoles = compatibilityContext.rearSpokeHoles;
    final holeDetails = <String>[
      if (frontSpokeHoles != null) 'delantera ${frontSpokeHoles}H',
      if (rearSpokeHoles != null) 'trasera ${rearSpokeHoles}H',
      if (compatibilityContext.aggregateSpokeHoles != null)
        '${compatibilityContext.aggregateSpokeHoles}H sin distinguir rueda',
    ];

    return ProductCompatibilityAssessment.caution(
      detail: [
        'Rayo; para decidir el largo hace falta una receta de armado: ERD y desplazamiento del aro, círculos de hoyos de la maza por lado, patrón y niple; confirmar calibre y rosca',
        if (holeDetails.isNotEmpty)
          'perforaciones registradas: ${holeDetails.join(' / ')}'
        else
          'faltan las perforaciones de aro y maza',
      ].join('; '),
      sortPriority: holeDetails.isEmpty ? 38 : 28,
    );
  }

  ProductCompatibilityAssessment? _assessTubeFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final wheelSize = compatibilityContext.wheelSize;
    final valveType = compatibilityContext.valveType;

    if (wheelSize == null && valveType == null) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'Cámara; falta confirmar rodado y tipo de válvula de la bici',
        sortPriority: 36,
      );
    }

    final detailParts = <String>[
      'Cámara',
      if (wheelSize != null) 'aro $wheelSize',
      if (valveType != null) 'válvula ${_valveTypeLabel(valveType)}',
    ];

    return ProductCompatibilityAssessment.caution(
      detail: '${detailParts.join(' · ')}; revisar ancho exacto del neumático',
      sortPriority: 24,
    );
  }

  ProductCompatibilityAssessment? _assessRimStripFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    if (compatibilityContext.wheelSize == null) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'Cubre cámara; falta confirmar rodado y ancho del aro',
        sortPriority: 36,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Cubre cámara para aro ${compatibilityContext.wheelSize}; revisar ancho del aro y perforación de válvula',
      sortPriority: 26,
    );
  }

  ProductCompatibilityAssessment? _assessTubelessValveFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final wheelSize = compatibilityContext.wheelSize;
    if (wheelSize == null) {
      return const ProductCompatibilityAssessment.caution(
        detail:
            'Válvula tubeless; falta confirmar rodado, largo y compatibilidad del aro',
        sortPriority: 36,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Válvula tubeless para aro $wheelSize; revisar largo de válvula y formato del aro',
      sortPriority: 26,
    );
  }

  ProductCompatibilityAssessment? _assessTubelessConsumableFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    if (compatibilityContext.wheelSize == null) {
      return const ProductCompatibilityAssessment.caution(
        detail:
            'Consumible tubeless; falta confirmar si la bici usa un sistema tubeless compatible',
        sortPriority: 38,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Consumible tubeless para aro ${compatibilityContext.wheelSize}; revisar si el aro y neumático trabajan tubeless',
      sortPriority: 30,
    );
  }

  ProductCompatibilityAssessment? _assessHeadsetFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    if (compatibilityContext.bikeType == null) {
      return const ProductCompatibilityAssessment.caution(
        detail:
            'Juego de dirección; falta confirmar el estándar de dirección de la bici',
        sortPriority: 40,
      );
    }

    return const ProductCompatibilityAssessment.caution(
      detail:
          'Juego de dirección; revisar estándar, rodamientos superior/inferior y tipo de cuadro',
      sortPriority: 34,
    );
  }

  ProductCompatibilityAssessment? _assessBearingFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final hasBearingContext = compatibilityContext.frontHubSpacingMm != null ||
        compatibilityContext.rearHubSpacingMm != null ||
        compatibilityContext.bottomBracketFamily != null ||
        compatibilityContext.bikeType != null;

    if (!hasBearingContext) {
      return const ProductCompatibilityAssessment.caution(
        detail:
            'Rodamiento; falta contexto para saber si corresponde a maza, dirección o motor',
        sortPriority: 40,
      );
    }

    return const ProductCompatibilityAssessment.caution(
      detail:
          'Rodamiento; revisar si corresponde a maza, dirección o motor y confirmar medida exacta',
      sortPriority: 34,
    );
  }

  ProductCompatibilityAssessment? _assessBottomBracketFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    final bottomBracketFamily = compatibilityContext.bottomBracketFamily;
    if (bottomBracketFamily == null) {
      return const ProductCompatibilityAssessment.caution(
        detail: 'Motor; falta confirmar el estándar de la bici',
        sortPriority: 36,
      );
    }

    return ProductCompatibilityAssessment.caution(
      detail:
          'Motor ${_bottomBracketFamilyLabel(bottomBracketFamily)}; revisar estándar, eje y ancho de caja',
      sortPriority: 24,
    );
  }

  ProductCompatibilityAssessment? _assessRimBrakeFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    return const ProductCompatibilityAssessment.caution(
      detail:
          'Freno de llanta; confirma rueda, subtipo, alcance y anclajes del cuadro u horquilla.',
      sortPriority: 30,
    );
  }

  ProductCompatibilityAssessment? _assessHydraulicDiscFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    return const ProductCompatibilityAssessment.caution(
      detail:
          'Freno de disco hidráulico; confirma rueda, modelo instalado, disco, montaje y manguera.',
      sortPriority: 30,
    );
  }

  ProductCompatibilityAssessment? _assessMechanicalDiscFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    return const ProductCompatibilityAssessment.caution(
      detail:
          'Freno de disco mecánico; confirma rueda, modelo instalado, disco, montaje y tiro.',
      sortPriority: 30,
    );
  }

  ProductCompatibilityAssessment? _assessDiscBrakeFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    return const ProductCompatibilityAssessment.caution(
      detail:
          'Freno de disco; confirma rueda, modelo instalado, accionamiento, disco y montaje.',
      sortPriority: 30,
    );
  }

  ProductCompatibilityAssessment? _assessBrakePadFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    return const ProductCompatibilityAssessment.caution(
      detail:
          'Pastilla o patín; confirma rueda, superficie de frenado, forma, porta goma o cáliper y compuesto admitido.',
      sortPriority: 30,
    );
  }

  ProductCompatibilityAssessment? _assessBrakeLeverFamilyCompatibility(
    _BikeCompatibilityContext compatibilityContext,
  ) {
    return const ProductCompatibilityAssessment.caution(
      detail:
          'Manilla de freno; confirma la rueda y el sistema que accionará, tiro o circuito hidráulico y modelo instalado.',
      sortPriority: 30,
    );
  }

  ProductCompatibilityAssessment? _assessBrakeCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required Map<String, dynamic> specValues,
  }) {
    // A retired selection may contain an assembly pair such as 180/160.
    // Only the piece's numeric successor is a nominal rotor diameter.
    final productRotorSize =
        _parseProductRotorDiameter(specValues['rotor_diameter_mm_value']);
    final productWheel = _brakeWheel(specValues['brake_position']);
    final productFluids = _brakeFluidsFromSpecs(specValues);
    final rotorRecipe = _affirmativeRows(specValues, 'rotor_size_recipe')
        .toList(growable: false);
    final piece = _brakePieceDescription(specValues);
    // Un fluido que no se mezcla con el de la ficha descarta la pieza antes
    // que cualquier medida; uno que coincide se dice después de ellas.
    final fluidAssessment = _assessBrakeFluidAgainstBike(
      compatibilityContext: compatibilityContext,
      productFluids: productFluids,
      productWheel: productWheel,
      piece: piece,
      replacesSystem: _replacesWholeBrake(specValues),
    );
    if (fluidAssessment?.level == ProductCompatibilityLevel.incompatible) {
      return fluidAssessment;
    }
    // BikeProfile has no confirmed per-wheel type or replacement/conversion
    // scope. Its aggregate brakeType cannot refute a front brake on a bike
    // with a rear coaster brake, or identify the installed lever/caliper.
    if (productRotorSize != null) {
      return _assessRotorCompatibility(
        compatibilityContext: compatibilityContext,
        rotorSizeMm: productRotorSize,
        wheel: productWheel,
        mountLabel: _confirmedText(specValues['rotor_mount_type']),
      );
    }
    if (rotorRecipe.isNotEmpty) {
      return _assessCaliperRotorRecipeCompatibility(
        compatibilityContext: compatibilityContext,
        recipe: rotorRecipe,
        piece: piece,
      );
    }
    if (fluidAssessment != null) return fluidAssessment;
    if (productFluids.isNotEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail: '${piece == null ? '' : '$piece. '}'
            'Confirma el fluido (${productFluids.join('/')}) y los componentes admitidos por el modelo '
            'instalado; el fluido declarado no determina el accionamiento ni '
            'la superficie de frenado.',
        sortPriority: 30,
      );
    }
    return ProductCompatibilityAssessment.caution(
      detail: '${piece == null ? '' : '$piece. '}'
          'Confirma rueda, sistema instalado y alcance del trabajo; el tipo de freno general de la bici no describe ambos extremos. '
          'Falta validar montaje, superficie y accionamiento del conjunto.',
      sortPriority: 32,
    );
  }

  /// El fluido de la pieza contra el del freno donde va (paso F.2). Cada
  /// freno es su propio sistema: Park Tool y SRAM prohíben mezclar fluidos
  /// dentro de él, no usar otro en el otro freno. Una pieza de un solo freno
  /// se compara con ese freno; una sin rueda (un líquido, una pieza
  /// universal), con los dos, y basta que calce con uno. Sólo un fluido
  /// confirmado en todos los frenos posibles descarta la pieza: uno sugerido
  /// o desconocido la deja con aviso. Un freno completo (con sus circuitos)
  /// reemplaza el sistema. DOT 4 y DOT 5.1 son del mismo tipo (glicol) y se
  /// mezclan entre sí; manda lo que pide el fabricante.
  ProductCompatibilityAssessment? _assessBrakeFluidAgainstBike({
    required _BikeCompatibilityContext compatibilityContext,
    required List<String> productFluids,
    required String? productWheel,
    required String? piece,
    required bool replacesSystem,
  }) {
    if (productFluids.isEmpty) return null;
    final codes =
        productFluids.map(_brakeFluidCode).whereType<String>().toSet();
    if (codes.isEmpty) return null;
    final targets = [
      if (productWheel != 'rear')
        (
          label: 'delantero',
          fluid: compatibilityContext.frontBrakeFluidType,
          confirmed: compatibilityContext.frontBrakeFluidConfirmed,
        ),
      if (productWheel != 'front')
        (
          label: 'trasero',
          fluid: compatibilityContext.rearBrakeFluidType,
          confirmed: compatibilityContext.rearBrakeFluidConfirmed,
        ),
    ];
    final known = targets.where((target) => target.fluid != null).toList();
    if (known.isEmpty) return null;
    final prefix = piece == null ? '' : '$piece. ';
    final productLabel = productFluids.join('/');
    String said(({String label, String? fluid, bool confirmed}) target) =>
        'el freno ${target.label} usa ${brakeFluidLabel(target.fluid)}'
        '${target.confirmed ? '' : ' (sugerido, sin confirmar)'}';

    for (final target in known) {
      if (codes.contains(target.fluid)) {
        return ProductCompatibilityAssessment.caution(
          detail: '${prefix}Coincide el fluido: ${said(target)}. Confirma '
              'los componentes admitidos por el modelo instalado.',
          sortPriority: 20,
        );
      }
    }
    for (final target in known) {
      if (codes.any((code) =>
          _brakeFluidFamily(code) == _brakeFluidFamily(target.fluid!))) {
        return ProductCompatibilityAssessment.caution(
          detail: '$prefix${_capitalized(said(target))} y la pieza '
              '$productLabel: son del mismo tipo, pero manda el fluido que '
              'pide el fabricante.',
          sortPriority: 26,
        );
      }
    }
    final described = known.map(said).join('; ');
    if (replacesSystem) {
      return ProductCompatibilityAssessment.caution(
        detail: '${prefix}Freno completo con $productLabel; '
            '$described. Reemplaza el sistema entero: no se mezcla con lo '
            'instalado.',
        sortPriority: 30,
      );
    }
    final refuted =
        targets.every((target) => target.fluid != null && target.confirmed);
    if (!refuted) {
      return ProductCompatibilityAssessment.caution(
        detail: '$prefix${_capitalized(described)}, y la pieza es '
            '$productLabel. Confírmalo antes: dentro de un freno, DOT y '
            'aceite mineral no se mezclan.',
        sortPriority: 30,
      );
    }
    return ProductCompatibilityAssessment.incompatible(
      detail: '$prefix${_capitalized(described)}, y la pieza es '
          '$productLabel: dentro de un freno, DOT y aceite mineral no se '
          'mezclan (los sellos son de uno solo). Sólo sirve cambiando ese '
          'freno completo.',
    );
  }

  /// Un freno completo trae manilla y cáliper en cada circuito: sólo así el
  /// fluido que trae reemplaza el del freno instalado. «Cáliper con
  /// manguera, sin maneta» deja la manilla puesta, y su fluido se mezcla con
  /// el de ella (Codex, revisión del paso F.2).
  bool _replacesWholeBrake(Map<String, dynamic> specValues) {
    final circuits = _specRows(specValues, 'brake_circuits');
    return circuits.isNotEmpty &&
        circuits.every((circuit) =>
            _confirmedText(circuit['lever_row_id']) != null &&
            _confirmedText(circuit['caliper_row_id']) != null);
  }

  static String _capitalized(String text) =>
      text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

  /// Un fluido escrito como código o como etiqueta del registro → su código:
  /// `aceite_mineral`, `dot_3`, `dot_4`, `dot_5` o `dot_5_1`.
  static String? _brakeFluidCode(dynamic raw) {
    if (raw == null) return null;
    final text = raw
        .toString()
        .trim()
        .toLowerCase()
        .replaceAll('_', ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    if (text.isEmpty) return null;
    if (text.contains('mineral')) return 'aceite_mineral';
    final dot = RegExp(r'^dot ?(3|4|5(?:[ .]?1)?)$').firstMatch(text);
    if (dot == null) return null;
    return switch (dot.group(1)!.replaceAll(RegExp(r'[ .]'), '')) {
      '3' => 'dot_3',
      '4' => 'dot_4',
      '5' => 'dot_5',
      '51' => 'dot_5_1',
      _ => null,
    };
  }

  /// DOT 3, 4 y 5.1 son glicol; DOT 5 es silicona; el mineral, aceite.
  static String _brakeFluidFamily(String code) => switch (code) {
        'aceite_mineral' => 'mineral',
        'dot_5' => 'silicona',
        _ => 'glicol',
      };

  /// Un eje escrito como código o como etiqueta del registro `axle_type` →
  /// su código; «Desconocido» y lo que no está en el registro, `null`.
  static String? _axleCode(dynamic raw) {
    if (raw == null) return null;
    final text = raw.toString().trim();
    if (kAxleInterfaceLabels.containsKey(text)) return text;
    for (final entry in kAxleInterfaceLabels.entries) {
      if (entry.value.toLowerCase() == text.toLowerCase()) return entry.key;
    }
    return null;
  }

  /// El tipo de montaje de un eje: lo que dice `hub_axle_mount_kind`.
  static String? _axleKindForCode(String code) {
    final label = kAxleInterfaceLabels[code]?.toLowerCase();
    if (label == null) return null;
    if (label.startsWith('cierre rápido')) return 'quick_release';
    if (label.startsWith('eje pasante')) return 'thru_axle';
    if (label.startsWith('eje macizo')) return 'nutted';
    return null;
  }

  static String? _axleKindFromMountLabel(dynamic raw) {
    final text = raw?.toString().trim().toLowerCase();
    return switch (text) {
      'cierre rápido' => 'quick_release',
      'eje pasante' => 'thru_axle',
      'eje con tuercas' => 'nutted',
      _ => null,
    };
  }

  static String _axleKindLabel(String kind) => switch (kind) {
        'quick_release' => 'cierre rápido',
        'thru_axle' => 'eje pasante',
        'nutted' => 'eje con tuercas',
        _ => kind,
      };

  /// The wheel a brake piece or a recipe row names, whatever the spelling:
  /// `front`, `Delantero`, `trasero`, `Universal`.
  String? _brakeWheel(dynamic raw) {
    final position = _canonicalWheelPosition(raw);
    if (position == 'front' || position == 'rear' || position == 'both') {
      return position;
    }
    return canonicalBrakeWheelValue(raw?.toString());
  }

  /// Fluids a piece names: the retired `fluid_type`, the approvals table of
  /// a caliper or lever, the fluid a complete brake ships with, and what a
  /// bottle declares. `fluid_type` is retired from the `brake_fluid`
  /// template, so the reader never sends it for a bottle: its fluid lives in
  /// `brake_fluid_declarations` (Codex, revisión del paso F.2).
  List<String> _brakeFluidsFromSpecs(Map<String, dynamic> specValues) {
    final fluids = <String>{};
    void add(dynamic raw) {
      final text = _confirmedText(raw);
      if (text != null) fluids.add(text);
    }

    add(specValues['fluid_type']);
    for (final row in _specRows(specValues, 'brake_model_fluid_approvals')) {
      add(row['fluid_class']);
    }
    for (final row in _specRows(specValues, 'brake_circuits')) {
      add(row['fluid_as_shipped']);
    }
    for (final row in _specRows(specValues, 'brake_fluid_declarations')) {
      add(row['fluid_class']);
    }
    return fluids.toList()..sort();
  }

  /// What the piece says about itself, in the words of its own fields, so the
  /// mechanic sees the successor facts even while the verdict stays a caution.
  String? _brakePieceDescription(Map<String, dynamic> specValues) {
    String? lower(dynamic raw) => _confirmedText(raw)?.toLowerCase();
    final surface = lower(specValues['braking_surface']);
    final actuation = lower(specValues['brake_actuation']);
    final position = lower(specValues['brake_position']);
    final pistons = _parseIntValue(specValues['piston_count_value']);
    final caliperMount = _confirmedText(specValues['caliper_mount_interface']);
    final cablePull = lower(specValues['cable_pull_required']) ??
        lower(specValues['lever_cable_pull']);
    final compound = lower(specValues['compound_type']);
    final retention = lower(specValues['pad_retention']);
    final padConstruction = lower(specValues['rim_pad_construction']);
    final studType = lower(specValues['rim_pad_stud_type']);
    final padLength = _parseDoubleValue(specValues['rim_pad_length_mm']);
    final leverSide = lower(specValues['lever_side']);
    final leverMount = lower(specValues['lever_mount_method']);
    final clamp = _parseDoubleValue(specValues['handlebar_clamp_mm']);
    final presentation = _confirmedText(specValues['brake_presentation']);
    final circuits = _specRows(specValues, 'brake_circuits');
    final caliperModels = <String>{
      for (final row in _specRows(specValues, 'compatible_caliper_models'))
        [row['brand'], row['model']]
            .where((value) => _confirmedText(value) != null)
            .join(' '),
    }..removeWhere((value) => value.isEmpty);

    final parts = <String>[
      if (presentation != null) presentation,
      if (surface != null) 'freno de $surface',
      if (actuation != null) actuation,
      if (caliperMount != null) caliperMount,
      if (pistons != null) '$pistons pistones',
      if (cablePull != null) cablePull,
      if (compound != null) 'compuesto $compound',
      if (retention != null) 'sujeción $retention',
      if (padConstruction != null) padConstruction,
      if (studType != null) studType,
      if (padLength != null) 'patín ${_formatMeasurement(padLength)} mm',
      if (leverSide != null) 'lado $leverSide',
      if (leverMount != null) leverMount,
      if (clamp != null) 'abrazadera ${_formatMeasurement(clamp)} mm',
      if (position != null) position,
      for (final row in circuits)
        'circuito ${lower(row['position']) ?? ''} ${lower(row['actuation']) ?? ''}${lower(row['fluid_as_shipped']) == null ? '' : ' (${lower(row['fluid_as_shipped'])})'}'
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim(),
      if (caliperModels.isNotEmpty) 'para ${caliperModels.join(', ')}',
    ];
    if (parts.isEmpty) return null;
    final text = parts.join(', ');
    return 'Pieza declarada: ${text[0].toUpperCase()}${text.substring(1)}';
  }

  /// A caliper documents rotor diameter and mount per wheel. The bicycle's
  /// rotor on that wheel either appears in the recipe or it does not; either
  /// way the mount and the adapter stay for the mechanic to confirm.
  ProductCompatibilityAssessment _assessCaliperRotorRecipeCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required List<Map<String, dynamic>> recipe,
    required String? piece,
  }) {
    final prefix = piece == null ? '' : '$piece. ';
    String describe(Map<String, dynamic> row) {
      final diameter = _parseDoubleValue(row['rotor_diameter_mm']);
      final mount = _confirmedText(row['frame_mount']);
      final adapter = row['adapter_required'] == true
          ? ' con adaptador${_confirmedText(row['adapter_model']) == null ? '' : ' ${_confirmedText(row['adapter_model'])}'}'
          : row['adapter_required'] == false
              ? ' sin adaptador'
              : '';
      return '${diameter == null ? '?' : _formatMeasurement(diameter)} mm${mount == null ? '' : ' en $mount'}$adapter';
    }

    final expectedByWheel = <String, int>{
      if (compatibilityContext.frontRotorSizeMm != null)
        'front': compatibilityContext.frontRotorSizeMm!,
      if (compatibilityContext.rearRotorSizeMm != null)
        'rear': compatibilityContext.rearRotorSizeMm!,
    };
    if (expectedByWheel.isEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '${prefix}Documenta disco ${recipe.map(describe).toSet().join(' · ')}; falta el diámetro de disco de la bici',
        sortPriority: 30,
      );
    }

    final fitting = <String>{};
    for (final row in recipe) {
      final wheel = _brakeWheel(row['position']);
      final diameter = _parseProductRotorDiameter(row['rotor_diameter_mm']);
      if (diameter == null) continue;
      final expected = wheel == null ? null : expectedByWheel[wheel];
      if (expected == null) continue;
      if (expected == diameter) {
        fitting.add(
            '${wheel == 'front' ? 'delantero' : 'trasero'} ${describe(row)}');
      }
    }
    if (fitting.isNotEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            '${prefix}Coincide el diámetro del disco de la bici: ${fitting.join(' · ')}; confirma el montaje del cuadro u horquilla, el adaptador y el modelo instalado.',
        sortPriority: 16,
      );
    }

    final expectedLabel = expectedByWheel.entries
        .map((entry) =>
            '${entry.key == 'front' ? 'delantero' : 'trasero'} ${entry.value} mm')
        .join(' · ');
    return ProductCompatibilityAssessment.caution(
      detail:
          '${prefix}Documenta disco ${recipe.map(describe).toSet().join(' · ')}; la bici lleva $expectedLabel. Confirma adaptador y diámetros admitidos por cuadro u horquilla.',
      sortPriority: 28,
    );
  }

  ProductCompatibilityAssessment? _assessRotorCompatibility({
    required _BikeCompatibilityContext compatibilityContext,
    required int rotorSizeMm,
    required String? wheel,
    String? mountLabel,
  }) {
    final expectedSizes = <int>{};
    final mount = mountLabel == null ? '' : ' $mountLabel';

    switch (wheel) {
      case 'front':
        if (compatibilityContext.frontRotorSizeMm != null) {
          expectedSizes.add(compatibilityContext.frontRotorSizeMm!);
        }
        break;
      case 'rear':
        if (compatibilityContext.rearRotorSizeMm != null) {
          expectedSizes.add(compatibilityContext.rearRotorSizeMm!);
        }
        break;
      case 'both':
      case null:
        if (compatibilityContext.frontRotorSizeMm != null) {
          expectedSizes.add(compatibilityContext.frontRotorSizeMm!);
        }
        if (compatibilityContext.rearRotorSizeMm != null) {
          expectedSizes.add(compatibilityContext.rearRotorSizeMm!);
        }
        break;
    }

    if (expectedSizes.isEmpty) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Disco $rotorSizeMm mm$mount; falta confirmar el diámetro de la bici',
        sortPriority: 30,
      );
    }

    if (expectedSizes.contains(rotorSizeMm)) {
      return ProductCompatibilityAssessment.caution(
        detail:
            'Coincide el diámetro del disco ($rotorSizeMm mm$mount); confirma montaje, espesor, pista, adaptador y límites del cuadro u horquilla.',
      );
    }

    final sortedExpectedSizes = expectedSizes.toList()..sort();
    return ProductCompatibilityAssessment.caution(
      detail:
          'Disco $rotorSizeMm mm$mount frente a ${sortedExpectedSizes.join('/')} mm actuales: el cambio exige verificar cáliper, adaptador y diámetros admitidos por cuadro u horquilla.',
    );
  }

  _BikeCompatibilityContext? _buildCompatibilityContext({
    required Bike bike,
    required Map<String, dynamic> technicalValues,
    Map<String, dynamic> technicalConfirmed = const {},
  }) {
    final compatibilityContext = _BikeCompatibilityContext(
      bikeType: bike.bikeType?.dbValue,
      wheelSize: _normalizeCompatibilityValue(bike.wheelSize),
      frontHubSpacingMm: bike.frontHubSpacingMm,
      rearHubSpacingMm: bike.rearHubSpacingMm,
      brakeType: _canonicalBrakeType(technicalValues['brakeType']),
      rimBrakeFamily: _canonicalRimBrakeFamily(
        technicalValues['rimBrakeFamily'],
      ),
      frontRotorSizeMm: _parseRotorSize(technicalValues['frontRotorSizeMm']),
      rearRotorSizeMm: _parseRotorSize(technicalValues['rearRotorSizeMm']),
      drivetrainConfig: _normalizeCompatibilityValue(
        technicalValues['drivetrainConfig'],
      ),
      drivetrainSpeeds: _parseIntValue(technicalValues['drivetrainSpeeds']),
      freehubType: _normalizeCompatibilityValue(technicalValues['freehubType']),
      drivetrainPlatform: _normalizeCompatibilityValue(
        technicalValues['drivetrainPlatform'] ??
            technicalValues['drivetrainPlatformFamily'],
      ),
      shiftActuationFamily: _normalizeCompatibilityValue(
        technicalValues['shiftActuationFamily'] ??
            technicalValues['shift_actuation_family'],
      ),
      chainWidthFamily: _normalizeCompatibilityValue(
        technicalValues['chainWidthFamily'] ??
            technicalValues['chain_width_family'],
      ),
      largestCogTeeth: _parseIntValue(
        technicalValues['largestCogTeeth'] ??
            technicalValues['rearLargestCogTeeth'] ??
            technicalValues['largest_cog_teeth'],
      ),
      frontSpokeHoles: _parseIntValue(technicalValues['frontSpokeHoles']),
      rearSpokeHoles: _parseIntValue(technicalValues['rearSpokeHoles']),
      // The legacy bicycle-wide count has no wheel identity.
      aggregateSpokeHoles: bike.spokeCount,
      valveType: _normalizeCompatibilityValue(technicalValues['valveType']),
      bottomBracketFamily: _normalizeCompatibilityValue(
        technicalValues['bottomBracketFamily'],
      ),
      bbShellWidthMm: _parseDoubleValue(
        technicalValues['bbShellWidthMm'] ??
            technicalValues['bb_shell_width_mm'],
      ),
      bbShellDiameterMm: _parseDoubleValue(
        technicalValues['bbShellDiameterMm'] ??
            technicalValues['bb_shell_diameter_mm'],
      ),
      spindleInterface: _normalizeCompatibilityValue(
        technicalValues['spindleInterface'] ??
            technicalValues['spindle_interface'],
      ),
      frontBrakeFluidType:
          _brakeFluidCode(technicalValues['frontBrakeFluidType']),
      rearBrakeFluidType:
          _brakeFluidCode(technicalValues['rearBrakeFluidType']),
      frontBrakeFluidConfirmed:
          technicalConfirmed['frontBrakeFluidType'] == true,
      rearBrakeFluidConfirmed: technicalConfirmed['rearBrakeFluidType'] == true,
      frontAxleInterface: _axleCode(technicalValues['frontAxleInterface']),
      rearAxleInterface: _axleCode(technicalValues['rearAxleInterface']),
    );

    if (!compatibilityContext.hasKernelFacts) {
      return null;
    }

    return compatibilityContext;
  }

  int? _parseRotorSize(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }
    if (rawValue is num) {
      return rawValue.round();
    }

    final rawText = rawValue.toString().trim();
    if (rawText.isEmpty) {
      return null;
    }

    final exactValue = canonicalBrakeRotorSizeValue(rawText);
    if (exactValue != null) {
      return int.tryParse(exactValue);
    }

    final match = RegExp(r'(140|160|180|203)').firstMatch(rawText);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  int? _parseProductRotorDiameter(Object? value) {
    // The bicycle context currently represents whole millimetres. Preserve
    // uncertainty for decimals instead of rounding into a matching diameter.
    final number = value is num
        ? value
        : value is String && RegExp(r'^\d+(?:\.0+)?$').hasMatch(value)
            ? num.tryParse(value)
            : null;
    if (number == null ||
        !number.isFinite ||
        number <= 0 ||
        number != number.truncateToDouble()) {
      return null;
    }
    return number.toInt();
  }

  int? _parseIntValue(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }
    if (rawValue is int) {
      return rawValue;
    }
    if (rawValue is num) {
      return rawValue.round();
    }
    return int.tryParse(rawValue.toString().trim());
  }

  int? _chainSpeedFromContext(_BikeCompatibilityContext context) {
    final config = context.drivetrainConfig;
    if (config == 'singlespeed' ||
        config == 'single_speed' ||
        config == 'single speed') {
      return 1;
    }

    final configMatch =
        config == null ? null : RegExp(r'(\d+)\s*x\s*(\d+)').firstMatch(config);
    if (configMatch != null) {
      final rearCogCount = int.tryParse(configMatch.group(2) ?? '');
      if (_isPlausibleChainSpeed(rearCogCount)) return rearCogCount;
    }

    final speed = context.drivetrainSpeeds;
    return _isPlausibleChainSpeed(speed) ? speed : null;
  }

  Set<int> _chainSpeedsFromSpecs(Map<String, dynamic> specValues) {
    return _drivetrainSpeedsFromSpecs(specValues);
  }

  Set<int> _drivetrainSpeedsFromSpecs(Map<String, dynamic> specValues) {
    final speeds = <int>{};
    for (final entry in specValues.entries) {
      if (!_drivetrainSpeedSpecKeys.contains(entry.key)) continue;
      speeds.addAll(_parseChainSpeedValues(entry.value));
    }
    return speeds;
  }

  Set<String> _chainWidthFamiliesFromSpecs(Map<String, dynamic> specValues) {
    final widths = <String>{};
    final rawValue = specValues['chain_width_family'];
    if (rawValue == null) return widths;

    void parse(dynamic value) {
      if (value == null) return;
      if (value is List) {
        for (final item in value) {
          parse(item);
        }
        return;
      }
      if (value is Map) {
        for (final item in value.values) {
          parse(item);
        }
        return;
      }

      final canonical = _canonicalChainWidthFamily(value);
      if (canonical != null) widths.add(canonical);
    }

    parse(rawValue);
    return widths;
  }

  Set<String> _expectedChainWidthFamilies(_BikeCompatibilityContext context) {
    final explicit = _canonicalChainWidthFamily(context.chainWidthFamily);
    return explicit == null ? const {} : {explicit};
  }

  String? _canonicalChainWidthFamily(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    if (normalized.isEmpty ||
        normalized == 'unknown' ||
        normalized == 'other' ||
        normalized == 'otro' ||
        normalized.contains('desconoc')) {
      return null;
    }

    if (normalized.contains('1/8') ||
        normalized.contains('one eighth') ||
        normalized.contains('bmx')) {
      return 'one_eighth';
    }
    if (normalized.contains('3/32') ||
        normalized.contains('6-8') ||
        normalized.contains('5-8')) {
      return 'three_thirty_seconds';
    }
    if (normalized.contains('11/128') ||
        normalized.contains('9-11') ||
        normalized.contains('narrow') ||
        normalized.contains('angost')) {
      return 'eleven_128';
    }

    return _normalizeSemanticToken(rawValue.toString());
  }

  int? _frontChainringCountFromContext(_BikeCompatibilityContext context) {
    final config = context.drivetrainConfig;
    if (config == 'singlespeed' ||
        config == 'single_speed' ||
        config == 'single speed') {
      return 1;
    }

    final configMatch =
        config == null ? null : RegExp(r'(\d+)\s*x\s*(\d+)').firstMatch(config);
    if (configMatch != null) {
      final frontCount = int.tryParse(configMatch.group(1) ?? '');
      if (_isPlausibleFrontChainringCount(frontCount)) return frontCount;
    }

    return null;
  }

  Set<int> _frontChainringCountsFromSpecs(Map<String, dynamic> specValues) {
    final raw = specValues['compatible_chainring_counts'] ??
        specValues['front_chainring_count'];
    final values = raw is List ? raw : [raw];
    final counts = <int>{
      for (final value in values)
        if (value is int && _isPlausibleFrontChainringCount(value))
          value
        else if (value is String && RegExp(r'^[123]$').hasMatch(value.trim()))
          int.parse(value.trim()),
    };
    // Successors: the derailleur's documented configurations, the rings a
    // crankset ships with.
    for (final row in _affirmativeRows(
        specValues, 'front_derailleur_application_configurations')) {
      final count = _parseIntValue(row['front_chainring_count']);
      if (_isPlausibleFrontChainringCount(count)) counts.add(count!);
    }
    final included = _parseIntValue(specValues['included_chainring_count']);
    if (_isPlausibleFrontChainringCount(included)) counts.add(included!);
    final rings = _specRows(specValues, 'chainring_teeth_rows').length;
    if (rings > 0 && _isPlausibleFrontChainringCount(rings)) counts.add(rings);
    return counts;
  }

  Set<int> _parseChainSpeedValues(dynamic rawValue) {
    final speeds = <int>{};
    if (rawValue == null) return speeds;

    if (rawValue is num) {
      final speed = rawValue.round();
      if (_isPlausibleChainSpeed(speed)) speeds.add(speed);
      return speeds;
    }

    if (rawValue is List) {
      for (final value in rawValue) {
        speeds.addAll(_parseChainSpeedValues(value));
      }
      return speeds;
    }

    if (rawValue is Map) {
      for (final value in rawValue.values) {
        speeds.addAll(_parseChainSpeedValues(value));
      }
      return speeds;
    }

    final text = _normalizeText(rawValue.toString());
    final rangeMatch =
        RegExp(r'(\d{1,2})\s*(?:-|a|to)\s*(\d{1,2})').firstMatch(text);
    if (rangeMatch != null) {
      final start = int.tryParse(rangeMatch.group(1) ?? '');
      final end = int.tryParse(rangeMatch.group(2) ?? '');
      if (_isPlausibleChainSpeed(start) && _isPlausibleChainSpeed(end)) {
        for (var speed = start!; speed <= end!; speed++) {
          if (_isPlausibleChainSpeed(speed)) speeds.add(speed);
        }
      }
    }

    for (final match in RegExp(r'\d{1,2}').allMatches(text)) {
      final speed = int.tryParse(match.group(0) ?? '');
      if (_isPlausibleChainSpeed(speed)) speeds.add(speed!);
    }

    return speeds;
  }

  bool _isPlausibleChainSpeed(int? value) {
    if (value == null) return false;
    return value == 1 || (value >= 5 && value <= 13);
  }

  bool _isPlausibleFrontChainringCount(int? value) {
    if (value == null) return false;
    return value >= 1 && value <= 3;
  }

  String _formatSpeedSet(Set<int> speeds) {
    final sorted = speeds.toList()..sort();
    return '${sorted.join('/')}v';
  }

  String _formatFrontCountSet(Set<int> counts) {
    final sorted = counts.toList()..sort();
    return sorted.map((count) => '${count}x').join('/');
  }

  String _formatChainWidthSet(Set<String> widths) {
    final sorted = widths.map(_chainWidthFamilyLabel).toList()..sort();
    return sorted.join('/');
  }

  String _chainWidthFamilyLabel(String width) {
    switch (width) {
      case 'one_eighth':
        return '1/8';
      case 'three_thirty_seconds':
        return '3/32';
      case 'eleven_128':
        return '11/128';
      default:
        return width;
    }
  }

  Set<String> _drivetrainPlatformsFromSpecs(
    Map<String, dynamic> specValues,
  ) {
    final technology =
        _platformFromShiftTechnology(specValues['shift_technology']);
    return {
      ...drivetrainPlatformsFromCompatibilitySpecs(specValues),
      if (technology != null) technology,
    };
  }

  Set<String> _drivetrainCompatibilityFamiliesFromSpecs(
    Map<String, dynamic> specValues,
  ) {
    return drivetrainCompatibilityFamiliesFromCompatibilitySpecs(specValues);
  }

  String _formatDrivetrainPlatformSet(Set<String> platforms) {
    final sorted = platforms.map(_drivetrainPlatformLabel).toList()..sort();
    return sorted.join('/');
  }

  String _formatDrivetrainCompatibilityFamilySet(Set<String> families) {
    final sorted = families.map(_drivetrainCompatibilityFamilyLabel).toList()
      ..sort();
    return sorted.join('/');
  }

  bool _anyDrivetrainPlatformCompatible({
    required String bikePlatform,
    required Set<String> productPlatforms,
  }) {
    return productPlatforms.any(
      (productPlatform) => _areDrivetrainPlatformsCompatible(
        bikePlatform,
        productPlatform,
      ),
    );
  }

  bool _areDrivetrainPlatformsCompatible(
    String bikePlatform,
    String productPlatform,
  ) {
    if (bikePlatform == productPlatform) {
      return true;
    }

    if (_isUniversalDrivetrainPlatform(productPlatform)) {
      return true;
    }

    if (bikePlatform == 'shimano_hg_sis' &&
        (productPlatform == 'universal_5_8' ||
            productPlatform == 'universal_9_11' ||
            productPlatform == 'kmc_compatible')) {
      return true;
    }

    if ((bikePlatform == 'shimano_hg_plus' ||
            bikePlatform == 'shimano_linkglide') &&
        productPlatform == 'kmc_compatible') {
      return true;
    }

    if (bikePlatform == 'sram_eagle' &&
        (productPlatform == 'sram_t_type' ||
            productPlatform == 'kmc_compatible')) {
      return true;
    }

    return false;
  }

  bool _isUniversalDrivetrainPlatform(String platform) {
    return platform == 'generic' ||
        platform == 'friction_universal' ||
        platform == 'universal_5_8' ||
        platform == 'universal_9_11' ||
        platform == 'kmc_compatible';
  }

  bool _areShiftActuationFamiliesCompatible(
    String bikeActuation,
    String productActuation,
  ) {
    if (bikeActuation == productActuation) {
      return true;
    }

    return productActuation == 'friction_universal';
  }

  bool _areFreehubTypesCompatible(String expected, String product) {
    if (expected == product) {
      return true;
    }

    // XD cassettes can normally run on an XDR driver with the right spacer,
    // but an XDR cassette should not be treated as fitting a shorter XD body.
    return expected == 'sram_xdr' && product == 'sram_xd';
  }

  bool _isCassetteDriverFamily(String? freehubType) {
    return freehubType == 'shimano_hg' ||
        freehubType == 'shimano_hg_road_11' ||
        freehubType == 'microspline' ||
        freehubType == 'sram_xd' ||
        freehubType == 'sram_xdr' ||
        freehubType == 'campagnolo' ||
        freehubType == 'campagnolo_n3w';
  }

  bool _isThreadedRearCogFamily(String? freehubType) {
    return freehubType == 'threaded_freewheel' ||
        freehubType == 'fixed_threaded' ||
        freehubType == 'bmx_driver' ||
        freehubType == 'coaster_hub';
  }

  double? _parseDoubleValue(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }
    if (rawValue is double) {
      return rawValue;
    }
    if (rawValue is num) {
      return rawValue.toDouble();
    }
    return double.tryParse(rawValue.toString().trim());
  }

  bool _sameNumericValue(double left, double right) {
    return (left - right).abs() < 0.6;
  }

  String? _canonicalBrakeType(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    if (normalized.isEmpty) {
      return null;
    }

    if (normalized == 'rim' ||
        normalized.contains('llanta') ||
        normalized.contains('v_brake') ||
        normalized.contains('v brake') ||
        normalized.contains('cantilever') ||
        normalized.contains('caliper')) {
      return 'rim';
    }

    if (normalized == 'mechanical_disc' ||
        normalized == 'disc_mechanical' ||
        (normalized.contains('mecanic') && normalized.contains('disc')) ||
        (normalized.contains('mecanico') && normalized.contains('disc')) ||
        (normalized.contains('mecanico') && normalized.contains('disco'))) {
      return 'mechanical_disc';
    }

    if (normalized == 'hydraulic_disc' ||
        normalized == 'disc_hydraulic' ||
        normalized.contains('hidraulic') ||
        normalized.contains('hidraulico')) {
      return 'hydraulic_disc';
    }

    if (normalized == 'disc' || normalized == 'disco') {
      return 'disc';
    }

    if (normalized.contains('roller')) {
      return 'roller_brake';
    }
    if (normalized.contains('drum') || normalized.contains('tambor')) {
      return 'drum_brake';
    }
    if (normalized.contains('coaster') || normalized.contains('contrapedal')) {
      return 'coaster_brake';
    }
    if (normalized.contains('band') || normalized.contains('banda')) {
      return 'band_brake';
    }

    return normalized;
  }

  String? _canonicalRimBrakeFamily(dynamic rawValue) {
    final normalized = _normalizeSemanticToken(rawValue?.toString());
    if (normalized == null || normalized.isEmpty) {
      return null;
    }

    if (kRimBrakeFamilyOptionValues.contains(normalized) ||
        normalized == 'other' ||
        normalized == 'unknown') {
      return normalized;
    }

    return normalized;
  }

  String? _canonicalWheelSize(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString()).replaceAll('"', '');
    if (normalized.isEmpty ||
        normalized == 'other' ||
        normalized == 'otra' ||
        normalized == 'unknown' ||
        normalized == 'desconocido') {
      return null;
    }

    if (normalized.contains('700c')) {
      return '700c';
    }
    if (normalized.contains('650b') || normalized.contains('27.5')) {
      return '27.5"';
    }
    if (RegExp(r'(^|[^0-9])29([^0-9]|$)').hasMatch(normalized)) {
      return '29"';
    }
    if (RegExp(r'(^|[^0-9])26([^0-9]|$)').hasMatch(normalized)) {
      return '26"';
    }
    if (RegExp(r'(^|[^0-9])24([^0-9]|$)').hasMatch(normalized)) {
      return '24"';
    }
    if (RegExp(r'(^|[^0-9])20([^0-9]|$)').hasMatch(normalized)) {
      return '20"';
    }
    if (RegExp(r'(^|[^0-9])16([^0-9]|$)').hasMatch(normalized)) {
      return '16"';
    }
    if (RegExp(r'(^|[^0-9])12([^0-9]|$)').hasMatch(normalized)) {
      return '12"';
    }

    return rawValue.toString().trim();
  }

  String? _canonicalWheelPosition(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    if (normalized.isEmpty) {
      return null;
    }
    // `Juego delantera + trasera` names both hubs; it must not read as front.
    if (normalized.contains('juego') || normalized.contains('jgo')) {
      return 'set';
    }
    if (normalized.contains('delan') || normalized == 'front') {
      return 'front';
    }
    if (normalized.contains('tras') || normalized == 'rear') {
      return 'rear';
    }
    if (normalized.contains('universal') ||
        normalized.contains('amb') ||
        normalized == 'both') {
      return 'both';
    }

    return null;
  }

  String _wheelPositionLabel(String wheelPosition) {
    switch (wheelPosition) {
      case 'front':
        return 'delantera';
      case 'rear':
        return 'trasera';
      case 'both':
        return 'universal';
      default:
        return wheelPosition;
    }
  }

  String? _canonicalValveType(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    if (normalized.isEmpty ||
        normalized == 'unknown' ||
        normalized.contains('desconoc')) {
      return null;
    }
    if (normalized.contains('presta')) {
      return 'presta';
    }
    if (normalized.contains('schrader')) {
      return 'schrader';
    }
    if (normalized.contains('dunlop')) {
      return 'dunlop';
    }
    if (normalized == 'other' || normalized.contains('otra')) {
      return 'other';
    }

    return normalized;
  }

  String? _canonicalFreehubType(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    if (normalized.isEmpty ||
        normalized == 'unknown' ||
        normalized.contains('desconoc')) {
      return null;
    }
    // `cassette_spline_standard` names the body by its spline: S and M are
    // the MTB/all-round HG body, L and L2 the road 11/12 body. Its help text
    // in parentheses mentions other speeds and must not be matched.
    if (normalized.contains('spline')) {
      if (normalized.contains('micro')) return 'microspline';
      if (normalized.contains('spline l')) return 'shimano_hg_road_11';
      if (normalized.contains('hg')) return 'shimano_hg';
    }
    if (normalized.contains('shimano') && normalized.contains('hg')) {
      if (normalized.contains('road') || normalized.contains('11')) {
        return 'shimano_hg_road_11';
      }
      return 'shimano_hg';
    }
    if (normalized.contains('micro spline') ||
        normalized.contains('microspline')) {
      return 'microspline';
    }
    if (normalized.contains('sram') && normalized.contains('xdr')) {
      return 'sram_xdr';
    }
    if (normalized.contains('sram') && normalized.contains('xd')) {
      return 'sram_xd';
    }
    if (normalized.contains('n3w')) {
      return 'campagnolo_n3w';
    }
    if (normalized.contains('campagnolo')) {
      return 'campagnolo';
    }
    if (normalized.contains('roscada') ||
        normalized.contains('threaded') ||
        normalized.contains('rueda libre')) {
      return 'threaded_freewheel';
    }
    if (normalized.contains('driver') || normalized.contains('bmx')) {
      return 'bmx_driver';
    }
    if (normalized.contains('fija') ||
        normalized.contains('fijo') ||
        normalized.contains('fixed')) {
      return 'fixed_threaded';
    }
    // `Núcleo estriado de cassette` (hub_drive_receiver_kind) states the
    // receiver, not its spline: a cassette core of unknown standard.
    if (normalized.contains('nucleo') && normalized.contains('cassette')) {
      return 'cassette_body';
    }
    if (normalized.contains('contrapedal') || normalized.contains('coaster')) {
      return 'coaster_hub';
    }

    return _normalizeSemanticToken(rawValue.toString());
  }

  String? _canonicalDrivetrainPlatform(dynamic rawValue) {
    return drivetrainCompatibilityPlatformToken(rawValue);
  }

  String? _canonicalShiftActuationFamily(dynamic rawValue) {
    final platform = _canonicalDrivetrainPlatform(rawValue);
    if (platform == 'shimano_hg_plus') return 'shimano_dynasys_11_12';
    if (platform == 'shimano_linkglide') return 'shimano_linkglide';
    if (platform == 'sram_eagle') return 'sram_x_actuation';
    if (platform == 'sram_flattop') return 'sram_axs_road';
    if (platform == 'sram_t_type') return 'sram_t_type';
    if (platform == 'campagnolo') return 'campagnolo';
    if (platform == 'microshift_advent') return 'microshift_advent';
    if (platform == 'friction_universal') return 'friction_universal';

    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    if (normalized.isEmpty ||
        normalized == 'unknown' ||
        normalized.contains('desconoc')) {
      return null;
    }

    if (normalized.contains('cues') || normalized.contains('linkglide')) {
      return 'shimano_linkglide';
    }
    if (normalized.contains('dynasys') && normalized.contains('10')) {
      return 'shimano_dynasys_10';
    }
    if (normalized.contains('dynasys') ||
        (normalized.contains('shimano') &&
            (normalized.contains('11') || normalized.contains('12')))) {
      return 'shimano_dynasys_11_12';
    }
    if (normalized.contains('ruta') ||
        normalized.contains('road') ||
        normalized.contains('tiagra') ||
        normalized.contains('sora') ||
        normalized.contains('claris')) {
      return 'shimano_road';
    }
    if (normalized.contains('sis') ||
        normalized.contains('6-9') ||
        normalized.contains('6 a 9')) {
      return 'shimano_sis_6_9';
    }
    if (normalized.contains('exact')) {
      return 'sram_exact';
    }
    if (normalized.contains('x-actuation') ||
        normalized.contains('x actuation')) {
      return 'sram_x_actuation';
    }
    if (normalized.contains('axs')) {
      return 'sram_axs_road';
    }

    return platform;
  }

  String? _canonicalSpindleInterface(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    if (normalized.isEmpty ||
        normalized == 'unknown' ||
        normalized.contains('desconoc')) {
      return null;
    }
    if (normalized.contains('gxp')) return 'sram_gxp';
    if (normalized.contains('jis')) return 'square_jis';
    if (normalized.contains('iso')) return 'square_iso';
    if (normalized.contains('cuadrado') || normalized.contains('square')) {
      return 'square_taper';
    }
    if (normalized.contains('dub')) return 'sram_dub';
    if (normalized.contains('isis')) return 'isis';
    if (normalized.contains('octalink')) return 'octalink';
    if (normalized.contains('19mm') || normalized.contains('19 mm')) {
      return 'bmx_19';
    }
    if (normalized.contains('22mm') || normalized.contains('22 mm')) {
      return 'bmx_22';
    }
    if (normalized.contains('bmx') &&
        (normalized.contains('24mm') || normalized.contains('24 mm'))) {
      return 'bmx_24';
    }
    if (normalized.contains('hollowtech') ||
        normalized.contains('24mm') ||
        normalized.contains('24 mm') ||
        normalized.contains('integrado')) {
      return 'hollowtech_24';
    }
    if (normalized.contains('one-piece') || normalized.contains('americano')) {
      return 'one_piece';
    }

    return _normalizeSemanticToken(rawValue.toString());
  }

  Set<String> _acceptedSpindleInterfaces(Map<String, dynamic> specs) {
    final raw =
        specs['spindle_interface_accepted'] ?? specs['spindle_interface'];
    final values = raw is List ? raw : [raw];
    return {
      for (final value in values)
        if (value is String && _canonicalSpindleInterface(value) != null)
          _canonicalSpindleInterface(value)!,
    };
  }

  String? _canonicalBottomBracketShell(dynamic raw) {
    final family = _canonicalBottomBracketFamily(raw);
    if (family == 'euro_bmx_threaded') return 'bsa_threaded';
    return const {
      'bsa_threaded',
      'italian_threaded',
      't47_threaded',
      'french_threaded',
      'swiss_threaded',
      'spanish_bmx',
      'pressfit',
      'bb30_pf30',
      'mid',
      'one_piece',
    }.contains(family)
        ? family
        : null;
  }

  bool _bottomBracketShellsConflict(String? left, String? right) {
    if (left == null || right == null || left == right) return false;
    const unthreaded = {
      'pressfit',
      'bb30_pf30',
      'mid',
      'spanish_bmx',
      'one_piece'
    };
    // Generic pressfit gives no diameter or exact standard.
    if ((left == 'pressfit' || right == 'pressfit') &&
        unthreaded.contains(left) &&
        unthreaded.contains(right)) {
      return false;
    }
    return true;
  }

  String? _canonicalBottomBracketFamily(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    if (normalized.isEmpty ||
        normalized == 'unknown' ||
        normalized.contains('desconoc')) {
      return null;
    }

    if (normalized.contains('bsa') ||
        normalized.contains('ingles') ||
        normalized.contains('english') ||
        normalized.contains('1.37')) {
      return 'bsa_threaded';
    }
    // Las cajas roscadas que no son inglesas comparten familia con ella sólo en
    // que se enroscan; su rosca es distinta y no intercambian motor, así que
    // cada una es su propia familia.
    if (normalized.contains('italiano') || normalized.contains('36x24')) {
      return 'italian_threaded';
    }
    if (normalized.contains('t47')) {
      return 't47_threaded';
    }
    if (normalized.contains('frances') || normalized.contains('french')) {
      return 'french_threaded';
    }
    if (normalized.contains('suizo') || normalized.contains('swiss')) {
      return 'swiss_threaded';
    }
    if (normalized.contains('euro bmx')) {
      return 'euro_bmx_threaded';
    }
    if (normalized.contains('spanish')) {
      return 'spanish_bmx';
    }
    // El vocabulario chileno nombra estas cajas por su código, no por la
    // palabra «pressfit»: `BB86 / BB92 41 mm`, `BB386EVO 46 mm`, `BB90 / BB95`,
    // `BBRight / OSBB`. Sin esto el scorer no reconoce ninguna caja a presión
    // moderna y las deja como familia cruda.
    if (normalized.contains('pressfit') ||
        normalized.contains('press fit') ||
        normalized.contains('bb86') ||
        normalized.contains('bb92') ||
        normalized.contains('bb386') ||
        normalized.contains('bb90') ||
        normalized.contains('bb95') ||
        normalized.contains('bbright') ||
        normalized.contains('osbb')) {
      return 'pressfit';
    }
    if (normalized.contains('bb30') || normalized.contains('pf30')) {
      return 'bb30_pf30';
    }
    if (normalized.contains('mid')) {
      return 'mid';
    }
    if (normalized.contains('american') ||
        normalized.contains('americano') ||
        normalized.contains('one_piece') ||
        normalized.contains('one-piece')) {
      return 'one_piece';
    }
    if (normalized.contains('cuadrado') ||
        normalized.contains('square') ||
        normalized.contains('cartucho')) {
      return 'square_taper_cartridge';
    }
    if (normalized.contains('hollowtech') ||
        normalized.contains('24mm') ||
        normalized.contains('externo')) {
      return 'hollowtech_24';
    }

    return _normalizeSemanticToken(rawValue.toString());
  }

  String? _canonicalShifterPosition(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    if (normalized.isEmpty ||
        normalized == 'unknown' ||
        normalized.contains('desconoc')) {
      return null;
    }
    if (normalized.contains('izq') ||
        normalized.contains('left') ||
        normalized.contains('delanter')) {
      return 'left';
    }
    if (normalized.contains('der') ||
        normalized.contains('right') ||
        normalized.contains('traser')) {
      return 'right';
    }
    if (normalized.contains('par') ||
        normalized.contains('juego') ||
        normalized.contains('pair')) {
      return 'pair';
    }
    if (normalized.contains('universal')) {
      return 'universal';
    }

    return null;
  }

  String _brakeTypeLabel(String brakeType) {
    if (brakeType == 'disc') {
      return 'Disco';
    }
    return kBrakeTypeDisplayLabels[brakeType] ?? brakeType;
  }

  String _brakeTypePhrase(String brakeType) {
    switch (brakeType) {
      case 'rim':
        return 'freno de llanta';
      case 'disc':
        return 'freno de disco';
      case 'mechanical_disc':
        return 'freno de disco mecánico';
      case 'hydraulic_disc':
        return 'freno de disco hidráulico';
      case 'roller_brake':
        return 'roller brake';
      case 'drum_brake':
        return 'freno de tambor';
      case 'coaster_brake':
        return 'freno contrapedal';
      case 'band_brake':
        return 'freno de banda';
      default:
        return _brakeTypeLabel(brakeType).toLowerCase();
    }
  }

  String _valveTypeLabel(String valveType) {
    switch (valveType) {
      case 'presta':
        return 'Presta';
      case 'schrader':
        return 'Schrader';
      case 'dunlop':
        return 'Dunlop';
      case 'other':
        return 'otra';
      default:
        return valveType;
    }
  }

  String _freehubTypeLabel(String freehubType) {
    switch (freehubType) {
      case 'shimano_hg':
        return 'Shimano HG';
      case 'shimano_hg_road_11':
        return 'Shimano HG Road 11';
      case 'microspline':
        return 'Micro Spline';
      case 'sram_xd':
        return 'SRAM XD';
      case 'sram_xdr':
        return 'SRAM XDR';
      case 'campagnolo':
        return 'Campagnolo';
      case 'campagnolo_n3w':
        return 'Campagnolo N3W';
      case 'threaded_freewheel':
        return 'Rueda libre roscada';
      case 'bmx_driver':
        return 'Driver BMX';
      case 'fixed_threaded':
        return 'Rosca fija / contratuerca';
      case 'coaster_hub':
        return 'Maza contrapedal';
      case 'cassette_body':
        return 'núcleo de cassette (estriado sin confirmar)';
      default:
        return freehubType;
    }
  }

  String _formatMeasurement(double value) {
    if (value == value.roundToDouble()) {
      return value.round().toString();
    }
    return value.toStringAsFixed(1);
  }

  String _bottomBracketFamilyLabel(String bottomBracketFamily) {
    switch (bottomBracketFamily) {
      case 'bsa_threaded':
        return 'BSA roscado';
      case 'pressfit':
        return 'Pressfit';
      case 'bb30_pf30':
        return 'BB30 / PF30';
      case 'mid':
        return 'Mid / BMX';
      case 'one_piece':
        return 'One-piece';
      case 'square_taper_cartridge':
        return 'Cuadrado cartucho';
      case 'hollowtech_24':
        return 'Hollowtech / 24mm';
      case 'unknown':
        return 'sin confirmar';
      default:
        return bottomBracketFamily;
    }
  }

  String _drivetrainPlatformLabel(String platform) {
    switch (platform) {
      case 'shimano_hg_sis':
        return 'Shimano HG/SIS';
      case 'shimano_hg_plus':
        return 'Shimano HG+';
      case 'shimano_linkglide':
        return 'Shimano Linkglide/CUES';
      case 'sram_eagle':
        return 'SRAM Eagle';
      case 'sram_flattop':
        return 'SRAM FlatTop';
      case 'sram_t_type':
        return 'SRAM T-Type';
      case 'campagnolo':
        return 'Campagnolo';
      case 'microshift_advent':
        return 'Microshift Advent/Acolyte';
      case 'friction_universal':
        return 'Friccion/universal';
      case 'single_speed_bmx':
        return 'Single speed/BMX';
      case 'universal_5_8':
        return 'Universal 5-8v';
      case 'universal_9_11':
        return 'Universal 9-11v';
      case 'kmc_compatible':
        return 'KMC compatible';
      case 'generic':
        return 'generico compatible';
      default:
        return platform;
    }
  }

  String _shiftActuationFamilyLabel(String actuation) {
    switch (actuation) {
      case 'shimano_sis_6_9':
        return 'Shimano SIS 6-9v';
      case 'shimano_dynasys_10':
        return 'Shimano Dynasys 10v';
      case 'shimano_dynasys_11_12':
        return 'Shimano Dynasys 11/12v';
      case 'shimano_linkglide':
        return 'Shimano CUES/Linkglide';
      case 'shimano_road':
        return 'Shimano ruta';
      case 'sram_exact':
        return 'SRAM Exact Actuation';
      case 'sram_x_actuation':
        return 'SRAM X-Actuation/Eagle';
      case 'sram_axs_road':
        return 'SRAM AXS road';
      case 'sram_t_type':
        return 'SRAM T-Type';
      case 'campagnolo':
        return 'Campagnolo';
      case 'microshift_advent':
        return 'Microshift Advent/Acolyte';
      case 'friction_universal':
        return 'friccion/universal';
      default:
        return actuation;
    }
  }

  String _spindleInterfaceLabel(String spindleInterface) {
    switch (spindleInterface) {
      case 'square_jis':
        return 'Cuadrado JIS';
      case 'square_iso':
        return 'Cuadrado ISO';
      case 'square_taper':
        return 'Cuadrado';
      case 'hollowtech_24':
        return 'Hollowtech / 24 mm';
      case 'sram_dub':
        return 'SRAM DUB';
      case 'isis':
        return 'ISIS';
      case 'octalink':
        return 'Octalink';
      case 'bmx_19':
        return 'BMX 19 mm';
      case 'bmx_22':
        return 'BMX 22 mm';
      case 'bmx_24':
        return 'BMX 24 mm';
      case 'one_piece':
        return 'One-piece/americano';
      default:
        return spindleInterface;
    }
  }

  String _drivetrainFamilyLabel(String family) {
    switch (family) {
      case 'crankset':
        return 'Volante/pedivela';
      case 'chainring':
        return 'Corona/plato';
      case 'drivetrain_kit':
        return 'Kit transmisión';
      case 'bottom_bracket':
        return 'Motor';
      case 'bottom_bracket_axle':
        return 'Eje de motor';
      case 'bottom_bracket_cup':
        return 'Cubeta de motor';
      case 'bottom_bracket_bearing':
        return 'Rodamiento de motor';
      default:
        return family;
    }
  }

  String _drivetrainCompatibilityFamilyLabel(String family) {
    switch (family) {
      case 'shimano_ecosystem':
        return 'ecosistema Shimano';
      case 'sram_ecosystem':
        return 'ecosistema SRAM';
      case 'campagnolo_ecosystem':
        return 'ecosistema Campagnolo';
      case 'microshift_ecosystem':
        return 'ecosistema Microshift';
      case 'kmc_multi_compatible':
        return 'KMC multicompatible';
      case 'single_speed_bmx':
        return 'single speed/BMX';
      case 'universal_generic':
        return 'generico/universal';
      default:
        return family;
    }
  }

  String? _normalizeCompatibilityValue(dynamic rawValue) {
    if (rawValue == null) {
      return null;
    }

    final normalized = _normalizeText(rawValue.toString());
    return normalized.isEmpty ? null : normalized;
  }

  String? _normalizeSemanticToken(String? rawValue) {
    final normalized = _normalizeCompatibilityValue(rawValue);
    if (normalized == null) {
      return null;
    }

    return normalized
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
  }

  String _normalizeText(String value) {
    return value
        .trim()
        .toLowerCase()
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');
  }
}

class _WheelDiameterReading {
  final Set<int> bsds;
  final String? label;

  const _WheelDiameterReading({required this.bsds, required this.label});

  bool get isEmpty => bsds.isEmpty && label == null;
}

class _WidthRange {
  final double min;
  final double max;

  const _WidthRange(this.min, this.max);

  bool covers(double width) => width >= min - 0.6 && width <= max + 0.6;
}

class _BottomBracketReading {
  final Set<String> shells;
  final Set<String> refusedShells;
  final List<_WidthRange> widths;
  final Set<double> diameters;
  final Set<String> spindles;
  final Set<String> refusedSpindles;
  final double? spindleLengthMm;

  const _BottomBracketReading({
    required this.shells,
    required this.refusedShells,
    required this.widths,
    required this.diameters,
    required this.spindles,
    required this.refusedSpindles,
    required this.spindleLengthMm,
  });

  bool get hasWidths => widths.isNotEmpty;

  bool coversWidth(double width) => widths.any((range) => range.covers(width));

  String describeWidths() {
    String format(double value) => value == value.roundToDouble()
        ? value.round().toString()
        : value.toStringAsFixed(1);
    final labels = <String>{
      for (final range in widths)
        range.min == range.max
            ? format(range.min)
            : '${format(range.min)}-${format(range.max)}',
    };
    return labels.join('/');
  }
}

class _CachedProductSpecs {
  final Map<String, dynamic> values;
  final DateTime fetchedAt;

  const _CachedProductSpecs({
    required this.values,
    required this.fetchedAt,
  });
}

class _CategoryTechMapping {
  final String technicalFamily;
  final String? templateKey;

  const _CategoryTechMapping({
    required this.technicalFamily,
    required this.templateKey,
  });

  String get semanticKey => templateKey ?? technicalFamily;
}

class _BikeCompatibilityContext {
  final String? bikeType;
  final String? wheelSize;
  final double? frontHubSpacingMm;
  final double? rearHubSpacingMm;
  final String? brakeType;
  final String? rimBrakeFamily;
  final int? frontRotorSizeMm;
  final int? rearRotorSizeMm;
  final String? drivetrainConfig;
  final int? drivetrainSpeeds;
  final String? freehubType;
  final String? drivetrainPlatform;
  final String? shiftActuationFamily;
  final String? chainWidthFamily;
  final int? largestCogTeeth;
  final int? frontSpokeHoles;
  final int? rearSpokeHoles;
  final int? aggregateSpokeHoles;
  final String? valveType;
  final String? bottomBracketFamily;
  final double? bbShellWidthMm;
  final double? bbShellDiameterMm;
  final String? spindleInterface;
  // Paso F.2: códigos del registro (`fluid_type`, `axle_type`).
  final String? frontBrakeFluidType;
  final String? rearBrakeFluidType;
  final bool frontBrakeFluidConfirmed;
  final bool rearBrakeFluidConfirmed;
  final String? frontAxleInterface;
  final String? rearAxleInterface;

  const _BikeCompatibilityContext({
    required this.bikeType,
    required this.wheelSize,
    required this.frontHubSpacingMm,
    required this.rearHubSpacingMm,
    required this.brakeType,
    required this.rimBrakeFamily,
    required this.frontRotorSizeMm,
    required this.rearRotorSizeMm,
    required this.drivetrainConfig,
    required this.drivetrainSpeeds,
    required this.freehubType,
    required this.drivetrainPlatform,
    required this.shiftActuationFamily,
    required this.chainWidthFamily,
    required this.largestCogTeeth,
    required this.frontSpokeHoles,
    required this.rearSpokeHoles,
    required this.aggregateSpokeHoles,
    required this.valveType,
    required this.bottomBracketFamily,
    required this.bbShellWidthMm,
    required this.bbShellDiameterMm,
    required this.spindleInterface,
    this.frontBrakeFluidType,
    this.rearBrakeFluidType,
    this.frontBrakeFluidConfirmed = false,
    this.rearBrakeFluidConfirmed = false,
    this.frontAxleInterface,
    this.rearAxleInterface,
  });

  bool get hasKernelFacts {
    return frontBrakeFluidType != null ||
        rearBrakeFluidType != null ||
        frontAxleInterface != null ||
        rearAxleInterface != null ||
        bikeType != null ||
        wheelSize != null ||
        frontHubSpacingMm != null ||
        rearHubSpacingMm != null ||
        brakeType != null ||
        rimBrakeFamily != null ||
        frontRotorSizeMm != null ||
        rearRotorSizeMm != null ||
        drivetrainConfig != null ||
        drivetrainSpeeds != null ||
        freehubType != null ||
        drivetrainPlatform != null ||
        shiftActuationFamily != null ||
        chainWidthFamily != null ||
        largestCogTeeth != null ||
        frontSpokeHoles != null ||
        rearSpokeHoles != null ||
        aggregateSpokeHoles != null ||
        valveType != null ||
        bottomBracketFamily != null ||
        bbShellWidthMm != null ||
        bbShellDiameterMm != null ||
        spindleInterface != null;
  }
}
