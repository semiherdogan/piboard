import { Keys, Thresholds } from './data.js';
import { focusByKey, h } from './dom.js';

let current = null;

export function closePopover() {
  current?.close();
}

function position(host, pop, anchor) {
  const hostRect = host.getBoundingClientRect();
  const rect = anchor instanceof Element
    ? anchor.getBoundingClientRect()
    : { left: anchor.x, right: anchor.x, top: anchor.y, bottom: anchor.y };
  const margin = Thresholds.popoverMarginPx;
  const width = pop.offsetWidth;
  const height = pop.offsetHeight;
  const left = Math.min(Math.max(rect.left - hostRect.left, margin), hostRect.width - width - margin);
  let top = rect.bottom - hostRect.top + margin;
  if (top + height > hostRect.height - margin) top = Math.max(margin, rect.top - hostRect.top - height - margin);
  pop.style.left = `${left}px`;
  pop.style.top = `${top}px`;
}

// Only one popover exists at a time; opening another closes the first.
export function openPopover({ host, anchor, content, label, role, restoreKey, initialFocus }) {
  closePopover();
  const restoreTo = document.activeElement;
  const pop = h('div', { class: 'popover', role, 'aria-label': label }, content);
  host.append(pop);
  position(host, pop, anchor);

  const close = () => {
    if (current?.pop !== pop) return;
    current = null;
    document.removeEventListener('pointerdown', onOutside, true);
    document.removeEventListener('keydown', onKey, true);
    pop.remove();
    if (restoreTo?.isConnected && restoreTo !== document.body) restoreTo.focus({ preventScroll: true });
    else focusByKey(host, restoreKey);
  };
  const onOutside = (e) => { if (!pop.contains(e.target)) close(); };
  const onKey = (e) => {
    if (e.key === Keys.ESCAPE) { e.preventDefault(); e.stopPropagation(); close(); }
    else if (e.key === Keys.TAB) close();
  };
  document.addEventListener('pointerdown', onOutside, true);
  document.addEventListener('keydown', onKey, true);
  current = { pop, close };
  (initialFocus?.(pop) ?? pop.querySelector('button'))?.focus({ preventScroll: true });
  return pop;
}

export function openMenu({ host, anchor, items, label, restoreKey }) {
  const buttons = items.map((item) => (item.separator
    ? h('div', { class: 'menu-sep', role: 'separator' })
    : h('button', {
      type: 'button',
      role: 'menuitem',
      class: `menu-item${item.destructive ? ' is-destructive' : ''}`,
      onClick: () => { closePopover(); item.onSelect(); },
    }, item.label)));
  const pop = openPopover({ host, anchor, content: buttons, label, role: 'menu', restoreKey });
  pop.addEventListener('keydown', (e) => {
    const entries = [...pop.querySelectorAll('button')];
    const at = entries.indexOf(document.activeElement);
    let next = null;
    if (e.key === Keys.ARROW_DOWN) next = entries[(at + 1) % entries.length];
    else if (e.key === Keys.ARROW_UP) next = entries[(at - 1 + entries.length) % entries.length];
    else if (e.key === Keys.HOME) next = entries[0];
    else if (e.key === Keys.END) next = entries[entries.length - 1];
    if (next) { e.preventDefault(); next.focus(); }
  });
}

export function openConfirm({ host, anchor, message, confirmLabel, onConfirm, restoreKey }) {
  const cancel = h('button', { type: 'button', class: 'btn-sm', onClick: () => closePopover() }, 'Cancel');
  const confirm = h('button', { type: 'button', class: 'btn-sm is-destructive', onClick: () => { closePopover(); onConfirm(); } }, confirmLabel);
  openPopover({
    host,
    anchor,
    content: h('div', { class: 'confirm' }, h('p', {}, message), h('div', { class: 'sheet-actions' }, cancel, confirm)),
    label: message,
    role: 'alertdialog',
    restoreKey,
    initialFocus: () => cancel,
  });
}
