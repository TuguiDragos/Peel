// The light behind the page, drawn with a dither: a gradient the browser draws shows rings in a light this dark.
// images/light.webp, which the sitemap shows, is made with the same arithmetic, so a change here changes it too.
(() => {
  const page = [11, 10, 9];
  const orange = [255, 153, 51];
  const peak = 0.2;
  // The stylesheet holds this box at the top of the window and, on a phone, hangs the canvas a little above it.
  const holder = document.createElement("div");
  holder.className = "backdrop";
  holder.setAttribute("aria-hidden", "true");
  const canvas = document.createElement("canvas");
  holder.append(canvas);
  document.body.prepend(holder);
  let drawnFor = "";

  function draw() {
    const ratio = window.devicePixelRatio || 1;
    const width = canvas.clientWidth;
    const above = -canvas.offsetTop;
    const height = canvas.clientHeight - above;
    const size = `${width} ${height} ${above} ${ratio}`;
    if (!width || height <= 0 || size === drawnFor) return;
    drawnFor = size;
    const w = Math.round(width * ratio);
    const lift = Math.round(above * ratio);
    const h = lift + Math.round(height * ratio);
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
      // Rows count from the top of the window, not of the canvas.
      const row = j - lift;
      const d = ((row + 0.5) / ratio - cy) / ry;
      const along = d * d;
      if (!(along < 1)) continue;
      const tilt = 0.00583715 * row;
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
