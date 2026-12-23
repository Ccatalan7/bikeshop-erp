import '../services/client_data_draft.dart';

DateTime _parseDate(dynamic value) {
  if (value is DateTime) return value;
  if (value is String) {
    return DateTime.tryParse(value) ?? DateTime.now();
  }
  if (value is int) {
    return DateTime.fromMillisecondsSinceEpoch(value);
  }
  if (value is double) {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt());
  }
  return DateTime.now();
}

class Customer {
  static const String listPreviewSelect =
      'id,tenant_id,auth_user_id,name,rut,email,phone,region,image_url,is_active,'
      'created_at,updated_at';

  final String? id;
  final String tenantId;
  final String? authUserId; // Links to auth.users for messaging/portal
  final String name;
  final String rut;
  final String? email;
  final String? phone;
  final String? address;
  final String? region;
  final String? imageUrl;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  Customer({
    this.id,
    required this.tenantId,
    this.authUserId,
    required this.name,
    required this.rut,
    this.email,
    this.phone,
    this.address,
    this.region,
    this.imageUrl,
    this.isActive = true,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory Customer.fromJson(Map<String, dynamic> json) {
    return Customer(
      id: json['id']?.toString(),
      tenantId: json['tenant_id']?.toString() ?? '',
      authUserId: json['auth_user_id']?.toString(),
      name: json['name'] ?? '',
      rut: json['rut'] ?? '',
      email: json['email'] as String?,
      phone: json['phone'] as String?,
      address: json['address'] as String?,
      region: json['region'] as String?,
      imageUrl: json['image_url'] as String?,
      isActive: json['is_active'] as bool? ?? true,
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  /// El cliente recién guardado por `CustomerService.saveClientData`.
  factory Customer.fromRecord(ClientRecord record) => Customer(
        id: record.id,
        tenantId: record.tenantId,
        authUserId: record.authUserId,
        name: record.name,
        rut: record.rut ?? '',
        email: record.email,
        phone: record.phone,
        address: record.address,
        region: record.region,
        isActive: record.isActive,
        createdAt: record.createdAt,
        updatedAt: DateTime.tryParse(record.updatedAtToken),
      );

  Map<String, dynamic> toJson() {
    final json = {
      'tenant_id': tenantId,
      'auth_user_id': authUserId,
      'name': name,
      'rut': rut,
      'email': email,
      'phone': phone,
      'address': address,
      'region': region,
      'image_url': imageUrl,
      'is_active': isActive,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };

    // Only include id if it's not null (for updates)
    if (id != null) {
      json['id'] = id;
    }

    return json;
  }

  Customer copyWith({
    String? id,
    String? tenantId,
    String? authUserId,
    String? name,
    String? rut,
    String? email,
    String? phone,
    String? address,
    String? region,
    String? imageUrl,
    bool? isActive,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Customer(
      id: id ?? this.id,
      tenantId: tenantId ?? this.tenantId,
      authUserId: authUserId ?? this.authUserId,
      name: name ?? this.name,
      rut: rut ?? this.rut,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      address: address ?? this.address,
      region: region ?? this.region,
      imageUrl: imageUrl ?? this.imageUrl,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  String get initials {
    if (name.trim().isEmpty) return '?';

    final words = name.trim().split(' ').where((w) => w.isNotEmpty).toList();
    if (words.length >= 2) {
      return '${words[0][0]}${words[1][0]}'.toUpperCase();
    } else if (words.isNotEmpty && words[0].isNotEmpty) {
      return words[0][0].toUpperCase();
    }
    return '?';
  }
}
