/**
 * @typedef {Object} ExampleContext
 * @property {'octo-demo'} owner
 * @property {'sample-repo'} repo
 * @property {{number: 42, branch: 'example/options', base: 'main', title: 'Add button presets'}} pullRequest
 * @property {{number: 17, title: 'Example tracking issue'}} issue
 * @property {'~/Codes/sample-repo'} repoPath
 *
 * @typedef {
 *   'code'|'issues'|'pullRequests'|'actions'|'projects'|'wiki'|'security'|'insights'|'settings'|'search'|
 *   'edit'|'open'|'closed'|'conversation'|'commits'|'checks'|'filesChanged'|'reviewers'|'assignees'|
 *   'labels'|'label'|'milestone'|'milestones'|'development'|'noReviews'|'noneYet'|'newIssue'|
 *   'newPullRequest'|'filters'|'author'|'reviews'|'sort'|'watch'|'fork'|'star'|'public'|'noConflicts'|
 *   'mergingAutomatically'|'pullRequest'|'allIssues'|'openedBy'|'wantsToMergeInto'|'from'|'comments'|
 *   'about'|'readme'|'activity'|'branches'|'updated'|'timeline'
 * } GitHubUICopyKey
 * @typedef {Readonly<Record<GitHubUICopyKey, string>>} GitHubUICopy
 * @typedef {{mount: (root: HTMLElement, engine: OptionsEngine, editor: OptionsEditor) => void,
 *   showPage: (kind: OptionsButtonKind) => void,
 *   focusButton: (kind: OptionsButtonKind, uid: string) => boolean,
 *   describePlace: (kind: OptionsButtonKind) => string,
 *   getExampleContext: () => Readonly<ExampleContext>}} OptionsReplica
 */

(() => {
/** @type {Readonly<ExampleContext>} */
const EXAMPLE_CONTEXT = Object.freeze({
  owner: 'octo-demo',
  repo: 'sample-repo',
  pullRequest: Object.freeze({
    number: 42,
    branch: 'example/options',
    base: 'main',
    title: 'Add button presets',
  }),
  issue: Object.freeze({ number: 17, title: 'Example tracking issue' }),
  repoPath: '~/Codes/sample-repo',
});

/** @type {GitHubUICopy} */
const GITHUB_UI_COPY = Object.freeze({
  code: 'Code',
  issues: 'Issues',
  pullRequests: 'Pull requests',
  actions: 'Actions',
  projects: 'Projects',
  wiki: 'Wiki',
  security: 'Security',
  insights: 'Insights',
  settings: 'Settings',
  search: 'Type / to search',
  edit: 'Edit',
  open: 'Open',
  closed: 'Closed',
  conversation: 'Conversation',
  commits: 'Commits',
  checks: 'Checks',
  filesChanged: 'Files changed',
  reviewers: 'Reviewers',
  assignees: 'Assignees',
  labels: 'Labels',
  label: 'Label',
  milestone: 'Milestone',
  milestones: 'Milestones',
  development: 'Development',
  noReviews: 'No reviews',
  noneYet: 'None yet',
  newIssue: 'New issue',
  newPullRequest: 'New pull request',
  filters: 'Filters',
  author: 'Author',
  reviews: 'Reviews',
  sort: 'Sort',
  watch: 'Watch',
  fork: 'Fork',
  star: 'Star',
  public: 'Public',
  noConflicts: 'No conflicts with base branch',
  mergingAutomatically: 'Merging can be performed automatically.',
  pullRequest: 'pull request',
  allIssues: 'All issues',
  openedBy: 'opened by',
  wantsToMergeInto: 'wants to merge into',
  from: 'from',
  comments: 'Comments',
  about: 'About',
  readme: 'README',
  activity: 'Activity',
  branches: 'Branches',
  updated: 'Updated',
  timeline: 'Timeline',
});

const REPLICA_MESSAGE_READERS = Object.freeze({
  label: () => tr('ext.d.replica.label'),
  exampleBanner: () => tr('ext.d.replica.exampleBanner'),
  'page.pr': () => tr('ext.d.replica.page.pr'),
  'page.prList': () => tr('ext.d.replica.page.prList'),
  'page.issue': () => tr('ext.d.replica.page.issue'),
  'page.issueList': () => tr('ext.d.replica.page.issueList'),
  'page.repo': () => tr('ext.d.replica.page.repo'),
  'place.pr': () => tr('ext.d.replica.place.pr'),
  'place.prList': () => tr('ext.d.replica.place.prList'),
  'place.issue': () => tr('ext.d.replica.place.issue'),
  'place.issueList': () => tr('ext.d.replica.place.issueList'),
  'place.repo': () => tr('ext.d.replica.place.repo'),
  'slot.hiddenOnGitHub': () => tr('ext.d.replica.slot.hiddenOnGitHub'),
  'slot.hiddenReason': variables => tr('ext.d.replica.slot.hiddenReason', variables),
  'slot.hiddenReasonGeneric': () => tr('ext.d.replica.slot.hiddenReasonGeneric'),
  'move.left': () => tr('ext.d.replica.move.left'),
  'move.right': () => tr('ext.d.replica.move.right'),
  'move.instructions': () => tr('ext.d.replica.move.instructions'),
  'action.failed': () => tr('ext.d.replica.action.failed'),
});
const REPLICA_MESSAGE_KEYS = Object.freeze(
  Object.keys(REPLICA_MESSAGE_READERS).map(suffix => `ext.d.replica.${suffix}`),
);

const REPLICA_KIND_ORDER = Object.freeze(Object.keys(BUTTON_KINDS));
/** Whether content.js draws the split-note caret beside this button. */
function replicaButtonHasCaret(button) {
  if (typeof button?.hasCaret === 'boolean') return button.hasCaret;
  return buttonTakesClaudeNote(button);
}

/** Keep every configured button available as an edit entry point in the replica. */
function replicaButtonsForSlot(kind, buttons) {
  if (!Object.hasOwn(BUTTON_KINDS, kind) || !Array.isArray(buttons)) return [];
  return buttons.slice();
}

/** Identify variables rejected by the page-availability predicate, for an explanation. */
function replicaUnavailablePageVariables(kind, button) {
  if (!button || typeof button.command !== 'string') return [];
  const templates = [button.command, ...(Array.isArray(button.claudeInputs) ? button.claudeInputs : [])];
  const names = new Set();
  for (const template of templates) {
    if (typeof template !== 'string') continue;
    for (const [, name] of template.matchAll(/\{(\w+)\}/g)) names.add(name);
  }
  return [...names].filter(name => !buttonUsesAllowedVariables(kind, {
    command: `{${name}}`,
    claudeInputs: [],
  }));
}

/** Mirror content.js list visibility while keeping hidden actions editable here. */
function replicaButtonPageStatus(kind, button) {
  const isListPage = kind === 'pr-list' || kind === 'issue-list';
  const hiddenOnGitHub = isListPage && !buttonUsesAllowedVariables(kind, button);
  return {
    hiddenOnGitHub,
    unavailableVariables: hiddenOnGitHub ? replicaUnavailablePageVariables(kind, button) : [],
  };
}

function buttonMoveAction(kind, buttons, uid, direction) {
  if (direction !== -1 && direction !== 1) return null;
  const visible = replicaButtonsForSlot(kind, buttons);
  const index = visible.findIndex(button => button.uid === uid);
  if (index < 0) return null;
  if (direction < 0) {
    const previous = visible[index - 1];
    return previous ? { type: 'button-move', kind, uid, beforeUid: previous.uid } : null;
  }
  const afterNext = visible[index + 2];
  if (index + 1 >= visible.length) return null;
  return { type: 'button-move', kind, uid, beforeUid: afterNext?.uid ?? null };
}

/** Build a beforeUid action for a drop on a same-kind button. */
function dropMoveAction(kind, buttons, uid, targetUid, after) {
  if (!Array.isArray(buttons) || uid === targetUid) return null;
  const sourceIndex = buttons.findIndex(button => button.uid === uid);
  const targetIndex = buttons.findIndex(button => button.uid === targetUid);
  if (sourceIndex < 0 || targetIndex < 0) return null;
  const beforeUid = after ? (buttons[targetIndex + 1]?.uid ?? null) : targetUid;
  return { type: 'button-move', kind, uid, beforeUid };
}

/** Distinguish the trusted pointer click from an independent or keyboard activation after a drag. */
function shouldSuppressReplicaDragClick(pendingUid, clickedUid, event) {
  return Boolean(pendingUid && pendingUid === clickedUid && event?.isTrusted === true && event.detail > 0);
}

/** Classify a document click from the path captured for that event, even if a redraw detached its target. */
function isReplicaEventBlocked(path, surfaceIsInert = false) {
  return Boolean(surfaceIsInert || (Array.isArray(path) && path.some(entry => entry?.inert === true
    || entry?.hasAttribute?.('inert') === true
    || Boolean(entry?.closest?.('[inert]')))));
}

const model = Object.freeze({
  replicaButtonHasCaret,
  replicaButtonsForSlot,
  replicaButtonPageStatus,
  nextReplicaTab,
  buttonMoveAction,
  dropMoveAction,
  shouldSuppressReplicaDragClick,
  isReplicaEventBlocked,
});

let mounted = null;
let dragUid = null;

/** Ignore interactions when this view or the event target is under an inert ancestor. */
function replicaInteractionIsBlocked(event) {
  if (!mounted) return true;
  const root = mounted.root;
  const surfaceIsInert = Boolean(root?.inert || root?.closest?.('[inert]'));
  const path = typeof event?.composedPath === 'function'
    ? event.composedPath()
    : event?.target ? [event.target] : [];
  return model.isReplicaEventBlocked(path, surfaceIsInert);
}

/** @param {string} suffix */
function replicaText(suffix, ...args) {
  const readMessage = REPLICA_MESSAGE_READERS[suffix];
  return readMessage ? readMessage(...args) : '';
}

/** Escape values from settings before placing them in the replica markup. */
function replicaEscape(value) {
  return String(value).replace(/[&<>"']/g, character => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  })[character]);
}

/** @param {GitHubUICopyKey} key */
function gh(key) {
  return `<span class="gh-copy" lang="en">${replicaEscape(GITHUB_UI_COPY[key])}</span>`;
}

/** Mark fixed English example values without assigning a language to edited button text. */
function ghScenery(value) {
  return `<span class="gh-example-text" lang="en">${replicaEscape(value)}</span>`;
}

/** @param {string} kind */
function pageName(kind) {
  return replicaText(`page.${kind === 'pr-list' ? 'prList' : kind === 'issue-list' ? 'issueList' : kind}`);
}

/** @param {string} kind */
function placeName(kind) {
  return replicaText(`place.${kind === 'pr-list' ? 'prList' : kind === 'issue-list' ? 'issueList' : kind}`);
}

/** @param {string} kind */
function routeSection(kind) {
  if (kind === 'pr' || kind === 'pr-list') return 'pullRequests';
  if (kind === 'issue' || kind === 'issue-list') return 'issues';
  return 'code';
}

/** @param {string} kind @param {OptionsButtonSnapshot} button @param {boolean} loaded @param {string} describedBy */
function renderEditButton(kind, button, loaded, describedBy = '') {
  const face = buttonFace(button);
  const description = button.label;
  const label = isTextFace(face)
    ? description && description !== face ? `${face}, ${description}` : face
    : description || face;
  const hasCaret = replicaButtonHasCaret(button);
  const caret = hasCaret ? '<span class="terminal-note-caret" aria-hidden="true"><svg viewBox="0 0 16 16" width="10" height="10" fill="currentColor"><path d="M3 6h10l-5 5z"/></svg></span>' : '';
  const describedByIds = ['replica-reorder-instructions', describedBy].filter(Boolean).join(' ');
  return `<span class="${hasCaret ? 'terminal-split-btn' : 'replica-button-wrap'}"><button type="button" class="terminal-command-button replica-edit-button" data-replica-button="true" data-kind="${replicaEscape(kind)}" data-uid="${replicaEscape(button.uid)}" data-focus-key="button:${replicaEscape(kind)}:${replicaEscape(button.uid)}" aria-label="${replicaEscape(label)}" aria-describedby="${replicaEscape(describedByIds)}" aria-keyshortcuts="ArrowLeft ArrowRight" draggable="${loaded}"${loaded ? '' : ' disabled'}><span class="terminal-command-face">${replicaEscape(face)}</span></button>${caret}</span>`;

}

/** Keep an unexecutable GitHub-list button editable and explain why beside its face. */
function renderReplicaEditEntry(kind, button, loaded) {
  const pageStatus = replicaButtonPageStatus(kind, button);
  if (!pageStatus.hiddenOnGitHub) return renderEditButton(kind, button, loaded);
  const noteId = `replica-hidden-${kind}-${button.uid}`;
  const reason = pageStatus.unavailableVariables.length
    ? replicaText('slot.hiddenReason', pageStatus.unavailableVariables.join(', '))
    : replicaText('slot.hiddenReasonGeneric');
  return `<span class="replica-edit-entry is-hidden-on-github">${renderEditButton(kind, button, loaded, noteId)}<span class="replica-button-hidden-note" id="${replicaEscape(noteId)}" role="note"><span class="replica-button-hidden-label">${replicaEscape(replicaText('slot.hiddenOnGitHub'))}</span><span>${replicaEscape(reason)}</span></span></span>`;
}

/** @param {string} kind @param {OptionsEngineSnapshot} snapshot */
function renderSlot(kind, snapshot) {
  const all = snapshot.buttons?.[kind] || [];
  const loaded = Boolean(snapshot.load?.loaded);
  const controls = replicaButtonsForSlot(kind, all).map(button => renderReplicaEditEntry(kind, button, loaded)).join('');
  const count = tr('ext.d.editor.addCount', all.length, MAX_BUTTONS);
  return `<div class="replica-slot terminal-button-group" role="group" aria-label="${replicaEscape(placeName(kind) + ' · ' + count)}" data-drop-kind="${kind}" data-kind="${kind}" tabindex="-1"><span class="terminal-options-can replica-slot-can" aria-hidden="true"></span>${controls}<button type="button" class="replica-slot-add" data-action="slot-add" data-slot-kind="${kind}" data-focus-key="slot-add:${kind}" aria-controls="options-editor-root" aria-label="${replicaEscape(tr('ext.d.editor.add') + ' · ' + placeName(kind))}"${loaded && all.length < MAX_BUTTONS ? '' : ' disabled'}>+</button></div>`;
}

function nextReplicaTab(kind, key) {
  const order = REPLICA_KIND_ORDER;
  const index = order.indexOf(kind);
  if (index === -1) return null;
  if (key === 'Home') return order[0];
  if (key === 'End') return order.at(-1);
  if (key === 'ArrowRight') return order[(index + 1) % order.length];
  if (key === 'ArrowLeft') return order[(index + order.length - 1) % order.length];
  return null;
}

function renderGitHubPage(kind, snapshot) {
  const context = EXAMPLE_CONTEXT;
  const repoSlot = renderSlot('repo', snapshot);
  const navKeys = ['code', 'issues', 'pullRequests', 'actions', 'projects', 'wiki', 'security', 'insights', 'settings'];
  const nav = navKeys.map(key => `<span class="gh-nav-item${key === routeSection(kind) ? ' is-current' : ''}"${key === routeSection(kind) ? ' aria-current="page"' : ''}>${gh(key)}</span>`).join('');
  const tabs = ['conversation', 'commits', 'checks', 'filesChanged'].map((key, index) => `<span class="gh-content-tab${index === 0 ? ' is-current' : ''}">${gh(key)}</span>`).join('');
  let body;

  if (kind === 'pr') {
    const branchSlot = renderSlot('pr', snapshot);
    body = `<header class="gh-detail-heading"><h1>${ghScenery(context.pullRequest.title)} <span class="gh-number">#${context.pullRequest.number}</span></h1><div class="gh-status-line"><span class="gh-state gh-state-open">${gh('open')}</span><span>${gh('openedBy')} ${ghScenery(context.owner)}</span></div><div class="gh-branch-line"><span class="gh-branch-relation">${gh('wantsToMergeInto')}</span><span class="gh-branch">${ghScenery(context.pullRequest.base)}</span><span class="gh-branch-relation">${gh('from')}</span><span class="gh-branch">${ghScenery(context.pullRequest.branch)}</span>${branchSlot}</div></header><nav class="gh-content-tabs">${tabs}</nav>`;
  } else if (kind === 'pr-list') {
    const listSlot = renderSlot('pr-list', snapshot);
    body = `<header class="gh-list-heading"><h1>${gh('pullRequests')}</h1><span class="gh-green-button">${gh('newPullRequest')}</span></header><div class="gh-list-tools">${listSlot}<div class="gh-filter-row"><span>${gh('filters')}</span><span>${gh('author')}</span><span>${gh('labels')}</span><span class="gh-spacer"></span><span>${gh('sort')}: ${gh('updated')}</span></div></div><div class="gh-list"><div class="gh-list-row"><span class="gh-open-dot">●</span><b>${ghScenery(context.pullRequest.title)}</b><span class="gh-row-meta">#${context.pullRequest.number}</span></div><div class="gh-list-row"><span class="gh-open-dot">●</span><span>${gh('noneYet')}</span><span class="gh-row-meta">${gh('author')}</span></div></div>`;
  } else if (kind === 'issue') {
    const issueSlot = renderSlot('issue', snapshot);
    body = `<header class="gh-detail-heading"><h1>${ghScenery(context.issue.title)} <span class="gh-number">#${context.issue.number}</span></h1><div class="gh-status-line gh-issue-status"><span class="gh-state gh-state-open">${gh('open')}</span><span>${gh('openedBy')} ${ghScenery(context.owner)}</span>${issueSlot}</div></header><nav class="gh-content-tabs">${['conversation', 'commits', 'checks'].map((key, index) => `<span class="gh-content-tab${index === 0 ? ' is-current' : ''}">${gh(key)}</span>`).join('')}</nav>`;
  } else if (kind === 'issue-list') {
    const listSlot = renderSlot('issue-list', snapshot);
    body = `<header class="gh-list-heading gh-issue-list-heading"><h1>${gh('allIssues')}</h1>${listSlot}<span class="gh-green-button">${gh('newIssue')}</span></header><div class="gh-list-tools"><div class="gh-filter-row"><span>${gh('filters')}</span><span>${gh('author')}</span><span>${gh('labels')}</span><span class="gh-spacer"></span><span>${gh('sort')}: ${gh('updated')}</span></div></div><div class="gh-list"><div class="gh-list-row"><span class="gh-open-dot">●</span><b>${ghScenery(context.issue.title)}</b><span class="gh-row-meta">#${context.issue.number}</span></div><div class="gh-list-row"><span class="gh-open-dot">●</span><span>${gh('noneYet')}</span><span class="gh-row-meta">${gh('author')}</span></div></div>`;
  } else {
    body = `<header class="gh-repo-overview"><div><span class="gh-public-badge">${gh('public')}</span><h1>${ghScenery(context.repo)}</h1><p>${gh('about')}</p></div><div class="gh-repo-actions"><span>${gh('watch')}</span><span>${gh('fork')}</span><span>${gh('star')}</span></div></header><div class="gh-repo-grid"><section class="gh-readme"><h2>${gh('readme')}</h2><p>${ghScenery(context.repo)}</p><span>${gh('activity')}</span></section><aside class="gh-sidebar"><h2>${gh('branches')}</h2><p>${ghScenery(context.pullRequest.base)}</p><h2>${gh('issues')}</h2><p>${ghScenery(context.issue.title)}</p><h2>${gh('pullRequests')}</h2><p>${ghScenery(context.pullRequest.title)}</p></aside></div>`;
  }

  return `
    <div class="gh-page" data-rendered-kind="${replicaEscape(kind)}">
      <div class="gh-global-bar">
        <span class="gh-octicon" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="M12 .8a11.2 11.2 0 0 0-3.54 21.83c.56.1.76-.24.76-.54v-2.1c-3.1.67-3.76-1.31-3.76-1.31-.51-1.29-1.24-1.63-1.24-1.63-1.02-.7.08-.69.08-.69 1.12.08 1.71 1.15 1.71 1.15 1 1.71 2.61 1.22 3.25.93.1-.72.39-1.22.71-1.5-2.48-.28-5.09-1.24-5.09-5.52 0-1.22.44-2.21 1.15-2.99-.12-.28-.5-1.42.11-2.95 0 0 .94-.3 3.08 1.14a10.7 10.7 0 0 1 5.6 0c2.14-1.45 3.08-1.14 3.08-1.14.61 1.53.23 2.67.11 2.95.72.78 1.15 1.77 1.15 2.99 0 4.29-2.61 5.23-5.1 5.51.4.35.76 1.02.76 2.06v3.05c0 .3.2.65.77.54A11.2 11.2 0 0 0 12 .8Z"/></svg></span>
        <span class="gh-search" lang="en">${gh('search')}</span>
        <span class="gh-top-actions">${gh('pullRequests')} <span class="gh-avatar" lang="en">${replicaEscape(context.owner.slice(0, 1).toUpperCase())}</span></span>
      </div>
      <div class="gh-repo-header">
        <div class="gh-repo-crumb"><span class="gh-owner">${ghScenery(context.owner)}</span><span aria-hidden="true">/</span><b>${ghScenery(context.repo)}</b><span class="gh-public-badge">${gh('public')}</span></div>
        ${repoSlot}
      </div>
      <nav class="gh-repo-nav">${nav}</nav>
      <div class="gh-main">${body}</div>
    </div>`;
}

function renderReplica() {
  if (!mounted) return;
  const { root, engine, pageKind } = mounted;
  const active = root.ownerDocument.activeElement;
  const focusKey = active && root.contains(active) ? active.dataset?.focusKey : null;
  const tabsScroll = root.querySelector('[role="tablist"]')?.scrollLeft || 0;
  const exampleScroll = root.querySelector('#replica-example')?.scrollTop || 0;
  dragUid = null;
  const snapshot = mounted.snapshot = engine.getSnapshot();
  const tabs = REPLICA_KIND_ORDER.map(kind => `<button type="button" id="replica-tab-${kind}" role="tab" aria-controls="replica-example" aria-selected="${kind === pageKind}" tabindex="${kind === pageKind ? 0 : -1}" data-page-kind="${kind}" data-focus-key="page:${kind}">${replicaEscape(pageName(kind))}</button>`).join('');
  root.innerHTML = `<div class="replica-preview">
    <div class="replica-tabbar"><div role="tablist" aria-label="${replicaEscape(replicaText('label'))}">${tabs}</div><span>${replicaEscape(replicaText('exampleBanner'))}</span></div>
    <p class="replica-sr-only" id="replica-reorder-instructions">${replicaEscape(replicaText('move.instructions'))}</p>
    <div id="replica-example" class="replica-page-frame" role="tabpanel" aria-labelledby="replica-tab-${pageKind}">${renderGitHubPage(pageKind, snapshot)}</div>
  </div><p class="replica-action-status" role="status">${replicaEscape(mounted.status)}</p>`;
  for (const can of root.querySelectorAll('.replica-slot-can')) can.append(createCanIcon(root.ownerDocument));
  root.querySelector('#replica-example').scrollTop = exampleScroll;
  root.querySelector('[role="tablist"]').scrollLeft = tabsScroll;
  refreshEditorTarget();
  if (focusKey) focusReplicaKey(focusKey);
}

function refreshEditorTarget() {
  if (!mounted) return;
  const target = mounted.editor?.target?.();
  for (const plus of mounted.root.querySelectorAll('.replica-slot-add')) {
    plus.classList.toggle('is-selected', !plus.disabled && target?.mode === 'add' && plus.dataset.slotKind === target.kind);
  }
  for (const button of mounted.root.querySelectorAll('[data-replica-button]')) {
    const shape = button.closest('.terminal-split-btn') || button;
    shape.classList.toggle('is-editing', button.dataset.kind === target?.kind && button.dataset.uid === target?.uid);
  }
}

function focusReplicaKey(key) {
  [...mounted.root.querySelectorAll('[data-focus-key]')].find(node => node.dataset.focusKey === key)?.focus();
}

async function sendReplicaAction(action, focusKey = null) {
  if (!mounted) return null;
  try {
    const result = await mounted.engine.dispatch(action);
    mounted.snapshot = result?.snapshot || mounted.engine.getSnapshot();
    mounted.status = result?.ok === false ? replicaText('action.failed') : '';
    renderReplica();
    if (focusKey) {
      const target = [...mounted.root.querySelectorAll('[data-focus-key]')].find(node => node.dataset.focusKey === focusKey);
      target?.focus();
    }
    return result;
  } catch {
    mounted.snapshot = mounted.engine.getSnapshot();
    mounted.status = replicaText('action.failed');
    renderReplica();
    return null;
  }
}

function selectReplicaPage(kind) {
  if (!mounted || !Object.hasOwn(BUTTON_KINDS, kind)) return false;
  mounted.pageKind = kind;
  mounted.editor?.select?.(kind);
  mounted.status = '';
  return true;
}

function showReplicaPage(kind) {
  if (!selectReplicaPage(kind)) return;
  renderReplica();
  const tab = mounted.root.querySelector(`#replica-tab-${kind}`);
  if (tab?.focus) tab.focus();
  else focusReplicaKey(`page:${kind}`);
}

function openReplicaLocation(kind = mounted?.pageKind, { diagnostic = false } = {}) {
  if (diagnostic) return showReplicaPage(kind);
  if (!mounted || !Object.hasOwn(BUTTON_KINDS, kind)) return;
  const target = mounted.editor?.target?.();
  if (target?.kind === kind && (target.mode === 'edit' || target.mode === 'replace')) {
    if (mounted.pageKind !== kind) {
      mounted.pageKind = kind;
      renderReplica();
    }
    return;
  }
  if (mounted.pageKind !== kind || target?.kind !== kind) {
    if (!selectReplicaPage(kind)) return;
    renderReplica();
  }
  focusReplicaButton(kind, mounted.snapshot.buttons?.[kind]?.[0]?.uid);
}

/** A fresh pointer action means any unobserved drag click did not arrive. */
function handleReplicaPointerDown(event) {
  if (replicaInteractionIsBlocked(event)) return;
  if (mounted) mounted.dragClickCandidateUid = null;
}

/** @param {Event} event */
function handleReplicaClick(event) {
  if (replicaInteractionIsBlocked(event)) return;
  const pendingUid = mounted?.dragClickCandidateUid || null;
  if (mounted) mounted.dragClickCandidateUid = null;
  const target = event.target instanceof Element ? event.target : null;
  const editButton = target?.closest('[data-replica-button]')
    || target?.closest('.terminal-note-caret')?.parentElement.querySelector('[data-replica-button]');
  if (editButton) {
    event.preventDefault();
    if (model.shouldSuppressReplicaDragClick(pendingUid, editButton.dataset.uid, event)) return;
    mounted.editor?.open?.(editButton.dataset.kind, editButton.dataset.uid);
    return;
  }
  const actionTarget = target?.closest('[data-action]');
  const action = actionTarget?.dataset.action;
  if (actionTarget?.disabled) return;
  const tab = target?.closest('[data-page-kind]');
  if (tab) {
    event.preventDefault();
    showReplicaPage(tab.dataset.pageKind);
    return;
  }
  if (action === 'slot-add') mounted.editor?.select?.(actionTarget.dataset.slotKind, true);
}

/** @param {KeyboardEvent} event */
function handleReplicaKeydown(event) {
  if (event.isComposing || event.keyCode === 229) return;
  if (replicaInteractionIsBlocked(event)) return;
  if (mounted) mounted.dragClickCandidateUid = null;
  const tab = event.target.closest?.('[role="tab"]');
  const next = tab && nextReplicaTab(tab.dataset.pageKind, event.key);
  if (next) {
    event.preventDefault();
    showReplicaPage(next);
    return;
  }
  const target = event.target instanceof Element ? event.target.closest('[data-replica-button]') : null;
  if (!target || (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight')) return;
  event.preventDefault();
  const kind = target.dataset.kind;
  const uid = target.dataset.uid;
  const action = buttonMoveAction(kind, mounted.snapshot.buttons?.[kind] || [], uid, event.key === 'ArrowLeft' ? -1 : 1);
  if (action) sendReplicaAction(action, `button:${kind}:${uid}`);
}

/** @param {DragEvent} event */
function handleReplicaDragStart(event) {
  if (replicaInteractionIsBlocked(event)) return;
  if (mounted) mounted.dragClickCandidateUid = null;
  const eventTarget = event.target instanceof Element ? event.target : null;
  const target = eventTarget?.closest('[data-replica-button]');
  if (!target || !mounted.snapshot.load?.loaded) return;
  dragUid = { kind: target.dataset.kind, uid: target.dataset.uid };
  if (event.dataTransfer) {
    event.dataTransfer.effectAllowed = 'move';
    event.dataTransfer.setData('text/plain', target.dataset.uid);
  }
  target.classList.add('is-dragging');
}

/** @param {DragEvent} event */
function handleReplicaDragOver(event) {
  if (replicaInteractionIsBlocked(event)) return;
  if (!dragUid) return;
  const target = event.target instanceof Element
    ? event.target.closest('[data-replica-button], [data-drop-kind]')
    : null;
  const source = dragUid;
  if (!target || (target.dataset.kind || target.dataset.dropKind) !== source.kind) return;
  event.preventDefault();
  event.dataTransfer && (event.dataTransfer.dropEffect = 'move');
  mounted.root.querySelectorAll('.is-drop-target').forEach(node => node.classList.remove('is-drop-target'));
  target.classList.add('is-drop-target');
}

/** @param {DragEvent} event */
function handleReplicaDrop(event) {
  if (replicaInteractionIsBlocked(event)) return;
  if (!dragUid) return;
  const source = dragUid;
  const target = event.target instanceof Element ? event.target.closest('[data-replica-button], [data-drop-kind]') : null;
  if (!target || (target.dataset.kind || target.dataset.dropKind) !== source.kind) return;
  event.preventDefault();
  dragUid = null;
  let action;
  if (target.hasAttribute('data-replica-button')) {
    const rectangle = target.getBoundingClientRect();
    const after = event.clientX > rectangle.left + rectangle.width / 2;
    action = dropMoveAction(source.kind, mounted.snapshot.buttons?.[source.kind] || [], source.uid, target.dataset.uid, after);
  } else {
    const buttons = mounted.snapshot.buttons?.[source.kind] || [];
    if (buttons.some(button => button.uid === source.uid)) {
      action = { type: 'button-move', kind: source.kind, uid: source.uid, beforeUid: null };
    }
  }
  mounted.root.querySelectorAll('.is-drop-target, .is-dragging').forEach(node => node.classList.remove('is-drop-target', 'is-dragging'));
  if (action) {
    mounted.dragClickCandidateUid = source.uid;
    sendReplicaAction(action, `button:${source.kind}:${source.uid}`);
  }
}

function handleReplicaDragEnd() {
  if (!mounted) return;
  dragUid = null;
  mounted.root.querySelectorAll('.is-drop-target, .is-dragging').forEach(node => node.classList.remove('is-drop-target', 'is-dragging'));
}

function mountReplica(root, engine, editor) {
  if (!root || !engine) return;
  if (mounted?.unsubscribe) mounted.unsubscribe();
  if (mounted?.root && mounted.root !== root) {
    mounted.root.onclick = null;
    mounted.root.onkeydown = null;
    mounted.root.ondragstart = null;
    mounted.root.ondragover = null;
    mounted.root.ondrop = null;
    mounted.root.ondragend = null;
    mounted.root.ownerDocument.removeEventListener('pointerdown', handleReplicaPointerDown, true);
  }
  mounted = {
    root,
    engine,
    editor,
    pageKind: REPLICA_KIND_ORDER[0],
    status: '',
    dragClickCandidateUid: null,
    snapshot: engine.getSnapshot(),
    unsubscribe: null,
  };
  dragUid = null;
  root.onclick = handleReplicaClick;
  root.onkeydown = handleReplicaKeydown;
  root.ondragstart = handleReplicaDragStart;
  root.ondragover = handleReplicaDragOver;
  root.ondrop = handleReplicaDrop;
  root.ondragend = handleReplicaDragEnd;
  root.ownerDocument.addEventListener('pointerdown', handleReplicaPointerDown, true);
  renderReplica();
  mounted.unsubscribe = engine.subscribe(() => {
    if (!mounted) return;
    mounted.snapshot = engine.getSnapshot();
    renderReplica();
  });
}

/** Focus the requested live button, or its insertion place when it is absent. */
function focusReplicaButton(kind, uid) {
  if (!mounted || !Object.hasOwn(BUTTON_KINDS, kind)) return false;
  if (kind !== 'repo' && mounted.pageKind !== kind) {
    mounted.pageKind = kind;
    renderReplica();
  }
  const button = [...mounted.root.querySelectorAll('[data-replica-button]')]
    .find(node => node.dataset.kind === kind && node.dataset.uid === uid);
  if (button) {
    button.focus();
    return true;
  }
  const add = [...mounted.root.querySelectorAll('.replica-slot-add')]
    .find(node => node.dataset.slotKind === kind);
  const slot = [...mounted.root.querySelectorAll('[data-drop-kind]')]
    .find(node => node.dataset.dropKind === kind);
  (add && !add.disabled ? add : slot)?.focus();
  return Boolean(add || slot);
}

window.optionsReplica = Object.freeze({
  /** @param {HTMLElement} root @param {OptionsEngine} engine @param {OptionsEditor} editor */
  mount: mountReplica,
  refreshEditorTarget,
  /** @param {OptionsButtonKind} kind @param {string} uid */
  focusButton: focusReplicaButton,
  showPage: openReplicaLocation,
  /** @param {OptionsButtonKind} kind */
  describePlace: placeName,
  /** @returns {Readonly<ExampleContext>} */
  getExampleContext() { return EXAMPLE_CONTEXT; },
  EXAMPLE_CONTEXT,
  GITHUB_UI_COPY,
  messageKeys: REPLICA_MESSAGE_KEYS,
  model,
});
})();
