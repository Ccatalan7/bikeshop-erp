import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/job_quote_works.dart';

/// Lee qué tan necesario es cada trabajo de un presupuesto y qué le falta. La
/// regla vive en la base: la misma que usa el asistente para armar los tres
/// presupuestos.
class JobQuoteWorksService {
  JobQuoteWorksService({SupabaseClient? client}) : _client = client;

  static JobQuoteWorksService shared = JobQuoteWorksService();

  final SupabaseClient? _client;

  Future<JobQuoteWorks> load(String jobId) async =>
      JobQuoteWorks.fromMap(await (_client ?? Supabase.instance.client).rpc(
        'job_quote_kinds_v1',
        params: {'p_job_id': jobId, 'p_up_to': null},
      ));
}
