// The page changes language where it stands. A sticker of the Languages section brings in the words of the
// page in its language, behind a veil of bars, and the check on its corner jumps to it. A visitor whose browser
// asks for another language Peel speaks is offered it once, in a note that flows out of the header.
(() => {
  const root = document.documentElement;
  const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const CLOSED = "peel.language.offer.closed";
  const PLACE = "peel.language.place";
  const HEAD = 'link[rel="canonical"], meta[name="description"], meta[property^="og:"], meta[name^="twitter:"], '
    + 'script[type="application/ld+json"]';
  // A browser set to block storage throws when storage is touched.
  const stored = (kind, use) => {
    try {
      return use(window[kind]);
    } catch {
      return null;
    }
  };

  const header = document.querySelector(".nav");
  const bar = header.querySelector(".wrap");
  const list = document.querySelector(".languages");
  const cards = [...list.querySelectorAll("a")];
  const home = (code) => cards.find((card) => card.hreflang === code);
  let page = cards.find((card) => card.hasAttribute("aria-current")).hreflang;
  const lerp = (from, to, amount) => from + (to - from) * amount;
  // A click with a modifier key opens a link in a new tab or window, so it is left to the browser.
  const plain = (event) => !(event.metaKey || event.ctrlKey || event.shiftKey || event.altKey);
  // Someone who does not see the page hears the title of the new one, as after a page that loads.
  const told = Object.assign(document.createElement("p"), { className: "visually-hidden" });
  told.setAttribute("role", "status");
  // Every language has the same page, written piece by piece: a piece is what the outermost element that holds
  // words of its own holds. The pieces are noted here, before another script moves them or adds to them, so each
  // is found again wherever it went and takes the words of the same piece of the other page. A piece a script
  // took apart since is left to that script.
  const SPOKEN = ["alt", "aria-label", "aria-roledescription"];
  const piecesOf = (body) => {
    const found = [];
    const walk = (element) => {
      if (/^(script|style|svg|code)$/i.test(element.tagName) || element.lang || element.matches(".in-english")) return;
      const worded = [...element.childNodes].some((node) => node.nodeType === 3 && /\p{L}/u.test(node.nodeValue));
      if (worded) {
        // A count cut short, such as 1.2k, is no word: the page brings it up to date itself.
        if (!/^\d+([.,]\d)?[kM]$/.test(element.textContent.trim())) found.push(element);
        return;
      }
      for (const child of element.children) walk(child);
    };
    walk(body);
    return found;
  };
  const voicedOf = (body) => [...body.querySelectorAll(SPOKEN.map((name) => `[${name}]`).join(", "))];
  const pieces = piecesOf(document.body).map((piece) => [...piece.childNodes]);
  const voiced = voicedOf(document.body);
  document.body.append(told);
  const pages = new Map();
  const written = (code) => {
    if (!pages.has(code)) {
      // A page that does not come in a few seconds is left to the browser: a sticker is a link to it.
      pages.set(code, fetch(home(code).pathname, { signal: AbortSignal.timeout?.(6000) }).then((answer) => {
        if (!answer.ok) throw new Error(`${answer.status}`);
        return answer.text();
      }).then((text) => new DOMParser().parseFromString(text, "text/html")));
      pages.get(code).catch(() => pages.delete(code));
    }
    return pages.get(code);
  };
  const blockOf = (element) => {
    let host = element;
    while (/^(inline|contents)$/.test(getComputedStyle(host).display) && host.parentElement) host = host.parentElement;
    return host;
  };
  // How far past the window bars are still drawn, so a page scrolled meanwhile does not run out of them.
  const BEYOND = 140;
  // The bars glide to their new lines in GLIDES seconds, and leave in LEAVES seconds behind a soft edge that is
  // EDGE of their layer tall. The style sheet holds the last two numbers too.
  const [GLIDES, LEAVES, EDGE] = [0.3, 0.42, 0.3];
  const SIDES = ["top", "right", "bottom", "left"];
  // An ink brighter than this stands on a dark ground, and a darker one on paper: the dimmest ink the page puts
  // on a dark ground and the brightest it puts on paper lie either side of it.
  const BRIGHT = 105;
  const numbered = new WeakMap();
  let boxesSeen = 0;
  // The lines in view of the boxes whose words change, as bars: in the page or in the header, on what ground.
  const linesNow = (turned) => {
    const [clips, lines, hosts] = [new Map(), [], new Map()];
    // What a box that hides its overflow cuts off gets no bar, and a box of no opacity gets none at all, unless
    // its own words left whole, with their paint.
    const seenThrough = (element) => {
      if (!element || element === document.body) return [-1e6, -1e6, 1e6, 1e6];
      if (!clips.has(element)) {
        const outer = seenThrough(element.parentElement);
        const style = getComputedStyle(element);
        if (!outer || (style.opacity === "0" && !element.classList.contains("lang-gone"))) clips.set(element, null);
        else if (/(hidden|clip|auto|scroll)/.test(style.overflowX + style.overflowY)) {
          const box = element.getBoundingClientRect();
          clips.set(element, [Math.max(outer[0], box.left), Math.max(outer[1], box.top),
            Math.min(outer[2], box.right), Math.min(outer[3], box.bottom)]);
        } else clips.set(element, outer);
      }
      return clips.get(element);
    };
    const range = document.createRange();
    for (const [nodes, host] of turned) {
      const [first, last] = [nodes()[0], nodes()[nodes().length - 1]];
      if (!first?.isConnected) continue;
      // A page of the book of themes that is not in front stands turned in space, so its lines get no bar. Nor
      // do the lines of an answer whose question is closed.
      if (host.closest(".book-page:not(.shown)")) continue;
      if (host.closest("details:not([open])") && !host.closest("summary")) continue;
      range.setStartBefore(first);
      range.setEndAfter(last);
      const clip = range.toString().trim() && getComputedStyle(host).visibility === "visible" && seenThrough(host);
      if (!clip) continue;
      for (const box of range.getClientRects()) {
        const [west, east] = [Math.max(box.left, clip[0]), Math.min(box.right, clip[2])];
        const [above, below] = [Math.max(-BEYOND, clip[1]), Math.min(innerHeight + BEYOND, clip[3])];
        if (east - west < 4 || box.bottom < above || box.top > below) continue;
        if (!hosts.has(host)) hosts.set(host, []);
        hosts.get(host).push({ left: west, right: east, top: box.top, bottom: box.bottom });
      }
    }
    for (const [host, boxes] of hosts) {
      if (!numbered.has(host)) numbered.set(host, boxesSeen += 1);
      boxes.sort((a, b) => a.top - b.top || a.left - b.left);
      const rows = [];
      for (const box of boxes) {
        const tall = box.bottom - box.top;
        const row = rows.find((line) => Math.abs((line.top + line.bottom) / 2 - (box.top + box.bottom) / 2) < tall * 0.4
          && box.left - line.right < tall * 2.5 && line.left - box.right < tall * 2.5);
        if (row) {
          Object.assign(row, { left: Math.min(row.left, box.left), right: Math.max(row.right, box.right),
            top: Math.min(row.top, box.top), bottom: Math.max(row.bottom, box.bottom) });
        } else rows.push({ ...box });
      }
      const ink = getComputedStyle(host).color.match(/[\d.]+/g).map(Number);
      const light = 0.2126 * ink[0] + 0.7152 * ink[1] + 0.0722 * ink[2] > BRIGHT;
      const inBar = Boolean(host.closest(".nav"));
      const origin = inBar ? header.getBoundingClientRect() : { left: 0, top: 0 };
      rows.forEach((row, index) => {
        const tall = Math.min(Math.max((row.bottom - row.top) * 0.56, 6), 46);
        lines.push({
          // The same line of the same box, before the words change and after, is one bar.
          key: `${numbered.get(host)}:${index}`,
          group: `${inBar ? "is-bar" : "is-page"} ${light ? "is-light" : "is-dark"}`,
          x: row.left - origin.left, y: (row.top + row.bottom) / 2 - tall / 2 - origin.top,
          w: row.right - row.left, h: tall,
        });
      });
    }
    return lines;
  };
  const rounded = ({ x, y, w, h }) => {
    if (w < 1) return "";
    const f = (number) => number.toFixed(1);
    const r = Math.min(h * 0.32, 10, w / 2);
    const turn = `a${f(r)},${f(r)} 0 0 1`;
    return `M${f(x + r)},${f(y)}h${f(w - 2 * r)}${turn} ${f(r)},${f(r)}v${f(h - 2 * r)}${turn} ${f(-r)},${f(r)}`
      + `h${f(2 * r - w)}${turn} ${f(-r)},${f(-r)}v${f(2 * r - h)}${turn} ${f(r)},${f(-r)}z`;
  };
  const smooth = (share) => share * share * (3 - 2 * share);

  // The veil: a bar over each line in view whose words change, with a band of light across the bars. When the
  // words have changed each bar glides from its old line to its new one, and then the bars leave from the top
  // down as the new words come. The bars of the page lie on the page, so they scroll with it.
  const veil = (turned) => {
    const layers = new Map();
    let [held, inked, painted, down, tall, gliding] = [linesNow(turned), [], [], 0, 1, null];
    // A button changes size with its words: its shape glides to the new size with the bars, and what it holds
    // beside its words goes along. Where each stands in the window is noted before the words change.
    const drawn = (box) => box.width > 0 && box.height > 0;
    const shaped = [...document.querySelectorAll(".pill, .copy")].map((button) => ({
      button,
      stood: button.getBoundingClientRect(),
      inside: button.matches(".pill") ? [...button.children].map((part) => [part, part.getBoundingClientRect()]) : [],
    }));
    let moving = [];
    const rest = () => {
      for (const { button, parts } of moving) {
        for (const side of SIDES) button.style.removeProperty(`--shape-${side}`);
        for (const [part] of parts) part.style.translate = "";
      }
      moving = [];
    };
    const layer = (name) => {
      if (!layers.has(name)) {
        layers.set(name, Object.assign(document.createElement("div"), { className: `lang-skel ${name}` }));
        (name.startsWith("is-bar") ? header : document.body).append(layers.get(name));
      }
      return layers.get(name);
    };
    // Words painted with a gradient have no ink, so they leave whole: those of the old words fade, and those
    // that came with the new ones are away from their first frame.
    const fade = (...how) => {
      const fresh = [];
      for (const element of inked.flatMap((host) => [host, ...host.querySelectorAll("*")])) {
        const style = getComputedStyle(element);
        if (painted.includes(element) || (style.webkitBackgroundClip || style.backgroundClip) !== "text") continue;
        fresh.push(element);
        element.classList.add("lang-paint", "lang-gone", ...how);
      }
      painted.push(...fresh);
      return fresh;
    };
    // The layers of the page are laid over the window as it stands, a little past it both ways.
    const place = (lines) => {
      const top = Math.max(0, scrollY - BEYOND);
      const low = Math.min(document.documentElement.scrollHeight, scrollY + innerHeight + BEYOND);
      [down, tall] = [scrollY - top, low - top];
      for (const line of lines) layer(line.group);
      for (const [name, sheet] of layers) {
        if (name.startsWith("is-page")) Object.assign(sheet.style, { top: `${top}px`, height: `${tall}px` });
      }
    };
    const paint = (lines) => {
      const paths = new Map();
      for (const line of lines) {
        const y = line.y + (line.group.startsWith("is-page") ? down : 0);
        paths.set(line.group, (paths.get(line.group) || "") + rounded({ ...line, y }));
      }
      for (const [name, sheet] of layers) sheet.style.clipPath = `path("${paths.get(name) || "M0,0"}")`;
    };
    return {
      // The words in and near the window leave through their ink, and the bars come over their lines.
      hide() {
        inked = [...new Set(turned.map(([, host]) => host))].filter((host) => {
          const box = host.getBoundingClientRect();
          return box.bottom > -1.5 * innerHeight && box.top < 2.5 * innerHeight;
        });
        place(held);
        paint(held);
        void document.body.offsetWidth;
        for (const host of inked) host.classList.add("lang-ink", "lang-out");
        fade();
        for (const sheet of layers.values()) sheet.classList.add("shown");
      },
      // The words have changed: each bar glides to its line as it stands now. The window was held on what the
      // person looked at, so a bar starts from where it stood in the window.
      settle() {
        const fresh = fade("lang-new");
        const next = linesNow(turned);
        moving = shaped.flatMap(({ button, stood, inside }) => {
          const stands = button.getBoundingClientRect();
          if (!drawn(stood) || !drawn(stands)) return [];
          const edges = [stood.top - stands.top, stands.right - stood.right,
            stands.bottom - stood.bottom, stood.left - stands.left];
          if (edges.every((edge) => Math.abs(edge) < 0.5) || Math.abs(edges[0]) > innerHeight) return [];
          const parts = inside.flatMap(([part, was]) => {
            const here = part.getBoundingClientRect();
            return drawn(was) && drawn(here) ? [[part, was.left - here.left, was.top - here.top]] : [];
          });
          return [{ button, edges, parts }];
        });
        void document.body.offsetWidth;
        for (const element of fresh) element.classList.remove("lang-new");
        place(next);
        for (const sheet of layers.values()) sheet.classList.add("shown");
        const [from, to] = [held, next].map((lines) => new Map(lines.map((line) => [line.key, line])));
        const keys = [...new Set([...from.keys(), ...to.keys()])];
        const began = performance.now();
        const glide = (now) => {
          if (gliding !== glide) return;
          const share = smooth(Math.min(1, Math.max(0, (now - began) / (GLIDES * 1000))));
          const left = (length) => `${(length * (1 - share)).toFixed(2)}px`;
          for (const { button, edges, parts } of moving) {
            SIDES.forEach((side, at) => button.style.setProperty(`--shape-${side}`, left(edges[at])));
            for (const [part, x, y] of parts) part.style.translate = `${left(x)} ${left(y)}`;
          }
          paint(keys.map((key) => {
            const [a, b] = [from.get(key) || { ...to.get(key), w: 0 }, to.get(key) || { ...from.get(key), w: 0 }];
            return {
              group: b.group,
              x: lerp(a.x, b.x, share), y: lerp(a.y, b.y, share), w: lerp(a.w, b.w, share), h: lerp(a.h, b.h, share),
            };
          }));
          if (share < 1) requestAnimationFrame(glide);
          else rest();
        };
        gliding = glide;
        glide(began);
        held = next;
      },
      // The bars leave from the top down, and the words of each box come as the edge of the bars passes it.
      show() {
        gliding = null;
        rest();
        paint(held);
        const waits = inked.map((host) => {
          const box = host.getBoundingClientRect();
          const share = Math.min(1, Math.max(0, ((box.top + box.bottom) / 2 + down) / tall));
          return host.closest(".nav") ? 0 : LEAVES * share / (1 + EDGE);
        });
        inked.forEach((host, index) => {
          host.style.setProperty("--wait", `${waits[index].toFixed(3)}s`);
          host.classList.remove("lang-out");
        });
        for (const element of painted) element.classList.remove("lang-gone");
        for (const sheet of layers.values()) sheet.classList.replace("shown", "leaving");
      },
      lift() {
        gliding = null;
        rest();
        for (const sheet of layers.values()) sheet.remove();
        for (const host of inked) {
          host.classList.remove("lang-ink", "lang-out");
          host.style.removeProperty("--wait");
        }
        for (const element of painted) element.classList.remove("lang-paint", "lang-gone");
      },
    };
  };

  // What is to change is worked out when the pointer reaches a sticker, so a press waits for nothing.
  const plans = new Map();
  const planned = (code) => {
    if (!plans.has(code)) {
      plans.set(code, written(code).then((after) => {
        const theirs = piecesOf(after.body);
        if (theirs.length !== pieces.length) throw new Error("the pages differ");
        const plan = { words: [], marks: [], after };
        const probe = document.createElement("div");
        let rewritten = 0;
        theirs.forEach((piece, index) => {
          const kids = pieces[index];
          const holder = kids[0].parentNode;
          const whole = holder && kids.every((node, at) => {
            return node.parentNode === holder && (at === 0 || kids[at - 1].nextSibling === node);
          });
          if (!whole) {
            rewritten += 1;
            return;
          }
          probe.replaceChildren(...kids.map((node) => node.cloneNode(true)));
          if (probe.innerHTML !== piece.innerHTML) plan.words.push([index, piece.innerHTML]);
        });
        if (rewritten > pieces.length * 0.4) throw new Error("the page has changed too much");
        const said = voicedOf(after.body);
        voiced.forEach((element, index) => {
          for (const name of SPOKEN) {
            const value = said[index]?.getAttribute(name);
            if (value && element.isConnected && element.getAttribute(name) !== value) {
              plan.marks.push([element, name, value]);
            }
          }
        });
        return plan;
      }));
      plans.get(code).catch(() => plans.delete(code));
    }
    return plans.get(code);
  };
  // Only a translated page says that the documents it leads to are in English.
  const inEnglish = (after) => {
    const [mine, theirs] = [document, after].map((from) => from.querySelector(".in-english"));
    if (!theirs) mine?.remove();
    else if (mine) mine.textContent = theirs.textContent;
    else document.querySelector("footer .wrap").prepend(document.importNode(theirs, true));
  };
  let turning = false;
  let waiting = null;
  let dismiss = null;
  let rested = scrollY;
  // The waits of a change, in seconds: the old words leave, the bars pass to the new lines, the new words come.
  const [HIDES, SETTLES, SHOWS] = [0.14, GLIDES + 0.04, LEAVES + 0.22];
  // Every wait is a timer, so a change ends whether or not the browser draws. A press made while the page
  // changes ends the waits of that change, so the page follows the press at once.
  let hurry = null;
  const pause = (length) => new Promise((done) => {
    hurry = done;
    if (waiting) done();
    else setTimeout(done, length * 1000);
  });
  const turn = async (code, push = true, held = null) => {
    const card = home(code);
    if (!card) return;
    // The check leaves at once, whatever the page does.
    moveMark(card.parentElement);
    if (turning) {
      waiting = { code, push, held };
      hurry?.();
      return;
    }
    if (code === page) return;
    turning = true;
    let cover = null;
    try {
      let plan = await planned(code);
      if (!plan.words.every(([index]) => pieces[index][0].isConnected)) {
        plans.delete(code);
        plan = await planned(code);
      }
      const { after } = plan;
      // A press made meanwhile for another language is the one to follow: this change is given up.
      const followed = () => !waiting || waiting.code === code;
      const turned = plan.words.map(([index]) => [() => pieces[index], blockOf(pieces[index][0].parentNode)]);
      // A Copy button writes its own word, which changes behind a bar like the rest.
      for (const word of document.querySelectorAll("[data-copy] .copy-text")) {
        turned.push([() => [...word.childNodes], word.parentElement]);
      }
      // So does every line of the Terminal window in the book of themes, which gives the window of each page
      // the words of the one in the document.
      const boxes = new Set(turned.map(([, host]) => host));
      for (const line of document.querySelectorAll(".book-page dd")) {
        if (!boxes.has(line)) turned.push([() => [...line.childNodes], line]);
      }
      if (!still && followed()) {
        cover = veil(turned);
        cover.hide();
        await pause(HIDES);
      }
      if (followed()) {
        // The window stays on what the person looked at, however the page above grows or shrinks.
        const seen = list.getBoundingClientRect().bottom > 0 && list.getBoundingClientRect().top < innerHeight;
        const middle = document.elementFromPoint(innerWidth / 2, innerHeight / 2);
        const anchor = seen || held !== null || !middle ? list : blockOf(middle);
        const stood = held ?? anchor.getBoundingClientRect().top;
        const stay = () => {
          if (anchor.isConnected) scrollBy({ top: anchor.getBoundingClientRect().top - stood, behavior: "instant" });
        };
        const range = document.createRange();
        for (const [index, words] of plan.words) {
          range.setStartBefore(pieces[index][0]);
          range.setEndAfter(pieces[index][pieces[index].length - 1]);
          const next = range.createContextualFragment(words);
          pieces[index] = [...next.childNodes];
          range.deleteContents();
          range.insertNode(next);
        }
        for (const [element, name, value] of plan.marks) element.setAttribute(name, value);
        for (const other of cards) other.toggleAttribute("aria-current", other === card);
        card.setAttribute("aria-current", "page");
        inEnglish(after);
        root.lang = after.documentElement.lang;
        document.title = told.textContent = after.title;
        const [mine, theirs] = [document.head, after.head].map((head) => head.querySelectorAll(HEAD));
        theirs.forEach((said, index) => {
          for (const name of ["href", "content"]) {
            if (said.hasAttribute(name)) mine[index].setAttribute(name, said.getAttribute(name));
          }
          if (said.tagName === "SCRIPT") mine[index].textContent = said.textContent;
        });
        document.getElementById("words").textContent = after.getElementById("words").textContent;
        page = code;
        plans.clear();
        if (push) history.pushState({ language: code }, "", card.pathname);
        // The page lays out again what depends on the width of its words.
        dispatchEvent(new Event("resize"));
        document.dispatchEvent(new CustomEvent("peel:language", { detail: code }));
        stay();
        dismiss?.();
        if (cover) {
          cover.settle();
          await pause(SETTLES);
          cover.show();
          await pause(SHOWS);
        }
      }
      cover?.lift();
    } catch {
      cover?.lift();
      const place = JSON.stringify({ code, top: list.getBoundingClientRect().top });
      stored("sessionStorage", (session) => session.setItem(PLACE, place));
      location.href = card.pathname;
      return;
    }
    turning = false;
    rested = scrollY;
    const next = waiting;
    waiting = null;
    if (next && next.code !== page) turn(next.code, next.push, next.held);
    // A change given up on the way back through the history leaves the address of the page it shows.
    else if (location.pathname !== home(page).pathname) {
      history.replaceState({ language: page }, "", home(page).pathname);
    }
  };
  // Going back, the browser puts the window where it was in the other language, whose page has another height:
  // the list of stickers is held where it stood.
  addEventListener("scroll", () => {
    if (!turning) rested = scrollY;
  }, { passive: true });
  addEventListener("popstate", () => {
    const card = cards.find((other) => other.pathname === location.pathname);
    if (!card || card.hreflang === page) return;
    turn(card.hreflang, false, list.getBoundingClientRect().top + scrollY - rested);
  });

  // After a change that had to load the page, the list of stickers is held where it stood, for a moment.
  const kept = stored("sessionStorage", (session) => {
    const place = session.getItem(PLACE);
    session.removeItem(PLACE);
    return JSON.parse(place);
  });
  if (kept?.code === page) {
    const until = performance.now() + 1500;
    let touched = false;
    for (const type of ["wheel", "touchstart", "keydown", "pointerdown"]) {
      addEventListener(type, () => { touched = true; }, { once: true, passive: true });
    }
    const hold = () => {
      if (touched || performance.now() > until) return;
      const drift = list.getBoundingClientRect().top - kept.top;
      if (Math.abs(drift) > 0.5) scrollTo({ top: scrollY + drift, behavior: "instant" });
      requestAnimationFrame(hold);
    };
    hold();
  }
  for (const card of cards) {
    card.addEventListener("pointerenter", () => {
      if (card.hreflang !== page) planned(card.hreflang).catch(() => {});
    });
    card.addEventListener("click", (event) => {
      // A sticker dragged and let go outside itself changes nothing, as a button does.
      const away = "away" in card.dataset;
      if (!away && !plain(event)) return;
      event.preventDefault();
      if (!away) turn(card.hreflang);
    });
  }

  // A sticker swells and sways under the pointer on springs, its width and height on different ones. Only its
  // body moves: the words keep their size, so they stay sharp.
  const SPRINGS = {
    wide: { omega: 17, zeta: 0.42 }, tall: { omega: 12, zeta: 0.34 }, press: { omega: 22, zeta: 0.62 },
    pull: { omega: 16, zeta: 0.6 },
  };
  const HOVER = 1.04;
  const PRESS = 1.08;
  const REACH = 7;
  const drops = new Map();
  let running = false;
  const step = (spring, value, dt) => {
    const { omega, zeta } = spring;
    value.speed += (-omega * omega * (value.at - value.to) - 2 * zeta * omega * value.speed) * dt;
    value.at += value.speed * dt;
    return Math.abs(value.at - value.to) > 0.0005 || Math.abs(value.speed) > 0.0005;
  };
  const tick = (before) => (now) => {
    const dt = Math.min(0.032, (now - before) / 1000);
    let moving = false;
    for (const drop of drops.values()) {
      const sized = drop.pressed ? SPRINGS.press : null;
      const busy = [
        step(sized || SPRINGS.wide, drop.wide, dt), step(sized || SPRINGS.tall, drop.tall, dt),
        step(SPRINGS.pull, drop.x, dt), step(SPRINGS.pull, drop.y, dt),
      ].some(Boolean);
      // Pulled by the pointer, a sticker stretches the way it is pulled and thins across.
      const along = Math.hypot(drop.x.at, drop.y.at) * 0.012;
      const sideways = Math.abs(drop.x.at) >= Math.abs(drop.y.at);
      const wide = drop.wide.at + (sideways ? along : -along / 2);
      const tall = drop.tall.at + (sideways ? -along / 2 : along);
      const pulled = `translate(${drop.x.at.toFixed(2)}px, ${drop.y.at.toFixed(2)}px)`;
      const held = busy || drop.over || drop.pressed;
      drop.skin.style.transform = held ? `${pulled} scale(${wide.toFixed(4)}, ${tall.toFixed(4)})` : "";
      drop.card.style.transform = Math.abs(drop.x.at) + Math.abs(drop.y.at) > 0.01 ? pulled : "";
      moving = moving || busy;
    }
    running = moving;
    if (moving) requestAnimationFrame(tick(now));
  };
  const wake = () => {
    if (running) return;
    running = true;
    requestAnimationFrame(tick(performance.now()));
  };
  const value = (at) => ({ at, to: at, speed: 0 });
  for (const card of cards) {
    const item = card.parentElement;
    const skin = Object.assign(document.createElement("span"), { className: "lang-skin" });
    skin.setAttribute("aria-hidden", "true");
    item.style.setProperty("--skin", getComputedStyle(item).backgroundColor);
    item.prepend(skin);
    drops.set(item, {
      card, skin, wide: value(1), tall: value(1), x: value(0), y: value(0), over: false, pressed: false,
    });
  }
  // Without the script a sticker carries its own ground and edge.
  list.classList.add("is-live");
  if (!still) {
    for (const drop of drops.values()) {
      const { card } = drop;
      const aim = () => {
        const size = drop.pressed ? PRESS : drop.over ? HOVER : 1;
        drop.wide.to = drop.tall.to = size;
        wake();
      };
      card.addEventListener("pointerenter", (event) => {
        if (event.pointerType === "mouse") drop.over = true;
        aim();
      });
      card.addEventListener("pointerleave", () => {
        drop.over = false;
        if (!drop.pressed) aim();
      });
      card.addEventListener("pointerdown", (event) => {
        if (event.button !== 0) return;
        drop.pressed = true;
        card.setPointerCapture(event.pointerId);
        aim();
      });
      card.addEventListener("pointermove", (event) => {
        if (!drop.pressed) return;
        // The pull starts once the pointer has left the sticker, and softens like a rubber band.
        const box = card.getBoundingClientRect();
        const past = (at, low, high) => (at < low ? at - low : at > high ? at - high : 0);
        const band = (far) => Math.sign(far) * REACH * (1 - 1 / (Math.abs(far) * 0.55 / REACH + 1));
        drop.x.to = band(past(event.clientX, box.left, box.right));
        drop.y.to = band(past(event.clientY, box.top, box.bottom));
      });
      const release = (event) => {
        if (!drop.pressed) return;
        const box = card.getBoundingClientRect();
        const inside = event.type === "pointerup" && event.clientX >= box.left && event.clientX <= box.right
          && event.clientY >= box.top && event.clientY <= box.bottom;
        if (event.type === "pointerup" && !inside) {
          // The click that follows is not meant. It comes before any timer, so the note of it ends with one.
          card.dataset.away = "";
          setTimeout(() => delete card.dataset.away);
        }
        drop.pressed = false;
        drop.over = inside && event.pointerType === "mouse";
        drop.x.to = drop.y.to = 0;
        aim();
      };
      card.addEventListener("pointerup", release);
      card.addEventListener("pointercancel", release);
    }
  }

  // The mark of the language in use: a ring around its sticker and a check on its corner. On a change the ring
  // winds into the check, the check jumps to the new sticker, and the ring pours out of it there.
  const UNWINDS = 0.18;
  const WRAPS = 0.34;
  const marks = new Map();
  const badge = Object.assign(document.createElement("span"), { className: "lang-badge" });
  badge.innerHTML = '<svg viewBox="0 0 16 16"><path d="M3.95 8.2 6.85 11 12.05 5"/></svg>';
  const air = Object.assign(document.createElement("span"), { className: "lang-air" });
  air.setAttribute("aria-hidden", "true");
  // The ring of a sticker, in two halves that leave from under the check and meet at the far corner.
  const markOf = (item) => {
    if (!marks.has(item)) {
      const mark = Object.assign(document.createElement("span"), { className: "lang-mark" });
      mark.innerHTML = '<svg><path pathLength="1"/><path pathLength="1"/></svg><span class="lang-seat"></span>';
      drops.get(item).skin.append(mark);
      marks.set(item, { halves: [...mark.querySelectorAll("path")], seat: mark.querySelector(".lang-seat") });
    }
    const [wide, tall] = [item.offsetWidth, item.offsetHeight];
    const round = Math.min(20.5, (tall + 9) / 2);
    const [left, top, right, bottom, bend] = [-4.5, -4.5, wide + 4.5, tall + 4.5, round * Math.SQRT1_2];
    const arc = (sweep) => `A${round},${round} 0 0 ${sweep}`;
    const { halves, seat } = marks.get(item);
    const [from, to] = [[right - round + bend, top + round - bend], [left + round - bend, bottom - round + bend]];
    halves[0].setAttribute("d", `M${from} ${arc(1)} ${right},${top + round} L${right},${bottom - round}`
      + ` ${arc(1)} ${right - round},${bottom} L${left + round},${bottom} ${arc(1)} ${to}`);
    halves[1].setAttribute("d", `M${from} ${arc(0)} ${right - round},${top} L${left + round},${top}`
      + ` ${arc(0)} ${left},${top + round} L${left},${bottom - round} ${arc(0)} ${to}`);
    Object.assign(seat.style, { left: `${from[0]}px`, top: `${from[1]}px` });
    return marks.get(item);
  };
  const wound = (item, share) => {
    for (const half of markOf(item).halves) {
      half.style.strokeDashoffset = (1 - share).toFixed(4);
      half.style.visibility = share > 0.0005 ? "" : "hidden";
    }
  };
  const seated = (item, grown) => {
    const { seat } = markOf(item);
    if (badge.parentElement !== seat) seat.append(badge);
    badge.style.transform = `scale(${grown.toFixed(3)})`;
  };
  // Where the check rests, where it was last sent, and its way while it is on one.
  let sits = cards.find((card) => card.hasAttribute("aria-current")).parentElement;
  let marked = sits;
  let flight = null;
  list.classList.add("is-marked");
  list.append(air);
  wound(sits, 1);
  seated(sits, 1);
  // The mark at one moment of its way. The way remembers its part, how much ring is drawn and where the check
  // is in the air, so it can be changed from wherever it has got to.
  const markAt = (time) => {
    const { from, to } = flight;
    if (time < UNWINDS) {
      // The ring starts at once and slows as it reaches the check, so a press shows in its first frame.
      const share = 1 - (1 - time / UNWINDS) ** 2;
      Object.assign(flight, { part: "unwinds", shown: flight.ring * (1 - share) });
      wound(from, flight.shown);
      seated(from, 1 + 0.16 * share);
      return;
    }
    wound(from, 0);
    const base = air.getBoundingClientRect();
    const spot = (seat) => {
      const box = seat.getBoundingClientRect();
      return [box.left - base.left, box.top - base.top];
    };
    flight.left ??= spot(markOf(from).seat);
    const [start, end] = [flight.left, spot(markOf(to).seat)];
    const far = Math.hypot(end[0] - start[0], end[1] - start[1]);
    flight.flies ??= Math.min(0.5, Math.max(0.28, 0.26 + far / 2200));
    const share = flight.flies ? (time - UNWINDS) / flight.flies : 1;
    if (share < 1) {
      // The jump is the arc of a thrown thing: it rises above the higher corner, as far as fits under the heading
      // above the list, and falls on the new one. The check stretches the way it goes.
      const eased = smooth(share);
      const lift = Math.min(64, 14 + far * 0.16);
      const bend = [(start[0] + end[0]) / 2, Math.min(start[1], end[1]) - lift];
      const at = [0, 1].map((axis) => {
        return lerp(lerp(start[axis], bend[axis], eased), lerp(bend[axis], end[axis], eased), eased);
      });
      const heading = [0, 1].map((axis) => lerp(bend[axis] - start[axis], end[axis] - bend[axis], eased));
      const angle = Math.atan2(heading[1], heading[0]);
      const stretch = 0.3 * Math.sin(Math.PI * share) * Math.min(1, far / 160);
      Object.assign(flight, { part: "flies", shown: 0, at });
      if (badge.parentElement !== air) air.append(badge);
      Object.assign(badge.style, {
        transform: `translate(${at[0].toFixed(2)}px, ${at[1].toFixed(2)}px) rotate(${angle.toFixed(4)}rad)`
          + ` scale(${(1.16 * (1 + stretch)).toFixed(3)}, ${(1.16 * (1 - stretch * 0.5)).toFixed(3)})`
          + ` rotate(${(-angle).toFixed(4)}rad)`,
      });
      wound(to, 0);
      return;
    }
    // The ring pours out of the check, which settles with a start.
    const landed = Math.min(1, (time - UNWINDS - flight.flies) / WRAPS);
    Object.assign(flight, { part: "lands", shown: lerp(flight.poured, 1, 1 - (1 - landed) ** 3) });
    wound(to, flight.shown);
    const jolt = flight.calm ? 0 : 0.12 * Math.exp(-7 * landed) * Math.cos(19 * landed) * (1 - landed);
    seated(to, 1 + 0.16 * (1 - landed) ** 2 + jolt);
    if (!flight.struck && !flight.calm) {
      flight.struck = true;
      const drop = drops.get(to);
      drop.wide.speed += 1.1;
      drop.tall.speed -= 0.8;
      wake();
    }
  };
  // Sends the mark to a sticker from wherever it is: at rest, winding in, in the air or pouring out.
  const aim = (to, now) => {
    const way = (from, more) => ({ from, to, ring: 0, poured: 0, began: now, ...more });
    if (!flight) {
      if (to !== sits) flight = way(sits, { ring: 1 });
    } else if (to === flight.to) {
      return;
    } else if (flight.part === "flies") {
      flight = way(flight.from, { left: flight.at, began: now - UNWINDS * 1000 });
    } else if (flight.part === "lands") {
      flight = way(flight.to, { ring: flight.shown });
    } else if (to === flight.from) {
      // The check had not left yet: the ring pours back, with no start.
      flight = way(to, { flies: 0, poured: flight.shown ?? flight.ring, calm: true, began: now - UNWINDS * 1000 });
    } else flight.to = to;
  };
  const frame = (now) => {
    const time = (now - flight.began) / 1000;
    markAt(time);
    if (flight.part !== "lands" || time < UNWINDS + flight.flies + WRAPS) return true;
    wound(flight.to, 1);
    seated(flight.to, 1);
    sits = flight.to;
    flight = null;
    return false;
  };
  let sent = null;
  let flying = false;
  const moveMark = (to) => {
    if (to === marked) return;
    marked = to;
    if (still) {
      wound(sits, 0);
      wound(to, 1);
      seated(to, 1);
      sits = to;
      return;
    }
    // The way changes inside a frame, on the clock of the frames.
    sent = to;
    if (flying) return;
    flying = true;
    const fly = (now) => {
      if (sent) aim(sent, now);
      sent = null;
      flying = Boolean(flight) && frame(now);
      if (flying) requestAnimationFrame(fly);
    };
    requestAnimationFrame(fly);
  };
  addEventListener("resize", () => {
    if (!flight) wound(sits, 1);
  });
  // The note. A visitor whose browser asks first for another language Peel speaks is offered that page once: a
  // drop falls from under the Languages link, tears off the header and widens into a pill with the offer and a
  // way to the stickers of every language. Nobody is moved without asking. Chinese goes by its script.
  const speaks = (tag) => {
    const [language, ...rest] = tag.toLowerCase().split("-");
    if (language !== "zh") return language;
    return rest.some((part) => ["hant", "tw", "hk", "mo"].includes(part)) ? "zh-Hant" : "zh-Hans";
  };
  const wanted = navigator.languages.map(speaks).find(home);
  if (!wanted || wanted === page || stored("localStorage", (local) => local.getItem(CLOSED))) return;

  const offer = (text, section) => {
    const link = header.querySelector('.nav-links a[href="#languages"]');
    const anchor = () => (link.offsetParent ? link : bar);
    let short = false;
    const said = (linked) => {
      const tags = linked ? ["p", "a", "a", "button"] : ["p", "span", "span", "span"];
      const [sentence, go, more, shut] = tags.map((tag) => document.createElement(tag));
      sentence.textContent = text.offer;
      go.className = "lang-go";
      go.textContent = text.read;
      more.className = "lang-more";
      more.textContent = short ? section : text.others;
      shut.className = "lang-close";
      shut.innerHTML = '<svg viewBox="0 0 12 12" aria-hidden="true"><path d="M2.5 2.5l7 7m0-7l-7 7"/></svg>';
      if (linked) {
        go.href = home(wanted).pathname;
        go.addEventListener("click", (event) => {
          if (!plain(event)) return;
          event.preventDefault();
          turn(wanted);
        });
        // The page glides to a place on it by itself: the note only leaves.
        more.href = "#languages";
        more.addEventListener("click", (event) => {
          if (plain(event)) close();
        });
        shut.type = "button";
        shut.setAttribute("aria-label", text.close);
        shut.addEventListener("click", close);
      }
      return [sentence, go, more, shut];
    };
    const name = (brief) => {
      short = brief;
      for (const more of header.querySelectorAll(".lang-more")) more.textContent = short ? section : text.others;
    };
    const make = (kind) => Object.assign(document.createElement("div"), { className: kind });
    const drawn = (kind) => {
      const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
      path.setAttribute("class", `lang-tone ${kind}`);
      return path;
    };
    const liquid = make("lang-body lang-tone");
    const cast = make("lang-body-cast");
    const castBar = make("lang-body-cast-bar");
    cast.append(castBar);
    const pill = make("lang-pill lang-tone");
    const shade = make("lang-body-shade lang-tone");
    const note = make("lang-drop lang-tone");
    const ruler = make("lang-drop lang-ruler");
    const edge = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    const [ringLine, dropLine] = [drawn("ring"), drawn("drop")];
    edge.setAttribute("class", "lang-body-edge");
    edge.setAttribute("aria-hidden", "true");
    edge.append(ringLine, dropLine);
    note.lang = ruler.lang = wanted;
    note.setAttribute("role", "status");
    ruler.setAttribute("aria-hidden", "true");
    ruler.append(...said(false));

    // The drop falls on a spring (FALL), joined to the header by a soft neck (SOFT) that thins (THIN) once the
    // fall is past THINS_AT of its way. Torn, the two tips recoil (RECOIL), the drop widens into the pill
    // (WIDEN) and its words arrive one after another. Closing is a motion of its own: the pill narrows, rises
    // and flattens into the header. Lengths are points, times are seconds.
    const FALL = 11;
    const SOFT = 64;
    const THIN = 3.4;
    const THINS_AT = 0.6;
    const RECOIL = 26;
    const WIDEN = { omega: 14, zeta: 0.8 };
    const WORDS_AT = 0.85;
    const WORDS_APART = 0.06;
    const GAP = 12;
    const ABOVE = 4;
    const STEP = 0.125;
    const END = 1.2;
    const NARROWS = 0.26;
    const RISES = [0.2, 0.64];
    const FLATTENS = [0.5, 0.68];
    const NEAR = 14;
    const PULL = 2.2;
    const fallen = (time) => (time <= 0 ? 0 : 1 - (1 + FALL * time) * Math.exp(-FALL * time));
    const swing = WIDEN.omega * Math.sqrt(1 - WIDEN.zeta ** 2);
    const widened = (time) => (time <= 0 ? 0 : 1 - Math.exp(-WIDEN.zeta * WIDEN.omega * time)
      * (Math.cos(swing * time) + ((WIDEN.zeta * WIDEN.omega) / swing) * Math.sin(swing * time)));
    const eased = (share) => {
      const within = Math.min(1, Math.max(0, share));
      return within * within * (3 - 2 * within);
    };
    const timeWhen = (motion, share, within) => {
      let [low, high] = [0, within];
      for (let turn = 0; turn < 40; turn += 1) {
        const middle = (low + high) / 2;
        if (motion(middle) < share) low = middle;
        else high = middle;
      }
      return high;
    };
    const thinsFrom = timeWhen(fallen, THINS_AT, 2);
    const wordsAfter = timeWhen(widened, WORDS_AT, Math.PI / swing);
    let place = null;
    let clock = 0;
    let closing = false;
    let shut = 0;
    let held = null;
    let stage = "";

    // The drop at a moment of the opening: where it is, how wide, and how soft its join with the header.
    const dropAt = (time) => {
      const radius = place.height / 2;
      const rests = time >= place.snaps + END;
      const y = lerp(ABOVE - radius - 4, ABOVE + GAP + radius, rests ? 1 : fallen(time));
      const wide = rests ? 1 : widened(time - place.snaps);
      let soft = 0;
      if (time < place.snaps) {
        const ramp = Math.min(1, Math.max(0, time) / 0.1);
        soft = time <= thinsFrom ? place.soft * ramp * ramp * (3 - 2 * ramp)
          : place.soft * Math.exp(-THIN * (time - thinsFrom));
      } else if (!rests) {
        const tip = place.tip * Math.exp(-RECOIL * (time - place.snaps));
        soft = (y - radius - ABOVE) * (1 + Math.sqrt(1 - (1 - 2 * tip) ** 2));
      }
      return {
        soft,
        wide,
        radius,
        x: lerp(place.middle, place.left + place.width / 2, wide),
        y,
        half: lerp(radius, place.width / 2, wide),
      };
    };
    // The same at a moment of the closing, from where the opening had got to.
    const closingAt = (time) => {
      const radius = place.height / 2;
      const wide = held.wide * (1 - eased(time / NARROWS));
      const down = held.down * (1 - eased((time - RISES[0]) / (RISES[1] - RISES[0])));
      const y = lerp(ABOVE - radius - 4, ABOVE + GAP + radius, down);
      const pull = Math.min(place.soft, PULL * Math.max(0, NEAR - (y - radius - ABOVE)));
      return {
        soft: pull * (1 - eased((time - FLATTENS[0]) / (FLATTENS[1] - FLATTENS[0]))),
        wide,
        radius,
        x: lerp(place.middle, place.left + place.width / 2, wide),
        y,
        half: lerp(radius, place.width / 2, wide),
      };
    };
    // The distance to the edge of the header and the drop joined softly, negative inside.
    const field = (x, y, drop) => {
      const plane = y - ABOVE;
      const round = Math.hypot(Math.max(Math.abs(x - drop.x) - (drop.half - drop.radius), 0), y - drop.y) - drop.radius;
      const near = Math.max(drop.soft - Math.abs(plane - round), 0);
      return Math.min(plane, round) - (drop.soft > 0 ? (near * near) / (4 * drop.soft) : 0);
    };
    const reach = (y, drop) => {
      if (field(drop.x, y, drop) >= 0) return 0;
      let [low, high] = [0, drop.half + drop.soft + 1];
      for (let turn = 0; turn < 20; turn += 1) {
        const middle = (low + high) / 2;
        if (field(drop.x + middle, y, drop) < 0) low = middle;
        else high = middle;
      }
      return low;
    };
    const gapOf = (drop) => drop.y - drop.radius - ABOVE;
    const brokenAt = (time) => {
      const drop = dropAt(time);
      for (let y = ABOVE + 0.25; y < drop.y - drop.radius; y += 0.5) {
        if (field(drop.x, y, drop) >= 0) return true;
      }
      return false;
    };
    // The liquid as runs of rows, each row the span it covers at one height.
    const bodies = (drop) => {
      const runs = [];
      let run = null;
      let last = null;
      const ends = () => {
        if (run && run[run.length - 1] !== last) run.push(last);
        run = null;
      };
      for (let y = ABOVE + 0.02; y <= ABOVE + GAP + place.height + 20; y += STEP) {
        const far = reach(y, drop);
        if (far <= 0.02) {
          ends();
          continue;
        }
        last = [drop.x - far, drop.x + far, y];
        if (!run) runs.push(run = [last]);
        else {
          const before = run[run.length - 1];
          if (Math.abs(last[1] - before[1]) >= 0.1 || y - before[2] >= 0.75) run.push(last);
        }
      }
      ends();
      return runs;
    };
    // The outline of the pill once torn, its top lifted where the tip still recoils.
    const lifted = (rows, drop) => {
      const { x, y, radius, half } = drop;
      const lifts = rows.filter((row) => row[2] < y - radius / 2).map(([left, right, at]) => {
        const far = (right - left) / 2;
        return [far, Math.max(0, y - Math.sqrt(Math.max(radius ** 2 - far ** 2, 0)) - at)];
      });
      const reach = lifts.length ? lifts[lifts.length - 1][0] : 0;
      const liftAt = (far) => {
        if (far >= reach) return 0;
        if (far <= lifts[0][0]) return lifts[0][1];
        let index = 1;
        while (lifts[index][0] < far) index += 1;
        const [[nearFar, nearLift], [nextFar, nextLift]] = [lifts[index - 1], lifts[index]];
        return lerp(nearLift, nextLift, (far - nearFar) / (nextFar - nearFar || 1));
      };
      const [west, east] = [x - (half - radius), x + (half - radius)];
      const points = [];
      const cap = (center, from) => {
        for (let step = 0; step <= 96; step += 1) {
          const angle = from - (step / 96) * Math.PI;
          points.push([center + radius * Math.cos(angle), y + radius * Math.sin(angle)]);
        }
      };
      cap(west, -Math.PI / 2);
      cap(east, Math.PI / 2);
      for (let at = east - 0.25; at > west; at -= Math.abs(at - place.middle) < reach + 1 ? 0.25 : 4) {
        points.push([at, y - radius]);
      }
      return points.map(([px, py]) => (py < y ? [px, py - liftAt(Math.abs(px - place.middle))] : [px, py]));
    };
    const spread = (rows, drop) => rows.map(([left, right, y]) => {
      const under = drop.radius ** 2 - (y - drop.y) ** 2;
      if (under <= 0) return [left, right, y];
      const far = drop.half - drop.radius + Math.sqrt(under);
      return [Math.min(left, drop.x - far), Math.max(right, drop.x + far), y];
    });
    const around = (rows) => [
      ...rows.map(([left, , y]) => [left, y]),
      ...rows.map(([, right, y]) => [right, y]).reverse(),
    ];
    const inset = (points, closed) => points.map((point, index) => {
      const count = points.length;
      const before = points[closed ? (index + count - 1) % count : Math.max(index - 1, 0)];
      const after = points[closed ? (index + 1) % count : Math.min(index + 1, count - 1)];
      const [along, down] = [after[0] - before[0], after[1] - before[1]];
      const long = Math.hypot(along, down) || 1;
      return [point[0] + (place.thick / 2) * (down / long), point[1] - (place.thick / 2) * (along / long)];
    });
    const pin = (number) => number.toFixed(2);
    const through = (points) => points.map(([x, y]) => `L${pin(x)},${pin(y)}`).join(" ");

    // Where everything stands, in the points of the header itself, on whole pixels.
    const measure = () => {
      const nav = header.getBoundingClientRect();
      const box = bar.getBoundingClientRect();
      const from = anchor().getBoundingClientRect();
      // Where the sentence would take three lines the buttons stand alone, and where the two are too wide for
      // the window the second one says only the name of the section it leads to.
      for (const words of [ruler, note]) words.classList.remove("lang-terse");
      name(false);
      if (ruler.getBoundingClientRect().height > 58) {
        for (const words of [ruler, note]) words.classList.add("lang-terse");
        if (ruler.scrollWidth > ruler.clientWidth) name(true);
      }
      const size = ruler.getBoundingClientRect();
      const [width, height] = [Math.ceil(size.width - 0.01), Math.ceil(size.height - 0.01)];
      const seam = Math.round((box.bottom - nav.top) * devicePixelRatio) / devicePixelRatio;
      const middle = from.left + from.width / 2 - nav.left;
      const bars = { left: box.left - nav.left, right: box.right - nav.left, tall: box.height };
      const room = Math.min(middle - bars.left, bars.right - middle) - bars.tall / 2 - height / 2 - 2;
      const under = bars.right - bars.left - width < 96 ? (bars.left + bars.right) / 2 : middle;
      const [least, most] = width <= bars.right - bars.left ? [bars.left, bars.right - width]
        : [12, nav.width - width - 12];
      place = {
        middle,
        left: Math.round(Math.min(Math.max(under - width / 2, least), most)),
        top: seam + GAP,
        width,
        height,
        bars,
        rise: seam - ABOVE,
        soft: Math.max(0, Math.min(SOFT, room)),
        thick: parseFloat(getComputedStyle(ringLine).strokeWidth) || 1,
        tip: 0,
        watched: Math.round(nav.top + seam + GAP + height / 2),
        snaps: Infinity,
        frees: Infinity,
      };
      let snaps = 0;
      while (snaps < 3 && !brokenAt(snaps)) snaps += 1 / 240;
      const torn = dropAt(snaps);
      const share = Math.min(2, Math.max(1, torn.soft / Math.max(gapOf(torn), 0.01)));
      place.tip = (1 - Math.sqrt(1 - (share - 1) ** 2)) / 2;
      place.snaps = snaps;
      let frees = snaps;
      while (frees < snaps + 1
        && place.tip * Math.exp(-RECOIL * (frees - snaps)) * gapOf(dropAt(frees)) > 0.05) frees += 1 / 240;
      place.frees = frees;
      for (const layer of [cast, liquid, edge]) {
        layer.style.top = `${place.rise}px`;
        layer.style.height = `${ABOVE + GAP + height + 24}px`;
      }
      Object.assign(castBar.style, {
        left: `${bars.left}px`, top: `${box.top - nav.top - place.rise}px`,
        width: `${box.width}px`, height: `${box.height}px`,
      });
      Object.assign(note.style, {
        left: `${place.left}px`, top: `${place.top}px`, width: `${width}px`, height: `${height}px`,
      });
    };

    let pillOnPaper = false;
    // The glass takes the tone of the header, and over paper the tone of the paper.
    const tone = () => {
      const headerOnPaper = header.classList.contains("over-paper");
      for (const layer of [liquid, ringLine, dropLine]) layer.classList.toggle("over-paper", headerOnPaper);
      for (const layer of [pill, shade, note]) layer.classList.toggle("over-paper", pillOnPaper);
    };
    const headerWatch = new MutationObserver(tone);
    let paperWatch = null;
    const watchPaper = () => {
      paperWatch?.disconnect();
      const under = new Set();
      paperWatch = new IntersectionObserver((entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) under.add(entry.target);
          else under.delete(entry.target);
        }
        pillOnPaper = under.size > 0;
        tone();
      }, { rootMargin: `${-place.watched}px 0px ${place.watched + 1 - innerHeight}px 0px` });
      document.querySelectorAll(".paper").forEach((paper) => paperWatch.observe(paper));
    };

    // The liquid stage: one outline for the header and the drop, cut out of a layer of glass. The header keeps
    // its own ring, cut only where the drop hangs.
    const flow = (drop) => {
      const runs = bodies({ ...drop, x: place.middle, half: drop.radius });
      const hangs = runs.length > 0 && runs[0][0][2] < ABOVE + 0.1;
      const low = ABOVE - place.thick / 2;
      let [fill, hung, ring, rim, cut] = ["", "", "M0,0", "M0,0", "none"];
      runs.forEach((rows, index) => {
        if (index === 0 && hangs) {
          const body = around(runs.length === 1 && drop.half > drop.radius + 0.05 ? spread(rows, drop) : rows);
          const line = inset(body, false);
          const [first, last] = [line[0][0], line[line.length - 1][0]];
          const [from, to] = [Math.floor(first) - 1, Math.ceil(last) + 1];
          const [left, right, floor] = [from - place.bars.left, to - place.bars.left, place.bars.tall - 2];
          hung = `M${pin(body[0][0])},${ABOVE} ${through(body)} L${pin(body[body.length - 1][0])},${ABOVE} Z `;
          fill += hung;
          ring = `M${from},${pin(low)} L${pin(first)},${pin(low)} ${through(line.slice(1, -1))}`
            + ` L${pin(last)},${pin(low)} L${to},${pin(low)}`;
          cut = `polygon(0 0, 100% 0, 100% 100%, ${pin(right)}px 100%, ${pin(right)}px ${pin(floor)}px,`
            + ` ${pin(left)}px ${pin(floor)}px, ${pin(left)}px 100%, 0 100%)`;
        } else {
          const body = lifted(rows, drop);
          const line = inset(body, true);
          fill += `M${pin(body[0][0])},${pin(body[0][1])} ${through(body.slice(1))} Z `;
          rim = `M${pin(line[0][0])},${pin(line[0][1])} ${through(line.slice(1))} Z`;
        }
      });
      liquid.style.clipPath = `path("${fill || "M0,0"}")`;
      cast.style.clipPath = `path(evenodd, "M-9999,-9999 H19999 V9999 H-9999 Z ${hung}")`;
      bar.style.setProperty("--ring-cut", cut);
      ringLine.setAttribute("d", ring);
      dropLine.setAttribute("d", rim);
    };
    // The pill stage: a box made as the header is.
    const widen = (drop, cast) => {
      const [left, wide] = [drop.x - drop.half, drop.half * 2];
      for (const layer of [pill, shade]) {
        Object.assign(layer.style, {
          left: `${pin(left)}px`, top: `${pin(place.rise + drop.y - drop.radius)}px`,
          width: `${pin(wide)}px`, height: `${pin(drop.radius * 2)}px`,
        });
      }
      shade.style.opacity = pin(cast);
      const [short, long] = [Math.max(0, left - place.left), Math.max(0, place.left + place.width - left - wide)];
      note.style.clipPath = short + long > 0.01
        ? `inset(0 ${pin(long)}px 0 ${pin(short)}px round ${pin(drop.radius)}px)` : "";
    };
    // From one stage to the other with no transition between the two.
    const enter = (next) => {
      if (next === stage) return;
      const [before, flows] = [stage, next === "flow"];
      stage = next;
      root.classList.add("lang-still");
      root.classList.toggle("lang-flow", flows);
      for (const layer of [cast, liquid, edge]) layer.style.display = flows ? "" : "none";
      for (const layer of [pill, shade, note]) layer.style.display = flows ? "none" : "";
      if (!flows) bar.style.removeProperty("--ring-cut");
      if (!flows && !note.firstChild) note.append(...said(true));
      if (before) {
        const carried = flows ? pillOnPaper : header.classList.contains("over-paper");
        for (const layer of flows ? [liquid] : [pill, shade, note]) layer.classList.toggle("over-paper", carried);
      }
      void bar.offsetWidth;
      root.classList.remove("lang-still");
      tone();
    };
    const draw = () => {
      if (closing) {
        const drop = closingAt(shut);
        if (drop.soft > gapOf(drop)) {
          enter("flow");
          flow(drop);
        } else {
          enter("pill");
          widen(drop, eased(drop.wide * 2));
        }
        return;
      }
      const time = Math.max(0, clock);
      const drop = dropAt(time);
      if (time < place.frees) {
        enter("flow");
        flow(drop);
        return;
      }
      enter("pill");
      widen(drop, eased((time - place.frees) / 0.3));
      const first = Math.max(place.snaps + wordsAfter, place.frees);
      [...note.children].forEach((child, index) => {
        child.classList.toggle("arrived", time >= first + index * WORDS_APART);
      });
    };
    const settle = () => {
      measure();
      watchPaper();
      draw();
    };
    const sized = new ResizeObserver(settle);
    const leave = () => {
      for (const layer of [ruler, cast, shade, liquid, pill, edge, note]) layer.remove();
      for (const watch of [headerWatch, paperWatch, sized]) watch.disconnect();
      dismiss = null;
      bar.style.removeProperty("--ring-cut");
      removeEventListener("resize", settle);
      root.classList.add("lang-still");
      root.classList.remove("lang-flow");
      void bar.offsetWidth;
      root.classList.remove("lang-still");
    };
    let playing = false;
    const run = () => {
      if (playing) return;
      playing = true;
      let before = performance.now();
      const step = (now) => {
        const passed = Math.min(0.032, (now - before) / 1000);
        before = now;
        if (closing) shut += passed;
        else clock = Math.min(clock + passed, place.snaps + END);
        draw();
        if (closing ? shut < FLATTENS[1] : clock < place.snaps + END) {
          requestAnimationFrame(step);
          return;
        }
        playing = false;
        if (closing) leave();
      };
      requestAnimationFrame(step);
    };
    const shrink = () => {
      const now = dropAt(Math.max(0, clock));
      held = { wide: now.wide, down: (now.y - (ABOVE - now.radius - 4)) / (GAP + now.radius * 2 + 4) };
      closing = true;
      note.classList.add("leaving");
      for (const child of note.children) child.classList.remove("arrived");
    };
    const show = () => {
      if (wanted === page) return;
      dismiss = close;
      header.append(ruler, cast, shade, liquid, pill, edge, note);
      measure();
      watchPaper();
      headerWatch.observe(header, { attributes: true, attributeFilter: ["class"] });
      addEventListener("resize", settle);
      for (const part of [bar, ...bar.children]) sized.observe(part);
      if (still) {
        clock = place.snaps + END;
        draw();
        return;
      }
      draw();
      run();
    };
    function close() {
      stored("localStorage", (local) => local.setItem(CLOSED, "1"));
      if (closing) return;
      if (note.contains(document.activeElement)) {
        (link.offsetParent ? link : header.querySelector(".brand")).focus({ preventScroll: true });
      }
      if (still) {
        leave();
        return;
      }
      shrink();
      run();
    }
    note.addEventListener("keydown", (event) => {
      if (event.key === "Escape") close();
    });
    setTimeout(show, 900);
  };
  written(wanted).then((other) => {
    const section = other.querySelector('.nav-links a[href="#languages"]').textContent;
    offer(JSON.parse(other.getElementById("words").textContent), section);
  }).catch(() => {});
})();
