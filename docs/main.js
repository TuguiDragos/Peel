// What the scripts say stands in the page, in the language of the page.
const words = () => JSON.parse(document.getElementById("words").textContent);

// Copy answers as it does in Peel: a check takes the place of its icon and its word becomes Copied, for 1.6 seconds.
const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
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
  let title = button.textContent.trim();
  button.innerHTML = '<span class="copy-icons" aria-hidden="true">'
    + '<svg class="copy-icon copy-pages" viewBox="0 0.75 16 16"><rect x="5.5" y="2.5" width="8" height="9.5" rx="1.6"/>'
    + '<path d="M10.5 12v1.4a1.6 1.6 0 0 1-1.6 1.6H4.1a1.6 1.6 0 0 1-1.6-1.6V7.6A1.6 1.6 0 0 1 4.1 6h1.4"/></svg>'
    + '<svg class="copy-icon copy-check" viewBox="0 0 16 16"><path pathLength="1" d="m3.5 8.5 3 3 6-7"/></svg></span>'
    + '<span class="copy-text" aria-hidden="true"><span></span><span class="copy-ends">'
    + '<span class="copy-end copy-asked"></span><span class="copy-end copy-said"></span></span></span>';
  const [stem, ends] = button.querySelector(".copy-text").children;
  const [asked, said] = ends.children;
  // Each letter is a piece of its own, so the styles can move them one after another.
  const spell = (end, text) => {
    end.replaceChildren(...[...text].map((letter, place) => {
      const piece = document.createElement("span");
      piece.className = "copy-letter";
      piece.style.setProperty("--place", place);
      piece.textContent = letter;
      return piece;
    }));
  };
  // Only the ending changes: the letters the word shares with its answer stay where they are.
  let answer = "";
  const answerWith = (text) => {
    if (text === answer) return;
    answer = text;
    let shared = 0;
    while (shared < Math.min(title.length, text.length) && title[shared] === text[shared]) shared += 1;
    stem.textContent = title.slice(0, shared);
    spell(asked, title.slice(shared));
    spell(said, text.slice(shared));
    // New letters take their places at rest first, so they leave and arrive from there. The ending shown gets
    // its room at once, so a word cut at another letter stays where it stood.
    ends.style.width = "";
    fit(button.classList.contains("is-answering") ? said : asked);
    ends.getBoundingClientRect();
  };
  // A press scales the button, so widths are read from the layout, which stays as it is. A room that narrows
  // waits for the last letter that leaves it, so no letter rides toward the edge of the button.
  const fit = (end) => {
    const width = parseFloat(getComputedStyle(end).width);
    ends.classList.toggle("is-narrowing", width < parseFloat(getComputedStyle(ends).width));
    ends.style.setProperty("--last", Math.max((end === said ? asked : said).childElementCount - 1, 0));
    ends.style.width = `${width}px`;
  };
  // The word is drawn in pieces, so the button is named whole, and at rest: another language can come while it
  // answers. It keeps the width of its longer word, so the line around it never moves; the endings take the room
  // of the one shown.
  const name = () => {
    answer = "";
    button.classList.remove("is-answering", "is-copied");
    answerWith(words().copied);
    button.setAttribute("aria-label", title);
    button.style.minWidth = ends.style.width = "";
    button.style.minWidth = `${button.getBoundingClientRect().width}px`;
    fit(asked);
  };
  name();
  document.addEventListener("peel:language", () => {
    title = words().copy;
    name();
  });
  // The styles move each piece from where it is, so a press in the middle of a change never jumps.
  const show = (answering, copied) => {
    button.classList.toggle("is-answering", answering);
    button.classList.toggle("is-copied", answering && copied);
    button.setAttribute("aria-label", answering ? answer : title);
    fit(answering ? said : asked);
  };
  let timer = 0;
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
    answerWith(copied ? words().copied : words().copyByHand);
    if (copied) {
      copyStatus.textContent = "";
      setTimeout(() => { copyStatus.textContent = answer; }, 50);
      document.dispatchEvent(new CustomEvent("peel:cheer"));
    } else {
      const range = document.createRange();
      range.selectNodeContents(button.previousElementSibling);
      getSelection().removeAllRanges();
      getSelection().addRange(range);
    }
    show(true, copied);
    clearTimeout(timer);
    // As long again after its way back, the word is cut for Copied again, so an answer by hand leaves nothing behind.
    timer = setTimeout(() => {
      show(false, false);
      timer = setTimeout(() => answerWith(words().copied), 1600);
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
// The words of another language have other widths.
document.addEventListener("peel:language", () => chipLists.forEach(balanceChips));

// A link to a place on the page glides there: off at once, quick to speed and long to settle, so the eye catches
// where it lands. The place is the one the browser would choose, found again at each frame, since the page may
// grow on the way. A touch of the page ends the glide, and whoever asked for less motion gets the plain jump.
if (!reduceMotion.matches) {
  const SETTLES = 9;
  const whole = 1 - (1 + SETTLES) * Math.exp(-SETTLES);
  const root = document.documentElement;
  let glide = 0;
  const stopAt = (target) => {
    const room = parseFloat(getComputedStyle(root).scrollPaddingTop)
      + parseFloat(getComputedStyle(target).scrollMarginTop);
    const far = target.getBoundingClientRect().top + scrollY - (room || 0);
    return Math.max(0, Math.min(root.scrollHeight - innerHeight, far));
  };
  for (const type of ["wheel", "touchstart", "pointerdown", "keydown"]) {
    addEventListener(type, () => { glide += 1; }, { passive: true });
  }
  document.addEventListener("click", (event) => {
    const link = event.target.closest?.('a[href^="#"]');
    if (!link || link.matches(".skip") || event.defaultPrevented || event.button
      || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    const target = document.getElementById(decodeURIComponent(link.hash.slice(1)));
    if (!target) return;
    event.preventDefault();
    if (link.hash !== location.hash) {
      history.pushState(history.state, "", link.hash === "#top" ? location.pathname + location.search : link.hash);
    }
    const [mine, from, typed] = [glide += 1, scrollY, event.detail === 0];
    const length = Math.min(1.25, Math.max(0.75, 0.7 + Math.abs(stopAt(target) - from) / 9000));
    let began = null;
    const step = (now) => {
      if (glide !== mine) return;
      began ??= now;
      const share = Math.min(1, (now - began) / 1000 / length);
      const gone = (1 - (1 + SETTLES * share) * Math.exp(-SETTLES * share)) / whole;
      scrollTo({ top: from + (stopAt(target) - from) * gone, behavior: "instant" });
      if (share < 1) {
        requestAnimationFrame(step);
        return;
      }
      glide += 1;
      // Whoever came here from the keyboard goes on from where they arrived.
      if (typed) {
        if (!target.hasAttribute("tabindex")) target.setAttribute("tabindex", "-1");
        target.focus({ preventScroll: true });
      }
    };
    requestAnimationFrame(step);
    // A window that gets no frames, a hidden one, arrives all the same.
    setTimeout(() => {
      if (glide === mine) step(Infinity);
    }, length * 1000 + 400);
  });
}

const toTop = document.querySelector(".to-top");
const heroActions = document.querySelector(".hero .actions");
const ringByScript = !CSS.supports("animation-timeline: scroll()");
let toTopQueued = false;
const updateToTop = () => {
  toTopQueued = false;
  // Shown once the Download button has scrolled away above.
  toTop.classList.toggle("shown", heroActions.getBoundingClientRect().bottom < 0);
  // Where CSS cannot follow the scroll, the ring is filled here.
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
  // Every page is the same window in another theme, so the one in the document lends its window to the rest.
  const first = pages[shown];
  for (const page of pages) {
    if (!page.firstElementChild) page.append(first.firstElementChild.cloneNode(true));
  }
  const lines = pages.map((page) => [...page.querySelectorAll("dd")]);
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

  const named = (said, index) => {
    return said.replace("{name}", pages[index].dataset.name).replace("{index}", index + 1)
      .replace("{count}", pages.length);
  };
  const show = (index) => {
    const before = pages[shown];
    before.classList.remove("shown");
    before.removeAttribute("role");
    before.removeAttribute("aria-roledescription");
    before.removeAttribute("aria-label");
    before.setAttribute("aria-hidden", "true");
    shown = index;
    const page = pages[index];
    page.classList.add("shown");
    page.setAttribute("role", "group");
    page.setAttribute("aria-roledescription", words().slide);
    page.setAttribute("aria-label", named(words().theme, index));
    page.removeAttribute("aria-hidden");
    title.textContent = page.dataset.name;
    previous.setAttribute("aria-disabled", String(index === 0));
    next.setAttribute("aria-disabled", String(index === last));
  };
  // A change of language changes the window in the document and names its page. Each line of the other windows
  // takes the words of that one and stays the box it was, and the name goes to the page that is shown.
  document.addEventListener("peel:language", () => {
    const written = lines[pages.indexOf(first)];
    for (const copy of lines) {
      if (copy !== written) copy.forEach((line, index) => { line.innerHTML = written[index].innerHTML; });
    }
    for (const name of ["aria-roledescription", "aria-label"]) first.removeAttribute(name);
    show(shown);
  });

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
    status.textContent = named(words().themeShown, shown);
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
const heights = new WeakMap();
const svgNS = "http://www.w3.org/2000/svg";
const svgSet = (element, attributes) => {
  for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, value);
};
const svgPart = (name, attributes, parent) => {
  const element = document.createElementNS(svgNS, name);
  svgSet(element, attributes);
  parent?.append(element);
  return element;
};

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

// The title at an end of the box fills like a mist as the tab comes to it. Its shape and the line around it show
// through a mask that is clear above a slanted line and whole below it, and the line of the edge the tab had there
// goes out through the same mask turned over.
const MIST_STOPS = 8;
const mistParts = (svg, id) => {
  const defs = svgPart("defs", {}, svg);
  const maskOf = (name, fading) => {
    const shade = svgPart("linearGradient", { id: `${id}-${name}-shade`, gradientUnits: "userSpaceOnUse" }, defs);
    for (let stop = 0; stop <= MIST_STOPS; stop++) {
      const share = stop / MIST_STOPS;
      const whole = share * share * (3 - 2 * share);
      svgPart("stop", { offset: share, "stop-color": "#fff", "stop-opacity": fading ? 1 - whole : whole }, shade);
    }
    const mask = svgPart("mask", { id: `${id}-${name}`, maskUnits: "userSpaceOnUse" }, defs);
    return { shade, mask, cover: svgPart("rect", { fill: `url(#${id}-${name}-shade)` }, mask) };
  };
  return {
    masks: [maskOf("rising", false), maskOf("fading", true)],
    title: svgPart("path", { class: "fill", mask: `url(#${id}-rising)` }, svg),
    line: svgPart("path", { class: "edge", mask: `url(#${id}-rising)` }, svg),
    old: svgPart("path", { class: "edge", mask: `url(#${id}-fading)` }, svg),
  };
};

const choices = [...document.querySelectorAll("[data-choice]")].map((list) => {
  const name = list.closest("section").id;
  const choice = document.createElement("div");
  choice.className = "choice";
  const svg = svgPart("svg", { class: "choice-shape", "aria-hidden": "true" }, choice);
  const fill = svgPart("path", { class: "fill" }, svg);
  const edge = svgPart("path", { class: "edge" }, svg);
  const mist = [0, 1].map((end) => mistParts(svg, `${name}-mist-${end}`));
  // The point the page marks is the one shown at first; with no mark, the first.
  const chosen = Math.max(0, [...list.children].findIndex((point) => point.hasAttribute("data-chosen")));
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
    const text = point.querySelector("p");
    text.className = "choice-text";
    const body = document.createElement("div");
    body.className = "choice-body";
    body.append(text);
    const panel = document.createElement("div");
    panel.className = "choice-panel";
    panel.id = `${id}-text`;
    panel.append(body);
    const item = document.createElement("div");
    item.className = "choice-item";
    item.append(heading, panel);
    choice.append(item);
    return { button, panel };
  });
  choice.style.setProperty("--points", points.length);
  list.replaceWith(choice);
  const tab = {
    svg, fill, edge, mist, at: null, target: null, speed: null, rise: null, stiffness: 0, lead: 1, frame: 0, last: 0,
  };
  return { choice, tab, points, chosen };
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
// The mist: how deep it is from nothing to whole, how far behind it is at the far corner of the tab, and the
// response of the spring that carries it, slower than the one that carries the tab.
const MIST_DEPTH = 22;
const MIST_LAG = 24;
const MIST_RESPONSE = 0.42;
const round2 = (v) => Math.round(v * 100) / 100;

// A path under way. Its nodes are counted from an end of the box, toward the other end when sign is 1, and a curve
// walked against the way of the outline turns the other way.
const pathPen = () => {
  const parts = [];
  const point = (p, q) => [p, q].map(round2).join(" ");
  const move = (p, q) => parts.push(`M${point(p, q)}`);
  const to = (p, q) => parts.push(`${parts.length ? "L" : "M"}${point(p, q)}`);
  const turn = (radius, p, q, sweep) => {
    parts.push(`A${round2(radius)} ${round2(radius)} 0 0 ${sweep ? 1 : 0} ${point(p, q)}`);
  };
  const walk = (nodes, end, sign, against) => nodes.forEach(({ p, arc }) => {
    if (arc) turn(arc[0], p[0], end + sign * p[1], arc[1] !== against);
    else to(p[0], end + sign * p[1]);
  });
  return { move, to, turn, walk, done: (closed) => `${parts.join("")}${closed ? "Z" : ""}` };
};
// The same nodes walked the other way.
const backward = (nodes) => nodes.map((node, n) => (
  n === 0 ? { p: nodes[nodes.length - 1].p } : { p: nodes[nodes.length - 1 - n].p, arc: nodes[nodes.length - n].arc }
));

// Where an edge of the tab meets the box, a hollow rounds the meeting against the side, under the corner of the box;
// an edge nearer the end than the two need meets the corner itself. The step from the edge up to the end of the box.
const stepNodes = (at, depth, h) => {
  if (depth <= 0) return [];
  const [R, c] = [BOX_RADIUS, HOLLOW_RADIUS];
  const turn = depth >= R + c ? Math.PI / 2 : Math.acos(1 - depth / (R + c));
  const [sin, cos] = [Math.sin(turn), Math.cos(turn)];
  const foot = at.x0 + R - (R + c) * sin;
  const nodes = [
    { p: [foot, depth + h] },
    { p: [foot + (c + h) * sin, depth - c + (c + h) * cos], arc: [c + h, false] },
  ];
  if (depth > R + c) nodes.push({ p: [at.x0 + h, R] });
  nodes.push({ p: [at.x0 + R, h], arc: [R - h, true] });
  return nodes;
};
// Where the curve of a far corner of the tab starts, with `room` between the two edges of the tab: how far out from
// the upright line of the tab and how far in from the edge. With no room for both far corners, their curves cross.
const farCorner = (room, h) => {
  if (room >= 2 * TAB_RADIUS) return { out: h, deep: TAB_RADIUS };
  const drop = Math.min(TAB_RADIUS - h, TAB_RADIUS - Math.max(0, room) / 2);
  return { out: TAB_RADIUS - Math.sqrt((TAB_RADIUS - h) ** 2 - drop ** 2), deep: TAB_RADIUS - drop };
};
// The edge of the tab `level` from an end of the box: its far corner, the edge, and the step up to the box.
const edgeNodes = (at, level, room, h) => {
  const { out, deep } = farCorner(room, h);
  return [
    { p: [at.b + out, level + deep] },
    { p: [at.b + TAB_RADIUS, level + h], arc: [TAB_RADIUS - h, true] },
    ...stepNodes(at, level, h),
  ];
};
// The side of the box away from the tab, from one end to the other.
const awaySide = (pen, at, h) => {
  const R = BOX_RADIUS;
  pen.to(at.x1 - R, at.y0 + h);
  pen.turn(R - h, at.x1 - h, at.y0 + R, true);
  pen.to(at.x1 - h, at.y1 - R);
  pen.turn(R - h, at.x1 - R, at.y1 - h, true);
};

// The outline of the box and its tab as one shape, h inside the edge: 0 for the fill, half a point for its line.
// The tab comes out of the left side, with its edges `levels` from the two ends of the box.
const tabPath = (at, levels, h) => {
  const room = at.y1 - levels[1] - at.y0 - levels[0];
  const pen = pathPen();
  awaySide(pen, at, h);
  pen.walk(backward(edgeNodes(at, levels[1], room, h)), at.y1, -1, false);
  pen.walk(edgeNodes(at, levels[0], room, h), at.y0, 1, false);
  return pen.done(true);
};

// How an end of the box is walked: where it is, which way the other end lies, and whether nodes read in their own
// order go against the way of the outline.
const endOf = (at, end) => ({ from: end ? at.y1 : at.y0, sign: end ? -1 : 1, against: end === 1 });
// Where the line of the title at an end leaves the upright line of the tab, for a tab drawn at the foot of that
// title with `room` under its edge: at the foot of the far corner there, or on the far corner the tab still has.
const titleStart = (at, end, room, h) => {
  const tall = at.ends[end];
  if (room >= 2 * TAB_RADIUS) return [{ p: [at.b + h, tall + TAB_RADIUS] }];
  const { out, deep } = farCorner(room, h);
  return [
    { p: [at.b + out, tall + room - deep] },
    { p: [at.b + h, tall + room - TAB_RADIUS], arc: [TAB_RADIUS - h, true] },
  ];
};
// The title at an end: what a tab that lies on the end covers there and one that stands at the foot of the title
// does not, as far as the tab reaches.
const titlePath = (at, end, room) => {
  const { from, sign, against } = endOf(at, end);
  const start = titleStart(at, end, room, 0);
  const pen = pathPen();
  pen.walk([{ p: start[start.length - 1].p }, ...edgeNodes(at, 0, Infinity, 0)], from, sign, against);
  pen.to(at.x0 + BOX_RADIUS, from);
  pen.walk(backward(edgeNodes(at, at.ends[end], room, 0)), from, sign, !against);
  if (start.length > 1) pen.walk([start[1]], from, sign, against);
  return pen.done(true);
};
// The line around the title at an end: the upright line of the tab, its far corner and the level edge to the box.
const titleLine = (at, end, room) => {
  const { from, sign, against } = endOf(at, end);
  const pen = pathPen();
  pen.walk([...titleStart(at, end, room, 0.5), ...edgeNodes(at, 0, Infinity, 0.5)], from, sign, against);
  pen.to(at.x0 + BOX_RADIUS, from + sign * 0.5);
  return pen.done(false);
};
// The line of the edge of a tab that stands at the foot of the title at an end.
const footLine = (at, end, room) => {
  const { from, sign, against } = endOf(at, end);
  const pen = pathPen();
  pen.walk(edgeNodes(at, at.ends[end], room, 0.5), from, sign, against);
  return pen.done(false);
};
// The line around the rest of the shape while the mist rises: all of the outline but what lies in a title it fills.
const restLine = (at, levels, rising, room) => {
  const h = 0.5;
  const corner = at.x0 + BOX_RADIUS;
  const fits = room >= 2 * TAB_RADIUS;
  const feet = [at.y0 + at.ends[0] + TAB_RADIUS, at.y1 - at.ends[1] - TAB_RADIUS];
  const pen = pathPen();
  if (rising[0]) {
    pen.move(corner, at.y0 + h);
  } else {
    if (rising[1] && fits) pen.move(at.b + h, feet[1]);
    pen.walk(edgeNodes(at, levels[0], room, h), at.y0, 1, false);
  }
  awaySide(pen, at, h);
  if (rising[1]) pen.to(corner, at.y1 - h);
  else pen.walk(backward(edgeNodes(at, levels[1], room, h)), at.y1, -1, false);
  if (rising[0] && fits) {
    if (rising[1]) pen.move(at.b + h, feet[1]);
    pen.to(at.b + h, feet[0]);
  }
  return pen.done(false);
};

// Where the box and the chosen title are, each edge on a whole pixel of the screen, and the box as it is laid out.
const tabTarget = (state) => {
  const { button, panel } = state.points[state.chosen];
  const origin = state.tab.svg.getBoundingClientRect();
  const scale = devicePixelRatio || 1;
  const snapX = (v) => Math.round((origin.left + v) * scale) / scale - origin.left;
  const snapY = (v) => Math.round((origin.top + v) * scale) / scale - origin.top;
  const laid = [panel.offsetLeft, panel.offsetTop, panel.offsetWidth, panel.offsetHeight, button.offsetLeft];
  const box = {
    x0: snapX(laid[0]),
    y0: snapY(laid[1]),
    x1: snapX(laid[0] + laid[2]),
    y1: snapY(laid[1] + laid[3]),
  };
  const top = snapY(button.offsetTop);
  const bottom = snapY(button.offsetTop + button.offsetHeight);
  // How tall the first and the last title are: what the mist fills at each end.
  const ends = [state.points[0], state.points[state.points.length - 1]].map((point) => (
    snapY(point.button.offsetTop + point.button.offsetHeight) - snapY(point.button.offsetTop)
  ));
  return { ...box, a0: top, a1: bottom, b: snapX(laid[4]), ends, laid: laid.join(" ") };
};

// How far the edges of the tab are from the ends of the box, and how far the mist rises to be whole over a title.
const tabGaps = (at) => [Math.max(0, at.a0 - at.y0), Math.max(0, at.y1 - at.a1)];
const mistWhole = (at, end) => at.ends[end] + MIST_LAG + MIST_DEPTH;
// The mist for a tab that stands still: whole where the tab lies on an end, none elsewhere.
const mistAtRest = (at) => tabGaps(at).map((gap, end) => ({ reach: gap < 0.5 ? mistWhole(at, end) : 0, speed: 0 }));

// A tab that comes to an end of the box does not carry its edge into the title there. The edge stays at the foot of
// that title, and the title fills like a mist that rises from its foot, from the box to the far corner of the tab.
const drawTab = (tab) => {
  const { at } = tab;
  // The tab stays inside the box and keeps the height its two far corners need.
  let a0 = Math.max(at.y0, at.a0);
  let a1 = Math.min(at.y1, at.a1);
  if (a1 - a0 < 2 * TAB_RADIUS) {
    if (a0 <= at.y0) a1 = a0 + 2 * TAB_RADIUS;
    else a0 = a1 - 2 * TAB_RADIUS;
  }
  const gaps = [a0 - at.y0, at.y1 - a1];
  // Inside the title at an end the tab counts as lying on that end, and while the mist rises there the edge of what
  // is drawn whole stays at the foot of the title.
  const inside = gaps.map((gap, end) => gap < at.ends[end]);
  const rising = inside.map((within, end) => within && tab.rise[end].reach < mistWhole(at, end));
  const levels = gaps.map((gap, end) => (inside[end] ? 0 : gap));
  const whole = levels.map((level, end) => (rising[end] ? at.ends[end] : level));
  const room = at.y1 - whole[1] - at.y0 - whole[0];
  tab.fill.setAttribute("d", tabPath(at, whole, 0));
  tab.edge.setAttribute("d", rising.includes(true) ? restLine(at, levels, rising, room) : tabPath(at, levels, 0.5));
  rising.forEach((rises, end) => {
    const { masks, title, line, old } = tab.mist[end];
    if (!rises) {
      for (const part of [title, line, old]) part.setAttribute("d", "");
      return;
    }
    // The line of the mist stands `reach` above the foot of the title at the corner of the box and lower toward the
    // far corner of the tab, and the mist is whole MIST_DEPTH below it. The masks cover the title and that corner.
    const tall = at.ends[end];
    const corner = at.x0 + BOX_RADIUS;
    const foot = end ? at.y1 - tall : at.y0 + tall;
    const toward = end ? -1 : 1;
    const slope = MIST_LAG / (corner - at.b);
    const across = MIST_DEPTH / (1 + slope ** 2);
    const stands = foot - toward * tab.rise[end].reach;
    const slant = { x1: corner, y1: stands, x2: corner + slope * across, y2: stands + toward * across };
    const box = {
      x: at.b - 2,
      y: (end ? foot - TAB_RADIUS : at.y0) - 2,
      width: corner - at.b + 4,
      height: tall + TAB_RADIUS + 4,
    };
    for (const { shade, mask, cover } of masks) {
      svgSet(shade, slant);
      svgSet(mask, box);
      svgSet(cover, box);
    }
    title.setAttribute("d", titlePath(at, end, room));
    line.setAttribute("d", titleLine(at, end, room));
    old.setAttribute("d", footLine(at, end, room));
  });
};

// A critically damped spring, solved exactly at each frame, so what it carries moves the same at any frame rate.
const springToward = (position, speed, target, omega, dt) => {
  const offset = position - target;
  const pull = speed + omega * offset;
  const decay = Math.exp(-omega * dt);
  return [target + (offset + pull * dt) * decay, (speed - omega * pull * dt) * decay];
};
// The front edge of the tab is a little quicker than the one behind; a title chosen on the way takes over its speed.
const tabResponse = (steps) => 0.26 + 0.06 * Math.log2(Math.max(1, steps));
const tabLead = (steps) => 1 + 0.3 / (1 + 0.35 * (Math.max(1, steps) - 1));

// One step of the mist, dt seconds long: it rises over the title the tab is coming to, and a tab that leaves takes
// it back as it goes. Says whether it still rises.
const liftMist = (tab, dt) => {
  const { at, target } = tab;
  const gaps = tabGaps(at);
  const goals = tabGaps(target);
  let rising = false;
  tab.rise = tab.rise.map(({ reach, speed }, end) => {
    const whole = mistWhole(at, end);
    const share = Math.max(0, 1 - gaps[end] / at.ends[end]);
    if (goals[end] >= 0.5 || share === 0) return { reach: Math.min(reach, whole * share), speed: 0 };
    const [risen, pace] = springToward(reach, speed, whole, (2 * Math.PI) / MIST_RESPONSE, dt);
    if (whole - risen < 0.05) return { reach: whole, speed: 0 };
    rising = true;
    return { reach: risen, speed: pace };
  });
  return rising;
};

// One step of the motion, dt seconds long; says whether anything still moves.
const moveTab = (tab, dt) => {
  const { at, target, speed } = tab;
  const forward = target.a0 + target.a1 > at.a0 + at.a1;
  const lead = tab.stiffness * tab.lead;
  const omega = { a0: forward ? tab.stiffness : lead, a1: forward ? lead : tab.stiffness };
  let moving = false;
  for (const key of ["a0", "a1"]) {
    [at[key], speed[key]] = springToward(at[key], speed[key], target[key], omega[key], dt);
    if (Math.abs(at[key] - target[key]) > 0.02 || Math.abs(speed[key]) > 2) moving = true;
  }
  if (!moving) {
    Object.assign(at, target);
    tab.speed = { a0: 0, a1: 0 };
  }
  if (liftMist(tab, dt)) moving = true;
  drawTab(tab);
  return moving;
};

const glide = (tab) => {
  const step = (now) => {
    const dt = Math.min(0.05, Math.max(0, (now - tab.last) / 1000));
    tab.last = now;
    tab.frame = moveTab(tab, dt) ? requestAnimationFrame(step) : 0;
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
  // The layout says whether the box moved: on a zoomed page its place on the screen shifts by a hair with a scroll.
  const same = at?.laid === target.laid;
  tab.target = target;
  if (!same || state.choice.classList.contains("is-still") || reduceMotion.matches) {
    cancelAnimationFrame(tab.frame);
    tab.frame = 0;
    tab.at = { ...target };
    tab.speed = { a0: 0, a1: 0 };
    tab.rise = mistAtRest(target);
    drawTab(tab);
    return;
  }
  Object.assign(at, target, { a0: at.a0, a1: at.a1 });
  const steps = Math.abs(target.a0 + target.a1 - at.a0 - at.a1) / 2 / Math.max(1, target.a1 - target.a0);
  tab.stiffness = (2 * Math.PI) / tabResponse(steps);
  tab.lead = tabLead(steps);
  glide(tab);
};

const choose = (state, index) => {
  if (index === state.chosen) return;
  const leaving = state.points[state.chosen];
  const coming = state.points[index];
  // The words go the way the tab goes: those that leave move on with it, and the next come in behind it.
  const way = index > state.chosen ? 1 : -1;
  leaving.panel.style.setProperty("--slide", way);
  if (getComputedStyle(coming.panel).visibility === "hidden") {
    coming.panel.style.transition = "none";
    coming.panel.style.setProperty("--slide", -way);
    void coming.panel.offsetWidth;
    coming.panel.style.transition = "";
  }
  leaving.button.setAttribute("aria-expanded", "false");
  leaving.panel.classList.remove("is-open");
  state.chosen = index;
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

// Side by side, one point always shows; stacked, the point chosen last opens and the others close.
const arrange = () => {
  for (const state of choices) {
    const stacked = !sideBySide.matches;
    atOnce(state, () => {
      state.choice.classList.toggle("is-stacked", stacked);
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
      if (sideBySide.matches) {
        choose(state, index);
      } else if (point.button.getAttribute("aria-expanded") === "true") {
        closePoint(point);
      } else {
        openPoint(point);
        state.chosen = index;
      }
    });
  });
  // The arrows, Home and End move between the titles; side by side the point follows.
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
    if (sideBySide.matches) choose(state, next);
  });
}
arrange();
sideBySide.addEventListener("change", arrange);
// The shape is drawn from where the box stands among the titles, so it is drawn again when the box changes size
// as well as the whole: words of another language can widen the titles and leave the whole as large as it was.
const layoutWatch = new ResizeObserver((entries) => {
  for (const { target } of entries) {
    const state = choices.find(({ choice }) => choice.contains(target));
    if (sideBySide.matches) atOnce(state, () => place(state));
  }
});
choices.forEach(({ choice, points }) => {
  layoutWatch.observe(choice);
  layoutWatch.observe(points[0].panel);
});

const CARD_RADIUS = 16;

// The outline of a card, h inside its edge. Its end wraps the mark from above and below, open to the side:
// mark.radius counts the room around the mark, and mark.lip is how round the two ends are.
const cardPath = (W, H, mark, h) => {
  const hollow = mark.radius + h;
  const reach = mark.radius + mark.lip;
  // The two ends turn into the hollow against the side of the card, one above the mark and one below it.
  const away = Math.sqrt(Math.max(0, reach ** 2 - (W - mark.lip - mark.x) ** 2));
  const above = { x: W - mark.lip, y: mark.y - away };
  const below = { x: W - mark.lip, y: mark.y + away };
  const touch = (turn) => [
    mark.x + (hollow * (turn.x - mark.x)) / reach,
    mark.y + (hollow * (turn.y - mark.y)) / reach,
  ];
  // A corner with little room between it and an end of the hollow is smaller.
  const upper = Math.min(CARD_RADIUS, Math.max(0, above.y));
  const lower = Math.min(CARD_RADIUS, Math.max(0, H - below.y));
  const parts = [`M${round2(mark.x - hollow)} ${round2(mark.y)}`];
  const to = (x, y) => parts.push(`L${round2(x)} ${round2(y)}`);
  const turn = (radius, x, y, outward) => {
    const size = round2(Math.max(0, radius));
    parts.push(`A${size} ${size} 0 0 ${outward ? 1 : 0} ${round2(x)} ${round2(y)}`);
  };
  turn(hollow, ...touch(below), false);
  turn(mark.lip - h, W - h, below.y, true);
  to(W - h, H - lower);
  turn(lower - h, W - lower, H - h, true);
  to(CARD_RADIUS, H - h);
  turn(CARD_RADIUS - h, h, H - CARD_RADIUS, true);
  to(h, CARD_RADIUS);
  turn(CARD_RADIUS - h, CARD_RADIUS, h, true);
  to(W - upper, h);
  turn(upper - h, W - h, upper, true);
  to(W - h, above.y);
  turn(mark.lip - h, ...touch(above), true);
  turn(hollow, mark.x - hollow, mark.y, false);
  return `${parts.join("")}Z`;
};

// A card has two layers behind its words: its shape, and its line, which the styles light through a mask.
const LINE_ROOM = 2;
const cardLayers = () => {
  const shape = svgPart("svg", { class: "card-shape", "aria-hidden": "true" });
  const line = svgPart("svg", { class: "card-shape card-line", "aria-hidden": "true" });
  const fill = svgPart("path", { class: "fill" }, shape);
  const whole = svgPart("path", { class: "whole" }, line);
  return { shape, line, fill, whole };
};

// Draws the card that takes up `box`, placed from the corner of `origin`; mark.x and mark.y are in the window.
// A card whose top wraps the mark is the same outline on its side, turned back.
const drawCard = ({ shape, line, fill, whole }, box, origin, mark, wrapsAtTheTop = false) => {
  // Each edge goes on a whole pixel of the screen, so the line is as sharp on every card.
  const scale = devicePixelRatio || 1;
  const snap = (v) => Math.round(v * scale) / scale;
  const left = snap(box.left);
  const top = snap(box.top);
  const width = snap(box.right) - left;
  const height = snap(box.bottom) - top;
  const inside = { ...mark, x: mark.x - left, y: mark.y - top };
  Object.assign(shape.style, {
    left: `${left - origin.left}px`,
    top: `${top - origin.top}px`,
    width: `${width}px`,
    height: `${height}px`,
  });
  // A mask cuts at the edge of its layer, so the layer of the line is a little larger than the card.
  Object.assign(line.style, {
    left: `${left - origin.left - LINE_ROOM}px`,
    top: `${top - origin.top - LINE_ROOM}px`,
    width: `${width + 2 * LINE_ROOM}px`,
    height: `${height + 2 * LINE_ROOM}px`,
  });
  line.style.setProperty("--mark-x", `${round2(inside.x + LINE_ROOM)}px`);
  line.style.setProperty("--mark-y", `${round2(inside.y + LINE_ROOM)}px`);
  const [W, H, placed, turn] = wrapsAtTheTop
    ? [height, width, { ...inside, x: height - inside.y, y: inside.x }, ` matrix(0 -1 1 0 0 ${round2(height)})`]
    : [width, height, inside, ""];
  fill.setAttribute("d", cardPath(W, H, placed, 0));
  fill.setAttribute("transform", turn.trim());
  whole.setAttribute("d", cardPath(W, H, placed, 0.5));
  whole.setAttribute("transform", `translate(${LINE_ROOM} ${LINE_ROOM})${turn}`);
};

// A card that grows moves the cards under it, and a window that changes moves them all, so all are drawn again.
const cards = new Map();
const drawCards = () => cards.forEach((draw) => draw());
const cardWatch = new ResizeObserver(drawCards);
addEventListener("resize", drawCards);
const keepDrawn = (card, draw) => {
  cards.set(card, draw);
  draw();
  cardWatch.observe(card);
};

// A question opens by growing to its answer and closes by shrinking back. Find in page still opens one by itself.
for (const question of document.querySelectorAll(".faq details")) {
  const summary = question.querySelector("summary");
  const answer = summary.nextElementSibling;
  const layers = cardLayers();
  summary.append(layers.shape, layers.line);
  keepDrawn(question, () => {
    const row = summary.getBoundingClientRect();
    // The mark is where the styles put it in the first row of the question.
    const placed = getComputedStyle(summary, "::before");
    const size = parseFloat(placed.width);
    drawCard(layers, question.getBoundingClientRect(), row, {
      x: row.right - parseFloat(placed.right) - size / 2,
      y: row.top + parseFloat(placed.top) + size / 2,
      radius: size / 2 + parseFloat(getComputedStyle(question).getPropertyValue("--mark-gap")),
      lip: size / 4,
    });
  });

  summary.addEventListener("click", (event) => {
    if (reduceMotion.matches) return;
    event.preventDefault();
    const opening = !question.open || question.classList.contains("is-closing");
    const from = question.getBoundingClientRect().height;
    heights.get(question)?.cancel();
    answer.getAnimations().forEach((animation) => animation.cancel());
    question.classList.toggle("is-closing", !opening);
    question.open = true;
    const style = getComputedStyle(question);
    const closed = summary.offsetHeight + parseFloat(style.paddingTop) + parseFloat(style.paddingBottom)
      + parseFloat(style.borderTopWidth) + parseFloat(style.borderBottomWidth);
    resize(question, from, opening ? question.offsetHeight : closed, () => {
      question.open = opening;
      question.classList.remove("is-closing");
      answer.getAnimations().forEach((animation) => animation.cancel());
    });
    // The answer rises into place as its card grows, and fades before the card closes over it.
    if (opening) {
      answer.animate({ opacity: [0, 1], transform: ["translateY(8px)", "none"] }, {
        duration: 420,
        delay: 60,
        easing: "cubic-bezier(0.16, 1, 0.3, 1)",
        fill: "backwards",
      });
    } else {
      answer.animate({ opacity: [1, 0] }, { duration: 160, easing: "ease-out", fill: "forwards" });
    }
  });
}
document.querySelector(".faq")?.classList.add("is-drawn");

// A link to a question opens it too, whether pressed on the page or in the address the page was opened with.
const questionAt = (hash) => {
  const target = document.getElementById(hash.slice(1));
  return target?.matches(".faq details") ? target : null;
};
const openQuestion = (question) => {
  if (!question || (question.open && !question.classList.contains("is-closing"))) return;
  question.querySelector("summary").click();
};
// Heard on the page itself, since a change of language writes the links of a paragraph anew.
document.addEventListener("click", (event) => {
  const link = event.target.closest?.('a[href^="#"]');
  if (link) openQuestion(questionAt(link.hash));
});
addEventListener("hashchange", () => openQuestion(questionAt(location.hash)));
const linked = questionAt(location.hash);
if (linked) linked.open = true;

// The notice under the download is a card of the same kind, its mark in the middle of its top.
const notice = document.querySelector(".notice");
if (notice) {
  const layers = cardLayers();
  const sign = notice.querySelector(".notice-mark");
  notice.append(layers.shape, layers.line);
  keepDrawn(notice, () => {
    const box = notice.getBoundingClientRect();
    const seen = sign.getBoundingClientRect();
    drawCard(layers, box, box, {
      x: seen.left + seen.width / 2,
      y: seen.top + seen.height / 2,
      radius: seen.width / 2 + parseFloat(getComputedStyle(notice).getPropertyValue("--mark-gap")),
      lip: seen.width / 4,
    }, true);
  });
  notice.classList.add("is-drawn");
}

// Every button and each header link gives a little under a press and springs back. The heart of Sponsor beats once.
const scaleOf = (element) => new DOMMatrixReadOnly(getComputedStyle(element).transform).a;
for (const control of document.querySelectorAll(".pill, .nav-links a, .copy, .book-turn, .to-top")) {
  const still = () => reduceMotion.matches || control.getAttribute("aria-disabled") === "true";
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
    if (still() || event.button !== 0) return;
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
    if (event.detail !== 0 || still()) return;
    control.animate([
      { transform: "scale(1)" },
      { transform: "scale(0.95)", offset: 0.3 },
      { transform: "scale(1.02)", offset: 0.65 },
      { transform: "scale(1)" },
    ], { duration: 450, easing: "ease-out" });
    beat();
  });
}

for (const picture of document.querySelectorAll(".shot img")) {
  const there = () => picture.classList.add("is-there");
  if (picture.complete && picture.naturalWidth) there();
  else picture.addEventListener("load", there, { once: true });
}

// A screenshot dragged out of the page carries the address of its original.
for (const shot of document.querySelectorAll("a.shot")) {
  shot.addEventListener("dragstart", (event) => {
    event.dataTransfer.setData("text/uri-list", shot.href);
    event.dataTransfer.setData("text/plain", shot.href);
  });
}

// While a pointer stays over the Peel icon, a canvas stands in for it and moves the light on its glass edge.
const GLASS_EDGE = 10;
// Inward from the edge, pixel by pixel: how much darker the edge is than the body, and how much the light covers.
const GLASS_UNLIT = [-15, -11, -3];
const GLASS_LIGHT = [0.72, 0.44, 0.21, 0.09, 0.06, 0.045, 0.03, 0.02, 0.01];
// How strong the light is around the edge, by the degrees from where it comes.
const GLASS_AROUND = [[0, 1], [15, 0.86], [30, 0.63], [45, 0.33], [60, 0.09], [75, 0], [105, 0], [120, 0.03],
  [135, 0.28], [150, 0.47], [165, 0.62], [180, 0.69]];
const along = (values, depth) => {
  const at = Math.floor(depth);
  return (values[at] ?? 0) * (at + 1 - depth) + (values[at + 1] ?? 0) * (depth - at);
};
const sheet = (size) => Object.assign(document.createElement("canvas"), { width: size, height: size });
const glassLayers = (picture) => {
  const size = picture.naturalWidth;
  const drawn = sheet(size).getContext("2d");
  drawn.drawImage(picture, 0, 0, size, size);
  const { data } = drawn.getImageData(0, 0, size, size);
  // How far each pixel of the icon is from its edge, in thirds of a pixel: one pass down the picture and one back up.
  const depth = new Float32Array(size * size);
  for (let i = 0; i < depth.length; i += 1) depth[i] = data[i * 4 + 3] < 128 ? 0 : 3 * (GLASS_EDGE + 3);
  const at = (x, y) => (x < 0 || y < 0 || x >= size || y >= size ? 0 : depth[y * size + x]);
  const nearer = (x, y, toward) => {
    const i = y * size + x;
    if (!depth[i]) return;
    depth[i] = Math.min(depth[i], at(x - toward, y) + 3, at(x, y - toward) + 3, at(x - 1, y - toward) + 4,
      at(x + 1, y - toward) + 4);
  };
  for (let y = 0; y < size; y += 1) for (let x = 0; x < size; x += 1) nearer(x, y, 1);
  for (let y = size - 1; y >= 0; y -= 1) for (let x = size - 1; x >= 0; x -= 1) nearer(x, y, -1);
  const [unlit, light] = [0, 1].map(() => drawn.createImageData(size, size));
  const middle = size / 2;
  for (let y = 0; y < size; y += 1) {
    for (let x = 0; x < size; x += 1) {
      const i = y * size + x;
      const deep = depth[i] / 3 - 1;
      if (!depth[i] || deep >= GLASS_EDGE) continue;
      // The body beside the edge: the pixel just past the reach of the light, toward the middle of the icon.
      const step = (GLASS_EDGE + 2 - deep) / (Math.hypot(middle - x, middle - y) || 1);
      const beside = (Math.round(y + (middle - y) * step) * size + Math.round(x + (middle - x) * step)) * 4;
      for (let channel = 0; channel < 3; channel += 1) {
        unlit.data[i * 4 + channel] = data[beside + channel] + along(GLASS_UNLIT, deep);
        light.data[i * 4 + channel] = 255;
      }
      unlit.data[i * 4 + 3] = 255 * Math.min(1, (GLASS_EDGE - deep) / 2);
      light.data[i * 4 + 3] = 255 * along(GLASS_LIGHT, deep);
    }
  }
  // The outermost pixels lend theirs to the two just outside them, where the picture is only partly there.
  for (let pass = 0; pass < 2; pass += 1) {
    const from = [unlit, light].map((layer) => layer.data.slice());
    for (let y = 0; y < size; y += 1) {
      for (let x = 0; x < size; x += 1) {
        const i = (y * size + x) * 4;
        if (from[0][i + 3]) continue;
        const lender = [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [-1, 1], [1, -1], [-1, -1]]
          .map(([dx, dy]) => (x + dx < 0 || y + dy < 0 || x + dx >= size || y + dy >= size ? -1
            : ((y + dy) * size + x + dx) * 4))
          .find((other) => other >= 0 && from[0][other + 3] === 255 && depth[other / 4] / 3 - 1 < 2);
        if (lender === undefined) continue;
        [unlit, light].forEach((layer, which) => layer.data.set(from[which].subarray(lender, lender + 4), i));
      }
    }
  }
  return [unlit, light].map((layer) => {
    const canvas = sheet(size);
    canvas.getContext("2d").putImageData(layer, 0, 0);
    return canvas;
  });
};
const stayingPointer = matchMedia("(hover: hover) and (pointer: fine)");
// How hard the springs pull: the light toward the pointer and back, and the layers in and out of sight.
const LIGHT_FOLLOWS = 4.5;
const LIGHT_RETURNS = 3;
const LAYERS_COME = 5;
const LAYERS_GO = 3.5;
for (const icon of document.querySelectorAll(".hero-icon")) {
  if (!("createConicGradient" in CanvasRenderingContext2D.prototype)) continue;
  const picture = icon.querySelector("img");
  const canvas = document.createElement("canvas");
  canvas.setAttribute("aria-hidden", "true");
  let layers = null;
  let lit = null;
  let over = false;
  const light = { at: 0, speed: 0, target: 0, pull: LIGHT_RETURNS };
  const shown = { at: 0, speed: 0, target: 0, pull: LAYERS_GO };
  let frame = 0;
  let last = 0;
  const draw = () => {
    const size = canvas.width;
    const pen = canvas.getContext("2d");
    pen.imageSmoothingQuality = "high";
    pen.globalAlpha = 1;
    pen.globalCompositeOperation = "copy";
    pen.drawImage(picture, 0, 0, size, size);
    // Only where the picture has a pixel, so its outline stays as it is.
    pen.globalCompositeOperation = "source-atop";
    pen.globalAlpha = Math.min(1, Math.max(0, shown.at));
    pen.drawImage(layers[0], 0, 0, size, size);
    const beam = lit.getContext("2d");
    const around = beam.createConicGradient(((light.at - 90) * Math.PI) / 180, size / 2, size / 2);
    for (const [degrees, strength] of GLASS_AROUND) {
      around.addColorStop(degrees / 360, `rgba(255, 255, 255, ${strength})`);
      if (degrees && degrees < 180) around.addColorStop(1 - degrees / 360, `rgba(255, 255, 255, ${strength})`);
    }
    around.addColorStop(1, "rgba(255, 255, 255, 1)");
    beam.imageSmoothingQuality = "high";
    beam.globalCompositeOperation = "copy";
    beam.fillStyle = around;
    beam.fillRect(0, 0, size, size);
    beam.globalCompositeOperation = "destination-in";
    beam.drawImage(layers[1], 0, 0, size, size);
    pen.drawImage(lit, 0, 0);
  };
  const run = () => {
    const step = (now) => {
      const dt = Math.min(0.05, Math.max(0, (now - last) / 1000));
      last = now;
      let moving = false;
      for (const [spring, near, slow] of [[light, 0.05, 1], [shown, 0.004, 0.02]]) {
        [spring.at, spring.speed] = springToward(spring.at, spring.speed, spring.target, spring.pull, dt);
        if (Math.abs(spring.at - spring.target) > near || Math.abs(spring.speed) > slow) moving = true;
        else Object.assign(spring, { at: spring.target, speed: 0 });
      }
      // Once the layers are out of sight, the picture itself shows again.
      if (!shown.target && !shown.at) {
        moving = false;
        Object.assign(light, { at: light.target, speed: 0 });
        icon.classList.remove("is-lit");
      }
      draw();
      frame = moving ? requestAnimationFrame(step) : 0;
    };
    if (frame) return;
    last = document.timeline?.currentTime ?? performance.now();
    frame = requestAnimationFrame(step);
  };
  // The light goes the shorter way around.
  const turn = (to, pull) => {
    light.target = light.at + ((((to - light.at) % 360) + 540) % 360) - 180;
    light.pull = pull;
    run();
  };
  const follow = (event) => {
    const box = icon.getBoundingClientRect();
    const right = (event.clientX - box.left) / box.width - 0.5;
    const up = 0.5 - (event.clientY - box.top) / box.height;
    // Near the middle the way to the pointer turns at the least move, so there the light stays where it is.
    if (Math.hypot(right, up) < 0.15) return;
    turn((Math.atan2(right, up) * 180) / Math.PI, LIGHT_FOLLOWS);
  };
  icon.addEventListener("pointerenter", async (event) => {
    if (event.pointerType !== "mouse" || !stayingPointer.matches || reduceMotion.matches) return;
    over = true;
    if (!layers) {
      await picture.decode();
      layers ??= glassLayers(picture);
      icon.append(canvas);
    }
    if (!over) return;
    // The canvas has the pixels of the screen itself, so the icon is as sharp on it as in its picture.
    const size = Math.round(icon.getBoundingClientRect().width * devicePixelRatio);
    if (!lit || canvas.width !== size) {
      canvas.width = canvas.height = size;
      lit = sheet(size);
    }
    Object.assign(shown, { target: 1, pull: LAYERS_COME });
    draw();
    icon.classList.add("is-lit");
    follow(event);
    run();
  });
  icon.addEventListener("pointermove", (event) => {
    if (over && icon.classList.contains("is-lit")) follow(event);
  });
  icon.addEventListener("pointerleave", () => {
    over = false;
    if (!icon.classList.contains("is-lit")) return;
    Object.assign(shown, { target: 0, pull: LAYERS_GO });
    turn(0, LIGHT_RETURNS);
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
// The examples that name the version follow the release, as the header does.
const writtenVersion = shownRelease?.textContent.match(/^\d+\.\d+\.\d+/)?.[0];
let released = writtenVersion;
const nameRelease = (version) => {
  released = version;
  if (!writtenVersion || version === writtenVersion) return;
  for (const example of document.querySelectorAll("[data-version]")) {
    example.textContent = example.textContent.replaceAll(writtenVersion, version);
  }
};
// A change of language writes the examples as the page has them.
document.addEventListener("peel:language", () => nameRelease(released));
// GitHub names only the version: the build is the one the tagged project of the release carries.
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

// Without an answer, Download leads to the page of the latest release, and the header and examples keep their version.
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
    nameRelease(version);
    return buildOf(tag).then((build) => {
      if (build) return showRelease(`${version} (${build})`);
      if (!shownRelease || !shownRelease.textContent.startsWith(`${version} (`)) return showRelease(version);
    });
  })
  .catch(() => {});

// A count is whole under a thousand, then in thousands or millions cut to one decimal, so it never says too much.
const shortCount = (count) => {
  for (const [size, letter] of [[1e6, "M"], [1e3, "k"]]) {
    if (count < size) continue;
    return `${count < 100 * size ? Math.floor(count / (size / 10)) / 10 : Math.floor(count / size)}${letter}`;
  }
  return String(count);
};
// The GitHub button says its stars as the language of the page does: the decimal mark of the count, and the words.
let starred = null;
const nameStars = () => {
  const tag = document.documentElement.lang;
  const mark = new Intl.NumberFormat(tag).formatToParts(1.5).find((part) => part.type === "decimal").value;
  const forms = words().stars;
  for (const count of document.querySelectorAll("[data-stars]")) {
    const shown = count.lastElementChild;
    shown.textContent = (starred === null ? shown.textContent : shortCount(starred)).replace(/[.,]/, mark);
    if (starred === null) continue;
    const said = (forms[new Intl.PluralRules(tag).select(starred)] || forms.other)
      .replace("{stars}", starred.toLocaleString(tag));
    count.closest("a").setAttribute("aria-label", said);
  }
};
document.addEventListener("peel:language", nameStars);
// A workflow of the repository writes the stars in the page with the downloads; this brings the stars up to date.
fetch("https://api.github.com/repos/TuguiDragos/Peel", {
  headers: { Accept: "application/vnd.github+json" },
  priority: "low",
})
  .then((response) => (response.ok ? response.json() : Promise.reject(response.status)))
  .then(({ stargazers_count: stars }) => {
    if (!Number.isSafeInteger(stars) || stars < 0) return;
    starred = stars;
    nameStars();
  })
  .catch(() => {});
