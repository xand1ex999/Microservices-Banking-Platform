import http from 'k6/http';
import { check, fail } from 'k6';
import { uuidv4 } from 'https://jslib.k6.io/k6-utils/1.4.0/index.js';

const baseUrl = __ENV.BASE_URL || 'http://localhost:8000';

// Zero-downtime check: keep a steady stream of real API calls running while a
// rolling deploy replaces the containers on every server. Any failed request
// during the rollout fails the test (http_req_failed must stay at 0).
//
//   docker run --rm -i -e BASE_URL=http://<alb-dns> -e DURATION=12m grafana/k6 run - < zero-downtime.js
//
// Creates its own throwaway user, so no credentials are needed. Access tokens live
// 15 minutes, so keep DURATION under 14m (start it when the deploy job starts).
export const options = {
  scenarios: {
    steady: {
      executor: 'constant-arrival-rate',
      rate: Number(__ENV.RATE || 20), // requests per second
      timeUnit: '1s',
      duration: __ENV.DURATION || '12m',
      preAllocatedVUs: 20,
      maxVUs: 100,
    },
  },
  thresholds: {
    http_req_failed: ['rate==0'],
    checks: ['rate==1'],
  },
};

const json = { headers: { 'Content-Type': 'application/json' } };

export function setup() {
  const id = uuidv4().slice(0, 12);
  const user = { email: `zdt-${id}@example.com`, password: `Zdt-${id}-Aa1!`, name: 'Zero Downtime' };
  const reg = http.post(`${baseUrl}/auth/register`, JSON.stringify(user), json);
  const login = http.post(`${baseUrl}/auth/login`, JSON.stringify(user), json);
  if (reg.status !== 201 || login.status !== 201) {
    fail(`setup failed: register=${reg.status} login=${login.status}`);
  }
  return { token: login.json('accessToken') };
}

export default function (data) {
  // Alternate between a request that goes through gateway -> banking -> RDS and one that
  // goes through gateway -> auth -> RDS, so every service is exercised during the rollout.
  const path = __ITER % 2 === 0 ? '/accounts/my' : '/auth/me';
  const res = http.get(`${baseUrl}${path}`, {
    headers: { Authorization: `Bearer ${data.token}` },
    tags: { endpoint: path },
  });
  check(res, { 'status is 200': (r) => r.status === 200 });
}
