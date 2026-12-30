// HR Module Models for Vinabike ERP
// Includes: Department, Employee, Attendance, MedicalLeave

import 'package:flutter/material.dart';

// ============================================================================
// DEPARTMENT MODEL
// ============================================================================
class Department {
  final String? id;
  final String tenantId; // uuid - MULTI-TENANT ISOLATION
  final String name;
  final String code;
  final String? managerId;
  final String? description;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;

  Department({
    this.id,
    required this.tenantId,
    required this.name,
    required this.code,
    this.managerId,
    this.description,
    this.active = true,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory Department.fromMap(Map<String, dynamic> map) {
    return Department(
      id: map['id'],
      tenantId: map['tenant_id']?.toString() ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      managerId: map['manager_id'],
      description: map['description'],
      active: map['active'] ?? true,
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'])
          : DateTime.now(),
      updatedAt: map['updated_at'] != null
          ? DateTime.parse(map['updated_at'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'tenant_id': tenantId,
      'name': name,
      'code': code,
      if (managerId != null) 'manager_id': managerId,
      if (description != null) 'description': description,
      'active': active,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  Department copyWith({
    String? id,
    String? tenantId,
    String? name,
    String? code,
    String? managerId,
    String? description,
    bool? active,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Department(
      id: id ?? this.id,
      tenantId: tenantId ?? this.tenantId,
      name: name ?? this.name,
      code: code ?? this.code,
      managerId: managerId ?? this.managerId,
      description: description ?? this.description,
      active: active ?? this.active,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

// ============================================================================
// EMPLOYEE MODEL
// ============================================================================
enum EmploymentType { fullTime, partTime, contractor, intern }

/// [storageValue] es lo que guarda la base (`employees_status_check`). El
/// nombre de Dart no sirve para filtrar: con `onLeave` la lista de quienes
/// están con licencia salía siempre vacía.
enum EmployeeStatus {
  active('active'),
  inactive('inactive'),
  onLeave('on_leave'),
  terminated('terminated');

  const EmployeeStatus(this.storageValue);

  final String storageValue;
}

enum PaymentMethod { cash, transfer, check }

/// Tipo de cuenta bancaria de un trabajador.
///
/// **Owner canónico del dominio, y la fuente es el constraint de producción**,
/// no una lista escrita a mano en cada pantalla:
///
/// ```sql
/// employees_bank_account_type_check
///   CHECK (bank_account_type = ANY (ARRAY[
///     'Cuenta Corriente', 'Cuenta Vista', 'Cuenta de Ahorro']))
/// ```
///
/// **Por qué existe este enum enriquecido.** Hasta el 2026-08-01 el enum
/// serializaba `'checking' / 'savings' / 'vista'` —códigos en inglés que el
/// CHECK **rechaza**— y el desplegable del editor rotulaba «Cuenta Ahorro»,
/// que tampoco es uno de los tres valores. O sea: el único camino que escribía
/// este campo no podía escribirlo. Es consistente con lo que muestran los
/// datos: los 7 trabajadores lo tienen en `NULL`.
///
/// **La causa de fondo, para que no se repita:** se derivó el dominio del
/// **tipo de dato** (`information_schema.columns` decía `text`, así que se
/// asumió texto libre) sin mirar **los constraints** de la tabla. Un `text` con
/// `CHECK` es un enum disfrazado. Antes de declarar que una columna admite
/// cualquier valor, se lee `pg_constraint`.
///
/// [decode] acepta lo viejo y lo vivo para no perder lo ya guardado;
/// [storageValue] es lo único que se escribe.
enum BankAccountType {
  checking('Cuenta Corriente'),
  vista('Cuenta Vista'),
  savings('Cuenta de Ahorro');

  const BankAccountType(this.storageValue);

  /// El valor exacto que admite el CHECK. Es también la etiqueta: son frases
  /// del dueño, no códigos, así que traducirlas otra vez sólo agrega una
  /// oportunidad de divergir.
  final String storageValue;

  String get label => storageValue;

  /// El dominio completo, para que una pantalla ofrezca opciones sin
  /// reescribir la lista.
  static List<String> get storageDomain =>
      List<String>.unmodifiable(values.map((value) => value.storageValue));

  /// Acepta los valores vivos y los códigos legacy en inglés.
  ///
  /// También tolera «Cuenta Ahorro» —sin el «de»— porque es lo que el
  /// desplegable del editor mostraba, y alguien pudo copiarlo a mano.
  static BankAccountType? decode(String? raw) {
    final value = raw?.trim();
    if (value == null || value.isEmpty) return null;
    for (final candidate in values) {
      if (candidate.storageValue.toLowerCase() == value.toLowerCase()) {
        return candidate;
      }
    }
    return switch (value.toLowerCase()) {
      'checking' || 'cuenta corriente' || 'corriente' => checking,
      'savings' || 'cuenta ahorro' || 'ahorro' => savings,
      'vista' || 'cuenta vista' => vista,
      _ => null,
    };
  }

  /// Lo único que se manda a la base.
  static String? encode(BankAccountType? type) => type?.storageValue;
}

class Employee {
  final String? id;
  final String tenantId;
  final String? userId;
  final String employeeNumber;
  final String firstName;
  final String lastName;
  final String? email;
  final String? phone;
  final String? rut;
  final DateTime? birthDate;
  final DateTime hireDate;
  final DateTime? terminationDate;
  final String? departmentId;
  final String jobTitle;
  final String? systemRole; // Links to job_roles.system_role
  final EmploymentType employmentType;
  final EmployeeStatus status;
  final String? photoUrl;
  final String? address;
  final String? city;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? notes;
  // Salary & Payment fields
  final double? hourlyRate;
  final PaymentMethod? preferredPaymentMethod; // Legacy
  final String? preferredPaymentMethodId; // New FK
  final String? bankName;
  final String? bankAccountNumber;
  final BankAccountType? bankAccountType;
  final String? salaryAccountId; // Links to accounts table for salary expense
  final DateTime createdAt;
  final DateTime updatedAt;

  // Computed
  String get fullName => '$firstName $lastName';
  String get initials => '${firstName[0]}${lastName[0]}'.toUpperCase();

  Employee({
    this.id,
    required this.tenantId,
    this.userId,
    required this.employeeNumber,
    required this.firstName,
    required this.lastName,
    this.email,
    this.phone,
    this.rut,
    this.birthDate,
    DateTime? hireDate,
    this.terminationDate,
    this.departmentId,
    required this.jobTitle,
    this.systemRole, // Optional: links to standardized role
    this.employmentType = EmploymentType.fullTime,
    this.status = EmployeeStatus.active,
    this.photoUrl,
    this.address,
    this.city,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.notes,
    this.hourlyRate,
    this.preferredPaymentMethod, // Legacy enum
    this.preferredPaymentMethodId, // New FK
    this.bankName,
    this.bankAccountNumber,
    this.bankAccountType,
    this.salaryAccountId,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : hireDate = hireDate ?? DateTime.now(),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory Employee.fromMap(Map<String, dynamic> map) {
    return Employee(
      id: map['id'],
      tenantId: map['tenant_id']?.toString() ?? '',
      userId: map['user_id'],
      employeeNumber: map['employee_number'] ?? '',
      firstName: map['first_name'] ?? '',
      lastName: map['last_name'] ?? '',
      email: map['email'],
      phone: map['phone'],
      rut: map['rut'],
      birthDate:
          map['birth_date'] != null ? DateTime.parse(map['birth_date']) : null,
      hireDate: map['hire_date'] != null
          ? DateTime.parse(map['hire_date'])
          : DateTime.now(),
      terminationDate: map['termination_date'] != null
          ? DateTime.parse(map['termination_date'])
          : null,
      departmentId: map['department_id'],
      jobTitle: map['job_title'] ?? '',
      systemRole: map['system_role'], // NEW: job role link
      employmentType: _employmentTypeFromString(map['employment_type']),
      status: _employeeStatusFromString(map['status']),
      photoUrl: map['photo_url'],
      address: map['address'],
      city: map['city'],
      emergencyContactName: map['emergency_contact_name'],
      emergencyContactPhone: map['emergency_contact_phone'],
      notes: map['notes'],
      hourlyRate: map['hourly_rate']?.toDouble(),
      preferredPaymentMethod:
          _paymentMethodFromString(map['preferred_payment_method']),
      preferredPaymentMethodId: map['preferred_payment_method_id'],
      bankName: map['bank_name'],
      bankAccountNumber: map['bank_account_number'],
      bankAccountType: _bankAccountTypeFromString(map['bank_account_type']),
      salaryAccountId: map['salary_account_id'],
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'])
          : DateTime.now(),
      updatedAt: map['updated_at'] != null
          ? DateTime.parse(map['updated_at'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'tenant_id': tenantId,
      if (userId != null) 'user_id': userId,
      'employee_number': employeeNumber,
      'first_name': firstName,
      'last_name': lastName,
      if (email != null) 'email': email,
      if (phone != null) 'phone': phone,
      if (rut != null) 'rut': rut,
      if (birthDate != null)
        'birth_date': birthDate!.toIso8601String().split('T')[0],
      'hire_date': hireDate.toIso8601String().split('T')[0],
      if (terminationDate != null)
        'termination_date': terminationDate!.toIso8601String().split('T')[0],
      if (departmentId != null) 'department_id': departmentId,
      'job_title': jobTitle,
      if (systemRole != null) 'system_role': systemRole, // NEW: save role link
      'employment_type': _employmentTypeToString(employmentType),
      'status': status.storageValue,
      if (photoUrl != null) 'photo_url': photoUrl,
      if (address != null) 'address': address,
      if (city != null) 'city': city,
      if (emergencyContactName != null)
        'emergency_contact_name': emergencyContactName,
      if (emergencyContactPhone != null)
        'emergency_contact_phone': emergencyContactPhone,
      if (notes != null) 'notes': notes,
      if (hourlyRate != null) 'hourly_rate': hourlyRate,
      if (preferredPaymentMethod != null)
        'preferred_payment_method':
            _paymentMethodToString(preferredPaymentMethod!),
      if (preferredPaymentMethodId != null)
        'preferred_payment_method_id': preferredPaymentMethodId,
      if (bankName != null) 'bank_name': bankName,
      if (bankAccountNumber != null) 'bank_account_number': bankAccountNumber,
      if (bankAccountType != null)
        'bank_account_type': _bankAccountTypeToString(bankAccountType!),
      if (salaryAccountId != null) 'salary_account_id': salaryAccountId,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Las columnas que un formulario puede cambiar, también las vacías.
  Map<String, dynamic> _editableColumns() => {
        for (final column in const [
          'email',
          'phone',
          'rut',
          'birth_date',
          'termination_date',
          'department_id',
          'system_role',
          'photo_url',
          'address',
          'city',
          'emergency_contact_name',
          'emergency_contact_phone',
          'notes',
          'hourly_rate',
          'preferred_payment_method',
          'preferred_payment_method_id',
          'bank_name',
          'bank_account_number',
          'bank_account_type',
          'salary_account_id',
        ])
          column: null,
        ...toMap(),
      }..removeWhere((column, _) => const {
            'id',
            'tenant_id',
            'user_id',
            'created_at',
            'updated_at',
          }.contains(column));

  /// Sólo lo que cambió desde [before]; un dato vaciado viaja como `null`.
  ///
  /// Guardar la ficha entera reescribía la fecha de creación con la de ese
  /// momento y dejaba puesto lo que la persona había borrado (2026-12-25).
  Map<String, dynamic> changesFrom(Employee before) {
    final previous = before._editableColumns();
    return _editableColumns()
      ..removeWhere((column, value) => previous[column] == value);
  }

  static EmploymentType _employmentTypeFromString(String? value) {
    switch (value) {
      case 'part_time':
        return EmploymentType.partTime;
      case 'contractor':
        return EmploymentType.contractor;
      case 'intern':
        return EmploymentType.intern;
      default:
        return EmploymentType.fullTime;
    }
  }

  static String _employmentTypeToString(EmploymentType type) {
    switch (type) {
      case EmploymentType.fullTime:
        return 'full_time';
      case EmploymentType.partTime:
        return 'part_time';
      case EmploymentType.contractor:
        return 'contractor';
      case EmploymentType.intern:
        return 'intern';
    }
  }

  static EmployeeStatus _employeeStatusFromString(String? value) {
    switch (value) {
      case 'inactive':
        return EmployeeStatus.inactive;
      case 'on_leave':
        return EmployeeStatus.onLeave;
      case 'terminated':
        return EmployeeStatus.terminated;
      default:
        return EmployeeStatus.active;
    }
  }

  static PaymentMethod? _paymentMethodFromString(String? value) {
    switch (value) {
      case 'cash':
        return PaymentMethod.cash;
      case 'transfer':
        return PaymentMethod.transfer;
      case 'check':
        return PaymentMethod.check;
      default:
        return null;
    }
  }

  static String _paymentMethodToString(PaymentMethod method) {
    switch (method) {
      case PaymentMethod.cash:
        return 'cash';
      case PaymentMethod.transfer:
        return 'transfer';
      case PaymentMethod.check:
        return 'check';
    }
  }

  // El dominio lo publica `BankAccountType`, que lo toma del constraint de
  // producción. Estas dos envolturas quedan sólo para no tocar los llamadores.
  static BankAccountType? _bankAccountTypeFromString(String? value) =>
      BankAccountType.decode(value);

  static String _bankAccountTypeToString(BankAccountType type) =>
      type.storageValue;

  Employee copyWith({
    String? id,
    String? tenantId,
    String? userId,
    String? employeeNumber,
    String? firstName,
    String? lastName,
    String? email,
    String? phone,
    String? rut,
    DateTime? birthDate,
    DateTime? hireDate,
    DateTime? terminationDate,
    String? departmentId,
    String? jobTitle,
    EmploymentType? employmentType,
    EmployeeStatus? status,
    String? photoUrl,
    String? address,
    String? city,
    String? emergencyContactName,
    String? emergencyContactPhone,
    String? notes,
    double? hourlyRate,
    PaymentMethod? preferredPaymentMethod,
    String? preferredPaymentMethodId,
    String? bankName,
    String? bankAccountNumber,
    BankAccountType? bankAccountType,
    String? salaryAccountId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Employee(
      id: id ?? this.id,
      tenantId: tenantId ?? this.tenantId,
      userId: userId ?? this.userId,
      employeeNumber: employeeNumber ?? this.employeeNumber,
      firstName: firstName ?? this.firstName,
      lastName: lastName ?? this.lastName,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      rut: rut ?? this.rut,
      birthDate: birthDate ?? this.birthDate,
      hireDate: hireDate ?? this.hireDate,
      terminationDate: terminationDate ?? this.terminationDate,
      departmentId: departmentId ?? this.departmentId,
      jobTitle: jobTitle ?? this.jobTitle,
      employmentType: employmentType ?? this.employmentType,
      status: status ?? this.status,
      photoUrl: photoUrl ?? this.photoUrl,
      address: address ?? this.address,
      city: city ?? this.city,
      emergencyContactName: emergencyContactName ?? this.emergencyContactName,
      emergencyContactPhone:
          emergencyContactPhone ?? this.emergencyContactPhone,
      notes: notes ?? this.notes,
      hourlyRate: hourlyRate ?? this.hourlyRate,
      preferredPaymentMethod:
          preferredPaymentMethod ?? this.preferredPaymentMethod,
      preferredPaymentMethodId:
          preferredPaymentMethodId ?? this.preferredPaymentMethodId,
      bankName: bankName ?? this.bankName,
      bankAccountNumber: bankAccountNumber ?? this.bankAccountNumber,
      bankAccountType: bankAccountType ?? this.bankAccountType,
      salaryAccountId: salaryAccountId ?? this.salaryAccountId,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

// ============================================================================
// EMPLOYEE HOURS SUMMARY MODEL (for salary/hours statistics)
// ============================================================================
/// Lo que muestra «Horas trabajadas» de una persona.
///
/// Hasta el 2026-12-25 traía además puntualidad, llegadas tarde y salidas
/// tempranas contra un horario fijo de 9:00 a 18:00: con el local abriendo a
/// las 10:30, las 597 marcas del taller salían atrasadas. Tampoco hay horas
/// extra: cada hora se paga a la tarifa (dueño, 2026-09-10).
class EmployeeHoursSummary {
  final int totalDaysWorked;
  final double totalHours;
  final double averageHoursPerDay;

  const EmployeeHoursSummary({
    required this.totalDaysWorked,
    required this.totalHours,
    required this.averageHoursPerDay,
  });

  factory EmployeeHoursSummary.fromMap(Map<String, dynamic> map) {
    return EmployeeHoursSummary(
      totalDaysWorked: map['total_days_worked'] ?? 0,
      totalHours: (map['total_hours'] ?? 0).toDouble(),
      averageHoursPerDay: (map['average_hours_per_day'] ?? 0).toDouble(),
    );
  }

  double estimatedEarnings(double hourlyRate) => hourlyRate * totalHours;
}

// ============================================================================
// ATTENDANCE MODEL
// ============================================================================
enum AttendanceStatus {
  ongoing,
  completed,
  approved,
  rejected,

  /// Se olvidó marcar la salida y nadie ha puesto la hora: no suma horas ni es
  /// alguien adentro. Con su salida queda completa (`20261231350000`).
  review,
}

class Attendance {
  final String? id;
  final String tenantId; // uuid - MULTI-TENANT ISOLATION
  final String employeeId;
  final DateTime checkIn;
  final DateTime? checkOut;
  final double? workedHours;
  final double? overtimeHours;
  final int breakMinutes;
  final String? locationCheckIn;
  final String? locationCheckOut;
  final String? notes;
  final AttendanceStatus status;
  final String? approvedBy;
  final DateTime? approvedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  // Computed
  bool get isOngoing => status == AttendanceStatus.ongoing && checkOut == null;
  Duration get currentDuration => checkOut != null
      ? checkOut!.difference(checkIn)
      : DateTime.now().difference(checkIn);

  Attendance({
    this.id,
    required this.tenantId,
    required this.employeeId,
    required this.checkIn,
    this.checkOut,
    this.workedHours,
    this.overtimeHours,
    this.breakMinutes = 0,
    this.locationCheckIn,
    this.locationCheckOut,
    this.notes,
    this.status = AttendanceStatus.ongoing,
    this.approvedBy,
    this.approvedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory Attendance.fromMap(Map<String, dynamic> map) {
    return Attendance(
      id: map['id'],
      tenantId: map['tenant_id']?.toString() ?? '',
      employeeId: map['employee_id'] ?? '',
      checkIn: DateTime.parse(map['check_in']).toLocal(),
      checkOut: map['check_out'] != null
          ? DateTime.parse(map['check_out']).toLocal()
          : null,
      workedHours: map['worked_hours']?.toDouble(),
      overtimeHours: map['overtime_hours']?.toDouble(),
      breakMinutes: map['break_minutes'] ?? 0,
      locationCheckIn: map['location_check_in'],
      locationCheckOut: map['location_check_out'],
      notes: map['notes'],
      status: _statusFromString(map['status']),
      approvedBy: map['approved_by'],
      approvedAt: map['approved_at'] != null
          ? DateTime.parse(map['approved_at']).toLocal()
          : null,
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at']).toLocal()
          : DateTime.now(),
      updatedAt: map['updated_at'] != null
          ? DateTime.parse(map['updated_at']).toLocal()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'tenant_id': tenantId,
      'employee_id': employeeId,
      'check_in': checkIn.toUtc().toIso8601String(),
      if (checkOut != null) 'check_out': checkOut!.toUtc().toIso8601String(),
      if (workedHours != null) 'worked_hours': workedHours,
      if (overtimeHours != null) 'overtime_hours': overtimeHours,
      'break_minutes': breakMinutes,
      if (locationCheckIn != null) 'location_check_in': locationCheckIn,
      if (locationCheckOut != null) 'location_check_out': locationCheckOut,
      if (notes != null) 'notes': notes,
      'status': _statusToString(status),
      if (approvedBy != null) 'approved_by': approvedBy,
      if (approvedAt != null)
        'approved_at': approvedAt!.toUtc().toIso8601String(),
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  static AttendanceStatus _statusFromString(String? value) {
    switch (value) {
      case 'completed':
        return AttendanceStatus.completed;
      case 'approved':
        return AttendanceStatus.approved;
      case 'rejected':
        return AttendanceStatus.rejected;
      case 'review':
        return AttendanceStatus.review;
      default:
        return AttendanceStatus.ongoing;
    }
  }

  static String _statusToString(AttendanceStatus status) {
    switch (status) {
      case AttendanceStatus.ongoing:
        return 'ongoing';
      case AttendanceStatus.completed:
        return 'completed';
      case AttendanceStatus.approved:
        return 'approved';
      case AttendanceStatus.rejected:
        return 'rejected';
      case AttendanceStatus.review:
        return 'review';
    }
  }

  Attendance copyWith({
    String? id,
    String? tenantId,
    String? employeeId,
    DateTime? checkIn,
    DateTime? checkOut,
    double? workedHours,
    double? overtimeHours,
    int? breakMinutes,
    String? locationCheckIn,
    String? locationCheckOut,
    String? notes,
    AttendanceStatus? status,
    String? approvedBy,
    DateTime? approvedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Attendance(
      id: id ?? this.id,
      tenantId: tenantId ?? this.tenantId,
      employeeId: employeeId ?? this.employeeId,
      checkIn: checkIn ?? this.checkIn,
      checkOut: checkOut ?? this.checkOut,
      workedHours: workedHours ?? this.workedHours,
      overtimeHours: overtimeHours ?? this.overtimeHours,
      breakMinutes: breakMinutes ?? this.breakMinutes,
      locationCheckIn: locationCheckIn ?? this.locationCheckIn,
      locationCheckOut: locationCheckOut ?? this.locationCheckOut,
      notes: notes ?? this.notes,
      status: status ?? this.status,
      approvedBy: approvedBy ?? this.approvedBy,
      approvedAt: approvedAt ?? this.approvedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

/// Tenant-scoped attendance row used by the daily operational briefing.
///
/// Open markings remain the only source of truth for current presence. Closed
/// rows are real attendance evidence from the current Chilean business day;
/// planned and default shifts are intentionally excluded.
class DailyAttendanceBriefingEntry {
  const DailyAttendanceBriefingEntry({
    required this.attendance,
    required this.employee,
  });

  final Attendance attendance;
  final Employee employee;
}

// ============================================================================
// MEDICAL LEAVE MODEL (LICENCIA MÉDICA)
// ============================================================================
enum LeaveType {
  enfermedadComun,
  accidenteTrabajo,
  enfermedadProfesional,
  maternal,
  paternal,
  prePostNatal
}

enum LeaveStatus { pending, approved, rejected, paid }

class MedicalLeave {
  final String? id;
  final String tenantId;
  final String employeeId;
  final LeaveType leaveType;
  final DateTime startDate;
  final DateTime endDate;
  final int daysCount;
  final String? certificateNumber;
  final String? doctorName;
  final String? doctorRut;
  final String? issuingInstitution;
  final LeaveStatus status;
  final double? dailySubsidyAmount;
  final double? totalSubsidyAmount;
  final String? paidBy;
  final DateTime? paidAt;
  final String? certificateUrl;
  final String? approvalUrl;
  final String? diagnosis;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  MedicalLeave({
    this.id,
    required this.tenantId,
    required this.employeeId,
    required this.leaveType,
    required this.startDate,
    required this.endDate,
    int? daysCount,
    this.certificateNumber,
    this.doctorName,
    this.doctorRut,
    this.issuingInstitution,
    this.status = LeaveStatus.pending,
    this.dailySubsidyAmount,
    this.totalSubsidyAmount,
    this.paidBy,
    this.paidAt,
    this.certificateUrl,
    this.approvalUrl,
    this.diagnosis,
    this.notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : daysCount = daysCount ?? endDate.difference(startDate).inDays + 1,
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  factory MedicalLeave.fromMap(Map<String, dynamic> map) {
    return MedicalLeave(
      id: map['id'],
      tenantId: map['tenant_id']?.toString() ?? '',
      employeeId: map['employee_id']?.toString() ?? '',
      leaveType: _leaveTypeFromString(map['leave_type']),
      startDate: DateTime.parse(map['start_date']),
      endDate: DateTime.parse(map['end_date']),
      daysCount: map['days_count'],
      certificateNumber: map['certificate_number'],
      doctorName: map['doctor_name'],
      doctorRut: map['doctor_rut'],
      issuingInstitution: map['issuing_institution'],
      status: _leaveStatusFromString(map['status']),
      dailySubsidyAmount: map['daily_subsidy_amount']?.toDouble(),
      totalSubsidyAmount: map['total_subsidy_amount']?.toDouble(),
      paidBy: map['paid_by'],
      paidAt: map['paid_at'] != null ? DateTime.parse(map['paid_at']) : null,
      certificateUrl: map['certificate_url'],
      approvalUrl: map['approval_url'],
      diagnosis: map['diagnosis'],
      notes: map['notes'],
      createdAt: map['created_at'] != null
          ? DateTime.parse(map['created_at'])
          : DateTime.now(),
      updatedAt: map['updated_at'] != null
          ? DateTime.parse(map['updated_at'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'tenant_id': tenantId,
      'employee_id': employeeId,
      'leave_type': _leaveTypeToString(leaveType),
      'start_date': startDate.toIso8601String().split('T')[0],
      'end_date': endDate.toIso8601String().split('T')[0],
      if (certificateNumber != null) 'certificate_number': certificateNumber,
      if (doctorName != null) 'doctor_name': doctorName,
      if (doctorRut != null) 'doctor_rut': doctorRut,
      if (issuingInstitution != null) 'issuing_institution': issuingInstitution,
      'status': _leaveStatusToString(status),
      if (dailySubsidyAmount != null)
        'daily_subsidy_amount': dailySubsidyAmount,
      if (totalSubsidyAmount != null)
        'total_subsidy_amount': totalSubsidyAmount,
      if (paidBy != null) 'paid_by': paidBy,
      if (paidAt != null) 'paid_at': paidAt!.toUtc().toIso8601String(),
      if (certificateUrl != null) 'certificate_url': certificateUrl,
      if (approvalUrl != null) 'approval_url': approvalUrl,
      if (diagnosis != null) 'diagnosis': diagnosis,
      if (notes != null) 'notes': notes,
    };
  }

  static LeaveType _leaveTypeFromString(String? value) {
    switch (value) {
      case 'enfermedad_comun':
        return LeaveType.enfermedadComun;
      case 'accidente_trabajo':
        return LeaveType.accidenteTrabajo;
      case 'enfermedad_profesional':
        return LeaveType.enfermedadProfesional;
      case 'maternal':
        return LeaveType.maternal;
      case 'paternal':
        return LeaveType.paternal;
      case 'pre_post_natal':
        return LeaveType.prePostNatal;
      default:
        return LeaveType.enfermedadComun;
    }
  }

  static String _leaveTypeToString(LeaveType type) {
    switch (type) {
      case LeaveType.enfermedadComun:
        return 'enfermedad_comun';
      case LeaveType.accidenteTrabajo:
        return 'accidente_trabajo';
      case LeaveType.enfermedadProfesional:
        return 'enfermedad_profesional';
      case LeaveType.maternal:
        return 'maternal';
      case LeaveType.paternal:
        return 'paternal';
      case LeaveType.prePostNatal:
        return 'pre_post_natal';
    }
  }

  static LeaveStatus _leaveStatusFromString(String? value) {
    switch (value) {
      case 'pending':
        return LeaveStatus.pending;
      case 'approved':
        return LeaveStatus.approved;
      case 'rejected':
        return LeaveStatus.rejected;
      case 'paid':
        return LeaveStatus.paid;
      default:
        return LeaveStatus.pending;
    }
  }

  static String _leaveStatusToString(LeaveStatus status) {
    switch (status) {
      case LeaveStatus.pending:
        return 'pending';
      case LeaveStatus.approved:
        return 'approved';
      case LeaveStatus.rejected:
        return 'rejected';
      case LeaveStatus.paid:
        return 'paid';
    }
  }

  String get leaveTypeLabel {
    switch (leaveType) {
      case LeaveType.enfermedadComun:
        return 'Enfermedad Común';
      case LeaveType.accidenteTrabajo:
        return 'Accidente de Trabajo';
      case LeaveType.enfermedadProfesional:
        return 'Enfermedad Profesional';
      case LeaveType.maternal:
        return 'Maternal';
      case LeaveType.paternal:
        return 'Paternal';
      case LeaveType.prePostNatal:
        return 'Pre/Post Natal';
    }
  }

  String get statusLabel {
    switch (status) {
      case LeaveStatus.pending:
        return 'Pendiente';
      case LeaveStatus.approved:
        return 'Aprobada';
      case LeaveStatus.rejected:
        return 'Rechazada';
      case LeaveStatus.paid:
        return 'Pagada';
    }
  }

  Color get statusColor {
    switch (status) {
      case LeaveStatus.pending:
        return Colors.orange;
      case LeaveStatus.approved:
        return Colors.green;
      case LeaveStatus.rejected:
        return Colors.red;
      case LeaveStatus.paid:
        return Colors.blue;
    }
  }
}
