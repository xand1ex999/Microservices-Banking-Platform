import http from 'k6/http';
import { check, fail, sleep } from 'k6';

const baseUrl = __ENV.BASE_URL || 'http://localhost:8000';

export const options = {
  vus: 1,
  duration: '30s',
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<1000'],
    checks: ['rate>0.99'],
  },
};

export function setup() {
  const email = __ENV.LOADTEST_EMAIL;
  const password = __ENV.LOADTEST_PASSWORD;

  if (email && password) {
    const res = http.post(
      `${baseUrl}/auth/login`,
      JSON.stringify({ email, password }),
      { headers: { 'Content-Type': 'application/json' }, tags: { endpoint: 'auth_login' } },
    );
    // The auth-service answers a successful login with 201 Created.
    if (res.status < 200 || res.status >= 300) {
      fail(`Login failed with HTTP ${res.status}. Check LOADTEST_EMAIL / LOADTEST_PASSWORD.`);
    }
    return { token: res.json('accessToken') };
  }

  // Fallback: a token pasted manually (expires after 15 minutes).
  const token = (__ENV.TOKEN || '').replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    fail('Set LOADTEST_EMAIL and LOADTEST_PASSWORD (preferred) or TOKEN in the repository-root .env.');
  }
  return { token };
}

export default function (data) {
  const response = http.get(`${baseUrl}/accounts/my`, {
    headers: {
      Authorization: `Bearer ${data.token}`,
      Accept: 'application/json',
    },
    tags: { endpoint: 'accounts_my' },
  });

  check(response, {
    'GET /accounts/my returns HTTP 200': (res) => res.status === 200,
  });

  sleep(1);
}
