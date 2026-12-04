/// Where the project's database lives. Edge functions run wherever the
/// caller is nearest unless the invocation pins them; from Chile that put
/// `whatsapp-send` on a far edge and cost ~650 ms per database hop — eight
/// hops per message. Pinning the function next to the database turns each
/// hop into tens of milliseconds. The value matches the pooler host in
/// `scripts/db/lib.sh` (`aws-1-sa-east-1`).
///
/// Since 2026-12-04 the ERP's HTTP client pins **every** function it calls
/// (`pinFunctionsRegion` in `network/resilient_http_client.dart`), as a
/// parameter of the address: twelve call sites sent the header below and
/// thirty-eight did not, the mail ones among them (1.5 to 2 seconds a call
/// from a device far from the region). A new invocation needs nothing. The
/// header stays for the calls that already send it; it cannot be made
/// general, because most functions do not accept `x-region` from a browser.
const String kSupabaseFunctionsRegion = 'sa-east-1';

const Map<String, String> kSupabaseFunctionsRegionHeaders = {
  'x-region': kSupabaseFunctionsRegion,
};

/// The parameter of the address with which Supabase picks the region a
/// function runs in. Unlike the header, a browser sends it to any function.
const String kSupabaseFunctionsRegionParameter = 'forceFunctionRegion';
