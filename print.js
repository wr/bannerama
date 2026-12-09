(() => {
  const button = document.querySelector('.wordmark');
  const feed = button.querySelector('.feed');
  const printer = button.querySelector('.printer');
  const hint = button.querySelector('.hint');
  const status = document.querySelector('.print-status');
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const banners = [
    { text: 'Bannerama', image: 'name' },
    { text: 'IT IS YOUR BIRTHDAY.', style: 'birthday' },
    { text: 'Welcome Home', image: 'welcome-home' },
    { text: 'PC LOAD LETTER', style: 'error' },
    { text: 'Be Mine', image: 'valentine' }
  ];
  let index = 0;
  let busy = false;

  button.addEventListener('click', async () => {
    if (busy) return;
    busy = true;
    const next = (index + 1) % banners.length;
    const banner = banners[next];
    const strip = document.createElement('span');
    strip.className = 'strip';
    const old = feed.firstElementChild;
    try {
      if (banner.image) {
        const img = new Image();
        img.alt = banner.text;
        img.src = 'img/' + banner.image + '.png';
        if (next !== 0) img.className = 'sample';
        await img.decode();
        strip.append(img);
      } else {
        const message = document.createElement('strong');
        message.className = banner.style;
        message.textContent = banner.text;
        strip.append(message);
      }
      feed.append(strip);
      if (!reduced.matches) {
        // Both sheets advance together, with fresh ink emerging on the right of the pins.
        const timing = { duration: 2160, delay: 160, fill: 'both', easing: 'steps(108)' };
        button.classList.add("printing-now");
        const head = printer.animate([{ opacity: 0 }, { opacity: 1, offset: .06 },
          { opacity: 1, offset: .92 }, { opacity: 0 }], 2520);
        const out = old.animate({ transform: ['translateX(0)', 'translateX(100%)'] }, timing);
        const incoming = strip.animate({ transform: ['translateX(-100%)', 'translateX(0)'] }, timing);
        await head.finished;
        old.remove();
        out.cancel();
        incoming.cancel();
      } else {
        old.remove();
      }
      index = next;
      hint.textContent = index ? 'print another' : 'don’t click here';
      status.textContent = banner.text;
    } catch {
      strip.remove();
      status.textContent = 'Couldn’t print that banner. Try again.';
    } finally {
      button.classList.remove("printing-now");
      busy = false;
    }
  });
})();
