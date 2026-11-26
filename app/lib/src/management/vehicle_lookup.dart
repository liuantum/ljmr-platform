import '../core/api.dart';

/// Fetches registration details from PeriOne Vahan (configured by the admin in Settings > Integrations).
Future<Json> lookupVehicle(String plate) async {
  final String number = plate.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  if (!RegExp(r'^[A-Z0-9-]{4,20}$').hasMatch(number)) throw ApiException('Enter a valid vehicle registration number first.', 400);
  final dynamic data = await ApiClient.instance.post('/api/integrations/vehicle-lookup', <String, dynamic>{'vehicle_number': number});
  return asMap(asMap(data)['vehicle']);
}
