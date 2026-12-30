import 'package:flutter/material.dart';

import '../widgets/module_start_page.dart' show ModuleStartTone;

/// Una página de Configuración.
class SettingsDestination {
  const SettingsDestination({
    required this.title,
    required this.description,
    required this.icon,
    required this.route,
    this.phoneTitle,
    this.managersOnly = false,
    this.destructive = false,
  });

  final String title;
  final String description;
  final IconData icon;
  final String route;

  /// Su título visto desde un celular, cuando ahí se llama distinto.
  final String? phoneTitle;

  /// Sólo para quien administra usuarios.
  final bool managersOnly;
  final bool destructive;

  String titleOn({required bool phone}) => phone ? phoneTitle ?? title : title;
}

class SettingsSection {
  const SettingsSection({
    required this.title,
    required this.description,
    required this.icon,
    required this.tone,
    required this.pages,
  });

  final String title;
  final String description;
  final IconData icon;
  final ModuleStartTone tone;
  final List<SettingsDestination> pages;
}

/// Configuración, entera y en orden. La leen su pantalla, el buscador y el
/// asistente: una página nueva se agrega acá y los tres la conocen. Hasta el
/// 2026-12-25 vivía dentro de la pantalla, y escribir «horario» en el buscador
/// no encontraba nada.
const List<SettingsSection> kSettingsSections = <SettingsSection>[
  SettingsSection(
    title: 'Empresa y acceso',
    description: 'Datos, horario, usuarios y apariencia',
    icon: Icons.apartment_rounded,
    tone: ModuleStartTone.a,
    pages: <SettingsDestination>[
      SettingsDestination(
        title: 'Datos de la empresa',
        description: 'Razón social, RUT, giro, contacto y dirección',
        icon: Icons.badge_outlined,
        route: '/settings/company',
      ),
      SettingsDestination(
        title: 'Horario de atención',
        description: 'Semana, días cerrados y dónde se muestra',
        icon: Icons.schedule_rounded,
        route: '/settings/business-hours',
      ),
      SettingsDestination(
        title: 'Usuarios y roles',
        description: 'Invitaciones, permisos y estado de acceso',
        icon: Icons.group_outlined,
        route: '/settings/users',
        managersOnly: true,
      ),
      SettingsDestination(
        title: 'Apariencia',
        description: 'Tema, logo e ícono de inicio',
        icon: Icons.contrast_rounded,
        route: '/settings/appearance',
      ),
    ],
  ),
  SettingsSection(
    title: 'Canales y avisos',
    description: 'WhatsApp, Meta y notificaciones',
    icon: Icons.chat_bubble_outline_rounded,
    tone: ModuleStartTone.d,
    pages: <SettingsDestination>[
      SettingsDestination(
        title: 'WhatsApp',
        description: 'Canales, plantilla inicial y costos de Meta',
        icon: Icons.forum_outlined,
        route: '/settings/whatsapp',
      ),
      SettingsDestination(
        title: 'Instagram y Messenger',
        description: 'Conexión, permisos y estado de los canales',
        icon: Icons.camera_alt_outlined,
        route: '/settings/meta',
      ),
      SettingsDestination(
        title: 'Notificaciones',
        description: 'Preferencias del dispositivo y pruebas',
        icon: Icons.notifications_none_rounded,
        route: '/settings/notifications',
      ),
    ],
  ),
  SettingsSection(
    title: 'Operación y dispositivos',
    description: 'Computador, celulares, lectores e impresora',
    icon: Icons.qr_code_scanner_rounded,
    tone: ModuleStartTone.c,
    pages: <SettingsDestination>[
      SettingsDestination(
        title: 'Computador del taller',
        description: 'Cada persona con su cuenta y su teléfono',
        icon: Icons.desktop_mac_outlined,
        route: '/settings/shop-computer',
        managersOnly: true,
      ),
      SettingsDestination(
        title: 'Celulares vinculados',
        phoneTitle: 'Computadores vinculados',
        description: 'Fotos y diagnósticos en el celular',
        icon: Icons.phonelink_ring_rounded,
        route: '/settings/phones',
      ),
      SettingsDestination(
        title: 'Lector USB o teclado',
        description: 'Captura de códigos desde un lector tipo teclado',
        icon: Icons.keyboard_outlined,
        route: '/settings/keyboard-scanner',
      ),
      SettingsDestination(
        title: 'Lector Bluetooth',
        description: 'Conexión de un lector inalámbrico compatible',
        icon: Icons.bluetooth_rounded,
        route: '/settings/bluetooth-scanner',
      ),
      SettingsDestination(
        title: 'Escáner móvil',
        description: 'Usa un celular como lector remoto',
        icon: Icons.phone_android_rounded,
        route: '/settings/remote-scanner',
      ),
      SettingsDestination(
        title: 'Impresora de etiquetas',
        description: 'NIIMBOT y ajustes de impresión térmica',
        icon: Icons.print_outlined,
        route: '/settings/label-printer',
      ),
    ],
  ),
  SettingsSection(
    title: 'Finanzas',
    description: 'Pagos, terminales y cuentas',
    icon: Icons.account_balance_wallet_outlined,
    tone: ModuleStartTone.b,
    pages: <SettingsDestination>[
      SettingsDestination(
        title: 'Métodos de pago',
        description: 'Efectivo, transferencias, tarjetas y cuentas',
        icon: Icons.payments_outlined,
        route: '/settings/payment-methods',
      ),
      SettingsDestination(
        title: 'Terminales y abonos',
        description: 'Débito, crédito, comisiones y plazos por terminal',
        icon: Icons.point_of_sale_rounded,
        route: '/settings/payment-terminals',
      ),
      SettingsDestination(
        title: 'Plan de cuentas',
        description: 'Cuentas contables que usan ventas y pagos',
        icon: Icons.menu_book_outlined,
        route: '/accounting/accounts',
      ),
    ],
  ),
  SettingsSection(
    title: 'Sistema y datos',
    description: 'Respaldo y reinicio',
    icon: Icons.storage_rounded,
    tone: ModuleStartTone.danger,
    pages: <SettingsDestination>[
      SettingsDestination(
        title: 'Respaldo y restauración',
        description: 'Copias, agenda y recuperación',
        icon: Icons.cloud_upload_outlined,
        route: '/settings/backup',
      ),
      SettingsDestination(
        title: 'Reinicio de datos',
        description: 'Eliminación controlada por módulo',
        icon: Icons.restart_alt_rounded,
        route: '/settings/factory-reset',
        destructive: true,
      ),
    ],
  ),
];
