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

// Theme preset switcher (OLED Pure / Nord Frost / Mica / Dark / Adaptive)
const presetBtns = document.querySelectorAll('[data-set-preset]');
const presetMeta = document.getElementById('preset-meta');
presetBtns.forEach((btn) => {
  btn.addEventListener('click', () => {
    const preset = btn.getAttribute('data-set-preset');
    document.documentElement.setAttribute('data-preset', preset);
    if (presetMeta) presetMeta.textContent = `${btn.dataset.label} • Floating Nucleus`;
    presetBtns.forEach((b) => b.setAttribute('aria-pressed', String(b === btn)));
  });
});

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
