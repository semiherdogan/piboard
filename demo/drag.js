import { Keys, PointerKind, Thresholds, Timings } from './data.js';
import { prefersReducedMotion } from './dom.js';

const FLIP_EASING = 'cubic-bezier(0.2, 0.9, 0.3, 1)';
const PLACEHOLDER_CLASS = 'is-placeholder';
const GHOST_CLASS = 'is-ghost';
const DRAGGING_CLASS = 'is-dragging';
const MAIN_BUTTON = 0;
const NO_BUTTONS = 0;

// Pointer drag and drop for board cards and sidebar projects; the dragged element is the placeholder, a clone is the ghost.
export function createDragController(options) {
  const {
    root, host, itemSelector, zoneSelector, listSelector, excludeSelector, handleSelector, scrollSelector,
    keyOf, zoneKeyOf, onDrop, onIdle,
  } = options;

  let pending = null;
  let drag = null;
  let settling = false;
  let frame = 0;
  let latest = { x: 0, y: 0 };
  let suppressClick = false;

  const listOf = (zone) => (listSelector ? zone.querySelector(listSelector) : null) ?? zone;
  const itemsIn = (list) => [...list.children].filter((el) => el.matches(itemSelector));
  const isBusy = () => Boolean(pending || drag || settling);

  function cancelPending() {
    if (!pending) return;
    clearTimeout(pending.timer);
    pending = null;
    if (!isBusy()) onIdle?.();
  }

  function onPointerDown(e) {
    if (drag || settling || !e.isPrimary) return;
    // A press whose release never arrived (focus left the window) must not block the next one.
    cancelPending();
    if (e.pointerType === PointerKind.MOUSE && e.button !== MAIN_BUTTON) return;
    const item = e.target.closest(itemSelector);
    if (!item || !root.contains(item)) return;
    if (excludeSelector && e.target.closest(excludeSelector)) return;
    if (handleSelector && !e.target.closest(handleSelector)) return;
    pending = { pointerId: e.pointerId, pointerType: e.pointerType, item, startX: e.clientX, startY: e.clientY, x: e.clientX, y: e.clientY, timer: 0 };
    // Touch waits for a press-and-hold so a swipe still scrolls the board.
    if (e.pointerType === PointerKind.TOUCH) {
      pending.timer = setTimeout(() => beginDrag(pending.x, pending.y), Timings.touchHoldMs);
    }
  }

  function beginDrag(x, y) {
    if (!pending) return;
    const { item, pointerId } = pending;
    clearTimeout(pending.timer);
    pending = null;
    if (!item.isConnected) { onIdle?.(); return; }
    const rect = item.getBoundingClientRect();
    const zone = item.closest(zoneSelector);
    const originIndex = itemsIn(listOf(zone)).indexOf(item);
    try { root.setPointerCapture(pointerId); } catch { /* the pointer is already gone */ }
    const ghost = item.cloneNode(true);
    ghost.removeAttribute('id');
    ghost.removeAttribute('tabindex');
    ghost.removeAttribute('data-focus-key');
    ghost.setAttribute('aria-hidden', 'true');
    ghost.inert = true;
    ghost.classList.add(GHOST_CLASS);
    ghost.style.width = `${rect.width}px`;
    ghost.style.height = `${rect.height}px`;
    host.append(ghost);
    item.classList.add(PLACEHOLDER_CLASS);
    host.classList.add(DRAGGING_CLASS);
    drag = { pointerId, item, ghost, grabX: x - rect.left, grabY: y - rect.top, originZone: zone, originIndex, zone, index: originIndex };
    latest = { x, y };
    document.addEventListener('keydown', onKeyDown, true);
    schedule();
  }

  function onPointerMove(e) {
    if (pending && e.pointerId === pending.pointerId) {
      // A mouse release outside the board is never seen, so the press would otherwise survive.
      if (pending.pointerType === PointerKind.MOUSE && e.buttons === NO_BUTTONS) { cancelPending(); return; }
      pending.x = e.clientX;
      pending.y = e.clientY;
      const distance = Math.hypot(e.clientX - pending.startX, e.clientY - pending.startY);
      if (pending.pointerType === PointerKind.TOUCH) {
        if (distance > Thresholds.touchSlopPx) cancelPending();
      } else if (distance >= Thresholds.dragDistancePx) {
        beginDrag(e.clientX, e.clientY);
      }
      return;
    }
    if (drag && e.pointerId === drag.pointerId) {
      latest = { x: e.clientX, y: e.clientY };
      schedule();
    }
  }

  function schedule() {
    if (!frame) frame = requestAnimationFrame(update);
  }

  function update() {
    frame = 0;
    if (!drag) return;
    const { x, y } = latest;
    drag.ghost.style.transform = `translate(${x - drag.grabX}px, ${y - drag.grabY}px) scale(${Thresholds.ghostScale})`;
    const scrolled = autoScroll(x);
    const target = locate(x, y);
    if (target.zone !== drag.zone || target.index !== drag.index) movePlaceholder(target);
    if (scrolled) schedule();
  }

  function autoScroll(x) {
    const scroller = scrollSelector ? root.querySelector(scrollSelector) : null;
    if (!scroller || scroller.scrollWidth <= scroller.clientWidth) return false;
    const rect = scroller.getBoundingClientRect();
    const before = scroller.scrollLeft;
    if (x < rect.left + Thresholds.edgeScrollPx) scroller.scrollLeft -= Thresholds.edgeScrollStepPx;
    else if (x > rect.right - Thresholds.edgeScrollPx) scroller.scrollLeft += Thresholds.edgeScrollStepPx;
    return scroller.scrollLeft !== before;
  }

  // Positions come from layout (offsetTop), so in-flight FLIP transforms cannot make the index flicker.
  function locate(x, y) {
    const pad = Thresholds.zonePaddingPx;
    // Zones scrolled out of the visible area must not catch drops; the scroller (or the root) bounds what is visible.
    const clip = ((scrollSelector && root.querySelector(scrollSelector)) || root).getBoundingClientRect();
    const visible = x >= clip.left && x <= clip.right && y >= clip.top && y <= clip.bottom;
    const hit = visible && [...root.querySelectorAll(zoneSelector)].find((zone) => {
      const r = zone.getBoundingClientRect();
      return x >= r.left - pad && x <= r.right + pad && y >= r.top - pad && y <= r.bottom + pad;
    });
    if (!hit) return { zone: drag.originZone, index: drag.originIndex };
    const list = listOf(hit);
    const others = itemsIn(list).filter((el) => el !== drag.item);
    const listY = y - list.getBoundingClientRect().top + list.scrollTop;
    const index = others.findIndex((el) => el.offsetTop + el.offsetHeight / 2 > listY);
    return { zone: hit, index: index < 0 ? others.length : index };
  }

  function movePlaceholder({ zone, index }) {
    const others = itemsIn(listOf(zone)).filter((el) => el !== drag.item);
    const animate = !prefersReducedMotion();
    const all = animate ? [...root.querySelectorAll(itemSelector)].filter((el) => el !== drag.item) : [];
    const first = all.map((el) => [el, el.getBoundingClientRect()]);
    all.forEach((el) => el.getAnimations().forEach((a) => a.cancel()));
    listOf(zone).insertBefore(drag.item, others[index] ?? null);
    drag.zone = zone;
    drag.index = index;
    for (const [el, from] of first) {
      const to = el.getBoundingClientRect();
      const dx = from.left - to.left;
      const dy = from.top - to.top;
      if (Math.abs(dx) < Thresholds.minFlipDeltaPx && Math.abs(dy) < Thresholds.minFlipDeltaPx) continue;
      el.animate([{ transform: `translate(${dx}px, ${dy}px)` }, { transform: 'none' }], { duration: Timings.flipMs, easing: FLIP_EASING });
    }
  }

  function end(commit) {
    if (!drag) { cancelPending(); return; }
    const d = drag;
    if (commit) {
      update();
    } else {
      cancelAnimationFrame(frame);
      frame = 0;
      if (d.zone !== d.originZone || d.index !== d.originIndex) movePlaceholder({ zone: d.originZone, index: d.originIndex });
    }
    drag = null;
    settling = true;
    document.removeEventListener('keydown', onKeyDown, true);
    try { root.releasePointerCapture(d.pointerId); } catch { /* already released */ }
    suppressClick = true;
    setTimeout(() => { suppressClick = false; }, 0);
    const changed = d.zone !== d.originZone || d.index !== d.originIndex;
    const result = { key: keyOf(d.item), fromZone: zoneKeyOf(d.originZone), fromIndex: d.originIndex, toZone: zoneKeyOf(d.zone), toIndex: d.index };
    const finish = () => {
      d.ghost.remove();
      d.item.classList.remove(PLACEHOLDER_CLASS);
      host.classList.remove(DRAGGING_CLASS);
      settling = false;
      if (commit && changed) onDrop(result);
      onIdle?.();
    };
    if (prefersReducedMotion()) { finish(); return; }
    const dest = d.item.getBoundingClientRect();
    const from = d.ghost.style.transform;
    const settle = d.ghost.animate(
      [{ transform: from }, { transform: `translate(${dest.left}px, ${dest.top}px) scale(1)` }],
      { duration: Timings.settleMs, easing: FLIP_EASING, fill: 'forwards' },
    );
    settle.onfinish = finish;
    settle.oncancel = finish;
  }

  function onKeyDown(e) {
    if (e.key !== Keys.ESCAPE) return;
    e.preventDefault();
    e.stopPropagation();
    end(false);
  }

  root.addEventListener('pointerdown', onPointerDown);
  root.addEventListener('pointermove', onPointerMove);
  root.addEventListener('pointerup', (e) => {
    if (drag && e.pointerId === drag.pointerId) end(true);
    else if (pending && e.pointerId === pending.pointerId) cancelPending();
  });
  root.addEventListener('pointercancel', (e) => {
    if (drag && e.pointerId === drag.pointerId) end(false);
    else cancelPending();
  });
  root.addEventListener('lostpointercapture', (e) => {
    if (drag && e.pointerId === drag.pointerId) end(false);
  });
  root.addEventListener('touchmove', (e) => {
    if (drag && e.cancelable) e.preventDefault();
  }, { passive: false });
  root.addEventListener('contextmenu', (e) => {
    if (isBusy()) { e.preventDefault(); e.stopImmediatePropagation(); }
  }, true);
  root.addEventListener('click', (e) => {
    if (!suppressClick) return;
    e.preventDefault();
    e.stopImmediatePropagation();
  }, true);

  return { isBusy };
}
