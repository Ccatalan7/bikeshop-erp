import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/website/services/website_service.dart';
import 'package:vinabike_erp/shared/services/tenant_service.dart';

const websiteAdminTenantId = '7e300917-0000-4000-8000-0000000000f2';

/// A Supabase that answers nothing to everything.
SupabaseClient offlineSupabase() => SupabaseClient(
      'https://example.supabase.co',
      'test-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient(
        (request) async => http.Response(
          jsonEncode([]),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        ),
      ),
    );

/// The signed-in person's shop.
class FakeWebsiteTenants extends TenantService {
  FakeWebsiteTenants()
      : super.testing(
          currentUserId: () => 'user-a',
          profileLookup: (_) async => const [
            {
              'tenant_id': websiteAdminTenantId,
              'role': 'admin',
              'permissions': null,
            },
          ],
        );

  @override
  Future<Map<String, dynamic>?> getCurrentTenant() async => {
        'id': websiteAdminTenantId,
        'shop_name': 'Taller',
        'subdomain': 'taller',
        'owner_email': 'persona@taller.test',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      };
}

/// The site's service, which reaches nowhere.
class OfflineWebsiteService extends WebsiteService {
  OfflineWebsiteService(TenantService tenants)
      : super(
          supabase: offlineSupabase(),
          tenantService: tenants,
          httpClient: MockClient(
            (request) async => throw StateError('no edge calls'),
          ),
        );
}
