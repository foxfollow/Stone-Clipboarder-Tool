/* Landing page behaviour. The page is complete without it: the Quick Picker
   demo then stays open and still. */
{
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];

  /* ---- Copy button ---- */
  $$('[data-copy]').forEach(button => {
    const source = document.getElementById(button.dataset.copy);
    const label = button.textContent;
    button.hidden = false;
    button.addEventListener('click', async () => {
      try {
        await navigator.clipboard.writeText(source.textContent);
        button.textContent = button.dataset.done;
        setTimeout(() => { button.textContent = label; }, 1800);
      } catch {
        getSelection().selectAllChildren(source);
      }
    });
  });

  /* ---- Mobile menu closes after a choice ---- */
  const menu = $('nav details');
  menu?.addEventListener('click', event => { if (event.target.closest('a')) menu.open = false; });

  /* ---- Quick Picker demo ---- */
  const demo = $('.demo');
  const input = $('.find input', demo), list = $('.rows', demo), none = $('.none', demo);
  const rows = $$('.rows [role=option]', demo), chips = $$('.picker .chip', demo);
  const drop = $('.drop', demo), steps = $$('.how li', demo), toggle = $('.how button', demo);
  let kind = 'all', category = '', selected = rows[0];

  const visible = () => rows.filter(row => !row.hidden);

  const select = row => {
    selected = row;
    rows.forEach(r => r.setAttribute('aria-selected', String(r === row)));
    if (!row) { input.removeAttribute('aria-activedescendant'); return; }
    input.setAttribute('aria-activedescendant', row.id);
    const top = row.offsetTop, bottom = top + row.offsetHeight;
    if (top < list.scrollTop) list.scrollTop = top;
    else if (bottom > list.scrollTop + list.clientHeight) list.scrollTop = bottom - list.clientHeight;
  };

  const filter = () => {
    const words = input.value.toLowerCase().split(/\s+/).filter(Boolean);
    rows.forEach(row => {
      const { kinds, cats, app } = row.dataset;
      const text = row.textContent.toLowerCase();
      row.hidden = !(
        (kind === 'all' || kinds.split(' ').includes(kind)) &&
        (!category || cats.split(' ').includes(category)) &&
        words.every(word =>
          word.startsWith('is:') ? `${kinds} ${cats}`.includes(word.slice(3)) :
          word.startsWith('app:') ? app.includes(word.slice(4)) :
          text.includes(word)));
    });
    none.hidden = visible().length > 0;
    select(visible()[0]);
  };

  const press = chip => {
    if (chip.dataset.kind) kind = chip.dataset.kind;
    else category = category === chip.dataset.cat ? '' : chip.dataset.cat;
    chips.forEach(c => c.setAttribute('aria-pressed',
      String(c.dataset.kind ? c.dataset.kind === kind : c.dataset.cat === category)));
    filter();
  };

  const reset = () => {
    input.value = ''; category = ''; kind = 'all';
    press(chips[0]);
    list.scrollTop = 0;
  };

  /* ⌥S as in the app: the filters go, the row stays selected among its
     neighbours. */
  const showInList = () => {
    const row = selected;
    if (!row) return;
    reset();
    select(row);
    list.scrollTop = row.offsetTop - (list.clientHeight - row.offsetHeight) / 2;
  };

  const paste = row => {
    if (!row) return;
    const copy = $('.out', row).cloneNode(true);
    copy.hidden = false;
    drop.replaceChildren(copy);
    drop.classList.remove('caret');
  };

  /* Like the app, the picker gets out of the way after a paste; here it comes
     back so the visitor can try something else. */
  let peek;
  const pasteAndShow = row => {
    if (!row) return;
    paste(row);
    demo.classList.add('peek');
    clearTimeout(peek);
    peek = setTimeout(() => demo.classList.remove('peek'), 1900);
  };

  chips.forEach(chip => chip.addEventListener('click', () => press(chip)));
  rows.forEach(row => row.addEventListener('click', () => { select(row); pasteAndShow(row); }));
  input.addEventListener('input', filter);
  input.addEventListener('keydown', event => {
    const shown = visible(), at = shown.indexOf(selected);
    if (event.altKey && event.code === 'KeyS') { showInList(); event.preventDefault(); return; }
    if (event.key === 'ArrowDown') select(shown[Math.min(at + 1, shown.length - 1)]);
    else if (event.key === 'ArrowUp') select(shown[Math.max(at - 1, 0)]);
    else if (event.key === 'Enter') pasteAndShow(selected);
    else if (event.key === 'Escape') reset();
    else return;
    event.preventDefault();
  });

  /* The demo plays by itself until someone touches it or presses Pause. */
  const scenes = [{ type: 'bank' }, { type: 'release' }, { chip: 'phone' }];
  let wanted = !matchMedia('(prefers-reduced-motion: reduce)').matches;
  let onScreen = false, run = 0, playing = false, scene = 0;

  const step = n => steps.forEach((li, i) => li.classList.toggle('on', i === n));

  const play = async () => {
    const id = ++run;
    const wait = ms => new Promise((resolve, reject) =>
      setTimeout(() => (id === run ? resolve() : reject(new Error('stopped'))), ms));
    playing = true;
    clearTimeout(peek);
    demo.classList.remove('peek');
    demo.classList.add('play');
    try {
      for (;;) {
        const { type, chip } = scenes[scene % scenes.length];
        demo.classList.remove('open');
        reset();
        drop.replaceChildren();
        drop.classList.add('caret');
        step(-1);
        await wait(900);
        step(0);
        await wait(350);
        demo.classList.add('open');
        await wait(1000);
        step(1);
        if (chip) press(chips.find(c => c.dataset.cat === chip));
        else for (const letter of type) { input.value += letter; filter(); await wait(130); }
        await wait(1300);
        step(2);
        await wait(500);
        paste(selected);
        demo.classList.remove('open');
        await wait(2600);
        scene += 1;
      }
    } catch { /* stopped: halt() has already put the demo in its open state */ }
  };

  const halt = () => {
    run += 1;
    playing = false;
    step(-1);
    demo.classList.remove('play', 'open');
  };

  const sync = () => {
    const should = wanted && onScreen && !document.hidden;
    if (should && !playing) play();
    if (!should && playing) halt();
    toggle.textContent = wanted ? toggle.dataset.pause : toggle.dataset.play;
  };

  toggle.hidden = false;
  toggle.addEventListener('click', () => { wanted = !wanted; sync(); });
  const takeOver = () => { if (wanted) { wanted = false; sync(); } };
  $('.stage', demo).addEventListener('pointerdown', takeOver);
  $('.picker', demo).addEventListener('focusin', takeOver);
  document.addEventListener('visibilitychange', sync);
  new IntersectionObserver(entries => {
    onScreen = entries[entries.length - 1].isIntersecting;
    sync();
  }, { threshold: 0.35 }).observe($('.stage', demo));

  filter();

  /* ---- A page theme set with data-theme wins over the system's ---- */
  const root = document.documentElement;
  const theme = () => $$('source[data-dark]').forEach(source => {
    const set = root.dataset.theme;
    source.media = set ? (set === 'dark' ? 'all' : 'not all') : '(prefers-color-scheme: dark)';
  });
  theme();
  new MutationObserver(theme).observe(root, { attributes: true, attributeFilter: ['data-theme'] });
}
