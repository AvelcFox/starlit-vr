// Procedural cozy Starlit Fox demo screen so the VR theater feels alive immediately
export class DemoScreen {
  constructor(width = 1280, height = 720) {
    this.canvas = document.createElement("canvas");
    this.canvas.width = width;
    this.canvas.height = height;
    this.ctx = this.canvas.getContext("2d");
    this.stars = Array.from({ length: 90 }, () => ({
      x: Math.random() * width,
      y: Math.random() * height,
      r: 0.7 + Math.random() * 2.1,
      s: 0.25 + Math.random() * 0.9,
      p: Math.random() * Math.PI * 2,
    }));
  }

  update(t) {
    const { ctx, canvas } = this;
    const w = canvas.width;
    const h = canvas.height;

    const grad = ctx.createLinearGradient(0, 0, w, h);
    grad.addColorStop(0, "#0b1024");
    grad.addColorStop(0.5, "#191538");
    grad.addColorStop(1, "#0d2433");
    ctx.fillStyle = grad;
    ctx.fillRect(0, 0, w, h);

    // Soft nebula glow blobs
    const gx1 = w * (0.28 + Math.sin(t * 0.22) * 0.08);
    const gy1 = h * (0.36 + Math.cos(t * 0.18) * 0.06);
    const rg1 = ctx.createRadialGradient(gx1, gy1, 20, gx1, gy1, 360);
    rg1.addColorStop(0, "rgba(155, 114, 255, 0.36)");
    rg1.addColorStop(1, "rgba(155, 114, 255, 0)");
    ctx.fillStyle = rg1;
    ctx.fillRect(0, 0, w, h);

    const gx2 = w * (0.72 + Math.cos(t * 0.17) * 0.09);
    const gy2 = h * (0.64 + Math.sin(t * 0.24) * 0.06);
    const rg2 = ctx.createRadialGradient(gx2, gy2, 20, gx2, gy2, 340);
    rg2.addColorStop(0, "rgba(57, 229, 209, 0.28)");
    rg2.addColorStop(1, "rgba(57, 229, 209, 0)");
    ctx.fillStyle = rg2;
    ctx.fillRect(0, 0, w, h);

    // Twinkling stars
    for (const s of this.stars) {
      const alpha = 0.25 + 0.65 * (0.5 + 0.5 * Math.sin(t * s.s * 2.2 + s.p));
      ctx.fillStyle = `rgba(235, 244, 255, ${alpha.toFixed(3)})`;
      ctx.beginPath();
      ctx.arc(s.x, s.y, s.r, 0, Math.PI * 2);
      ctx.fill();
    }

    // Gentle aurora waves along bottom
    for (let layer = 0; layer < 3; layer++) {
      ctx.beginPath();
      ctx.moveTo(0, h);
      for (let x = 0; x <= w; x += 24) {
        const y =
          h * (0.72 + layer * 0.055) +
          Math.sin(x * 0.0055 + t * (0.65 + layer * 0.18) + layer) * 26 +
          Math.cos(x * 0.011 - t * 0.4) * 14;
        ctx.lineTo(x, y);
      }
      ctx.lineTo(w, h);
      ctx.closePath();
      const colors = [
        "rgba(155, 114, 255, 0.18)",
        "rgba(57, 229, 209, 0.16)",
        "rgba(255, 174, 102, 0.12)",
      ];
      ctx.fillStyle = colors[layer];
      ctx.fill();
    }

    // Center title & live clock
    const now = new Date();
    const hh = String(now.getHours()).padStart(2, "0");
    const mm = String(now.getMinutes()).padStart(2, "0");

    ctx.textAlign = "center";
    ctx.fillStyle = "rgba(255, 255, 255, 0.94)";
    ctx.font = "700 96px -apple-system, BlinkMacSystemFont, 'SF Pro Display', sans-serif";
    ctx.fillText(`${hh}:${mm}`, w / 2, h * 0.42);

    ctx.fillStyle = "rgba(218, 226, 255, 0.88)";
    ctx.font = "600 34px -apple-system, BlinkMacSystemFont, 'SF Pro Display', sans-serif";
    ctx.fillText("StarlitVR Cozy Lounge", w / 2, h * 0.52);

    ctx.fillStyle = "rgba(152, 162, 192, 0.85)";
    ctx.font = "500 22px -apple-system, BlinkMacSystemFont, 'SF Pro Display', sans-serif";
    ctx.fillText("Открой меню ⚙ → PC Stream / Видео с iPhone / Trinus VR", w / 2, h * 0.6);

    // Subtle equalizer bars
    const barCount = 26;
    const totalW = 460;
    const step = totalW / barCount;
    for (let i = 0; i < barCount; i++) {
      const amp = 0.25 + 0.75 * Math.abs(Math.sin(t * 2.1 + i * 0.42) * Math.cos(t * 0.9 - i * 0.18));
      const bh = 8 + amp * 36;
      const bx = w / 2 - totalW / 2 + i * step;
      const by = h * 0.72 - bh / 2;
      ctx.fillStyle = i % 2 === 0 ? "rgba(57, 229, 209, 0.65)" : "rgba(155, 114, 255, 0.65)";
      ctx.fillRect(bx, by, step * 0.56, bh);
    }
  }
}
