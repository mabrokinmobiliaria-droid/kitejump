import Toybox.Lang;
import Toybox.Math;

// Recorrido GPS de la sesión y estadísticas de bordos ("runs").
// Coordenadas locales en metros respecto al punto de salida (x = este, y = norte).
class Track {
    const MAX_PTS = 400;        // puntos en memoria (se diezma al llenarse)
    const RUN_MIN_MS = 2.5;     // m/s (~5 kn): por encima se está navegando
    const TURN_DEG = 100;       // giro que cierra un bordo (trasluchada / virada)
    const TURN_SEC = 3;         // segundos girado para confirmarlo
    const STOP_SEC = 4;         // segundos parado para cerrar el bordo
    const RUN_MIN_M = 50;       // bordos más cortos no cuentan

    var pts as Array<Number> = [];  // [x0, y0, x1, y1, ...] en metros
    var curX as Number = 0;
    var curY as Number = 0;
    var started as Boolean = false;
    var lat0 as Double = 0.0d;
    var lon0 as Double = 0.0d;
    var latEnd as Double = 0.0d;
    var lonEnd as Double = 0.0d;
    var maxFromStart as Number = 0;  // m

    var runs as Number = 0;
    var longestRun as Number = 0;    // m
    var longestRunSec as Number = 0;
    var runDist as Float = 0.0;      // bordo actual
    var runSec as Number = 0;

    private var _cosLat as Float = 1.0;
    private var _step as Number = 2;  // guardar 1 punto cada _step segundos
    private var _n as Number = 0;
    private var _inRun as Boolean = false;
    private var _runHead as Float = 0.0;
    private var _turn as Number = 0;
    private var _slow as Number = 0;

    function initialize() {}

    // Llamar 1 vez por segundo con posición (grados), velocidad (m/s) y rumbo (grados)
    function add(lat as Double, lon as Double, speed as Float, head as Float) as Void {
        if (!started) {
            started = true;
            lat0 = lat; lon0 = lon;
            _cosLat = Math.cos(Math.toRadians(lat)).toFloat();
        }
        latEnd = lat; lonEnd = lon;
        curX = ((lon - lon0) * _cosLat * 111320.0).toNumber();
        curY = ((lat - lat0) * 110540.0).toNumber();
        var fx = curX.toFloat(), fy = curY.toFloat();
        var d = Math.sqrt(fx * fx + fy * fy).toNumber();
        if (d > maxFromStart) { maxFromStart = d; }

        if (_n % _step == 0) {
            pts.add(curX); pts.add(curY);
            if (pts.size() >= MAX_PTS * 2) { thin(); }
        }
        _n++;
        updateRuns(speed, head);
    }

    // Quita uno de cada dos puntos y guarda la mitad de a menudo
    private function thin() as Void {
        var out = [] as Array<Number>;
        for (var i = 0; i < pts.size(); i += 4) { out.add(pts[i]); out.add(pts[i + 1]); }
        pts = out;
        _step *= 2;
    }

    private function updateRuns(speed as Float, head as Float) as Void {
        if (speed >= RUN_MIN_MS) {
            _slow = 0;
            if (!_inRun) { startRun(head); }
            var diff = angle(head - _runHead);
            if (diff.abs() > TURN_DEG) {
                _turn++;
                if (_turn >= TURN_SEC) { endRun(); startRun(head); }
            } else {
                _turn = 0;
                _runHead = norm(_runHead + diff * 0.1);  // rumbo medio del bordo
            }
            runDist += speed;
            runSec++;
        } else if (_inRun) {
            _slow++;
            if (_slow >= STOP_SEC) { endRun(); }
        }
    }

    private function startRun(head as Float) as Void {
        _inRun = true; _runHead = head; _turn = 0; runDist = 0.0; runSec = 0;
    }

    // Cierra el bordo en curso (también al guardar la sesión)
    function endRun() as Void {
        if (!_inRun) { return; }
        _inRun = false;
        var m = runDist.toNumber();
        if (m >= RUN_MIN_M) {
            runs++;
            if (m > longestRun) { longestRun = m; longestRunSec = runSec; }
        }
        runDist = 0.0; runSec = 0;
    }

    // Puntos para guardar en el historial (máx. n puntos)
    function compact(n as Number) as Array<Number> {
        var total = pts.size() / 2;
        if (total <= n) { return pts; }
        var out = [] as Array<Number>;
        for (var i = 0; i < n; i++) {
            var k = (i * (total - 1) / (n - 1)) * 2;
            out.add(pts[k]); out.add(pts[k + 1]);
        }
        return out;
    }

    private function angle(a as Float) as Float {
        while (a > 180.0) { a -= 360.0; }
        while (a < -180.0) { a += 360.0; }
        return a;
    }

    private function norm(a as Float) as Float {
        while (a >= 360.0) { a -= 360.0; }
        while (a < 0.0) { a += 360.0; }
        return a;
    }
}
