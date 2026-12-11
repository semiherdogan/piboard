import { Keys } from './data.js';
import { h } from './dom.js';

export function switchControl({ label, checked = false, onChange }) {
  const el = h('button', { type: 'button', class: 'switch', role: 'switch', 'aria-checked': String(checked), 'aria-label': label });
  el.addEventListener('click', () => {
    const next = el.getAttribute('aria-checked') !== String(true);
    el.setAttribute('aria-checked', String(next));
    onChange?.(next);
  });
  return el;
}

export function segmented({ label, options, value, onChange }) {
  const buttons = options.map((option) => h('button', {
    type: 'button', role: 'radio', 'aria-checked': String(option.value === value), tabindex: option.value === value ? '0' : '-1', 'data-value': option.value,
  }, option.label));
  const group = h('div', { class: 'segmented', role: 'radiogroup', 'aria-label': label }, buttons);
  const select = (button) => {
    buttons.forEach((b) => {
      const on = b === button;
      b.setAttribute('aria-checked', String(on));
      b.tabIndex = on ? 0 : -1;
    });
    button.focus();
    onChange?.(button.dataset.value);
  };
  group.addEventListener('click', (e) => {
    const button = e.target.closest('button');
    if (button) select(button);
  });
  group.addEventListener('keydown', (e) => {
    const at = buttons.indexOf(document.activeElement);
    if (at < 0) return;
    if (e.key === Keys.ARROW_RIGHT || e.key === Keys.ARROW_DOWN) { e.preventDefault(); select(buttons[(at + 1) % buttons.length]); }
    else if (e.key === Keys.ARROW_LEFT || e.key === Keys.ARROW_UP) { e.preventDefault(); select(buttons[(at - 1 + buttons.length) % buttons.length]); }
  });
  return group;
}

export function selectControl({ label, options, value, onChange }) {
  const el = h('select', { class: 'select', 'aria-label': label },
    options.map((option) => h('option', { value: option.value, selected: option.value === value }, option.label)));
  el.addEventListener('change', () => onChange?.(el.value));
  return el;
}

export function textInput({ label, value = '', placeholder = '' }) {
  return h('input', { type: 'text', class: 'text-input', 'aria-label': label, value, placeholder, spellcheck: 'false' });
}
