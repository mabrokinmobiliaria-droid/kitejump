import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Application;
import Toybox.Attention;
import Toybox.FitContributor;
import Toybox.Lang;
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
    var jumps as Array<Array<Number>> = []; // [altura dm, airtime ds]
    var lastH as Float = 0.0;
    var lastAir as Float = 0.0;
    var lastFromBaro as Boolean = false;
    var lastJumpTick as Number = -1000;
    var maxH as Float = 0.0;
    var maxAir as Float = 0.0;
    var speed as Float = 0.0;     // m/s
    var maxSpeed as Float = 0.0;  // m/s
    var gpsOk as Boolean = false;
    var tick as Number = 0;       // 4 ticks = 1 s

    private var _session as ActivityRecording.Session? = null;
    private var _detector as JumpDetector;
    private var _timer as Timer.Timer;
    private var _startEpoch as Number = 0;
    private var _rate as Number = 25;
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
            (_session as ActivityRecording.Session).save();
            History.store({
                "k" => kind,
                "t" => _startEpoch,
                "d" => timerSec(),
                "n" => jumps.size(),
                "mh" => (maxH * 10).toNumber(),
                "ma" => (maxAir * 10).toNumber(),
                "vm" => (maxSpeed * 10).toNumber(),
                "va" => (avgSpeed() * 10).toNumber(),
                "km" => (distanceM() / 100).toNumber(),
                "j" => jumps.size() > 120 ? jumps.slice(-120, null) : jumps
            });
        }
        finish(ST_SAVED);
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
            _detector.speedOk = !gpsOk || speed > 2.0;
            // la marca de salto en el gráfico dura ~3 s
            if (tick - lastJumpTick == 12) { setF(_fJumpRec, 0.0); }
            WatchUi.requestUpdate();
        }
    }

    function onJump(h as Float, air as Float, fromBaro as Boolean) as Void {
        if (state != ST_REC) { return; }
        lastH = h; lastAir = air; lastFromBaro = fromBaro;
        lastJumpTick = tick;
        jumps.add([(h * 10).toNumber(), (air * 10).toNumber()]);
        if (h > maxH) { maxH = h; }
        if (air > maxAir) { maxAir = air; }

        setF(_fJumpRec, h);
        setF(_fJumpLap, h); setF(_fAirLap, air);
        setF(_fCount, jumps.size()); setF(_fMaxH, maxH); setF(_fMaxAir, maxAir);
        // Cada salto cierra una vuelta: la tabla de vueltas = tabla de saltos
        (_session as ActivityRecording.Session).addLap();
        setF(_fJumpLap, 0.0); setF(_fAirLap, 0.0);

        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(100, 400)]);
        }
        beep(Attention.TONE_SUCCESS);
        WatchUi.requestUpdate();
    }

    function timerSec() as Number {
        var i = Activity.getActivityInfo();
        return (i != null && i.timerTime != null) ? (i.timerTime as Number) / 1000 : 0;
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
