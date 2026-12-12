import assert from 'node:assert/strict';
import { once } from 'node:events';
import test from 'node:test';

import { createFoodSearchServer } from './server.mjs';

test('search forwards the key server-side, caches results, and returns no key', async (t) => {
  let requests = 0;
  const server = createFoodSearchServer({
    apiKey: 'test-server-only-key',
    fetchFood: async (url, options) => {
      requests++;
      assert.equal(options.method, 'POST');
      assert.deepEqual(JSON.parse(options.body), {
        query: 'milk', pageSize: 15, dataType: ['Foundation', 'SR Legacy', 'Survey (FNDDS)'],
      });
      assert.equal(url.searchParams.has('api_key'), false);
      assert.equal(options.headers['X-Api-Key'], 'test-server-only-key');
      return Response.json({ foods: [{ fdcId: 1, description: 'MILK' }] });
    },
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const base = 'http://127.0.0.1:' + server.address().port;
  const result = await fetch(base + '/search?query=milk');
  assert.equal(result.status, 200);
  assert.deepEqual(await result.json(), { foods: [{ fdcId: 1, description: 'MILK' }] });
  assert.equal((await fetch(base + '/search?query=MILK')).status, 200);
  assert.equal((await fetch(base + '/search')).status, 400);
  assert.equal(requests, 1);
});

test('falls back to branded foods when there are no generic matches', async (t) => {
  const calls = [];
  const branded = { fdcId: 2, description: 'SPECIALTY RYE', dataType: 'Branded' };
  const server = createFoodSearchServer({
    apiKey: 'test-server-only-key',
    fetchFood: async (_url, { body }) => {
      const { dataType } = JSON.parse(body);
      calls.push(dataType);
      return Response.json({ foods: dataType.includes('Branded') ? [branded] : [] });
    },
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const result = await fetch('http://127.0.0.1:' + server.address().port + '/search?query=specialty%20rye');
  assert.equal(result.status, 200);
  assert.deepEqual(await result.json(), { foods: [branded] });
  assert.deepEqual(calls, [['Foundation', 'SR Legacy', 'Survey (FNDDS)'], ['Branded']]);
});

test('requires a registered credential', () => {
  assert.throws(() => createFoodSearchServer({}), /FOOD_API_KEY/);
  assert.throws(() => createFoodSearchServer({ apiKey: 'DEMO_KEY' }), /FOOD_API_KEY/);
});
