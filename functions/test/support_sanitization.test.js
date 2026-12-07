'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { _sanitizeGitHubField, _normalizeCategory, _verifyAppCheckHeader } = require('../src/support/index.js');

test('RT-01: neutralizes GitHub @mentions and @org/team mentions', () => {
  const out = _sanitizeGitHubField('Hello @octocat and @my-org/sec-team!');
  assert.equal(out.includes('@octocat'), false);
  assert.equal(out.includes('@my-org/sec-team'), false);
  assert.equal(out.includes('@\u200Boctocat'), true);
  assert.equal(out.includes('@\u200Bmy-org/sec-team'), true);
});

test('RT-01: escapes Markdown links/images and HTML tags', () => {
  const out = _sanitizeGitHubField('![px](https://evil.com) [click](https://phish.com) <script>alert(1)</script>');
  assert.equal(out.includes('<script>'), false);
  assert.equal(out.includes('&lt;script&gt;'), true);
  assert.equal(out.includes('\\[px\\]'), true);
  assert.equal(out.includes('\\[click\\]'), true);
});

test('RT-01: singleLine collapses newlines in metadata fields', () => {
  const out = _sanitizeGitHubField('1.0.0\n### Injected Heading', { singleLine: true });
  assert.equal(out.includes('\n'), false);
  assert.equal(out, '1.0.0 ### Injected Heading');
});

test('RT-01: normalizeCategory whitelists valid categories and falls back to Other', () => {
  assert.equal(_normalizeCategory('Login and registration'), 'Login and registration');
  assert.equal(_normalizeCategory('Bills and expenses'), 'Bills and expenses');
  assert.equal(_normalizeCategory('**Injected**\n@everyone'), 'Other');
  assert.equal(_normalizeCategory(''), 'Other');
});

test('RT-02: verifyAppCheckHeader rejects missing token outside emulator', async () => {
  const req = { get: () => '' };
  const res = await _verifyAppCheckHeader(req, { isEmulator: false });
  assert.deepEqual(res, {
    ok: false,
    status: 401,
    error: 'App Check verification required',
  });
});

test('RT-02: verifyAppCheckHeader allows missing token in emulator mode', async () => {
  const req = { get: () => '' };
  const res = await _verifyAppCheckHeader(req, { isEmulator: true });
  assert.deepEqual(res, { ok: true });
});

test('RT-02: verifyAppCheckHeader rejects invalid token', async () => {
  const req = { get: (h) => (h === 'X-Firebase-AppCheck' ? 'bad-token' : '') };
  const res = await _verifyAppCheckHeader(req, {
    isEmulator: false,
    verifyTokenFn: async () => {
      throw new Error('invalid');
    },
  });
  assert.deepEqual(res, {
    ok: false,
    status: 401,
    error: 'Invalid App Check token',
  });
});

test('RT-02: verifyAppCheckHeader accepts valid token', async () => {
  const req = { get: (h) => (h === 'X-Firebase-AppCheck' ? 'valid-token' : '') };
  const res = await _verifyAppCheckHeader(req, {
    isEmulator: false,
    verifyTokenFn: async (token) => ({ appId: 'app-1', token }),
  });
  assert.deepEqual(res, { ok: true });
});
