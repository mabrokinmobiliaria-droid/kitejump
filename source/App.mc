import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class KiteJumpApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }

    function onStart(state as Dictionary?) as Void {}

    // Si se cierra la app grabando, guarda la sesión para no perderla
    function onStop(state as Dictionary?) as Void {
        var r = gRecorder;
        if (r != null && r.hasSession()) { r.save(); }
    }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        var m = new WatchUi.Menu2({:title => "KiteJump"});
        m.addItem(new WatchUi.MenuItem("Kitesurf", "Registrar saltos", :kite, {}));
        m.addItem(new WatchUi.MenuItem("Wingfoil", "Registrar saltos", :wing, {}));
        m.addItem(new WatchUi.MenuItem("Viento", "Spots", :wind, {}));
        m.addItem(new WatchUi.MenuItem("Historial", "Sesiones", :history, {}));
        m.addItem(new WatchUi.MenuItem("Ajustes", "Avisos, unidades, récords", :settings, {}));
        return [m, new MainMenuDelegate()];
    }
}

class MainMenuDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() { Menu2InputDelegate.initialize(); }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id == :kite || id == :wing) {
            var r = new Recorder(id == :kite ? KIND_KITE : KIND_WING);
            var v = new RecordView(r);
            WatchUi.pushView(v, new RecordDelegate(r, v), WatchUi.SLIDE_LEFT);
        } else if (id == :wind) {
            WatchUi.pushView(Wind.regionMenu(), new RegionDelegate(), WatchUi.SLIDE_LEFT);
        } else if (id == :history) {
            WatchUi.pushView(History.buildMenu(), new HistoryDelegate(), WatchUi.SLIDE_LEFT);
        } else if (id == :settings) {
            WatchUi.pushView(Cfg.buildMenu(), new SettingsDelegate(), WatchUi.SLIDE_LEFT);
        }
    }
}
