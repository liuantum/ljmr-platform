import test from 'node:test';
import assert from 'node:assert/strict';
import { getAlertSettings, pickTemplateForThreshold } from '../src/alerts-engine.js';
import { pool } from '../src/db.js';

test('getAlertSettings returns default thresholds and templates', async () => {
  const settings = await getAlertSettings();
  assert.ok(Array.isArray(settings.thresholds));
  // Default schedule (migration 020): 15 and 10 days before, then daily from 5 days to 1 day before.
  assert.deepEqual([...settings.thresholds].sort((a, b) => b - a), [15, 10, 5, 4, 3, 2, 1]);

  assert.equal(settings.templateMap.expired, 'veh_docs2109');
  assert.equal(settings.templateMap.critical, 'veh_docexp219');
  assert.equal(settings.templateMap.urgent, 'veh_doc7re219');
  assert.equal(settings.templateMap.warning, 'veh_doc15ren09');

  // Verify pickTemplateForThreshold
  // Bands: expired (day after expiry), 0-3 days very soon, 4-7 days, 8+ days.
  assert.equal(pickTemplateForThreshold(-1, settings.templateMap), 'veh_docs2109');
  assert.equal(pickTemplateForThreshold(0, settings.templateMap), 'veh_docexp219');
  assert.equal(pickTemplateForThreshold(1, settings.templateMap), 'veh_docexp219');
  assert.equal(pickTemplateForThreshold(3, settings.templateMap), 'veh_docexp219');
  assert.equal(pickTemplateForThreshold(4, settings.templateMap), 'veh_doc7re219');
  assert.equal(pickTemplateForThreshold(7, settings.templateMap), 'veh_doc7re219');
  assert.equal(pickTemplateForThreshold(10, settings.templateMap), 'veh_doc15ren09');
  assert.equal(pickTemplateForThreshold(15, settings.templateMap), 'veh_doc15ren09');
});

test.after(async () => {
  await pool.end();
});
