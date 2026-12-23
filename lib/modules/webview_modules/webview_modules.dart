import 'package:flutter/material.dart';
import '../../shared/services/return_navigation.dart';
import '../../shared/utils/responsive_viewport.dart';
import '../../shared/widgets/main_layout.dart';
import '../../shared/widgets/webview_module_page.dart';

/// WhatsApp Web Module - Always accessible from sidebar
class WhatsAppWebModulePage extends StatelessWidget {
  const WhatsAppWebModulePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const MainLayout(
      child: WebViewModulePage(
        url: 'https://web.whatsapp.com',
        title: 'WhatsApp Web',
        icon: Icons.message,
        iconColor: Color(0xFF25D366), // WhatsApp green
      ),
    );
  }
}

/// Google Sheets Module - For inventory management, reports, etc.
class GoogleSheetsModulePage extends StatelessWidget {
  final String? sheetUrl; // Optional specific sheet URL

  const GoogleSheetsModulePage({
    super.key,
    this.sheetUrl,
  });

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      child: WebViewModulePage(
        url: sheetUrl ?? 'https://docs.google.com/spreadsheets/',
        title: 'Google Sheets',
        icon: Icons.table_chart,
        iconColor: Colors.green,
      ),
    );
  }
}

/// Notion Module - For documentation, wikis, project management
class NotionModulePage extends StatelessWidget {
  final String? workspaceUrl;

  const NotionModulePage({
    super.key,
    this.workspaceUrl,
  });

  @override
  Widget build(BuildContext context) {
    return MainLayout(
      child: WebViewModulePage(
        url: workspaceUrl ?? 'https://www.notion.so',
        title: 'Notion',
        icon: Icons.description,
        iconColor: Colors.black,
      ),
    );
  }
}

/// Analytics Dashboard Module - For Google Analytics, Mixpanel, etc.
class AnalyticsDashboardPage extends StatelessWidget {
  final String dashboardUrl;
  final String dashboardName;
  final bool embedded;

  const AnalyticsDashboardPage({
    super.key,
    required this.dashboardUrl,
    this.dashboardName = 'Analytics',
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final body = WebViewModulePage(
      url: dashboardUrl,
      title: dashboardName,
      icon: Icons.analytics,
      iconColor: Colors.orange,
    );

    if (embedded) return body;

    return MainLayout(child: body);
  }
}

/// Generic Web Tool Module - For any web tool
class GenericWebToolPage extends StatelessWidget {
  final String url;
  final String name;
  final IconData icon;
  final Color? iconColor;

  const GenericWebToolPage({
    super.key,
    required this.url,
    required this.name,
    this.icon = Icons.web,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    // En el teléfono no hay barra de pestañas: una página abierta encima de
    // otra pantalla se cierra con «Volver» y deja esa pantalla como estaba.
    final opened = ResponsiveViewport.usesCompactShell(context) &&
        ReturnNavigation.canReturn(context);
    return MainLayout(
      title: opened ? name : null,
      onBackPressed: opened
          ? () => ReturnNavigation.close(context, fallbackRoute: '/dashboard')
          : null,
      child: WebViewModulePage(
        url: url,
        title: name,
        icon: icon,
        iconColor: iconColor,
      ),
    );
  }
}
