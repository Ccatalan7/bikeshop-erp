import 'package:flutter/material.dart';
import 'package:vinabike_erp/shared/themes/app_theme.dart';
import 'package:vinabike_erp/shared/themes/appearance_preset.dart';

/// A page of the site's administration inside the ERP's theme, whose roles
/// its controls are drawn with.
Widget siteAdminHost(
  Widget page, {
  Brightness brightness = Brightness.light,
}) =>
    MaterialApp(
      theme: AppTheme.resolve(
        preset: AppearancePresets.language,
        brightness: brightness,
      ),
      home: Scaffold(body: page),
    );
