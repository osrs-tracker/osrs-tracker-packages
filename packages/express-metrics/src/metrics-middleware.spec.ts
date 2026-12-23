import { afterEach, describe, expect, it, vi } from 'vitest';
import { Registry } from '@prometheus-io/client';
import express from 'express';
import type { Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { metricsMiddleware, type MetricsMiddlewareOptions } from './metrics-middleware';

const servers: Server[] = [];

async function listen(app: express.Express): Promise<string> {
  const server = await new Promise<Server>((resolve) => {
    const s = app.listen(0, () => resolve(s));
  });
  servers.push(server);
  return `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
}

/** Sends one request through an app with the middleware and returns the metrics app's `/metrics` response. */
async function scrape(options: Partial<MetricsMiddlewareOptions> = {}): Promise<Response> {
  const app = express();
  const metricsApp = express();
  app.use(
    metricsMiddleware({
      metricsApp,
      normalizePath: (req) => req.route?.path ?? 'unknown',
      ...options,
      registry: new Registry(),
    }),
  );
  app.get('/players/:username', (_req, res) => {
    res.status(201).send('ok');
  });

  const appUrl = await listen(app);
  const metricsUrl = await listen(metricsApp);

  expect((await fetch(`${appUrl}/players/Zezima`)).status).toBe(201);
  return fetch(`${metricsUrl}/metrics`);
}

afterEach(async () => {
  await Promise.all(servers.splice(0).map((server) => new Promise((resolve) => server.close(resolve))));
});

describe('metricsMiddleware', () => {
  it('records requests with express-prom-bundle names, labels and buckets, plus up and default metrics', async () => {
    const response = await scrape();
    const text = await response.text();

    expect(response.headers.get('content-type')).toContain('text/plain');
    expect(text).toContain(
      '# HELP http_request_duration_seconds duration histogram of http responses labeled with: status_code, method, path',
    );
    expect(text).toMatch(
      /^http_request_duration_seconds_bucket\{le="0.003",status_code="201",method="GET",path="\/players\/:username"\} \d+$/m,
    );
    expect(text).toContain(
      'http_request_duration_seconds_count{status_code="201",method="GET",path="/players/:username"} 1',
    );
    for (const le of ['0.03', '0.1', '0.3', '1.5', '10', '+Inf']) {
      expect(text).toContain(`http_request_duration_seconds_bucket{le="${le}",status_code="201"`);
    }
    expect(text).toContain('# HELP up 1 = up, 0 = not up');
    expect(text).toMatch(/^up 1$/m);
    expect(text).toContain('nodejs_eventloop_lag_seconds');
  });

  it('records a request the client closed before a response was sent with status 499', async () => {
    const registry = new Registry();
    const app = express();
    let received!: () => void;
    const handled = new Promise<void>((resolve) => (received = resolve));
    app.use(
      metricsMiddleware({ metricsApp: express(), normalizePath: () => '/slow', defaultMetrics: false, registry }),
    );
    app.get('/slow', () => received()); // Never answers
    const url = await listen(app);

    const controller = new AbortController();
    const request = fetch(`${url}/slow`, { signal: controller.signal }).catch(() => undefined);
    await handled;
    controller.abort();
    await request;

    await vi.waitFor(async () =>
      expect(await registry.metrics()).toContain(
        'http_request_duration_seconds_count{status_code="499",method="GET",path="/slow"} 1',
      ),
    );
  });

  it('labels a request `#error` when normalizePath throws', async () => {
    const response = await scrape({
      defaultMetrics: false,
      normalizePath: () => {
        throw new Error('broken callback');
      },
    });

    expect(await response.text()).toContain(
      'http_request_duration_seconds_count{status_code="201",method="GET",path="#error"} 1',
    );
  });

  it('leaves out the default metrics when defaultMetrics is false', async () => {
    const text = await (await scrape({ defaultMetrics: false })).text();

    expect(text).toMatch(/^up 1$/m);
    expect(text).not.toContain('nodejs_eventloop_lag_seconds');
  });
});
