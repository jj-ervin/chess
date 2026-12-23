import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { setTimeout as delay } from "node:timers/promises";
import { JSDOM } from "jsdom";
import { runAction } from "../worker/actions.js";
import { database, fakeEngine } from "./support.mjs";

async function waitFor(check) {
  for (let i = 0; i < 100; i++) {
    if (check()) return;
    await delay(5);
  }
  throw new Error("The conversation UI did not reach the expected state");
}

async function fixture(t, { failMessage = false } = {}) {
  const db = database(),
    calls = [];
  const html = readFileSync(
    new URL("../worker/board.html", import.meta.url),
    "utf8",
  ).replace('<script type="module">', "<script>");
  const dom = new JSDOM(html, {
    url: "https://chess.test",
    runScripts: "dangerously",
    beforeParse(window) {
      const host = {
        postMessage(message) {
          calls.push(message);
          queueMicrotask(async () => {
            let result = {},
              error;
            try {
              if (message.method === "ui/initialize")
                result = { hostContext: {}, hostCapabilities: {} };
              if (message.method === "tools/call")
                result = {
                  structuredContent: await runAction(
                    db,
                    message.params.name,
                    message.params.arguments,
                    fakeEngine,
                  ),
                };
              if (message.method === "ui/message" && failMessage)
                error = { message: "Message delivery failed" };
              if (message.id !== undefined) {
                const event = new window.MessageEvent("message", {
                  data: {
                    jsonrpc: "2.0",
                    id: message.id,
                    ...(error ? { error } : { result }),
                  },
                });
                Object.defineProperty(event, "source", { value: host });
                window.dispatchEvent(event);
              }
            } catch (failure) {
              const event = new window.MessageEvent("message", {
                data: {
                  jsonrpc: "2.0",
                  id: message.id,
                  error: { message: failure.message },
                },
              });
              Object.defineProperty(event, "source", { value: host });
              window.dispatchEvent(event);
            }
          });
        },
      };
      Object.defineProperty(window, "parent", { value: host });
    },
  });
  t.after(() => {
    dom.window.close();
    db.close();
  });
  const document = dom.window.document;
  await waitFor(
    () =>
      document.querySelectorAll(".square").length === 64 &&
      !document.querySelector("#ask").disabled,
  );
  return { document, calls, window: dom.window };
}

test("a question sends its own words immediately to the active chat", async (t) => {
  const { document, calls, window } = await fixture(t);
  document.querySelector("#question").value =
    "What am I trying to achieve with these knights?";
  document
    .querySelector("#coach-form")
    .dispatchEvent(new window.Event("submit", { cancelable: true }));
  await waitFor(() => calls.some((call) => call.method === "ui/message"));
  const sent = calls.find((call) => call.method === "ui/message");
  assert.equal(
    sent.params.content[0].text,
    "What am I trying to achieve with these knights?",
  );
  assert.equal(sent.params._meta["openai/message"].target, "active");
  assert.equal(
    calls.some(
      (call) =>
        call.method === "tools/call" && call.params.name === "analyze_position",
    ),
    false,
  );
  await waitFor(() => document.querySelector("#question").value === "");
});

test("Enter asks the coach and failed delivery preserves the question", async (t) => {
  const { document, calls, window } = await fixture(t, { failMessage: true });
  const question = document.querySelector("#question");
  question.value = "Could we try a different plan?";
  question.dispatchEvent(
    new window.KeyboardEvent("keydown", {
      key: "Enter",
      bubbles: true,
      cancelable: true,
    }),
  );
  await waitFor(() =>
    document
      .querySelector("#coach-status")
      .textContent.includes("Message delivery failed"),
  );
  assert.equal(question.value, "Could we try a different plan?");
  assert.equal(calls.filter((call) => call.method === "ui/message").length, 1);
});

test("automatic coaching preserves an unfinished question", async (t) => {
  const { document, calls } = await fixture(t);
  document.querySelector("#auto").checked = true;
  document.querySelector("#question").value = "My unfinished question";
  document.querySelector('[data-square="g1"]').click();
  document.querySelector('[data-square="f3"]').click();
  await waitFor(() => calls.some((call) => call.method === "ui/message"));
  const sent = calls.find((call) => call.method === "ui/message");
  assert.match(sent.params.content[0].text, /I played Nf3/);
  assert.doesNotMatch(sent.params.content[0].text, /unfinished/);
  assert.equal(
    document.querySelector("#question").value,
    "My unfinished question",
  );
});

test("Shift Enter keeps a multiline draft without submitting it", async (t) => {
  const { document, calls, window } = await fixture(t);
  document
    .querySelector("#question")
    .dispatchEvent(
      new window.KeyboardEvent("keydown", {
        key: "Enter",
        shiftKey: true,
        bubbles: true,
        cancelable: true,
      }),
    );
  await delay(10);
  assert.equal(
    calls.some((call) => call.method === "ui/message"),
    false,
  );
});
