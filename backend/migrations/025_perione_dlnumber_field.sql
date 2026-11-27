-- PeriOne's driving licence lookup takes the licence as "dlnumber" (and "dob" as YYYY-MM-DD);
-- it replies "dlnumber:is mandatory field." to anything else.
UPDATE perione_api_configs SET param_name = 'dlnumber' WHERE api_key = 'vahan_dl' AND param_name IN ('dl_no', '');
