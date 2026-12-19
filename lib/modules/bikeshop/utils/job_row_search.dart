import 'package:vinabike_erp/shared/utils/row_search.dart';

import '../../crm/models/crm_models.dart';
import '../models/bikeshop_models.dart';

/// La tabla y las tarjetas buscan en los datos ya cargados de cada trabajo.
/// La bici principal también puede estar entre los vínculos del trabajo.
extension JobRowSearch on RowSearch {
  bool matchesJob(
    MechanicJob job, {
    Customer? customer,
    Map<String, Bike> bikes = const {},
    List<MechanicJobBike>? links,
    List<MechanicJobItem>? items,
  }) {
    final primary = bikes[job.bikeId];
    return matches([
      job.jobNumber,
      job.clientRequest,
      job.subjectNotes,
      job.diagnosis,
      customer?.name,
      customer?.phone,
      customer?.rut,
      customer?.email,
      primary?.displayName,
      for (final link in links ?? const <MechanicJobBike>[]) ...[
        if (primary == null || link.bikeId != job.bikeId)
          (bikes[link.bikeId] ?? link.bike)?.displayName,
        link.workRequested,
      ],
      for (final item in items ?? const <MechanicJobItem>[]) item.productName,
    ]);
  }
}
