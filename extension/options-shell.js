function optionsStatusGlyph(tone) {
  const path = STATUS_GLYPH_PATHS.get(tone);
  if (!path) return '';
  return `<svg class="options-status-glyph ${tone}" viewBox="0 0 16 16" aria-hidden="true" focusable="false"><path fill-rule="evenodd" d="${path}"/></svg>`;
}

function setOptionsStatus(element, tone, message) {
  element.textContent = message;
  if (message) element.insertAdjacentHTML('afterbegin', optionsStatusGlyph(tone));
}

function updateOptionsSaveAccent(save, confirmationOpen, snapshot) {
  save.classList.toggle('is-primary', !save.disabled && !confirmationOpen
    && snapshot.save.hasChangesToWrite);
}

/**
 * @typedef {Object} OptionsShellViewState
 * @property {'blocked'|'saved'|'dirty'|'saving'} saveState
 * @property {boolean} saveDisabled
 * @property {boolean} discardDisabled
 * @property {boolean} showLoadError
 * @property {boolean} retryDisabled
 * @property {boolean} showStaleBanner
 * @property {boolean} showMigration
 * @property {boolean} migrationPanelOpen
 * @property {boolean} showStatus
 */

/** @param {OptionsEngineSnapshot} snapshot @returns {OptionsShellViewState} */
function optionsShellViewState(snapshot) {
  const { load, save } = snapshot;
  const saveState = !load.loaded ? 'blocked'
    : save.saving ? 'saving'
      : save.hasUnsavedWork ? 'dirty' : 'saved';
  return {
    saveState,
    saveDisabled: !save.canSave || save.saving,
    discardDisabled: !load.loaded || !save.hasUnsavedWork || save.saving || Boolean(save.importing),
    showLoadError: load.retryAvailable,
    retryDisabled: !load.retryAvailable || load.inFlight > 0 || save.saving || Boolean(save.importing),
    showStaleBanner: snapshot.sync.staleSinceLoad,
    showMigration: snapshot.migration.pending,
    migrationPanelOpen: snapshot.migration.pending && snapshot.migration.panelOpen,
    showStatus: snapshot.status.type !== 'idle' && Boolean(snapshot.status.message),
  };
}

/** @param {OptionsEngineSnapshot} snapshot @returns {{disabled: boolean, inert: boolean, defaultMain: string, showEmptyOverrides: boolean, overrides: Array<{index: number, repo: string, branch: string, validationMessage: {key: string, args: Array<string|number>}|null}>}} */
function optionsShellSettingsViewState(snapshot) {
  const diagnostics = new Map(snapshot.validation.overrides.map(row => [row.index, row.errors]));
  const overrides = snapshot.globalSettings.repoMainBranch.map(row => {
    const errors = diagnostics.get(row.index) || [];
    const validationMessage = errors.includes('duplicate')
      ? { key: 'ext.validate.override.duplicate', args: [row.index + 1, row.repo.trim()] }
      : errors.includes('incomplete')
        ? { key: 'ext.validate.override.incomplete', args: [row.index + 1] }
        : null;
    return { ...row, validationMessage };
  });
  return {
    disabled: !snapshot.load.loaded || snapshot.save.saving || snapshot.save.importing,
    inert: !snapshot.load.loaded,
    defaultMain: snapshot.globalSettings.defaultMain,
    showEmptyOverrides: overrides.length === 0,
    overrides,
  };
}

function optionsShellElement(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function optionsShellButton(id, className, text) {
  const button = optionsShellElement('button', className, text);
  button.id = id;
  button.type = 'button';
  return button;
}

function optionsShellMessage(value) {
  return value || tr('ext.migration.noTooltip');
}

function optionsShellHtmlElement(tag, className, html) {
  const node = optionsShellElement(tag, className);
  node.innerHTML = html;
  return node;
}

function preserveOptionsFocus(region, redraw, fallback, equivalent = () => null) {
  const previous = document.activeElement;
  const ownedFocus = previous && region.contains(previous);
  const usable = node => node?.isConnected && !node.disabled && !node.closest?.('[hidden], [inert]');
  const previousTop = ownedFocus ? previous.getBoundingClientRect?.().top : undefined;
  redraw();
  if (!ownedFocus) return;
  if (document.activeElement === previous && usable(previous)) return;
  if (document.activeElement !== previous && region.contains(document.activeElement) && usable(document.activeElement)) return;
  const replacement = equivalent(previous);
  if (usable(replacement)) {
    replacement.focus({ preventScroll: true });
    if (previousTop !== undefined) region.scrollTop += replacement.getBoundingClientRect().top - previousTop;
  } else {
    fallback()?.focus({ preventScroll: true });
  }
}

function equivalentMigrationControl(panel, previous) {
  if (previous.id === 'shell-migration-apply' || previous.id === 'shell-migration-keep') {
    return panel.querySelector(`#${previous.id}`);
  }
  const uid = previous.dataset.migrationUid;
  return uid ? [...panel.querySelectorAll('[data-migration-uid]')]
    .find(input => input.dataset.migrationUid === uid) : null;
}

function focusOptionsSaveDiagnostic(diagnostic, mainSettings, overrideBody) {
  const { kind, uid, field, override } = diagnostic;
  if (kind) {
    const target = window.optionsEditor.target?.();
    if (target?.kind !== kind || target.uid !== uid) window.optionsReplica.showPage(kind, { diagnostic: true });
    window.optionsEditor.open(kind, uid, field);
  } else {
    mainSettings.closest('details').open = true;
    overrideBody.querySelector(`#shell-override-${override}-${field}`)?.focus();
  }
}

function mainBranchSummary(settings) {
  const branch = settings.defaultMain.trim() || DEFAULT_MAIN;
  const count = settings.repoMainBranch.filter(row => row.repo.trim() || row.branch.trim()).length;
  return count ? tr('ext.d.shell.mainExceptions', branch, count) : tr('ext.d.shell.mainNoExceptions', branch);
}

function settingsDisclosure(title, summary, content) {
  const details = optionsShellElement('details', 'options-shell-fold');
  const heading = optionsShellElement('summary', '', title.textContent);
  heading.id = title.id;
  const toggle = optionsShellElement('span', 'options-shell-fold-toggle');
  toggle.setAttribute('aria-hidden', 'true');
  toggle.append(
    optionsShellElement('span', 'options-shell-fold-expand', tr('ext.d.shell.expand')),
    optionsShellElement('span', 'options-shell-fold-collapse', tr('ext.d.collapse')),
  );
  heading.append(summary, toggle);
  details.append(heading, content);
  return details;
}

function mountOptionsNotices(root, flow, { saveBar, confirmation, stale, status, loadError, migrationBadge, migrationPanel }) {
  root.replaceChildren(saveBar, stale, status, loadError, confirmation);
  flow.append(migrationBadge, migrationPanel);
}

/** @type {{mount: (root: HTMLElement, engine: OptionsEngine, settingsRoot: HTMLElement) => void}} */
window.optionsShell = Object.freeze({
  /** @param {HTMLElement} root @param {OptionsEngine} engine @param {HTMLElement} settingsRoot */
  mount(root, engine, settingsRoot) {
    if (!root || !engine || !settingsRoot) return;

    const notices = document.getElementById('options-shell-notices');
    const saveBar = optionsShellElement('div', 'options-shell-savebar');
    saveBar.setAttribute('role', 'region');
    saveBar.tabIndex = -1;
    const heading = optionsShellElement('h1', 'options-shell-title', 'Pull Tab');
    heading.id = 'shell-region-name';
    saveBar.setAttribute('aria-labelledby', 'shell-region-name');
    const saveState = optionsShellElement('span', 'options-shell-save-state');
    saveState.setAttribute('aria-live', 'polite');
    const discard = optionsShellButton('shell-discard', 'btn-secondary', tr('ext.d.shell.discard'));
    const save = optionsShellButton('shell-save', 'btn-secondary', tr('ext.button.save'));
    const can = createCanIcon(document);
    can.classList.add('options-shell-can');
    can.setAttribute('aria-hidden', 'true');
    saveBar.append(can, heading, saveState, discard, save);

    const confirmation = optionsShellElement('div', 'options-shell-confirm');
    confirmation.hidden = true;
    confirmation.setAttribute('role', 'alertdialog');
    confirmation.setAttribute('aria-modal', 'true');
    confirmation.tabIndex = -1;
    const confirmationMessage = optionsShellElement('p', 'options-shell-confirm-message');
    confirmationMessage.id = 'shell-confirm-message';
    confirmation.setAttribute('aria-labelledby', 'shell-confirm-message');
    const keepEditing = optionsShellButton('shell-confirm-cancel', 'btn-secondary', tr('ext.d.shell.keepEditing'));
    const confirmAction = optionsShellButton('shell-confirm-accept', 'btn-secondary', '');
    const confirmationActions = optionsShellElement('div', 'options-shell-confirm-actions');
    confirmationActions.append(keepEditing, confirmAction);
    confirmation.append(confirmationMessage, confirmationActions);

    const stale = optionsShellElement('section', 'options-shell-notice options-shell-stale');
    stale.hidden = true;
    stale.setAttribute('aria-labelledby', 'shell-stale-title');
    const staleTitle = optionsShellElement('p', 'options-shell-notice-title', tr('ext.d.shell.stale'));
    setOptionsStatus(staleTitle, 'error', staleTitle.textContent);
    staleTitle.id = 'shell-stale-title';
    const staleAccept = optionsShellButton('shell-stale-accept', 'btn-secondary', tr('ext.d.shell.acceptLatest'));
    stale.append(staleTitle, staleAccept);

    const migrationBadge = optionsShellButton('shell-migration-badge', 'options-shell-migration-badge', '');
    migrationBadge.hidden = true;
    migrationBadge.setAttribute('aria-expanded', 'false');
    migrationBadge.setAttribute('aria-controls', 'shell-migration-panel');
    const migrationPanel = optionsShellElement('section', 'options-shell-migration');
    migrationPanel.id = 'shell-migration-panel';
    migrationPanel.tabIndex = -1;
    migrationPanel.hidden = true;

    const loadError = optionsShellElement('section', 'options-shell-load-error');
    loadError.hidden = true;
    loadError.setAttribute('role', 'alert');
    const loadErrorMessage = optionsShellElement('p', 'options-shell-notice-title');
    const retry = optionsShellButton('shell-retry', 'btn-secondary', tr('ext.button.retry'));
    loadError.append(loadErrorMessage, retry);

    const status = optionsShellElement('div', 'options-shell-status');
    status.hidden = true;
    const statusMessage = optionsShellElement('span', 'options-shell-status-text');
    statusMessage.setAttribute('role', 'status');
    const statusClose = optionsShellButton('shell-status-close', 'editor-quiet', '×');
    statusClose.setAttribute('aria-label', tr('ext.failure.close'));
    const statusLines = optionsShellElement('div', 'options-shell-status-lines');
    const saveRefusal = optionsShellElement('div', 'error');
    saveRefusal.setAttribute('role', 'status');
    statusLines.append(saveRefusal, statusMessage);
    status.append(statusLines, statusClose);

    mountOptionsNotices(root, notices, { saveBar, confirmation, stale, status, loadError, migrationBadge, migrationPanel });
    const measureNotices = () => {
      document.documentElement.style.setProperty('--options-notices-height', `${Math.max(0, root.offsetHeight - saveBar.offsetHeight - 1)}px`);
    };
    new ResizeObserver(measureNotices).observe(root);

    const settingsRegion = optionsShellElement('section', 'options-shell-settings');

    const mainSettings = optionsShellElement('section', 'section options-shell-panel');
    mainSettings.setAttribute('aria-labelledby', 'shell-main-title');
    const mainTitle = optionsShellHtmlElement('h2', 'section-prompt', tHTML('ext.section.main.title'));
    mainTitle.id = 'shell-main-title';
    const mainHelp = optionsShellHtmlElement('p', 'help', tHTML('ext.section.main.help'));
    mainHelp.id = 'shell-main-help';
    const defaultMainLabel = optionsShellElement('label', '', tr('ext.field.defaultMain'));
    defaultMainLabel.htmlFor = 'shell-default-main';
    const defaultMain = document.createElement('input');
    defaultMain.type = 'text';
    defaultMain.id = 'shell-default-main';
    defaultMain.className = 'options-shell-main-input';
    const overrideTable = optionsShellElement('table', 'override-table options-shell-override-table');
    const overrideHead = document.createElement('thead');
    const overrideHeaderRow = document.createElement('tr');
    const repoHeading = optionsShellElement('th', '', tr('ext.table.repository'));
    repoHeading.scope = 'col';
    const branchHeading = optionsShellElement('th', '', tr('ext.table.mainBranch'));
    branchHeading.scope = 'col';
    const removeHeading = document.createElement('th');
    removeHeading.scope = 'col';
    overrideHeaderRow.append(repoHeading, branchHeading, removeHeading);
    overrideHead.appendChild(overrideHeaderRow);
    const overrideBody = document.createElement('tbody');
    overrideBody.id = 'shell-overrides-body';
    overrideTable.append(overrideHead, overrideBody);
    const overridesEmpty = optionsShellElement('div', 'override-empty', tr('ext.override.empty'));
    overridesEmpty.id = 'shell-overrides-empty';
    const addOverride = optionsShellButton('shell-add-override', 'btn-secondary', tr('ext.button.addOverride'));
    const mainActions = optionsShellElement('div', 'options-shell-settings-actions');
    mainActions.appendChild(addOverride);
    mainSettings.append(mainHelp, defaultMainLabel, defaultMain, overrideTable, overridesEmpty, mainActions);

    const backup = optionsShellElement('section', 'section options-shell-panel');
    backup.setAttribute('aria-labelledby', 'shell-backup-title');
    const backupTitle = optionsShellHtmlElement('h2', 'section-prompt', tHTML('ext.section.backup.title'));
    backupTitle.id = 'shell-backup-title';
    const backupHelp2 = optionsShellHtmlElement('p', 'help', tHTML('ext.section.backup.help2', tr('ext.button.save')));
    const backupActions = optionsShellElement('div', 'options-shell-backup-actions');
    const exportButton = optionsShellButton('shell-export', 'btn-secondary', tr('ext.button.export'));
    const importButton = optionsShellButton('shell-import', 'btn-secondary', tr('ext.button.import'));
    const resetButton = optionsShellButton('shell-reset', 'btn-secondary', tr('ext.button.reset'));
    const importFile = document.createElement('input');
    importFile.type = 'file';
    importFile.id = 'shell-import-file';
    importFile.className = 'options-shell-sr-only';
    importFile.accept = 'application/json,.json';
    importFile.tabIndex = -1;
    const importFileLabel = optionsShellElement('label', 'options-shell-sr-only', importButton.textContent);
    importFileLabel.htmlFor = 'shell-import-file';
    backupActions.append(exportButton, importButton, resetButton, importFileLabel, importFile);
    backup.append(backupHelp2, backupActions);

    const mainSummary = optionsShellElement('span', 'options-shell-fold-summary');
    const backupSummary = optionsShellElement('span', 'options-shell-fold-summary', tr('ext.d.shell.backupSummary'));
    settingsRegion.append(settingsDisclosure(mainTitle, mainSummary, mainSettings), settingsDisclosure(backupTitle, backupSummary, backup));
    settingsRoot.replaceChildren(settingsRegion);

    let lastSnapshot;
    let pendingConfirmation = null;
    let confirmationReturnFocus = null;
    let migrationSignature = '';
    let overrideSignature = null;
    const appRoot = document.getElementById('app');
    const confirmationBackground = [
      appRoot, settingsRoot, saveBar, stale, migrationBadge, migrationPanel, loadError, status,
    ].filter(Boolean);

    function refreshSaveAccent() {
      updateOptionsSaveAccent(save, !confirmation.hidden, lastSnapshot);
    }

    function setConfirmationBackgroundInert(inert) {
      engine.setInertReason('confirmation', confirmationBackground, inert);
      refreshSaveAccent();
    }

    function canRestoreFocus(element) {
      return Boolean(element?.isConnected && !element.disabled && !element.closest('[hidden], [inert]'));
    }

    function confirmationFocusableElements() {
      return [...confirmation.querySelectorAll(
        'button:not([disabled]), a[href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])',
      )].filter(element => !element.closest('[hidden], [inert]') && element.tabIndex >= 0);
    }

    function closeConfirmation(restoreFocus = true) {
      const returnFocus = confirmationReturnFocus;
      pendingConfirmation = null;
      confirmation.hidden = true;
      setConfirmationBackgroundInert(false);
      confirmationReturnFocus = null;
      if (restoreFocus && canRestoreFocus(returnFocus)) returnFocus.focus();
    }

    function showConfirmation(action) {
      pendingConfirmation = action;
      confirmationReturnFocus = document.activeElement;
      const isAccept = action.type === 'adopt-latest';
      const isReset = action.type === 'reset';
      confirmationMessage.textContent = isAccept
        ? tr('ext.d.shell.acceptConfirm')
        : isReset
          ? tr('ext.d.shell.resetConfirm', tr('ext.button.save'))
          : tr('ext.d.shell.discardConfirm');
      confirmAction.textContent = isAccept
        ? tr('ext.d.shell.acceptLatest')
        : isReset ? tr('ext.button.reset') : tr('ext.d.shell.discard');
      confirmation.hidden = false;
      setConfirmationBackgroundInert(true);
      keepEditing.focus();
    }

    async function runAction(action) {
      if (!confirmation.hidden) return { ok: false, reason: 'modal-open', snapshot: engine.getSnapshot() };
      const result = await engine.dispatch(action);
      render(result.snapshot || engine.getSnapshot());
      if (!result.ok && result.reason === 'needs-confirmation') showConfirmation(action);
      if (action.type === 'save' && result.diagnostic) {
        focusOptionsSaveDiagnostic(result.diagnostic, mainSettings, overrideBody);
      }
      return result;
    }

    function appendMigrationDiff(target, before, after) {
      const from = optionsShellElement('div', 'options-shell-migration-from', `− ${before}`);
      const to = optionsShellElement('div', 'options-shell-migration-to', `+ ${after}`);
      target.append(from, to);
    }

    function renderMigration(migration, viewState) {
      migrationBadge.hidden = !viewState.showMigration;
      setOptionsStatus(migrationBadge, 'warning', tr('ext.migration.badge'));
      migrationBadge.setAttribute('aria-expanded', String(viewState.migrationPanelOpen));
      migrationPanel.hidden = !viewState.migrationPanelOpen;

      const signature = JSON.stringify(migration);
      if (signature === migrationSignature) return;
      migrationSignature = signature;
      migrationPanel.replaceChildren();
      if (!viewState.showMigration) return;

      const migrationHeading = optionsShellElement('h2', 'options-shell-panel-title', tr('ext.d.shell.migrationTitle'));
      const reviewOnlyMessage = migration.summary.reviewOnly
        ? (migration.summary.informationalCount
          ? tr('ext.migration.intro.nothingSafe')
          : tr('ext.migration.intro.nothingToDo', tr('ext.migration.gotIt')))
        : '';
      const intro = [migration.summary.descriptions, reviewOnlyMessage].filter(Boolean).join(' ').trim();
      const description = optionsShellElement('p', 'options-shell-migration-intro', intro);
      migrationPanel.append(migrationHeading, description);

      const actionable = optionsShellElement('div', 'options-shell-migration-list');
      for (const item of migration.actionable) {
        const row = optionsShellElement('article', 'options-shell-migration-item');
        const heading = optionsShellElement('div', 'options-shell-migration-heading');
        const checkbox = document.createElement('input');
        checkbox.type = 'checkbox';
        checkbox.checked = item.selected;
        checkbox.dataset.migrationUid = item.uid;
        const label = optionsShellElement('label', 'options-shell-migration-label');
        label.append(checkbox, optionsShellElement('span', '', optionsShellMessage(item.label)));
        const position = optionsShellElement('span', 'options-shell-migration-position', `#${item.index + 1}`);
        const source = optionsShellElement('span', 'options-shell-migration-source', item.source === 'prefix'
          ? tr('ext.d.shell.sourcePrefix')
          : tr('ext.d.shell.sourceVerbatim'));
        heading.append(label, position, source);
        if (item.effect === 'behavior-change') {
          const effect = optionsShellElement('span', 'options-shell-migration-effect');
          setOptionsStatus(effect, 'warning', tr('ext.migration.effect.behaviorChange'));
          heading.appendChild(effect);
        }
        row.appendChild(heading);

        const diff = optionsShellElement('div', 'options-shell-migration-diff');
        if (item.from !== item.to) appendMigrationDiff(diff, item.from, item.to);
        if (item.fromInputs) {
          item.fromInputs.forEach((input, index) => {
            if (input !== item.toInputs[index]) appendMigrationDiff(diff, input, item.toInputs[index]);
          });
        }
        if (diff.childNodes.length) row.appendChild(diff);
        if (item.effect === 'behavior-change' && item.describe) {
          row.appendChild(optionsShellElement('p', 'options-shell-migration-why', item.describe));
        }
        actionable.appendChild(row);
      }
      if (actionable.childNodes.length) migrationPanel.appendChild(actionable);

      const informational = optionsShellElement('div', 'options-shell-migration-list');
      for (const item of migration.informational) {
        const row = optionsShellElement('article', 'options-shell-migration-item options-shell-migration-readonly');
        row.appendChild(optionsShellElement('strong', 'options-shell-migration-label', optionsShellMessage(item.label)));
        row.appendChild(optionsShellElement('code', 'options-shell-migration-command', item.command));
        row.appendChild(optionsShellElement('p', 'options-shell-migration-note', item.note));
        informational.appendChild(row);
      }
      if (informational.childNodes.length) migrationPanel.appendChild(informational);

      const actions = optionsShellElement('div', 'options-shell-actions');
      const apply = optionsShellButton('shell-migration-apply', 'btn-secondary', tr('ext.migration.apply'));
      apply.disabled = migration.summary.nothingToApply;
      apply.hidden = migration.summary.reviewOnly;
      const keep = optionsShellButton('shell-migration-keep', 'btn-secondary', migration.summary.reviewOnly
        ? tr('ext.migration.gotIt')
        : tr('ext.migration.keep'));
      actions.append(apply, keep);
      migrationPanel.appendChild(actions);
      const hint = migration.summary.reviewOnly
        ? tr('ext.migration.hint.reviewOnly', tr('ext.button.save'))
        : tr('ext.migration.hint.selected', migration.summary.selectedCount,
          migration.summary.actionableCount, tr('ext.button.save'));
      migrationPanel.appendChild(optionsShellElement('p', 'options-shell-migration-hint', hint));


    }

    function createOverrideRow(row) {
      const trElement = document.createElement('tr');
      trElement.dataset.index = String(row.index);

      const repoCell = document.createElement('td');
      const repoLabel = optionsShellElement('label', 'options-shell-sr-only', `${tr('ext.table.repository')} ${row.index + 1}`);
      repoLabel.htmlFor = `shell-override-${row.index}-repo`;
      const repoInput = document.createElement('input');
      repoInput.type = 'text';
      repoInput.id = repoLabel.htmlFor;
      repoInput.dataset.overrideField = 'repo';
      const error = optionsShellElement('p', 'options-shell-override-error');
      error.hidden = true;
      error.id = `shell-override-${row.index}-error`;
      error.setAttribute('aria-live', 'polite');
      repoCell.append(repoLabel, repoInput, error);

      const branchCell = document.createElement('td');
      const branchLabel = optionsShellElement('label', 'options-shell-sr-only', `${tr('ext.table.mainBranch')} ${row.index + 1}`);
      branchLabel.htmlFor = `shell-override-${row.index}-branch`;
      const branchInput = document.createElement('input');
      branchInput.type = 'text';
      branchInput.id = branchLabel.htmlFor;
      branchInput.dataset.overrideField = 'branch';
      branchCell.append(branchLabel, branchInput);

      const actionsCell = document.createElement('td');
      const remove = optionsShellButton(`shell-override-remove-${row.index}`, 'btn-secondary', tr('ext.button.remove'));
      remove.dataset.overrideRemove = String(row.index);
      actionsCell.appendChild(remove);
      trElement.append(repoCell, branchCell, actionsCell);
      return trElement;
    }

    function renderSettings(snapshot) {
      const settings = optionsShellSettingsViewState(snapshot);
      engine.setInertReason('first-load', [settingsRegion], settings.inert);
      if (defaultMain.value !== settings.defaultMain) defaultMain.value = settings.defaultMain;
      defaultMain.disabled = settings.disabled;
      addOverride.disabled = settings.disabled;
      exportButton.disabled = settings.disabled;
      importButton.disabled = settings.disabled;
      resetButton.disabled = settings.disabled;
      importFile.disabled = settings.disabled;
      overrideTable.hidden = settings.showEmptyOverrides;
      overridesEmpty.hidden = !settings.showEmptyOverrides;

      const signature = settings.overrides.map(row => row.index).join(',');
      if (signature !== overrideSignature) {
        overrideBody.replaceChildren(...settings.overrides.map(createOverrideRow));
        overrideSignature = signature;
      }
      for (const row of settings.overrides) {
        const rowElement = overrideBody.querySelector(`tr[data-index="${row.index}"]`);
        if (!rowElement) continue;
        const repoInput = rowElement.querySelector('[data-override-field="repo"]');
        const branchInput = rowElement.querySelector('[data-override-field="branch"]');
        if (repoInput.value !== row.repo) repoInput.value = row.repo;
        if (branchInput.value !== row.branch) branchInput.value = row.branch;
        const error = rowElement.querySelector('.options-shell-override-error');
        error.hidden = !row.validationMessage;
        const errorMessage = !row.validationMessage ? ''
          : row.validationMessage.key === 'ext.validate.override.duplicate'
            ? tr('ext.validate.override.duplicate', row.validationMessage.args[0], row.validationMessage.args[1])
            : tr('ext.validate.override.incomplete', row.validationMessage.args[0]);
        setOptionsStatus(error, 'error', errorMessage);
        const invalidField = row.validationMessage?.key === 'ext.validate.override.duplicate' || !row.repo.trim()
          ? repoInput : branchInput;
        for (const field of [repoInput, branchInput]) {
          if (errorMessage && field === invalidField) {
            field.setAttribute('aria-invalid', 'true');
            field.setAttribute('aria-describedby', error.id);
          } else {
            field.removeAttribute('aria-invalid');
            field.removeAttribute('aria-describedby');
          }
        }
      }
    }

    function render(snapshot) {
      lastSnapshot = snapshot;
      const viewState = optionsShellViewState(snapshot);
      const justSaved = snapshot.status.type === 'success' && snapshot.status.message === tr('ext.status.saved');
      const saveLabels = {
        blocked: snapshot.load.status === 'error' ? '' : tr('ext.status.loading'),
        saved: justSaved ? snapshot.status.message : '',
        dirty: tr('ext.status.unsaved'),
        saving: tr('ext.d.shell.saving'),
      };
      const saveTone = justSaved && viewState.saveState === 'saved' ? 'success'
        : 'info';
      setOptionsStatus(saveState, saveTone, saveLabels[viewState.saveState]);
      saveState.dataset.state = viewState.saveState;
      save.disabled = viewState.saveDisabled;
      refreshSaveAccent();
      discard.disabled = viewState.discardDisabled;

      stale.hidden = !viewState.showStaleBanner;
      loadError.hidden = !viewState.showLoadError;
      setOptionsStatus(loadErrorMessage, 'error', snapshot.load.errorMessage || tr('ext.error.loadFailed'));
      retry.disabled = viewState.retryDisabled;
      const showResult = viewState.showStatus && !justSaved;
      status.hidden = (!snapshot.saveRefusal && !showResult) || !snapshot.load.loaded;
      setOptionsStatus(saveRefusal, 'error', snapshot.saveRefusal);
      statusMessage.className = `options-shell-status-text ${snapshot.status.type}`;
      setOptionsStatus(statusMessage, snapshot.status.type, showResult ? snapshot.status.message : '');
      preserveOptionsFocus(migrationPanel, () => renderMigration(snapshot.migration, viewState),
        () => migrationPanel.hidden ? (!migrationBadge.hidden ? migrationBadge : saveBar) : migrationPanel,
        previous => equivalentMigrationControl(migrationPanel, previous));
      mainSummary.textContent = mainBranchSummary(snapshot.globalSettings);
      renderSettings(snapshot);
    }

    statusClose.addEventListener('click', () => {
      void runAction({ type: 'dismiss-status' });
      if (!save.disabled) save.focus();
    });
    save.addEventListener('click', () => { void runAction({ type: 'save' }); });
    discard.addEventListener('click', () => { void runAction({ type: 'discard' }); });
    keepEditing.addEventListener('click', () => closeConfirmation());
    confirmAction.addEventListener('click', async () => {
      if (!pendingConfirmation) return;
      const returnFocus = confirmationReturnFocus;
      const action = pendingConfirmation.type === 'reset'
        ? pendingConfirmation
        : { ...pendingConfirmation, confirmed: true };
      pendingConfirmation = null;
      confirmation.hidden = true;
      let result;
      try {
        result = await runAction(action);
      } finally {
        closeConfirmation(false);
      }
      if (!result.ok && engine.getSnapshot().load.retryAvailable) retry.focus();
      else (canRestoreFocus(returnFocus) ? returnFocus : save).focus();
    });
    document.addEventListener('keydown', event => {
      if (event.isComposing || event.keyCode === 229) return;
      if (confirmation.hidden) return;
      if (event.key === 'Escape') {
        event.preventDefault();
        // Closing lifts inert from the page, so prevent the same key from reaching another view.
        event.stopImmediatePropagation();
        closeConfirmation();
        return;
      }
      if (event.key === 'Tab') {
        const focusable = confirmationFocusableElements();
        if (!focusable.length) {
          event.preventDefault();
          confirmation.focus();
          return;
        }
        const activeIndex = focusable.indexOf(document.activeElement);
        const lastIndex = focusable.length - 1;
        if (event.shiftKey && activeIndex <= 0) {
          event.preventDefault();
          focusable[lastIndex].focus();
        } else if (!event.shiftKey && (activeIndex < 0 || activeIndex === lastIndex)) {
          event.preventDefault();
          focusable[0].focus();
        }
      }
    });
    document.addEventListener('focusin', event => {
      if (!confirmation.hidden && !confirmation.contains(event.target)) keepEditing.focus();
    });
    staleAccept.addEventListener('click', () => { void runAction({ type: 'adopt-latest' }); });
    retry.addEventListener('click', async () => {
      const hadFocus = document.activeElement === retry;
      const result = await runAction({ type: 'retry-load' });
      if (!hadFocus || (document.activeElement !== document.body && document.activeElement !== retry)) return;
      if (result.ok) window.optionsReplica.showPage();
      else if (!retry.disabled) retry.focus();
    });
    migrationBadge.addEventListener('click', () => { void runAction({ type: 'migration-panel-toggle' }); });
    migrationPanel.addEventListener('change', event => {
      const checkbox = event.target.closest('[data-migration-uid]');
      if (!checkbox) return;
      void runAction({
        type: 'migration-selection',
        uid: checkbox.dataset.migrationUid,
        selected: checkbox.checked,
      });
    });
    migrationPanel.addEventListener('click', event => {
      const button = event.target.closest('#shell-migration-apply, #shell-migration-keep');
      if (!button) return;
      void runAction({ type: button.id === 'shell-migration-apply' ? 'migration-apply' : 'migration-keep' }).then(result => {
        if (!result.ok) return;
        if (!migrationBadge.hidden) migrationBadge.focus();
        else if (!save.disabled) save.focus();
        else (discard.disabled ? saveBar : discard).focus();
      });
    });
    defaultMain.addEventListener('input', () => {
      void runAction({ type: 'main-patch', value: defaultMain.value });
    });
    overrideBody.addEventListener('input', event => {
      const input = event.target.closest('[data-override-field]');
      const row = input?.closest('tr[data-index]');
      if (!input || !row) return;
      const patch = { [input.dataset.overrideField]: input.value };
      void runAction({ type: 'override-patch', index: Number(row.dataset.index), patch });
    });
    addOverride.addEventListener('click', async () => {
      const result = await runAction({ type: 'override-add' });
      if (!result.ok) return;
      const lastIndex = result.snapshot.globalSettings.repoMainBranch.length - 1;
      overrideBody.querySelector(`#shell-override-${lastIndex}-repo`)?.focus();
    });
    overrideBody.addEventListener('click', async event => {
      const button = event.target.closest('[data-override-remove]');
      if (!button) return;
      const index = Number(button.dataset.overrideRemove);
      const result = await runAction({ type: 'override-remove', index });
      if (!result.ok) return;
      const nextIndex = Math.min(index, result.snapshot.globalSettings.repoMainBranch.length - 1);
      if (nextIndex >= 0) overrideBody.querySelector(`#shell-override-${nextIndex}-repo`)?.focus();
      else addOverride.focus();
    });
    exportButton.addEventListener('click', () => { void runAction({ type: 'export-saved' }); });
    importButton.addEventListener('click', () => importFile.click());
    importFile.addEventListener('change', () => {
      const file = importFile.files?.[0];
      importFile.value = '';
      if (file) void runAction({ type: 'import-file', file });
    });
    resetButton.addEventListener('click', () => showConfirmation({ type: 'reset' }));

    render(engine.getSnapshot());
    engine.subscribe(render);
  },
});
