import '../core/api.dart';

/// Fetches registration details from PeriOne Vahan (configured by the admin in Settings > Integrations).
Future<Json> lookupVehicle(String plate) async {
  final String number = plate.trim().toUpperCase().replaceAll(RegExp(r'\s+'), '');
  if (!RegExp(r'^[A-Z0-9-]{4,20}$').hasMatch(number)) throw ApiException('Enter a valid vehicle registration number first.', 400);
  final dynamic data = await ApiClient.instance.post('/api/integrations/vehicle-lookup', <String, dynamic>{'vehicle_number': number});
  final Json vehicle = asMap(asMap(data)['vehicle']);
  // Never report success for an empty answer: the form would stay blank while saying it was filled in.
  if ('${vehicle['vehicle_number'] ?? ''}'.trim().isEmpty) throw ApiException('Vahan returned no RC details for $number. Fill in the details by hand.', 404);
  return vehicle;
}
