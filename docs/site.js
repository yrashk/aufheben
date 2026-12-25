const rows = [...document.querySelectorAll('[data-group]')];
const search = document.querySelector('#q');
const group = document.querySelector('#group');
const empty = document.querySelector('#empty');
const labels = rows.map(row => {
  if (row.closest('.findings')) return row.textContent.toLowerCase();
  const text = (row.querySelector('summary') || row).textContent;
  if (!row.dataset.section) return text.toLowerCase();
  const headings = [...row.querySelectorAll('th')].map(th => th.textContent);
  const scenario = [...row.querySelectorAll(':scope > .scenario, :scope > .invariant')].map(p => p.textContent);
  return [row.dataset.section, text, ...scenario, ...headings].join(' ').toLowerCase();
});
function filter() {
  const term = search.value.trim().toLowerCase();
  let visible = 0;
  rows.forEach((row, i) => {
    const selected = group?.value;
    const matches = selected === 'Ranked families' ? !row.dataset.section :
      !selected || selected === row.dataset.group;
    row.hidden = !matches || !labels[i].includes(term);
    if (!row.hidden) visible++;
  });
  empty.hidden = visible !== 0;
  document.querySelector('output').textContent = visible + ' of ' + rows.length;
}
function reset() {
  search.value = '';
  if (group) group.value = '';
  filter();
}
function reveal() {
  const row = document.getElementById(location.hash.slice(1));
  if (row?.closest('.supplement')) {
    row.closest('.supplement').open = true;
    row.scrollIntoView();
  }
  if (row?.matches('[data-worker]')) {
    row.closest('details').open = true;
    const button = row.querySelector('[data-outcome="0"]') ||
      row.querySelector('[data-outcome="1"]') || row.querySelector('[data-outcome="3"]') ||
      row.querySelector('button');
    if (button?.getAttribute('aria-expanded') === 'false') button.click();
    row.scrollIntoView({block: 'start'});
  }
  if (row?.matches('.matrix tr')) {
    const property = row.closest('[data-group]');
    if (property.hidden) reset();
    property.open = row.closest('details').open = true;
    const evidence = row.querySelector('.evidence');
    if (evidence) evidence.open = true;
    row.scrollIntoView({block: 'start'});
  }
  if (row?.tagName === 'DETAILS') {
    if (row.closest('[data-group][hidden]')) reset();
    for (let section = row; section; section = section.parentElement?.closest('details')) {
      section.open = true;
    }
    row.scrollIntoView();
  }
}
search?.addEventListener('input', filter);
group?.addEventListener('change', filter);
document.querySelector('#clear')?.addEventListener('click', reset);
window.addEventListener('hashchange', reveal);
if (search) filter();

const results = document.querySelector('#results');
results?.addEventListener('click', event => {
  const button = event.target.closest('button[data-outcome]');
  if (!button) return;
  const previous = results.querySelector('[aria-expanded="true"]');
  previous?.setAttribute('aria-expanded', 'false');
  results.querySelector('.breakdown')?.remove();
  if (previous === button) return;
  const worker = button.closest('tr');
  const list = document.createElement('tr');
  list.className = 'breakdown';
  const cell = list.insertCell();
  cell.colSpan = worker.cells.length;
  const title = document.createElement('strong');
  title.textContent = worker.cells[0].textContent + ' · ' + button.closest('td').dataset.label;
  cell.append(title);
  for (const property of rows) {
    const target = document.getElementById('result-' + worker.dataset.worker + '--' + property.id);
    if (!target || target.dataset.outcome !== button.dataset.outcome) continue;
    const link = document.createElement('a');
    link.href = '#' + target.id;
    link.textContent = property.id;
    link.addEventListener('click', () => {
      if (location.hash === link.hash) reveal();
    });
    cell.append(link);
  }
  worker.after(list);
  button.setAttribute('aria-expanded', 'true');
  worker.scrollIntoView({block: 'nearest'});
});

const sortButtons = document.querySelectorAll('#implementations [data-sort]');
const alphabetical = new Intl.Collator('en', {sensitivity: 'base'});
for (const button of sortButtons) {
  button.addEventListener('click', () => {
    const key = button.dataset.sort;
    const current = button.closest('th').getAttribute('aria-sort');
    const descending = current ? current === 'ascending' : key === 'matches';
    for (const other of sortButtons) {
      other.closest('th').removeAttribute('aria-sort');
      other.querySelector('span').textContent = '↕';
    }
    button.closest('th').setAttribute('aria-sort', descending ? 'descending' : 'ascending');
    button.querySelector('span').textContent = descending ? '↓' : '↑';
    const compare = key === 'matches' ? (a, b) => a - b : alphabetical.compare;
    const ordered = [...rows].sort((a, b) =>
      compare(a.dataset[key], b.dataset[key]) * (descending ? -1 : 1));
    document.querySelector('#implementations tbody').append(...ordered);
  });
}
reveal();

// Use the displayed text, preserving whitespace even in column-sensitive languages.
const snippetNames = {
  sh: 'Shell', bash: 'Bash', cpp: 'C++', csharp: 'C#', fsharp: 'F#', ts: 'TypeScript',
  cobolfree: 'COBOL', json: 'JSON', ocaml: 'OCaml', lisp: 'Common Lisp'
};
for (const pre of document.querySelectorAll('.reading .prose pre')) {
  let header = pre.closest('.listing')?.querySelector('.codehead');
  if (!header) {
    const lang = pre.querySelector('code')?.className.match(/\blanguage-([\w-]+)/)?.[1];
    if (!lang || lang === 'text') continue;
    header = document.createElement('div');
    header.className = 'codehead';
    header.textContent = snippetNames[lang] || lang[0].toUpperCase() + lang.slice(1);
    const block = document.createElement('div');
    block.className = 'listing';
    pre.before(block);
    pre.tabIndex = 0;
    block.append(header, pre);
  }
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = 'Copy example';
  button.setAttribute('aria-live', 'polite');
  header.append(button);
  let timer;
  button.addEventListener('click', async () => {
    clearTimeout(timer);
    try {
      await navigator.clipboard.writeText(pre.textContent);
      button.textContent = 'Copied';
    } catch {
      pre.focus();
      window.getSelection().selectAllChildren(pre);
      button.textContent = 'Selected · copy manually';
    }
    timer = setTimeout(() => { button.textContent = 'Copy example'; }, 3000);
  });
}

// Keep the full table of contents usable without JavaScript.
const finder = document.querySelector('.chapter-search');
const chapters = [...document.querySelectorAll('.chapters')];
if (finder && chapters.length) {
  finder.hidden = false;
  const input = finder.querySelector('input');
  const status = finder.querySelector('[role=status]');
  // Read each section once. Include fenced examples and inline API names,
  // but leave the copy controls and the results tables out of the index.
  const records = new Map();
  function index(link, nodes) {
    const body = nodes.map(node => (node.querySelector('pre') || node).textContent)
      .join(' ').replace(/\s+/g, ' ').trim();
    records.set(link, { title: link.textContent.toLowerCase(), body, lower: body.toLowerCase() });
  }
  for (const link of finder.parentElement.querySelectorAll('a[href^="#"]')) {
    const target = document.getElementById(link.hash.slice(1));
    if (target?.id === 'start') {
      index(link, [target.firstElementChild]);
    } else if (target && link.closest('.chapters')) {
      const nodes = [];
      for (let node = target.nextElementSibling; node && !/^H[1-6]$/.test(node.tagName);
           node = node.nextElementSibling) nodes.push(node);
      index(link, nodes);
    } else if (target && ['frontend', 'guide', 'native'].includes(target.id)) {
      const nodes = [];
      for (const node of target.children) {
        if (/^H[3-6]$/.test(node.tagName)) break;
        if (!node.matches('.docbar')) nodes.push(node);
      }
      index(link, nodes);
    }
  }
  let expanded;
  function findChapter() {
    const term = input.value.trim().toLowerCase();
    if (term && !expanded) expanded = chapters.map(section => section.open);
    let count = 0;
    for (const [link, { title, body, lower }] of records) {
      link.querySelector('.match')?.remove();
      const offset = lower.indexOf(term);
      const heading = title.includes(term);
      const found = heading || offset >= 0;
      if (link.closest('.chapters')) link.hidden = !found;
      link.classList.toggle('found', Boolean(term && found));
      if (!found) continue;
      count++;
      if (heading) continue;
      const snippet = document.createElement('small');
      snippet.className = 'match';
      const start = Math.max(0, offset - 24);
      const end = offset + term.length;
      const mark = document.createElement('mark');
      mark.textContent = body.slice(offset, end);
      snippet.append((start ? '…' : '') + body.slice(start, offset), mark,
        body.slice(end, end + 36) + (body.length > end + 36 ? '…' : ''));
      link.append(snippet);
    }
    chapters.forEach((section, i) => {
      section.hidden = !section.querySelector('a:not([hidden])');
      if (term) section.open = !section.hidden;
      else if (expanded) section.open = expanded[i];
    });
    if (!term) expanded = undefined;
    status.textContent = term ? (count ? count + (count === 1 ? ' section' : ' sections') : 'No matching sections') : '';
  }
  input.addEventListener('input', findChapter);
  input.addEventListener('keydown', event => {
    if (event.key === 'Enter') {
      event.preventDefault();
      finder.parentElement.querySelector('a.found')?.click();
    }
  });
}

// The full set of reference outcomes remains readable without scripting.
const receipt = document.querySelector('.receipt');
if (receipt) {
  const controls = receipt.querySelector('.receipt-controls');
  const prices = receipt.querySelectorAll('li');
  const table = receipt.querySelector('table');
  const status = receipt.querySelector('[role=status]');
  function replayReceipt() {
    const n = Number(controls.querySelector('[name=read]').value);
    const limit = controls.querySelector('[name=limit]').value;
    const row = table.querySelector(`[data-read="${n}"][data-limit="${limit}"]`);
    prices.forEach((price, i) => {
      price.classList.toggle('unused', i >= n);
      price.setAttribute('aria-label', price.textContent + (i >= n ? ' unread' : ' read'));
    });
    const sum = Array.from(prices).slice(0, n).map(el => el.textContent).join(' + ');
    const result = row.cells[3].textContent;
    const total = row.cells[1].textContent;
    status.dataset.result = result;
    status.textContent = result + ' · ' + (n > 1 ? sum + ' = ' : '') + total +
      (result === 'Pass' ? ' < ' : ' ≥ ') + limit;
  }
  replayReceipt();
  table.hidden = true;
  controls.hidden = false;
  controls.addEventListener('change', replayReceipt);
  window.addEventListener('pageshow', replayReceipt);
}
