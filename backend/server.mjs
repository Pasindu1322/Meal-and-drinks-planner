import { Resolver } from 'node:dns/promises';
import { createServer } from 'node:http';
import { request as httpsRequest } from 'node:https';
import { pathToFileURL } from 'node:url';

const foodEndpoint = 'https://api.nal.usda.gov/fdc/v1/foods/search';
const genericFoodTypes = ['Foundation', 'SR Legacy', 'Survey (FNDDS)'];
const cacheLifetime = 5 * 60_000;
const cacheLimit = 100;
const maxRequestsPerMinute = 15;

function respond(res, status, data) {
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': 'no-store',
  });
  res.end(JSON.stringify(data));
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

export function createFoodSearchServer({ apiKey, fetchFood = fetch }) {
  const key = apiKey?.trim();
  if (!key || key === 'DEMO_KEY') {
    throw new Error('Set FOOD_API_KEY to a registered key on the backend.');
  }

  const cache = new Map();
  const requestsByClient = new Map();

  return createServer(async (req, res) => {
    const url = new URL(req.url ?? '/', 'http://localhost');
    if (req.method === 'GET' && url.pathname === '/health') {
      return respond(res, 200, { status: 'ok' });
    }
    if (url.pathname !== '/search') {
      return respond(res, 404, { error: 'Not found' });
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
  const host = process.env.HOST ?? '127.0.0.1';
  const dnsServers = process.env.FOOD_API_DNS;
  const server = createFoodSearchServer({
    apiKey: process.env.FOOD_API_KEY,
    fetchFood: dnsServers ? fetchWithResolver(dnsServers) : fetch,
  });
  server.listen(port, host, () => console.log('Food search backend listening on port', port));
}
