-- PeriOne VAHAN endpoints are /vahan/<name> on https://api.perione.in. The first seed used other names,
-- so the per-lookup paths are corrected here (only where they still hold the old default).
UPDATE perione_api_configs SET endpoint_path = 'vahan/vehicleno', display_name = 'Vehicle details by number'
 WHERE api_key = 'vehicledetailsbynumber' AND endpoint_path IN ('vehicledetailsbynumber', '');
UPDATE perione_api_configs SET endpoint_path = 'vahan/chassisno', display_name = 'Vehicle details by chassis number'
 WHERE api_key = 'vehicledetailsbychasisnumber' AND endpoint_path IN ('vehicledetailsbychasisnumber', '');
UPDATE perione_api_configs SET endpoint_path = 'vahan/getGST' WHERE api_key = 'getgst' AND endpoint_path IN ('vahan/getgst', '');
UPDATE perione_api_configs SET endpoint_path = 'vahan/vehno' WHERE api_key = 'fastagByVehicle' AND endpoint_path IN ('Fastag/vehno', '');
UPDATE perione_api_configs SET endpoint_path = 'vahan/tag' WHERE api_key = 'fastagByVehicleOrTag' AND endpoint_path IN ('Fastag/VehORtagid', '');
UPDATE perione_api_configs SET endpoint_path = 'vahan/toll' WHERE api_key = 'tollDetails' AND endpoint_path IN ('toll-details', '');

-- The older single "PeriOne Vahan" form kept its own switches and field names; carry them over so both agree.
UPDATE perione_api_configs p SET
  enabled = p.enabled OR i.enabled,
  param_name = COALESCE(NULLIF(i.param_name, ''), p.param_name)
FROM integration_configs i
WHERE i.service_key = 'vehicle_by_number' AND p.api_key = 'vehicledetailsbynumber';
UPDATE perione_api_configs p SET
  enabled = p.enabled OR i.challan_enabled,
  param_name = COALESCE(NULLIF(i.challan_param_name, ''), p.param_name)
FROM integration_configs i
WHERE i.service_key = 'vehicle_by_number' AND p.api_key = 'echallan';
UPDATE integration_configs SET endpoint_path = 'vahan/vehicleno'
 WHERE service_key = 'vehicle_by_number' AND endpoint_path IN ('/vahan/vehicleno', '');
