package dev.notecaller.launchertest;

import android.app.Instrumentation;
import android.appwidget.AppWidgetHost;
import android.appwidget.AppWidgetHostView;
import android.appwidget.AppWidgetManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;

/** Test-only APK. The reader runs in a different package/UID from the release widget. */
public class LauncherTest extends Instrumentation {
    private static final String APP = "com.notecaller.app";
    private static final String TITLE = "Launcher test note";

    // This instrumentation runs separately, before any widget is bound.
    public static class Seed extends Instrumentation {
        @Override public void onCreate(Bundle args) {
            String row = "{\"id\":\"test\",\"title\":\"" + TITLE + "\",\"alarmEpochMs\":"
                    + (System.currentTimeMillis() + 86400000L) + "}";
            boolean ok = getTargetContext().getSharedPreferences("HomeWidgetPreferences", 0).edit()
                    .putBoolean("premium_unlocked", true)
                    .putString("privacy_widget_mode", "full")
                    .putString("widget_tab", "active")
                    .putString("widget_snapshot_v2", "{\"active\":[" + row + "],\"past\":[]}")
                    .commit();
            finish(ok ? -1 : 0, new Bundle());
        }
    }

    private boolean locked;

    @Override public void onCreate(Bundle args) {
        locked = "locked".equals(args.getString("state"));
        start();
    }

    private AppWidgetHostView view;
    private final StringBuilder labels = new StringBuilder();
    private int count;
    private void inspect(View v) {
        count++;
        if (v.getVisibility() != View.VISIBLE) return;
        if (v instanceof TextView) labels.append(((TextView) v).getText()).append('|');
        if (v instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) v;
            for (int i = 0; i < group.getChildCount(); i++) inspect(group.getChildAt(i));
        }
    }

    @Override public void onStart() {
        Context ctx = getTargetContext();
        AppWidgetManager manager = AppWidgetManager.getInstance(ctx);
        AppWidgetHost host = new AppWidgetHost(ctx, 1234);
        Bundle result = new Bundle();
        boolean shown = false;
        try {
            int id = host.allocateAppWidgetId();
            ComponentName provider = new ComponentName(APP, APP + ".HomeNoteWidgetProvider");
            Bundle size = new Bundle();
            size.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 345);
            size.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 400);
            size.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 345);
            size.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 400);
            if (!manager.bindAppWidgetIdIfAllowed(id, provider, size)) {
                throw new AssertionError("AppWidgetManager refused bind");
            }
            runOnMainSync(() -> {
                host.startListening();
                view = host.createView(ctx, id, manager.getAppWidgetInfo(id));
            });
            ComponentName config = manager.getAppWidgetInfo(id).configure;
            if (config != null) {
                ctx.startActivity(new Intent(AppWidgetManager.ACTION_APPWIDGET_CONFIGURE)
                        .setComponent(config)
                        .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            }
            long deadline = SystemClock.elapsedRealtime() + 10000;
            do {
                SystemClock.sleep(150);
                runOnMainSync(() -> {
                    int w = (int) (345 * ctx.getResources().getDisplayMetrics().density);
                    int h = (int) (400 * ctx.getResources().getDisplayMetrics().density);
                    view.measure(View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
                            View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY));
                    view.layout(0, 0, w, h);
                    labels.setLength(0);
                    count = 0;
                    inspect(view);
                });
                shown = locked ? labels.toString().contains("Premium") && labels.indexOf(TITLE) < 0
                        : labels.toString().contains(TITLE);
            } while (!shown && SystemClock.elapsedRealtime() < deadline);
            result.putString("host", "setup=" + config + " views=" + count + " text=" + labels);
        } catch (Throwable e) {
            result.putString("host", android.util.Log.getStackTraceString(e));
        } finally {
            host.stopListening();
            host.deleteHost();
        }
        finish(shown ? -1 : 0, result);
    }
}
