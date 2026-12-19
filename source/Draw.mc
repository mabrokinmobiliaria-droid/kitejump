import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// Dibujo compartido: mapa del recorrido y estadísticas de sesión.
module Draw {
    const SCALES = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000];

    // pts = [x0,y0,x1,y1...] en metros; jumps = [[h,a,d,v,x,y],...]
    function map(dc as Graphics.Dc, pts as Array<Number>, jumps as Array?, color as Number, live as Boolean) as Void {
        var w = dc.getWidth(), h = dc.getHeight(), cx = w / 2;
        var CV = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var n = pts.size() / 2;
        if (n < 2) {
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, h / 2, Graphics.FONT_SMALL, live ? "Esperando GPS..." : "Sin recorrido", CV);
            return;
        }
        var minX = pts[0], maxX = pts[0], minY = pts[1], maxY = pts[1];
        for (var i = 1; i < n; i++) {
            var x = pts[2 * i], y = pts[2 * i + 1];
            if (x < minX) { minX = x; } if (x > maxX) { maxX = x; }
            if (y < minY) { minY = y; } if (y > maxY) { maxY = y; }
        }
        var span = maxX - minX > maxY - minY ? maxX - minX : maxY - minY;
        if (span < 60) { span = 60; }
        var r = w * 0.36;                       // radio útil (pantalla redonda)
        var k = 2.0 * r / span;
        var mx = (minX + maxX) / 2.0, my = (minY + maxY) / 2.0;
        var cy = h * 0.52;

        // Recorrido
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(2);
        var px = cx + (pts[0] - mx) * k, py = cy - (pts[1] - my) * k;
        for (var i = 1; i < n; i++) {
            var qx = cx + (pts[2 * i] - mx) * k, qy = cy - (pts[2 * i + 1] - my) * k;
            dc.drawLine(px, py, qx, qy);
            px = qx; py = qy;
        }
        dc.setPenWidth(1);

        // Saltos (amarillo)
        if (jumps != null) {
            dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
            for (var i = 0; i < jumps.size(); i++) {
                var j = jumps[i] as Array<Number>;
                if (j.size() >= 6) { dc.fillCircle(cx + (j[4] - mx) * k, cy - (j[5] - my) * k, 3); }
            }
        }
        // Salida (verde) y llegada / posición actual (rojo / blanco)
        dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx + (pts[0] - mx) * k, cy - (pts[1] - my) * k, 5);
        dc.setColor(live ? Graphics.COLOR_WHITE : Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(px, py, live ? 6 : 5);
        if (live) {
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(px, py, 3);
        }

        // Norte y escala
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.07, Graphics.FONT_XTINY, "N", CV);
        var bar = SCALES[0];
        for (var i = 0; i < SCALES.size(); i++) { if (SCALES[i] <= span / 3) { bar = SCALES[i]; } }
        var bl = bar * k;
        var by = h * 0.92;
        dc.drawLine(cx - bl / 2, by, cx + bl / 2, by);
        dc.drawLine(cx - bl / 2, by - 4, cx - bl / 2, by + 1);
        dc.drawLine(cx + bl / 2, by - 4, cx + bl / 2, by + 1);
        dc.drawText(cx, by - 12, Graphics.FONT_XTINY, bar >= 1000 ? (bar / 1000) + " km" : bar + " m", CV);
    }

    // Estadísticas de una sesión guardada (diccionario de History)
    function stats(dc as Graphics.Dc, s as Dictionary) as Void {
        var w = dc.getWidth(), h = dc.getHeight(), cx = w / 2;
        var km = s["km"] != null ? (s["km"] as Number) / 10.0 : 0.0;
        var rl = s["rl"] != null ? s["rl"] as Number : 0;
        var rs = s["rs"] != null ? s["rs"] as Number : 0;
        var rsTxt = rs <= 0 ? "--" : rs < 60 ? rs + " s" : Fmt.dur(rs);
        var rows = [
            ["Distancia", km.format("%.1f") + " km"],
            ["Tiempo", Fmt.dur(s["d"] as Number)],
            ["Bordos", "" + (s["rn"] != null ? s["rn"] : 0)],
            ["Bordo + largo", rl >= 1000 ? (rl / 1000.0).format("%.2f") + " km" : rl + " m"],
            ["en", rsTxt],
            ["Lejos salida", (s["mf"] != null ? s["mf"] : 0) + " m"]
        ];
        for (var i = 0; i < rows.size(); i++) {
            var y = h * (0.20 + 0.115 * i);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx - 6, y, Graphics.FONT_XTINY, rows[i][0], Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx + 6, y, Graphics.FONT_TINY, rows[i][1], Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        // Salida -> llegada
        dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, h * 0.89, Graphics.FONT_XTINY,
            (s["sn"] != null ? s["sn"] : "--") + " > " + (s["en"] != null ? s["en"] : "--"),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Nombre del spot más cercano (< 3 km) o coordenadas
    function place(lat as Float, lon as Float) as String {
        var best = 3000.0, name = null;
        for (var i = 0; i < Wind.SPOTS.size(); i++) {
            var sp = Wind.SPOTS[i];
            var dy = ((sp[2] as Float) - lat) * 110540.0;
            var dx = ((sp[3] as Float) - lon) * 111320.0 * Math.cos(Math.toRadians(lat));
            var d = Math.sqrt(dx * dx + dy * dy);
            if (d < best) { best = d; name = sp[1] as String; }
        }
        if (name != null) { return name; }
        return lat.abs().format("%.3f") + (lat >= 0 ? "N " : "S ") + lon.abs().format("%.3f") + (lon >= 0 ? "E" : "O");
    }
}
