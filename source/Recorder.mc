import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Application;
import Toybox.Attention;
import Toybox.FitContributor;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

enum {
    KIND_KITE = 0,
    KIND_WING = 1
}

enum {
    ST_READY = 0,
    ST_REC = 1,
    ST_PAUSED = 2,
    ST_SAVED = 3,
    ST_DISCARDED = 4
}

var gRecorder as Recorder? = null;

// Gestiona una sesión: grabación FIT con GPS, sensores, saltos y velocidad.
class Recorder {
    var kind as Number;
    var state as Number = ST_READY;
    var jumps as Array<Array<Number>> = []; // [altura dm, aire ds, distancia m, vel. despegue (m/s)*10, x m, y m]
    var lastH as Float = 0.0;
    var lastAir as Float = 0.0;
    var lastFromBaro as Boolean = false;
    var lastDist as Number = 0;       // m
    var lastTakeoff as Float = 0.0;   // m/s
    var lastRecord as Boolean = false;
    var lastAlert as Boolean = false; // supera la altura mínima de aviso
    var maxDist as Number = 0;
    var hr as Number = 0;
    var lastJumpTick as Number = -1000;
    var maxH as Float = 0.0;
    var maxAir as Float = 0.0;
    var speed as Float = 0.0;     // m/s
    var maxSpeed as Float = 0.0;  // m/s
    var gpsOk as Boolean = false;
    var tick as Number = 0;       // 4 ticks = 1 s
    var track as Track = new Track();
    var saved as Dictionary? = null;  // resumen guardado (para la pantalla final)

    private var _session as ActivityRecording.Session? = null;
    private var _detector as JumpDetector;
    private var _timer as Timer.Timer;
    private var _startEpoch as Number = 0;
    private var _rate as Number = 25;
    private var _spT as Array<Number> = [];   // historial de velocidad (20 s)
    private var _spV as Array<Float> = [];
    private var _pos as Position.Info? = null;
    private var _fJumpRec as FitContributor.Field? = null;
    private var _fJumpLap as FitContributor.Field? = null;
    private var _fAirLap as FitContributor.Field? = null;
    private var _fCount as FitContributor.Field? = null;
    private var _fMaxH as FitContributor.Field? = null;
    private var _fMaxAir as FitContributor.Field? = null;

    function initialize(k as Number) {
        kind = k;
        // La cometa sostiene más que el ala: el cálculo balístico se corrige más
        _detector = new JumpDetector(k == KIND_KITE ? 0.5 : 0.8, method(:onJump));
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
        _timer = new Timer.Timer();
        _timer.start(method(:onTick), 250, true);
        gRecorder = self;
    }

    function sportName() as String {
        return kind == KIND_KITE ? "Kitesurf" : "Wingfoil";
    }

    function onPosition(info as Position.Info) as Void {
        gpsOk = info.accuracy != null && info.accuracy >= Position.QUALITY_USABLE;
        _pos = info;
    }

    function start() as Void {
        if (state == ST_REC) { return; }
        if (_session == null) {
            var s = ActivityRecording.createSession({
                :name => sportName(),
                :sport => kind == KIND_KITE ? Activity.SPORT_KITESURFING : Activity.SPORT_WINDSURFING,
                :subSport => Activity.SUB_SPORT_GENERIC
            });
            _session = s;
            _fJumpRec = s.createField("jump_height", 0, FitContributor.DATA_TYPE_FLOAT,
                {:mesgType => FitContributor.MESG_TYPE_RECORD, :units => "m"});
            _fJumpLap = s.createField("jump_height", 1, FitContributor.DATA_TYPE_FLOAT,
                {:mesgType => FitContributor.MESG_TYPE_LAP, :units => "m"});
            _fAirLap = s.createField("airtime", 2, FitContributor.DATA_TYPE_FLOAT,
                {:mesgType => FitContributor.MESG_TYPE_LAP, :units => "s"});
            _fCount = s.createField("jumps", 3, FitContributor.DATA_TYPE_UINT16,
                {:mesgType => FitContributor.MESG_TYPE_SESSION});
            _fMaxH = s.createField("max_jump", 4, FitContributor.DATA_TYPE_FLOAT,
                {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "m"});
            _fMaxAir = s.createField("max_airtime", 5, FitContributor.DATA_TYPE_FLOAT,
                {:mesgType => FitContributor.MESG_TYPE_SESSION, :units => "s"});
            setF(_fJumpRec, 0.0); setF(_fJumpLap, 0.0); setF(_fAirLap, 0.0);
            setF(_fCount, 0); setF(_fMaxH, 0.0); setF(_fMaxAir, 0.0);
            _startEpoch = Time.now().value();
        }
        (_session as ActivityRecording.Session).start();
        if (Sensor has :getMaxSampleRate) {
            var r = Sensor.getMaxSampleRate();
            _rate = r < 25 ? r : 25;
        }
        _detector.sampleMs = 1000 / _rate;
        _detector.reset();
        Sensor.registerSensorDataListener(method(:onSensor), {
            :period => 1,
            :accelerometer => {:enabled => true, :sampleRate => _rate}
        });
        state = ST_REC;
        beep(Attention.TONE_START);
    }

    function pause() as Void {
        if (state != ST_REC) { return; }
        Sensor.unregisterSensorDataListener();
        (_session as ActivityRecording.Session).stop();
        state = ST_PAUSED;
        beep(Attention.TONE_STOP);
    }

    function hasSession() as Boolean { return _session != null; }

    function save() as Void {
        pause();
        if (_session != null) {
            // resumen ANTES de cerrar la sesión (luego los datos de actividad se reinician)
            track.endRun();
            saved = summary();
            (_session as ActivityRecording.Session).save();
            Cfg.setPb(kind, "v", (maxSpeed * 10).toNumber());
            History.store(saved as Dictionary);
        }
        finish(ST_SAVED);
    }

    // Resumen de la sesión (se guarda en el historial)
    function summary() as Dictionary {
        var t = track;
        return {
                "k" => kind,
                "t" => _startEpoch,
                "d" => timerSec(),
                "n" => jumps.size(),
                "mh" => (maxH * 10).toNumber(),
                "ma" => (maxAir * 10).toNumber(),
                "vm" => (maxSpeed * 10).toNumber(),
                "va" => (avgSpeed() * 10).toNumber(),
                "km" => (distanceM() / 100).toNumber(),
                "dx" => maxDist,
                "hr" => maxHr(),
                "j" => jumps.size() > 120 ? jumps.slice(-120, null) : jumps,
                "tr" => t.compact(200),
                "rn" => t.runs,
                "rl" => t.longestRun,
                "rs" => t.longestRunSec,
                "mf" => t.maxFromStart,
                "sn" => t.started ? Draw.place(t.lat0.toFloat(), t.lon0.toFloat()) : "--",
                "en" => t.started ? Draw.place(t.latEnd.toFloat(), t.lonEnd.toFloat()) : "--"
        };
    }

    function discard() as Void {
        pause();
        if (_session != null) { (_session as ActivityRecording.Session).discard(); }
        finish(ST_DISCARDED);
    }

    // Salir sin haber empezado
    function close() as Void { finish(ST_DISCARDED); }

    private function finish(st as Number) as Void {
        _session = null;
        state = st;
        _timer.stop();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
        gRecorder = null;
        WatchUi.requestUpdate();
    }

    function onSensor(data as Sensor.SensorData) as Void {
        var acc = data.accelerometerData;
        if (acc == null) { return; }
        var xs = acc.x, ys = acc.y, zs = acc.z;
        var n = xs.size();
        var now = System.getTimer();
        var dt = 1000 / _rate;
        for (var i = 0; i < n; i++) {
            _detector.addAccel(now - (n - 1 - i) * dt, xs[i], ys[i], zs[i]);
        }
    }

    function onTick() as Void {
        tick++;
        if (state == ST_REC) {
            var p = Sensor.getInfo().pressure;
            if (p == null) {
                var ai = Activity.getActivityInfo();
                if (ai != null) { p = ai.rawAmbientPressure; }
            }
            if (p != null) { _detector.addPressure(System.getTimer(), p.toFloat()); }
        }
        if (tick % 4 == 0) {
            var info = Activity.getActivityInfo();
            if (info != null && info.currentSpeed != null) {
                speed = info.currentSpeed as Float;
                if (state == ST_REC && speed > maxSpeed && speed < 40.0) { maxSpeed = speed; }
            }
            hr = (info != null && info.currentHeartRate != null) ? info.currentHeartRate as Number : 0;
            if (state == ST_REC && gpsOk && _pos != null && (_pos as Position.Info).position != null) {
                var pi = _pos as Position.Info;
                var ll = (pi.position as Position.Location).toDegrees();
                var hd = pi.heading != null ? Math.toDegrees(pi.heading as Float).toFloat() : 0.0;
                if (hd < 0) { hd += 360.0; }
                track.add(ll[0], ll[1], speed, hd);
            }
            if (state == ST_REC) {
                _spT.add(System.getTimer()); _spV.add(speed);
                if (_spT.size() > 20) { _spT = _spT.slice(1, null); _spV = _spV.slice(1, null); }
            }
            _detector.speedOk = !gpsOk || speed > 2.0;
            // la marca de salto en el gráfico dura ~3 s
            if (tick - lastJumpTick == 12) { setF(_fJumpRec, 0.0); }
            WatchUi.requestUpdate();
        }
    }

    function onJump(h as Float, air as Float, fromBaro as Boolean, take as Number, land as Number) as Void {
        if (state != ST_REC) { return; }
        h = h * Cfg.cal() / 100.0;
        // Velocidad GPS al despegar y distancia = velocidad media en el aire x tiempo
        var vTake = 0.0, vSum = 0.0, vN = 0, best = 100000;
        for (var i = 0; i < _spT.size(); i++) {
            var dtk = (_spT[i] - take).abs();
            if (dtk < best) { best = dtk; vTake = _spV[i]; }
            if (_spT[i] >= take && _spT[i] <= land + 500) { vSum += _spV[i]; vN++; }
        }
        var vAir = vN > 0 ? vSum / vN : vTake;
        var dist = (vAir * air).toNumber();

        lastH = h; lastAir = air; lastFromBaro = fromBaro;
        lastDist = dist; lastTakeoff = vTake;
        jumps.add([(h * 10).toNumber(), (air * 10).toNumber(), dist, (vTake * 10).toNumber(), track.curX, track.curY]);
        if (h > maxH) { maxH = h; }
        if (air > maxAir) { maxAir = air; }
        if (dist > maxDist) { maxDist = dist; }
        var recH = Cfg.setPb(kind, "h", (h * 10).toNumber());
        var recA = Cfg.setPb(kind, "a", (air * 10).toNumber());
        var recD = Cfg.setPb(kind, "d", dist);
        lastRecord = recH || recA || recD;
        lastAlert = h >= Cfg.minH() || lastRecord;
        if (lastAlert) { lastJumpTick = tick; }

        setF(_fJumpRec, h);
        setF(_fJumpLap, h); setF(_fAirLap, air);
        setF(_fCount, jumps.size()); setF(_fMaxH, maxH); setF(_fMaxAir, maxAir);
        // Cada salto cierra una vuelta: la tabla de vueltas = tabla de saltos
        (_session as ActivityRecording.Session).addLap();
        setF(_fJumpLap, 0.0); setF(_fAirLap, 0.0);

        if (!lastAlert) { WatchUi.requestUpdate(); return; }
        if (Cfg.vibe() && Attention has :vibrate) {
            Attention.vibrate(lastRecord
                ? [new Attention.VibeProfile(100, 300), new Attention.VibeProfile(0, 150), new Attention.VibeProfile(100, 600)]
                : [new Attention.VibeProfile(100, 400)]);
        }
        beep(lastRecord ? Attention.TONE_ALERT_HI : Attention.TONE_SUCCESS);
        WatchUi.requestUpdate();
    }

    function timerSec() as Number {
        var i = Activity.getActivityInfo();
        return (i != null && i.timerTime != null) ? (i.timerTime as Number) / 1000 : 0;
    }

    function maxHr() as Number {
        var i = Activity.getActivityInfo();
        return (i != null && i.maxHeartRate != null) ? i.maxHeartRate as Number : 0;
    }

    function avgSpeed() as Float {
        var i = Activity.getActivityInfo();
        return (i != null && i.averageSpeed != null) ? i.averageSpeed as Float : 0.0;
    }

    function distanceM() as Float {
        var i = Activity.getActivityInfo();
        return (i != null && i.elapsedDistance != null) ? i.elapsedDistance as Float : 0.0;
    }

    private function setF(f as FitContributor.Field?, v as Numeric) as Void {
        if (f != null) { f.setData(v); }
    }

    private function beep(t as Attention.Tone) as Void {
        if (Attention has :playTone) { Attention.playTone(t); }
    }
}
