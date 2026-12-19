import { Resolver } from 'node:dns/promises';
import { createServer } from 'node:http';
import { request as httpsRequest } from 'node:https';
import { pathToFileURL } from 'node:url';

const foodEndpoint = 'https://api.nal.usda.gov/fdc/v1/foods/search';
const genericFoodTypes = ['Foundation', 'SR Legacy', 'Survey (FNDDS)'];
const cacheLifetime = 5 * 60_000;
const cacheLimit = 100;
const maxRequestsPerMinute = 15;
const plannerCollections = new Set(['foods', 'meals', 'templates']);
const foodFields = ['id', 'name', 'nameFormat', 'unit', 'drink', 'source', 'values'];
const mealFields = ['id', 'food', 'day', 'slot', 'amount', 'eaten'];
const mealSlots = ['Breakfast', 'Lunch', 'Dinner', 'Snack', 'Drink'];
const nutrients = ['energy', 'sugar', 'protein', 'carbs', 'fat', 'fiber', 'sodium'];
const characters = new Intl.Segmenter();
const defaultDatabaseUrl =
  'https://mealplaner-35138-default-rtdb.asia-southeast1.firebasedatabase.app';

function respond(res, status, data) {
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(JSON.stringify(data));
}

async function readJson(req) {
  // Read the JSON sent by the app.
  let body = '';
  req.setEncoding('utf8');
  for await (const chunk of req) {
    body += chunk;
    if (body.length > 128_000) throw new Error('Request too large');
  }
  return JSON.parse(body || '{}');
}

function bearerToken(req) {
  // Get the Firebase token from the request header.
  const value = req.headers.authorization ?? '';
  const match = /^Bearer\s+(.+)$/i.exec(value);
  return match?.[1]?.trim() || null;
}

function validId(value) {
  return typeof value === 'string' && /^[A-Za-z0-9_:-]+$/.test(value);
}

function plannerPath(value) {
  const decoded = decodeURIComponent(value);
  if (!validId(decoded)) {
    throw new Error('Invalid planner record id.');
  }
  return decoded;
}

class PlannerError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function validateNutrition(values) {
  if (!isObject(values)) {
    throw new PlannerError(400, 'Send nutrition values as an object.');
  }
  // A food can have no nutrition data yet.
  for (const [name, amount] of Object.entries(values)) {
    if (!nutrients.includes(name)) {
      throw new PlannerError(400, 'Unknown nutrient.');
    }
    if (!Number.isFinite(amount) || amount < 0) {
      throw new PlannerError(400, 'Enter a non-negative number for ' + name + '.');
    }
  }
}

function validateFoodName(food, isCopy) {
  let name = food.name;
  if (typeof name !== 'string') {
    throw new PlannerError(400, 'Enter a food or drink name.');
  }

  // Skip the label added when two devices edit the same item.
  if (isCopy || food.id.startsWith('copy_')) {
    name = name.replace(/^(?:Conflict copy - )+/, '');
  }
  // Some names in the Excel file are longer than 120 characters.
  const limit = /^fndds_\d{8}$/.test(food.id) ? 184 : 120;
  const tooLong = name.length > limit && [...characters.segment(name)].length > limit;
  if (!name.trim() || tooLong) {
    throw new PlannerError(400, 'Enter a food name of up to ' + limit + ' characters.');
  }
}

function validateFood(food, isCopy = false) {
  if (!isObject(food) || !validId(food.id)) {
    throw new PlannerError(400, 'A food with a valid ID is required.');
  }
  if (Object.keys(food).some(key => !foodFields.includes(key))) {
    throw new PlannerError(400, 'Unknown food field.');
  }
  validateFoodName(food, isCopy);
  if (food.unit !== 'g' && food.unit !== 'ml') {
    throw new PlannerError(400, 'Food unit must be g or ml.');
  }
  if ('drink' in food && typeof food.drink !== 'boolean') {
    throw new PlannerError(400, 'Drink must be true or false.');
  }
  if ('source' in food && typeof food.source !== 'string') {
    throw new PlannerError(400, 'Food source must be text.');
  }
  if ('nameFormat' in food && food.nameFormat !== 'plain') {
    throw new PlannerError(400, 'Invalid food name format.');
  }
  validateNutrition(food.values);
}

function validatePortion(amount, eaten) {
  if (!Number.isFinite(amount) || amount <= 0 || amount > 10_000) {
    throw new PlannerError(400, 'Portion must be greater than 0 and at most 10,000.');
  }
  if (typeof eaten !== 'boolean') {
    throw new PlannerError(400, 'Consumed status must be true or false.');
  }
}

function validDay(day) {
  if (typeof day !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(day)) return false;
  const date = new Date(day);
  if (!Number.isFinite(date.getTime())) return false;
  // Catch dates like April 31 that JavaScript changes to May 1.
  return date.toISOString().slice(0, 10) === day;
}

function validateRecord(collection, id, value) {
  // Keep the original JSON text for the sync check.
  let record;
  try {
    record = JSON.parse(value);
  } catch {
    throw new PlannerError(400, 'Invalid planner record JSON.');
  }
  if (!isObject(record) || !validId(record.id) || id !== 'r_' + record.id) {
    throw new PlannerError(400, 'Planner record ID does not match the request.');
  }
  if (collection === 'foods') {
    validateFood(record);
    return;
  }

  // Meals and templates both store a full copy of the food.
  if (Object.keys(record).some(key => !mealFields.includes(key))) {
    throw new PlannerError(400, 'Unknown meal field.');
  }
  validateFood(record.food, record.id.startsWith('copy_'));
  validatePortion(record.amount, record.eaten);
  if (!mealSlots.includes(record.slot)) {
    throw new PlannerError(400, 'Choose a valid meal category.');
  }
  if (!validDay(record.day)) {
    throw new PlannerError(400, 'Enter a valid meal date in YYYY-MM-DD format.');
  }
}

async function firebaseRequest({databaseUrl, token, path, fetchDatabase},
    method = 'GET', value, match) {
  const base = databaseUrl.replace(/\/$/, '');
  const recordPath = path.split('/').map(encodeURIComponent).join('/');
  const url = `${base}/${recordPath}.json?auth=${encodeURIComponent(token)}`;
  const headers = {};
  if (method === 'GET') headers['X-Firebase-ETag'] = 'true';
  if (match) headers['If-Match'] = match;
  if (method === 'PUT') headers['Content-Type'] = 'application/json';

  let response;
  let data;
  try {
    response = await fetchDatabase(url, {
      method, headers,
      body: method === 'PUT' ? JSON.stringify(value) : undefined,
      signal: AbortSignal.timeout(6000),
    });
    data = await response.json();
  } catch (error) {
    if (error.name === 'TimeoutError') {
      throw new PlannerError(504, 'Firebase timed out.');
    }
    throw new PlannerError(502, 'Could not reach Firebase.');
  }
  if (response.status === 412) return {changed: true, data};
  if (!response.ok) {
    if (response.status === 403 || data?.error === 'Permission denied') {
      throw new PlannerError(403, 'Planner access denied.');
    }
    if (response.status === 401) throw new PlannerError(401, 'Sign in again.');
    if (response.status === 429) throw new PlannerError(429, 'Try again later.');
    throw new PlannerError(502, 'Firebase could not sync the planner.');
  }
  return {data, etag: response.headers?.get('etag')};
}

async function saveRecord(target, previous, value) {
  // A new record needs an empty spot in Firebase.
  const creating = previous === null && value !== null;
  let match = 'null_etag';
  if (!creating) {
    // Compare the phone's original record with the latest one.
    const {data, etag} = await firebaseRequest(target);
    if (data === value) return;
    if (data !== previous) return {current: data};
    if (!etag) throw new PlannerError(502, 'Missing Firebase record version.');
    match = etag;
  }
  const method = value === null ? 'DELETE' : 'PUT';
  const result = await firebaseRequest(target, method, value, match);
  // The ETag also catches changes made during this request.
  if (result.changed && result.data !== value) return {current: result.data};
}

function plannerRecords(value) {
  const records = {};
  for (const collection of plannerCollections) {
    const items = value?.[collection];
    if (!items || typeof items !== 'object') continue;
    for (const [id, body] of Object.entries(items)) {
      if (typeof body === 'string') records[`${collection}/${id}`] = body;
    }
  }
  return records;
}

function validRecordText(value) {
  return typeof value === 'string' && value.length > 0 && value.length <= 16_384;
}

async function handlePlannerApi({req, res, url, databaseUrl, fetchDatabase}) {
  const parts = url.pathname.split('/').filter(Boolean);
  if (parts[0] !== 'api' || parts[1] !== 'planner') return false;
  if (parts.length < 3 || parts.length > 5) {
    respond(res, 404, {error: 'Planner endpoint not found.'});
    return true;
  }
  const token = bearerToken(req);
  if (!token) {
    respond(res, 401, {error: 'Firebase sign-in is required.'});
    return true;
  }
  try {
    const uid = plannerPath(parts[2]);
    const root = `mealPlannerV1/${uid}`;
    const target = {databaseUrl, token, path: root, fetchDatabase};
    if (parts[3] === 'records' && parts.length === 4 && req.method === 'GET') {
      const {data} = await firebaseRequest(target);
      respond(res, 200, {records: plannerRecords(data), syncVersion: 2});
      return true;
    }

    const collection = parts[3];
    if (!plannerCollections.has(collection)) {
      respond(res, 404, {error: 'Planner collection not found.'});
      return true;
    }
    const create = parts.length === 4 && req.method === 'POST';
    const edit = parts.length === 5 && req.method === 'PUT';
    const remove = parts.length === 5 && req.method === 'DELETE';
    if (!create && !edit && !remove) {
      respond(res, 405, {error: 'Use GET, POST, PUT or DELETE.'});
      return true;
    }
    const body = await readJson(req);
    if (!isObject(body) || (create && !validId(body.id))) {
      throw new PlannerError(400, 'Invalid planner request or record ID.');
    }
    const id = create ? body.id : plannerPath(parts[4]);
    const previous = create ? null : body.previous;
    const value = remove ? null : body.value;
    if (!create && typeof previous !== 'string') {
      throw new PlannerError(428, 'Send the original planner record.');
    }
    // Allow users to fix or delete old records with missing fields.
    if (!create && !validRecordText(previous)) {
      throw new PlannerError(400, 'Invalid planner record.');
    }
    if (!remove) {
      if (!validRecordText(value)) throw new PlannerError(400, 'Invalid planner record.');
      validateRecord(collection, id, value);
    }
    const path = `${collection}/${id}`;
    const conflict = await saveRecord({...target, path: `${root}/${path}`}, previous, value);
    if (conflict) {
      respond(res, 409, {error: 'Record changed on another device.', ...conflict});
    } else {
      respond(res, create ? 201 : 200, {path});
    }
  } catch (error) {
    respond(res, error.status ?? 400, {
      error: error.status ? error.message : 'Invalid planner request.',
    });
  }
  return true;
}

function nutritionTotals(meals) {
  const totals = {};
  for (const name of nutrients) totals[name] = 0;

  // Nutrition values are for 100 g or 100 ml.
  for (const meal of meals) {
    for (const [name, value] of Object.entries(meal.values)) {
      totals[name] += value * meal.amount / 100;
    }
  }
  for (const name of nutrients) {
    const rounded = Math.round(totals[name] * 100) / 100;
    if (!Number.isFinite(rounded)) {
      throw new PlannerError(400, 'Nutrition total is too large.');
    }
    totals[name] = rounded;
  }
  return totals;
}

function mealSummary(meals) {
  if (!Array.isArray(meals) || meals.length === 0 || meals.length > 100) {
    throw new PlannerError(400, 'Send one to 100 planned meals.');
  }
  for (const meal of meals) {
    if (!isObject(meal)) throw new PlannerError(400, 'Invalid summary meal.');
    validatePortion(meal.amount, 'eaten' in meal ? meal.eaten : false);
    validateNutrition(meal.values);
  }
  // Consumed meals still count in the full plan.
  const consumed = meals.filter((meal) => meal.eaten);
  return {
    plannedMeals: meals.length,
    plannedTotals: nutritionTotals(meals),
    consumedMeals: consumed.length,
    consumedTotals: nutritionTotals(consumed),
  };
}

function fetchWithResolver(dnsServers) {
  const resolver = new Resolver();
  resolver.setServers(dnsServers.split(',').map((server) => server.trim()));

  return (url, { method, headers, body, signal }) => new Promise((resolve, reject) => {
    const req = httpsRequest(url, {
      method, headers, signal, family: 4,
      lookup(host, options, callback) {
        resolver.resolve4(host).then(
          (addresses) => options.all
            ? callback(null, addresses.map((address) => ({ address, family: 4 })))
            : callback(null, addresses[0], 4),
          callback,
        );
      },
    }, (result) => {
      resolve({
        status: result.statusCode,
        ok: result.statusCode >= 200 && result.statusCode < 300,
        async json() {
          let body = '';
          result.setEncoding('utf8');
          for await (const chunk of result) body += chunk;
          return JSON.parse(body);
        },
      });
      if (result.statusCode < 200 || result.statusCode >= 300) result.resume();
    });
    req.on('error', reject);
    req.end(body);
  });
}

export function createFoodSearchServer({
  apiKey,
  fetchFood = fetch,
  fetchDatabase = fetch,
  databaseUrl = defaultDatabaseUrl,
} = {}) {
  const key = apiKey?.trim();

  const cache = new Map();
  const requestsByClient = new Map();

  return createServer(async (req, res) => {
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (url.pathname.startsWith('/api/planner/')) {
      return handlePlannerApi({
        req,
        res,
        url,
        databaseUrl,
        fetchDatabase,
      });
    }
    if (req.method === 'GET' && url.pathname === '/health') {
      return respond(res, 200, { status: 'ok' });
    }
    if (req.method === 'POST' && url.pathname === '/meal-summary') {
      try {
        const body = await readJson(req);
        return respond(res, 200, mealSummary(body?.meals));
      } catch (error) {
        return respond(res, 400, {
          error: error instanceof PlannerError ? error.message : 'Send a valid JSON body.',
        });
      }
    }
    if (url.pathname !== '/search') {
      return respond(res, 404, { error: 'Not found' });
    }
    if (!key || key === 'DEMO_KEY') {
      return respond(res, 503, { error: 'Online food search is not configured.' });
    }
    if (req.method !== 'GET') {
      res.setHeader('Allow', 'GET');
      return respond(res, 405, { error: 'Use GET' });
    }

    const query = (url.searchParams.get('query') ?? '').trim();
    if (query.length === 0 || query.length > 120) {
      return respond(res, 400, { error: 'Enter a search term of up to 120 characters.' });
    }

    const now = Date.now();
    // Reuse recent results to save USDA requests.
    const cacheKey = query.toLocaleLowerCase();
    const cached = cache.get(cacheKey);
    if (cached && cached.expires > now) return respond(res, 200, cached.data);

    for (const [client, usage] of requestsByClient) {
      if (usage.expires <= now) requestsByClient.delete(client);
    }
    const client = req.socket.remoteAddress;
    const usage = requestsByClient.get(client) ?? { count: 0, expires: now + 60_000 };
    if (usage.count >= maxRequestsPerMinute) {
      res.setHeader('Retry-After', Math.ceil((usage.expires - now) / 1000));
      return respond(res, 429, { error: 'Too many food searches. Try again shortly.' });
    }
    usage.count++;
    requestsByClient.set(client, usage);

    try {
      const signal = AbortSignal.timeout(8000);
      const search = (dataType) => {
        const body = JSON.stringify({ query, pageSize: 15, dataType });
        return fetchFood(new URL(foodEndpoint), {
          method: 'POST',
          headers: {
            'X-Api-Key': key,
            'Content-Type': 'application/json',
            'Content-Length': String(Buffer.byteLength(body)),
          },
          body,
          signal,
        });
      };
      let response = await search(genericFoodTypes);
      let upstream = response.ok ? await response.json() : undefined;
      // Try branded foods if there are no generic matches.
      if (Array.isArray(upstream?.foods) && upstream.foods.length === 0) {
        response = await search(['Branded']);
        upstream = response.ok ? await response.json() : undefined;
      }
      if (response.status === 429) {
        return respond(res, 429, { error: 'Online food service limit reached.' });
      }
      if (response.status === 401 || response.status === 403) {
        console.error('Food API rejected the backend credential.');
        return respond(res, 503, { error: 'Food search is temporarily unavailable.' });
      }
      if (!response.ok) {
        return respond(res, 502, { error: 'Food service request failed.' });
      }
      if (!Array.isArray(upstream?.foods)) {
        return respond(res, 502, { error: 'Unexpected food service response.' });
      }
      const data = { foods: upstream.foods };
      cache.delete(cacheKey);
      cache.set(cacheKey, { data, expires: now + cacheLifetime });
      if (cache.size > cacheLimit) cache.delete(cache.keys().next().value);
      return respond(res, 200, data);
    } catch (error) {
      console.error('Food API request failed:', error?.cause?.code ?? error?.name);
      return respond(res, 502, { error: 'Could not reach the food service.' });
    }
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const port = Number(process.env.PORT ?? '8787');
  // The Android emulator reaches the laptop loopback through 10.0.2.2.
  // Override HOST=0.0.0.0 only when a physical phone needs LAN access.
  const host = process.env.HOST ?? '127.0.0.1';
  const dnsServers = process.env.FOOD_API_DNS;
  const server = createFoodSearchServer({
    apiKey: process.env.FOOD_API_KEY,
    databaseUrl: process.env.FIREBASE_DATABASE_URL ?? defaultDatabaseUrl,
    fetchFood: dnsServers ? fetchWithResolver(dnsServers) : fetch,
  });
  server.listen(port, host, () => console.log('Food search backend listening on port', port));
}
