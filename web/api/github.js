const REPO_OWNER = 'paithon5959';
const REPO_NAME = 'paithosh';
const REPO_BRANCH = 'master';
const API_BASE = `https://api.github.com/repos/${REPO_OWNER}/${REPO_NAME}`;

const ENDPOINTS = {
  modules: `${API_BASE}/contents/modules?ref=${REPO_BRANCH}`,
  commit: `${API_BASE}/commits/${REPO_BRANCH}`,
  commits: `${API_BASE}/commits?sha=${REPO_BRANCH}&per_page=15`,
  release: `${API_BASE}/releases/latest`,
  tags: `${API_BASE}/tags?per_page=1`,
};

export default async function handler(req, res) {
  const type = typeof req.query?.type === 'string' ? req.query.type : '';
  const targetUrl = ENDPOINTS[type];

  if (!targetUrl) {
    res.status(400).json({ error: 'Invalid type parameter' });
    return;
  }

  const headers = {
    Accept: 'application/vnd.github+json',
    'User-Agent': 'paithosh-web',
  };

  if (process.env.GITHUB_TOKEN) {
    headers.Authorization = `Bearer ${process.env.GITHUB_TOKEN}`;
  }

  try {
    const upstream = await fetch(targetUrl, { headers });
    const text = await upstream.text();

    if (upstream.ok) {
      res.setHeader('Cache-Control', 'public, s-maxage=300, stale-while-revalidate=600');
    } else {
      res.setHeader('Cache-Control', 'public, s-maxage=30');
    }

    res.setHeader('Content-Type', upstream.headers.get('content-type') || 'application/json; charset=utf-8');
    res.status(upstream.status).send(text);
  } catch (err) {
    res.status(502).json({ error: 'Failed to reach GitHub API', detail: err?.message || 'Unknown error' });
  }
}
