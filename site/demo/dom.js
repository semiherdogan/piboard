import { Ids, Timings } from './data.js';

const ICON_VIEWBOX = '0 0 16 16';
const ICON_STROKE = 1.4;
const ICON_STROKE_BOLD = 2.4;
const REDUCED_MOTION_QUERY = '(prefers-reduced-motion: reduce)';
const circle = 'M8 1.8a6.2 6.2 0 1 0 0 12.4A6.2 6.2 0 0 0 8 1.8z';

const ICONS = {
  terminal: ['M2.5 3h11a1 1 0 0 1 1 1v8a1 1 0 0 1-1 1h-11a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z', 'M4.5 6.2l2 1.8-2 1.8', 'M8 10h3'],
  stop: [circle, 'M6.2 6.2h3.6v3.6H6.2z'],
  branch: ['M5 2.2a1.3 1.3 0 1 0 0 2.6 1.3 1.3 0 0 0 0-2.6z', 'M5 11.2a1.3 1.3 0 1 0 0 2.6 1.3 1.3 0 0 0 0-2.6z', 'M11 4.7a1.3 1.3 0 1 0 0 2.6 1.3 1.3 0 0 0 0-2.6z', 'M5 4.8v6.4', 'M11 7.3c0 2.2-2 2.7-6 3.2'],
  bubble: ['M2.5 3h11v7.5H8l-3 2.5v-2.5H2.5z', 'M5 6h6', 'M5 8.2h4'],
  chevronRight: ['M6 3.5L10.5 8 6 12.5'],
  chevronLeft: ['M10 3.5L5.5 8 10 12.5'],
  gear: ['M8 5.6a2.4 2.4 0 1 0 0 4.8 2.4 2.4 0 0 0 0-4.8z', 'M8 1.5v2M8 12.5v2M1.5 8h2M12.5 8h2M3.4 3.4l1.4 1.4M11.2 11.2l1.4 1.4M12.6 3.4l-1.4 1.4M4.8 11.2l-1.4 1.4'],
  warning: ['M8 2.2L14.2 13H1.8z', 'M8 6.5v3', 'M8 11.3v.2'],
  tray: ['M2 9l2-5.5h8L14 9v3.5H2z', 'M2 9h3.5l.8 1.5h3.4L10.5 9H14'],
  play: [circle, 'M6.5 5.4v5.2L11 8z'],
  pause: [circle, 'M6.6 5.8v4.4M9.4 5.8v4.4'],
  question: [circle, 'M6.3 6.4a1.8 1.8 0 1 1 2.5 1.7c-.5.3-.8.7-.8 1.3', 'M8 11.4v.2'],
  check: [circle, 'M5.4 8.2l1.8 1.8 3.4-3.6'],
  octagon: ['M5.2 1.8h5.6l3.4 3.4v5.6l-3.4 3.4H5.2L1.8 10.8V5.2z', 'M8 5v3.6', 'M8 10.6v.2'],
  ellipsis: { paths: ['M3.5 8h.01M8 8h.01M12.5 8h.01'], width: ICON_STROKE_BOLD },
  sidebar: ['M2 3h12v10H2z', 'M6 3v10'],
  agentPi: ['M8 2l5 3v6l-5 3-5-3V5z', 'M8 7.6v.8'],
  agentOpenCode: ['M5.5 4.5L2 8l3.5 3.5', 'M10.5 4.5L14 8l-3.5 3.5', 'M9 3.5l-2 9'],
  agentClaude: ['M8 2.5v11', 'M3.2 5.2l9.6 5.6', 'M12.8 5.2l-9.6 5.6'],
  keyboard: ['M1.8 4h12.4v8H1.8z', 'M4 6.5h.01M6.7 6.5h.01M9.3 6.5h.01M12 6.5h.01M5 9.5h6'],
  person: ['M8 2.4a2.6 2.6 0 1 0 0 5.2 2.6 2.6 0 0 0 0-5.2z', 'M2.8 13.6c.4-2.6 2.6-4 5.2-4s4.8 1.4 5.2 4'],
  textformat: ['M3 12L7 3l4 9', 'M4.4 9h5.2', 'M12 6.5v5.5'],
};

export function icon(name) {
  const def = ICONS[name];
  const paths = Array.isArray(def) ? def : def.paths;
  const width = Array.isArray(def) ? ICON_STROKE : def.width;
  // The HTML parser puts inline svg in the right namespace; the path data is a trusted constant.
  const template = document.createElement('template');
  template.innerHTML = `<svg viewBox="${ICON_VIEWBOX}" fill="none" stroke="currentColor" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${paths.map((d) => `<path d="${d}"/>`).join('')}</svg>`;
  return template.content.firstElementChild;
}

// Attributes starting with "on" become listeners; null and false attributes and children are skipped, nested child arrays flattened.
export function h(tag, attrs = {}, ...children) {
  const el = document.createElement(tag);
  for (const [key, value] of Object.entries(attrs)) {
    if (value === null || value === undefined || value === false) continue;
    if (key.startsWith('on')) el.addEventListener(key.slice(2).toLowerCase(), value);
    else if (key === 'class') el.className = value;
    else if (value === true) el.setAttribute(key, '');
    else el.setAttribute(key, String(value));
  }
  for (const child of children.flat(Infinity)) {
    if (child === null || child === undefined || child === false) continue;
    el.append(child instanceof Node ? child : document.createTextNode(String(child)));
  }
  return el;
}

export const prefersReducedMotion = () => window.matchMedia(REDUCED_MOTION_QUERY).matches;

let liveRegion = null;
let liveTimer = 0;

export function mountLiveRegion(parent) {
  liveRegion = h('div', { id: Ids.live, class: 'visually-hidden', 'aria-live': 'polite', role: 'status' });
  parent.append(liveRegion);
}

export function announce(message) {
  if (!liveRegion) return;
  liveRegion.textContent = message;
  clearTimeout(liveTimer);
  liveTimer = setTimeout(() => { liveRegion.textContent = ''; }, Timings.announceClearMs);
}

const FOCUS_KEY = 'data-focus-key';

export function focusKeyOf(el) {
  return el?.closest?.(`[${FOCUS_KEY}]`)?.getAttribute(FOCUS_KEY) ?? null;
}

export function focusByKey(root, key) {
  if (!key) return false;
  const target = [...root.querySelectorAll(`[${FOCUS_KEY}]`)].find((el) => el.getAttribute(FOCUS_KEY) === key);
  target?.focus({ preventScroll: true });
  return Boolean(target);
}

// Focuses the first key in `keys` that resolves to an enabled control under `root`.
export function focusFirstEnabled(root, keys) {
  const keyed = [...root.querySelectorAll(`[${FOCUS_KEY}]`)];
  for (const key of keys) {
    const target = keyed.find((el) => el.getAttribute(FOCUS_KEY) === key && !el.disabled);
    if (target) {
      target.focus({ preventScroll: true });
      return true;
    }
  }
  return false;
}

// Re-renders a subtree and puts focus back on the element carrying the same focus key.
export function renderKeepingFocus(host, render) {
  const active = document.activeElement;
  const key = host.contains(active) ? focusKeyOf(active) : null;
  render();
  if (key) focusByKey(host, key);
}
