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
  const tab = { svg, fill, edge, at: null, target: null, speed: null, stiffness: 0, lead: 1, frame: 0, last: 0 };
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
const SNAP = 16;
const round2 = (v) => Math.round(v * 100) / 100;

// The outline of the box and its tab as one shape, h inside the edge: 0 for the fill, half a point for its line.
// The tab comes out of the left side: p runs from the tab into the box, q along that side. Where an edge of the
// tab meets the box, a hollow rounds the meeting against the side.
const tabPath = (at, h) => {
  const R = BOX_RADIUS;
  const r = TAB_RADIUS;
  const c = HOLLOW_RADIUS;
  const { x0: P0, x1: P1, y0: Q0, y1: Q1, b: B, a0, a1 } = at;
  // The hollow where the edge of the tab at q = edge meets the side, and the corner of the box past it, at its
  // end at q = end: above the edge when toward is -1, below it when 1. With no room left for both, the two
  // shrink together, so they go on meeting on the side until the edge is level with the end.
  const meeting = (edge, end, toward) => {
    const share = Math.min(1, Math.max(0, toward * (end - edge)) / (R + c));
    const [round, dip] = [(R - h) * share, (c + h) * share];
    const [side, level, far] = [P0 + h, edge - toward * h, end - toward * h];
    return {
      round, dip, from: [side - dip, level], reach: [side, level + toward * dip], leave: [side, far - toward * round],
      end: [side + round, far],
    };
  };
  const parts = [];
  const point = (p, q) => [p, q].map(round2).join(" ");
  const to = (p, q) => parts.push(`${parts.length ? "L" : "M"}${point(p, q)}`);
  const turn = (radius, [p, q], outward) => {
    parts.push(`A${round2(radius)} ${round2(radius)} 0 0 ${outward ? 1 : 0} ${point(p, q)}`);
  };
  const low = meeting(a1, Q1, 1);
  const high = meeting(a0, Q0, -1);
  to(P1 - R, Q0 + h);
  turn(R - h, [P1 - h, Q0 + R], true);
  to(P1 - h, Q1 - R);
  turn(R - h, [P1 - R, Q1 - h], true);
  to(...low.end);
  turn(low.round, low.leave, true);
  to(...low.reach);
  turn(low.dip, low.from, false);
  to(B + r, a1 - h);
  turn(r - h, [B + h, a1 - r], true);
  to(B + h, a0 + r);
  turn(r - h, [B + r, a0 + h], true);
  to(...high.from);
  turn(high.dip, high.reach, false);
  to(...high.leave);
  turn(high.round, high.end, true);
  return `${parts.join("")}Z`;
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
  return { ...box, a0: top, a1: bottom, b: snapX(laid[4]), laid: laid.join(" ") };
};

const drawTab = (tab) => {
  const { at } = tab;
  const low = at.y0;
  const high = at.y1;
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
      [at[key], speed[key]] = springToward(at[key], speed[key], target[key], omega[key], dt);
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
  // The layout says whether the box moved: on a zoomed page its place on the screen shifts by a hair with a scroll.
  const same = at?.laid === target.laid;
  tab.target = target;
  if (!same || state.choice.classList.contains("is-still") || reduceMotion.matches) {
    cancelAnimationFrame(tab.frame);
    tab.frame = 0;
    tab.at = { ...target };
    tab.speed = { a0: 0, a1: 0 };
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
  const make = (name, attributes) => {
    const element = document.createElementNS(svgNS, name);
    for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, value);
    return element;
  };
  const shape = make("svg", { class: "card-shape", "aria-hidden": "true" });
  const line = make("svg", { class: "card-shape card-line", "aria-hidden": "true" });
  const fill = make("path", { class: "fill" });
  const whole = make("path", { class: "whole" });
  shape.append(fill);
  line.append(whole);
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
