// Island live clock (24h HH:MM)
const clockEl = document.getElementById('island-clock');
if (clockEl) {
  const fmt = new Intl.DateTimeFormat([], { hour: '2-digit', minute: '2-digit', hour12: false });
  const tick = () => {
    const now = new Date();
    clockEl.textContent = fmt.format(now);
    clockEl.dateTime = now.toISOString();
  };
  tick();
  setInterval(tick, 15_000);
}

// Copy button via Invoker Commands (--copy) with fallback
const timers = new WeakMap();
let lastMessage = '';

function report(button, ok) {
  const tip = button.nextElementSibling;
  clearTimeout(timers.get(button));
  button.removeAttribute('data-copied');
  button.removeAttribute('data-failed');

  let message = ok ? 'Copied' : 'Copy failed';
  if (message === lastMessage) message += '\u00A0';
  lastMessage = message;

  tip.textContent = '';
  void button.offsetWidth;
  button.setAttribute(ok ? 'data-copied' : 'data-failed', '');
  requestAnimationFrame(() => {
    tip.textContent = message;
  });

  timers.set(button, setTimeout(() => {
    button.removeAttribute('data-copied');
    button.removeAttribute('data-failed');
    tip.textContent = '';
  }, 2000));
}

async function copy(button, target) {
  const text = target.innerText.trim();
  if (!text) return;
  try {
    await navigator.clipboard.writeText(text);
    report(button, true);
  } catch {
    report(button, false);
  }
}

if ('CommandEvent' in window) {
  document.addEventListener('command', (event) => {
    if (event.command === '--copy') copy(event.source, event.target);
  }, true);
} else {
  document.addEventListener('click', (event) => {
    if (event.defaultPrevented) return;
    const button = event.target.closest('button[command="--copy"]');
    if (!button) return;
    const target = document.getElementById(button.getAttribute('commandfor'));
    if (target) copy(button, target);
  });
}

// Dynamic GitHub repo data (modules, latest commit, latest release changelog)
const REPO_OWNER = 'paithon5959';
const REPO_NAME = 'paithosh';
const REPO_BRANCH = 'master';
const API_BASE = `https://api.github.com/repos/${REPO_OWNER}/${REPO_NAME}`;
const RAW_BASE = `https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/${REPO_BRANCH}`;

async function fetchGitHub(type, fallbackPath) {
  try {
    const proxyRes = await fetch(`/api/github?type=${encodeURIComponent(type)}`);
    if (proxyRes.ok || proxyRes.status === 404) return proxyRes;
  } catch {
    // Fallback to direct GitHub API when running outside Vercel (e.g. local static server)
  }
  return fetch(`${API_BASE}${fallbackPath}`);
}

const MODULE_ICONS = {
  music: '<path d="M 9 18 L 9 5 L 21 3 L 21 16"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/>',
  chess: '<path d="M 8 20 L 16 20 M 9 17 L 15 17 L 14 10 L 16 7 L 13 4 L 11 4 L 8 7 L 10 10 Z"/>',
  default: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>'
};

function esc(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function formatDate(iso) {
  if (!iso) return '';
  try {
    return new Intl.DateTimeFormat(undefined, {
      year: 'numeric',
      month: 'short',
      day: 'numeric'
    }).format(new Date(iso));
  } catch {
    return iso.slice(0, 10);
  }
}

function renderInlineMarkdown(text) {
  const codeTokens = [];
  let s = esc(text).replace(/`([^`]+)`/g, (_, code) => {
    const idx = codeTokens.length;
    codeTokens.push(`<code>${code}</code>`);
    return `\u0000CODE${idx}\u0000`;
  });

  s = s.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
  s = s.replace(/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/g, '<a href="$2" target="_blank" rel="noopener noreferrer">$1</a>');
  s = s.replace(/(^|[\s(])(https?:\/\/[^\s<)]+)/g, '$1<a href="$2" target="_blank" rel="noopener noreferrer">$2</a>');

  return s.replace(/\u0000CODE(\d+)\u0000/g, (_, idx) => codeTokens[Number(idx)]);
}

function renderMarkdown(md) {
  const lines = String(md || '').replace(/\r\n/g, '\n').split('\n');
  const out = [];
  const listStack = [];

  const closeLists = (targetIndent = -1) => {
    while (listStack.length && listStack[listStack.length - 1] > targetIndent) {
      out.push('</li></ul>');
      listStack.pop();
    }
  };

  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed) {
      closeLists(-1);
      continue;
    }

    const heading = trimmed.match(/^(#{2,4})\s+(.+)$/);
    if (heading) {
      closeLists(-1);
      const level = heading[1].length;
      out.push(`<h${level}>${renderInlineMarkdown(heading[2])}</h${level}>`);
      continue;
    }

    const listMatch = rawLine.match(/^(\s*)[-*]\s+(.+)$/);
    if (listMatch) {
      const indent = listMatch[1].length;
      const content = renderInlineMarkdown(listMatch[2]);
      if (!listStack.length || indent > listStack[listStack.length - 1]) {
        out.push('<ul><li>' + content);
        listStack.push(indent);
      } else {
        closeLists(indent);
        if (listStack.length && listStack[listStack.length - 1] === indent) {
          out.push('</li><li>' + content);
        } else {
          out.push('<ul><li>' + content);
          listStack.push(indent);
        }
      }
      continue;
    }

    closeLists(-1);
    out.push(`<p>${renderInlineMarkdown(trimmed)}</p>`);
  }

  closeLists(-1);
  return out.join('');
}

async function loadModules() {
  const grid = document.getElementById('modules-grid');
  const countEl = document.getElementById('apps-count');
  if (!grid) return;

  try {
    const res = await fetchGitHub('modules', `/contents/modules?ref=${REPO_BRANCH}`);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const entries = await res.json();
    const dirs = entries.filter((e) => e.type === 'dir');

    const modules = (await Promise.all(
      dirs.map(async (dir) => {
        try {
          const mRes = await fetch(`${RAW_BASE}/modules/${encodeURIComponent(dir.name)}/module.json`);
          if (!mRes.ok) return null;
          const data = await mRes.json();
          return { dir: dir.name, ...data };
        } catch {
          return null;
        }
      })
    )).filter(Boolean);

    if (!modules.length) return;

    if (countEl) {
      countEl.textContent = `${modules.length} module${modules.length === 1 ? '' : 's'}`;
    }

    grid.innerHTML = modules.map((m) => {
      const iconPaths = MODULE_ICONS[m.icon] || MODULE_ICONS.default;
      const dims = m.island?.preferredWidth && m.island?.preferredHeight
        ? `${m.island.preferredWidth}×${m.island.preferredHeight}`
        : 'Dynamic';
      const attach = m.island?.attachable ? 'Island' : 'Standalone';
      const sourceUrl = `https://github.com/${REPO_OWNER}/${REPO_NAME}/tree/${REPO_BRANCH}/modules/${encodeURIComponent(m.dir)}`;
      return `
        <article class="module-card">
          <div class="module-head">
            <div class="module-icon-well" aria-hidden="true">
              <svg class="icon" viewBox="0 0 24 24">${iconPaths}</svg>
            </div>
            <div class="module-title-wrap">
              <div class="module-title-row">
                <h3 class="module-name">${esc(m.name || m.dir)}</h3>
                ${m.category ? `<span class="module-badge">${esc(m.category)}</span>` : ''}
              </div>
              <span class="module-ver">v${esc(m.version || '1.0.0')} • modules/${esc(m.dir)}</span>
            </div>
          </div>
          <p class="module-desc">${esc(m.description || '')}</p>
          <div class="module-foot">
            <span class="module-meta">${esc(dims)} • ${esc(attach)}</span>
            <a class="module-link" href="${esc(sourceUrl)}" target="_blank" rel="noopener noreferrer">
              <span>Source</span>
              <svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M 18 13 L 18 19 C 18 20.1 17.1 21 16 21 L 5 21 C 3.9 21 3 20.1 3 19 L 3 8 C 3 6.9 3.9 6 5 6 L 11 6"/><polyline points="15 3 21 3 21 9"/><line x1="10" y1="14" x2="21" y2="3"/></svg>
            </a>
          </div>
        </article>`;
    }).join('');
  } catch {
    // Keep static fallback if GitHub API is unreachable
  }
}

async function loadLatestCommit() {
  const card = document.getElementById('commit-card');
  const meta = document.getElementById('commit-meta');
  if (!card) return;

  try {
    const res = await fetchGitHub('commit', `/commits/${REPO_BRANCH}`);
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const data = await res.json();
    const fullMsg = data.commit?.message || '';
    const [title, ...rest] = fullMsg.split('\n');
    const body = rest.join('\n').trim();
    const sha = (data.sha || '').slice(0, 7);
    const author = data.commit?.author?.name || data.author?.login || 'Unknown';
    const date = formatDate(data.commit?.author?.date);

    if (meta) meta.textContent = `${author} • ${date}`;
    card.innerHTML = `
      <div class="commit-head">
        <span class="commit-title">${esc(title)}</span>
        <a class="commit-sha" href="${esc(data.html_url)}" target="_blank" rel="noopener noreferrer">${esc(sha)}</a>
      </div>
      ${body ? `<pre class="commit-body">${esc(body)}</pre>` : ''}
      <div class="info-foot">
        <span class="meta">Branch: ${REPO_BRANCH}</span>
        <a class="module-link" href="${esc(data.html_url)}" target="_blank" rel="noopener noreferrer">
          <span>View commit</span>
          <svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M 18 13 L 18 19 C 18 20.1 17.1 21 16 21 L 5 21 C 3.9 21 3 20.1 3 19 L 3 8 C 3 6.9 3.9 6 5 6 L 11 6"/><polyline points="15 3 21 3 21 9"/><line x1="10" y1="14" x2="21" y2="3"/></svg>
        </a>
      </div>`;
  } catch {
    if (meta) meta.textContent = 'Unavailable';
    card.innerHTML = '<p class="hint">Could not load latest commit from GitHub.</p>';
  }
}

async function loadChangelog() {
  const card = document.getElementById('changelog-card');
  const ver = document.getElementById('changelog-version');
  if (!card) return;

  try {
    const res = await fetchGitHub('release', '/releases/latest');
    if (res.ok) {
      const rel = await res.json();
      const tag = rel.tag_name || rel.name || 'Latest';
      const date = formatDate(rel.published_at);
      if (ver) ver.textContent = date ? `${tag} • ${date}` : tag;
      card.innerHTML = `
        <div class="changelog-body">${renderMarkdown(rel.body || 'No release notes provided.')}</div>
        <div class="info-foot">
          <span class="meta">${esc(rel.name || tag)}</span>
          <a class="module-link" href="${esc(rel.html_url)}" target="_blank" rel="noopener noreferrer">
            <span>Release notes</span>
            <svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M 18 13 L 18 19 C 18 20.1 17.1 21 16 21 L 5 21 C 3.9 21 3 20.1 3 19 L 3 8 C 3 6.9 3.9 6 5 6 L 11 6"/><polyline points="15 3 21 3 21 9"/><line x1="10" y1="14" x2="21" y2="3"/></svg>
          </a>
        </div>`;
      return;
    }

    const tagRes = await fetchGitHub('tags', '/tags?per_page=1');
    if (!tagRes.ok) throw new Error(`HTTP ${tagRes.status}`);
    const tags = await tagRes.json();
    const latestTag = tags[0];
    if (!latestTag) throw new Error('No tags');

    if (ver) ver.textContent = latestTag.name;
    const tagUrl = `https://github.com/${REPO_OWNER}/${REPO_NAME}/releases/tag/${encodeURIComponent(latestTag.name)}`;
    card.innerHTML = `
      <p class="changelog-body">Latest tagged version is <strong>${esc(latestTag.name)}</strong>. No formal GitHub Release notes published yet.</p>
      <div class="info-foot">
        <span class="meta">Tag: ${esc(latestTag.name)}</span>
        <a class="module-link" href="${esc(tagUrl)}" target="_blank" rel="noopener noreferrer">
          <span>View tag</span>
          <svg class="icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M 18 13 L 18 19 C 18 20.1 17.1 21 16 21 L 5 21 C 3.9 21 3 20.1 3 19 L 3 8 C 3 6.9 3.9 6 5 6 L 11 6"/><polyline points="15 3 21 3 21 9"/><line x1="10" y1="14" x2="21" y2="3"/></svg>
        </a>
      </div>`;
  } catch {
    if (ver) ver.textContent = 'Unavailable';
    card.innerHTML = '<p class="hint">Could not load changelog from GitHub.</p>';
  }
}

loadModules();
loadLatestCommit();
loadChangelog();

// Settings window tab switcher (Page 2)
let activeTab = 'home';

function activateTab(tabName) {
  if (!tabName || tabName === activeTab) return;
  activeTab = tabName;
  document.querySelectorAll('.nav-row[data-tab]').forEach((btn) => {
    const active = btn.dataset.tab === tabName;
    btn.classList.toggle('is-active', active);
    btn.setAttribute('aria-selected', String(active));
  });
  document.querySelectorAll('.tab-panel[data-panel]').forEach((panel) => {
    panel.hidden = panel.dataset.panel !== tabName;
  });
}

document.addEventListener('click', (event) => {
  const tabTrigger = event.target.closest('[data-tab], [data-jump-tab], [data-nav-tab]');
  if (tabTrigger) {
    const targetTab = tabTrigger.dataset.tab || tabTrigger.dataset.jumpTab || tabTrigger.dataset.navTab;
    activateTab(targetTab);
  }

  const anchor = event.target.closest('a[href^="#"]');
  if (anchor) {
    const id = anchor.getAttribute('href').slice(1);
    const target = id ? document.getElementById(id) : null;
    if (target) {
      event.preventDefault();
      glideToPage(target.offsetTop);
    }
  }
});

// Elegant 2-page quartic ease-out scroll glide (replaces harsh native scroll-snap)
const pageHero = document.getElementById('top');
const pageWorkspace = document.getElementById('workspace');
const settingsPane = document.querySelector('.settings-pane');
const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
let glideRaf = 0;
let isGliding = false;
let currentPageIdx = 0;

function glideToPage(targetY) {
  if (reduceMotion.matches) {
    window.scrollTo(0, targetY);
    return;
  }
  cancelAnimationFrame(glideRaf);
  const startY = window.scrollY;
  const dist = targetY - startY;
  if (Math.abs(dist) < 2) return;

  isGliding = true;
  const duration = 640;
  const startTime = performance.now();

  const step = (now) => {
    const t = Math.min(1, (now - startTime) / duration);
    const eased = 1 - Math.pow(1 - t, 4);
    window.scrollTo(0, startY + dist * eased);
    if (t < 1) {
      glideRaf = requestAnimationFrame(step);
    } else {
      isGliding = false;
    }
  };
  glideRaf = requestAnimationFrame(step);
}

if (pageHero && pageWorkspace) {
  const observer = new IntersectionObserver((entries) => {
    entries.forEach((entry) => {
      if (entry.target === pageWorkspace) {
        pageWorkspace.classList.toggle('is-inview', entry.isIntersecting);
        if (entry.intersectionRatio > 0.5) currentPageIdx = 1;
      } else if (entry.target === pageHero && entry.intersectionRatio > 0.5) {
        currentPageIdx = 0;
      }
    });
  }, { threshold: [0.25, 0.5] });

  observer.observe(pageHero);
  observer.observe(pageWorkspace);

  window.addEventListener('wheel', (event) => {
    if (window.innerWidth <= 820 || reduceMotion.matches) return;
    if (Math.abs(event.deltaY) < 8) return;

    // Allow inner settings-pane scrolling when it has overflow
    if (currentPageIdx === 1 && settingsPane && settingsPane.contains(event.target)) {
      const atTop = settingsPane.scrollTop <= 0;
      const atBottom = settingsPane.scrollTop + settingsPane.clientHeight >= settingsPane.scrollHeight - 1;
      if ((event.deltaY > 0 && !atBottom) || (event.deltaY < 0 && !atTop)) return;
    }

    event.preventDefault();
    if (isGliding) return;

    if (event.deltaY > 0 && currentPageIdx === 0) {
      currentPageIdx = 1;
      glideToPage(pageWorkspace.offsetTop);
    } else if (event.deltaY < 0 && currentPageIdx === 1) {
      currentPageIdx = 0;
      glideToPage(0);
    }
  }, { passive: false });
}

// Interactive Hero Logo (rubber-band drag + bounce, click pulse + shell SFX; prevents native image drag)
const logoWrap = document.getElementById('hero-logo-wrap');
const logoSfx = new Audio('./assets/sounds/icon-pop.wav');
logoSfx.preload = 'auto';
logoSfx.volume = 0.75;

function playLogoSfx() {
  const sfx = logoSfx.cloneNode();
  sfx.volume = logoSfx.volume;
  sfx.play().catch(() => {});
}

if (logoWrap) {
  let dragging = false;
  let startX = 0;
  let startY = 0;
  let moved = false;

  const setVars = (tx, ty, rx, ry, sc) => {
    logoWrap.style.setProperty('--tx', `${tx.toFixed(1)}px`);
    logoWrap.style.setProperty('--ty', `${ty.toFixed(1)}px`);
    logoWrap.style.setProperty('--rx', `${rx.toFixed(1)}deg`);
    logoWrap.style.setProperty('--ry', `${ry.toFixed(1)}deg`);
    logoWrap.style.setProperty('--sc', String(sc));
    logoWrap.style.setProperty('--glow-x', `${(tx * 0.6).toFixed(1)}px`);
    logoWrap.style.setProperty('--glow-y', `${(ty * 0.6).toFixed(1)}px`);
  };

  const resetLogo = () => {
    dragging = false;
    logoWrap.classList.remove('is-interacting', 'is-dragging');
    setVars(0, 0, 0, 0, 1);
  };

  logoWrap.addEventListener('dragstart', (e) => e.preventDefault());

  logoWrap.addEventListener('pointerdown', (e) => {
    if (e.button !== 0 || reduceMotion.matches) return;
    dragging = true;
    moved = false;
    startX = e.clientX;
    startY = e.clientY;
    logoWrap.setPointerCapture(e.pointerId);
    logoWrap.classList.add('is-interacting', 'is-dragging');
    setVars(0, 0, 0, 0, 0.96);
  });

  logoWrap.addEventListener('pointermove', (e) => {
    if (!dragging || reduceMotion.matches) return;
    const dx = e.clientX - startX;
    const dy = e.clientY - startY;
    if (Math.hypot(dx, dy) > 4) moved = true;
    const pullX = Math.tanh(dx / 120) * 36;
    const pullY = Math.tanh(dy / 120) * 36;
    setVars(pullX, pullY, -pullY * 0.28, pullX * 0.28, 0.98);
  });

  logoWrap.addEventListener('pointerup', () => {
    if (dragging && !moved) {
      playLogoSfx();
      logoWrap.classList.remove('is-pulsing');
      void logoWrap.offsetWidth;
      logoWrap.classList.add('is-pulsing');
      activateTab('home');
      if (pageWorkspace) glideToPage(pageWorkspace.offsetTop);
    }
    resetLogo();
  });

  logoWrap.addEventListener('pointercancel', resetLogo);
  logoWrap.addEventListener('pointerleave', () => {
    if (!dragging) resetLogo();
  });
}
