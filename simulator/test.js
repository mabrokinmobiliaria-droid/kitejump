// Prueba del detector con señales sintéticas: node simulator/test.js
const { JumpDetector, SeaSim } = require('./detector.js');
function run(k, plan, seed) {
  const sim = new SeaSim(seed), out = [];
  const det = new JumpDetector(k, (h, air, baro, take) => out.push({ h, air, baro, take }));
  plan.forEach(p => sim.schedule(...p));
  const end = Math.max(...plan.map(p => p[1] + (p[3] || p[4] || 2))) + 10;
  for (let ms = 0; ms < end * 1000; ms += 40) {
    const t = ms / 1000, g = sim.accelAt(t);
    det.addAccel(ms, 0, 0, Math.round(g * 1000));
    if (ms % 240 === 0) det.addPressure(ms, sim.pressureAt(t));
  }
  return out;
}
const kite = [['jump', 115, 3, 2.2], ['jump', 10, 2, 1.6], ['jump', 25, 5, 3.0], ['jump', 40, 8, 4.5], ['jump', 55, 12, 6.0],
              ['jump', 70, 1, 1.0], ['crash', 85, 0, 3], ['still', 100, 0, 15]];
const wing = [['jump', 10, 0.8, 1.0], ['jump', 25, 1.5, 1.4], ['jump', 40, 3, 2.0], ['crash', 55, 0, 3]];
let ok = true;
for (const [name, k, plan] of [['KITE', 0.5, kite], ['WING', 0.8, wing]]) {
  for (const seed of [1, 7, 42]) {
    const res = run(k, plan, seed);
    const real = plan.filter(p => p[0] === 'jump' && p[3] >= 1.2);  // < 1 s de aire: no se cuenta (como Hoolan)
    const lines = real.map(p => {
      const m = res.find(r => Math.abs(r.take / 1000 - p[1]) < 0.5);
      return m ? `${p[2]}m/${p[3]}s -> ${m.h.toFixed(1)}m/${m.air.toFixed(1)}s ${m.baro ? 'baro' : 'bal'}` : `${p[2]}m/${p[3]}s -> NO DETECTADO`;
    });
    const fp = res.filter(r => !plan.some(p => p[0] === 'jump' && Math.abs(r.take / 1000 - p[1]) < 0.5));
    if (fp.length || lines.some(l => l.includes('NO'))) ok = false;
    console.log(name, 'seed', seed, '|', lines.join(' | '), '| falsos:', fp.length);
  }
}
console.log(ok ? 'OK' : 'FALLOS');
process.exit(ok ? 0 : 1);
