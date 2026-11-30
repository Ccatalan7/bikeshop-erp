import android.os.SystemClock;
import android.view.InputDevice;
import android.view.InputEvent;
import android.view.MotionEvent;
import java.lang.reflect.Method;

/**
 * Injects one- and two-finger gestures on an Android phone from the adb shell.
 *
 * The stock `input` tool has no pinch, and its swipe gives no control over the
 * pause before lifting. Run through scripts/dev/phone_touch.sh, which builds
 * this into a dex and starts it with app_process (the shell user may inject
 * input events; no root, nothing installed on the phone).
 */
public class PhoneTouch {
    static Object im;
    static Method inject;

    static MotionEvent.PointerProperties prop(int id) {
        MotionEvent.PointerProperties p = new MotionEvent.PointerProperties();
        p.id = id;
        p.toolType = MotionEvent.TOOL_TYPE_FINGER;
        return p;
    }

    static MotionEvent.PointerCoords at(float x, float y) {
        MotionEvent.PointerCoords c = new MotionEvent.PointerCoords();
        c.x = x; c.y = y; c.pressure = 1f; c.size = 1f;
        return c;
    }

    static void send(long down, int action, float[][] pts) throws Exception {
        int n = pts.length;
        MotionEvent.PointerProperties[] pp = new MotionEvent.PointerProperties[n];
        MotionEvent.PointerCoords[] pc = new MotionEvent.PointerCoords[n];
        for (int i = 0; i < n; i++) { pp[i] = prop(i); pc[i] = at(pts[i][0], pts[i][1]); }
        MotionEvent e = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, n, pp, pc,
                0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0);
        inject.invoke(im, e, 2);
        e.recycle();
    }

    /** paths[i] = {xs, ys, xe, ye}; every finger moves start to end in the same time. */
    static void gesture(float[][] paths, long durMs, long holdStart, long holdEnd) throws Exception {
        int n = paths.length;
        long down = SystemClock.uptimeMillis();
        float[][] cur = new float[n][2];
        for (int i = 0; i < n; i++) { cur[i][0] = paths[i][0]; cur[i][1] = paths[i][1]; }
        send(down, MotionEvent.ACTION_DOWN, new float[][] {cur[0]});
        for (int i = 1; i < n; i++) {
            float[][] sub = new float[i + 1][];
            for (int k = 0; k <= i; k++) sub[k] = cur[k];
            send(down, MotionEvent.ACTION_POINTER_DOWN | (i << MotionEvent.ACTION_POINTER_INDEX_SHIFT), sub);
        }
        Thread.sleep(holdStart);
        int steps = (int) Math.max(1, durMs / 12);
        for (int s = 1; s <= steps; s++) {
            float t = (float) s / steps;
            for (int i = 0; i < n; i++) {
                cur[i][0] = paths[i][0] + (paths[i][2] - paths[i][0]) * t;
                cur[i][1] = paths[i][1] + (paths[i][3] - paths[i][1]) * t;
            }
            send(down, MotionEvent.ACTION_MOVE, cur);
            Thread.sleep(12);
        }
        Thread.sleep(holdEnd);
        for (int i = n - 1; i >= 1; i--) {
            float[][] sub = new float[i + 1][];
            for (int k = 0; k <= i; k++) sub[k] = cur[k];
            send(down, MotionEvent.ACTION_POINTER_UP | (i << MotionEvent.ACTION_POINTER_INDEX_SHIFT), sub);
        }
        send(down, MotionEvent.ACTION_UP, new float[][] {cur[0]});
    }

    public static void main(String[] a) throws Exception {
        Class<?> c;
        try { c = Class.forName("android.hardware.input.InputManagerGlobal"); }
        catch (ClassNotFoundException ex) { c = Class.forName("android.hardware.input.InputManager"); }
        im = c.getDeclaredMethod("getInstance").invoke(null);
        inject = im.getClass().getMethod("injectInputEvent", InputEvent.class, int.class);
        String cmd = a[0];
        if (cmd.equals("drag")) {
            // drag x1 y1 x2 y2 durMs [holdStart holdEnd]
            long hs = a.length > 6 ? Long.parseLong(a[6]) : 120, he = a.length > 7 ? Long.parseLong(a[7]) : 250;
            gesture(new float[][] {{f(a[1]), f(a[2]), f(a[3]), f(a[4])}}, Long.parseLong(a[5]), hs, he);
        } else if (cmd.equals("pinch")) {
            // pinch cx cy startDist endDist angleDeg durMs : two fingers, symmetric about the centre
            float cx = f(a[1]), cy = f(a[2]), d0 = f(a[3]) / 2, d1 = f(a[4]) / 2;
            double ang = Math.toRadians(f(a[5]));
            float ux = (float) Math.cos(ang), uy = (float) Math.sin(ang);
            gesture(new float[][] {
                {cx - ux * d0, cy - uy * d0, cx - ux * d1, cy - uy * d1},
                {cx + ux * d0, cy + uy * d0, cx + ux * d1, cy + uy * d1}}, Long.parseLong(a[6]), 150, 250);
        } else {
            System.err.println("usage: drag x1 y1 x2 y2 durMs [holdStart holdEnd] | pinch cx cy d0 d1 angle durMs");
            System.exit(2);
        }
        System.out.println("ok");
    }

    static float f(String s) { return Float.parseFloat(s); }
}
