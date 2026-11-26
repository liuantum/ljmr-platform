import test from 'node:test';
import assert from 'node:assert/strict';
import { buildTemplatePdf, DEFAULT_TEMPLATES, FIXED_NOTICE, SAMPLE_VEHICLE, sanitizeTemplate, TEMPLATE_KEYS } from '../src/document-templates.js';
import { defaultBranding } from '../src/vehicle-summary.js';

test('template edits stay within safe limits and cannot remove the fixed notice', () => {
  const t = sanitizeTemplate('rc', { title: 'X'.repeat(200), color: 'red', fields: ['owner_name', 'not_a_field', 'driving_license'], notice: 'removed' });
  assert.equal(t.title.length, 40);
  assert.equal(t.color, DEFAULT_TEMPLATES.rc.color);
  assert.deepEqual(t.fields, ['owner_name']); // unknown fields and licence fields are not allowed on the RC card
  assert.equal('notice' in t, false);
  assert.match(FIXED_NOTICE, /Not issued by any government authority/);
  assert.equal(sanitizeTemplate('rc', { statement: 'hello' }).statement, ''); // only the certificate has a statement
});

test('all three JMR templates render as PDFs from the RC sample', async () => {
  for (const key of TEMPLATE_KEYS) {
    const pdf = await buildTemplatePdf(key, SAMPLE_VEHICLE, defaultBranding, DEFAULT_TEMPLATES[key], { logo: null, signature: null }, null, '');
    assert.equal(pdf.subarray(0, 5).toString(), '%PDF-', key);
    assert.ok(pdf.length > 2000, key);
  }
});
