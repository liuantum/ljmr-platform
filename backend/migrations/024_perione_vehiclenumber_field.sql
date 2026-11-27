-- PeriOne's VAHAN lookups take the registration number as "vehiclenumber"
-- (PeriOne replies "vehiclenumber:is mandatory field." to anything else).
UPDATE perione_api_configs SET param_name = 'vehiclenumber'
 WHERE api_key IN ('vehicledetailsbynumber', 'echallan') AND param_name IN ('vehicle_number', '');
UPDATE integration_configs SET param_name = 'vehiclenumber'
 WHERE service_key = 'vehicle_by_number' AND param_name IN ('vehicle_number', '');
UPDATE integration_configs SET challan_param_name = 'vehiclenumber'
 WHERE service_key = 'vehicle_by_number' AND challan_param_name IN ('vehicle_number', '');
