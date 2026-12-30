/// Lo que se pregunta al ingresar una bici: con qué clave se guarda, cómo se dice y
/// qué se puede contestar.
const Map<String, ({String label, Map<String, String> options})>
    kBikeIntakeAnswers = {
  'acquisitionCondition': (
    label: 'Comprada',
    options: {
      'new': 'Nueva',
      'used': 'Usada',
      'rebuilt': 'Rearmada',
      'unknown': 'Desconocido',
    }
  ),
  'declaredMaintenanceHistory': (
    label: 'Historial declarado',
    options: {
      'regular': 'Regular',
      'occasional': 'Ocasional',
      'poor': 'Deficiente',
      'unknown': 'Desconocido',
    }
  ),
  'primaryUse': (
    label: 'Uso principal',
    options: {
      'urban': 'Urbano',
      'commute': 'Traslado',
      'sport': 'Deportivo',
      'trail': 'Trail',
      'downhill': 'Downhill',
      'gravel': 'Gravel',
      'delivery': 'Delivery',
      'mixed': 'Mixto',
      'unknown': 'Desconocido',
    }
  ),
  'usageFrequency': (
    label: 'Frecuencia de uso',
    options: {
      'daily': 'Diario',
      'weekly': 'Semanal',
      'occasional': 'Ocasional',
      'inactive': 'En desuso',
      'unknown': 'Desconocido',
    }
  ),
  'accidentHistory': (
    label: 'Accidentes',
    options: {
      'yes': 'Sí',
      'no': 'No',
      'unknown': 'Desconocido',
    }
  ),
  'storageCondition': (
    label: 'Guardado',
    options: {
      'indoor': 'Interior',
      'covered_outdoor': 'Exterior cubierto',
      'outdoor': 'Exterior',
      'unknown': 'Desconocido',
    }
  ),
  'weatherExposure': (
    label: 'Lluvia y sol',
    options: {
      'low': 'Baja',
      'medium': 'Media',
      'high': 'Alta',
      'unknown': 'Desconocido',
    }
  ),
  'transportMethod': (
    label: 'Transporte',
    options: {
      'none': 'Sin transporte externo',
      'car_rack': 'Portabicicletas auto',
      'truck': 'Camioneta',
      'public_transport': 'Transporte público',
      'mixed': 'Mixto',
      'unknown': 'Desconocido',
    }
  ),
};
