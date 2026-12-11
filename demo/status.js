import { Activity, AGENTS, Badge, DOT_LABEL, DotKind, Runtime, RunContext, TaskStatus } from './data.js';
import { h, icon } from './dom.js';

const DOT_CLASS = Object.freeze({
  [DotKind.WORKING]: 'is-working',
  [DotKind.IDLE]: 'is-idle',
  [DotKind.FINISHED]: 'is-finished',
  [DotKind.NEEDS_INPUT]: 'is-needs-input',
});

export function statusDot(kind, { hidden = false } = {}) {
  const dot = h('span', {
    class: `dot ${DOT_CLASS[kind]}${hidden ? ' is-hidden' : ''}`,
    role: hidden ? null : 'img',
    'aria-label': hidden ? null : DOT_LABEL[kind],
    title: hidden ? null : DOT_LABEL[kind],
  });
  return h('span', { class: 'dot-slot' }, dot);
}

export function activityDotKind(task) {
  switch (task.activity) {
    case Activity.WORKING: return DotKind.WORKING;
    case Activity.NEEDS_INPUT: return DotKind.NEEDS_INPUT;
    case Activity.IDLE: return DotKind.IDLE;
    default: return null;
  }
}

export function runtimeBadgeInfo(task) {
  if (task.status !== TaskStatus.IN_PROGRESS) return null;
  if (task.runtime === Runtime.EXITED) return Badge.EXITED;
  if (task.runtime !== Runtime.RUNNING) return null;
  switch (task.activity) {
    case Activity.WORKING: return Badge.WORKING;
    case Activity.NEEDS_INPUT: return Badge.NEEDS_INPUT;
    default: return Badge.IDLE;
  }
}

export function badge(iconName, label) {
  return h('span', { class: 'badge' }, icon(iconName), label);
}

export function metadataBadges(task) {
  const info = runtimeBadgeInfo(task);
  return [
    task.hasSession && badge(AGENTS[task.agent].icon, AGENTS[task.agent].shortTitle),
    info && badge(info.icon, info.label),
    task.runContext === RunContext.WORKTREE && badge('branch', 'Worktree'),
  ];
}
