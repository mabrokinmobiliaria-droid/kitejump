import Toybox.Lang;
import Toybox.Math;

// Detecta saltos con acelerómetro (despegue / vuelo "limpio" / impacto)
// y mide la altura con el barómetro. Todo offline, en el reloj.
//
// Idea:
//  1. "Pop": pico de fuerza > POP_G al despegar.
//  2. En el aire la señal es suave (sin chop del agua): desviación típica baja.
//  3. Aterrizaje: impacto > LAND_G.
//  4. Altura = subida barométrica (pico - línea base) o, si el salto es corto,
//     estimación balística g·t²/8 corregida por la sustentación de la cometa/ala.
class JumpDetector {
    // ---- Parámetros ajustables ----
    const WIN = 10;              // muestras de la ventana (0,4 s a 25 Hz)
    const QUIET_STD = 0.20;      // g: por debajo = vuelo limpio
    const POP_G = 1.6;           // g: tirón de despegue
    const LAND_G = 2.2;          // g: impacto de aterrizaje
    const POP_MAX_AGE_MS = 500;  // el vuelo limpio debe empezar tras el pop
    const QUIET_HOLD = 8;        // muestras seguidas de vuelo limpio para confirmar
    const LAND_WAIT_MS = 600;    // margen para encontrar el impacto
    const MIN_AIR_MS = 1000;   // por debajo es indistinguible del chop
    const MAX_AIR_MS = 12000;
    const BARO_LAG_MS = 2500;    // el barómetro va con retraso
    const BARO_SIZE = 120;       // 30 s a 4 Hz

    var ballisticK as Float;     // factor de corrección del cálculo balístico
    var speedOk as Boolean = true; // lo actualiza Recorder (GPS > 2 m/s)
    var sampleMs as Number = 40;   // 1000 / frecuencia del acelerómetro

    private var _cb as Method;
    private var _ring as Array<Float>;
    private var _idx as Number = 0;
    private var _count as Number = 0;
    private var _sum as Float = 0.0;
    private var _sumSq as Float = 0.0;

    private var _inAir as Boolean = false;
    private var _lastPopT as Number = -100000;
    private var _takeoffT as Number = 0;
    private var _landWaitT as Number = -1;
    private var _quietN as Number = 0;
    private var _cooldownT as Number = 0;

    private var _pendTake as Number = -1;
    private var _pendLand as Number = 0;

    private var _baroT as Array<Number>;
    private var _baroA as Array<Float>;
    private var _baroIdx as Number = 0;
    private var _baroCount as Number = 0;

    function initialize(k as Float, cb as Method) {
        ballisticK = k;
        _cb = cb;
        _ring = new Array<Float>[WIN];
        for (var i = 0; i < WIN; i++) { _ring[i] = 0.0; }
        _baroT = new Array<Number>[BARO_SIZE];
        _baroA = new Array<Float>[BARO_SIZE];
    }

    function reset() as Void {
        _count = 0; _idx = 0; _sum = 0.0; _sumSq = 0.0;
        _inAir = false; _landWaitT = -1; _pendTake = -1; _quietN = 0;
    }

    // Presión en Pa -> altitud en metros
    function addPressure(t as Number, pa as Float) as Void {
        var alt = 44330.0 * (1.0 - Math.pow(pa / 101325.0, 0.1903));
        _baroT[_baroIdx] = t;
        _baroA[_baroIdx] = alt.toFloat();
        _baroIdx = (_baroIdx + 1) % BARO_SIZE;
        if (_baroCount < BARO_SIZE) { _baroCount++; }
        checkPending(t);
    }

    // x,y,z en mili-g
    function addAccel(t as Number, x as Number, y as Number, z as Number) as Void {
        var fx = x.toFloat(), fy = y.toFloat(), fz = z.toFloat();
        var m = Math.sqrt(fx * fx + fy * fy + fz * fz).toFloat() / 1000.0;

        if (_count == WIN) {
            var old = _ring[_idx];
            _sum -= old; _sumSq -= old * old;
        } else {
            _count++;
        }
        _ring[_idx] = m; _sum += m; _sumSq += m * m;
        _idx = (_idx + 1) % WIN;
        checkPending(t);

        if (m > POP_G && !_inAir) { _lastPopT = t; }
        if (_count < WIN) { return; }

        var mean = _sum / WIN;
        var v = _sumSq / WIN - mean * mean;
        var sd = v > 0 ? Math.sqrt(v).toFloat() : 0.0;

        if (!_inAir) {
            if (t < _cooldownT || !speedOk) { return; }
            // vuelo limpio sostenido (QUIET_HOLD muestras seguidas) poco después de un pop
            _quietN = sd < QUIET_STD ? _quietN + 1 : 0;
            var winMs = (WIN + QUIET_HOLD) * sampleMs;
            if (_quietN >= QUIET_HOLD && (t - _lastPopT) < (POP_MAX_AGE_MS + winMs)) {
                _inAir = true;
                _takeoffT = _lastPopT;
                _landWaitT = -1;
                _quietN = 0;
            }
            return;
        }

        // En el aire
        if (t - _takeoffT > MAX_AIR_MS) { _inAir = false; return; }
        if (m > LAND_G) { landed(t); return; }
        if (_landWaitT < 0) {
            if (sd > QUIET_STD * 1.2) { _landWaitT = t; }
        } else if (t - _landWaitT > LAND_WAIT_MS) {
            _inAir = false; // la señal se ensució sin impacto: no era un salto
            _landWaitT = -1;
        }
    }

    private function landed(t as Number) as Void {
        _inAir = false;
        _landWaitT = -1;
        _cooldownT = t + 1000;
        if (t - _takeoffT < MIN_AIR_MS) { return; }
        // si había uno pendiente cuyo "aterrizaje" era este despegue, se sustituye
        _pendTake = _takeoffT;
        _pendLand = t;
    }

    private function checkPending(t as Number) as Void {
        if (_pendTake < 0 || t < _pendLand + BARO_LAG_MS) { return; }
        // ¿el "aterrizaje" fue el pop de un vuelo en curso? esperar a ver cómo acaba
        if (_inAir && (_takeoffT - _pendLand).abs() < 300) { return; }
        var take = _pendTake, land = _pendLand;
        _pendTake = -1;
        finalize(take, land);
    }

    private function finalize(take as Number, land as Number) as Void {
        var air = (land - take) / 1000.0;
        var ballistic = (9.81 * air * air / 8.0 * ballisticK).toFloat();

        // Línea base = mediana antes del despegue (ignora picos al mojar el reloj)
        var base = [] as Array<Float>;
        var peak = -100000.0;
        for (var i = 0; i < _baroCount; i++) {
            var bt = _baroT[i];
            var ba = _baroA[i];
            if (bt == null || ba == null) { continue; }
            if (bt >= take - 5000 && bt <= take - 300) { base.add(ba); }
            if (bt >= take && bt <= land + BARO_LAG_MS && ba > peak) { peak = ba; }
        }

        var h = ballistic;
        var fromBaro = false;
        if (base.size() >= 3 && peak > -100000.0) {
            var baroH = peak - median(base);
            if (air >= 2.5 && baroH < 0.5) { return; } // vuelo largo sin subir: falso positivo
            if (air >= 1.5 && baroH >= 0.8 && baroH < 35.0) {
                h = baroH;
                fromBaro = true;
            }
        }
        if (h > 35.0) { h = 35.0; }
        _cb.invoke(h, air.toFloat(), fromBaro, take, land);
    }

    private function median(a as Array<Float>) as Float {
        // insertion sort (sin Array.sort en API 3.x)
        for (var i = 1; i < a.size(); i++) {
            var k = a[i];
            var j = i - 1;
            while (j >= 0 && a[j] > k) { a[j + 1] = a[j]; j--; }
            a[j + 1] = k;
        }
        return a[a.size() / 2];
    }
}
