/** @typedef {{
 * mount: (root: HTMLElement, engine: OptionsEngine) => void,
 * select: (kind: OptionsButtonKind, reveal?: boolean) => void,
 * open: (kind: OptionsButtonKind, uid: string, field?: 'face'|'command') => void,
 * target: () => ({mode: 'add'|'edit'|'replace', kind: OptionsButtonKind, uid: string|null}|undefined)
 * }} OptionsEditor */
function fitsFieldLimit(value, limit) {
  return typeof value === 'string' && Number.isInteger(limit) && limit >= 0 && value.length <= limit;
}

/** @returns {string} */
function appendFaceCharacter(face, addition, limit) {
  const current = typeof face === 'string' ? face : '';
  const next = typeof addition === 'string' ? addition : '';
  return fitsFieldLimit(current + next, limit) ? current + next : current;
}

/** @returns {string[]} */
function variablesForKind(kind) {
  if (typeof kind !== 'string' || !Object.hasOwn(BUTTON_KINDS, kind)) return [];
  return [...new Set([...APP_VARIABLES, ...BUTTON_KINDS[kind].variables])];
}
function requiresPresetConfirmation(button) {
  return button?.presetReplacementNeedsConfirmation === true;
}
function buttonMoveAction(source, kind, uid, direction) {
  const list = source?.buttons?.[kind] || [];
  const index = list.findIndex(button => button.uid === uid);
  if (index < 0 || (direction !== -1 && direction !== 1)) return null;
  if (direction < 0) {
    const beforeUid = list[index - 1]?.uid;
    return beforeUid ? { type: 'button-move', kind, uid, beforeUid } : null;
  }
  if (index >= list.length - 1) return null;
  return { type: 'button-move', kind, uid, beforeUid: list[index + 2]?.uid ?? null };
}
function exampleValuesForKind(kind, context) {
  const pullRequest = context?.pullRequest || {};
  const issue = context?.issue || {};
  const isPullRequest = kind === 'pr' || kind === 'pr-list';
  const branch = pullRequest.branch;
  const candidateValues = {
    repo: context?.repo,
    owner: context?.owner,
    main: pullRequest.base,
    number: isPullRequest ? pullRequest.number : issue.number,
    branch,
    base: pullRequest.base,
    branch_underbar: typeof branch === 'string' ? branch.replace(/\//g, '_') : undefined,
    cd: context?.repoPath,
  };
  const values = {};
  for (const name of variablesForKind(kind)) {
    const value = candidateValues[name];
    if (typeof value === 'string' || typeof value === 'number') values[name] = value;
  }
  return values;
}

function shellDisplayValue(value) {
  const text = String(value);
  if (/^(?:~\/)?[A-Za-z0-9_./-]+$/.test(text)) return text;
  return `'${text.replace(/'/g, "'\\''")}'`;
}

/** @returns {{text: string, unsupported: string[], missing: string[]}} */
function expandExampleTemplate(template, kind, context) {
  const source = typeof template === 'string' ? template : '';
  const values = exampleValuesForKind(kind, context);
  const allowed = new Set(variablesForKind(kind));
  const unsupported = new Set();
  const missing = new Set();
  const text = source.replace(/\{(\w+)\}/g, (token, name) => {
    if (!allowed.has(name)) {
      unsupported.add(name);
      return token;
    }
    if (!Object.hasOwn(values, name)) {
      missing.add(name);
      return token;
    }
    if (name === 'cd') return `cd ${shellDisplayValue(values[name])}`;
    return String(values[name]);
  });
  return { text, unsupported: [...unsupported], missing: [...missing] };
}

/** @returns {string[]} */
function splitCommandSteps(command) {
  const source = typeof command === 'string' ? command : '';
  if (!source) return [];
  const steps = [];
  const stack = [];
  const compoundWords = new Set([
    'case', 'do', 'done', 'elif', 'else', 'esac', 'fi', 'for', 'function',
    'if', 'select', 'then', 'until', 'while',
  ]);
  let quote = '';
  let escaped = false;
  let comment = false;
  let start = 0;

  for (let index = 0; index < source.length; index += 1) {
    const character = source[index];
    if (comment) {
      if (character === '\n') comment = false;
      continue;
    }
    if (escaped) {
      escaped = false;
      continue;
    }
    if (quote) {
      if (quote !== "'" && character === '\\') {
        escaped = true;
      } else if (character === quote) {
        quote = '';
      }
      continue;
    }
    if (character === '\\') {
      escaped = true;
      continue;
    }
    if (character === "'" || character === '"' || character === '`') {
      quote = character;
      continue;
    }
    if (character === '[' && source[index + 1] === '[') return [source];
    if (/[A-Za-z_]/.test(character) && !/[A-Za-z0-9_]/.test(source[index - 1] || '')) {
      const word = source.slice(index).match(/^[A-Za-z_][A-Za-z0-9_]*/)?.[0];
      if (compoundWords.has(word)) return [source];
    }
    if (character === '#' || (character === '<' && source[index + 1] === '<')) return [source];
    if (character === '(' || character === '{') {
      stack.push(character === '(' ? ')' : '}');
      continue;
    }
    if (character === ')' || character === '}') {
      if (stack.pop() !== character) return [source];
      continue;
    }
    if (character === '&' && source[index + 1] === '&' && stack.length === 0) {
      if (source[index - 1] === '&' || source[index + 2] === '&') return [source];
      const step = source.slice(start, index).trim();
      if (!step) return [source];
      steps.push(step);
      start = index + 2;
      index += 1;
    }
  }

  if (quote || escaped || stack.length) return [source];
  const last = source.slice(start).trim();
  if (!last) return [source];
  steps.push(last);
  return steps;
}

/** @returns {{type: 'input-move', kind: string, buttonUid: string, fromIndex: number, beforeIndex: number}|null} */
function inputMoveAction(kind, buttonUid, inputs, fromIndex, beforeIndex) {
  if (!Array.isArray(inputs) || typeof kind !== 'string' || typeof buttonUid !== 'string'
    || !Number.isInteger(fromIndex) || !Number.isInteger(beforeIndex)
    || fromIndex < 0 || fromIndex >= inputs.length || beforeIndex < 0 || beforeIndex > inputs.length
    || beforeIndex === fromIndex || beforeIndex === fromIndex + 1) return null;
  return { type: 'input-move', kind, buttonUid, fromIndex, beforeIndex };
}

/** @returns {number} */
function inputMoveTargetIndex(fromIndex, beforeIndex) {
  return beforeIndex > fromIndex ? beforeIndex - 1 : beforeIndex;
}

/** @returns {boolean} */
function canAddClaudeInput(count) {
  return Number.isInteger(count) && count >= 0 && count < MAX_CLAUDE_INPUTS;
}

/** @param {KeyboardEvent} event @returns {boolean} */
function isImeCompositionKeyEvent(event) {
  return event?.isComposing === true || event?.keyCode === 229;
}
function makeElement(tag, className, text) {
  const element = document.createElement(tag);
  if (className) element.className = className;
  if (text !== undefined) element.textContent = text;
  return element;
}

function makeButton(label, className, action) {
  const button = makeElement('button', className, label);
  button.type = 'button';
  if (action) button.dataset.editorAction = action;
  return button;
}

function singleLineClaudeInput(value) {
  return value.replace(/\r\n|[\r\n\u2028\u2029]/g, ' ');
}

function commandMirror(document, value, kind) {
  const allowed = new Set(variablesForKind(kind));
  const fragment = document.createDocumentFragment();
  for (const part of value.split(/(\{\w+\})/)) {
    if (allowed.has(part.slice(1, -1)) && part.startsWith('{') && part.endsWith('}')) {
      const mark = document.createElement('mark');
      mark.textContent = part;
      fragment.append(mark);
    } else {
      fragment.append(document.createTextNode(part));
    }
  }
  return fragment;
}

const VARIABLE_COPY = {
  cd: () => tr('ext.d.variable.cd'),
  repo: () => tr('ext.d.variable.repo'),
  owner: () => tr('ext.d.variable.owner'),
  number: () => tr('ext.d.variable.number'),
  branch: () => tr('ext.d.variable.branch'),
  branch_underbar: () => tr('ext.d.variable.branchUnderbar'),
  base: () => tr('ext.d.variable.base'),
  main: () => tr('ext.d.variable.main'),
};

function editorField(label, name, multiline = false) {
  const field = makeElement('div', 'editor-field');
  const caption = makeElement('label', 'editor-field-label', label);
  const control = makeElement(multiline ? 'textarea' : 'input', 'editor-control');
  control.dataset.field = name;
  control.id = `editor-field-${name}`;
  caption.htmlFor = control.id;
  control.spellcheck = false;
  if (multiline) control.rows = 1;
  field.append(caption, control);
  return { field, control, caption };
}

function setEditorValue(control, value, composing) {
  if (control !== composing && control.value !== value) control.value = value;
}

function resizeEditorTextarea(control) {
  if (!control.clientWidth) return;
  const scrollTop = control.scrollTop;
  control.style.height = 'auto';
  control.style.height = `${control.scrollHeight + control.offsetHeight - control.clientHeight}px`;
  control.scrollTop = scrollTop;
}

function renderCommandMirror(mirror, control, kind) {
  if (mirror.dataset.value !== control.value) {
    mirror.replaceChildren(commandMirror(document, control.value, kind));
    mirror.dataset.trailingLine = String(control.value.endsWith('\n'));
    mirror.dataset.value = control.value;
  }
  mirror.style.width = `${control.clientWidth}px`;
  mirror.style.transform = `translate(${-control.scrollLeft}px, ${-control.scrollTop}px)`;
}

function insertEditorText(control, text) {
  const start = control.selectionStart;
  const end = control.selectionEnd;
  control.focus({ preventScroll: true });
  // Native insertion preserves the textarea undo history in Chrome.
  if (!document.execCommand('insertText', false, text)) {
    control.setRangeText(text, start, end, 'end');
    control.dispatchEvent(new Event('input', { bubbles: true }));
  }
}

function editorAddTitle(kind) {
  switch (kind) {
    case 'pr': return tr('ext.d.replica.add.pr');
    case 'pr-list': return tr('ext.d.replica.add.prList');
    case 'issue': return tr('ext.d.replica.add.issue');
    case 'issue-list': return tr('ext.d.replica.add.issueList');
    case 'repo': return tr('ext.d.replica.add.repo');
  }
}

function presetChoices(kind, button) {
  const stored = button && JSON.stringify(toStoredButton(button));
  return BUTTON_KINDS[kind].presets.filter(preset => stored !== JSON.stringify(toStoredButton({
    ...preset, label: preset.description,
  })));
}

function panelButton(label, handler, className = 'btn-secondary') {
  const button = makeButton(label, className, '');
  button.addEventListener('click', handler);
  return button;
}

function createOptionsEditor(root, engine) {
  let state = { mode: 'add', kind: 'pr', uid: null };
  let snapshot = engine.getSnapshot();
  let view;
  let editView;
  let composing;
  let compositionStart;
  let choiceId = 0;
  let lastText;
  let replacementRevision;
  let dragRow;
  let confirmation;
  let confirmationSource;
  const replica = () => window.optionsReplica;
  const buttonFor = () => snapshot.buttons[state.kind]?.find(button => button.uid === state.uid);
  const sameTarget = target => state === target;
  const showPanel = () => {
    if (window.matchMedia('(max-width: 1000px)').matches) root.scrollIntoView({ block: 'start' });
  };

  async function dispatch(type, fields = {}, onEdit) {
    const target = state;
    const revision = engine.getSnapshot().revision;
    const pending = engine.dispatch({ type, kind: target.kind, uid: target.uid, ...fields });
    // Row actions mutate the engine synchronously, before its queued notification.
    if (onEdit && engine.getSnapshot().revision !== revision) onEdit();
    const result = await pending;
    if (!result.ok && result.reason !== 'needs-confirmation' && sameTarget(target)) {
      setOptionsStatus(view.status, 'error', tr('ext.d.editor.cannotUpdate'));
    }
    return result;
  }

  function transition(mode, kind, uid = null) {
    const keepEdit = state.kind === kind && state.uid === uid && editView && uid !== null;
    state = { mode, kind, uid };
    confirmation = null;
    confirmationSource = null;
    dragRow = null;
    if (!keepEdit) {
      lastText = null;
      replacementRevision = undefined;
      editView = null;
    }
    if (mode === 'edit') {
      editView ||= buildEdit();
      view = editView;
    } else {
      view = buildChoices(mode === 'replace');
    }
    preserveOptionsFocus(root, () => {
      root.replaceChildren(view.surface);
      refresh();
    }, () => view.surface);
    replica()?.refreshEditorTarget();
  }

  function buildSurface(headingText) {
    const surface = makeElement('section', 'options-editor-panel');
    const header = makeElement('header', 'editor-heading');
    const heading = makeElement('h2', '', headingText);
    heading.id = 'editor-heading';
    surface.setAttribute('aria-labelledby', heading.id);
    surface.tabIndex = -1;
    header.append(heading);
    const content = makeElement('div', 'editor-content');
    const status = makeElement('div', 'editor-status');
    status.setAttribute('role', 'status');
    surface.append(header, content, status);
    return { surface, header, title: heading, content, status };
  }

  function buildChoices(replacing) {
    const panel = buildSurface(replacing ? tr('ext.d.editor.choosePreset') : editorAddTitle(state.kind));
    const count = makeElement('span', 'editor-count');
    panel.header.append(count);
    if (replacing) {
      const back = panelButton('‹', backToEdit, 'editor-quiet');
      back.setAttribute('aria-label', tr('ext.d.editor.back'));
      panel.header.prepend(back);
      panel.content.append(makeElement('p', 'editor-copy', tr('ext.d.editor.replaceHelp')));
    }
    const list = makeElement('div', 'editor-choices');
    const limit = makeElement('p', 'editor-copy');
    panel.content.append(limit, list);
    return { ...panel, count, list, limit, signature: null };
  }

  function refreshChoices() {
    const replacing = state.mode === 'replace';
    const button = buttonFor();
    const buttons = snapshot.buttons[state.kind] || [];
    const full = buttons.length >= MAX_BUTTONS;
    const presets = presetChoices(state.kind, replacing ? button : null);
    const available = snapshot.load.loaded && (!full || replacing);
    view.count.textContent = replacing ? button.face : tr('ext.d.editor.addCount', buttons.length, MAX_BUTTONS);
    view.limit.hidden = replacing || !full;
    view.limit.textContent = full ? tr('ext.d.editor.limitReached') : '';
    if (confirmation && confirmationSource !== JSON.stringify(toStoredButton(button))) confirmation = null;
    const signature = JSON.stringify([available, presets.map(preset => preset.id), confirmation]);
    if (signature === view.signature) return;
    view.signature = signature;
    const choices = replacing ? presets : [...presets, {
      id: '', face: tr('ext.d.editor.addBlank'), description: tr('ext.d.editor.addBlankDescription'),
    }];
    view.list.replaceChildren(...choices.map(preset => {
      const row = makeElement('div', 'editor-choice');
      const action = panelButton(replacing ? tr('ext.d.editor.replace') : tr('ext.d.editor.add'),
        () => replacing ? choosePreset(preset) : addButton(preset.id));
      action.disabled = !available;
      const name = makeElement('span', 'terminal-command-button', preset.face);
      name.id = `editor-choice-name-${++choiceId}`;
      action.id = `editor-choice-action-${choiceId}`;
      action.setAttribute('aria-labelledby', `${action.id} ${name.id}`);
      row.append(name, makeElement('p', 'editor-copy', preset.description), action);
      if (confirmation === preset.id) {
        const prompt = makeElement('div', 'editor-replace-confirm');
        const cancel = panelButton(tr('ext.d.editor.keep'), () => {
          confirmation = null;
          refreshChoices();
          view.list.children[choices.indexOf(preset)]?.querySelector('button')?.focus();
        });
        cancel.dataset.cancelReplace = '';
        const accept = panelButton(tr('ext.d.editor.replace'), () => replacePreset(preset.id, true));
        const question = makeElement('p', '', tr('ext.d.editor.confirmReplace', preset.name));
        question.id = `editor-choice-question-${choiceId}`;
        for (const control of [cancel, accept]) control.setAttribute('aria-describedby', question.id);
        prompt.append(question, cancel, accept);
        row.append(prompt);
      }
      return row;
    }));
  }

  async function addButton(presetId) {
    const target = state;
    const result = await dispatch(presetId ? 'preset-add' : 'button-add', presetId ? { presetId } : {});
    if (result.createdUid && sameTarget(target)) open(target.kind, result.createdUid);
  }

  async function replacePreset(presetId, confirmed = false) {
    const target = state;
    const result = await dispatch('preset-replace', { presetId, ...(confirmed ? { confirmed } : {}) });
    if (state.kind !== target.kind || state.uid !== target.uid) return;
    if (result.ok) open(target.kind, target.uid);
    else if (state.mode === 'replace' && result.reason === 'needs-confirmation') askReplacement(presetId);
  }

  function askReplacement(presetId) {
    confirmation = presetId;
    confirmationSource = JSON.stringify(toStoredButton(buttonFor()));
    refreshChoices();
    view.list.querySelector('[data-cancel-replace]')?.focus();
  }

  function choosePreset(preset) {
    if (requiresPresetConfirmation(buttonFor())) askReplacement(preset.id);
    else void replacePreset(preset.id);
  }

  function wireText(control, apply, claude = false) {
    control.addEventListener('focus', () => {
      if (control.tagName === 'TEXTAREA') lastText = control;
    });
    control.addEventListener('compositionstart', () => {
      composing = control;
      compositionStart = control.value;
      void engine.dispatch({ type: 'editor-composition', active: true });
    });
    control.addEventListener('compositionend', () => {
      if (composing !== control) return;
      composing = null;
      if (control.value !== compositionStart) applyInput();
      void engine.dispatch({ type: 'editor-composition', active: false });
    });
    function applyInput() {
      if (!root.contains(control)) return;
      if (claude) {
        const text = singleLineClaudeInput(control.value);
        if (text !== control.value) {
          const cursor = singleLineClaudeInput(control.value.slice(0, control.selectionStart)).length;
          control.value = text;
          control.setSelectionRange(cursor, cursor);
        }
      }
      apply(control.value);
    }
    control.addEventListener('input', event => {
      if (control.tagName === 'TEXTAREA') measureTextarea(control);
      if (!event.isComposing && composing !== control) applyInput();
    });
    if (!claude) return;
    control.addEventListener('paste', event => {
      const text = event.clipboardData?.getData('text/plain');
      if (typeof text !== 'string' || text === singleLineClaudeInput(text) || composing === control) return;
      event.preventDefault();
      insertEditorText(control, singleLineClaudeInput(text));
    });
    control.addEventListener('beforeinput', event => {
      if (!event.isComposing && ['insertLineBreak', 'insertParagraph'].includes(event.inputType)) event.preventDefault();
    });
    control.addEventListener('keydown', event => {
      if (event.key === 'Enter' && !isImeCompositionKeyEvent(event)) event.preventDefault();
    });
  }

  function insertVariable(name, menu, toggle) {
    const control = lastText?.isConnected ? lastText : editView.command;
    insertEditorText(control, `{${name}}`);
    menu.hidden = true;
    toggle.setAttribute('aria-expanded', 'false');
    control.scrollIntoView({ block: 'nearest' });
  }

  function disclosure(button, content) {
    function setOpen(open) {
      content.hidden = !open;
      button.setAttribute('aria-expanded', String(open));
    }
    setOpen(false);
    button.addEventListener('click', () => setOpen(content.hidden));
    return () => {
      if (content.hidden) return false;
      setOpen(false);
      button.focus();
      return true;
    };
  }

  const mirrors = new WeakMap();

  function highlightedTextarea(control, className) {
    const wrap = makeElement('div', className);
    const mask = makeElement('div', 'editor-mirror-mask');
    const mirror = makeElement('div', 'editor-mirror');
    mask.setAttribute('aria-hidden', 'true');
    mask.append(mirror);
    wrap.append(mask, control);
    mirrors.set(control, mirror);
    control.addEventListener('scroll', () => renderCommandMirror(mirror, control, state.kind));
    return wrap;
  }

  function measureTextarea(control) {
    resizeEditorTextarea(control);
    renderCommandMirror(mirrors.get(control), control, state.kind);
  }

  function buildEdit() {
    const panel = buildSurface('');
    const place = makeElement('span', 'editor-count', replica()?.describePlace(state.kind));
    const close = panelButton('×', closeEdit, 'editor-quiet editor-close');
    close.setAttribute('aria-label', tr('ext.d.editor.close'));
    panel.header.append(place, close);

    const command = editorField(tr('ext.field.command'), 'command', true);
    command.field.append(highlightedTextarea(command.control, 'editor-command'));
    const menu = makeElement('div', 'editor-variable-menu');
    const toggle = makeButton(tr('ext.d.editor.variables'), 'editor-link', '');
    command.caption.after(toggle);
    const closeVariables = disclosure(toggle, menu);
    for (const name of variablesForKind(state.kind)) {
      const choice = panelButton(`{${name}}`, () => insertVariable(name, menu, toggle), 'editor-link');
      menu.append(choice, makeElement('span', '', VARIABLE_COPY[name]()));
    }
    const commandError = makeElement('p', 'editor-field-error');
    commandError.id = 'editor-command-error';
    commandError.hidden = true;
    panel.content.append(command.field, commandError, menu);
    wireText(command.control, command => void dispatch('button-patch', { patch: { command } }));

    const example = makeElement('div', 'editor-example');
    const oneLine = makeElement('code', 'editor-example-line');
    const steps = makeElement('ol', 'editor-example-steps');
    const expand = makeButton(tr('ext.d.editor.showAll'), 'editor-link', '');
    disclosure(expand, steps);
    expand.addEventListener('click', () => {
      expand.textContent = steps.hidden ? tr('ext.d.editor.showAll') : tr('ext.d.collapse');
      measure();
    });
    expand.addEventListener('blur', measure);
    example.append(makeElement('span', '', tr('ext.d.editor.exampleTitle')), oneLine, expand, steps);
    const warning = makeElement('p', 'editor-field-error');
    panel.content.append(example, warning);

    const inputHeader = makeElement('div', 'editor-input-heading');
    const inputCount = makeElement('span', 'editor-count');
    const rows = makeElement('div', 'editor-input-rows');
    const reorderHint = makeElement('p', 'editor-copy editor-reorder-hint', tr('ext.claudeInput.reorder.hint'));
    reorderHint.id = 'editor-reorder-hint';
    const add = panelButton(tr('ext.d.editor.add'), async () => {
      const target = state;
      const result = await dispatch('input-add', { buttonUid: state.uid });
      if (result.ok && sameTarget(target)) rows.lastElementChild?.querySelector('textarea')?.focus();
    }, 'editor-link');
    inputHeader.append(makeElement('h3', '', tr('ext.field.claudeInputs')), inputCount, add);
    const inputLimit = makeElement('p', 'editor-copy', tr('ext.d.editor.inputLimit', MAX_CLAUDE_INPUTS));
    const inputWarning = makeElement('p', 'editor-field-error', tr('ext.field.claudeInputs.warn'));
    const inputList = makeElement('div', 'editor-input-list');
    inputList.append(rows, reorderHint);
    panel.content.append(inputHeader, inputList, inputLimit, inputWarning);

    const fields = makeElement('div', 'editor-fields');
    const face = editorField(tr('ext.field.face'), 'face');
    face.control.maxLength = FACE_MAX_LENGTH;
    const faceError = makeElement('p', 'editor-field-error');
    faceError.id = 'editor-face-error';
    faceError.hidden = true;
    const label = editorField(tr('ext.field.tooltip'), 'label');
    const palette = makeElement('div', 'editor-palette');
    const emoji = makeButton('☺', 'editor-quiet editor-emoji-toggle', '');
    emoji.setAttribute('aria-label', tr('ext.card.palette.label'));
    const faceBox = makeElement('div', 'editor-face-box');
    faceBox.append(face.control, emoji);
    face.field.append(faceBox);
    const closePalette = disclosure(emoji, palette);
    for (const character of FACE_EMOJI) {
      const choice = panelButton(character, () => {
        const next = appendFaceCharacter(face.control.value, character, FACE_MAX_LENGTH);
        if (next !== face.control.value) void dispatch('button-patch', { patch: { face: next } });
        palette.hidden = true;
        emoji.setAttribute('aria-expanded', 'false');
        face.control.focus();
      }, 'editor-quiet');
      choice.setAttribute('aria-label', tr('ext.card.palette.tooltip', character));
      palette.append(choice);
    }
    for (const [name, control] of [['face', face.control], ['label', label.control]]) {
      wireText(control, value => void dispatch('button-patch', { patch: { [name]: value } }));
    }
    fields.append(face.field, label.field, faceError, palette);
    panel.content.append(fields);

    const footer = makeElement('footer', 'editor-footer');
    const replace = panelButton(tr('ext.d.editor.replacePreset'), () => {
      transition('replace', state.kind, state.uid);
      view.surface.focus();
    }, 'editor-quiet');
    const duplicate = panelButton(tr('ext.card.duplicate'), async () => {
      const target = state;
      const result = await dispatch('button-duplicate');
      if (result.createdUid && sameTarget(target)) open(target.kind, result.createdUid);
    }, 'editor-quiet');
    const move = direction => {
      const action = buttonMoveAction(snapshot, state.kind, state.uid, direction);
      if (action) void dispatch('button-move', { beforeUid: action.beforeUid });
    };
    const left = panelButton('←', () => move(-1), 'editor-quiet');
    const right = panelButton('→', () => move(1), 'editor-quiet');
    left.setAttribute('aria-label', tr('ext.d.replica.move.left'));
    right.setAttribute('aria-label', tr('ext.d.replica.move.right'));
    const remove = panelButton(tr('ext.card.delete'), deleteButton, 'editor-quiet editor-delete');
    const last = makeElement('p', 'editor-copy editor-last', tr('ext.d.editor.deleteUnavailable'));
    footer.append(replace, duplicate, left, right, remove, last);
    panel.surface.append(footer);
    return { ...panel, command: command.control, commandError, closeVariables, closePalette, face: face.control, faceError,
      label: label.control, oneLine, expand, steps, warning, rows, reorderHint, inputCount, add, inputLimit, inputWarning,
      replace, duplicate, left, right, remove, last };
  }

  function buildRow(hint) {
    const row = makeElement('div', 'editor-input-row');
    const handle = makeButton('⠿', 'editor-quiet editor-handle', '');
    handle.draggable = true;
    handle.addEventListener('focus', () => {
      if (handle.matches?.(':focus-visible')) handle.scrollIntoView({ block: 'nearest' });
    });
    const control = makeElement('textarea', 'editor-control editor-input');
    control.rows = 1;
    control.spellcheck = false;
    const index = () => [...view.rows.children].indexOf(row);
    wireText(control, value => {
      const at = index();
      if (at >= 0) void dispatch('input-patch', { buttonUid: state.uid, inputIndex: at, value });
    }, true);
    const remove = panelButton('×', async () => {
      const target = state;
      const at = index();
      if (at < 0) return;
      const result = await dispatch('input-remove', { buttonUid: state.uid, inputIndex: at }, () => row.remove());
      if (result.ok && sameTarget(target)) {
        (view.rows.children[Math.min(at, view.rows.children.length - 1)]?.querySelector('textarea') || view.add).focus();
      }
    }, 'editor-quiet');
    handle.addEventListener('keydown', event => {
      if (isImeCompositionKeyEvent(event)) return;
      const at = index();
      if (at < 0) return;
      if (event.key !== 'ArrowUp' && event.key !== 'ArrowDown') return;
      event.preventDefault();
      void moveInput(at, event.key === 'ArrowUp' ? at - 1 : at + 2);
    });
    handle.addEventListener('dragstart', event => {
      if (index() < 0) return;
      dragRow = row;
      event.dataTransfer.effectAllowed = 'move';
      event.dataTransfer.setData('text/plain', String(index()));
    });
    handle.addEventListener('dragend', () => { dragRow = null; });
    row.addEventListener('dragover', event => { if (dragRow) event.preventDefault(); });
    row.addEventListener('drop', event => {
      if (!dragRow || index() < 0) return;
      event.preventDefault();
      const from = [...view.rows.children].indexOf(dragRow);
      const rect = row.getBoundingClientRect();
      const before = index() + Number(event.clientY >= rect.top + rect.height / 2);
      dragRow = null;
      void moveInput(from, before);
    });
    handle.title = hint.textContent;
    handle.setAttribute('aria-describedby', hint.id);
    row.append(handle, highlightedTextarea(control, 'editor-row-text'), remove);
    return row;
  }

  async function moveInput(from, before) {
    const target = state;
    const action = inputMoveAction(state.kind, state.uid, buttonFor().claudeInputs, from, before);
    if (!action) return;
    const row = view.rows.children[from];
    const destination = view.rows.children[before] || null;
    const result = await dispatch(action.type, action, () => view.rows.insertBefore(row, destination));
    if (result.ok && sameTarget(target)) view.rows.children[inputMoveTargetIndex(from, before)]?.firstElementChild.focus();
  }

  function validationField(control, error, message) {
    error.hidden = !message;
    error.textContent = message;
    if (message) {
      control.setAttribute('aria-invalid', 'true');
      control.setAttribute('aria-describedby', error.id);
    } else {
      control.removeAttribute('aria-invalid');
      control.removeAttribute('aria-describedby');
    }
  }

  function refreshEdit(button) {
    for (const name of ['face', 'label']) setEditorValue(view[name], button[name], composing);
    setEditorValue(view.command, button.command.replace(/\r\n?/g, '\n'), composing);
    view.title.textContent = buttonFace(button);
    const list = snapshot.buttons[state.kind];
    const index = list.indexOf(button);
    const single = list.length <= 1;
    const focused = document.activeElement;
    view.left.hidden = view.right.hidden = single;
    view.left.disabled = index <= 0;
    view.right.disabled = index >= list.length - 1;
    if (focused === view.left && view.left.disabled && !view.right.disabled) view.right.focus();
    if (focused === view.right && view.right.disabled && !view.left.disabled) view.left.focus();
    view.replace.hidden = presetChoices(state.kind, button).length === 0;
    view.duplicate.disabled = list.length >= MAX_BUTTONS;
    view.remove.disabled = single;
    view.last.hidden = !single;
    const errors = button.validation?.errors || [];
    validationField(view.face, view.faceError, errors.includes('face') ? tr('ext.validate.localFace') : '');
    validationField(view.command, view.commandError, errors.includes('command') ? tr('ext.validate.localCommand') : '');
    const context = replica()?.getExampleContext() || {};
    const command = expandExampleTemplate(view.command.value, state.kind, context);
    view.multilineExample = /[\r\n]/.test(command.text);
    view.oneLine.textContent = command.text.replace(/\r\n|[\r\n]/g, ' ⏎ ');
    if (!view.steps.hidden || view.exampleText !== command.text) {
      view.steps.replaceChildren(...splitCommandSteps(command.text).map(step => {
        const item = makeElement('li', '');
        item.append(makeElement('code', '', step));
        return item;
      }));
      view.exampleText = command.text;
    }
    const variableNames = new Set([...command.unsupported, ...command.missing]);
    for (const input of button.claudeInputs) {
      const example = expandExampleTemplate(input, state.kind, context);
      for (const name of [...example.unsupported, ...example.missing]) variableNames.add(name);
    }
    view.warning.hidden = !variableNames.size;
    if (variableNames.size) setOptionsStatus(view.warning, 'warning',
      tr('ext.d.editor.exampleUnsupported', [...variableNames].map(name => `{${name}}`).join(', ')));
    const values = button.claudeInputs;
    const existing = [...view.rows.children];
    if (existing.length > values.length) {
      const previous = existing.map(row => row.inputValue);
      if (JSON.stringify(normalizeClaudeInputs(previous)) === JSON.stringify(values)) {
        existing.forEach((row, index) => {
          if (normalizeClaudeInputs([previous[index]]).length === 0) row.remove();
        });
      }
    }
    while (view.rows.children.length < values.length) view.rows.append(buildRow(view.reorderHint));
    while (view.rows.children.length > values.length) view.rows.lastElementChild.remove();
    [...view.rows.children].forEach((row, index) => {
      const [handle, wrap, remove] = row.children;
      const control = wrap.lastElementChild;
      row.inputValue = values[index];
      setEditorValue(control, values[index].replace(/\r\n?/g, '\n'), composing);
      handle.disabled = values.length < 2;
      handle.setAttribute('aria-label', tr('ext.claudeInput.reorder.aria', index + 1));
      control.setAttribute('aria-label', tr('ext.d.editor.inputLabel', index + 1));
      remove.setAttribute('aria-label', tr('ext.d.editor.inputRemove', index + 1));
    });
    view.inputCount.textContent = `${values.length}/${MAX_CLAUDE_INPUTS}`;
    view.add.disabled = !canAddClaudeInput(values.length);
    view.inputLimit.hidden = !view.add.disabled;
    view.inputWarning.hidden = !button.validation?.warnings.includes('claude-inputs-without-claude-command');
    measure();
  }

  function measure() {
    if (state.mode !== 'edit' || !view?.command) return;
    measureTextarea(view.command);
    for (const row of view.rows.children) measureTextarea(row.children[1].lastElementChild);
    view.expand.disabled = document.activeElement !== view.expand && (!view.oneLine.textContent
      || (!view.multilineExample && view.steps.hidden && view.oneLine.scrollWidth <= view.oneLine.clientWidth));
  }

  function refresh() {
    preserveOptionsFocus(root, () => {
      snapshot = engine.getSnapshot();
      const button = buttonFor();
      if (state.mode !== 'add' && !button) {
        transition('add', state.kind);
      } else if (state.mode !== 'add') {
        if (replacementRevision !== button.replacementRevision) {
          replacementRevision = button.replacementRevision;
          lastText = null;
        }
        if (state.mode === 'edit') {
          refreshEdit(button);
        } else if (presetChoices(state.kind, button).length === 0) {
          const ownedFocus = root.contains(document.activeElement);
          transition('edit', state.kind, state.uid);
          if (ownedFocus) view.command.focus({ preventScroll: true });
        } else {
          refreshChoices();
        }
      } else {
        refreshChoices();
      }
      if (composing && !composing.isConnected) {
        composing = null;
        compositionStart = undefined;
        void engine.dispatch({ type: 'editor-composition', active: false });
      }
    }, () => view.surface);
  }

  function open(kind, uid, field = 'command') {
    snapshot = engine.getSnapshot();
    if (!snapshot.buttons[kind]?.some(button => button.uid === uid)) return;
    if (state.mode !== 'edit' || state.kind !== kind || state.uid !== uid) transition('edit', kind, uid);
    showPanel();
    view[field]?.focus({ preventScroll: true });
    const error = view[`${field}Error`];
    (error && !error.hidden ? error : view[field])?.scrollIntoView({ block: 'nearest' });
  }

  function backToEdit() {
    transition('edit', state.kind, state.uid);
    view.replace.focus();
  }

  function closeEdit() {
    const { kind, uid } = state;
    transition('add', kind);
    replica()?.focusButton(kind, uid);
  }

  async function deleteButton() {
    const target = state;
    const buttons = snapshot.buttons[target.kind];
    const index = buttons.indexOf(buttonFor());
    const adjacent = buttons[index + 1] || buttons[index - 1];
    const result = await dispatch('button-remove');
    if (result.ok && state.kind === target.kind && state.mode === 'add') {
      replica()?.focusButton(target.kind, adjacent?.uid);
    }
  }

  function handleEscape(event) {
    if (event.key !== 'Escape' || isImeCompositionKeyEvent(event) || composing || state.mode === 'add'
      || root.closest('[inert]')) return;
    const anchor = event.target.closest?.('[data-replica-button]');
    if (!root.contains(event.target) && (anchor?.dataset.kind !== state.kind || anchor?.dataset.uid !== state.uid)) return;
    event.preventDefault();
    if (state.mode === 'replace') backToEdit();
    else if (!view.closePalette() && !view.closeVariables()) closeEdit();
  }

  transition('add', state.kind);
  const unsubscribe = engine.subscribe(refresh);
  const observer = new ResizeObserver(measure);
  observer.observe(root);
  document.addEventListener('keydown', handleEscape);
  return {
    select(kind, reveal = false) {
      transition('add', kind);
      if (reveal) {
        showPanel();
        view.surface.focus({ preventScroll: true });
      }
    },
    open,
    target: () => state,
    dispose() {
      unsubscribe();
      observer.disconnect();
      document.removeEventListener('keydown', handleEscape);
    },
  };
}

let optionsEditor;
/** @type {OptionsEditor} */
window.optionsEditor = Object.freeze({
  mount(root, engine) {
    optionsEditor?.dispose();
    optionsEditor = createOptionsEditor(root, engine);
  },
  select(kind, reveal) { optionsEditor?.select(kind, reveal); },
  open(kind, uid, field) { optionsEditor?.open(kind, uid, field); },
  target() { return optionsEditor?.target(); },
});
