import http from 'k6/http';
import { check, fail } from 'k6';

const baseUrl = __ENV.BASE_URL || 'http://localhost:8000';
// Each iteration sends 2 requests (banking + auth), so requests/s = 2 x iterations/s.
const maxRate = Number(__ENV.MAX_RATE || 1600);
const steps = [0.03, 0.06, 0.12, 0.19, 0.25, 0.38, 0.5, 0.63, 0.81, 1].map((f) => Math.round(maxRate * f));

// Stress test (open model): k6 starts N iterations per second no matter how slow
// the system answers, and raises N step by step until the system cannot keep up.
// Each step: 15s ramp + 30s plateau, so every level gets a clean reading.
export const options = {
  scenarios: {
    stress: {
      executor: 'ramping-arrival-rate',
      startRate: 10,
      timeUnit: '1s',
      preAllocatedVUs: 100,
      maxVUs: 1500,
      stages: steps.flatMap((target) => [
        { duration: '15s', target },
        { duration: '30s', target },
      ]),
    },
  },
  thresholds: {
    // Stop early once the system is clearly broken; no point pushing further.
    http_req_failed: [{ threshold: 'rate<0.05', abortOnFail: true, delayAbortEval: '20s' }],
    http_req_duration: [{ threshold: 'p(95)<2000', abortOnFail: true, delayAbortEval: '20s' }],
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
  console.log(`Plateaus (iterations/s): ${steps.join(', ')}`);
  return { token: res.json('accessToken') };
}

export default function (data) {
  const params = (endpoint) => ({
    headers: { Authorization: `Bearer ${data.token}`, Accept: 'application/json' },
    tags: { endpoint },
  });

  const accounts = http.get(`${baseUrl}/accounts/my`, params('accounts_my'));
  check(accounts, { 'accounts_my 200': (r) => r.status === 200 });

  const me = http.get(`${baseUrl}/auth/me`, params('auth_me'));
  check(me, { 'auth_me 200': (r) => r.status === 200 });
}
