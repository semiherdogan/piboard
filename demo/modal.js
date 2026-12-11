import { Keys } from './data.js';
import { focusByKey, focusKeyOf, h } from './dom.js';
import { closePopover } from './popover.js';

const FOCUSABLE = 'button:not([disabled]), input:not([disabled]), select:not([disabled]), textarea:not([disabled]), a[href], [tabindex]:not([tabindex="-1"])';

let active = null;

// One modal at a time: a second call while one is open does nothing and returns null.
export function openModal({ host, layer, shell, content, labelledBy, wide, onRequestClose, initialFocus }) {
  if (active) return null;
  closePopover();
  const restoreTo = document.activeElement;
  const restoreKey = focusKeyOf(restoreTo);
  const dialog = h('div', {
    class: `sheet${wide ? ' is-wide' : ''}`, role: 'dialog', 'aria-modal': 'true', 'aria-labelledby': labelledBy, tabindex: '-1',
  }, content);
  const scrim = h('div', { class: 'scrim' }, dialog);
  const focusables = () => [...dialog.querySelectorAll(FOCUSABLE)].filter((el) => el.offsetParent !== null);

  scrim.addEventListener('keydown', (e) => {
    if (e.key === Keys.ESCAPE) {
      e.preventDefault();
      e.stopPropagation();
      onRequestClose();
    } else if (e.key === Keys.TAB) {
      const items = focusables();
      if (!items.length) { e.preventDefault(); return; }
      const first = items[0];
      const last = items[items.length - 1];
      const current = document.activeElement;
      if (!items.includes(current)) { e.preventDefault(); (e.shiftKey ? last : first).focus(); }
      else if (e.shiftKey && current === first) { e.preventDefault(); last.focus(); }
      else if (!e.shiftKey && current === last) { e.preventDefault(); first.focus(); }
    }
  });

  shell.inert = true;
  layer.append(scrim);
  (initialFocus?.(dialog) ?? focusables()[0] ?? dialog).focus({ preventScroll: true });

  // restoreFocus: false lets the caller place focus itself, for example in a view the sheet navigated to.
  const close = ({ restoreFocus = true } = {}) => {
    if (active?.scrim !== scrim) return;
    active = null;
    scrim.remove();
    shell.inert = false;
    if (!restoreFocus) return;
    if (restoreTo?.isConnected && restoreTo !== document.body) restoreTo.focus({ preventScroll: true });
    else if (!focusByKey(host, restoreKey)) host.focus({ preventScroll: true });
  };
  active = { scrim, close };
  return { close, dialog };
}
