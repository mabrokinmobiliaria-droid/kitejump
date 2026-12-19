import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

// Viento en spots fijos con Open-Meteo (gratis, sin cuenta).
// Usa la conexión Bluetooth del reloj con el móvil (app Garmin Connect).
module Wind {
    // [región, nombre, lat, lon]
    const SPOTS = [
        ["Melilla", "Hipódromo", 35.2830, -2.9370],
        ["Melilla", "Los Cárabos", 35.2990, -2.9470],
        ["Málaga", "Guadalhorce", 36.6690, -4.4480],
        ["Málaga", "Torre del Mar", 36.7370, -4.0920],
        ["Málaga", "Fuengirola", 36.5420, -4.6180],
        ["Granada", "Playa Granada", 36.7190, -3.5520],
        ["Granada", "Motril Poniente", 36.7170, -3.5280],
        ["Granada", "La Herradura", 36.7320, -3.7400],
        ["Cádiz", "Tarifa Los Lances", 36.0300, -5.6250],
        ["Cádiz", "Valdevaqueros", 36.0680, -5.6950],
        ["Cádiz", "El Palmar", 36.2350, -6.0700],
        ["Cádiz", "Sta. María del Mar", 36.5240, -6.2880]
    ];
    const REGIONS = ["Melilla", "Málaga", "Granada", "Cádiz"];

    function regionMenu() as WatchUi.Menu2 {
        var m = new WatchUi.Menu2({:title => "Viento"});
        for (var i = 0; i < REGIONS.size(); i++) {
            m.addItem(new WatchUi.MenuItem(REGIONS[i], null, i, {}));
        }
        return m;
    }

    function spotMenu(region as String) as WatchUi.Menu2 {
        var m = new WatchUi.Menu2({:title => region});
        for (var i = 0; i < SPOTS.size(); i++) {
            if (SPOTS[i][0].equals(region)) {
                m.addItem(new WatchUi.MenuItem(SPOTS[i][1] as String, null, i, {}));
            }
        }
        return m;
    }

    function cardinal(deg as Number) as String {
        var n = ["N", "NE", "E", "SE", "S", "SO", "O", "NO"];
        return n[((deg + 22.5) / 45).toNumber() % 8];
    }

    // Color según intensidad (nudos)
    function color(kn as Float) as Number {
        if (kn < 12) { return Graphics.COLOR_LT_GRAY; }
        if (kn < 25) { return Graphics.COLOR_GREEN; }
        if (kn < 33) { return Graphics.COLOR_ORANGE; }
        return Graphics.COLOR_RED;
    }

    function verdict(kn as Float) as String {
        if (kn < 12) { return "Flojo"; }
        if (kn < 25) { return "Navegable"; }
        if (kn < 33) { return "Fuerte"; }
        return "Muy fuerte";
    }
}

class RegionDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }
    function onSelect(item as WatchUi.MenuItem) as Void {
        var region = Wind.REGIONS[item.getId() as Number] as String;
        WatchUi.pushView(Wind.spotMenu(region), new SpotDelegate(), WatchUi.SLIDE_LEFT);
    }
}

class SpotDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }
    function onSelect(item as WatchUi.MenuItem) as Void {
        var v = new WindView(item.getId() as Number);
        WatchUi.pushView(v, new WindDelegate(v), WatchUi.SLIDE_LEFT);
    }
}

class WindView extends WatchUi.View {
    private var _spot as Array;
    private var _status as String = "Cargando...";
    private var _ok as Boolean = false;
    private var _avg as Float = 0.0;
    private var _gust as Float = 0.0;
    private var _dir as Number = 0;
    private var _time as String = "";
    private var _next as Array<Array> = []; // [hora, media, racha, dir]

    function initialize(i as Number) {
        View.initialize();
        _spot = Wind.SPOTS[i] as Array;
    }

    function onShow() as Void { fetch(); }

    function fetch() as Void {
        _status = "Cargando...";
        var fields = "wind_speed_10m,wind_gusts_10m,wind_direction_10m";
        Communications.makeWebRequest("https://api.open-meteo.com/v1/forecast", {
            "latitude" => _spot[2],
            "longitude" => _spot[3],
            "current" => fields,
            "hourly" => fields,
            "forecast_hours" => 5,
            "wind_speed_unit" => "kn",
            "timezone" => "auto"
        }, {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        }, method(:onResponse));
        WatchUi.requestUpdate();
    }

    function onResponse(code as Number, data as Dictionary or String or Null) as Void {
        if (code != 200 || !(data instanceof Dictionary)) {
            _ok = false;
            _status = (code == -104 || code == -2) ? "Sin móvil (Bluetooth)" : "Error " + code;
            WatchUi.requestUpdate();
            return;
        }
        var cur = data["current"] as Dictionary;
        _avg = (cur["wind_speed_10m"] as Numeric).toFloat();
        _gust = (cur["wind_gusts_10m"] as Numeric).toFloat();
        _dir = (cur["wind_direction_10m"] as Numeric).toNumber();
        _time = (cur["time"] as String).substring(11, 16);

        _next = [];
        var hr = data["hourly"] as Dictionary;
        var t = hr["time"] as Array, s = hr["wind_speed_10m"] as Array,
            g = hr["wind_gusts_10m"] as Array, d = hr["wind_direction_10m"] as Array;
        for (var i = 1; i < t.size() && _next.size() < 4; i++) {
            _next.add([(t[i] as String).substring(11, 13),
                (s[i] as Numeric).toFloat(), (g[i] as Numeric).toFloat(), (d[i] as Numeric).toNumber()]);
        }
        _ok = true;
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth(), h = dc.getHeight(), cx = w / 2;
        var CV = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_BLUE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.09, Graphics.FONT_XTINY, _spot[1] as String, CV);

        if (!_ok) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, _status, CV);
            dc.drawText(cx, h * 0.80, Graphics.FONT_XTINY, "START: reintentar", CV);
            return;
        }

        // Flecha: hacia dónde sopla (dirección meteorológica + 180°)
        drawArrow(dc, cx - w * 0.24, h * 0.33, w * 0.11, _dir + 180, Wind.color(_avg));

        dc.setColor(Wind.color(_avg), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + w * 0.10, h * 0.30, Graphics.FONT_NUMBER_HOT, _avg.format("%.0f"), CV);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + w * 0.10, h * 0.45, Graphics.FONT_XTINY,
            "kn · racha " + _gust.format("%.0f"), CV);
        dc.drawText(cx - w * 0.24, h * 0.48, Graphics.FONT_XTINY,
            Wind.cardinal(_dir) + " " + _dir + "°", CV);
        dc.setColor(Wind.color(_avg), Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.57, Graphics.FONT_TINY, Wind.verdict(_avg), CV);

        // Próximas horas
        var n = _next.size();
        for (var i = 0; i < n; i++) {
            var x = w * (0.2 + 0.6 * i / (n > 1 ? n - 1 : 1));
            var e = _next[i];
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, h * 0.68, Graphics.FONT_XTINY, e[0] + "h", CV);
            dc.setColor(Wind.color(e[1] as Float), Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, h * 0.77, Graphics.FONT_XTINY,
                (e[1] as Float).format("%.0f") + "/" + (e[2] as Float).format("%.0f"), CV);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x, h * 0.85, Graphics.FONT_XTINY, Wind.cardinal(e[3] as Number), CV);
        }
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.94, Graphics.FONT_XTINY, "Open-Meteo " + _time, CV);
    }

    private function drawArrow(dc as Graphics.Dc, x as Float, y as Float, r as Float, deg as Number, col as Number) as Void {
        var a = Math.toRadians(deg);
        var s = Math.sin(a), c = Math.cos(a);
        // punta, alas y cola (pantalla: y hacia abajo)
        var tip = [x + r * s, y - r * c];
        var l = [x + r * 0.6 * Math.sin(a + 2.5), y - r * 0.6 * Math.cos(a + 2.5)];
        var rr = [x + r * 0.6 * Math.sin(a - 2.5), y - r * 0.6 * Math.cos(a - 2.5)];
        var tail = [x - r * s, y + r * c];
        dc.setColor(col, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(3);
        dc.drawLine(tail[0], tail[1], tip[0], tip[1]);
        dc.fillPolygon([tip, l, rr]);
        dc.setPenWidth(1);
    }
}

class WindDelegate extends WatchUi.BehaviorDelegate {
    private var _v as WindView;
    function initialize(v as WindView) { BehaviorDelegate.initialize(); _v = v; }
    function onSelect() as Boolean { _v.fetch(); return true; }
}
