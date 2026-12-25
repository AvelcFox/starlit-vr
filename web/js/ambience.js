// Procedural Web Audio cozy ambience synthesizer (zero external audio files needed)
export class CozyAmbience {
  constructor() {
    this.ctx = null;
    this.started = false;
    this.nodes = {};
    this.gains = {};
    this.levels = {
      fire: 0.25,
      rain: 0.0,
      space: 0.15,
    };
    this._crackleTimer = null;
  }

  _ensureContext() {
    if (this.ctx) {
      if (this.ctx.state === "suspended") this.ctx.resume().catch(() => {});
      return;
    }
    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    if (!AudioCtx) return;
    this.ctx = new AudioCtx();
    this._buildFire();
    this._buildRain();
    this._buildSpace();
    this.started = true;
    this.applyLevels();
  }

  _createNoiseBuffer(seconds = 3, type = "pink") {
    const sampleRate = this.ctx.sampleRate;
    const length = sampleRate * seconds;
    const buffer = this.ctx.createBuffer(1, length, sampleRate);
    const data = buffer.getChannelData(0);
    let b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0;
    for (let i = 0; i < length; i++) {
      const white = Math.random() * 2 - 1;
      if (type === "pink") {
        b0 = 0.99886 * b0 + white * 0.0555179;
        b1 = 0.99332 * b1 + white * 0.0750759;
        b2 = 0.96900 * b2 + white * 0.1538520;
        b3 = 0.86650 * b3 + white * 0.3104856;
        b4 = 0.55000 * b4 + white * 0.5329522;
        b5 = -0.7616 * b5 - white * 0.0168980;
        data[i] = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.08;
        b6 = white * 0.115926;
      } else {
        data[i] = white * 0.35;
      }
    }
    return buffer;
  }

  _buildFire() {
    const gain = this.ctx.createGain();
    gain.gain.value = 0;
    gain.connect(this.ctx.destination);
    this.gains.fire = gain;

    const noise = this.ctx.createBufferSource();
    noise.buffer = this._createNoiseBuffer(4, "pink");
    noise.loop = true;

    const lowpass = this.ctx.createBiquadFilter();
    lowpass.type = "lowpass";
    lowpass.frequency.value = 180;

    const rumbleGain = this.ctx.createGain();
    rumbleGain.gain.value = 0.65;

    noise.connect(lowpass);
    lowpass.connect(rumbleGain);
    rumbleGain.connect(gain);
    noise.start();

    this._crackleTimer = setInterval(() => {
      if (!this.ctx || this.ctx.state !== "running" || this.levels.fire <= 0.01) return;
      if (Math.random() > 0.55) return;
      const now = this.ctx.currentTime;
      const osc = this.ctx.createBufferSource();
      const buf = this.ctx.createBuffer(1, 512, this.ctx.sampleRate);
      const d = buf.getChannelData(0);
      for (let i = 0; i < d.length; i++) {
        d[i] = (Math.random() * 2 - 1) * Math.exp(-i / (65 + Math.random() * 90));
      }
      osc.buffer = buf;

      const bp = this.ctx.createBiquadFilter();
      bp.type = "bandpass";
      bp.frequency.value = 1400 + Math.random() * 2600;
      bp.Q.value = 2.2;

      const pGain = this.ctx.createGain();
      pGain.gain.setValueAtTime(0.18 + Math.random() * 0.32, now);
      pGain.gain.exponentialRampToValueAtTime(0.001, now + 0.06);

      osc.connect(bp);
      bp.connect(pGain);
      pGain.connect(gain);
      osc.start(now);
    }, 180);
  }

  _buildRain() {
    const gain = this.ctx.createGain();
    gain.gain.value = 0;
    gain.connect(this.ctx.destination);
    this.gains.rain = gain;

    const noise = this.ctx.createBufferSource();
    noise.buffer = this._createNoiseBuffer(5, "pink");
    noise.loop = true;

    const bp = this.ctx.createBiquadFilter();
    bp.type = "bandpass";
    bp.frequency.value = 1100;
    bp.Q.value = 0.55;

    const hi = this.ctx.createBiquadFilter();
    hi.type = "highshelf";
    hi.frequency.value = 3200;
    hi.gain.value = -4;

    noise.connect(bp);
    bp.connect(hi);
    hi.connect(gain);
    noise.start();
  }

  _buildSpace() {
    const gain = this.ctx.createGain();
    gain.gain.value = 0;
    gain.connect(this.ctx.destination);
    this.gains.space = gain;

    const lp = this.ctx.createBiquadFilter();
    lp.type = "lowpass";
    lp.frequency.value = 420;
    lp.connect(gain);

    // Warm cosmic chord (A2 + E3 + B3 detuned subtly)
    const freqs = [110, 164.81, 246.94];
    freqs.forEach((f, idx) => {
      const osc = this.ctx.createOscillator();
      osc.type = idx === 0 ? "sine" : "triangle";
      osc.frequency.value = f;
      osc.detune.value = (idx - 1) * 5;
      const g = this.ctx.createGain();
      g.gain.value = idx === 0 ? 0.16 : 0.06;
      osc.connect(g);
      g.connect(lp);
      osc.start();
    });
  }

  unlock() {
    this._ensureContext();
  }

  setLevel(kind, value) {
    this.levels[kind] = Math.max(0, Math.min(1, value));
    if (value > 0.005) this._ensureContext();
    this.applyLevels();
  }

  applyLevels() {
    if (!this.ctx) return;
    const now = this.ctx.currentTime;
    if (this.gains.fire) this.gains.fire.gain.setTargetAtTime(this.levels.fire * 0.45, now, 0.08);
    if (this.gains.rain) this.gains.rain.gain.setTargetAtTime(this.levels.rain * 0.45, now, 0.08);
    if (this.gains.space) this.gains.space.gain.setTargetAtTime(this.levels.space * 0.35, now, 0.12);
  }
}
