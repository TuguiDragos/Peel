// Copy answers as it does in Peel: a check takes the place of its icon and its word becomes Copied, for 1.6 seconds.
const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
// A spring of 0.45 seconds that goes about 8 percent past its mark and comes back.
const spring = CSS.supports("transition-timing-function", "linear(0, 1)")
  ? "linear(0, 0.0201, 0.0733, 0.15, 0.2419, 0.3419, 0.4444, 0.5448, 0.6398, 0.7269, 0.8047, 0.8721, 0.9291, 0.9757, "
    + "1.0126, 1.0406, 1.0606, 1.0737, 1.081, 1.0835, 1.0822, 1.0781, 1.0718, 1.0643, 1.056, 1.0474, 1.039, 1.031, "
    + "1.0236, 1.017, 1.0113, 1.0064, 1.0024, 0.9993, 0.9968, 0.9951, 0.9939, 0.9933, 0.993, 0.9931, 1)"
  : "cubic-bezier(0.34, 1.4, 0.64, 1)";

// Each change starts from where the element is, so a press in the middle of one never jumps.
const fadeAway = (element, away) => {
  const now = getComputedStyle(element);
  element.getAnimations().forEach((animation) => animation.cancel());
  const frames = reduceMotion.matches
    ? [{ opacity: now.opacity }, { opacity: 0 }]
    : [{ opacity: now.opacity, transform: now.transform, filter: now.filter }, { opacity: 0, ...away }];
  element.animate(frames, { duration: reduceMotion.matches ? 120 : 150, easing: "cubic-bezier(0.4, 0, 1, 1)",
    fill: "forwards" });
};

const comeIn = (element, from, springy) => {
  const now = getComputedStyle(element);
  const seen = Number(now.opacity) > 0.02;
  element.getAnimations().forEach((animation) => animation.cancel());
  if (reduceMotion.matches) {
    element.animate([{ opacity: seen ? now.opacity : 0 }, { opacity: 1 }], { duration: 120, fill: "forwards" });
    return;
  }
  const start = seen ? { opacity: now.opacity, transform: now.transform, filter: now.filter } : { opacity: 0, ...from };
  element.animate([{ transform: start.transform }, { transform: "none" }], {
    duration: springy ? 600 : 380,
    delay: 40,
    easing: springy ? spring : "cubic-bezier(0.22, 1, 0.36, 1)",
    fill: "both",
  });
  element.animate([{ opacity: start.opacity, filter: start.filter }, { opacity: 1, filter: "blur(0px)" }], {
    duration: 220,
    delay: 40,
    easing: "ease-out",
    fill: "both",
  });
};

const copyStatus = document.createElement("p");
copyStatus.className = "visually-hidden";
copyStatus.setAttribute("role", "status");
document.body.append(copyStatus);
// For a browser that keeps the clipboard from the page, as over plain http. Text of 16 pixels keeps a phone from
// zooming in on the field.
const copyThroughSelection = (text) => {
  const focused = document.activeElement;
  const field = document.createElement("textarea");
  field.value = text;
  field.readOnly = true;
  field.style.cssText = "position: fixed; top: 0; left: -9999px; font-size: 16px";
  document.body.append(field);
  field.select();
  field.setSelectionRange(0, text.length);
  let copied = false;
  try {
    copied = document.execCommand("copy");
  } catch {
    copied = false;
  }
  field.remove();
  if (focused instanceof HTMLElement) focused.focus({ preventScroll: true });
  return copied;
};
document.querySelectorAll("[data-copy]").forEach((button) => {
  const title = button.textContent.trim();
  const answer = "Copied";
  let shared = 0;
  while (shared < Math.min(title.length, answer.length) && title[shared] === answer[shared]) shared += 1;
  button.innerHTML = '<span class="copy-icons" aria-hidden="true">'
    + '<svg class="copy-icon" viewBox="0 0 16 16"><rect x="5.5" y="2.5" width="8" height="9.5" rx="1.6"/>'
    + '<path d="M10.5 12v1.4a1.6 1.6 0 0 1-1.6 1.6H4.1a1.6 1.6 0 0 1-1.6-1.6V7.6A1.6 1.6 0 0 1 4.1 6h1.4"/></svg>'
    + '<svg class="copy-icon copy-check" viewBox="0 0 16 16"><path d="m3.5 8.5 3 3 6-7"/></svg></span>'
    + '<span class="copy-text" aria-hidden="true"><span></span><span class="copy-ends"><span class="copy-end"></span>'
    + '<span class="copy-end"></span></span></span>';
  const [pages, check] = button.querySelectorAll(".copy-icon");
  const [stem, ends] = button.querySelector(".copy-text").children;
  const [asked, said] = ends.children;
  stem.textContent = title.slice(0, shared);
  asked.textContent = title.slice(shared);
  said.textContent = answer.slice(shared);
  // The word is drawn in pieces, so the button is named whole.
  button.setAttribute("aria-label", title);
  // The button keeps its width, so the line around it never moves; the endings take the room of the one shown.
  button.style.minWidth = `${button.getBoundingClientRect().width}px`;
  ends.style.width = `${asked.getBoundingClientRect().width}px`;
  const fit = (end) => {
    const from = ends.getBoundingClientRect().width;
    const to = end.getBoundingClientRect().width;
    ends.style.width = `${to}px`;
    if (!reduceMotion.matches) {
      ends.animate([{ width: `${from}px` }, { width: `${to}px` }], { duration: 360,
        easing: "cubic-bezier(0.22, 1, 0.36, 1)" });
    }
  };
  const shrunk = { transform: "scale(0.5)", filter: "blur(3px)" };
  const faded = { transform: "none", filter: "blur(2px)" };
  let saying = false;
  let checked = false;
  let timer = 0;
  const say = (shown) => {
    if (shown === saying) return;
    saying = shown;
    button.setAttribute("aria-label", shown ? stem.textContent + said.textContent : title);
    fit(shown ? said : asked);
    fadeAway(shown ? asked : said, faded);
    comeIn(shown ? said : asked, faded, false);
  };
  const tick = (shown) => {
    if (shown === checked) return;
    checked = shown;
    fadeAway(shown ? pages : check, shrunk);
    comeIn(shown ? check : pages, shrunk, true);
  };
  button.addEventListener("click", async () => {
    let copied = true;
    if (navigator.clipboard?.writeText) {
      try {
        await navigator.clipboard.writeText(button.dataset.copy);
      } catch {
        copied = copyThroughSelection(button.dataset.copy);
      }
    } else {
      copied = copyThroughSelection(button.dataset.copy);
    }
    if (copied) {
      stem.textContent = title.slice(0, shared);
      said.textContent = answer.slice(shared);
      copyStatus.textContent = "";
      setTimeout(() => { copyStatus.textContent = answer; }, 50);
      document.dispatchEvent(new CustomEvent("peel:cheer"));
    } else {
      stem.textContent = "";
      said.textContent = "Press ⌘C";
      const range = document.createRange();
      range.selectNodeContents(button.previousElementSibling);
      getSelection().removeAllRanges();
      getSelection().addRange(range);
    }
    say(true);
    tick(copied);
    clearTimeout(timer);
    timer = setTimeout(() => {
      stem.textContent = title.slice(0, shared);
      say(false);
      tick(false);
    }, 1600);
  });
});

// Chip rows wrap evenly, like balanced text, never narrower than their widest chip.
const balanceChips = (list) => {
  list.style.maxWidth = "";
  const items = [...list.children];
  const rows = () => new Set(items.map((item) => item.offsetTop)).size;
  const count = rows();
  if (count < 2) return;
  let [low, high] = [Math.max(...items.map((item) => item.offsetWidth)), list.clientWidth];
  while (high - low > 2) {
    const middle = (low + high) / 2;
    list.style.maxWidth = `${middle}px`;
    if (rows() > count) low = middle;
    else high = middle;
  }
  list.style.maxWidth = `${Math.ceil(high)}px`;
};
// Balanced again whenever the room around a list changes width, which a page laid out before it was shown needs too.
const chipLists = new Map(
  [...document.querySelectorAll(".chips, .languages")].map((list) => [list.parentElement, list])
);
chipLists.forEach(balanceChips);
const chipRoom = new Map();
const chipObserver = new ResizeObserver((entries) => {
  for (const { target, contentRect } of entries) {
    if (chipRoom.get(target) === contentRect.width) continue;
    chipRoom.set(target, contentRect.width);
    requestAnimationFrame(() => balanceChips(chipLists.get(target)));
  }
});
chipLists.forEach((list, room) => chipObserver.observe(room));

const toTop = document.querySelector(".to-top");
const heroActions = document.querySelector(".hero .actions");
const ringByScript = !CSS.supports("animation-timeline: scroll()");
let toTopQueued = false;
const updateToTop = () => {
  toTopQueued = false;
  // Shown once the Download button has scrolled away above.
  toTop.classList.toggle("shown", heroActions.getBoundingClientRect().bottom < 0);
  // Where CSS can't follow the scroll, the ring is filled here.
  if (ringByScript) {
    const range = document.documentElement.scrollHeight - innerHeight;
    toTop.style.setProperty("--progress", range > 0 ? Math.min(1, scrollY / range) : 0);
  }
};
const queueToTop = () => {
  if (toTopQueued) return;
  toTopQueued = true;
  requestAnimationFrame(updateToTop);
};
addEventListener("scroll", queueToTop, { passive: true });
addEventListener("resize", queueToTop);
updateToTop();

// The header turns light while the paper is under its middle, watched across a line one pixel high there.
const header = document.querySelector(".nav");
const headerBar = header.querySelector(".wrap");
const papers = document.querySelectorAll(".paper");
let paperWatch = null;
const watchPaper = () => {
  paperWatch?.disconnect();
  const { top, height } = headerBar.getBoundingClientRect();
  const middle = Math.round(top + height / 2);
  const under = new Set();
  paperWatch = new IntersectionObserver((entries) => {
    for (const entry of entries) {
      if (entry.isIntersecting) under.add(entry.target);
      else under.delete(entry.target);
    }
    header.classList.toggle("over-paper", under.size > 0);
  }, { rootMargin: `${-middle}px 0px ${middle + 1 - innerHeight}px 0px` });
  papers.forEach((paper) => paperWatch.observe(paper));
};
watchPaper();
addEventListener("resize", watchPaper);

// The themes as a book of pages, as the Themes tab in Peel shows them. It comes to rest on a page as a spring does.
const book = document.querySelector(".book");
if (book) {
  const stage = book.querySelector(".book-stage");
  const pages = [...stage.querySelectorAll(".book-page")];
  const title = book.querySelector(".theme-name");
  const status = book.querySelector('[role="status"]');
  const [previous, next] = book.querySelectorAll(".book-turn");
  const last = pages.length - 1;
  const reach = 2;
  const give = 0.6;
  const now = () => performance.now() / 1000;
  let shown = Math.max(0, pages.findIndex((page) => page.classList.contains("shown")));
  let said = shown;
  let frame = 0;
  let queued = 0;
  let drag = null;
  let scroll = null;
  let scrollEnd = 0;

  // A spring that comes to rest on its target without going past it; the farther it goes, the longer it takes.
  const response = (distance) => 0.36 + 0.07 * Math.log2(Math.max(1, distance));
  const still = (at) => ({ target: at, offset: 0, speed: 0, start: 0, stiffness: 0 });
  let motion = still(shown);
  const position = (spring, time) => {
    if (!spring.stiffness) return spring.target + spring.offset;
    const t = Math.max(0, time - spring.start);
    const pull = spring.speed + spring.stiffness * spring.offset;
    return spring.target + (spring.offset + pull * t) * Math.exp(-spring.stiffness * t);
  };
  const velocity = (spring, time) => {
    if (!spring.stiffness) return 0;
    const t = Math.max(0, time - spring.start);
    const pull = spring.speed + spring.stiffness * spring.offset;
    return (pull - spring.stiffness * (spring.offset + pull * t)) * Math.exp(-spring.stiffness * t);
  };
  const settled = (spring, time) => {
    return Math.abs(position(spring, time) - spring.target) < 0.0005 && Math.abs(velocity(spring, time)) < 0.005;
  };
  const heading = (spring, target, time) => {
    const at = position(spring, time);
    const stiffness = (2 * Math.PI) / response(Math.abs(target - at));
    return { target, offset: at - target, speed: velocity(spring, time), start: time, stiffness };
  };
  // A page let go of while moving goes on as far as its speed carries it, at most six pages.
  const thrown = (from, speed, time) => {
    const target = Math.min(Math.max(Math.round(from + Math.max(-6, Math.min(6, speed * 0.3))), 0), last);
    const distance = target - from;
    const stiffness =
      Math.abs(speed) >= 2 && distance * speed > 0
        ? Math.min(Math.max(2 * Math.abs(speed / distance), 5), 40)
        : (2 * Math.PI) / response(Math.abs(distance));
    return { target, offset: -distance, speed, start: time, stiffness };
  };
  // Past the first and the last page the book gives a little, and less the farther it is pulled.
  const banded = (at) => {
    const eased = (beyond) => give * (1 - 1 / ((beyond * 0.55) / give + 1));
    if (at < 0) return -eased(-at);
    if (at > last) return last + eased(at - last);
    return at;
  };
  const unbanded = (at) => {
    const undone = (beyond) => (give / 0.55) * (1 / (1 - Math.min(beyond, give * 0.999) / give) - 1);
    if (at < 0) return -undone(-at);
    if (at > last) return last + undone(at - last);
    return at;
  };

  const show = (index) => {
    const before = pages[shown];
    before.classList.remove("shown");
    before.removeAttribute("role");
    before.removeAttribute("aria-roledescription");
    before.removeAttribute("aria-label");
    before.setAttribute("aria-hidden", "true");
    before.querySelector("img").alt = "";
    shown = index;
    const page = pages[index];
    page.classList.add("shown");
    page.setAttribute("role", "group");
    page.setAttribute("aria-roledescription", "slide");
    page.setAttribute("aria-label", `${index + 1} of ${pages.length}`);
    page.removeAttribute("aria-hidden");
    page.querySelector("img").alt = `The ${page.dataset.name} theme in Terminal`;
    title.textContent = page.dataset.name;
    previous.setAttribute("aria-disabled", String(index === 0));
    next.setAttribute("aria-disabled", String(index === last));
  };

  // A page changes only its transform and the opacity of its shadow and shade, each written only when it changes.
  const written = pages.map(() => new Map());
  const put = (index, name, value) => {
    if (written[index].get(name) === value) return;
    written[index].set(name, value);
    pages[index].style.setProperty(name, value);
  };
  const draw = (time = now()) => {
    const at = position(motion, time);
    const near = [];
    pages.forEach((page, index) => {
      const distance = index - at;
      const far = Math.abs(distance);
      if (page.hidden !== far >= reach) page.hidden = far >= reach;
      if (page.hidden) return;
      near.push([far, index]);
      const side = distance < 0 ? -1 : 1;
      const progress = Math.min(far * 2, 1);
      const turned = progress * progress * (3 - 2 * progress);
      const x = side * Math.min(far, 1) * 62;
      const pose = `rotateY(${-side * turned * 52}deg) scale(${1 - turned * 0.16})`;
      put(index, "transform", `translate3d(${x}%, 0, 0) ${pose}`);
      put(index, "--shadow", String(Math.max(0, Math.min(1, reach - far))));
      put(index, "--shade", String(turned * 0.18));
      put(index, "--shade-side", String(-side));
    });
    // The nearer a page, the higher it stands.
    near.sort(([a], [b]) => a - b).forEach(([, index], rank) => put(index, "z-index", String(near.length - rank)));
    const nearest = Math.min(Math.max(Math.round(at), 0), last);
    if (nearest !== shown) show(nearest);
  };
  // What a drag or a scroll moves is drawn once a frame, however often its events come.
  const drawSoon = () => {
    if (queued) return;
    queued = requestAnimationFrame(() => {
      queued = 0;
      draw();
    });
  };

  // Said once the book rests, so a drag across many pages says only the page it stopped on.
  const settle = () => {
    if (shown === said) return;
    said = shown;
    status.textContent = `${pages[shown].dataset.name}, ${shown + 1} of ${pages.length}`;
  };

  const run = () => {
    if (frame) return;
    const tick = () => {
      frame = 0;
      const time = now();
      if (motion.stiffness && settled(motion, time)) motion = still(motion.target);
      draw(time);
      if (motion.stiffness) frame = requestAnimationFrame(tick);
      else settle();
    };
    frame = requestAnimationFrame(tick);
  };
  const go = (index) => {
    const target = Math.min(Math.max(index, 0), last);
    const time = now();
    motion = reduceMotion.matches ? still(target) : heading(motion, target, time);
    draw(time);
    if (motion.stiffness) run();
    else settle();
  };
  const turn = (offset) => go(Math.round(motion.target) + offset);
  const hold = () => {
    cancelAnimationFrame(frame);
    frame = 0;
    motion = still(position(motion, now()));
  };

  // A drag or a scroll measures the page once, as it starts, so nothing reads the layout while the book moves.
  const track = (from) => ({ from, raw: from, samples: [], width: pages[shown].offsetWidth });
  const record = (tracking, at, time) => {
    tracking.samples = [...tracking.samples, [time, at]].filter(([when]) => time - when <= 0.1);
  };
  const speedOf = ({ samples }, time) => {
    const first = samples[0];
    const latest = samples[samples.length - 1];
    if (!first || time - latest[0] >= 0.06 || latest[0] - first[0] <= 0.008) return 0;
    return (latest[1] - first[1]) / (latest[0] - first[0]);
  };
  const release = (tracking, time) => {
    const at = position(motion, now());
    const spring = thrown(at, reduceMotion.matches ? 0 : speedOf(tracking, time), now());
    motion = reduceMotion.matches ? still(spring.target) : spring;
    draw();
    if (motion.stiffness) run();
    else settle();
  };

  stage.addEventListener("pointerdown", (event) => {
    if (event.button !== 0 || drag) return;
    hold();
    const pressed = pages.indexOf(event.target.closest(".book-page"));
    drag = { ...track(unbanded(motion.target)), id: event.pointerId, origin: event.clientX, pressed, moving: false };
  });
  stage.addEventListener("pointermove", (event) => {
    if (!drag || event.pointerId !== drag.id) return;
    const moved = event.clientX - drag.origin;
    if (!drag.moving) {
      if (Math.abs(moved) < 3) return;
      drag.moving = true;
      stage.setPointerCapture(event.pointerId);
    }
    drag.raw = drag.from - moved / (drag.width * 0.62);
    const at = banded(drag.raw);
    record(drag, at, event.timeStamp / 1000);
    motion = still(at);
    drawSoon();
  });
  const letGo = (event) => {
    if (!drag || event.pointerId !== drag.id) return;
    const ended = drag;
    drag = null;
    const here = pages.indexOf(event.target.closest(".book-page"));
    if (event.type === "pointerup" && !ended.moving && ended.pressed >= 0 && here === ended.pressed) {
      go(ended.pressed);
    } else {
      release(ended, event.timeStamp / 1000);
    }
  };
  stage.addEventListener("pointerup", letGo);
  stage.addEventListener("pointercancel", letGo);
  // A sideways scroll turns the book; one up or down scrolls the page as always.
  stage.addEventListener(
    "wheel",
    (event) => {
      if (Math.abs(event.deltaX) <= Math.abs(event.deltaY)) return;
      event.preventDefault();
      if (!scroll) {
        hold();
        scroll = track(unbanded(motion.target));
      }
      scroll.raw += (event.deltaMode === 1 ? event.deltaX * 16 : event.deltaX) / (scroll.width * 0.62);
      const at = banded(scroll.raw);
      record(scroll, at, event.timeStamp / 1000);
      motion = still(at);
      drawSoon();
      clearTimeout(scrollEnd);
      scrollEnd = setTimeout(() => {
        const ended = scroll;
        scroll = null;
        release(ended, now());
      }, 120);
    },
    { passive: false },
  );
  book.addEventListener("keydown", (event) => {
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    const moves = { ArrowLeft: () => turn(-1), ArrowRight: () => turn(1), Home: () => go(0), End: () => go(last) };
    if (!moves[event.key]) return;
    event.preventDefault();
    moves[event.key]();
  });
  for (const button of [previous, next]) {
    button.addEventListener("click", () => {
      if (button.getAttribute("aria-disabled") !== "true") turn(Number(button.dataset.turn));
    });
  }
  book.classList.add("is-live");
  show(shown);
  draw();
}

// The lists of points: the titles beside the point chosen, in a box the chosen title is a tab of. Each title is a
// button in a heading, as in an accordion, so on a narrow screen the points open under their titles instead.
const sideBySide = matchMedia("(min-width: 1000px)");
const inARow = matchMedia("(min-width: 800px)");
const heights = new WeakMap();
const svgNS = "http://www.w3.org/2000/svg";

// Grows or shrinks an element between two heights, from wherever an earlier change left it.
const resize = (element, from, to, then) => {
  if (reduceMotion.matches) {
    then?.();
    return;
  }
  element.style.overflow = "hidden";
  const change = element.animate({ height: [`${from}px`, `${to}px`] }, {
    duration: 340,
    easing: "cubic-bezier(0.16, 1, 0.3, 1)",
  });
  heights.set(element, change);
  change.onfinish = () => {
    element.style.overflow = "";
    heights.delete(element);
    then?.();
  };
};

const choices = [...document.querySelectorAll("[data-choice]")].map((list) => {
  const name = list.closest("section").id;
  const choice = document.createElement("div");
  choice.className = "choice";
  const svg = document.createElementNS(svgNS, "svg");
  svg.setAttribute("class", "choice-shape");
  svg.setAttribute("aria-hidden", "true");
  const fill = document.createElementNS(svgNS, "path");
  fill.setAttribute("class", "fill");
  const edge = document.createElementNS(svgNS, "path");
  edge.setAttribute("class", "edge");
  svg.append(fill, edge);
  choice.append(svg);
  const points = [...list.children].map((point, index) => {
    const id = `${name}-point-${index + 1}`;
    const label = document.createElement("span");
    label.append(...point.querySelector("h3").childNodes);
    const button = document.createElement("button");
    button.type = "button";
    button.className = "choice-button";
    button.id = id;
    button.setAttribute("aria-expanded", "false");
    button.setAttribute("aria-controls", `${id}-text`);
    button.append(point.querySelector(".icon"), label);
    const heading = document.createElement("h3");
    heading.className = "choice-title";
    heading.append(button);
    const title = document.createElement("p");
    title.className = "choice-heading";
    title.setAttribute("aria-hidden", "true");
    title.textContent = label.textContent;
    const text = point.querySelector("p");
    text.className = "choice-text";
    const body = document.createElement("div");
    body.className = "choice-body";
    body.append(title, text);
    const panel = document.createElement("div");
    panel.className = "choice-panel";
    panel.id = `${id}-text`;
    panel.append(body);
    const item = document.createElement("div");
    item.className = "choice-item";
    item.style.setProperty("--column", index + 2);
    item.append(heading, panel);
    choice.append(item);
    return { button, panel };
  });
  choice.style.setProperty("--points", points.length);
  list.replaceWith(choice);
  const row = list.dataset.choice === "row";
  const tab = { svg, fill, edge, at: null, target: null, speed: null, stiffness: 0, lead: 1, frame: 0, last: 0 };
  return { choice, tab, points, row, wide: row ? inARow : sideBySide, chosen: 0 };
});

// What the page changes on its own, or as the layout moves, never animates.
const atOnce = (state, change) => {
  state.choice.classList.add("is-still");
  change();
  void state.choice.offsetWidth;
  state.choice.classList.remove("is-still");
};

const BOX_RADIUS = 26;
const TAB_RADIUS = 12;
const HOLLOW_RADIUS = 12;
const SNAP = 16;
const round2 = (v) => Math.round(v * 100) / 100;

// The outline of the box and its tab as one shape, h inside the edge: 0 for the fill, half a point for its line.
// Worked out as if the tab came out of the left side: p runs from the tab into the box, q along that side. Where an
// edge of the tab meets the box, a hollow rounds the meeting, against the side or, near an end, against the corner.
const tabPath = (at, h) => {
  const R = BOX_RADIUS;
  const r = TAB_RADIUS;
  const c = HOLLOW_RADIUS;
  let P0;
  let P1;
  let Q0;
  let Q1;
  let B;
  let map;
  let flipped;
  if (at.side === "left") {
    [P0, P1, Q0, Q1, B] = [at.x0, at.x1, at.y0, at.y1, at.b];
    map = (p, q) => [p, q];
    flipped = false;
  } else {
    [P0, P1, Q0, Q1, B] = [at.y0, at.y1, at.x0, at.x1, at.b];
    map = (p, q) => [q, p];
    flipped = true;
  }
  const { a0, a1 } = at;
  // The hollow where the tab's edge at q = edge meets the box near its end at q = end: above the edge when toward
  // is -1, below it when 1.
  const hollow = (edge, end, toward) => {
    const fq = edge + toward * c;
    const corner = end - toward * R;
    const onSide = toward * (fq - corner) <= 0;
    const fp = onSide ? P0 - c : P0 + R - Math.sqrt(Math.max(0, (R + c) ** 2 - (fq - corner) ** 2));
    const [up, uq] = onSide ? [1, 0] : [(P0 + R - fp) / (R + c), (corner - fq) / (R + c)];
    return { onSide, corner, from: [fp, edge - toward * h], touch: [fp + (c + h) * up, fq + (c + h) * uq] };
  };
  const parts = [];
  const point = (p, q) => map(p, q).map(round2).join(" ");
  const to = (p, q) => parts.push(`${parts.length ? "L" : "M"}${point(p, q)}`);
  const turn = (radius, [p, q], outward) => {
    parts.push(`A${round2(radius)} ${round2(radius)} 0 0 ${outward !== flipped ? 1 : 0} ${point(p, q)}`);
  };
  const low = hollow(a1, Q1, 1);
  const high = hollow(a0, Q0, -1);
  to(P1 - R, Q0 + h);
  turn(R - h, [P1 - h, Q0 + R], true);
  to(P1 - h, Q1 - R);
  turn(R - h, [P1 - R, Q1 - h], true);
  to(P0 + R, Q1 - h);
  if (low.onSide) {
    turn(R - h, [P0 + h, low.corner], true);
    to(...low.touch);
  } else {
    turn(R - h, low.touch, true);
  }
  turn(c + h, low.from, false);
  to(B + r, a1 - h);
  turn(r - h, [B + h, a1 - r], true);
  to(B + h, a0 + r);
  turn(r - h, [B + r, a0 + h], true);
  to(...high.from);
  turn(c + h, high.touch, false);
  if (high.onSide) to(P0 + h, high.corner);
  turn(R - h, [P0 + R, Q0 + h], true);
  return `${parts.join("")}Z`;
};

// Where the box and the chosen title are, each edge on a whole pixel of the screen. The tab comes out of the left
// of the box, or out of its top when the titles stand in a row.
const tabTarget = (state) => {
  const { button, panel } = state.points[state.chosen];
  const origin = state.tab.svg.getBoundingClientRect();
  const scale = devicePixelRatio || 1;
  const snapX = (v) => Math.round((origin.left + v) * scale) / scale - origin.left;
  const snapY = (v) => Math.round((origin.top + v) * scale) / scale - origin.top;
  const box = {
    x0: snapX(panel.offsetLeft),
    y0: snapY(panel.offsetTop),
    x1: snapX(panel.offsetLeft + panel.offsetWidth),
    y1: snapY(panel.offsetTop + panel.offsetHeight),
  };
  const left = snapX(button.offsetLeft);
  const top = snapY(button.offsetTop);
  if (state.row) return { ...box, side: "top", a0: left, a1: snapX(button.offsetLeft + button.offsetWidth), b: top };
  return { ...box, side: "left", a0: top, a1: snapY(button.offsetTop + button.offsetHeight), b: left };
};

const drawTab = (tab) => {
  const { at } = tab;
  const across = at.side === "top";
  const low = across ? at.x0 : at.y0;
  const high = across ? at.x1 : at.y1;
  // The tab stays inside the box, and within a few points of an end it is drawn closer to it, so it meets the end
  // instead of creeping up to it.
  const pull = (gap) => (gap >= SNAP ? gap : gap * (3 * (gap / SNAP) ** 2 - 2 * (gap / SNAP) ** 3));
  let a0 = low + pull(Math.max(0, at.a0 - low));
  let a1 = high - pull(Math.max(0, high - at.a1));
  if (a1 - a0 < 2 * TAB_RADIUS) {
    if (a0 <= low) a1 = a0 + 2 * TAB_RADIUS;
    else a0 = a1 - 2 * TAB_RADIUS;
  }
  tab.fill.setAttribute("d", tabPath({ ...at, a0, a1 }, 0));
  tab.edge.setAttribute("d", tabPath({ ...at, a0, a1 }, 0.5));
};

// A critically damped spring, solved exactly at each frame, so the tab moves the same at any frame rate. Its edge in
// front is a little quicker than the one behind, and a title chosen on the way takes over the speed it has.
const tabResponse = (steps) => 0.26 + 0.06 * Math.log2(Math.max(1, steps));
const tabLead = (steps) => 1 + 0.3 / (1 + 0.35 * (Math.max(1, steps) - 1));
const tabSpring = (position, speed, target, omega, dt) => {
  const offset = position - target;
  const pull = speed + omega * offset;
  const decay = Math.exp(-omega * dt);
  return [target + (offset + pull * dt) * decay, (speed - omega * pull * dt) * decay];
};

const glide = (tab) => {
  const step = (now) => {
    const dt = Math.min(0.05, Math.max(0, (now - tab.last) / 1000));
    tab.last = now;
    const { at, target, speed } = tab;
    const forward = target.a0 + target.a1 > at.a0 + at.a1;
    const lead = tab.stiffness * tab.lead;
    const omega = { a0: forward ? tab.stiffness : lead, a1: forward ? lead : tab.stiffness };
    let moving = false;
    for (const key of ["a0", "a1"]) {
      [at[key], speed[key]] = tabSpring(at[key], speed[key], target[key], omega[key], dt);
      if (Math.abs(at[key] - target[key]) > 0.02 || Math.abs(speed[key]) > 2) moving = true;
    }
    if (!moving) {
      Object.assign(at, target);
      tab.speed = { a0: 0, a1: 0 };
      tab.frame = 0;
    }
    drawTab(tab);
    if (moving) tab.frame = requestAnimationFrame(step);
  };
  if (!tab.frame) {
    tab.last = document.timeline?.currentTime ?? performance.now();
    tab.frame = requestAnimationFrame(step);
  }
};

// Draws the tab at the chosen title, or lets it glide there from the one before.
const place = (state) => {
  const { tab } = state;
  const target = tabTarget(state);
  const { at } = tab;
  const same = at && ["side", "x0", "x1", "y0", "y1", "b"].every((key) => at[key] === target[key]);
  tab.target = target;
  if (!same || state.choice.classList.contains("is-still") || reduceMotion.matches) {
    cancelAnimationFrame(tab.frame);
    tab.frame = 0;
    tab.at = { ...target };
    tab.speed = { a0: 0, a1: 0 };
    drawTab(tab);
    return;
  }
  const steps = Math.abs(target.a0 + target.a1 - at.a0 - at.a1) / 2 / Math.max(1, target.a1 - target.a0);
  tab.stiffness = (2 * Math.PI) / tabResponse(steps);
  tab.lead = tabLead(steps);
  glide(tab);
};

const choose = (state, index) => {
  if (index === state.chosen) return;
  const leaving = state.points[state.chosen];
  leaving.button.setAttribute("aria-expanded", "false");
  leaving.panel.classList.remove("is-open");
  state.chosen = index;
  const coming = state.points[index];
  coming.button.setAttribute("aria-expanded", "true");
  coming.panel.classList.add("is-open");
  place(state);
};

const openPoint = ({ button, panel }) => {
  const from = panel.getBoundingClientRect().height;
  heights.get(panel)?.cancel();
  button.setAttribute("aria-expanded", "true");
  panel.classList.add("is-open");
  resize(panel, from, panel.offsetHeight);
};

const closePoint = ({ button, panel }) => {
  const from = panel.getBoundingClientRect().height;
  heights.get(panel)?.cancel();
  button.setAttribute("aria-expanded", "false");
  resize(panel, from, 0, () => panel.classList.remove("is-open"));
};

// Side by side or in a row, one point always shows; stacked, the point chosen last opens and the others close.
const arrange = () => {
  for (const state of choices) {
    const stacked = !state.wide.matches;
    atOnce(state, () => {
      state.choice.classList.toggle("is-stacked", stacked);
      state.choice.classList.toggle("is-row", state.row && !stacked);
      state.points.forEach(({ button, panel }, index) => {
        heights.get(panel)?.cancel();
        panel.style.overflow = "";
        button.setAttribute("aria-expanded", String(index === state.chosen));
        panel.classList.toggle("is-open", index === state.chosen);
      });
      if (!stacked) place(state);
    });
  }
};

for (const state of choices) {
  state.points.forEach((point, index) => {
    point.button.addEventListener("click", () => {
      if (state.wide.matches) {
        choose(state, index);
      } else if (point.button.getAttribute("aria-expanded") === "true") {
        closePoint(point);
      } else {
        openPoint(point);
        state.chosen = index;
      }
    });
  });
  // The arrows, Home and End move between the titles; side by side or in a row the point follows.
  state.choice.addEventListener("keydown", (event) => {
    if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return;
    const buttons = state.points.map(({ button }) => button);
    const at = buttons.indexOf(document.activeElement);
    const step = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[event.key];
    if (at < 0 || (!step && event.key !== "Home" && event.key !== "End")) return;
    event.preventDefault();
    const next = event.key === "Home" ? 0 : event.key === "End" ? buttons.length - 1
      : (at + step + buttons.length) % buttons.length;
    buttons[next].focus();
    if (state.wide.matches) choose(state, next);
  });
}
arrange();
sideBySide.addEventListener("change", arrange);
inARow.addEventListener("change", arrange);
const layoutWatch = new ResizeObserver((entries) => {
  for (const { target } of entries) {
    const state = choices.find(({ choice }) => choice === target);
    if (state.wide.matches) atOnce(state, () => place(state));
  }
});
choices.forEach(({ choice }) => layoutWatch.observe(choice));

// A question opens by growing to its answer and closes by shrinking back. Find in page still opens one by itself.
for (const question of document.querySelectorAll(".faq details")) {
  const summary = question.querySelector("summary");
  summary.addEventListener("click", (event) => {
    if (reduceMotion.matches) return;
    event.preventDefault();
    const opening = !question.open || question.classList.contains("is-closing");
    const from = question.getBoundingClientRect().height;
    heights.get(question)?.cancel();
    question.classList.toggle("is-closing", !opening);
    question.open = true;
    const style = getComputedStyle(question);
    const closed = summary.offsetHeight + parseFloat(style.paddingTop) + parseFloat(style.paddingBottom)
      + parseFloat(style.borderTopWidth) + parseFloat(style.borderBottomWidth);
    resize(question, from, opening ? question.offsetHeight : closed, () => {
      question.open = opening;
      question.classList.remove("is-closing");
    });
    if (opening) {
      const answer = question.querySelector("p");
      answer.animate({ opacity: [0, 1] }, { duration: 320, delay: 60, easing: "ease-out", fill: "backwards" });
    }
  });
}

// A pill or a link of the header gives a little under a press and springs back, and the heart of Sponsor beats once.
const scaleOf = (element) => new DOMMatrixReadOnly(getComputedStyle(element).transform).a;
for (const control of document.querySelectorAll(".pill, .nav-links a")) {
  const heart = control.querySelector(".heart");
  const beat = () => heart?.animate([
    { transform: "scale(1)" },
    { transform: "scale(1.28)", offset: 0.25 },
    { transform: "scale(0.94)", offset: 0.45 },
    { transform: "scale(1.1)", offset: 0.65 },
    { transform: "scale(1)" },
  ], { duration: 650, easing: "ease-out" });
  let hold = null;
  control.addEventListener("pointerdown", (event) => {
    if (reduceMotion.matches || event.button !== 0) return;
    const from = scaleOf(control);
    hold?.cancel();
    hold = control.animate([{ transform: `scale(${from})` }, { transform: "scale(0.95)" }], {
      duration: 110,
      easing: "ease-out",
      fill: "forwards",
    });
    beat();
  });
  const release = () => {
    if (!hold) return;
    const from = scaleOf(control);
    hold.cancel();
    hold = null;
    control.animate([
      { transform: `scale(${from})` },
      { transform: "scale(1.02)", offset: 0.5 },
      { transform: "scale(1)" },
    ], { duration: 420, easing: "cubic-bezier(0.22, 1, 0.36, 1)" });
  };
  for (const type of ["pointerup", "pointerleave", "pointercancel"]) control.addEventListener(type, release);
  control.addEventListener("click", (event) => {
    if (event.detail !== 0 || reduceMotion.matches) return;
    control.animate([
      { transform: "scale(1)" },
      { transform: "scale(0.95)", offset: 0.3 },
      { transform: "scale(1.02)", offset: 0.65 },
      { transform: "scale(1)" },
    ], { duration: 450, easing: "ease-out" });
    beat();
  });
}

document.querySelectorAll("[data-download]").forEach((link) => {
  link.addEventListener("click", () => document.dispatchEvent(new CustomEvent("peel:cheer")));
});

const shownRelease = document.querySelector("[data-build]");
const showRelease = (text) => {
  if (!shownRelease || shownRelease.textContent === text) return;
  if (reduceMotion.matches || !shownRelease.animate) {
    shownRelease.textContent = text;
    return;
  }
  return shownRelease.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 150, easing: "ease-in" }).finished
    .then(() => {
      shownRelease.textContent = text;
      return shownRelease.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 220, easing: "ease-out" }).finished;
    });
};
// GitHub names only the version: the build is the one the release's tagged project carries.
const buildOf = (tag) => {
  return fetch(`https://raw.githubusercontent.com/TuguiDragos/Peel/${tag}/Peel.xcodeproj/project.pbxproj`, {
    priority: "low",
  })
    .then((response) => (response.ok ? response.text() : Promise.reject(response.status)))
    .then((project) => {
      const versions = new Set(Array.from(project.matchAll(/MARKETING_VERSION = ([\d.]+);/g), (match) => match[1]));
      const builds = new Set(Array.from(project.matchAll(/CURRENT_PROJECT_VERSION = (\d+);/g), (match) => match[1]));
      return versions.size === 1 && builds.size === 1 && versions.has(tag.slice(1)) ? [...builds][0] : null;
    })
    .catch(() => null);
};

// Without an answer, Download keeps leading to the page of the latest release, and the header keeps its version.
fetch("https://api.github.com/repos/TuguiDragos/Peel/releases/latest", {
  headers: { Accept: "application/vnd.github+json" },
  priority: "low",
})
  .then((response) => (response.ok ? response.json() : Promise.reject(response.status)))
  .then((release) => {
    const prefix = "https://github.com/TuguiDragos/Peel/releases/download/";
    const image = (release.assets || []).find((asset) => {
      return /\.dmg$/i.test(asset.name) && String(asset.browser_download_url).startsWith(prefix);
    });
    if (image) {
      document.querySelectorAll("[data-download]").forEach((link) => {
        link.href = image.browser_download_url;
      });
    }
    const tag = String(release.tag_name || "");
    if (!/^v\d+\.\d+\.\d+$/.test(tag)) return;
    const version = tag.slice(1);
    return buildOf(tag).then((build) => {
      if (build) return showRelease(`${version} (${build})`);
      if (!shownRelease || !shownRelease.textContent.startsWith(`${version} (`)) return showRelease(version);
    });
  })
  .catch(() => {});
