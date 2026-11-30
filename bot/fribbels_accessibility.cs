using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Accessibility;

public sealed class FribbelsControl
{
    private readonly IAccessible element;
    private readonly int childId;
    private readonly IAccessible parent;
    private readonly int index;

    private FribbelsControl(IAccessible element, int childId, IAccessible parent, int index)
    {
        this.element = element;
        this.childId = childId;
        this.parent = parent;
        this.index = index;
    }

    private int State { get { return (int)element.get_accState(childId); } }
    public bool IsChecked { get { return (State & 0x10) != 0; } }

    public bool? VisibleRadioSelection(IntPtr window)
    {
        var previousDpi = SetThreadDpiAwarenessContext(new IntPtr(-4)); // Per-monitor aware, physical pixels.
        try
        {
            if (HasVisibleSelectionDot(window)) return true;
            foreach (var sibling in Children(parent))
            {
                if (sibling.index != index && sibling.IsControl(45) && sibling.HasVisibleSelectionDot(window))
                    return false;
            }
            return null;
        }
        catch (COMException) { return null; }
        catch (System.ComponentModel.Win32Exception) { return null; }
        finally
        {
            if (previousDpi != IntPtr.Zero) SetThreadDpiAwarenessContext(previousDpi);
        }
    }

    private bool HasVisibleSelectionDot(IntPtr window)
    {
        int x, y, width, height;
        element.accLocation(out x, out y, out width, out height, childId);
        int diameter = Math.Min(width, height);
        if (diameter < 8 || diameter > 64 || Math.Max(width, height) > diameter * 5 / 4) return false;

        // Chromium's accessible bounds can lag the actual indicator after scrolling.
        int searchX = width / 4;
        int searchY = height * 3 / 4;
        int radius = Math.Max(2, diameter / 5);
        int left = x + width / 2 - searchX - radius;
        int top = y + height / 2 - searchY - radius;
        int right = left + 2 * (searchX + radius);
        int bottom = top + 2 * (searchY + radius);
        if (!IsPointInWindow(window, left, top) || !IsPointInWindow(window, right, top) ||
            !IsPointInWindow(window, left, bottom) || !IsPointInWindow(window, right, bottom) ||
            !IsPointInWindow(window, x + width / 2, y + height / 2)) return false;

        using (var region = new Bitmap(right - left + 1, bottom - top + 1))
        {
            using (var graphics = Graphics.FromImage(region))
                graphics.CopyFromScreen(left, top, 0, 0, region.Size);
            var dot = FindBlueRadioDot(region, radius);
            return dot.HasValue && IsPointInWindow(window, left + dot.Value.X, top + dot.Value.Y);
        }
    }

    private static Point? FindBlueRadioDot(Bitmap region, int radius)
    {
        for (int y = radius; y < region.Height - radius; y++)
        for (int x = radius; x < region.Width - radius; x++)
        {
            int blue = 0, total = 0;
            for (int dy = -radius; dy <= radius; dy++)
            for (int dx = -radius; dx <= radius; dx++)
            {
                if (dx * dx + dy * dy > radius * radius) continue;
                var pixel = region.GetPixel(x + dx, y + dy);
                total++;
                if (pixel.B >= 130 && pixel.B - pixel.R >= 65 && pixel.B - pixel.G >= 30) blue++;
            }
            // A focus outline or the outer ring alone cannot fill this disk.
            if (blue * 5 >= total * 4) return new Point(x, y);
        }
        return null;
    }

    private static bool IsPointInWindow(IntPtr window, int x, int y)
    {
        return GetAncestor(WindowFromPoint(new Point(x, y)), 2) == window; // GA_ROOT
    }

    [DllImport("user32.dll")] private static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
    [DllImport("user32.dll")] private static extern IntPtr WindowFromPoint(Point point);
    [DllImport("user32.dll")] private static extern IntPtr GetAncestor(IntPtr window, uint flags);

    [StructLayout(LayoutKind.Sequential)]
    private struct WindowRect { public int Left, Top, Right, Bottom; }

    [DllImport("user32.dll")] private static extern bool GetWindowRect(IntPtr window, out WindowRect rectangle);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(IntPtr window);
    [DllImport("user32.dll")] private static extern bool ScreenToClient(IntPtr window, ref Point point);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y,
        int width, int height, uint flags);
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] private static extern bool BringWindowToTop(IntPtr window);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, IntPtr processId);
    [DllImport("kernel32.dll")] private static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] private static extern bool AttachThreadInput(uint caller, uint target, bool attach);

    public sealed class ScanResultImage
    {
        public byte[] TextImage { get; private set; }
        public Point ConfirmButton { get; private set; }

        public ScanResultImage(byte[] textImage, Point confirmButton)
        {
            TextImage = textImage;
            ConfirmButton = confirmButton;
        }
    }

    public static ScanResultImage CaptureScanResult(IntPtr window)
    {
        var previousDpi = SetThreadDpiAwarenessContext(new IntPtr(-4));
        try
        {
            double scale = Math.Max(96, GetDpiForWindow(window)) / 96.0;
            var area = ScanResultArea(window, scale);
            if (!IsAreaInWindow(window, area)) return null;
            using (var image = new Bitmap(area.Width, area.Height))
            {
                using (var graphics = Graphics.FromImage(image))
                    graphics.CopyFromScreen(area.Left, area.Top, 0, 0, image.Size);
                var result = ReadScanResultImage(image, scale, area.Location);
                return result != null && IsPointInWindow(window, result.ConfirmButton.X, result.ConfirmButton.Y)
                    ? result : null;
            }
        }
        catch (System.ComponentModel.Win32Exception) { return null; }
        finally
        {
            if (previousDpi != IntPtr.Zero) SetThreadDpiAwarenessContext(previousDpi);
        }
    }

    private static Rectangle ScanResultArea(IntPtr window, double scale)
    {
        WindowRect bounds;
        if (!GetWindowRect(window, out bounds)) return Rectangle.Empty;
        int centerX = (bounds.Left + bounds.Right) / 2;
        int centerY = (bounds.Top + bounds.Bottom) / 2;
        return Rectangle.FromLTRB(Math.Max(bounds.Left + 8, centerX - (int)(170 * scale)),
            Math.Max(bounds.Top + 8, centerY - (int)(190 * scale)),
            Math.Min(bounds.Right - 8, centerX + (int)(170 * scale)),
            Math.Min(bounds.Bottom - 8, centerY + (int)(250 * scale)));
    }

    private static bool IsAreaInWindow(IntPtr window, Rectangle area)
    {
        return area.Width > 0 && area.Height > 0 && IsPointInWindow(window, area.Left, area.Top) &&
            IsPointInWindow(window, area.Right - 1, area.Top) && IsPointInWindow(window, area.Left, area.Bottom - 1) &&
            IsPointInWindow(window, area.Right - 1, area.Bottom - 1) &&
            IsPointInWindow(window, area.Left + area.Width / 2, area.Top + area.Height / 2);
    }

    public static bool IsScanResultAreaVisible(IntPtr window)
    {
        var previousDpi = SetThreadDpiAwarenessContext(new IntPtr(-4));
        try
        {
            return IsAreaInWindow(window, ScanResultArea(window, Math.Max(96, GetDpiForWindow(window)) / 96.0));
        }
        finally
        {
            if (previousDpi != IntPtr.Zero) SetThreadDpiAwarenessContext(previousDpi);
        }
    }

    public static bool IsInForeground(IntPtr window)
    {
        var foreground = GetForegroundWindow();
        return foreground == window || GetAncestor(foreground, 3) == window; // GA_ROOTOWNER
    }

    public static void BringToForeground(IntPtr window, bool restoreMinimized)
    {
        if (IsIconic(window))
        {
            if (!restoreMinimized) return;
            RestoreIfMinimized(window);
        }
        var foreground = GetForegroundWindow();
        if (IsInForeground(window)) return;
        if (SetForegroundWindow(window)) return;

        var foregroundThread = GetWindowThreadProcessId(foreground, IntPtr.Zero);
        var thread = GetCurrentThreadId();
        var attached = foregroundThread != 0 && thread != foregroundThread && AttachThreadInput(thread, foregroundThread, true);
        try
        {
            BringWindowToTop(window);
            if (!SetForegroundWindow(window))
                SetWindowPos(window, IntPtr.Zero, 0, 0, 0, 0, 0x0213); // Keep position and size.
        }
        finally
        {
            if (attached) AttachThreadInput(thread, foregroundThread, false);
        }
    }

    private static ScanResultImage ReadScanResultImage(Bitmap image, double scale, Point origin)
    {
        // Fribbels uses SweetAlert2's green success check and blue confirmation button.
        var button = ReadColorBounds(image, image.Height / 2, image.Height, Color.FromArgb(39, 120, 196), 20);
        if (button.Width < 35 * scale || button.Width > 140 * scale || button.Height < 18 * scale ||
            button.Height > 70 * scale || Math.Abs(button.Left + button.Width / 2 - image.Width / 2) > 18 * scale)
            return null;
        var check = ReadColorBounds(image, 0, button.Top, Color.FromArgb(165, 220, 134), 18);
        if (check.Width < 27 * scale || check.Width > 122 * scale || check.Height < 22 * scale ||
            check.Height > 122 * scale || Math.Abs(check.Left + check.Width / 2 - image.Width / 2) > 18 * scale ||
            button.Top - check.Bottom < 20 * scale) return null;

        var confirm = new Point(origin.X + button.Left + button.Width / 2, origin.Y + button.Top + button.Height / 2);
        var textBounds = Rectangle.FromLTRB(0, check.Bottom, image.Width, button.Top);
        using (var crop = image.Clone(textBounds, image.PixelFormat))
        using (var enlarged = new Bitmap(crop, crop.Width * 2, crop.Height * 2))
        using (var stream = new MemoryStream())
        {
            enlarged.Save(stream, System.Drawing.Imaging.ImageFormat.Png);
            return new ScanResultImage(stream.ToArray(), confirm);
        }
    }

    private static Rectangle ReadColorBounds(Bitmap image, int fromY, int toY, Color expected, int tolerance)
    {
        int left = image.Width, right = -1, top = toY, bottom = -1;
        for (int y = fromY; y < toY; y += 2)
        for (int x = image.Width / 5; x < image.Width * 4 / 5; x += 2)
        {
            var pixel = image.GetPixel(x, y);
            if (Math.Abs(pixel.R - expected.R) > tolerance || Math.Abs(pixel.G - expected.G) > tolerance ||
                Math.Abs(pixel.B - expected.B) > tolerance) continue;
            left = Math.Min(left, x);
            right = Math.Max(right, x);
            top = Math.Min(top, y);
            bottom = Math.Max(bottom, y);
        }
        return right < left ? Rectangle.Empty : Rectangle.FromLTRB(left, top, right + 1, bottom + 1);
    }

    public static bool ConfirmVisibleScanResult(IntPtr window, Point point)
    {
        var previousDpi = SetThreadDpiAwarenessContext(new IntPtr(-4));
        try
        {
            var visible = CaptureScanResult(window);
            if (visible == null || visible.ConfirmButton != point) return false;
            var target = WindowFromPoint(point);
            if (GetAncestor(target, 2) != window || !ScreenToClient(target, ref point) ||
                point.X < 0 || point.X > 32767 || point.Y < 0 || point.Y > 32767) return false;
            var position = new IntPtr((point.Y << 16) | point.X);
            return PostMessage(target, 0x0201, new IntPtr(1), position) && // WM_LBUTTONDOWN
                PostMessage(target, 0x0202, IntPtr.Zero, position);         // WM_LBUTTONUP
        }
        finally
        {
            if (previousDpi != IntPtr.Zero) SetThreadDpiAwarenessContext(previousDpi);
        }
    }

    public void Invoke()
    {
        element.accDoDefaultAction(childId);
    }

    public bool TryInvoke()
    {
        try { Invoke(); return true; }
        catch (COMException) { return false; }
    }

    public void InvokeExport()
    {
        // Fribbels opens a synchronous Save dialog. Keep the automation thread available to fill it.
        var worker = new Thread(() => {
            try { Invoke(); }
            catch (COMException) { }
        });
        worker.IsBackground = true;
        worker.SetApartmentState(ApartmentState.STA);
        worker.Start();
    }

    public string Read(out bool usedAccessibleText)
    {
        usedAccessibleText = false;
        var value = element.get_accValue(childId) ?? "";
        if (!String.IsNullOrWhiteSpace(value) || childId != 0) return value;

        // Chromium can expose the control in MSAA before it exposes its editable text.
        // This read also requests Chromium's screen-reader accessibility mode.
        try
        {
            var services = element as IAccessibleServiceProvider;
            if (services == null) return value;
            var serviceId = typeof(IAccessible).GUID;
            var textId = typeof(IAccessibleText).GUID;
            object accessibleText;
            if (services.QueryService(ref serviceId, ref textId, out accessibleText) != 0) return value;
            var text = accessibleText as IAccessibleText;
            string content;
            if (text == null || text.GetText(0, -1, out content) != 0 || String.IsNullOrWhiteSpace(content)) return value;
            usedAccessibleText = true;
            return content;
        }
        catch (COMException) { return value; }
    }

    [ComImport, Guid("6D5140C1-7436-11CE-8034-00AA006009FA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAccessibleServiceProvider
    {
        [PreserveSig]
        int QueryService(ref Guid service, ref Guid type, [MarshalAs(UnmanagedType.IUnknown)] out object result);
    }

    [ComImport, Guid("24FD2FFB-3AAD-4A08-8335-A3AD89C0FB4B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IAccessibleText
    {
        // Reserve the preceding IAccessibleText slots in the COM vtable.
        void _VtblGap1_7();
        [PreserveSig]
        int GetText(int start, int end, [MarshalAs(UnmanagedType.BStr)] out string text);
    }

    public void FocusStatusField()
    {
        // A read-only Chromium field can expose an older value until it receives focus.
        try { element.accSelect(1, childId); } // SELFLAG_TAKEFOCUS
        catch (COMException) { }
    }

    private static IEnumerable<FribbelsControl> Children(IAccessible container)
    {
        int count = container.accChildCount;
        for (int index = 1; index <= count; index++)
        {
            var child = container.get_accChild(index) as IAccessible;
            yield return child == null
                ? new FribbelsControl(container, index, container, index)
                : new FribbelsControl(child, 0, container, index);
        }
    }

    private bool IsControl(int role)
    {
        // Unavailable or invisible. An offscreen control inside a scroller is still accessible.
        return (State & 0x8001) == 0 && (int)element.get_accRole(childId) == role;
    }

    private static FribbelsControl Find(IAccessible root, int role, string[] names, int depth, bool prefix = false)
    {
        if (depth == 0) return null;
        foreach (var child in Children(root))
        {
            try
            {
                if (child.IsControl(role))
                {
                    if (names == null || names.Length == 0) return child;
                    var label = (child.element.get_accName(child.childId) ?? "").Trim();
                    if (Array.Exists(names, name => prefix ? label.StartsWith(name, StringComparison.Ordinal) :
                        String.Equals(name, label, StringComparison.Ordinal))) return child;
                }
                if (child.childId == 0)
                {
                    var nested = Find(child.element, role, names, depth - 1, prefix);
                    if (nested != null) return nested;
                }
            }
            catch (COMException) { }
        }
        return null;
    }

    public FribbelsControl FindStatusField()
    {
        // Start, Stop and the read-only result field belong to the same import section.
        FribbelsControl found = null;
        foreach (var sibling in Children(parent))
        {
            if (!sibling.IsControl(42)) continue; // ROLE_SYSTEM_TEXT (editable/read-only text field)
            if (found != null) return null;
            found = sibling;
        }
        return found;
    }

    public FribbelsControl FindInSection(int role, string[] names)
    {
        // The expanded accordion content follows its own section button.
        foreach (var sibling in Children(parent))
        {
            if (sibling.index != index + 1) continue;
            if (sibling.childId != 0 || !sibling.IsControl(20)) return null; // ROLE_SYSTEM_GROUPING
            return Find(sibling.element, role, names, 16);
        }
        return null;
    }

    public FribbelsControl FindInside(int role, string[] names)
    {
        return childId == 0 ? Find(element, role, names, 10) : null;
    }

    public bool HasTextStartingWith(string[] names)
    {
        return childId == 0 && Find(element, 41, names, 10, true) != null;
    }

    private delegate bool WindowCallback(IntPtr handle, IntPtr state);

    [DllImport("user32.dll")]
    private static extern bool EnumChildWindows(IntPtr parent, WindowCallback callback, IntPtr state);

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(WindowCallback callback, IntPtr state);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(IntPtr window, StringBuilder name, int size);

    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr window);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr window);

    [DllImport("user32.dll")]
    private static extern IntPtr GetWindow(IntPtr window, uint command);

    [DllImport("user32.dll")]
    private static extern int GetDlgCtrlID(IntPtr control);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr wParam, string text,
        uint flags, uint timeout, out IntPtr result);

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr wParam, StringBuilder text,
        uint flags, uint timeout, out IntPtr result);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool PostMessage(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);

    public static IntPtr FindOwnedDialog(IntPtr window)
    {
        IntPtr found = IntPtr.Zero;
        EnumWindows((candidate, state) => {
            if (!IsWindowVisible(candidate) || GetWindow(candidate, 4) != window) return true; // GW_OWNER
            var className = new StringBuilder(64);
            GetClassName(candidate, className, className.Capacity);
            if (className.ToString() != "#32770") return true;
            found = candidate;
            return false;
        }, IntPtr.Zero);
        return found;
    }

    private static IntPtr FindDialogControl(IntPtr dialog, int id, string expectedClass)
    {
        var matches = new List<IntPtr>();
        EnumChildWindows(dialog, (candidate, state) => {
            if (GetDlgCtrlID(candidate) != id) return true;
            var className = new StringBuilder(64);
            GetClassName(candidate, className, className.Capacity);
            if (className.ToString() == expectedClass) matches.Add(candidate);
            return true;
        }, IntPtr.Zero);
        return matches.Count == 1 ? matches[0] : IntPtr.Zero;
    }

    public static string FillSaveDialog(IntPtr dialog, string path)
    {
        var fileName = FindDialogControl(dialog, 1001, "Edit");
        var save = FindDialogControl(dialog, 1, "Button");
        if (fileName == IntPtr.Zero || save == IntPtr.Zero) return "missing-controls";
        var actual = new StringBuilder(path.Length + 2);
        IntPtr result;
        if (SendMessageTimeout(fileName, 0x000C, IntPtr.Zero, path, 2, 2500, out result) == IntPtr.Zero)
            return "set-name-" + Marshal.GetLastWin32Error();
        if (SendMessageTimeout(fileName, 0x000D, (IntPtr)actual.Capacity, actual, 2, 2500, out result) == IntPtr.Zero)
            return "read-name-" + Marshal.GetLastWin32Error();
        if (!String.Equals(actual.ToString(), path, StringComparison.Ordinal)) return "verify-name";
        return PostMessage(save, 0x00F5, IntPtr.Zero, IntPtr.Zero) ? "" : "save-" + Marshal.GetLastWin32Error();
    }

    [DllImport("user32.dll")]
    private static extern bool ShowWindowAsync(IntPtr window, int command);

    public static void RestoreIfMinimized(IntPtr window)
    {
        if (IsIconic(window)) ShowWindowAsync(window, 9); // SW_RESTORE
    }

    [DllImport("oleacc.dll")]
    private static extern int AccessibleObjectFromWindow(IntPtr hwnd, uint objectId, ref Guid iid,
        [MarshalAs(UnmanagedType.IUnknown)] out object result);

    private static void VisitRendererWindows(IntPtr hwnd, Func<IntPtr, bool> visit)
    {
        EnumChildWindows(hwnd, (child, state) => {
            var className = new StringBuilder(64);
            GetClassName(child, className, className.Capacity);
            return className.ToString() != "Chrome_RenderWidgetHostHWND" || visit(child);
        }, IntPtr.Zero);
    }

    private static IAccessible GetRendererAccessibility(IntPtr window)
    {
        var iid = typeof(IAccessible).GUID;
        object result;
        // OBJID_CLIENT exposes the Chromium document through MSAA.
        return AccessibleObjectFromWindow(window, unchecked((uint)-4), ref iid, out result) == 0
            ? result as IAccessible : null;
    }

    public enum RendererAccess { NoRenderer, NoAccessibility, EmptyAccessibility, HasChildNodes }

    public static RendererAccess InspectRendererAccess(IntPtr hwnd)
    {
        var access = RendererAccess.NoRenderer;
        VisitRendererWindows(hwnd, child => {
            if (access == RendererAccess.NoRenderer) access = RendererAccess.NoAccessibility;
            var root = GetRendererAccessibility(child);
            if (root == null) return true;
            access = RendererAccess.EmptyAccessibility;
            try
            {
                if (root.accChildCount > 0)
                {
                    access = RendererAccess.HasChildNodes;
                    return false;
                }
            }
            catch (COMException) { }
            return true;
        });
        return access;
    }

    public static FribbelsControl FindInWindow(IntPtr hwnd, int role, string[] names)
    {
        FribbelsControl match = null;
        VisitRendererWindows(hwnd, child => {
            var root = GetRendererAccessibility(child);
            if (root != null) match = Find(root, role, names, 18);
            return match == null;
        });
        return match;
    }
}
