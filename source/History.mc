import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

// Historial guardado en el propio reloj (Application.Storage), sin internet.
module History {
    const MAX_SESSIONS = 40;

    function keys() as Array<String> {
        var idx = Storage.getValue("idx");
        return idx == null ? [] as Array<String> : idx as Array<String>;
    }

    function store(s as Dictionary) as Void {
        var idx = keys();
        var key = "s" + s["t"];
        Storage.setValue(key, s as Application.PropertyValueType);
        idx.add(key);
        while (idx.size() > MAX_SESSIONS) {
            Storage.deleteValue(idx[0]);
            idx = idx.slice(1, null);
        }
        Storage.setValue("idx", idx as Application.PropertyValueType);
    }

    function load(key as String) as Dictionary? {
        return Storage.getValue(key) as Dictionary?;
    }

    function remove(key as String) as Void {
        Storage.deleteValue(key);
        var idx = keys();
        idx.remove(key);
        Storage.setValue("idx", idx as Application.PropertyValueType);
    }

    function dateLabel(epoch as Number) as String {
        var g = Gregorian.info(new Time.Moment(epoch), Time.FORMAT_SHORT);
        return Lang.format("$1$/$2$ $3$:$4$",
            [g.day, g.month, g.hour.format("%02d"), g.min.format("%02d")]);
    }

    function buildMenu() as WatchUi.Menu2 {
        var m = new WatchUi.Menu2({:title => "Historial"});
        var idx = keys();
        if (idx.size() == 0) {
            m.addItem(new WatchUi.MenuItem("Sin sesiones", "Sal al agua!", :none, {}));
            return m;
        }
        for (var i = idx.size() - 1; i >= 0; i--) {
            var s = load(idx[i]);
            if (s == null) { continue; }
            var sport = s["k"] == KIND_KITE ? "Kite" : "Wing";
            m.addItem(new WatchUi.MenuItem(
                sport + " " + dateLabel(s["t"] as Number),
                s["n"] + " saltos · máx " + Fmt.dm(s["mh"] as Number) + " m",
                idx[i], {}));
        }
        return m;
    }
}

class HistoryDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (!(id instanceof String)) { return; }
        var s = History.load(id as String);
        if (s != null) {
            var v = new SessionView(id as String, s);
            WatchUi.pushView(v, new SessionDelegate(id as String, v), WatchUi.SLIDE_LEFT);
        }
    }
}

// Sesión guardada: 0 resumen · 1 mapa · 2 estadísticas (UP/DOWN)
class SessionView extends WatchUi.View {
    private var _s as Dictionary;
    private var _key as String;
    var page as Number = 0;

    function initialize(key as String, s as Dictionary) {
        View.initialize();
        _key = key;
        _s = s;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth(), h = dc.getHeight(), cx = w / 2;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        if (History.load(_key) == null) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, "Sesión borrada", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            return;
        }
        var kite = _s["k"] == KIND_KITE;
        if (page == 1) {
            var tr = _s["tr"];
            Draw.map(dc, tr != null ? tr as Array<Number> : [] as Array<Number>, _s["j"] as Array?,
                kite ? Graphics.COLOR_BLUE : Graphics.COLOR_GREEN, false);
            return;
        }
        if (page == 2) { Draw.stats(dc, _s); return; }
        dc.setColor(kite ? Graphics.COLOR_BLUE : Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.10, Graphics.FONT_XTINY,
            (kite ? "KITE " : "WING ") + History.dateLabel(_s["t"] as Number), Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - w * 0.2, h * 0.20, Graphics.FONT_NUMBER_MEDIUM, "" + _s["n"], Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + w * 0.2, h * 0.20, Graphics.FONT_NUMBER_MEDIUM, Fmt.dm(_s["mh"] as Number), Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx - w * 0.2, h * 0.42, Graphics.FONT_XTINY, "saltos", Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(cx + w * 0.2, h * 0.42, Graphics.FONT_XTINY, "máx m", Graphics.TEXT_JUSTIFY_CENTER);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        var vm = _s["vm"] != null ? _s["vm"] as Number : 0;
        var va = _s["va"] != null ? _s["va"] as Number : 0;
        var dist = _s["km"] != null ? _s["km"] as Number : 0;
        dc.drawText(cx, h * 0.52, Graphics.FONT_TINY,
            "Aire " + Fmt.dm(_s["ma"] as Number) + " s  ·  " + Fmt.dur(_s["d"] as Number), Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(cx, h * 0.63, Graphics.FONT_TINY,
            "Vel " + Fmt.spd(vm / 10.0) + " / " + Fmt.spd(va / 10.0) + " " + Fmt.unitShort(), Graphics.TEXT_JUSTIFY_CENTER);

        // Top 3 saltos
        var j = _s["j"] as Array<Array<Number>>?;
        var top = "";
        if (j != null && j.size() > 0) {
            var hs = [] as Array<Number>;
            for (var i = 0; i < j.size(); i++) { hs.add(j[i][0]); }
            for (var r = 0; r < 3 && hs.size() > 0; r++) {
                var bi = 0;
                for (var i = 1; i < hs.size(); i++) { if (hs[i] > hs[bi]) { bi = i; } }
                top += (r > 0 ? "  " : "") + Fmt.dm(hs[bi]);
                hs.remove(hs[bi]);
            }
        }
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.74, Graphics.FONT_XTINY,
            (dist / 10.0).format("%.1f") + " km" + (top.length() > 0 ? "  ·  Top " + top : ""), Graphics.TEXT_JUSTIFY_CENTER);
        var dx = _s["dx"] != null ? _s["dx"] as Number : 0;
        var hr = _s["hr"] != null ? _s["hr"] as Number : 0;
        dc.drawText(cx, h * 0.83, Graphics.FONT_XTINY,
            "Largo " + dx + " m" + (hr > 0 ? "  ·  FC " + hr : ""), Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.92, Graphics.FONT_XTINY, "DOWN: mapa", Graphics.TEXT_JUSTIFY_CENTER);
    }
}

class SessionDelegate extends WatchUi.BehaviorDelegate {
    private var _key as String;
    private var _v as SessionView;
    function initialize(key as String, v as SessionView) { BehaviorDelegate.initialize(); _key = key; _v = v; }

    function onNextPage() as Boolean { _v.page = (_v.page + 1) % 3; WatchUi.requestUpdate(); return true; }
    function onPreviousPage() as Boolean { _v.page = (_v.page + 2) % 3; WatchUi.requestUpdate(); return true; }

    function onMenu() as Boolean {
        WatchUi.pushView(new WatchUi.Confirmation("¿Borrar sesión?"),
            new DeleteConfirmDelegate(_key), WatchUi.SLIDE_IMMEDIATE);
        return true;
    }
}

class DeleteConfirmDelegate extends WatchUi.ConfirmationDelegate {
    private var _key as String;
    function initialize(key as String) { ConfirmationDelegate.initialize(); _key = key; }

    function onResponse(r as WatchUi.Confirm) as Boolean {
        if (r == WatchUi.CONFIRM_YES) {
            History.remove(_key);
        }
        return true;
    }
}

module Fmt {
    function dm(v as Number) as String { return (v / 10.0).format("%.1f"); }
    function kn(ms as Float) as String { return (ms * 1.94384).format("%.0f"); }
    // Velocidad en la unidad elegida en Ajustes
    function spd(ms as Float) as String { return (ms * (Cfg.kmh() ? 3.6 : 1.94384)).format("%.0f"); }
    function unit() as String { return Cfg.kmh() ? "km/h" : "nudos"; }
    function unitShort() as String { return Cfg.kmh() ? "km/h" : "kn"; }
    function dur(s as Number) as String {
        var hh = s / 3600, mm = (s % 3600) / 60;
        return hh > 0 ? hh + "h" + mm.format("%02d") : mm + " min";
    }
    function clock(s as Number) as String {
        return Lang.format("$1$:$2$:$3$", [s / 3600, ((s % 3600) / 60).format("%02d"), (s % 60).format("%02d")]);
    }
}
