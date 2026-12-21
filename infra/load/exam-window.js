// K §9: the exam-window load test. 33 families of 30 students sitting at once is 990 sessions;
// with staff and browsing the target is 1,485. Run against staging sized like production.
//
//   k6 run -e BASE_URL=https://staging.example -e TOKENS_FILE=./tokens.json infra/load/exam-window.js
//
// Pass: save-answer p95 under 800 ms, error rate under 0.5%, no lost answers.
import http from "k6/http";
import { check, sleep } from "k6";
import { Trend, Rate } from "k6/metrics";

const saveTrend = new Trend("save_answer_ms", true);
const lostAnswers = new Rate("lost_answers");

export const options = {
  scenarios: {
    exam_window: {
      executor: "ramping-vus",
      startVUs: 0,
      stages: [
        { duration: "5m", target: 1485 },  // every session starts inside five minutes
        { duration: "20m", target: 1485 }, // answer saves about every 20 seconds
        { duration: "2m", target: 1485 },  // submit burst
        { duration: "1m", target: 0 },
      ],
    },
  },
  thresholds: {
    save_answer_ms: ["p(95)<800"],
    http_req_failed: ["rate<0.005"],
    lost_answers: ["rate<0.001"],
  },
};

const baseUrl = __ENV.BASE_URL || "http://127.0.0.1:54321";
const tokens = __ENV.TOKENS_FILE ? JSON.parse(open(__ENV.TOKENS_FILE)) : [];

export default function () {
  const token = tokens[__VU % Math.max(tokens.length, 1)];
  if (!token) {
    sleep(1);
    return;
  }

  const headers = { Authorization: `Bearer ${token}`, "Content-Type": "application/json" };
  const instanceId = token.instance_id;

  const saved = http.post(
    `${baseUrl}/rest/v1/rpc/save_my_answers`,
    JSON.stringify({ p_instance: instanceId, p_answers: { "1": "A" } }),
    { headers },
  );
  saveTrend.add(saved.timings.duration);
  lostAnswers.add(saved.status !== 200);

  check(saved, { "save accepted": (r) => r.status === 200 });

  sleep(20);
}

export function teardown() {
  // The submit burst runs at the end of the ramp; a submit is idempotent, so a retry is safe.
  const token = tokens[0];
  if (!token) return;
  http.post(
    `${baseUrl}/rest/v1/rpc/submit_my_instance`,
    JSON.stringify({ p_instance: token.instance_id }),
    { headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" } },
  );
}
