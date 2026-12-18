package dev.notecaller.launchertest;

import android.app.Instrumentation;
import android.app.Activity;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.MotionEvent;
import android.graphics.Bitmap;
import android.graphics.Rect;
import android.view.PixelCopy;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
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
    public static class Home extends Activity {}
    private static final String APP = "com.notecaller.app";
    private static final String TITLE = "Sample note ";

    // This instrumentation runs separately, before any widget is bound.
    public static class Seed extends Instrumentation {
        @Override public void onCreate(Bundle args) {
            if ("inspect".equals(args.getString("mode"))) {
                android.content.SharedPreferences prefs = getTargetContext()
                        .getSharedPreferences("HomeWidgetPreferences", 0);
                Bundle state = new Bundle();
                state.putString("savedTab", prefs.getString("widget_tab", "none"));
                state.putInt("savedPage", prefs.getInt("widget_page_past", 0));
                finish(-1, state);
                return;
            }
            StringBuilder active = new StringBuilder(), past = new StringBuilder();
            long now = System.currentTimeMillis();
            for (int i = 1; i <= 25; i++) {
                if (i > 1) { active.append(','); past.append(','); }
                long offset = i * 86400000L;
                active.append("{\"id\":\"a").append(i).append("\",\"title\":\"")
                        .append(TITLE).append(i).append("\",\"alarmEpochMs\":").append(now + offset).append("}");
                past.append("{\"id\":\"p").append(i).append("\",\"title\":\"History ")
                        .append(i).append("\",\"alarmEpochMs\":").append(now - offset).append("}");
            }
            boolean ok = getTargetContext().getSharedPreferences("FlutterSharedPreferences", 0)
                    .edit().putBoolean("flutter.premium_unlocked", true).commit()
                    && getTargetContext().getSharedPreferences("HomeWidgetPreferences", 0).edit()
                    .putBoolean("premium_unlocked", true)
                    .putString("privacy_widget_mode", "full")
                    .putString("widget_tab", "active")
                    .putString("widget_snapshot_v2", "{\"active\":[" + active + "],\"past\":[" + past + "]}")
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

    private Activity home;
    private android.content.res.Resources resources;
    private View find(String name) {
        return view.findViewById(resources.getIdentifier(name, "id", APP));
    }

    private void await(java.util.function.BooleanSupplier condition, String expected) {
        long until = SystemClock.elapsedRealtime() + 12000;
        boolean[] found = {false};
        do {
            SystemClock.sleep(120);
            runOnMainSync(() -> found[0] = condition.getAsBoolean());
            if (found[0]) return;
        } while (SystemClock.elapsedRealtime() < until);
        runOnMainSync(() -> {
            labels.setLength(0);
            inspect(view);
        });
        throw new AssertionError("Missing " + expected + " actual: " + labels);
    }

    private void tap(String name) {
        String hit = name.startsWith("widget_tab_") ? name + "_text" : name;
        tap(name, hit);
    }

    private void tap(String name, String hit) {
        await(() -> home.hasWindowFocus() && view.isLaidOut() && !view.isLayoutRequested()
                && find(name) != null && find(name).isShown() && find(name).hasOnClickListeners()
                && find(name).getWidth() > 0, name);
        runOnMainSync(() -> {
            View target = find(hit);
            android.util.Log.i("WidgetTapTest", "Tapping " + name + " title=" + firstTitle());
            int[] xy = new int[2];
            target.getLocationInWindow(xy);
            long t = SystemClock.uptimeMillis();
            for (int action : new int[]{MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP}) {
                MotionEvent e = MotionEvent.obtain(t, t + action * 40, action,
                        xy[0] + target.getWidth() / 2f, xy[1] + target.getHeight() / 2f, 0);
                boolean handled = home.dispatchTouchEvent(e);
                android.util.Log.i("WidgetTapTest", name + " handled=" + handled + " at "
                        + e.getX() + "," + e.getY() + " focused=" + home.hasWindowFocus());
                e.recycle();
            }
        });
    }

    private String firstTitle() {
        TextView title = (TextView) find("widget_slot_0_title");
        return title != null && title.isShown() ? title.getText().toString() : "";
    }

    private long slowest = 0;
    private boolean singleSize = true;
    // Read the actual host window, not just the RemoteViews text model. Only
    // the synthetic first title is sampled and no screenshot leaves memory.
    private int titlePixels() throws Exception {
        Bitmap sample = Bitmap.createBitmap(160, 24, Bitmap.Config.ARGB_8888);
        CountDownLatch done = new CountDownLatch(1);
        int[] status = {-1};
        runOnMainSync(() -> {
            View title = find("widget_slot_0_title");
            int[] xy = new int[2];
            title.getLocationInWindow(xy);
            Rect bounds = new Rect(xy[0], xy[1], xy[0] + title.getWidth(), xy[1] + title.getHeight());
            PixelCopy.request(home.getWindow(), bounds, sample, result -> {
                status[0] = result;
                done.countDown();
            }, home.getWindow().getDecorView().getHandler());
        });
        if (!done.await(3, TimeUnit.SECONDS) || status[0] != PixelCopy.SUCCESS) {
            throw new AssertionError("Host title capture failed: " + status[0]);
        }
        int[] pixels = new int[sample.getWidth() * sample.getHeight()];
        sample.getPixels(pixels, 0, sample.getWidth(), 0, 0, sample.getWidth(), sample.getHeight());
        sample.recycle();
        return java.util.Arrays.hashCode(pixels);
    }

    private void changePage(String control, String prefix, String page) throws Exception {
        await(() -> home.hasWindowFocus() && find("widget_slot_0_title") != null
                && find("widget_slot_0_title").getHeight() > 0, "rendered title");
        int before = titlePixels();
        String[] old = {""};
        View[] previousTitle = new View[1];
        runOnMainSync(() -> {
            old[0] = firstTitle();
            previousTitle[0] = find("widget_slot_0_title");
        });
        long start = SystemClock.elapsedRealtime();
        tap(control);
        await(() -> {
            TextView indicator = (TextView) find("widget_page_indicator");
            return home.hasWindowFocus()
                    && (!singleSize || find("widget_slot_0_title") == previousTitle[0])
                    && !old[0].equals(firstTitle()) && firstTitle().startsWith(prefix)
                    && indicator != null && indicator.isShown()
                    && indicator.getText().toString().startsWith(page + " / ");
        }, control + " did not repaint the same widget on page " + page);
        while (titlePixels() == before) {
            if (SystemClock.elapsedRealtime() - start > 2500) {
                throw new AssertionError("Saved selection did not reach the window: " + control);
            }
            SystemClock.sleep(40);
        }
        slowest = Math.max(slowest, SystemClock.elapsedRealtime() - start);
        if (slowest > 2500) throw new AssertionError("Delayed widget update: " + slowest + " ms");
    }

    private void checkTaps(AppWidgetHost host, AppWidgetManager manager) throws Exception {
        changePage("widget_tab_past", "History ", "1");
        // Allow the deferred host refresh to run. It must not reset the tab.
        SystemClock.sleep(550);
        await(() -> firstTitle().startsWith("History "), "persistent Past selection");
        changePage("widget_page_next", "History ", "2");
        changePage("widget_page_prev", "History ", "1");
        changePage("widget_tab_active", TITLE, "1");
        changePage("widget_page_next", TITLE, "2");
        changePage("widget_page_prev", TITLE, "1");
        tap("widget_layout_toggle");
        await(() -> home.hasWindowFocus() && firstTitle().startsWith(TITLE)
                && !find("widget_slot_1").isShown()
                && find("widget_slot_0").getWidth() > view.getWidth() * 0.75
                && ((TextView) find("widget_slot_2_title")).getText().toString().equals(TITLE + "2"),
                "full-width list with consecutive notes");
        changePage("widget_page_next", TITLE + "4", "2");
        changePage("widget_page_prev", TITLE + "1", "1");
        changePage("widget_tab_past", "History ", "1");
        changePage("widget_tab_active", TITLE, "1");
        tap("widget_layout_toggle");
        await(() -> home.hasWindowFocus() && firstTitle().startsWith(TITLE)
                && find("widget_slot_1").isShown()
                && find("widget_slot_0").getWidth() < view.getWidth() / 2
                && ((TextView) find("widget_slot_1_title")).getText().toString().equals(TITLE + "2"),
                "two-column grid with consecutive notes");
        changePage("widget_page_prev", TITLE + "25", "5");
        await(() -> !find("widget_slot_1").isShown() && !find("widget_grid_row_1").isShown(),
                "last page must hide previous notes");
        changePage("widget_page_next", TITLE + "1", "1");
        android.util.Log.i("WidgetTapTest", "Tabs, list and grid OK");
        checkShortenedHeightNoClip(manager);

        int quick = host.allocateAppWidgetId();
        ComponentName provider = new ComponentName(APP, APP + ".NaturalNoteWidgetProvider");
        if (!manager.bindAppWidgetIdIfAllowed(quick, provider, new Bundle())) {
            throw new AssertionError("Cannot bind quick widget");
        }
        runOnMainSync(() -> {
            view = host.createView(home, quick, manager.getAppWidgetInfo(quick));
            place(80, 80);
        });
        configure(manager, quick);
        tap("natural_note_widget_button", "natural_note_widget_icon");
        awaitQuickNote("cold");
        // Dismiss the keyboard and dialog without destroying MainActivity.
        for (int i = 0; i < 2 && quickNoteVisible(); i++) {
            getUiAutomation().performGlobalAction(
                    android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK);
            SystemClock.sleep(750);
        }
        if (quickNoteVisible()) throw new AssertionError("Quick Note did not close");
        // Bring this same widget host to the foreground with the app still running.
        String command = "am start -W -f 0x10020000 -n dev.notecaller.launchertest/.LauncherTest$Home";
        try (java.io.InputStream stream = new android.os.ParcelFileDescriptor.AutoCloseInputStream(
                getUiAutomation().executeShellCommand(command))) {
            while (stream.read() != -1) { }
        }
        tap("natural_note_widget_button", "natural_note_widget_icon");
        awaitQuickNote("warm");
    }

    private boolean quickNoteVisible() {
        StringBuilder screen = new StringBuilder();
        describe(getUiAutomation().getRootInActiveWindow(), screen);
        return screen.indexOf("Show reminder info") >= 0;
    }

    private void awaitQuickNote(String launch) {
        long deadline = SystemClock.elapsedRealtime() + 45000;
        StringBuilder screen = new StringBuilder();
        while (SystemClock.elapsedRealtime() < deadline) {
            SystemClock.sleep(350);
            AccessibilityNodeInfo root = getUiAutomation().getRootInActiveWindow();
            screen.setLength(0);
            describe(root, screen);
            // Flutter exposes virtual nodes. Android's indexed text search can
            // miss their content descriptions even when the dialog is visible.
            if (screen.indexOf(APP + "|") == 0 && screen.indexOf("Quick Note") >= 0
                    && screen.indexOf("Show reminder info") >= 0) return;
        }
        throw new AssertionError(launch + " first tap did not open Quick Note: " + screen);
    }

    private int topInHost(View child) {
        int[] hostLoc = new int[2];
        int[] childLoc = new int[2];
        view.getLocationOnScreen(hostLoc);
        child.getLocationOnScreen(childLoc);
        return childLoc[1] - hostLoc[1];
    }

    private int bottomInHost(View child) {
        return topInHost(child) + child.getHeight();
    }

    private void resizeContent(int widthDp, int heightDp) {
        float density = home.getResources().getDisplayMetrics().density;
        android.view.ViewGroup.LayoutParams lp = view.getLayoutParams();
        lp.width = Math.round(widthDp * density) + view.getPaddingLeft() + view.getPaddingRight();
        lp.height = Math.round(heightDp * density) + view.getPaddingTop() + view.getPaddingBottom();
        view.setLayoutParams(lp);
    }

    private void checkShortenedHeightNoClip(AppWidgetManager manager) throws Exception {
        // Navigation above exercised a single RemoteViews, like the legacy launcher.
        Bundle sizes = manager.getAppWidgetOptions(view.getAppWidgetId());
        sizes.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 317);
        sizes.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 317);
        manager.updateAppWidgetOptions(view.getAppWidgetId(), sizes);
        runOnMainSync(() -> resizeContent(345, 317));
        await(() -> {
            TextView indicator = (TextView) find("widget_page_indicator");
            return indicator != null && "1 / 7".equals(indicator.getText().toString());
        }, "single-size host should update capacity on resize");
        changePage("widget_page_next", TITLE + "5", "2");
        changePage("widget_page_prev", TITLE + "1", "1");

        // Switch this same widget to a host that advertises multiple sizes.
        singleSize = false;
        sizes.putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 400);
        sizes.putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 400);
        sizes.putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES,
                new java.util.ArrayList<>(java.util.Arrays.asList(
                        new android.util.SizeF(345, 400), new android.util.SizeF(345, 317),
                        new android.util.SizeF(345, 240))));
        manager.updateAppWidgetOptions(view.getAppWidgetId(), sizes);
        runOnMainSync(() -> resizeContent(345, 317));
        await(() -> {
            View row1 = find("widget_grid_row_1");
            View row2 = find("widget_grid_row_2");
            View pager = find("widget_pagination_bar");
            TextView indicator = (TextView) find("widget_page_indicator");
            return home.hasWindowFocus()
                    && row1 != null && row1.isShown()
                    && (row2 == null || !row2.isShown())
                    && pager != null && pager.isShown()
                    && indicator != null && "1 / 7".equals(indicator.getText().toString())
                    && bottomInHost(row1) <= topInHost(pager)
                    && bottomInHost(pager) <= view.getHeight() - view.getPaddingBottom();
        }, "shortened 317dp host must show 2 uncut rows + pager 1 / 7");
        changePage("widget_page_next", TITLE + "5", "2");
        changePage("widget_page_prev", TITLE + "1", "1");

        runOnMainSync(() -> resizeContent(345, 240));
        await(() -> {
            View row0 = find("widget_grid_row_0");
            View row1 = find("widget_grid_row_1");
            View pager = find("widget_pagination_bar");
            TextView indicator = (TextView) find("widget_page_indicator");
            return home.hasWindowFocus()
                    && row0 != null && row0.isShown()
                    && (row1 == null || !row1.isShown())
                    && pager != null && pager.isShown()
                    && indicator != null && "1 / 13".equals(indicator.getText().toString())
                    && bottomInHost(row0) <= topInHost(pager)
                    && bottomInHost(pager) <= view.getHeight() - view.getPaddingBottom();
        }, "shortened 240dp host must show 1 uncut row + pager 1 / 13");
        changePage("widget_page_next", TITLE + "3", "2");
        android.util.Log.i("WidgetTapTest", "Shortened heights 317dp and 240dp no-clip OK");
    }

    private void describe(AccessibilityNodeInfo node, StringBuilder screen) {
        if (node == null || screen.length() > 600) return;
        if (screen.length() == 0) screen.append(node.getPackageName()).append('|');
        if (node.getText() != null) screen.append(node.getText()).append('|');
        if (node.getContentDescription() != null) screen.append(node.getContentDescription()).append('|');
        for (int i = 0; i < node.getChildCount(); i++) describe(node.getChild(i), screen);
    }

    private void place(int width, int height) {
        float density = home.getResources().getDisplayMetrics().density;
        home.setContentView(view, new android.widget.FrameLayout.LayoutParams(
                Math.round(width * density), Math.round(height * density), android.view.Gravity.CENTER));
    }

    private void configure(AppWidgetManager manager, int id) {
        ComponentName config = manager.getAppWidgetInfo(id).configure;
        if (config != null) runOnMainSync(() -> home.startActivity(
                new Intent(AppWidgetManager.ACTION_APPWIDGET_CONFIGURE)
                        .setComponent(config).putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)));
    }

    @Override public void onStart() {
        Context ctx = getTargetContext();
        AppWidgetManager manager = AppWidgetManager.getInstance(ctx);
        AppWidgetHost host = new AppWidgetHost(ctx, 1234);
        Bundle result = new Bundle();
        boolean shown = false;
        try {
            home = startActivitySync(new Intent(ctx, Home.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            resources = ctx.getPackageManager().getResourcesForApplication(APP);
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
                view = host.createView(home, id, manager.getAppWidgetInfo(id));
                place(345, 400);
            });
            ComponentName config = manager.getAppWidgetInfo(id).configure;
            configure(manager, id);
            long deadline = SystemClock.elapsedRealtime() + 10000;
            do {
                SystemClock.sleep(150);
                runOnMainSync(() -> {
                    labels.setLength(0);
                    count = 0;
                    inspect(view);
                });
                shown = locked ? labels.toString().contains("Premium") && labels.indexOf(TITLE) < 0
                        : labels.toString().contains(TITLE);
            } while (!shown && SystemClock.elapsedRealtime() < deadline);
            result.putString("host", "setup=" + config + " views=" + count + " text=" + labels);
            if (shown && !locked) {
                checkTaps(host, manager);
                result.putString("clicks", "25+25 notes, tabs and pages (PixelCopy), list, grid, shortened height no-clip and cold/warm Quick Note OK. Slowest tab/page: " + slowest + " ms");
            }
        } catch (Throwable e) {
            shown = false;
            result.putString("host", android.util.Log.getStackTraceString(e));
        } finally {
            if (home != null) runOnMainSync(home::finish);
            host.stopListening();
            host.deleteHost();
        }
        finish(shown ? -1 : 0, result);
    }
}
