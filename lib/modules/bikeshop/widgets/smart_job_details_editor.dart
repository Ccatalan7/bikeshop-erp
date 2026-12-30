import 'dart:convert';
import 'dart:io' show File, Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:http/http.dart' as http;
import 'package:file_saver/file_saver.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:file_picker/file_picker.dart';

import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/layer_rect.dart';
import '../../../shared/utils/pdf_save.dart';
import '../models/bikeshop_models.dart';
import '../../sales/models/sales_models.dart';
import '../../settings/services/appearance_service.dart';
import 'task_form_dialog.dart';
import '../../../shared/utils/error_words.dart';

class SmartJobDetailsEditor extends StatefulWidget {
  final String? customerName;
  final String? bikeName;
  final String? clientRequest;
  final String? diagnosis;
  final String? workPerformed;
  final String? notes;
  final MechanicJob? job;
  final Invoice? invoice;
  final MechanicJobBike? jobBike; // Optional per-bike data
  final Future<void> Function({
    String? clientRequest,
    String? diagnosis,
    String? workPerformed,
    String? notes,
  }) onSave;
  final bool isInline;
  final bool readOnly;

  const SmartJobDetailsEditor({
    super.key,
    this.customerName,
    this.bikeName,
    required this.clientRequest,
    required this.diagnosis,
    required this.workPerformed,
    required this.notes,
    this.job,
    this.invoice,
    this.jobBike,
    this.isInline = false,
    this.readOnly = false,
    required this.onSave,
  });

  @override
  State<SmartJobDetailsEditor> createState() => _SmartJobDetailsEditorState();
}

enum _JobDetailTab { solicitud, diagnostico, trabajos, notas }

class _SmartJobDetailsEditorState extends State<SmartJobDetailsEditor> {
  OverlayEntry? _overlayEntry;
  final LayerLink _layerLink = LayerLink();
  final TextEditingController _textController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _isOpen = false;
  bool _isTriggerHovered = false;
  _JobDetailTab _selectedTab = _JobDetailTab.diagnostico;

  // Display page index for preview navigation (0-3 for solicitud, diagnostico, trabajos, notas)
  int _displayPageIndex = 0;

  // Track original values to detect changes
  late String _originalClientRequest;
  late String _originalDiagnosis;
  late String _originalWorkPerformed;
  late String _originalNotes;

  // Current edited values
  late String _clientRequest;
  late String _diagnosis;
  late String _workPerformed;
  late String _notes;

  @override
  void initState() {
    super.initState();
    _initValues();
    if (widget.isInline) {
      _isOpen = true; // Logically open
      _selectedTab = _getTabFromDisplayPageIndex();
      _textController.text = _getCurrentFieldValue();
      _focusNode.addListener(_handleFocusChange);
    }
  }

  void _initValues() {
    _originalClientRequest = widget.clientRequest ?? '';
    _originalDiagnosis = widget.diagnosis ?? '';
    _originalWorkPerformed = widget.workPerformed ?? '';
    _originalNotes = widget.notes ?? '';

    _clientRequest = _originalClientRequest;
    _diagnosis = _originalDiagnosis;
    _workPerformed = _originalWorkPerformed;
    _notes = _originalNotes;
  }

  void _handleFocusChange() {
    if (widget.isInline && !widget.readOnly && !_focusNode.hasFocus) {
      // Auto-save on blur
      _saveChanges();
    }
  }

  @override
  void didUpdateWidget(SmartJobDetailsEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((!_isOpen && !widget.isInline) ||
        (widget.isInline &&
            (oldWidget.job?.id != widget.job?.id ||
                oldWidget.jobBike?.id != widget.jobBike?.id))) {
      _initValues();
      if (widget.isInline) {
        _textController.text = _getCurrentFieldValue();
      }
    }
  }

  @override
  void dispose() {
    _removeOverlay();
    if (widget.isInline) {
      _focusNode.removeListener(_handleFocusChange);
    }
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _getCurrentFieldValue() {
    switch (_selectedTab) {
      case _JobDetailTab.solicitud:
        return _clientRequest;
      case _JobDetailTab.diagnostico:
        return _diagnosis;
      case _JobDetailTab.trabajos:
        return _workPerformed;
      case _JobDetailTab.notas:
        return _notes;
    }
  }

  void _setCurrentFieldValue(String value) {
    switch (_selectedTab) {
      case _JobDetailTab.solicitud:
        _clientRequest = value;
        break;
      case _JobDetailTab.diagnostico:
        _diagnosis = value;
        break;
      case _JobDetailTab.trabajos:
        _workPerformed = value;
        break;
      case _JobDetailTab.notas:
        _notes = value;
        break;
    }
  }

  void _switchTab(_JobDetailTab newTab) {
    if (newTab == _selectedTab) return;

    // Save current text to the current field
    _setCurrentFieldValue(_textController.text);

    // Switch to new tab
    _selectedTab = newTab;
    _textController.text = _getCurrentFieldValue();

    // Update overlay
    if (!widget.isInline) {
      _overlayEntry?.markNeedsBuild();
    } else {
      setState(() {});
    }

    // Keep focus
    Future.delayed(const Duration(milliseconds: 50), () {
      if (mounted && !widget.readOnly && (_isOpen || widget.isInline)) {
        _focusNode.requestFocus();
      }
    });
  }

  /// Maps the display page index to the corresponding tab.
  _JobDetailTab _getTabFromDisplayPageIndex() {
    final tabsWithContent = <_JobDetailTab>[];
    if (widget.clientRequest?.isNotEmpty ?? false) {
      tabsWithContent.add(_JobDetailTab.solicitud);
    }
    if (widget.diagnosis?.isNotEmpty ?? false) {
      tabsWithContent.add(_JobDetailTab.diagnostico);
    }
    if (widget.workPerformed?.isNotEmpty ?? false) {
      tabsWithContent.add(_JobDetailTab.trabajos);
    }
    if (widget.notes?.isNotEmpty ?? false) {
      tabsWithContent.add(_JobDetailTab.notas);
    }

    if (tabsWithContent.isNotEmpty &&
        _displayPageIndex < tabsWithContent.length) {
      return tabsWithContent[_displayPageIndex];
    }

    return _JobDetailTab.diagnostico;
  }

  void _showOverlay() {
    if (_isOpen || widget.isInline) return;

    _initValues();
    _selectedTab = _getTabFromDisplayPageIndex();
    _textController.text = _getCurrentFieldValue();
    _isOpen = true;

    final renderBox = context.findRenderObject() as RenderBox;
    final layer = Overlay.of(context).context.findRenderObject() as RenderBox;

    _overlayEntry = OverlayEntry(
      builder: (context) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;

        final size = MediaQuery.of(context).size;
        final padding = MediaQuery.of(context).padding;
        final viewInsets = MediaQuery.of(context).viewInsets;
        final at = rectInLayer(renderBox, layer);

        const double popupWidth = 420.0;
        const double maxPopupHeight = 330.0;

        final double spaceBelow =
            size.height - padding.bottom - viewInsets.bottom - 50 - at.bottom;
        final double spaceAbove = at.top - padding.top - 50;

        bool fitsBelowComfortably = spaceBelow > (maxPopupHeight + 100);
        bool showAbove;

        if (fitsBelowComfortably) {
          showAbove = false;
        } else {
          showAbove = spaceAbove >= spaceBelow;
        }

        double availableHeight = showAbove ? spaceAbove : spaceBelow;
        double constrainedHeight =
            availableHeight > maxPopupHeight ? maxPopupHeight : availableHeight;
        if (constrainedHeight < 150) constrainedHeight = 150;

        final bool isRightSide = at.left > (size.width / 2);

        Alignment targetAnchor;
        Alignment followerAnchor;
        Offset offset;

        if (showAbove) {
          if (isRightSide) {
            targetAnchor = Alignment.topRight;
            followerAnchor = Alignment.bottomRight;
            offset = const Offset(0, -5);
          } else {
            targetAnchor = Alignment.topLeft;
            followerAnchor = Alignment.bottomLeft;
            offset = const Offset(0, -5);
          }
        } else {
          if (isRightSide) {
            targetAnchor = Alignment.bottomRight;
            followerAnchor = Alignment.topRight;
            offset = const Offset(0, 5);
          } else {
            targetAnchor = Alignment.bottomLeft;
            followerAnchor = Alignment.topLeft;
            offset = const Offset(0, 5);
          }
        }

        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _saveAndClose,
                child: Container(color: Colors.transparent),
              ),
            ),
            Positioned(
              width: popupWidth,
              child: CompositedTransformFollower(
                link: _layerLink,
                showWhenUnlinked: false,
                targetAnchor: targetAnchor,
                followerAnchor: followerAnchor,
                offset: offset,
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    constraints: BoxConstraints(maxHeight: constrainedHeight),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.grey[850] : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark ? Colors.grey[700]! : Colors.grey[300]!,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.customerName != null ||
                            widget.bikeName != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 8),
                            decoration: BoxDecoration(
                              color:
                                  isDark ? Colors.grey[800] : Colors.grey[100],
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(7),
                                topRight: Radius.circular(7),
                              ),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.person_outline,
                                        size: 14,
                                        color: isDark
                                            ? Colors.grey[400]
                                            : Colors.grey[600],
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          widget.customerName ?? '—',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                            color: isDark
                                                ? Colors.grey[300]
                                                : Colors.grey[700],
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  margin: const EdgeInsets.symmetric(
                                      horizontal: 10),
                                  width: 1,
                                  height: 14,
                                  color: isDark
                                      ? Colors.grey[600]
                                      : Colors.grey[300],
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.pedal_bike,
                                        size: 14,
                                        color: isDark
                                            ? Colors.grey[400]
                                            : Colors.grey[600],
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          widget.bikeName ?? '—',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                            color: isDark
                                                ? Colors.grey[300]
                                                : Colors.grey[700],
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: _saveAndClose,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(Icons.close,
                                        size: 16,
                                        color: isDark
                                            ? Colors.grey[400]
                                            : Colors.grey[500]),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey[800] : Colors.grey[50],
                            borderRadius: (widget.customerName == null &&
                                    widget.bikeName == null)
                                ? const BorderRadius.only(
                                    topLeft: Radius.circular(7),
                                    topRight: Radius.circular(7),
                                  )
                                : null,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _buildSegmentedTabs(isDark),
                              ),
                              if (widget.customerName == null &&
                                  widget.bikeName == null) ...[
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: _saveAndClose,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.all(4),
                                    child: Icon(Icons.close,
                                        size: 18,
                                        color: isDark
                                            ? Colors.grey[400]
                                            : Colors.grey[500]),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: TextField(
                              controller: _textController,
                              focusNode: _focusNode,
                              readOnly: widget.readOnly,
                              maxLines: 8,
                              minLines: 5,
                              autofocus: !widget.readOnly,
                              style: TextStyle(
                                fontSize: 14,
                                color: isDark
                                    ? Colors.grey[200]
                                    : Colors.grey[800],
                              ),
                              decoration: InputDecoration(
                                hintText: _getHintText(),
                                hintStyle: TextStyle(
                                  color: isDark
                                      ? Colors.grey[600]
                                      : Colors.grey[400],
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(6),
                                  borderSide: BorderSide(
                                    color: isDark
                                        ? Colors.grey[700]!
                                        : Colors.grey[300]!,
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(6),
                                  borderSide: BorderSide(
                                    color: isDark
                                        ? Colors.grey[700]!
                                        : Colors.grey[300]!,
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(6),
                                  borderSide: BorderSide(
                                    color: theme.colorScheme.primary,
                                    width: 1.5,
                                  ),
                                ),
                                contentPadding: const EdgeInsets.all(10),
                                filled: true,
                                fillColor:
                                    isDark ? Colors.grey[900] : Colors.white,
                              ),
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey[800] : Colors.grey[50],
                            borderRadius: const BorderRadius.only(
                              bottomLeft: Radius.circular(7),
                              bottomRight: Radius.circular(7),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  widget.readOnly
                                      ? 'Solo lectura · decisión comercial cerrada'
                                      : 'Click afuera para guardar',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? Colors.grey[500]
                                        : Colors.grey[500],
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ),
                              if (widget.job != null) ...[
                                if (!widget.readOnly) ...[
                                  _SmartDetailsExportButton(
                                    icon: Icons.add_task,
                                    tooltip: 'Crear Tarea',
                                    onTap: () {
                                      // Close overlay first if it's open
                                      if (!widget.isInline) _saveAndClose();

                                      showDialog(
                                        context: context,
                                        builder: (context) => TaskFormDialog(
                                          prefillJobId: widget.job?.id,
                                          prefillJobNumber:
                                              widget.job?.jobNumber,
                                          prefillCustomerId:
                                              widget.job?.customerId,
                                          prefillCustomerName:
                                              widget.customerName,
                                        ),
                                      );
                                    },
                                    isDark: isDark,
                                    iconColor:
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                _SmartDetailsExportButton(
                                  icon: Icons.picture_as_pdf_outlined,
                                  tooltip: 'Exportar a PDF',
                                  onTap: () =>
                                      _showExportDialog(context, 'pdf'),
                                  isDark: isDark,
                                ),
                                const SizedBox(width: 4),
                                _SmartDetailsExportButton(
                                  icon: Icons.description_outlined,
                                  tooltip: 'Exportar a Word',
                                  onTap: () =>
                                      _showExportDialog(context, 'word'),
                                  isDark: isDark,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    Overlay.of(context).insert(_overlayEntry!);

    Future.delayed(const Duration(milliseconds: 50), () {
      if (mounted && _isOpen && !widget.readOnly) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isInline) {
      final theme = Theme.of(context);
      final isDark = theme.brightness == Brightness.dark;
      return _buildEditorContent(isDark, isPopup: false);
    }

    // Original trigger widget behavior
    return _buildTriggerWidget();
  }

  Widget _buildEditorContent(bool isDark, {required bool isPopup}) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header (Customer/Bike) - Only for Popup
        if (isPopup && (widget.customerName != null || widget.bikeName != null))
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? Colors.grey[800] : Colors.grey[100],
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(7),
                topRight: Radius.circular(7),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Row(
                    children: [
                      Icon(
                        Icons.person_outline,
                        size: 14,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.customerName ?? '—',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.grey[300] : Colors.grey[700],
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  width: 1,
                  height: 14,
                  color: isDark ? Colors.grey[600] : Colors.grey[300],
                ),
                Expanded(
                  flex: 2,
                  child: Row(
                    children: [
                      Icon(
                        Icons.pedal_bike,
                        size: 14,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          widget.bikeName ?? '—',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.grey[300] : Colors.grey[700],
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: _saveAndClose,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.close,
                        size: 16,
                        color: isDark ? Colors.grey[400] : Colors.grey[500]),
                  ),
                ),
              ],
            ),
          ),

        // Tabs
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey[800] : Colors.grey[50],
            borderRadius: (isPopup &&
                    widget.customerName == null &&
                    widget.bikeName == null)
                ? const BorderRadius.only(
                    topLeft: Radius.circular(7),
                    topRight: Radius.circular(7),
                  )
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: _buildSegmentedTabs(isDark),
              ),
              if (isPopup &&
                  widget.customerName == null &&
                  widget.bikeName == null) ...[
                const SizedBox(width: 8),
                InkWell(
                  onTap: _saveAndClose,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.close,
                        size: 18,
                        color: isDark ? Colors.grey[400] : Colors.grey[500]),
                  ),
                ),
              ],
            ],
          ),
        ),

        // Text Editor
        Flexible(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _textController,
              focusNode: _focusNode,
              readOnly: widget.readOnly,
              maxLines: isPopup ? 8 : (widget.isInline ? 12 : 8),
              minLines: isPopup ? 5 : 5,
              autofocus: isPopup && !widget.readOnly,
              style: TextStyle(
                fontSize: 14,
                color: isDark ? Colors.grey[200] : Colors.grey[800],
              ),
              decoration: InputDecoration(
                hintText: _getHintText(),
                hintStyle: TextStyle(
                  color: isDark ? Colors.grey[600] : Colors.grey[400],
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: BorderSide(
                    color: isDark ? Colors.grey[700]! : Colors.grey[300]!,
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: BorderSide(
                    color: isDark ? Colors.grey[700]! : Colors.grey[300]!,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(6),
                  borderSide: BorderSide(
                    color: theme.colorScheme.primary,
                    width: 1.5,
                  ),
                ),
                contentPadding: const EdgeInsets.all(10),
                filled: true,
                fillColor: isDark ? Colors.grey[900] : Colors.white,
              ),
            ),
          ),
        ),

        // Footer
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? Colors.grey[800] : Colors.grey[50],
            borderRadius: (isPopup)
                ? const BorderRadius.only(
                    bottomLeft: Radius.circular(7),
                    bottomRight: Radius.circular(7),
                  )
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.readOnly
                      ? 'Solo lectura · decisión comercial cerrada'
                      : isPopup
                          ? 'Click afuera para guardar'
                          : 'Guardado automático al salir',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? Colors.grey[500] : Colors.grey[500],
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
              if (widget.job != null) ...[
                if (!widget.readOnly) ...[
                  _SmartDetailsExportButton(
                    icon: Icons.add_task,
                    tooltip: 'Crear Tarea',
                    onTap: () {
                      // Close overlay first if it's open
                      if (!widget.isInline) _saveAndClose();

                      showDialog(
                        context: context,
                        builder: (context) => TaskFormDialog(
                          prefillJobId: widget.job?.id,
                          prefillJobNumber: widget.job?.jobNumber,
                          prefillCustomerId: widget.job?.customerId,
                          prefillCustomerName: widget.customerName,
                        ),
                      );
                    },
                    isDark: isDark,
                    iconColor: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 4),
                ],
                _SmartDetailsExportButton(
                  icon: Icons.picture_as_pdf_outlined,
                  tooltip: 'Exportar a PDF',
                  onTap: () => _showExportDialog(context, 'pdf'),
                  isDark: isDark,
                ),
                const SizedBox(width: 4),
                _SmartDetailsExportButton(
                  icon: Icons.description_outlined,
                  tooltip: 'Exportar a Word',
                  onTap: () => _showExportDialog(context, 'word'),
                  isDark: isDark,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTriggerWidget() {
    // Get all pages with content
    final pages = <({String label, String content})>[];
    if (widget.clientRequest?.isNotEmpty ?? false) {
      pages.add((label: 'Solicitud', content: widget.clientRequest!));
    }
    if (widget.diagnosis?.isNotEmpty ?? false) {
      pages.add((label: 'Diagnóstico', content: widget.diagnosis!));
    }
    if (widget.workPerformed?.isNotEmpty ?? false) {
      pages.add((label: 'Trabajos', content: widget.workPerformed!));
    }
    if (widget.notes?.isNotEmpty ?? false) {
      pages.add((label: 'Notas', content: widget.notes!));
    }

    final hasAnyContent = pages.isNotEmpty;
    final filledCount = pages.length;

    // Ensure display page index is valid
    if (_displayPageIndex >= filledCount) {
      _displayPageIndex = 0;
    }

    // Current page to display
    final currentPage = hasAnyContent ? pages[_displayPageIndex] : null;

    return CompositedTransformTarget(
      link: _layerLink,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isTriggerHovered = true),
        onExit: (_) => setState(() => _isTriggerHovered = false),
        child: InkWell(
          onTap: _showOverlay,
          borderRadius: BorderRadius.circular(6),
          hoverColor: Colors.transparent,
          splashColor:
              Theme.of(context).colorScheme.primary.withValues(alpha: 0.06),
          highlightColor: Colors.transparent,
          child: Tooltip(
            message: hasAnyContent
                ? currentPage!.content
                : 'Click para agregar detalles',
            waitDuration: const Duration(milliseconds: 500),
            showDuration: Duration.zero,
            preferBelow: true,
            decoration: BoxDecoration(
              color: Colors.grey[850],
              borderRadius: BorderRadius.circular(6),
            ),
            textStyle: const TextStyle(
              fontSize: 12,
              color: Colors.white,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                color: _isTriggerHovered
                    ? Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.05)
                    : Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0),
                border: Border.all(
                  color: _isTriggerHovered
                      ? Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.18)
                      : Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: !hasAnyContent
                        ? Text(
                            '—',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.grey[400],
                              fontStyle: FontStyle.italic,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Labeled content: "Solicitud: texto..."
                              // Un `RichText` sólo se puede marcar y copiar si
                              // se inscribe en la zona de la página, como hace
                              // `Text` por su cuenta.
                              RichText(
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                selectionRegistrar:
                                    SelectionContainer.maybeOf(context),
                                selectionColor:
                                    DefaultSelectionStyle.of(context)
                                        .selectionColor,
                                text: TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '${currentPage!.label}: ',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.color,
                                      ),
                                    ),
                                    TextSpan(
                                      text: currentPage.content,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.color
                                            ?.withValues(alpha: 0.8),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(width: 4),
                  // Right side: counter + navigation arrows
                  if (filledCount > 0)
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Counter badge
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color:
                                VinabikeThemeRoles.of(context).info.container,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '${_displayPageIndex + 1}/$filledCount',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: VinabikeThemeRoles.of(context)
                                  .info
                                  .onContainer,
                            ),
                          ),
                        ),
                        // Navigation arrows (only if more than 1 page)
                        if (filledCount > 1)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () {
                                  setState(() {
                                    _displayPageIndex =
                                        (_displayPageIndex - 1 + filledCount) %
                                            filledCount;
                                  });
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.chevron_left,
                                    size: 14,
                                    color: Colors.grey[600],
                                  ),
                                ),
                              ),
                              InkWell(
                                onTap: () {
                                  setState(() {
                                    _displayPageIndex =
                                        (_displayPageIndex + 1) % filledCount;
                                  });
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: Icon(
                                    Icons.chevron_right,
                                    size: 14,
                                    color: Colors.grey[600],
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    )
                  else
                    Icon(
                      Icons.edit_outlined,
                      size: 14,
                      color: Colors.grey[400],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSegmentedTabs(bool isDark) {
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.grey[200],
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          _buildTabButton(_JobDetailTab.solicitud, 'Solicitud', isDark),
          _buildTabButton(_JobDetailTab.diagnostico, 'Diagnóstico', isDark),
          _buildTabButton(_JobDetailTab.trabajos, 'Trabajos', isDark),
          _buildTabButton(_JobDetailTab.notas, 'Notas', isDark),
        ],
      ),
    );
  }

  Widget _buildTabButton(_JobDetailTab tab, String label, bool isDark) {
    final isSelected = _selectedTab == tab;
    final hasContent = _tabHasContent(tab);

    return Expanded(
      child: GestureDetector(
        onTap: () => _switchTab(tab),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? Colors.grey[700] : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.1),
                      blurRadius: 2,
                      offset: const Offset(0, 1),
                    )
                  ]
                : null,
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // En un panel angosto la etiqueta se achica en vez de
                // salirse de su cuarto («Diagnóstico» se desbordaba 4 px en
                // el detalle del calendario).
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.w500,
                        color: isSelected
                            ? (isDark ? Colors.white : Colors.grey[800])
                            : (isDark ? Colors.grey[500] : Colors.grey[600]),
                      ),
                    ),
                  ),
                ),
                if (hasContent && !isSelected) ...[
                  const SizedBox(width: 3),
                  Container(
                    width: 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.blue[400] : Colors.blue[600],
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool _tabHasContent(_JobDetailTab tab) {
    switch (tab) {
      case _JobDetailTab.solicitud:
        return _clientRequest.isNotEmpty;
      case _JobDetailTab.diagnostico:
        return _diagnosis.isNotEmpty;
      case _JobDetailTab.trabajos:
        return _workPerformed.isNotEmpty;
      case _JobDetailTab.notas:
        return _notes.isNotEmpty;
    }
  }

  String _getHintText() {
    switch (_selectedTab) {
      case _JobDetailTab.solicitud:
        return 'Describe la solicitud del cliente...';
      case _JobDetailTab.diagnostico:
        return 'Ingresa el diagnóstico...';
      case _JobDetailTab.trabajos:
        return 'Lista los trabajos a realizar...';
      case _JobDetailTab.notas:
        return 'Notas adicionales del técnico...';
    }
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    _isOpen = false;
  }

  void _saveChanges() {
    if (widget.readOnly) return;
    _setCurrentFieldValue(_textController.text);

    final clientRequestChanged =
        _clientRequest.trim() != _originalClientRequest.trim();
    final diagnosisChanged = _diagnosis.trim() != _originalDiagnosis.trim();
    final workPerformedChanged =
        _workPerformed.trim() != _originalWorkPerformed.trim();
    final notesChanged = _notes.trim() != _originalNotes.trim();

    if (clientRequestChanged ||
        diagnosisChanged ||
        workPerformedChanged ||
        notesChanged) {
      widget.onSave(
        clientRequest: clientRequestChanged
            ? (_clientRequest.trim().isEmpty ? '' : _clientRequest.trim())
            : null,
        diagnosis: diagnosisChanged
            ? (_diagnosis.trim().isEmpty ? '' : _diagnosis.trim())
            : null,
        workPerformed: workPerformedChanged
            ? (_workPerformed.trim().isEmpty ? '' : _workPerformed.trim())
            : null,
        notes:
            notesChanged ? (_notes.trim().isEmpty ? '' : _notes.trim()) : null,
      );

      // Update originals to prevent repeated saves
      _originalClientRequest = _clientRequest;
      _originalDiagnosis = _diagnosis;
      _originalWorkPerformed = _workPerformed;
      _originalNotes = _notes;
    }
  }

  void _saveAndClose() {
    _saveChanges();
    if (!widget.isInline) {
      _removeOverlay();
    }
  }

  Future<void> _exportToPdf(BuildContext context, bool includeInvoice,
      Map<String, bool> fieldSelection) async {
    final job = widget.job;
    if (job == null) return;

    try {
      final pdf = pw.Document();
      final dateFormat = DateFormat('dd/MM/yyyy');
      final currencyFormat = ChileanUtils.currencyFormat;

      pw.ImageProvider? logoImage;
      try {
        final appearanceService = context.read<AppearanceService>();
        final logoUrl = appearanceService.companyLogoUrl;
        if (logoUrl != null && logoUrl.isNotEmpty) {
          final response = await http.get(Uri.parse(logoUrl));
          if (response.statusCode == 200) {
            logoImage = pw.MemoryImage(response.bodyBytes);
          }
        }
      } catch (_) {}

      if (includeInvoice && widget.invoice != null) {
        final invoice = widget.invoice!;
        pdf.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.letter,
            margin: const pw.EdgeInsets.all(40),
            build: (context) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    if (logoImage != null)
                      pw.Image(logoImage,
                          width: 100, height: 35, fit: pw.BoxFit.contain)
                    else
                      pw.Text('FACTURA',
                          style: pw.TextStyle(
                              fontSize: 18, fontWeight: pw.FontWeight.bold)),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(invoice.invoiceNumber,
                            style: pw.TextStyle(
                                fontSize: 14, fontWeight: pw.FontWeight.bold)),
                        pw.Text('Fecha: ${dateFormat.format(invoice.date)}',
                            style: const pw.TextStyle(fontSize: 10)),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 20),
                pw.Divider(),
                pw.SizedBox(height: 10),
                pw.Text('Cliente: ${invoice.customerName ?? "Sin nombre"}',
                    style: const pw.TextStyle(fontSize: 11)),
                pw.SizedBox(height: 20),
                pw.Table(
                  border: pw.TableBorder.all(color: PdfColors.grey300),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(3),
                    1: const pw.FlexColumnWidth(1),
                    2: const pw.FlexColumnWidth(1.5),
                    3: const pw.FlexColumnWidth(1.5),
                  },
                  children: [
                    pw.TableRow(
                      decoration:
                          const pw.BoxDecoration(color: PdfColors.grey200),
                      children: [
                        pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text('Descripción',
                                style: pw.TextStyle(
                                    fontWeight: pw.FontWeight.bold,
                                    fontSize: 10))),
                        pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text('Cant.',
                                style: pw.TextStyle(
                                    fontWeight: pw.FontWeight.bold,
                                    fontSize: 10),
                                textAlign: pw.TextAlign.center)),
                        pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text('Precio',
                                style: pw.TextStyle(
                                    fontWeight: pw.FontWeight.bold,
                                    fontSize: 10),
                                textAlign: pw.TextAlign.right)),
                        pw.Padding(
                            padding: const pw.EdgeInsets.all(6),
                            child: pw.Text('Total',
                                style: pw.TextStyle(
                                    fontWeight: pw.FontWeight.bold,
                                    fontSize: 10),
                                textAlign: pw.TextAlign.right)),
                      ],
                    ),
                    ...invoice.items.map((item) => pw.TableRow(
                          children: [
                            pw.Padding(
                                padding: const pw.EdgeInsets.all(6),
                                child: pw.Text(
                                    item.description ?? item.productName ?? '',
                                    style: const pw.TextStyle(fontSize: 10))),
                            pw.Padding(
                                padding: const pw.EdgeInsets.all(6),
                                child: pw.Text('${item.quantity.toInt()}',
                                    style: const pw.TextStyle(fontSize: 10),
                                    textAlign: pw.TextAlign.center)),
                            pw.Padding(
                                padding: const pw.EdgeInsets.all(6),
                                child: pw.Text(
                                    currencyFormat.format(item.unitPrice),
                                    style: const pw.TextStyle(fontSize: 10),
                                    textAlign: pw.TextAlign.right)),
                            pw.Padding(
                                padding: const pw.EdgeInsets.all(6),
                                child: pw.Text(
                                    currencyFormat.format(item.lineTotal),
                                    style: const pw.TextStyle(fontSize: 10),
                                    textAlign: pw.TextAlign.right)),
                          ],
                        )),
                  ],
                ),
                pw.SizedBox(height: 10),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Container(
                    width: 180,
                    child: pw.Column(
                      children: [
                        pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text('Subtotal:',
                                  style: const pw.TextStyle(fontSize: 10)),
                              pw.Text(currencyFormat.format(invoice.subtotal),
                                  style: const pw.TextStyle(fontSize: 10)),
                            ]),
                        if (invoice.ivaAmount > 0)
                          pw.Row(
                              mainAxisAlignment:
                                  pw.MainAxisAlignment.spaceBetween,
                              children: [
                                pw.Text('IVA:',
                                    style: const pw.TextStyle(fontSize: 10)),
                                pw.Text(
                                    currencyFormat.format(invoice.ivaAmount),
                                    style: const pw.TextStyle(fontSize: 10)),
                              ]),
                        pw.Divider(),
                        pw.Row(
                            mainAxisAlignment:
                                pw.MainAxisAlignment.spaceBetween,
                            children: [
                              pw.Text('Total:',
                                  style: pw.TextStyle(
                                      fontSize: 12,
                                      fontWeight: pw.FontWeight.bold)),
                              pw.Text(currencyFormat.format(invoice.total),
                                  style: pw.TextStyle(
                                      fontSize: 12,
                                      fontWeight: pw.FontWeight.bold)),
                            ]),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }

      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.all(40),
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  if (logoImage != null)
                    pw.Image(logoImage,
                        width: 100, height: 35, fit: pw.BoxFit.contain)
                  else
                    pw.Text('ORDEN DE TRABAJO',
                        style: pw.TextStyle(
                            fontSize: 18, fontWeight: pw.FontWeight.bold)),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('Trabajo #${job.jobNumber ?? ""}',
                          style: pw.TextStyle(
                              fontSize: 14, fontWeight: pw.FontWeight.bold)),
                      pw.Text('Ingreso: ${dateFormat.format(job.arrivalDate)}',
                          style: const pw.TextStyle(fontSize: 10)),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 20),
              pw.Divider(),
              pw.SizedBox(height: 10),
              pw.Row(
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('Cliente',
                            style: pw.TextStyle(
                                fontSize: 10,
                                fontWeight: pw.FontWeight.bold,
                                color: PdfColors.grey700)),
                        pw.Text(widget.customerName ?? '—',
                            style: const pw.TextStyle(fontSize: 11)),
                      ],
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('Bicicleta',
                            style: pw.TextStyle(
                                fontSize: 10,
                                fontWeight: pw.FontWeight.bold,
                                color: PdfColors.grey700)),
                        pw.Text(widget.bikeName ?? '—',
                            style: const pw.TextStyle(fontSize: 11)),
                      ],
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 20),
              if (fieldSelection['solicitud'] == true)
                _buildPdfSection('Solicitud del Cliente', _clientRequest),
              if (fieldSelection['diagnostico'] == true)
                _buildPdfSection('Diagnóstico', _diagnosis),
              if (fieldSelection['trabajos'] == true)
                _buildPdfSection('Trabajos Realizados', _workPerformed),
              if (fieldSelection['notas'] == true)
                _buildPdfSection('Notas', _notes),
              pw.SizedBox(height: 20),
              pw.Container(
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('Costo Total',
                        style: pw.TextStyle(
                            fontSize: 12, fontWeight: pw.FontWeight.bold)),
                    pw.Text(currencyFormat.format(job.totalCost),
                        style: pw.TextStyle(
                            fontSize: 14, fontWeight: pw.FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

      final bytes = await pdf.save();
      final fileName =
          'pega_${job.jobNumber ?? job.id}_${includeInvoice ? "con_factura" : "detalles"}.pdf';

      if (!kIsWeb &&
          (Platform.isMacOS || Platform.isWindows || Platform.isLinux)) {
        final String? outputFile = await FilePicker.platform.saveFile(
          dialogTitle: 'Exportar PDF',
          fileName: fileName,
          allowedExtensions: ['pdf'],
          type: FileType.custom,
        );

        if (outputFile != null) {
          final file = File(outputFile);
          await file.writeAsBytes(bytes);
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('PDF guardado en: $outputFile'),
                backgroundColor: Colors.green,
              ),
            );
          }
        }
      } else {
        await sharePdf(bytes: bytes, filename: fileName);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error al exportar: ${errorWords(e)}'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  pw.Widget _buildPdfSection(String title, String content) {
    if (content.isEmpty) {
      return pw.Container();
    }
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 16),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 11,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blue800,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Text(content, style: const pw.TextStyle(fontSize: 10)),
          ),
        ],
      ),
    );
  }

  Future<void> _exportToWord(BuildContext context, bool includeInvoice,
      Map<String, bool> fieldSelection) async {
    final job = widget.job;
    if (job == null) return;

    try {
      final dateFormat = DateFormat('dd/MM/yyyy');
      final currencyFormat = ChileanUtils.currencyFormat;

      final html = StringBuffer();
      html.writeln('<!DOCTYPE html>');
      html.writeln(
          '<html xmlns:o="urn:schemas-microsoft-com:office:office" xmlns:w="urn:schemas-microsoft-com:office:word">');
      html.writeln(
          '<head><meta charset="UTF-8"><title>Trabajo ${job.jobNumber ?? ""}</title>');
      html.writeln('<style>');
      html.writeln(
          'body { font-family: Arial, sans-serif; font-size: 11pt; margin: 40px; }');
      html.writeln(
          'h1 { font-size: 16pt; color: #1a237e; border-bottom: 2px solid #1a237e; padding-bottom: 8px; }');
      html.writeln('h2 { font-size: 13pt; color: #1565c0; margin-top: 20px; }');
      html.writeln(
          '.header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 20px; }');
      html.writeln('.info-row { margin: 4px 0; }');
      html.writeln('.label { font-weight: bold; color: #666; }');
      html.writeln(
          '.section { background: #f5f5f5; padding: 12px; border-radius: 4px; margin: 10px 0; border-left: 3px solid #1565c0; }');
      html.writeln(
          '.total-box { background: #e3f2fd; padding: 15px; border-radius: 6px; margin-top: 20px; text-align: right; }');
      html.writeln(
          '.total-amount { font-size: 14pt; font-weight: bold; color: #1565c0; }');
      html.writeln(
          'table { width: 100%; border-collapse: collapse; margin: 15px 0; }');
      html.writeln(
          'th { background: #e0e0e0; padding: 8px; text-align: left; border: 1px solid #ccc; }');
      html.writeln('td { padding: 8px; border: 1px solid #ccc; }');
      html.writeln('.text-right { text-align: right; }');
      html.writeln('.divider { border-top: 1px solid #ccc; margin: 25px 0; }');
      html.writeln('</style></head><body>');

      if (includeInvoice && widget.invoice != null) {
        final invoice = widget.invoice!;
        html.writeln('<h1>FACTURA ${invoice.invoiceNumber}</h1>');
        html.writeln(
            '<div class="info-row"><span class="label">Fecha:</span> ${dateFormat.format(invoice.date)}</div>');
        html.writeln(
            '<div class="info-row"><span class="label">Cliente:</span> ${invoice.customerName ?? "Sin nombre"}</div>');
        html.writeln('<table>');
        html.writeln(
            '<tr><th>Descripción</th><th style="width:60px">Cant.</th><th style="width:100px" class="text-right">Precio</th><th style="width:100px" class="text-right">Total</th></tr>');
        for (final item in invoice.items) {
          html.writeln('<tr>');
          html.writeln(
              '<td>${_escapeHtml(item.description ?? item.productName ?? "")}</td>');
          html.writeln('<td class="text-right">${item.quantity.toInt()}</td>');
          html.writeln(
              '<td class="text-right">${currencyFormat.format(item.unitPrice)}</td>');
          html.writeln(
              '<td class="text-right">${currencyFormat.format(item.lineTotal)}</td>');
          html.writeln('</tr>');
        }
        html.writeln('</table>');
        html.writeln('<div style="text-align: right; margin-top: 10px;">');
        html.writeln(
            '<div>Subtotal: ${currencyFormat.format(invoice.subtotal)}</div>');
        if (invoice.ivaAmount > 0) {
          html.writeln(
              '<div>IVA: ${currencyFormat.format(invoice.ivaAmount)}</div>');
        }
        html.writeln(
            '<div style="font-size: 13pt; font-weight: bold; margin-top: 5px;">TOTAL: ${currencyFormat.format(invoice.total)}</div>');
        html.writeln('</div>');
        html.writeln('<div class="divider"></div>');
      }

      html.writeln(
          '<h1>ORDEN DE TRABAJO - Trabajo #${job.jobNumber ?? ""}</h1>');
      html.writeln(
          '<div class="info-row"><span class="label">Fecha de ingreso:</span> ${dateFormat.format(job.arrivalDate)}</div>');
      html.writeln(
          '<div class="info-row"><span class="label">Cliente:</span> ${_escapeHtml(widget.customerName ?? "—")}</div>');
      html.writeln(
          '<div class="info-row"><span class="label">Bicicleta:</span> ${_escapeHtml(widget.bikeName ?? "—")}</div>');

      if (fieldSelection['solicitud'] == true && _clientRequest.isNotEmpty) {
        html.writeln('<h2>Solicitud del Cliente</h2>');
        html.writeln(
            '<div class="section">${_escapeHtml(_clientRequest).replaceAll('\n', '<br>')}</div>');
      }

      if (fieldSelection['diagnostico'] == true && _diagnosis.isNotEmpty) {
        html.writeln('<h2>Diagnóstico</h2>');
        html.writeln(
            '<div class="section">${_escapeHtml(_diagnosis).replaceAll('\n', '<br>')}</div>');
      }

      if (fieldSelection['trabajos'] == true && _workPerformed.isNotEmpty) {
        html.writeln('<h2>Trabajos Realizados</h2>');
        html.writeln(
            '<div class="section">${_escapeHtml(_workPerformed).replaceAll('\n', '<br>')}</div>');
      }

      if (fieldSelection['notas'] == true && _notes.isNotEmpty) {
        html.writeln('<h2>Notas</h2>');
        html.writeln(
            '<div class="section">${_escapeHtml(_notes).replaceAll('\n', '<br>')}</div>');
      }

      html.writeln('<div class="total-box">');
      html.writeln('<span class="label">Costo Total: </span>');
      html.writeln(
          '<span class="total-amount">${currencyFormat.format(job.totalCost)}</span>');
      html.writeln('</div>');
      html.writeln('</body></html>');

      final bytes = utf8.encode(html.toString());
      final fileName =
          'pega_${job.jobNumber ?? job.id}${includeInvoice ? "_con_factura" : ""}.doc';

      String? savedPath;

      if (kIsWeb) {
        await FileSaver.instance.saveFile(
          name: fileName.replaceAll('.doc', ''),
          bytes: Uint8List.fromList(bytes),
          ext: 'doc',
          mimeType: MimeType.microsoftWord,
        );
      } else {
        final downloadsDir = await getDownloadsDirectory();
        if (downloadsDir == null) {
          throw Exception('No se pudo acceder a la carpeta de Descargas');
        }

        final file = File('${downloadsDir.path}/$fileName');
        await file.writeAsBytes(bytes);
        savedPath = file.path;

        final uri = Uri.file(file.path);
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri);
        }
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            persist: false,
            content: const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.white, size: 18),
                SizedBox(width: 8),
                Expanded(child: Text('Archivo Word guardado en Descargas')),
              ],
            ),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 3),
            action: savedPath != null
                ? SnackBarAction(
                    label: 'Abrir carpeta',
                    textColor: Colors.white,
                    onPressed: () async {
                      final downloadsDir = await getDownloadsDirectory();
                      if (downloadsDir != null) {
                        final uri = Uri.file(downloadsDir.path);
                        if (await canLaunchUrl(uri)) {
                          await launchUrl(uri);
                        }
                      }
                    },
                  )
                : null,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error al exportar: ${errorWords(e)}'),
              backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showExportDialog(BuildContext context, String format) {
    final hasInvoice = widget.invoice != null;
    bool includeInvoice = hasInvoice;

    bool exportSolicitud = _clientRequest.isNotEmpty;
    bool exportDiagnostico = _diagnosis.isNotEmpty;
    bool exportTrabajos = _workPerformed.isNotEmpty;
    bool exportNotas = _notes.isNotEmpty;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            contentPadding: const EdgeInsets.all(20),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      format == 'pdf'
                          ? Icons.picture_as_pdf
                          : Icons.description,
                      color:
                          format == 'pdf' ? Colors.red[400] : Colors.blue[400],
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Text(
                      format == 'pdf' ? 'Exportar a PDF' : 'Exportar a Word',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (hasInvoice) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.grey[800] : Colors.grey[100],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: Checkbox(
                            value: includeInvoice,
                            onChanged: (v) => setDialogState(
                                () => includeInvoice = v ?? false),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Incluir factura',
                                style: TextStyle(
                                    fontWeight: FontWeight.w500, fontSize: 13),
                              ),
                              Text(
                                'La factura irá en la primera página',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark
                                      ? Colors.grey[400]
                                      : Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            widget.invoice!.invoiceNumber,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.green[700],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? Colors.grey[800] : Colors.grey[100],
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline,
                            size: 16, color: Colors.grey[500]),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Este trabajo no tiene factura asociada',
                            style: TextStyle(
                              fontSize: 12,
                              color:
                                  isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Campos a exportar:',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark ? Colors.grey[300] : Colors.grey[700],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _buildFieldCheckbox(
                      label: 'Solicitud',
                      value: exportSolicitud,
                      hasContent: _clientRequest.isNotEmpty,
                      isDark: isDark,
                      onChanged: (v) =>
                          setDialogState(() => exportSolicitud = v ?? false),
                    ),
                    _buildFieldCheckbox(
                      label: 'Diagnóstico',
                      value: exportDiagnostico,
                      hasContent: _diagnosis.isNotEmpty,
                      isDark: isDark,
                      onChanged: (v) =>
                          setDialogState(() => exportDiagnostico = v ?? false),
                    ),
                    _buildFieldCheckbox(
                      label: 'Trabajos',
                      value: exportTrabajos,
                      hasContent: _workPerformed.isNotEmpty,
                      isDark: isDark,
                      onChanged: (v) =>
                          setDialogState(() => exportTrabajos = v ?? false),
                    ),
                    _buildFieldCheckbox(
                      label: 'Notas',
                      value: exportNotas,
                      hasContent: _notes.isNotEmpty,
                      isDark: isDark,
                      onChanged: (v) =>
                          setDialogState(() => exportNotas = v ?? false),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  'Cancelar',
                  style: TextStyle(
                      color: isDark ? Colors.grey[400] : Colors.grey[600]),
                ),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  final fieldSelection = {
                    'solicitud': exportSolicitud,
                    'diagnostico': exportDiagnostico,
                    'trabajos': exportTrabajos,
                    'notas': exportNotas,
                  };
                  if (format == 'pdf') {
                    _exportToPdf(context, includeInvoice, fieldSelection);
                  } else {
                    _exportToWord(context, includeInvoice, fieldSelection);
                  }
                },
                icon: Icon(
                  format == 'pdf' ? Icons.download : Icons.download,
                  size: 16,
                ),
                label: const Text('Exportar'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFieldCheckbox({
    required String label,
    required bool value,
    required bool hasContent,
    required bool isDark,
    required ValueChanged<bool?> onChanged,
  }) {
    return InkWell(
      onTap: hasContent ? () => onChanged(!value) : null,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: !hasContent
              ? (isDark ? Colors.grey[800] : Colors.grey[200])
              : value
                  ? (isDark
                      ? Colors.blue.withValues(alpha: 0.2)
                      : Colors.blue.withValues(alpha: 0.1))
                  : (isDark ? Colors.grey[700] : Colors.grey[100]),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: !hasContent
                ? Colors.transparent
                : value
                    ? Colors.blue.withValues(alpha: 0.5)
                    : (isDark ? Colors.grey[600]! : Colors.grey[300]!),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: Checkbox(
                value: hasContent ? value : false,
                onChanged: hasContent ? onChanged : null,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: !hasContent
                    ? (isDark ? Colors.grey[600] : Colors.grey[500])
                    : value
                        ? (isDark ? Colors.blue[300] : Colors.blue[700])
                        : (isDark ? Colors.grey[400] : Colors.grey[700]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _escapeHtml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }
}

class _SmartDetailsExportButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isDark;
  final Color? iconColor;

  const _SmartDetailsExportButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.isDark,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(
            icon,
            size: 16,
            color: iconColor ?? (isDark ? Colors.grey[500] : Colors.grey[600]),
          ),
        ),
      ),
    );
  }
}
