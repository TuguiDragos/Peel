// Peel's face, moved as in the app's PeelFace.swift. It smiles once on "peel:cheer". Its motion is adapted from
// blobatar (blobatar.dev), Copyright (c) 2026 Alain, under the MIT License in Peel/Licenses/blobatar-LICENSE.txt.
(() => {
  const face = document.querySelector(".face");
  if (!face) return;
  const head = face.querySelector(".face-head");
  const eyes = Array.from(face.querySelectorAll(".face-eye"));

  // In the face's square of 100 units, y running down.
  const RADIUS = 0.4853;
  const CENTER = { x: 41, y: 59 };
  const GAP = 10.5;
  const EYE = { x: 5, y: 11 };
  const TURN = { x: 8.4, y: 7 };
  const LEAN = 8;
  const DOWN = 10;
  const PEEL_CLEARANCE = 14.5;
  const SETTLE = 60;

  const reach = RADIUS * 100;
  const away = 2 * 0.8 * reach;
  const middle = { x: 50, y: 50 };
  const fold = { x: 50 + away * Math.SQRT1_2, y: 50 - away * Math.SQRT1_2 };
  const rim = 1.1212 * reach;

  const crossings = (point, way, circle, radius) => {
    const ox = point.x - circle.x;
    const oy = point.y - circle.y;
    const along = ox * way.x + oy * way.y;
    const square = along * along - (ox * ox + oy * oy - radius * radius);
    if (square < 0) return null;
    return { near: -along - Math.sqrt(square), far: -along + Math.sqrt(square) };
  };

  // How far the eyes go toward `aim`: as far as looking down takes them, and never near the cut.
  const lookingDown = Math.hypot(CENTER.x - middle.x, CENTER.y + DOWN - middle.y);
  const rightEye = { x: CENTER.x + GAP, y: CENTER.y };
  const reachToward = (aim) => {
    const length = Math.hypot(aim[0], aim[1]);
    if (!(length > 0)) return 0;
    const way = { x: aim[0] / length, y: aim[1] / length };
    const even = crossings(CENTER, way, middle, lookingDown)?.far ?? DOWN;
    const cut = crossings(rightEye, way, fold, rim + PEEL_CLEARANCE)?.near ?? -1;
    return cut > 0 ? Math.min(even, cut) : even;
  };

  const bezier = (x1, y1, x2, y2) => {
    const cx = 3 * x1;
    const bx = 3 * (x2 - x1) - cx;
    const ax = 1 - cx - bx;
    const cy = 3 * y1;
    const by = 3 * (y2 - y1) - cy;
    const ay = 1 - cy - by;
    return (x) => {
      let t = x;
      for (let i = 0; i < 8; i += 1) {
        const error = ((ax * t + bx) * t + cx) * t - x;
        if (Math.abs(error) < 1e-5) break;
        const slope = (3 * ax * t + 2 * bx) * t + cx;
        if (Math.abs(slope) < 1e-6) break;
        t -= error / slope;
      }
      return ((ay * t + by) * t + cy) * t;
    };
  };
  const easeIn = bezier(0.42, 0, 1, 1);
  const easeOut = bezier(0, 0, 0.58, 1);
  const easeInOut = bezier(0.42, 0, 0.58, 1);
  const morph = bezier(0.45, 0.05, 0.5, 1);
  const rising = bezier(0.23, 1, 0.32, 1);

  // The idle glances: a point in the cycle, then where the eyes look, and how they change shape there.
  const FIXATIONS = [
    [0, 0, 0], [0.15, 0, 0],
    [0.165, -0.8, -0.9], [0.31, -0.8, -0.9],
    [0.325, 1, 0.1], [0.47, 1, 0.1],
    [0.485, -0.15, 0.85], [0.63, -0.15, 0.85],
    [0.645, 0.75, -0.8], [0.79, 0.75, -0.8],
    [0.805, -1, -0.15], [0.985, -1, -0.15],
    [1, 0, 0],
  ];
  const SHAPES = [
    [0, 0, 0, 0, 0], [0.15, 0, 0, 0, 0],
    [0.165, -0.0176, 0.008, -0.027, 0.648], [0.31, -0.0176, 0.008, -0.027, 0.648],
    [0.325, -0.022, -0.01, -0.003, 0.09], [0.47, -0.022, -0.01, -0.003, 0.09],
    [0.485, -0.0033, 0.0015, -0.0255, -0.115], [0.63, -0.0033, 0.0015, -0.0255, -0.115],
    [0.645, -0.0165, -0.0075, -0.024, -0.54], [0.79, -0.0165, -0.0075, -0.024, -0.54],
    [0.805, -0.022, 0.01, -0.0045, 0.135], [0.985, -0.022, 0.01, -0.0045, 0.135],
    [1, 0, 0, 0, 0],
  ];
  const cycle = (time, period) => time / period - Math.floor(time / period);
  const alternate = (time, period) => {
    const pass = Math.floor(time / period);
    const part = time / period - pass;
    return pass % 2 === 0 ? part : 1 - part;
  };
  const stop = (position, table, column) => {
    for (let index = table.length - 1; index >= 0; index -= 1) {
      if (position < table[index][0]) continue;
      if (index + 1 >= table.length) return table[index][column];
      const span = table[index + 1][0] - table[index][0];
      if (span <= 0) return table[index][column];
      return table[index][column] + (table[index + 1][column] - table[index][column])
        * ((position - table[index][0]) / span);
    }
    return table[0][column];
  };

  const idle = (milliseconds, amplitude) => {
    const now = { breathe: [1, 1], bob: 0, glance: [0, 0], across: 0, leading: 0, down: 0, tilt: 0, blink: 1 };
    if (amplitude <= 0) return now;
    const breath = easeInOut(alternate(milliseconds, 2800));
    now.breathe = [1 + 0.022 * amplitude * breath, 1 - 0.018 * amplitude * breath];
    now.bob = -1.1 * amplitude * easeInOut(alternate(milliseconds, 3400));
    const glancing = cycle(milliseconds, 6100);
    now.glance = [stop(glancing, FIXATIONS, 1) * 1.6 * amplitude, stop(glancing, FIXATIONS, 2) * 1.2 * amplitude];
    now.across = stop(glancing, SHAPES, 1) * 1.6 * amplitude;
    now.leading = stop(glancing, SHAPES, 2) * 1.6 * amplitude;
    now.down = stop(glancing, SHAPES, 3) * 1.2 * amplitude;
    now.tilt = stop(glancing, SHAPES, 4) * 1.6 * 1.2 * amplitude;
    const blinking = cycle(milliseconds, 5200);
    if (blinking >= 0.986) now.blink = 1 - 0.92 * amplitude * (1 - easeOut((blinking - 0.986) / 0.014));
    else if (blinking >= 0.972) now.blink = 1 - 0.92 * amplitude * easeIn((blinking - 0.972) / 0.014);
    return now;
  };

  // Where the face looks with nothing to follow, as the app's LookAround.
  const at = (x, y, seconds) => ({ aim: [x, y], hold: 1, seconds });
  const resting = (seconds) => ({ aim: [0, 0], hold: 0, seconds });
  const PLACES = [
    resting(1.6), at(-0.8, -0.6, 1.8), at(0.99, 0.1, 2.2), at(-0.65, 0.75, 1.6), resting(2),
    at(0.1, -0.99, 2), at(0.55, -0.45, 1.4), at(-0.99, -0.05, 2.4), at(0.7, 0.7, 1.6), at(-0.1, 0.6, 1.4),
  ];
  const travel = (from, to) => 0.8 + 0.4 * Math.hypot(to.aim[0] - from.aim[0], to.aim[1] - from.aim[1]);
  const ROUND = PLACES.reduce((total, place, index) => {
    return total + place.seconds + travel(place, PLACES[(index + 1) % PLACES.length]);
  }, 0);
  const blend = (from, to, progress) => {
    const eased = (1 - Math.cos(Math.PI * progress)) / 2;
    return {
      aim: [from.aim[0] + (to.aim[0] - from.aim[0]) * eased, from.aim[1] + (to.aim[1] - from.aim[1]) * eased],
      hold: from.hold + (to.hold - from.hold) * progress,
    };
  };
  const lookAround = (start, elapsed) => {
    let time = elapsed - 1;
    if (time <= 0) return start;
    const arriving = travel(start, PLACES[0]);
    if (time < arriving) return blend(start, PLACES[0], time / arriving);
    time = (time - arriving) % ROUND;
    for (let index = 0; index < PLACES.length; index += 1) {
      const place = PLACES[index];
      const next = PLACES[(index + 1) % PLACES.length];
      if (time < place.seconds) return place;
      time -= place.seconds;
      const turn = travel(place, next);
      if (time < turn) return blend(place, next, time / turn);
      time -= turn;
    }
    return PLACES[0];
  };

  const SMILE_RISE = 0.3;
  const SMILE_HOLD = 0.32;
  const SMILE_FALL = 0.4;

  const RESTING = () => ({ aim: [0, 0], hold: 0, smile: 0, lift: 0 });
  const follow = {
    look: RESTING(), smiling: 0, lifting: 0, holding: 0, cheering: null, around: null, last: null, frame: 1 / 60,
  };
  const toward = (value, target, amount) => {
    return value < target ? Math.min(target, value + amount) : Math.max(target, value - amount);
  };
  const smoothstep = (t) => t * t * (3 - 2 * t);

  const step = (seen, time) => {
    // Steps of at most two frames, so a face held up by the page goes on from where it was instead of jumping.
    const elapsed = follow.last === null ? 0 : time - follow.last;
    follow.last = time;
    if (elapsed > 0 && elapsed < 0.1) follow.frame += (elapsed - follow.frame) / 10;
    const moment = Math.max(0, Math.min(elapsed, 2 * follow.frame));
    const look = follow.look;
    if (seen === "unknown") return look;
    const pointer = seen === "away" ? null : seen;

    let target;
    let held;
    if (pointer) {
      follow.around = null;
      const x = pointer.x - CENTER.x;
      const y = pointer.y - CENTER.y;
      const distance = Math.hypot(x, y);
      const near = smoothstep(Math.min(1, distance / (reach * 0.55)));
      target = distance > 0 ? [x / distance * near, y / distance * near] : [0, 0];
      held = 1;
    } else {
      follow.around ??= { start: { aim: look.aim.slice(), hold: follow.holding }, elapsed: 0 };
      follow.around.elapsed += moment;
      const place = lookAround(follow.around.start, follow.around.elapsed);
      target = place.aim;
      held = place.hold;
    }

    const pursuit = moment > 0 ? 1 - Math.exp(-moment * 1000 / SETTLE) : 1;
    const rate = Math.hypot(target[0] - look.aim[0], target[1] - look.aim[1]) > 1.6 ? 1 : pursuit;
    look.aim = [look.aim[0] + (target[0] - look.aim[0]) * rate, look.aim[1] + (target[1] - look.aim[1]) * rate];

    const onFace = pointer ? Math.hypot(pointer.x - 50, pointer.y - 50) <= reach : false;
    if (follow.cheering !== null) {
      follow.cheering += moment;
      if (follow.cheering >= SMILE_RISE + SMILE_HOLD + SMILE_FALL) follow.cheering = null;
    }
    const happy = onFace || (follow.cheering !== null && follow.cheering < SMILE_RISE + SMILE_HOLD);
    follow.holding = toward(follow.holding, held, moment / 0.25);
    follow.smiling = toward(follow.smiling, happy ? 1 : 0, moment / (happy ? SMILE_RISE : SMILE_FALL));
    follow.lifting = toward(follow.lifting, happy ? 1 : 0, moment / (happy ? 0.22 : 0.16));

    look.hold = easeInOut(follow.holding);
    look.smile = happy ? morph(follow.smiling) : easeInOut(follow.smiling);
    look.lift = rising(follow.lifting);
    return look;
  };

  // Transforms as SVG's matrix(a b c d e f); then(first, next) applies next after first.
  const scale = (x, y = x) => [x, 0, 0, y, 0, 0];
  const rotate = (degrees) => {
    const angle = degrees * Math.PI / 180;
    return [Math.cos(angle), Math.sin(angle), -Math.sin(angle), Math.cos(angle), 0, 0];
  };
  const shift = (x, y) => [1, 0, 0, 1, x, y];
  const then = (first, next) => [
    next[0] * first[0] + next[2] * first[1], next[1] * first[0] + next[3] * first[1],
    next[0] * first[2] + next[2] * first[3], next[1] * first[2] + next[3] * first[3],
    next[0] * first[4] + next[2] * first[5] + next[4], next[1] * first[4] + next[3] * first[5] + next[5],
  ];
  const chain = (...transforms) => transforms.reduce(then);

  const posed = (now, look) => {
    const rise = now.bob - 1.5 * look.lift;
    const placedHead = chain(
      shift(-50, -50),
      scale(now.breathe[0], now.breathe[1]),
      rotate(look.aim[0] * look.hold * LEAN),
      scale(1 + 0.04 * look.lift),
      shift(50 + look.aim[0] * look.hold * TURN.x, 50 + look.aim[1] * look.hold * TURN.y + rise),
    );
    const far = reachToward(look.aim);
    const glance = [
      now.glance[0] * (1 - look.hold) + look.aim[0] * far * look.hold,
      now.glance[1] * (1 - look.hold) + look.aim[1] * far * look.hold,
    ];
    const across = now.across - 0.07 * Math.abs(look.aim[0]) * look.hold;
    const down = now.down - 0.046 * Math.abs(look.aim[1]) * look.hold;
    const tilt = now.tilt + 4.1 * look.aim[0] * look.aim[1] * look.hold;
    const smile = look.smile;
    const placedEyes = [-1, 1].map((side) => {
      const right = side > 0 ? 1 : 0;
      return chain(
        scale(1, now.blink),
        scale(1 + across + now.leading * side, 1 + down),
        rotate(tilt * side),
        scale(1 + smile * (0.72 + right * 0.08), 1 - smile * (0.7 - right * 0.05)),
        rotate(smile * (8 - 16 * right) * side),
        shift(CENTER.x + side * GAP + glance[0] + smile * 1.5 * side, CENTER.y + glance[1] - smile * 1.5),
      );
    });
    return { head: placedHead, eyes: placedEyes };
  };

  const corners = (pose) => {
    const points = [];
    const add = (matrix, x, y) => points.push(
      matrix[0] * x + matrix[2] * y + matrix[4],
      matrix[1] * x + matrix[3] * y + matrix[5],
    );
    for (const [x, y] of [[0, 0], [100, 0], [100, 100], [0, 100]]) add(pose.head, x, y);
    for (const eye of pose.eyes) {
      const placed = then(eye, pose.head);
      for (const [x, y] of [[-EYE.x, -EYE.y], [EYE.x, -EYE.y], [EYE.x, EYE.y], [-EYE.x, EYE.y]]) add(placed, x, y);
    }
    return points;
  };

  let box = null;
  let sent = null;
  const matrix = (values) => `matrix(${values.map((value) => +value.toFixed(4)).join(" ")})`;
  // A frame is drawn only once a corner has moved a tenth of a device pixel: breathing moves far less a frame.
  const draw = (now, look) => {
    const pose = posed(now, look);
    const points = corners(pose);
    box ??= face.getBoundingClientRect();
    const least = 10 / ((box.width || 40) * (window.devicePixelRatio || 1));
    if (sent && points.every((value, index) => {
      return index % 2 === 1 || Math.hypot(value - sent[index], points[index + 1] - sent[index + 1]) < least;
    })) return;
    sent = points;
    head.setAttribute("transform", matrix(pose.head));
    eyes.forEach((eye, index) => eye.setAttribute("transform", matrix(pose.eyes[index])));
  };

  let pointer = matchMedia("(hover: hover)").matches ? "unknown" : "away";
  const seen = () => {
    if (typeof pointer === "string") return pointer;
    box ??= face.getBoundingClientRect();
    if (!box.width) return "unknown";
    return { x: (pointer.x - box.left) / box.width * 100, y: (pointer.y - box.top) / box.height * 100 };
  };

  // 30 frames a second at rest, and the display's rate while the pointer moves, half a second after, and in a smile.
  const still = matchMedia("(prefers-reduced-motion: reduce)");
  const active = () => !still.matches && document.visibilityState === "visible";
  let request = 0;
  let timer = 0;
  let movedAt = -Infinity;
  let lastSeen = null;
  const tick = (now) => {
    request = 0;
    const time = now / 1000;
    const where = seen();
    if (typeof where === "object") {
      if (lastSeen && Math.hypot(where.x - lastSeen.x, where.y - lastSeen.y) > 0.5) movedAt = time;
      lastSeen = where;
    } else {
      lastSeen = null;
    }
    draw(idle(now, 1), step(where, time));
    if (!active()) return;
    if (time - movedAt < 0.5 || follow.cheering !== null) {
      request = requestAnimationFrame(tick);
    } else {
      // Wakes 4 ms early, so the next frame is the one a 30th of a second on at 60 and at 120 Hz.
      timer = setTimeout(() => {
        timer = 0;
        request = requestAnimationFrame(tick);
      }, Math.max(0, 1000 / 30 - 4 - (performance.now() - now)));
    }
  };
  const wake = () => {
    if (request || !active()) return;
    clearTimeout(timer);
    timer = 0;
    request = requestAnimationFrame(tick);
  };
  const refresh = () => {
    cancelAnimationFrame(request);
    clearTimeout(timer);
    request = 0;
    timer = 0;
    if (still.matches) {
      Object.assign(follow, { look: RESTING(), smiling: 0, lifting: 0, holding: 0, cheering: null, around: null });
      sent = null;
      draw(idle(0, 0), follow.look);
    } else {
      wake();
    }
  };

  let lifted = 0;
  const point = (x, y) => {
    clearTimeout(lifted);
    pointer = { x, y };
    wake();
  };
  const leave = () => {
    clearTimeout(lifted);
    pointer = "away";
    wake();
  };
  addEventListener("pointermove", (event) => {
    if (event.pointerType !== "touch") point(event.clientX, event.clientY);
  }, { passive: true });
  addEventListener("pointerdown", (event) => {
    if (event.pointerType !== "touch") point(event.clientX, event.clientY);
  }, { passive: true });
  addEventListener("wheel", (event) => point(event.clientX, event.clientY), { passive: true });
  document.addEventListener("mouseout", (event) => {
    if (!event.relatedTarget) leave();
  });
  // Touch events, since pointer events stop once the page scrolls under the finger. A finger that lifts leaves the
  // face looking where it was for two seconds more, as at a pointer left resting there.
  const touched = (event) => {
    const touch = event.touches[0];
    if (touch) {
      point(touch.clientX, touch.clientY);
    } else {
      clearTimeout(lifted);
      lifted = setTimeout(leave, 2000);
    }
  };
  for (const name of ["touchstart", "touchmove", "touchend", "touchcancel"]) {
    addEventListener(name, touched, { passive: true });
  }

  const measureAgain = () => {
    box = null;
  };
  addEventListener("resize", measureAgain, { passive: true });
  addEventListener("scroll", measureAgain, { passive: true });
  new ResizeObserver(measureAgain).observe(face);

  document.addEventListener("peel:cheer", () => {
    if (still.matches) return;
    follow.cheering = 0;
    wake();
  });

  document.addEventListener("visibilitychange", refresh);
  still.addEventListener("change", refresh);
  refresh();
})();
