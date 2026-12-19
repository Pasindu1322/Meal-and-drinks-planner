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

test('meal summary works without an external food API key', async (t) => {
  const server = createFoodSearchServer({});
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const base = 'http://127.0.0.1:' + server.address().port;
  const result = await fetch(base + '/meal-summary', {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({
      meals: [{amount: 200, values: {energy: 129, protein: 2.67}}],
    }),
  });
  assert.equal(result.status, 200);
  assert.deepEqual(await result.json(), {
    plannedMeals: 1,
    plannedTotals: {
      energy: 258, sugar: 0, protein: 5.34, carbs: 0,
      fat: 0, fiber: 0, sodium: 0,
    },
    consumedMeals: 0,
    consumedTotals: {
      energy: 0, sugar: 0, protein: 0, carbs: 0,
      fat: 0, fiber: 0, sodium: 0,
    },
  });
  assert.equal((await fetch(base + '/search?query=milk')).status, 503);
});

test('summary checks portions, eaten status and nutrients before calculating totals', async (t) => {
  const server = createFoodSearchServer();
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const url = 'http://127.0.0.1:' + server.address().port + '/meal-summary';
  const send = (meals) => fetch(url, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({meals}),
  });
  const item = {amount: 50, eaten: true, values: {energy: 100}};
  for (const invalid of [
    null, {amount: '100'}, {amount: 0}, {amount: 10001}, {eaten: 'false'}, {eaten: null},
    {values: []}, {values: {fat: -1}}, {values: {protein: '5'}}, {values: {salt: 4}},
    {values: {energy: 1e308}},
  ]) {
    const response = await send([item, invalid === null ? null : {...item, ...invalid}]);
    assert.equal(response.status, 400, JSON.stringify(invalid));
  }
  const response = await send([item, {...item, amount: 100, eaten: false}]);
  assert.equal(response.status, 200);
  const result = await response.json();
  assert.equal(result.plannedTotals.energy, 150);
  assert.equal(result.consumedTotals.energy, 50);
});

async function plannerServer(t) {
  const records = new Map();
  let calls = 0;
  let race;
  let failure;
  const server = createFoodSearchServer({
    fetchDatabase: async (url, {method, headers, body}) => {
      calls++;
      assert.equal(new URL(url).searchParams.get('auth'), 'test-token');
      const parts = new URL(url).pathname.slice(1, -5).split('/');
      const key = parts.slice(2).map(decodeURIComponent).join('/');
      if (failure) return Response.json({error: 'Rejected'}, {status: failure});
      if (!key) {
        const data = {};
        for (const [path, value] of records) {
          const [collection, id] = path.split('/');
          data[collection] ??= {};
          data[collection][id] = value;
        }
        return Response.json(data);
      }
      const tag = () => records.has(key) ? Buffer.from(records.get(key)).toString('base64') : 'null_etag';
      if (method === 'GET') {
        assert.equal(headers['X-Firebase-ETag'], 'true');
        return Response.json(records.get(key) ?? null, {headers: {etag: tag()}});
      }
      if (race) {
        records.set(key, race);
        race = null;
      }
      if (headers['If-Match'] !== tag()) {
        return Response.json(records.get(key) ?? null, {status: 412});
      }
      if (method === 'DELETE') records.delete(key);
      else records.set(key, JSON.parse(body));
      return Response.json(records.get(key) ?? null);
    },
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const base = 'http://127.0.0.1:' + server.address().port + '/api/planner/user123/';
  const request = (method, path, data) => fetch(base + path, {
    method,
    headers: {Authorization: 'Bearer test-token', 'Content-Type': 'application/json'},
    body: JSON.stringify(data),
  });
  return {
    request, records, databaseCalls: () => calls,
    race: value => { race = value; },
    fail: status => { failure = status; },
  };
}

const id = 'r_meal';
const path = 'meals/' + id;
const food = {id: 'manual:123', name: 'Rice', unit: 'g', drink: false, values: {energy: 129}};
const meal = {id: 'meal', food, day: '2026-12-19', slot: 'Lunch', amount: 100, eaten: false};
const original = JSON.stringify(meal);
const edited = JSON.stringify({...meal, amount: 150});
const other = JSON.stringify({...meal, amount: 200});

// The same bad record should be rejected on both create and edit.
async function rejectWrite(api, collection, record, value, message) {
  const key = 'r_' + record.id;
  const previous = JSON.stringify(record);
  for (const response of [
    await api.request('POST', collection, {id: key, value}),
    await api.request('PUT', collection + '/' + key, {previous, value}),
  ]) {
    assert.equal(response.status, 400, String(value));
    assert.match((await response.json()).error, message);
  }
  assert.equal(api.databaseCalls(), 0);
}

test('planner rejects malformed record JSON and mismatched IDs before Firebase', async (t) => {
  const api = await plannerServer(t);
  for (const value of [
    '', undefined, meal, '{', '[]', 'null', '99', '{}', 'x'.repeat(16385),
    JSON.stringify({...meal, id: 'other'}), JSON.stringify({...meal, id: 1}),
  ]) {
    await rejectWrite(api, 'meals', meal, value, /record/i);
  }
  for (const badId of [null, [id], 22, 'r_bad/id', 'r_bad.id']) {
    const result = await api.request('POST', 'meals', {id: badId, value: original});
    assert.equal(result.status, 400);
  }
  assert.equal(api.databaseCalls(), 0);
});

test('validates food fields for the library and inside meals', async (t) => {
  const api = await plannerServer(t);
  for (const [changes, message] of [
    [{name: '   '}, /name/i], [{name: undefined}, /name/i], [{name: 42}, /name/i],
    [{name: 'a'.repeat(121)}, /name/i], [{unit: 'kg'}, /unit/i], [{unit: undefined}, /unit/i],
    [{unexpected: true}, /food field/i],
    [{drink: 'false'}, /drink/i], [{source: 2}, /source/i], [{nameFormat: 1}, /format/i],
    [{values: undefined}, /nutrition/i], [{values: null}, /nutrition/i], [{values: []}, /nutrition/i],
    [{values: {calories: 20}}, /nutrient/i], [{values: {fat: -0.5}}, /fat/i],
    [{values: {carbs: null}}, /carbs/i], [{values: {energy: '10'}}, /energy/i],
    [{values: {sodium: false}}, /sodium/i],
  ]) {
    const invalid = {...food, ...changes};
    await rejectWrite(api, 'foods', food, JSON.stringify(invalid), message);
    await rejectWrite(api, 'meals', meal, JSON.stringify({...meal, food: invalid}), message);
  }
  const overflow = JSON.stringify(food).replace('"energy":129', '"energy":1e400');
  await rejectWrite(api, 'foods', food, overflow, /energy/i);
});

test('meals and templates require a food, real date, category, portion and consumed flag', async (t) => {
  const api = await plannerServer(t);
  for (const [changes, message] of [
    [{food: undefined}, /food/i], [{food: []}, /food/i], [{food: {...food, id: ''}}, /food/i],
    [{unexpected: true}, /meal field/i],
    [{food: {...food, id: 'fndds_12345678', name: 'a'.repeat(185)}}, /name/i],
    [{food: {...food, values: {fiber: -1}}}, /fiber/i],
    [{amount: -1}, /portion/i], [{amount: 0}, /portion/i], [{amount: 10000.1}, /portion/i],
    [{amount: '25'}, /portion/i], [{amount: undefined}, /portion/i],
    [{slot: 'Other'}, /category/i], [{slot: undefined}, /category/i],
    [{day: '2025-02-29'}, /date/i], [{day: '2026-04-31'}, /date/i],
    [{day: '2026-13-01'}, /date/i], [{day: '2026-1-1'}, /date/i], [{day: null}, /date/i],
    [{eaten: 'false'}, /consumed/i], [{eaten: 1}, /consumed/i], [{eaten: undefined}, /consumed/i],
  ]) {
    for (const collection of ['meals', 'templates']) {
      await rejectWrite(api, collection, meal, JSON.stringify({...meal, ...changes}), message);
    }
  }
});

test('accepts valid drinks, optional nutrients, catalogue items and conflict copies', async (t) => {
  const {request, records} = await plannerServer(t);
  const drink = {...food, name: '🥛'.repeat(120), unit: 'ml', drink: true, values: {}};
  const key = 'r_' + drink.id;
  const previous = JSON.stringify(drink);
  assert.equal((await request('POST', 'foods', {id: key, value: previous})).status, 201);
  const values = {energy: 0, sugar: 1.3, protein: 2, carbs: 3, fat: 1, fiber: 0, sodium: 10};
  const value = JSON.stringify({...drink, values, source: 'Entered manually'});
  assert.equal((await request('PUT', 'foods/' + key, {previous, value})).status, 200);
  assert.equal(records.get('foods/' + key), value);

  const catalogue = {...food, id: 'fndds_12345678', name: 'Tea '.repeat(45) + 'leaf', drink: true};
  const copy = {...drink, name: 'Conflict copy - ' + drink.name};
  const template = {...meal, id: 'copy_123_45', food: copy, day: '2024-02-29', eaten: true};
  const templateId = 'r_' + template.id;
  const start = JSON.stringify(template);
  assert.equal((await request('POST', 'templates', {id: templateId, value: start})).status, 201);
  let before = start;
  for (const slot of ['Breakfast', 'Lunch', 'Dinner', 'Snack', 'Drink']) {
    const updated = JSON.stringify({...template, slot, food: catalogue, amount: slot === 'Drink' ? 10000 : 0.5});
    const response = await request('PUT', 'templates/' + templateId, {previous: before, value: updated});
    assert.equal(response.status, 200);
    assert.equal(records.get('templates/' + templateId), updated);
    before = updated;
  }
});

test('planner CRUD routes use authenticated GET, POST, PUT and DELETE methods', async (t) => {
  const {request, records} = await plannerServer(t);
  assert.equal((await request('POST', 'meals', {id, value: original})).status, 201);
  const read = await request('GET', 'records');
  assert.equal(read.status, 200);
  assert.deepEqual(await read.json(), {records: {[path]: original}, syncVersion: 2});
  assert.equal((await request('PUT', path, {previous: original, value: edited})).status, 200);
  assert.equal(records.get(path), edited);
  assert.equal((await request('DELETE', path, {previous: edited})).status, 200);
  assert.equal(records.size, 0);
});

test('previous data stays comparable when fixing or deleting an older invalid record', async (t) => {
  const {request, records} = await plannerServer(t);
  const previous = JSON.stringify({...meal, amount: -2});
  records.set(path, previous);
  assert.equal((await request('PUT', path, {previous, value: original})).status, 200);
  assert.equal(records.get(path), original);
  records.set(path, previous);
  assert.equal((await request('DELETE', path, {previous})).status, 200);
  assert.equal(records.size, 0);
});

test('stale edits, duplicate IDs and stale deletes never replace a newer record', async (t) => {
  const {request, records} = await plannerServer(t);
  records.set(path, edited);
  for (const response of [
    await request('PUT', path, {previous: original, value: other}),
    await request('DELETE', path, {previous: original}),
    await request('POST', 'meals', {id, value: other}),
  ]) {
    assert.equal(response.status, 409);
    assert.equal((await response.json()).current, edited);
  }
  assert.equal((await request('PUT', path, {value: other})).status, 428);
  assert.equal((await request('DELETE', path)).status, 428);
  assert.equal((await request('PUT', path, {previous: original, value: edited})).status, 200);
  assert.equal(records.get(path), edited);
  records.delete(path);
  const afterDelete = await request('PUT', path, {previous: original, value: other});
  assert.equal(afterDelete.status, 409);
  assert.equal((await afterDelete.json()).current, null);
  assert.equal(records.size, 0);
});

test('a concurrent write between Firebase GET and PUT or DELETE wins safely', async (t) => {
  const {request, records, race} = await plannerServer(t);
  for (const method of ['PUT', 'DELETE']) {
    records.set(path, original);
    race(edited);
    const result = await request(method, path, {previous: original, value: other});
    assert.equal(result.status, 409);
    assert.equal((await result.json()).current, edited);
    assert.equal(records.get(path), edited);
  }
});

test('distinguishes expired sessions, permissions and service errors', async (t) => {
  const {request, fail} = await plannerServer(t);
  for (const status of [401, 403, 429, 502]) {
    fail(status);
    assert.equal((await request('GET', 'records')).status, status);
  }
});
