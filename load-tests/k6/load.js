import http from 'k6/http';
import { check, fail, sleep } from 'k6';

const baseUrl = __ENV.BASE_URL || 'http://localhost:8000';

// Load test: ramp up to normal traffic, hold it, ramp down.
// Read-only: no accounts or transactions are created.
export const options = {
  stages: [
    { duration: '30s', target: 5 },
    { duration: '1m', target: 25 },
    { duration: '2m', target: 25 },
    { duration: '30s', target: 0 },
  ],
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<500'],
    'http_req_duration{endpoint:accounts_my}': ['p(95)<500'],
    'http_req_duration{endpoint:auth_me}': ['p(95)<500'],
    checks: ['rate>0.99'],
  },
};

export function setup() {
  const email = __ENV.LOADTEST_EMAIL;
  const password = __ENV.LOADTEST_PASSWORD;
  if (!email || !password) {
    fail('Set LOADTEST_EMAIL and LOADTEST_PASSWORD in the repository-root .env.');
  }

  const res = http.post(
    `${baseUrl}/auth/login`,
    JSON.stringify({ email, password }),
    { headers: { 'Content-Type': 'application/json' }, tags: { endpoint: 'auth_login' } },
  );
  if (res.status < 200 || res.status >= 300) {
    fail(`Login failed with HTTP ${res.status}.`);
  }
  return { token: res.json('accessToken') };
}

export default function (data) {
  const params = (endpoint) => ({
    headers: { Authorization: `Bearer ${data.token}`, Accept: 'application/json' },
    tags: { endpoint },
  });

  const accounts = http.get(`${baseUrl}/accounts/my`, params('accounts_my'));
  check(accounts, { 'GET /accounts/my returns HTTP 200': (r) => r.status === 200 });

  const me = http.get(`${baseUrl}/auth/me`, params('auth_me'));
  check(me, { 'GET /auth/me returns HTTP 200': (r) => r.status === 200 });

  sleep(0.5);
}
