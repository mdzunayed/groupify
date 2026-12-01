import assert from "node:assert/strict";
import { test } from "node:test";

import { allowLocalWebHttp, apiBaseUrl } from "../src/lib/api-base-url.ts";

test("only explicit local web development may use a loopback HTTP API", () => {
  for (const host of ["127.0.0.1", "localhost", "[::1]"]) {
    const value = `http://${host}:3000/api/`;
    assert.equal(apiBaseUrl(value), null);
    assert.equal(apiBaseUrl(value, true), `http://${host}:3000/api`);
  }
  for (const value of ["http://192.168.1.2:3000", "http://groupify.example:3000", "http://127.0.0.1.evil.example:3000",
    "http://user:password@localhost:3000", "http://localhost:3000?token=secret", "http://localhost:3000#secret", "not a URL"]) {
    assert.equal(apiBaseUrl(value, true), null);
  }
  assert.equal(apiBaseUrl("https://api.groupify.example/path/"), "https://api.groupify.example/path");
  const previous = process.env.NODE_ENV;
  try {
    process.env.NODE_ENV = "development";
    assert.equal(allowLocalWebHttp("web"), true);
    assert.equal(allowLocalWebHttp("android"), false);
    process.env.NODE_ENV = "production";
    assert.equal(allowLocalWebHttp("web"), false);
  } finally {
    if (previous === undefined) delete process.env.NODE_ENV;
    else process.env.NODE_ENV = previous;
  }
});
