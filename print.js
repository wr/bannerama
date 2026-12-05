// The printer at the top of the page. It prints one of a handful of banners, picked by chance,
// and the button beside it prints another. The print follows the app's Watch It Print
// (PrintRoll.swift), made calm: the head sweeps the whole way across the paper once for each
// band, there and back, laying all the band's ink at once, while the paper runs steadily on.
// With no script, or with reduced motion, one banner is simply there.
(() => {
  const press = document.querySelector('.press');
  if (!press || matchMedia('(prefers-reduced-motion: reduce)').matches) return;

  const feedBox = press.querySelector('.feed'), paper = feedBox.querySelector('.paper');
  const title = paper.querySelector('img'), carriage = press.querySelector('.carriage');
  const belt = press.querySelector('#qt');
  const gears = [...press.querySelectorAll('.teeth')].map(g => [...g.children]);

  // an ImageWriter II's speeds, in inches and seconds
  const PRINT = 1435 / 144, SEEK = 24, FORM_FEED = 3.3;
  const BAND = 1;                  // inches of banner to a sweep: nine times a real head's, so it can be watched
  const TAKES = 14;                // seconds a banner takes, however long it is
  const CLEAR = 2.5;               // inches the finished banner runs clear of the pins

  // Where the paper sits threaded through the printer, ready to print: a screen's worth of
  // blank fanfold out past the head, then the banner's first inch, just as print() starts.
  const threaded = () => paper.offsetWidth - title.offsetLeft - 1.42 * feedBox.offsetHeight / 9.5;
  paper.style.transform = `translateX(${threaded()}px)`;

  const BANNERS = [
    ['welcome-home', 4928, 'A banner on continuous fanfold paper. It says Welcome Home in rainbow letters, with balloons at each end.'],
    ['title', 4224, 'A banner that says Bannerama in rainbow letters, with a birthday cake at each end.'],
    ['go-team', 3520, 'A black-and-white banner that says Go Team! with a trophy and a soccer ball. Each color has become its own black pattern.'],
    ['class-of', 3520, 'A blue two-line banner: Congratulations in large letters over Class of 2027 in small ones, with a graduation cap at each end.'],
    ['halloween', 4224, 'An orange banner that says Happy Halloween in blackletter, with a pumpkin at one end and a ghost at the other.'],
    ['valentine', 3520, 'A banner that says Be Mine. Its letters are filled with tiny hearts, and it has a heart at each end.'],
  ];
  const again = press.querySelector('.again');
  const pause = ms => new Promise(done => setTimeout(done, ms));
  let run = 0;                                             // goes up with each banner, so an old print knows to stop

  // puts the next banner on the paper, out of sight, and waits until it can be drawn
  let pile = [];
  async function load() {
    if (!pile.length) {
      pile = BANNERS.map(b => [Math.random(), b]).sort((a, b) => a[0] - b[0]).map(b => b[1]);
      if (pile.at(-1)[2] === title.alt && pile.length > 1) pile.unshift(pile.pop());      // never the same one twice running
    }
    const [name, wide, words] = pile.pop();
    paper.querySelector('canvas')?.remove();
    paper.classList.remove('inked');
    title.src = `img/${name}.png`;
    title.width = wide;
    title.alt = words;
    press.style.setProperty('--odd', Math.round(wide / 704) % 2);
    await Promise.race([title.decode().catch(() => {}), pause(4000)]);
  }

  // the banner that is out runs on and away, to make room for the next
  function away() {
    const far = feedBox.offsetWidth + 40, inch = feedBox.offsetHeight / 9.5;
    return new Promise(done => {
      let start;
      const frame = now => {
        start ??= now;
        const t = Math.min(1, (now - start) / 700), gone = t * t;
        paper.style.transform = `translateX(${-far * gone}px)`;
        turn(far * gone / inch);
        t < 1 ? requestAnimationFrame(frame) : done();
      };
      requestAnimationFrame(frame);
    });
  }

  // fresh paper runs quickly out of the printer, up to where the next banner starts
  function feedIn() {
    const inch = feedBox.offsetHeight / 9.5, from = paper.offsetWidth, to = threaded();
    return new Promise(done => {
      let start;
      const frame = now => {
        start ??= now;
        const t = Math.min(1, (now - start) / 900), x = from + (to - from) * (1 - (1 - t) ** 3);
        paper.style.transform = `translateX(${x}px)`;
        turn((from - x) / inch);
        t < 1 ? requestAnimationFrame(frame) : done();
      };
      requestAnimationFrame(frame);
    });
  }

  // the gears on the platen's shaft, turned as far as `feed` inches of paper take them
  const turn = feed => {
    const turned = feed / 0.42;                              // the paper goes at the roller's own speed
    for (const teeth of gears) {
      teeth.forEach((tooth, k) => {
        const a = turned + k * 2 * Math.PI / teeth.length, facing = Math.cos(a);
        if (facing <= 0.08) { tooth.setAttribute('width', 0); return; }
        const gap = 0.1 * facing, x0 = Math.max(-0.5, -0.5 * Math.sin(a) - gap / 2), x1 = Math.min(0.5, -0.5 * Math.sin(a) + gap / 2);
        tooth.setAttribute('x', x0.toFixed(3));
        tooth.setAttribute('width', Math.max(0, x1 - x0).toFixed(3));
        tooth.setAttribute('fill-opacity', (0.06 + 0.24 * facing).toFixed(2));
      });
    }
  };

  async function print() {
    const mine = run;
    const W = title.naturalWidth, H = title.naturalHeight, ppi = H / 9.5;
    if (!W) throw new Error('no banner');

    // where the banner's ink is: anything that is not paper, a fold or a hole
    const read = Object.assign(document.createElement('canvas'), { width: W, height: H }).getContext('2d', { willReadFrequently: true });
    read.drawImage(title, 0, 0);
    const px = read.getImageData(0, 0, W, H).data;
    const inked = new Uint8Array(W * H);
    let top = H, bottom = -1;
    for (let y = Math.round(0.6 * ppi); y < H - Math.round(0.6 * ppi); y++) {
      for (let x = 0; x < W; x++) {
        const i = (y * W + x) * 4, r = px[i], g = px[i + 1], b = px[i + 2];
        if (Math.max(r, g, b) - Math.min(r, g, b) < 48 && r + g + b > 420) continue;
        inked[y * W + x] = 1;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    if (bottom < 0) throw new Error('no ink');
    const across = (bottom - top + 1) / ppi;                 // the head's travel, measured from the banner's bottom edge

    const bandPx = ppi * BAND, n = Math.ceil(W / bandPx);
    const starts = Array.from({ length: n + 1 }, (_, b) => Math.min(W, Math.round(b * bandPx)));
    const feedAt = b => starts[Math.min(n, b + 1)] / ppi;

    // the steps: what the printer does, and when
    const steps = [];
    let head = 0, feed = 1;                                 // the head is at home, with an inch of paper past it
    const add = (kind, band, to, feedTo, seconds) => {
      steps.push({ kind, band, x0: head, x1: to ?? head, f0: feed, f1: feedTo ?? feed, real: seconds });
      head = to ?? head; feed = feedTo ?? feed;
    };
    for (let b = 0; b < n; b++) {
      let any = false;
      for (let y = top; y <= bottom && !any; y++) {
        for (let x = starts[b]; x < starts[b + 1]; x++) if (inked[y * W + x]) { any = true; break; }
      }
      if (any) {
        // blank paper goes by in one feed, up to where this band begins
        const from = starts[b] / ppi;
        if (from - feed > 0.02) add('feed', b, null, from, (from - feed) / FORM_FEED + 0.1);
        // then the paper keeps moving while the head sweeps, so nothing jumps: the band is all
        // past the pins as the sweep ends
        add('print', b, head < across / 2 ? across : 0, feedAt(b), across / PRINT + 0.06);
      }
    }
    if (head > 0.02) add('seek', n, 0, null, head / SEEK + 0.04);
    const clear = W / ppi + CLEAR;
    add('feed', n, null, clear, Math.min(4, (clear - feed) / FORM_FEED + 0.1) * 6);         // the last run is slow enough to see
    const work = steps.reduce((sum, s) => sum + s.real, 0);
    let t = 0;
    for (const s of steps) { s.t0 = t; t += s.real * TAKES / work; s.t1 = t; }

    // the canvas the ink goes down on
    const canvas = Object.assign(document.createElement('canvas'), { width: W, height: H });
    canvas.setAttribute('aria-hidden', 'true');
    const ctx = canvas.getContext('2d'), out = ctx.createImageData(W, H), to = out.data;
    paper.append(canvas);
    paper.classList.add('inked');

    // lays `s`'s band of ink from where its sweep began as far as `at`
    const lay = (s, at) => {
      const a = across - Math.max(s.x0, at), z = across - Math.min(s.x0, at);
      const r0 = Math.max(top, top + Math.floor(a * ppi)), r1 = Math.min(bottom + 1, top + Math.ceil(z * ppi));
      const c0 = starts[s.band], c1 = starts[s.band + 1];
      for (let y = r0; y < r1; y++) {
        for (let x = c0; x < c1; x++) {
          if (!inked[y * W + x]) continue;
          const i = (y * W + x) * 4;
          to[i] = px[i]; to[i + 1] = px[i + 1]; to[i + 2] = px[i + 2]; to[i + 3] = 255;
        }
      }
      if (r1 > r0) ctx.putImageData(out, 0, 0, c0, r0, c1 - c0, r1 - r0);
    };

    const smooth = v => v * v * (3 - 2 * v);
    // a sweep, and the paper under it, run at a steady speed; a move without printing starts and stops gently
    const moment = (s, now) => {
      const u = Math.max(0, Math.min(1, (now - s.t0) / (s.t1 - s.t0))), v = s.kind === 'print' ? u : smooth(u);
      return { head: s.x0 + (s.x1 - s.x0) * v, feed: s.f0 + (s.f1 - s.f0) * v };
    };

    // the page is measured once, and again if the window changes, not on every frame
    let inch, lead;
    const measure = () => { inch = feedBox.offsetHeight / 9.5; lead = paper.offsetWidth - title.offsetLeft; };
    measure();
    addEventListener('resize', measure);
    const draw = m => {
      // the paper's place when `feed` inches of the banner are past the pins
      paper.style.transform = `translateX(${(lead - (m.feed + 0.42) * inch).toFixed(2)}px)`;
      const u = (bottom + 1) / ppi - m.head;
      carriage.style.setProperty('--u', u);
      belt.setAttribute('patternTransform', `translate(0 ${(u % 0.065).toFixed(4)})`);
      turn(m.feed);
    };

    let at = 0, clock = 0, last, finished;
    const whenDone = new Promise(done => { finished = done; });
    const frame = now => {
      if (mine !== run) { removeEventListener('resize', measure); return finished(); }
      clock += Math.min(0.25, (now - (last ?? now)) / 1000);   // a stall is a pause, not a jump
      last = now;
      while (at < steps.length && steps[at].t1 <= clock) {
        if (steps[at].kind === 'print') lay(steps[at], steps[at].x1);
        at++;
      }
      if (at >= steps.length) {
        const end = steps.at(-1);
        draw({ head: end.x1, feed: end.f1 });
        paper.style.transform = '';
        removeEventListener('resize', measure);
        return finished();
      }
      const s = steps[at], m = moment(s, clock);
      if (s.kind === 'print') lay(s, m.head);
      draw(m);
      requestAnimationFrame(frame);
    };
    draw({ head: 0, feed: 1 });
    requestAnimationFrame(frame);
    return whenDone;
  }

  // one banner, from the pile to the paper; anything wrong, and it is simply there
  async function go(first) {
    again.disabled = true;
    try {
      if (!first) await away();
      run++;
      await load();
      if (first) paper.style.transform = `translateX(${threaded()}px)`;
      else await feedIn();
      await print();
    } catch {
      paper.querySelector('canvas')?.remove();
      paper.classList.remove('inked');
      paper.style.transform = '';
    }
    again.disabled = false;
  }
  again.hidden = false;
  again.addEventListener('click', () => go(false));
  go(true);
})();
