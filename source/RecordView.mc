import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// Pantalla de sesión: saltos, último salto, máximo, velocidad y tiempo.
class RecordView extends WatchUi.View {
    private var _r as Recorder;

    function initialize(r as Recorder) {
        View.initialize();
        _r = r;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth(), h = dc.getHeight(), cx = w / 2;
        var r = _r;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        var C = Graphics.TEXT_JUSTIFY_CENTER;
        var CV = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var accent = r.kind == KIND_KITE ? Graphics.COLOR_BLUE : Graphics.COLOR_GREEN;

        // Cabecera: deporte + estado GPS
        dc.setColor(accent, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.07, Graphics.FONT_XTINY, r.sportName().toUpper(), C);
        dc.setColor(r.gpsOk ? Graphics.COLOR_GREEN : Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx + w * 0.22, h * 0.11, 5);

        if (r.state == ST_SAVED || r.state == ST_DISCARDED) {
            drawEnd(dc, w, h);
            return;
        }

        // Aviso de salto recién detectado (5 s)
        if (r.state == ST_REC && r.tick - r.lastJumpTick < 20) {
            dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.42, Graphics.FONT_NUMBER_THAI_HOT, r.lastH.format("%.1f"), CV);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.66, Graphics.FONT_SMALL, "m  ·  " + r.lastAir.format("%.1f") + " s", CV);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.80, Graphics.FONT_XTINY, "SALTO #" + r.jumps.size(), CV);
            return;
        }

        // Bloque central: nº saltos | velocidad
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - w * 0.2, h * 0.34, Graphics.FONT_NUMBER_HOT, "" + r.jumps.size(), CV);
        dc.drawText(cx + w * 0.2, h * 0.34, Graphics.FONT_NUMBER_HOT, Fmt.kn(r.speed), CV);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - w * 0.2, h * 0.49, Graphics.FONT_XTINY, "saltos", CV);
        dc.drawText(cx + w * 0.2, h * 0.49, Graphics.FONT_XTINY, "nudos", CV);
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(cx, h * 0.24, cx, h * 0.52);

        // Último / máximo
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.61, Graphics.FONT_TINY,
            "Máx " + r.maxH.format("%.1f") + " m · " + r.maxAir.format("%.1f") + " s", CV);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.71, Graphics.FONT_XTINY,
            "Vel máx " + Fmt.kn(r.maxSpeed) + " kn", CV);

        // Pie: tiempo o instrucción
        if (r.state == ST_READY) {
            dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.84, Graphics.FONT_SMALL, r.gpsOk ? "Pulsa START" : "Buscando GPS...", CV);
        } else {
            dc.setColor(r.state == ST_PAUSED ? Graphics.COLOR_ORANGE : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.84, Graphics.FONT_SMALL,
                r.state == ST_PAUSED ? "PAUSA" : Fmt.clock(r.timerSec()), CV);
        }
    }

    private function drawEnd(dc as Graphics.Dc, w as Number, h as Number) as Void {
        var r = _r, cx = w / 2;
        var CV = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var saved = r.state == ST_SAVED;
        dc.setColor(saved ? Graphics.COLOR_GREEN : Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.25, Graphics.FONT_MEDIUM, saved ? "Guardada" : "Descartada", CV);
        if (saved) {
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.45, Graphics.FONT_SMALL, r.jumps.size() + " saltos", CV);
            dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.58, Graphics.FONT_SMALL, "Máx " + r.maxH.format("%.1f") + " m", CV);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h * 0.70, Graphics.FONT_XTINY, "Vel máx " + Fmt.kn(r.maxSpeed) + " kn", CV);
        }
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.85, Graphics.FONT_XTINY, "BACK: salir", CV);
    }
}

class RecordDelegate extends WatchUi.BehaviorDelegate {
    private var _r as Recorder;

    function initialize(r as Recorder) {
        BehaviorDelegate.initialize();
        _r = r;
    }

    // Botón START/STOP
    function onSelect() as Boolean {
        var st = _r.state;
        if (st == ST_READY) {
            _r.start();
        } else if (st == ST_REC) {
            _r.pause();
            showStopMenu();
        } else if (st == ST_PAUSED) {
            showStopMenu();
        }
        WatchUi.requestUpdate();
        return true;
    }

    function onBack() as Boolean {
        var st = _r.state;
        if (st == ST_REC) { return true; }          // no salir grabando
        if (st == ST_PAUSED) { showStopMenu(); return true; }
        if (st == ST_READY) { _r.close(); }
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }

    private function showStopMenu() as Void {
        var m = new WatchUi.Menu2({:title => "Sesión"});
        m.addItem(new WatchUi.MenuItem("Reanudar", null, :resume, {}));
        m.addItem(new WatchUi.MenuItem("Guardar", _r.jumps.size() + " saltos", :save, {}));
        m.addItem(new WatchUi.MenuItem("Descartar", null, :discard, {}));
        WatchUi.pushView(m, new StopMenuDelegate(_r), WatchUi.SLIDE_UP);
    }
}

class StopMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _r as Recorder;

    function initialize(r as Recorder) {
        Menu2InputDelegate.initialize();
        _r = r;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :resume) {
            _r.start();
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        } else if (id == :save) {
            _r.save();
            WatchUi.popView(WatchUi.SLIDE_DOWN);
        } else if (id == :discard) {
            WatchUi.switchToView(new WatchUi.Confirmation("¿Descartar sesión?"),
                new DiscardConfirmDelegate(_r), WatchUi.SLIDE_IMMEDIATE);
        }
    }

    function onBack() as Void {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}

class DiscardConfirmDelegate extends WatchUi.ConfirmationDelegate {
    private var _r as Recorder;
    function initialize(r as Recorder) { ConfirmationDelegate.initialize(); _r = r; }

    function onResponse(resp as WatchUi.Confirm) as Boolean {
        if (resp == WatchUi.CONFIRM_YES) { _r.discard(); }
        return true;
    }
}
