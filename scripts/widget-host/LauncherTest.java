package dev.notecaller.launchertest;

import android.app.Instrumentation;
import android.app.Activity;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.MotionEvent;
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
    private static final int GROUP_SIZE = 50;
    private static final int TOTAL_NOTES = GROUP_SIZE * 2;

    // This instrumentation runs separately, before any widget is bound.
    public static class Seed extends Instrumentation {
        private boolean inspectOnly;
        @Override public void onCreate(Bundle args) {
            inspectOnly = "inspect".equals(args.getString("mode"));
            start();
        }
        @Override public void onStart() {
            if (inspectOnly) {
                android.content.SharedPreferences prefs =
                    getTargetContext().getSharedPreferences("HomeWidgetPreferences", 0);
                Bundle report = new Bundle();
                report.putString("snapshot", "saved=" + prefs.getString("widget_snapshot_v2", "").contains(MARKER)
                    + " rev=" + prefs.getLong("widget_revision", 0));
                finish(-1, report);
                return;
            }
            StringBuilder active = new StringBuilder(), past = new StringBuilder();
            long now = System.currentTimeMillis();
            for (int i = 1; i <= GROUP_SIZE; i++) {
                if (i > 1) { active.append(','); past.append(','); }
                long offset = i * 86400000L;
                active.append("{\"id\":\"a").append(i).append("\",\"title\":\"")
                        .append(TITLE).append(i).append("\",\"alarmEpochMs\":").append(now + offset).append("}");
                past.append("{\"id\":\"p").append(i).append("\",\"title\":\"History ")
                        .append(i).append("\",\"alarmEpochMs\":").append(now - offset).append("}");
            }
            boolean ok = getTargetContext().getSharedPreferences("HomeWidgetPreferences", 0).edit()
                    .putString("privacy_widget_mode", "full")
                    .putString("widget_snapshot_v2", "{\"active\":[" + active + "],\"past\":[" + past + "]}")
                    .commit();
            finish(ok ? -1 : 0, new Bundle());
        }
    }

    private static final String MARKER = "WidgetFresh";
    private boolean firstInstall;

    @Override public void onCreate(Bundle args) {
        firstInstall = "empty".equals(args.getString("state"));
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
        return descendant(view, resources.getIdentifier(name, "id", APP));
    }

    // Adapter cells are RemoteViews namespaces. Look through each visible root.
    private View descendant(View root, int id) {
        if (root == null || id == 0) return null;
        if (root.getId() == id) return root;
        if (root instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) root;
            for (int i = 0; i < group.getChildCount(); ++i) {
                View match = descendant(group.getChildAt(i), id);
                if (match != null) return match;
            }
        }
        return null;
    }

    private void await(java.util.function.BooleanSupplier condition, String expected) {
        await(condition, expected, 12000);
    }

    private void await(java.util.function.BooleanSupplier condition, String expected, long timeout) {
        long until = SystemClock.elapsedRealtime() + timeout;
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
        tap(name, name);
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
        TextView title = (TextView) find("widget_item_title");
        return title != null && title.isShown() ? title.getText().toString() : "";
    }


    private AccessibilityNodeInfo control(AccessibilityNodeInfo node, String label) {
        if (node == null) return null;
        if (label == null ? node.isEditable() :
            label.contentEquals(String.valueOf(node.getContentDescription())) ||
            label.contentEquals(String.valueOf(node.getText()))) return node;
        for (int i = 0; i < node.getChildCount(); i++) {
            AccessibilityNodeInfo match = control(node.getChild(i), label);
            if (match != null) return match;
        }
        return null;
    }

    private boolean touch(AccessibilityNodeInfo node) {
        if (node == null || !node.isEnabled() || !node.isVisibleToUser()) return false;
        android.graphics.Rect bounds = new android.graphics.Rect();
        node.getBoundsInScreen(bounds);
        if (bounds.isEmpty()) return false;
        long down = SystemClock.uptimeMillis();
        for (int action : new int[]{MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP}) {
            MotionEvent event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action,
                bounds.exactCenterX(), bounds.exactCenterY(), 0);
            event.setSource(android.view.InputDevice.SOURCE_TOUCHSCREEN);
            try {
                if (!getUiAutomation().injectInputEvent(event, true)) return false;
            } finally {
                event.recycle();
            }
            SystemClock.sleep(80);
        }
        return true;
    }

    private void swipeDialog() throws Exception {
        android.util.DisplayMetrics metrics = home.getResources().getDisplayMetrics();
        int x = metrics.widthPixels / 2;
        String cmd = "input swipe " + x + " " + metrics.heightPixels * 2 / 3 +
            " " + x + " " + metrics.heightPixels / 3 + " 400";
        try (java.io.InputStream input = new android.os.ParcelFileDescriptor.AutoCloseInputStream(
                getUiAutomation().executeShellCommand(cmd))) {
            while (input.read() != -1) { }
        }
    }

    private void shell(String cmd) throws Exception {
        try (java.io.InputStream input = new android.os.ParcelFileDescriptor.AutoCloseInputStream(
                getUiAutomation().executeShellCommand(cmd))) {
            while (input.read() != -1) { }
        }
    }

    private void saveQuickNote() throws Exception {
        long until = SystemClock.elapsedRealtime() + 30000;
        boolean entered = false;
        int typeAttempts = 0;
        StringBuilder screen = new StringBuilder();
        do {
            SystemClock.sleep(350);
            AccessibilityNodeInfo root = getUiAutomation().getRootInActiveWindow();
            screen.setLength(0);
            describe(root, screen);
            if (root == null || !APP.contentEquals(String.valueOf(root.getPackageName()))) continue;
            AccessibilityNodeInfo node = control(root, entered ? "Save note" : null);
            if (node == null || !node.isVisibleToUser()) {
                if (entered && screen.indexOf("Schedule preview") >= 0) {
                    swipeDialog();
                }
                continue;
            }
            if (!entered) {
                if (!touch(node)) continue;
                SystemClock.sleep(550);
                // Android ACTION_SET_TEXT may change only the accessibility
                // node. Inject actual keys and require the parsed Flutter preview.
                CharSequence raw = node.getText();
                String current = raw == null ? "" : raw.toString();
                if (!MARKER.equals(current)) {
                    if (MARKER.startsWith(current)) {
                        shell("input text " + MARKER.substring(current.length()));
                    } else {
                        StringBuilder del = new StringBuilder("input keyevent 123");
                        int count = Math.min(current.length(), 32);
                        for (int i = 0; i < count; i++) {
                            del.append(" 67");
                        }
                        shell(del.toString());
                        shell("input text " + MARKER);
                    }
                }
                long typedUntil = SystemClock.elapsedRealtime() + 3000;
                boolean markerSeen = false;
                do {
                    screen.setLength(0);
                    describe(getUiAutomation().getRootInActiveWindow(), screen);
                    if (screen.indexOf(MARKER) >= 0) {
                        markerSeen = true;
                        break;
                    }
                    SystemClock.sleep(250);
                } while (SystemClock.elapsedRealtime() < typedUntil);
                if (markerSeen || ++typeAttempts >= 3) {
                    entered = true;
                    // The keyboard can obscure the bottom of the scrollable dialog.
                    for (android.view.accessibility.AccessibilityWindowInfo window :
                            getUiAutomation().getWindows()) {
                        if (window.getType() == android.view.accessibility.AccessibilityWindowInfo.TYPE_INPUT_METHOD) {
                            getUiAutomation().performGlobalAction(
                                android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK);
                            SystemClock.sleep(800);
                            break;
                        }
                    }
                }
            } else if (screen.indexOf(MARKER) >= 0 && screen.indexOf("Schedule preview") >= 0) {
                if (touch(node)) {
                    android.util.Log.i("WidgetFlow", "Save note tapped");
                    // A cold encrypted database and the first alarm can take
                    // longer than a launcher repaint on a translated arm64 APK.
                    long savedBy = SystemClock.elapsedRealtime() + 45000;
                    boolean declined = false;
                    do {
                        SystemClock.sleep(300);
                        screen.setLength(0);
                        AccessibilityNodeInfo current = getUiAutomation().getRootInActiveWindow();
                        describe(current, screen);
                        if (!declined) {
                            AccessibilityNodeInfo skip = control(current, "No thanks, save without supporting");
                            if (skip != null && skip.isVisibleToUser()) {
                                declined = touch(skip);
                            } else if (screen.indexOf("Support us") >= 0) {
                                swipeDialog();
                            }
                            continue;
                        }
                        if (screen.indexOf(APP + "|") == 0 && screen.indexOf("Show reminder info") < 0
                                && screen.indexOf(MARKER) >= 0) return;
                    } while (SystemClock.elapsedRealtime() < savedBy);
                    throw new AssertionError("Quick Note save did not finish: " + screen);
                }
            }
        } while (SystemClock.elapsedRealtime() < until);
        throw new AssertionError("Cannot save Quick Note: " + screen);
    }

    private void awaitGridScroll(int position, String expectedTitle) throws Exception {
        final android.widget.GridView[] scrolled = { null };
        await(() -> {
            View v = find("widget_notes_grid");
            if (!(v instanceof android.widget.GridView)) return false;
            android.widget.GridView grid = (android.widget.GridView) v;
            if (!grid.isAttachedToWindow() || !grid.isLaidOut() || grid.getChildCount() == 0) {
                return false;
            }
            if (grid.getAdapter() == null || grid.getNumColumns() != 2
                    || grid.getAdapter().getCount() != TOTAL_NOTES) {
                return false;
            }
            if (scrolled[0] != grid) {
                scrolled[0] = grid;
                grid.smoothScrollToPosition(position);
            }
            int first = grid.getFirstVisiblePosition();
            int last = grid.getLastVisiblePosition();
            if (position < first || position > last) return false;
            View cell = grid.getChildAt(position - first);
            if (cell == null) return false;
            TextView title = (TextView) descendant(cell,
                    resources.getIdentifier("widget_item_title", "id", APP));
            return title != null && title.getText().toString().equals(expectedTitle);
        }, "scroll to " + expectedTitle + " at index " + position, 20000);
    }

    private void checkTaps(AppWidgetHost host, AppWidgetManager manager) throws Exception {
        await(() -> find("widget_notes_grid") instanceof android.widget.GridView, "scrollable grid");
        await(() -> {
            android.widget.GridView grid = (android.widget.GridView) find("widget_notes_grid");
            return grid != null && grid.getAdapter() != null
                && grid.getNumColumns() == 2 && grid.getAdapter().getCount() == TOTAL_NOTES
                && find("widget_item_title") != null
                && ((TextView) find("widget_item_title")).getText().toString().equals(TITLE + "1");
        }, "two-column notes grid starts at Sample note 1");
        if (find("widget_tab_active") != null || find("widget_tab_past") != null
                || find("widget_page_next") != null || find("widget_page_prev") != null
                || find("widget_layout_toggle") != null) {
            throw new AssertionError("Tabs, paging, or layout toggle still present");
        }
        awaitGridScroll(TOTAL_NOTES - 1, "History " + GROUP_SIZE);
        awaitGridScroll(0, TITLE + "1");
        View add = find("widget_add_note");
        if (add == null || !add.isClickable() || !add.hasOnClickListeners()) {
            throw new AssertionError("widget_add_note is missing clickable listener");
        }
        AppWidgetHostView notesView = view;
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
        returnToHost();
        tap("natural_note_widget_button", "natural_note_widget_icon");
        awaitQuickNote("warm");
        // Reattach the original host view before saving. Never rebind the widget.
        runOnMainSync(() -> {
            view = notesView;
            place(345, 400);
        });
        // The seeded 100 cards belong to the launcher fixture only. Wait until
        // the actual app has opened its empty database and published that state.
        await(() -> {
            android.widget.GridView current = (android.widget.GridView) find("widget_notes_grid");
            return current != null && current.getAdapter() != null && current.getAdapter().getCount() == 0;
        }, "initial empty database sync before save", 45000);
        saveQuickNote();
        returnToHost();
        await(() -> {
            labels.setLength(0);
            inspect(notesView);
            return labels.indexOf(MARKER) >= 0;
        }, "saved note in already bound widget");
        android.util.Log.i("WidgetFlow", "New card visible on the original widget");

        // Bind Quick Voice widget and verify its tap opens the English capture dialog.
        int quickVoiceId = host.allocateAppWidgetId();
        ComponentName quickVoiceProvider = new ComponentName(APP, APP + ".QuickVoiceWidgetProvider");
        if (!manager.bindAppWidgetIdIfAllowed(quickVoiceId, quickVoiceProvider, new Bundle())) {
            throw new AssertionError("Cannot bind Quick Voice widget");
        }
        runOnMainSync(() -> {
            view = host.createView(home, quickVoiceId, manager.getAppWidgetInfo(quickVoiceId));
            place(80, 80);
        });
        configure(manager, quickVoiceId);
        tap("quick_voice_widget_button", "quick_voice_widget_icon");
        awaitQuickVoiceDialog();
        getUiAutomation().performGlobalAction(
                android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK);
        SystemClock.sleep(750);
        returnToHost();
        runOnMainSync(() -> {
            view = notesView;
            place(345, 400);
        });
        tap("widget_add_note");
        long deadline = SystemClock.elapsedRealtime() + 15000;
        StringBuilder screen = new StringBuilder();
        do {
            SystemClock.sleep(300);
            screen.setLength(0);
            describe(getUiAutomation().getRootInActiveWindow(), screen);
            if (screen.indexOf(APP + "|") == 0 && screen.indexOf("New Note") >= 0) return;
        } while (SystemClock.elapsedRealtime() < deadline);
        throw new AssertionError("Floating plus did not open the note editor: " + screen);
    }

    private void returnToHost() throws Exception {
        // Dismiss the keyboard and dialog without destroying MainActivity.
        for (int i = 0; i < 4 && quickNoteVisible(); i++) {
            AccessibilityNodeInfo closeNode = i >= 2
                    ? control(getUiAutomation().getRootInActiveWindow(), "Close")
                    : null;
            if (closeNode != null && closeNode.isVisibleToUser()) {
                touch(closeNode);
            } else {
                getUiAutomation().performGlobalAction(
                        android.accessibilityservice.AccessibilityService.GLOBAL_ACTION_BACK);
            }
            long waitUntil = SystemClock.elapsedRealtime() + 2500;
            while (quickNoteVisible() && SystemClock.elapsedRealtime() < waitUntil) {
                SystemClock.sleep(250);
            }
        }
        if (quickNoteVisible()) throw new AssertionError("Quick Note did not close");
        // Bring this same widget host to the foreground with the app still running.
        shell("am start -W -f 0x10020000 -n dev.notecaller.launchertest/.LauncherTest$Home");
        await(() -> home.hasWindowFocus(), "launcher resumed");
    }

    private boolean quickNoteVisible() {
        StringBuilder screen = new StringBuilder();
        describe(getUiAutomation().getRootInActiveWindow(), screen);
        return screen.indexOf("Show reminder info") >= 0;
    }

    private void awaitQuickVoiceDialog() {
        long deadline = SystemClock.elapsedRealtime() + 45000;
        StringBuilder screen = new StringBuilder();
        while (SystemClock.elapsedRealtime() < deadline) {
            SystemClock.sleep(350);
            screen.setLength(0);
            describe(getUiAutomation().getRootInActiveWindow(), screen);
            if (screen.indexOf(APP + "|") == 0 && screen.indexOf("Quick Voice Note") >= 0
                    && screen.indexOf("Tap the microphone to record") >= 0) return;
        }
        throw new AssertionError("Quick Voice widget tap did not open its dialog: " + screen);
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
        AppWidgetHost host = new AppWidgetHost(ctx, 1234) {
            @Override protected AppWidgetHostView onCreateView(Context c, int id,
                    android.appwidget.AppWidgetProviderInfo info) {
                return new AppWidgetHostView(c) {
                    @Override public void updateAppWidget(android.widget.RemoteViews views) {
                        android.util.Log.i("WidgetFlow", "Host update id=" + id);
                        super.updateAppWidget(views);
                    }
                };
            }
        };
        Bundle result = new Bundle();
        boolean shown = false;
        try {
            android.accessibilityservice.AccessibilityServiceInfo service = getUiAutomation().getServiceInfo();
            service.flags |= android.accessibilityservice.AccessibilityServiceInfo.FLAG_RETRIEVE_INTERACTIVE_WINDOWS;
            getUiAutomation().setServiceInfo(service);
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
                shown = firstInstall ? labels.indexOf("No notes yet") >= 0 && labels.indexOf("Premium") < 0
                        : labels.toString().contains(TITLE);
            } while (!shown && SystemClock.elapsedRealtime() < deadline);
            result.putString("host", "setup=" + config + " views=" + count + " text=" + labels);
            if (shown && !firstInstall) {
                checkTaps(host, manager);
                result.putString("clicks", GROUP_SIZE + "+" + GROUP_SIZE + " notes GridView scroll, live Quick Note save, plus opens editor, cold/warm Natural Note and Quick Voice dialog OK");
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
