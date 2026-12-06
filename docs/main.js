document.querySelectorAll("[data-copy]").forEach((button) => {
  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(button.dataset.copy);
      button.textContent = "Copied";
      button.classList.add("done");
    } catch {
      button.textContent = "Press ⌘C";
      const range = document.createRange();
      range.selectNodeContents(button.previousElementSibling);
      getSelection().removeAllRanges();
      getSelection().addRange(range);
    }
    setTimeout(() => {
      button.textContent = "Copy";
      button.classList.remove("done");
    }, 2000);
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

// The themes as a book of pages, as the Themes tab in Peel shows them. It comes to rest on a page as a spring does.
const book = document.querySelector(".book");
if (book) {
  const stage = book.querySelector(".book-stage");
  const pages = [...stage.querySelectorAll(".book-page")];
  const title = book.querySelector(".theme-name");
  const status = book.querySelector('[role="status"]');
  const [previous, next] = book.querySelectorAll(".book-turn");
  const calm = matchMedia("(prefers-reduced-motion: reduce)");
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
    motion = calm.matches ? still(target) : heading(motion, target, time);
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
    const spring = thrown(at, calm.matches ? 0 : speedOf(tracking, time), now());
    motion = calm.matches ? still(spring.target) : spring;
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

// The lists of points: the titles beside the point chosen. Each title is a button in a heading, as in an accordion,
// so on a narrow screen the points open under their titles instead.
const reduceMotion = matchMedia("(prefers-reduced-motion: reduce)");
const sideBySide = matchMedia("(min-width: 1000px)");
const heights = new WeakMap();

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
  const mark = document.createElement("span");
  mark.className = "choice-mark";
  choice.append(mark);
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
    item.append(heading, panel);
    choice.append(item);
    return { button, panel };
  });
  choice.style.setProperty("--points", points.length);
  list.replaceWith(choice);
  return { choice, mark, points, chosen: 0 };
});

// What the page changes on its own, or as the layout moves, never animates.
const atOnce = (state, change) => {
  state.choice.classList.add("is-still");
  change();
  void state.choice.offsetWidth;
  state.choice.classList.remove("is-still");
};

// The highlight goes under the title chosen.
const place = (state) => {
  const { button } = state.points[state.chosen];
  state.mark.style.setProperty("--mark-top", `${button.offsetTop}px`);
  state.mark.style.setProperty("--mark-width", `${button.offsetWidth}px`);
  state.mark.style.setProperty("--mark-height", `${button.offsetHeight}px`);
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
    const buttons = state.points.map(({ button }) => button);
    const at = buttons.indexOf(document.activeElement);
    const step = { ArrowDown: 1, ArrowUp: -1 }[event.key];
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
const layoutWatch = new ResizeObserver((entries) => {
  if (!sideBySide.matches) return;
  for (const { target } of entries) {
    const state = choices.find(({ choice }) => choice === target);
    atOnce(state, () => place(state));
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

// The release GitHub calls the latest, the one the Download link's own address leads to. Without an answer,
// Download keeps pointing at that release's page.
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
    const version = String(release.tag_name || "").replace(/^v/, "");
    if (/^\d+(\.\d+)*$/.test(version)) {
      document.querySelectorAll("[data-version]").forEach((element) => {
        element.textContent = `Version ${version} · `;
      });
    }
  })
  .catch(() => {});

// The light behind the page, drawn with a dither: a browser's own gradient shows rings in a light this dark.
(() => {
  const page = [11, 10, 9];
  const orange = [255, 153, 51];
  const peak = 0.2;
  const canvas = document.createElement("canvas");
  canvas.className = "backdrop";
  canvas.setAttribute("aria-hidden", "true");
  document.body.prepend(canvas);
  let drawnFor = "";

  function draw() {
    const ratio = window.devicePixelRatio || 1;
    const width = canvas.clientWidth;
    const height = canvas.clientHeight;
    const size = `${width} ${height} ${ratio}`;
    if (!width || !height || size === drawnFor) return;
    drawnFor = size;
    const w = Math.round(width * ratio);
    const h = Math.round(height * ratio);
    canvas.width = w;
    canvas.height = h;
    const rx = Math.min(width * 0.75, 900);
    const ry = height * 0.75;
    const cx = width / 2;
    const cy = height * -0.08;
    const context = canvas.getContext("2d", { alpha: false });
    const image = context.createImageData(w, h);
    const data = image.data;
    // The whole picture starts as the page, and only the pixels inside the light are worked out.
    data.set([page[0], page[1], page[2], 255]);
    for (let filled = 4; filled < data.length; filled *= 2) {
      data.copyWithin(filled, 0, Math.min(filled, data.length - filled));
    }
    const across = new Float32Array(w);
    const turn = new Float64Array(w);
    let first = w;
    let last = -1;
    for (let i = 0; i < w; i += 1) {
      const d = ((i + 0.5) / ratio - cx) / rx;
      across[i] = d * d;
      turn[i] = 0.06711056 * i;
      if (across[i] < 1) {
        first = Math.min(first, i);
        last = i;
      }
    }
    const red = orange[0] - page[0];
    const green = orange[1] - page[1];
    const blue = orange[2] - page[2];
    for (let j = 0; j < h; j += 1) {
      const d = ((j + 0.5) / ratio - cy) / ry;
      const along = d * d;
      if (!(along < 1)) continue;
      const tilt = 0.00583715 * j;
      let k = (j * w + first) * 4;
      for (let i = first; i <= last; i += 1, k += 4) {
        const t = across[i] + along;
        if (t < 1) {
          const a = peak * (1 - t) * (1 - t);
          // Interleaved gradient noise, within half a step either way.
          let n = turn[i] + tilt;
          n = 52.9829189 * (n - Math.floor(n));
          n = n - Math.floor(n) - 0.5;
          data[k] = (page[0] + a * red + n + 0.5) | 0;
          data[k + 1] = (page[1] + a * green + n + 0.5) | 0;
          data[k + 2] = (page[2] + a * blue + n + 0.5) | 0;
        }
      }
    }
    context.putImageData(image, 0, 0);
    document.documentElement.classList.add("drawn");
  }

  // Redrawn at the next frame, or after a moment where no frame comes, as in a hidden tab.
  let frame = 0;
  let timer = 0;
  const drawSoon = () => {
    cancelAnimationFrame(frame);
    clearTimeout(timer);
    const run = () => {
      cancelAnimationFrame(frame);
      clearTimeout(timer);
      draw();
    };
    frame = requestAnimationFrame(run);
    timer = setTimeout(run, 100);
  };
  draw();
  new ResizeObserver(drawSoon).observe(canvas);
  const watchRatio = () => matchMedia(`(resolution: ${window.devicePixelRatio}dppx)`)
    .addEventListener("change", () => { drawSoon(); watchRatio(); }, { once: true });
  watchRatio();
})();
