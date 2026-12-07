'use strict';

const admin = require('firebase-admin');
const { onRequest } = require('firebase-functions/v2/https');
const { defineSecret } = require('firebase-functions/params');

const githubIssueToken = defineSecret('GITHUB_ISSUE_TOKEN');

const CATEGORY_LABELS = {
  'Login and registration': ['support', 'auth'],
  'Bills and expenses': ['support', 'bills-expenses'],
  'Notifications': ['support', 'notifications'],
  'App performance': ['support', 'performance'],
  'Synchronization': ['support', 'sync'],
  'Account and security': ['support', 'security'],
  'Other': ['support'],
};

function sanitizeGitHubField(value, { singleLine = false } = {}) {
  let out = String(value || '');
  if (singleLine) {
    out = out.replace(/[\r\n]+/g, ' ').trim();
  }
  // Neutralize GitHub @mentions so user input cannot ping arbitrary users/teams.
  out = out.replace(/(^|[^a-zA-Z0-9_`])@([a-zA-Z0-9-]+(?:\/[a-zA-Z0-9-]+)?)/g, '$1@\u200B$2');
  // Escape HTML tags and Markdown link/image brackets to prevent tracking pixels and phishing links.
  out = out
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/\[/g, '\\[')
    .replace(/\]/g, '\\]');
  return out;
}

function normalizeCategory(rawCategory) {
  return Object.prototype.hasOwnProperty.call(CATEGORY_LABELS, rawCategory)
    ? rawCategory
    : 'Other';
}

async function verifyAppCheckHeader(
  req,
  {
    isEmulator = process.env.FUNCTIONS_EMULATOR === 'true',
    verifyTokenFn = (token) => admin.appCheck().verifyToken(token),
  } = {},
) {
  const appCheckToken = (req.get('X-Firebase-AppCheck') || '').trim();
  if (!appCheckToken) {
    if (isEmulator) {
      return { ok: true };
    }
    return { ok: false, status: 401, error: 'App Check verification required' };
  }
  try {
    await verifyTokenFn(appCheckToken);
    return { ok: true };
  } catch {
    return { ok: false, status: 401, error: 'Invalid App Check token' };
  }
}

const RATE_LIMIT_WINDOW_MS = 60 * 60 * 1000;
const RATE_LIMIT_MAX = 5;

async function checkAndRecordRateLimit(db, uid, now) {
  const ref = db.collection('users').doc(uid).collection('supportRateLimit').doc('state');
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const prev = snap.exists && Array.isArray(snap.data()?.timestamps) ? snap.data().timestamps : [];
    const active = prev.filter((t) => typeof t === 'number' && now - t < RATE_LIMIT_WINDOW_MS);
    if (active.length >= RATE_LIMIT_MAX) {
      return false;
    }
    active.push(now);
    tx.set(ref, { timestamps: active }, { merge: true });
    return true;
  });
}

function sanitizeText(value, maxLen) {
  if (typeof value !== 'string') return '';
  return value
    .replace(/Bearer\s+[A-Za-z0-9\-._~+/]+=*/gi, 'Bearer [REDACTED]')
    .replace(/\beyJ[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_]+\b/g, '[REDACTED_JWT]')
    .replace(/gh[pousr]_[A-Za-z0-9_]{20,}/g, '[REDACTED_TOKEN]')
    .replace(/github_pat_[A-Za-z0-9_]{20,}/g, '[REDACTED_TOKEN]')
    .replace(/AIza[0-9A-Za-z\-_]{35}/g, '[REDACTED_API_KEY]')
    .replace(/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '[REDACTED_EMAIL]')
    .replace(/(?:\+91[\s-]?)?[6-9]\d{9}\b/g, '[REDACTED_PHONE]')
    .replace(/\b(password|otp|pin)\s*[:=]\s*\S+/gi, '$1=[REDACTED]')
    .replace(/([\[\]()@#])/g, '\\$1')
    .trim()
    .slice(0, maxLen);
}

exports.createSupportIssue = onRequest(
  { secrets: [githubIssueToken], cors: true },
  async (req, res) => {
    if (req.method !== 'POST') {
      res.status(405).json({ error: 'Method not allowed' });
      return;
    }

    const authHeader = req.get('Authorization') || '';
    if (!authHeader.startsWith('Bearer ')) {
      res.status(401).json({ error: 'Authentication required' });
      return;
    }

    let uid;
    try {
      if (admin.apps.length === 0) admin.initializeApp();
      const decoded = await admin.auth().verifyIdToken(authHeader.slice(7), true);
      uid = decoded.uid;
    } catch {
      res.status(401).json({ error: 'Invalid authentication token' });
      return;
    }

    const appCheckResult = await verifyAppCheckHeader(req);
    if (!appCheckResult.ok) {
      res.status(appCheckResult.status).json({ error: appCheckResult.error });
      return;
    }

    const body = req.body || {};
    const title = sanitizeGitHubField(sanitizeText(body.title, 120), { singleLine: true });
    const category = normalizeCategory(sanitizeText(body.category, 60));
    const description = sanitizeGitHubField(sanitizeText(body.description, 4000));
    const appVersion = sanitizeGitHubField(sanitizeText(body.appVersion, 40), { singleLine: true });
    const deviceInfo = sanitizeGitHubField(sanitizeText(body.deviceInfo, 200), { singleLine: true });

    if (title.length < 5 || description.length < 15) {
      res.status(400).json({ error: 'Title and detailed description are required.' });
      return;
    }

    const now = Date.now();
    const allowed = await checkAndRecordRateLimit(admin.firestore(), uid, now);
    if (!allowed) {
      res.status(429).json({ error: 'Rate limit exceeded. Please try again later.' });
      return;
    }

    const labels = CATEGORY_LABELS[category] || CATEGORY_LABELS.Other;
    const token = githubIssueToken.value();
    if (!token) {
      res.status(503).json({ error: 'Support issue integration is not configured.' });
      return;
    }

    const issueBody = [
      `**Category:** ${category || 'Other'}`,
      `**App Version:** ${appVersion || 'unknown'}`,
      `**Device / Android:** ${deviceInfo || 'unknown'}`,
      '',
      '### Description',
      description,
    ]
      .filter(Boolean)
      .join('\n');

    try {
      const ghRes = await fetch('https://api.github.com/repos/rabit001/parchipocket/issues', {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          Accept: 'application/vnd.github+json',
          'Content-Type': 'application/json',
          'User-Agent': 'ParchiPocket-Support-Bot',
        },
        body: JSON.stringify({ title, body: issueBody, labels }),
      });

      if (!ghRes.ok) {
        res.status(502).json({ error: 'Failed to create GitHub issue.' });
        return;
      }

      const created = await ghRes.json();
      res.status(201).json({
        issueNumber: created.number,
        issueUrl: created.html_url,
      });
    } catch {
      res.status(502).json({ error: 'Failed to reach GitHub Issues API.' });
    }
  },
);

exports._sanitizeGitHubField = sanitizeGitHubField;
exports._normalizeCategory = normalizeCategory;
exports._verifyAppCheckHeader = verifyAppCheckHeader;
