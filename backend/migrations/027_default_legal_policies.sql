-- Pre-configure comprehensive Terms and Conditions, Privacy Policy, and Refund Policy for JMR Transport Services
-- Enables instant customer registration and unpauses customer onboarding.

INSERT INTO settings (key, value, updated_at)
VALUES 
(
  'terms_conditions',
  to_jsonb('1. Services Provided: Lalitha JMR Transport Services ("JMR") provides vehicle compliance tracking, expiry notification services, automated document generation, and renewal coordination for commercial and personal motor vehicles.

2. Document Accuracy & User Representations: Users are responsible for providing authentic, legally valid vehicle and driver details. Generated documents and status sheets are digital records and administrative tools intended for tracking and renewal assistance. For statutory verification, authorized government digital copies (such as DigiLocker or mParivahan) govern.

3. Account & Security: Users must maintain the security and confidentiality of their account credentials, phone numbers, and one-time authentication codes. Any activity originating from your verified number or email will be treated as authorized by you.

4. Renewal & Compliance Alerts: JMR dispatches automated expiry alerts via WhatsApp, SMS, and Email according to configured notification schedules. While JMR undertakes every diligent effort to ensure timely alert delivery, vehicle owners retain legal liability for timely renewal of fitness, insurance, tax, and permits under the Motor Vehicles Act.

5. Modifications to Terms: JMR reserves the right to amend or update these terms and service provisions at any time. Continued usage of the platform constitutes full acceptance of the revised terms.'::text),
  NOW()
),
(
  'privacy_policy',
  to_jsonb('1. Information Collection: JMR collects necessary information including owner full name, mobile number, email address, vehicle registration numbers, chassis/engine numbers, driving licence details, and compliance validity dates solely for facilitating vehicle record maintenance and compliance reminders.

2. Usage of Data: Your data is utilized exclusively to manage your registered vehicles, calculate upcoming statutory expiry schedules, verify registration information via official Vahan/Sarathi APIs where authorized, and deliver vital compliance alerts and invoices.

3. Data Confidentiality & Sharing: JMR does not sell, trade, or rent personal or commercial user data to third-party marketing services. Information is shared only with verified infrastructure providers (e.g., messaging gateways, secure cloud storage) strictly as needed to render service communications.

4. Data Retention & Erasure: Data is retained for the active operational duration of your service account. You may request account closure, record updates, or vehicle de-registration by submitting a request to JMR administration.

5. Security Measures: We employ industry-standard encryption, strict access controls, and secure communication protocols to guard your personal and vehicle compliance data against unauthorized access or tampering.'::text),
  NOW()
),
(
  'refund_policy',
  to_jsonb('1. Service Fees & Payments: Vehicle onboarding fees, service processing charges, and consultation fees are charged per vehicle or renewal service as detailed during registration and invoice dispatch.

2. Cancellation Policy: A user may cancel a pending renewal service request prior to processing or document verification by notifying JMR support. Once verification has been initiated with the licensing or regional transport authority, processing fees become non-refundable.

3. Refunds: If an erroneous duplicate payment occurs or a service request cannot be fulfilled due to administrative or technical reasons, the eligible refund will be credited back to the original payment source within 5 to 7 working business days.

4. Contact & Support: For all billing queries, cancellations, or refund requests, please contact Lalitha JMR Transport Services administration directly through the platform support portal or our designated contact helpline.'::text),
  NOW()
)
ON CONFLICT (key) DO UPDATE SET 
  value = EXCLUDED.value,
  updated_at = NOW();
