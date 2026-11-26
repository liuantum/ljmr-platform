BEGIN;

-- 1. Make email optional in accounts table
ALTER TABLE accounts ALTER COLUMN email DROP NOT NULL;

-- 2. Add color column to vehicles if not present
ALTER TABLE vehicles
  ADD COLUMN IF NOT EXISTS color TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS body_type_desc TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS maker_desc TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS maker_model TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS vehicle_type TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS cylinder_count INTEGER,
  ADD COLUMN IF NOT EXISTS wheelbase NUMERIC(12,2),
  ADD COLUMN IF NOT EXISTS unladen_weight NUMERIC(12,2),
  ADD COLUMN IF NOT EXISTS manufacturer_month_year TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS seat_capacity INTEGER,
  ADD COLUMN IF NOT EXISTS sale_amount NUMERIC(14,2),
  ADD COLUMN IF NOT EXISTS present_address TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS permanent_address TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS tax_valid_until_text TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS purchase_date DATE,
  ADD COLUMN IF NOT EXISTS insurance_company TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS insurance_policy_no TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS financer TEXT NOT NULL DEFAULT '';

-- 3. Update field map for vehicledetailsbynumber to map all 27 PeriOne RC fields
UPDATE perione_api_configs
SET field_map = '{
  "vehicle_number": "rcRegnNo",
  "insurance_policy_no": "rcInsurancePolicyNo",
  "financer": "rcFinancer",
  "hypothecated": "rcFinancer",
  "vehicle_status": "rcStatus",
  "unladen_weight": "rcUnldWt",
  "manufacturer_month_year": "rcManuMonthYr",
  "seat_capacity": "rcSeatCap",
  "insurance_valid_until": "rcInsuranceUpto",
  "insurance_company": "rcInsuranceComp",
  "sale_amount": "rcSaleAmt",
  "present_address": "rcPresentAddress",
  "body_type_desc": "rcBodyTypeDesc",
  "tax_valid_until": "rcTaxUpto",
  "tax_valid_until_text": "rcTaxUpto",
  "purchase_date": "rcPurchaseDt",
  "fuel_type": "rcFuelDesc",
  "registering_authority": "rcRegisteredAt",
  "permanent_address": "rcPermanentAddress",
  "pucc_valid_until": "rcPuccUpto",
  "maker_desc": "rcMakerDesc",
  "registration_date": "rcRegnDt",
  "color": "rcColor",
  "maker_model": "rcMakerModel",
  "vehicle_class": "rcVhClassDesc",
  "vehicle_type": "rcVhType",
  "fitness_valid_until": "rcFitUpto",
  "cylinder_count": "rcNoCyl",
  "wheelbase": "rcWheelbase"
}'::jsonb
WHERE api_key = 'vehicledetailsbynumber';

-- 4. Also update vehicledetailsbychasisnumber with the same comprehensive field map
UPDATE perione_api_configs
SET field_map = '{
  "vehicle_number": "rcRegnNo",
  "insurance_policy_no": "rcInsurancePolicyNo",
  "financer": "rcFinancer",
  "hypothecated": "rcFinancer",
  "vehicle_status": "rcStatus",
  "unladen_weight": "rcUnldWt",
  "manufacturer_month_year": "rcManuMonthYr",
  "seat_capacity": "rcSeatCap",
  "insurance_valid_until": "rcInsuranceUpto",
  "insurance_company": "rcInsuranceComp",
  "sale_amount": "rcSaleAmt",
  "present_address": "rcPresentAddress",
  "body_type_desc": "rcBodyTypeDesc",
  "tax_valid_until": "rcTaxUpto",
  "tax_valid_until_text": "rcTaxUpto",
  "purchase_date": "rcPurchaseDt",
  "fuel_type": "rcFuelDesc",
  "registering_authority": "rcRegisteredAt",
  "permanent_address": "rcPermanentAddress",
  "pucc_valid_until": "rcPuccUpto",
  "maker_desc": "rcMakerDesc",
  "registration_date": "rcRegnDt",
  "color": "rcColor",
  "maker_model": "rcMakerModel",
  "vehicle_class": "rcVhClassDesc",
  "vehicle_type": "rcVhType",
  "fitness_valid_until": "rcFitUpto",
  "cylinder_count": "rcNoCyl",
  "wheelbase": "rcWheelbase"
}'::jsonb
WHERE api_key = 'vehicledetailsbychasisnumber';

COMMIT;

