BEGIN;
DELETE FROM integration_configs WHERE service_key NOT IN ('vehicle_by_number','payment_gateway');
UPDATE integration_configs SET display_name='PeriOne Vahan' WHERE service_key='vehicle_by_number';
UPDATE integration_configs SET display_name='Payment Gateway' WHERE service_key='payment_gateway';
COMMIT;
