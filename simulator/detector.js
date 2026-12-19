// Copia 1:1 en JavaScript de source/JumpDetector.mc (misma lógica y umbrales).
// Se usa en el simulador web y en los tests (node simulator/test.js).
class JumpDetector {
  constructor(k, cb) {
    this.WIN = 10; this.QUIET_STD = 0.20; this.POP_G = 1.6; this.LAND_G = 2.2;
    this.POP_MAX_AGE_MS = 500; this.QUIET_HOLD = 8; this.LAND_WAIT_MS = 600; this.MIN_AIR_MS = 1000;
    this.MAX_AIR_MS = 12000; this.BARO_LAG_MS = 2500; this.BARO_SIZE = 120;
    this.ballisticK = k; this.speedOk = true; this.sampleMs = 40; this.cb = cb;
    this.ring = new Array(this.WIN).fill(0);
    this.baroT = new Array(this.BARO_SIZE).fill(null);
    this.baroA = new Array(this.BARO_SIZE).fill(null);
    this.baroIdx = 0; this.baroCount = 0;
    this.lastPopT = -100000; this.cooldownT = 0;
    this.reset();
    this.sd = 0; this.inAirFlag = false;
  }
  reset() {
    this.count = 0; this.idx = 0; this.sum = 0; this.sumSq = 0;
    this.inAir = false; this.landWaitT = -1; this.pendTake = -1; this.pendLand = 0; this.quietN = 0;
  }
  addPressure(t, pa) {
    const alt = 44330 * (1 - Math.pow(pa / 101325, 0.1903));
    this.baroT[this.baroIdx] = t; this.baroA[this.baroIdx] = alt;
    this.baroIdx = (this.baroIdx + 1) % this.BARO_SIZE;
    if (this.baroCount < this.BARO_SIZE) this.baroCount++;
    this.checkPending(t);
  }
  addAccel(t, x, y, z) {
    const m = Math.sqrt(x * x + y * y + z * z) / 1000;
    if (this.count === this.WIN) { const o = this.ring[this.idx]; this.sum -= o; this.sumSq -= o * o; }
    else this.count++;
    this.ring[this.idx] = m; this.sum += m; this.sumSq += m * m;
    this.idx = (this.idx + 1) % this.WIN;
    this.checkPending(t);
    if (m > this.POP_G && !this.inAir) this.lastPopT = t;
    if (this.count < this.WIN) return;
    const mean = this.sum / this.WIN, v = this.sumSq / this.WIN - mean * mean;
    const sd = v > 0 ? Math.sqrt(v) : 0;
    this.sd = sd;
    if (!this.inAir) {
      if (t < this.cooldownT || !this.speedOk) return;
      // vuelo limpio sostenido (QUIET_HOLD muestras seguidas) poco después de un pop
      this.quietN = sd < this.QUIET_STD ? this.quietN + 1 : 0;
      const winMs = (this.WIN + this.QUIET_HOLD) * this.sampleMs;
      if (this.quietN >= this.QUIET_HOLD && (t - this.lastPopT) < (this.POP_MAX_AGE_MS + winMs)) {
        this.inAir = true; this.takeoffT = this.lastPopT; this.landWaitT = -1; this.quietN = 0;
      }
      return;
    }
    if (t - this.takeoffT > this.MAX_AIR_MS) { this.inAir = false; return; }
    if (m > this.LAND_G) { this.landed(t); return; }
    if (this.landWaitT < 0) { if (sd > this.QUIET_STD * 1.2) this.landWaitT = t; }
    else if (t - this.landWaitT > this.LAND_WAIT_MS) { this.inAir = false; this.landWaitT = -1; }
  }
  landed(t) {
    this.inAir = false; this.landWaitT = -1; this.cooldownT = t + 1000;
    if (t - this.takeoffT < this.MIN_AIR_MS) return;
    // si el "aterrizaje" pendiente era en realidad el pop de este salto, se sustituye
    this.pendTake = this.takeoffT; this.pendLand = t;
  }
  checkPending(t) {
    if (this.pendTake < 0 || t < this.pendLand + this.BARO_LAG_MS) return;
    // ¿el "aterrizaje" fue el pop de un vuelo en curso? esperar a ver cómo acaba
    if (this.inAir && Math.abs(this.takeoffT - this.pendLand) < 300) return;
    const take = this.pendTake, land = this.pendLand;
    this.pendTake = -1;
    this.finalize(take, land);
  }
  finalize(take, land) {
    const air = (land - take) / 1000;
    const ballistic = 9.81 * air * air / 8 * this.ballisticK;
    const base = []; let peak = -100000;
    for (let i = 0; i < this.baroCount; i++) {
      const bt = this.baroT[i], ba = this.baroA[i];
      if (bt == null || ba == null) continue;
      if (bt >= take - 5000 && bt <= take - 300) base.push(ba);
      if (bt >= take && bt <= land + this.BARO_LAG_MS && ba > peak) peak = ba;
    }
    let h = ballistic, fromBaro = false;
    if (base.length >= 3 && peak > -100000) {
      base.sort((a, b) => a - b);
      const baroH = peak - base[Math.floor(base.length / 2)];
      if (air >= 2.5 && baroH < 0.5) return;
      if (air >= 1.5 && baroH >= 0.8 && baroH < 35) { h = baroH; fromBaro = true; }
    }
    if (h > 35) h = 35;
    this.cb(h, air, fromBaro, take, land);
  }
}

// Generador de señales sintéticas: agua con chop, pop, vuelo, impacto; barómetro con retraso.
class SeaSim {
  constructor(seed = 1) {
    this.s = seed; this.t = 0; this.alt = 0; this.baroOut = 0; this.baroHold = 0; this.lastBaroUpd = 0;
    this.events = []; this.chop = 0.30; this.onWater = true;
  }
  rnd() { this.s = (this.s * 16807) % 2147483647; return this.s / 2147483647; }
  gauss() { let u = 0; for (let i = 0; i < 6; i++) u += this.rnd(); return (u - 3) / 0.7071; }
  // tipo: 'jump' | 'crash' | 'still' ; H metros, T segundos
  schedule(type, at, H = 0, T = 0) { this.events.push({ type, at, H, T }); }
  current(t) { return this.events.find(e => t >= e.at && t < e.at + (e.type === 'still' ? e.T : e.T + 0.3)); }
  // devuelve {g: magnitud en g, alt: altitud real}
  accelAt(t) {
    const e = this.current(t);
    let g, alt = 0;
    if (e && e.type === 'jump') {
      const dt = t - e.at;
      if (dt < 0.15) { g = 2.3 + 0.4 * this.rnd(); }                         // pop
      else if (dt < e.T) {
        const p = dt / e.T; alt = e.H * Math.sin(Math.PI * p);               // vuelo
        g = 1.0 + 0.05 * this.gauss();
      } else { g = 3.0 + 0.5 * this.rnd(); }                                // impacto
    } else if (e && e.type === 'crash') {
      g = 1 + 0.9 * this.gauss();                                            // caída: caos sin vuelo limpio
    } else if (e && e.type === 'still') {
      g = 1 + 0.02 * this.gauss();                                           // de pie en la playa
    } else {
      g = 1 + this.chop * this.gauss();                                      // navegando con chop
      if (this.rnd() < 0.01) g += 1.0;                                       // golpes de ola sueltos
    }
    this.alt = alt;
    return Math.max(0, g);
  }
  // barómetro: actualiza 1 Hz, filtrado (retraso), ruido ~0,25 m
  pressureAt(t) {
    if (t - this.lastBaroUpd >= 1) {
      this.lastBaroUpd = t;
      this.baroHold += (this.alt - this.baroHold) * 0.75;
    }
    const altMeas = this.baroHold + 0.25 * this.gauss() * 0.4;
    return 101325 * Math.pow(1 - altMeas / 44330, 1 / 0.1903);
  }
}


// Copia de source/Track.mc: recorrido (m respecto a la salida) y bordos.
class Track {
  constructor() {
    this.MAX_PTS = 400; this.RUN_MIN_MS = 2.5; this.TURN_DEG = 100; this.TURN_SEC = 3; this.STOP_SEC = 4; this.RUN_MIN_M = 50;
    this.pts = []; this.curX = 0; this.curY = 0; this.started = false; this.lat0 = 0; this.lon0 = 0; this.latEnd = 0; this.lonEnd = 0;
    this.maxFromStart = 0; this.runs = 0; this.longestRun = 0; this.longestRunSec = 0; this.runDist = 0; this.runSec = 0;
    this.cosLat = 1; this.step = 2; this.n = 0; this.inRun = false; this.runHead = 0; this.turn = 0; this.slow = 0;
  }
  add(lat, lon, speed, head) {
    if (!this.started) { this.started = true; this.lat0 = lat; this.lon0 = lon; this.cosLat = Math.cos(lat * Math.PI / 180); }
    this.latEnd = lat; this.lonEnd = lon;
    this.curX = Math.trunc((lon - this.lon0) * this.cosLat * 111320);
    this.curY = Math.trunc((lat - this.lat0) * 110540);
    const d = Math.trunc(Math.hypot(this.curX, this.curY));
    if (d > this.maxFromStart) this.maxFromStart = d;
    if (this.n % this.step === 0) {
      this.pts.push(this.curX, this.curY);
      if (this.pts.length >= this.MAX_PTS * 2) {
        const out = []; for (let i = 0; i < this.pts.length; i += 4) out.push(this.pts[i], this.pts[i + 1]);
        this.pts = out; this.step *= 2;
      }
    }
    this.n++;
    this.updateRuns(speed, head);
  }
  updateRuns(speed, head) {
    if (speed >= this.RUN_MIN_MS) {
      this.slow = 0;
      if (!this.inRun) this.startRun(head);
      const diff = this.angle(head - this.runHead);
      if (Math.abs(diff) > this.TURN_DEG) {
        this.turn++;
        if (this.turn >= this.TURN_SEC) { this.endRun(); this.startRun(head); }
      } else { this.turn = 0; this.runHead = this.norm(this.runHead + diff * 0.1); }
      this.runDist += speed; this.runSec++;
    } else if (this.inRun) { this.slow++; if (this.slow >= this.STOP_SEC) this.endRun(); }
  }
  startRun(head) { this.inRun = true; this.runHead = head; this.turn = 0; this.runDist = 0; this.runSec = 0; }
  endRun() {
    if (!this.inRun) return;
    this.inRun = false;
    const m = Math.trunc(this.runDist);
    if (m >= this.RUN_MIN_M) { this.runs++; if (m > this.longestRun) { this.longestRun = m; this.longestRunSec = this.runSec; } }
    this.runDist = 0; this.runSec = 0;
  }
  compact(n) {
    const total = this.pts.length / 2;
    if (total <= n) return this.pts.slice();
    const out = [];
    for (let i = 0; i < n; i++) { const k = Math.trunc(i * (total - 1) / (n - 1)) * 2; out.push(this.pts[k], this.pts[k + 1]); }
    return out;
  }
  angle(a) { while (a > 180) a -= 360; while (a < -180) a += 360; return a; }
  norm(a) { while (a >= 360) a -= 360; while (a < 0) a += 360; return a; }
}

if (typeof module !== 'undefined') module.exports = { JumpDetector, SeaSim, Track };
