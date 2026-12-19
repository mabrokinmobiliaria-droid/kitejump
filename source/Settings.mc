import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// Ajustes y récords personales, guardados en el reloj.
module Cfg {
    const MIN_H = [0.5, 1.0, 1.5, 2.0, 3.0, 5.0];

    function get(key as String, def as Application.PropertyValueType) as Application.PropertyValueType {
        var v = Storage.getValue(key);
        return v == null ? def : v;
    }

    // Altura mínima para avisar (los saltos menores se guardan igual)
    function minH() as Float { return (get("minH", 1.0) as Numeric).toFloat(); }
    function vibe() as Boolean { return get("vibe", true) as Boolean; }
    function kmh() as Boolean { return get("kmh", false) as Boolean; }

    // Calibración de altura (compara con un vídeo y ajusta): 80 % ... 130 %
    const CAL = [80, 90, 100, 110, 120, 130];
    function cal() as Number { return get("cal", 100) as Number; }
    function cycleCal() as Void {
        var c = cal(), n = CAL[0];
        for (var i = 0; i < CAL.size(); i++) { if (CAL[i] > c) { n = CAL[i]; break; } }
        Storage.setValue("cal", n);
    }

    function cycleMinH() as Void {
        var cur = minH();
        var next = MIN_H[0];
        for (var i = 0; i < MIN_H.size(); i++) {
            if (MIN_H[i] > cur + 0.01) { next = MIN_H[i]; break; }
        }
        Storage.setValue("minH", next);
    }

    // Récords por deporte: {"h" dm, "a" ds, "d" m, "v" (m/s)*10}
    function pb(kind as Number) as Dictionary {
        var v = Storage.getValue("pb" + kind);
        return v == null ? {"h" => 0, "a" => 0, "d" => 0, "v" => 0} : v as Dictionary;
    }

    // Actualiza y devuelve true si es récord
    function setPb(kind as Number, field as String, value as Number) as Boolean {
        var p = pb(kind);
        if (value <= (p[field] as Number)) { return false; }
        p[field] = value;
        Storage.setValue("pb" + kind, p as Application.PropertyValueType);
        return true;
    }

    function buildMenu() as WatchUi.Menu2 {
        var m = new WatchUi.Menu2({:title => "Ajustes"});
        m.addItem(new WatchUi.MenuItem("Aviso desde", minH().format("%.1f") + " m", :minH, {}));
        m.addItem(new WatchUi.ToggleMenuItem("Vibración", null, :vibe, vibe(), {}));
        m.addItem(new WatchUi.MenuItem("Velocidad", kmh() ? "km/h" : "nudos", :unit, {}));
        m.addItem(new WatchUi.MenuItem("Calibrar altura", cal() + " %", :cal, {}));
        m.addItem(new WatchUi.MenuItem("Récords", "Kite y Wing", :pbs, {}));
        return m;
    }
}

class SettingsDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :minH) {
            Cfg.cycleMinH();
            item.setSubLabel(Cfg.minH().format("%.1f") + " m");
        } else if (id == :vibe) {
            Storage.setValue("vibe", (item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (id == :unit) {
            Storage.setValue("kmh", !Cfg.kmh());
            item.setSubLabel(Cfg.kmh() ? "km/h" : "nudos");
        } else if (id == :cal) {
            Cfg.cycleCal();
            item.setSubLabel(Cfg.cal() + " %");
        } else if (id == :pbs) {
            WatchUi.pushView(new RecordsView(), new WatchUi.BehaviorDelegate(), WatchUi.SLIDE_LEFT);
        }
        WatchUi.requestUpdate();
    }
}

class RecordsView extends WatchUi.View {
    function initialize() { View.initialize(); }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth(), h = dc.getHeight(), cx = w / 2;
        var CV = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.12, Graphics.FONT_XTINY, "RECORDS", CV);
        var labels = ["Altura", "Aire", "Distancia", "Velocidad"];
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w * 0.62, h * 0.25, Graphics.FONT_XTINY, "Kite", CV);
        dc.drawText(w * 0.84, h * 0.25, Graphics.FONT_XTINY, "Wing", CV);
        for (var k = 0; k < 2; k++) {
            var p = Cfg.pb(k);
            var vals = [Fmt.dm(p["h"] as Number) + "m", Fmt.dm(p["a"] as Number) + "s",
                        p["d"] + "m", Fmt.spd((p["v"] as Number) / 10.0)];
            for (var i = 0; i < 4; i++) {
                var y = h * (0.38 + 0.13 * i);
                if (k == 0) {
                    dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
                    dc.drawText(w * 0.28, y, Graphics.FONT_XTINY, labels[i], CV);
                }
                dc.setColor(k == 0 ? Graphics.COLOR_BLUE : Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
                dc.drawText(w * (k == 0 ? 0.62 : 0.84), y, Graphics.FONT_TINY, vals[i], CV);
            }
        }
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.90, Graphics.FONT_XTINY, Fmt.unit(), CV);
    }
}
