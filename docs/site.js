const rows = [...document.querySelectorAll('[data-group]')];
const search = document.querySelector('#q');
const group = document.querySelector('#group');
const empty = document.querySelector('#empty');
const labels = rows.map(row => (row.closest('.findings') ? row.textContent : (row.querySelector('summary') || row).innerText).toLowerCase());
function filter() {
  const term = search.value.trim().toLowerCase();
  let visible = 0;
  rows.forEach((row, i) => {
    row.hidden = !labels[i].includes(term) || (group?.value && group.value !== row.dataset.group);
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
  if (row?.tagName === 'DETAILS') {
    if (row.hidden) reset();
    row.open = true;
    row.scrollIntoView();
  }
}
search.addEventListener('input', filter);
group?.addEventListener('change', filter);
document.querySelector('#clear').addEventListener('click', reset);
window.addEventListener('hashchange', reveal);
filter();
reveal();
