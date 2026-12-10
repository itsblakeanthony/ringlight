# RingLight - a ring of light around your screen for Windows, modelled on Edge Light in macOS. No install, no admin.
#
# A thick, softly glowing ring of light around your screen that lights your face on video calls
# while you keep working in dark mode.
#   - Click the small sun pill on the top of the ring, or the tray icon, for the controls and Quit.
#   - Ctrl+Alt+L turns the light on or off.
#   - The light recedes from the area around your pointer so you can reach what is underneath.
#   - It is hidden from screenshots and screen sharing unless you switch that off.
#   - "Automatically" switches it on while your camera is in use, optionally only on a schedule:
#     in low light (on PCs with a light sensor), from sunset to sunrise, or during hours you set.
# Start it with RingLight.cmd. Running the launcher again opens the controls.
#
# Settings are kept in %APPDATA%\RingLight\settings.ini. For exact sunset times, add your position there
# as Latitude= and Longitude= (decimal degrees, west and south negative); otherwise it is taken from
# your Windows time zone.
#
# Diagnostics:
#   -Preview <folder>    renders sample pictures to a folder without showing anything on screen
#   -Test <folder>       runs the automatic tests of the controls; writes tests.txt there, exit code 1 if any fail
#   -SelfTest <folder>   shows the light on a blank backdrop for a few seconds and records timings
#   -Capturable          lets screenshots see the light, for this run only
#   -Quit                asks the running copy to shut down cleanly
#   -Status              asks the running copy what it is doing and why (mode, schedule, sunset times, camera)
param([switch]$CompileOnly, [switch]$Capturable, [switch]$Quit, [switch]$Status, [string]$Preview, [string]$Test, [string]$SelfTest, [int]$Screen = 0, [switch]$Background)

# Run in the background, with no window. Windows gives a PowerShell that is started the ordinary way a window of
# its own (newer versions of Windows leave it minimised on the taskbar even when it is asked to be hidden), and
# closing that window would end RingLight. So on an ordinary start the script starts a second copy of itself
# with no window at all, and this one ends at once. -Background marks that second copy.
if (-not ($Background -or $CompileOnly -or $Quit -or $Status -or $Preview -or $Test -or $SelfTest)) {
    # Already running? Then this start is a request to open its controls. It is passed on from here, because
    # Windows only lets a program the user has just started bring a window to the front.
    try {
        $show = [System.Threading.EventWaitHandle]::OpenExisting('RingLight_ShowPanel')
        Add-Type -Namespace RingLightStart -Name Win -MemberDefinition '[DllImport("user32.dll")] public static extern bool AllowSetForegroundWindow(int pid);'
        [void][RingLightStart.Win]::AllowSetForegroundWindow(-1)
        [void]$show.Set()
        return
    }
    catch { }   # not running, or not possible on this PC: go on and start it
    try {
        $again = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $PSCommandPath + '"'), '-Background')
        if ($Capturable) { $again += '-Capturable' }
        Start-Process -FilePath powershell.exe -ArgumentList $again -WindowStyle Hidden -ErrorAction Stop
        return
    }
    catch { }   # not possible on this PC: carry on in this window instead
}

$code = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.Globalization;
using System.IO;
using System.Management;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

namespace RingLightApp
{
    // ------------------------------------------------------------------ Windows API
    static class Native
    {
        public const int WS_EX_LAYERED = 0x80000, WS_EX_TRANSPARENT = 0x20, WS_EX_TOOLWINDOW = 0x80,
                         WS_EX_NOACTIVATE = 0x08000000, WS_EX_TOPMOST = 0x8;

        [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
        [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct MONITORINFOEX
        {
            public int cbSize; public RECT rcMonitor, rcWork; public uint dwFlags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string szDevice;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct BITMAPINFOHEADER
        {
            public int biSize, biWidth, biHeight; public short biPlanes, biBitCount;
            public int biCompression, biSizeImage, biXPelsPerMeter, biYPelsPerMeter, biClrUsed, biClrImportant;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct ULWINFO
        {
            public int cbSize; public IntPtr hdcDst, pptDst, psize, hdcSrc, pptSrc; public int crKey;
            public IntPtr pblend; public int dwFlags; public IntPtr prcDirty;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct PHYSICAL_MONITOR
        {
            public IntPtr hPhysicalMonitor;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string szDescription;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct DISPLAY_DEVICE
        {
            public int cb;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
            public int StateFlags;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
            [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
        }

        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool EnumDisplayDevices(string device, uint devNum, ref DISPLAY_DEVICE dd, uint flags);

        public delegate bool MonitorEnumProc(IntPtr hMon, IntPtr hdc, ref RECT rc, IntPtr data);

        [DllImport("user32.dll")] public static extern bool EnumDisplayMonitors(IntPtr hdc, IntPtr clip, MonitorEnumProc proc, IntPtr data);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool GetMonitorInfo(IntPtr hMon, ref MONITORINFOEX mi);
        [DllImport("shcore.dll")] public static extern int GetDpiForMonitor(IntPtr hmon, int type, out uint dpiX, out uint dpiY);
        [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
        [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
        [DllImport("user32.dll", SetLastError = true)] public static extern bool UpdateLayeredWindowIndirect(IntPtr hwnd, ref ULWINFO info);
        [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
        [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr hDC);
        [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr hDC);
        [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr hDC, IntPtr obj);
        [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr obj);
        [DllImport("gdi32.dll")] public static extern IntPtr CreateDIBSection(IntPtr hdc, ref BITMAPINFOHEADER bmi, uint usage, out IntPtr bits, IntPtr section, uint offset);
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
        [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint mods, uint vk);
        [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
        [DllImport("user32.dll")] public static extern bool SetWindowDisplayAffinity(IntPtr hWnd, uint affinity);
        [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT pt);
        [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern bool AllowSetForegroundWindow(int pid);
        [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr hIcon);
        [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr hWnd, uint cmd);
        [DllImport("user32.dll")] public static extern IntPtr GetActiveWindow();
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
        [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern IntPtr SetWindowLongPtr64(IntPtr hWnd, int index, IntPtr value);
        [DllImport("user32.dll", EntryPoint = "SetWindowLongW")] static extern int SetWindowLong32(IntPtr hWnd, int index, int value);

        // Makes one top-level window the owner of another. Windows always keeps an owned window above its owner.
        public static void SetOwner(IntPtr hWnd, IntPtr owner)
        {
            if (IntPtr.Size == 8) SetWindowLongPtr64(hWnd, -8, owner);
            else SetWindowLong32(hWnd, -8, owner.ToInt32());
        }

        public static IntPtr GetOwner(IntPtr hWnd) { return GetWindow(hWnd, 4); }

        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
        [DllImport("kernel32.dll")] static extern uint GetCurrentProcessId();

        // The nearest window in front of this one that belongs to another program, or zero when there is none.
        // (standIn is for the self-test: a window of this program's that is to be counted as another's.)
        public static IntPtr WindowInFront(IntPtr hWnd, IntPtr standIn)
        {
            uint me = GetCurrentProcessId();
            IntPtr h = hWnd;
            for (int i = 0; i < 400; i++)
            {
                h = GetWindow(h, 3);   // the next window towards the front
                if (h == IntPtr.Zero) return IntPtr.Zero;
                if (!IsWindowVisible(h) && h != standIn) continue;   // a hidden window covers nothing
                uint pid;
                GetWindowThreadProcessId(h, out pid);
                if (pid != me || h == standIn) return h;
            }
            return IntPtr.Zero;
        }

        // True when window a is somewhere in front of window b.
        public static bool IsInFront(IntPtr a, IntPtr b)
        {
            IntPtr h = a;
            for (int i = 0; i < 5000 && h != IntPtr.Zero; i++)
            {
                h = GetWindow(h, 2);   // the next window towards the back
                if (h == b) return true;
            }
            return false;
        }

        // Puts a window directly behind another one, leaving its owner and the windows it owns where they are.
        public static void PlaceBehind(IntPtr hWnd, IntPtr inFront)
        {
            SetWindowPos(hWnd, inFront, 0, 0, 0, 0, 0x1 | 0x2 | 0x10 | 0x200);
        }

        // The Windows build number, read from the registry because the version Windows reports to a program
        // depends on how that program was built.
        public static int OsBuild()
        {
            try
            {
                using (var k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
                {
                    int b;
                    if (k != null && int.TryParse(Convert.ToString(k.GetValue("CurrentBuildNumber")), out b)) return b;
                }
            }
            catch { }
            return Environment.OSVersion.Version.Build;
        }

        // the country set in Windows' region settings, as a fallback location for sunset times
        [DllImport("kernel32.dll")] public static extern int GetUserGeoID(int geoClass);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern int GetGeoInfo(int location, int geoType, StringBuilder data, int cch, ushort langId);

        // monitor brightness over DDC/CI
        [DllImport("dxva2.dll", SetLastError = true)] public static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, out uint count);
        [DllImport("dxva2.dll", SetLastError = true)] public static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr hMonitor, uint count, [Out] PHYSICAL_MONITOR[] arr);
        [DllImport("dxva2.dll", SetLastError = true)] public static extern bool GetMonitorBrightness(IntPtr h, out uint min, out uint cur, out uint max);
        [DllImport("dxva2.dll", SetLastError = true)] public static extern bool SetMonitorBrightness(IntPtr h, uint value);
        [DllImport("dxva2.dll", SetLastError = true)] public static extern bool DestroyPhysicalMonitors(uint count, [In] PHYSICAL_MONITOR[] arr);

        // camera activity (listen-only; never opens a camera)
        [DllImport("mfplat.dll", ExactSpelling = true)] public static extern int MFStartup(uint version, uint flags);
        [DllImport("mfplat.dll", ExactSpelling = true)] public static extern int MFShutdown();
        [DllImport("mfsensorgroup.dll", ExactSpelling = true)]
        public static extern int MFCreateSensorActivityMonitor(IMFSensorActivitiesReportCallback cb, out IMFSensorActivityMonitor monitor);
    }

    static class Log
    {
        static readonly object gate = new object();
        public static readonly string Dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "RingLight");

        public static void Write(string msg)
        {
            try
            {
                lock (gate)
                {
                    Directory.CreateDirectory(Dir);
                    string f = Path.Combine(Dir, "error.log");
                    if (File.Exists(f) && new FileInfo(f).Length > 65536) File.Delete(f);
                    File.AppendAllText(f, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + msg + Environment.NewLine);
                }
            }
            catch { }
        }

        public static void Write(Exception ex)
        {
            Write(ex.GetType().Name + ": " + ex.Message + " @ " + (ex.StackTrace ?? "").Replace(Environment.NewLine, " | "));
        }
    }

    static class Dpi
    {
        // Work in real pixels on every screen, whatever each screen's scaling is.
        public static void Enable()
        {
            try { Native.SetProcessDpiAwarenessContext(new IntPtr(-4)); } catch { }
            try { Native.SetThreadDpiAwarenessContext(new IntPtr(-4)); } catch { }
        }
    }

    // ------------------------------------------------------------------ screens
    class Mon
    {
        public IntPtr Handle; public Rectangle Bounds, Work; public float Scale = 1f; public bool Primary; public string Device = "";
        // Device is the graphics output's name (\\.\DISPLAY1), which Windows can hand to a different screen after
        // docking or undocking. Id names the physical screen itself and is what brightness changes are tied to.
        public string Id = "";
        public string Key() { return Id + "|" + Device + "|" + Bounds + "|" + Work + "|" + Scale; }
    }

    static class Monitors
    {
        // Main screen first, then left to right.
        public static List<Mon> All()
        {
            var list = new List<Mon>();
            Native.MonitorEnumProc cb = delegate(IntPtr h, IntPtr dc, ref Native.RECT rc, IntPtr d)
            {
                var mi = new Native.MONITORINFOEX();
                mi.cbSize = Marshal.SizeOf(typeof(Native.MONITORINFOEX));
                if (!Native.GetMonitorInfo(h, ref mi)) return true;
                var m = new Mon();
                m.Handle = h;
                m.Bounds = Rectangle.FromLTRB(mi.rcMonitor.L, mi.rcMonitor.T, mi.rcMonitor.R, mi.rcMonitor.B);
                m.Work = Rectangle.FromLTRB(mi.rcWork.L, mi.rcWork.T, mi.rcWork.R, mi.rcWork.B);
                m.Primary = (mi.dwFlags & 1) != 0;
                m.Device = mi.szDevice ?? "";
                m.Id = m.Device;
                try
                {
                    var dd = new Native.DISPLAY_DEVICE();
                    dd.cb = Marshal.SizeOf(typeof(Native.DISPLAY_DEVICE));
                    // flag 1: return the screen's own device interface name, which stays with the physical screen
                    if (Native.EnumDisplayDevices(m.Device, 0, ref dd, 1) && !string.IsNullOrEmpty(dd.DeviceID)) m.Id = dd.DeviceID;
                }
                catch { }
                try { uint dx, dy; if (Native.GetDpiForMonitor(h, 0, out dx, out dy) == 0 && dx > 0) m.Scale = dx / 96f; } catch { }
                if (m.Bounds.Width > 0 && m.Bounds.Height > 0) list.Add(m);
                return true;
            };
            Native.EnumDisplayMonitors(IntPtr.Zero, IntPtr.Zero, cb, IntPtr.Zero);
            GC.KeepAlive(cb);
            list.Sort(delegate(Mon a, Mon b)
            {
                if (a.Primary != b.Primary) return a.Primary ? -1 : 1;
                int c = a.Bounds.X.CompareTo(b.Bounds.X);
                return c != 0 ? c : a.Bounds.Y.CompareTo(b.Bounds.Y);
            });
            return list;
        }
    }

    // ------------------------------------------------------------------ settings
    class Settings
    {
        public bool On = true, Auto, Recede = true, HideCapture = true, Boost, More, SchedOpen, FirstRun;
        public int Brightness = 42, Temp = 47, Dim, Screen;
        public string BoostDev = ""; public int BoostOrig = -1, BoostSet = -1;
        // When the automatic mode may switch the light on:
        // 0 always, 1 in low light (needs a light sensor), 2 sunset to sunrise, 3 set hours; -1 means not chosen yet.
        public int When = -1;
        public int LuxOn = 80;            // low light: switch on below this many lux
        public int Margin = 30;           // sunset to sunrise: start this many minutes early and end this many late
        public int From = 930, To = 510;  // set hours, in minutes after midnight (15:30 to 08:30)
        public double Lat = double.NaN, Lon = double.NaN;   // optional exact location for sunset times
        public string Hotkey = "Ctrl+Alt+L";   // modifiers and a key joined with +, or None
        public int Pill = 500;                  // where the pill sits along the top band: 0 far left, 1000 far right
        public bool OffTip;                     // the "still running" tip has been shown
        // A screen that could not be given back its old brightness yet (it was unplugged or did not answer).
        public string OwedDev = ""; public int OwedOrig = -1, OwedSet = -1;
        public bool LoadFailed;   // the settings file exists but could not be read; it is not written to in this session
        readonly object gate = new object();

        static string FilePath { get { return Path.Combine(Log.Dir, "settings.ini"); } }
        static int Pct(string v, int def) { int n; return int.TryParse(v, out n) ? Math.Max(0, Math.Min(100, n)) : def; }
        static int Int(string v, int def) { int n; return int.TryParse(v, out n) ? n : def; }
        static int Range(string v, int def, int lo, int hi) { return Math.Max(lo, Math.Min(hi, Int(v, def))); }
        static string B(bool b) { return b ? "1" : "0"; }
        static double Dbl(string v, double lo, double hi)
        {
            double d;
            return double.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out d) && d >= lo && d <= hi ? d : double.NaN;
        }
        static string Num(double d) { return double.IsNaN(d) ? "" : d.ToString("0.####", CultureInfo.InvariantCulture); }

        // Writes to a side file and swaps it in, so the settings are never left half-written if the process is killed.
        static void WriteSafely(string path, string[] lines)
        {
            string tmp = path + ".tmp";
            try
            {
                File.WriteAllLines(tmp, lines);
                if (File.Exists(path)) File.Replace(tmp, path, null);
                else File.Move(tmp, path);
            }
            catch
            {
                File.WriteAllLines(path, lines);   // the swap is not possible here (some network folders): write directly
                try { File.Delete(tmp); } catch { }
            }
        }

        public static Settings Load()
        {
            var s = new Settings();
            var map = new Dictionary<string, string>();
            try
            {
                foreach (var line in File.ReadAllLines(FilePath))
                {
                    int i = line.IndexOf('=');
                    if (i > 0) map[line.Substring(0, i).Trim()] = line.Substring(i + 1).Trim();
                }
            }
            catch (FileNotFoundException) { }
            catch (DirectoryNotFoundException) { }
            catch (Exception ex)
            {
                // The file is there but could not be read just now. Run on defaults for this session and leave the
                // file alone, rather than mistaking this for a first run and overwriting the real settings.
                Log.Write(ex);
                s.LoadFailed = true;
                return s;
            }
            string v;
            // Older versions used different meanings for the same names, so start fresh from those.
            if (!map.TryGetValue("Version", out v) || v != "3") { s.FirstRun = true; return s; }
            if (map.TryGetValue("On", out v)) s.On = v == "1";
            if (map.TryGetValue("Auto", out v)) s.Auto = v == "1";
            if (map.TryGetValue("Recede", out v)) s.Recede = v == "1";
            if (map.TryGetValue("HideCapture", out v)) s.HideCapture = v == "1";
            if (map.TryGetValue("Boost", out v)) s.Boost = v == "1";
            if (map.TryGetValue("More", out v)) s.More = v == "1";
            if (map.TryGetValue("SchedOpen", out v)) s.SchedOpen = v == "1";
            if (map.TryGetValue("Brightness", out v)) s.Brightness = Pct(v, s.Brightness);
            if (map.TryGetValue("Temp", out v)) s.Temp = Pct(v, s.Temp);
            if (map.TryGetValue("Dim", out v)) s.Dim = Pct(v, s.Dim);
            if (map.TryGetValue("Screen", out v)) s.Screen = Int(v, 0);
            if (map.TryGetValue("BoostDev", out v)) s.BoostDev = v;
            if (map.TryGetValue("BoostOrig", out v)) s.BoostOrig = Int(v, -1);
            if (map.TryGetValue("BoostSet", out v)) s.BoostSet = Int(v, -1);
            if (map.TryGetValue("When", out v)) s.When = Range(v, -1, -1, 3);
            if (map.TryGetValue("LuxOn", out v)) s.LuxOn = Range(v, 80, 5, 2000);
            if (map.TryGetValue("Margin", out v)) s.Margin = Range(v, 30, 0, 120);
            if (map.TryGetValue("From", out v)) s.From = Range(v, 930, 0, 1439);
            if (map.TryGetValue("To", out v)) s.To = Range(v, 510, 0, 1439);
            if (map.TryGetValue("Latitude", out v)) s.Lat = Dbl(v, -90, 90);
            if (map.TryGetValue("Longitude", out v)) s.Lon = Dbl(v, -180, 180);
            if (map.TryGetValue("Hotkey", out v)) s.Hotkey = v;
            if (map.TryGetValue("Pill", out v)) s.Pill = Range(v, 500, 0, 1000);
            if (map.TryGetValue("OffTip", out v)) s.OffTip = v == "1";
            if (map.TryGetValue("OwedDev", out v)) s.OwedDev = v;
            if (map.TryGetValue("OwedOrig", out v)) s.OwedOrig = Int(v, -1);
            if (map.TryGetValue("OwedSet", out v)) s.OwedSet = Int(v, -1);
            if (s.More && s.SchedOpen) s.SchedOpen = false;   // the controls only ever have one section opened out
            return s;
        }

        public void Save()
        {
            if (LoadFailed) return;
            lock (gate)
            {
                try
                {
                    Directory.CreateDirectory(Log.Dir);
                    WriteSafely(FilePath, new[] {
                        "Version=3", "On=" + B(On), "Auto=" + B(Auto), "Brightness=" + Brightness, "Temp=" + Temp, "Dim=" + Dim,
                        "Recede=" + B(Recede), "HideCapture=" + B(HideCapture), "Boost=" + B(Boost), "More=" + B(More), "SchedOpen=" + B(SchedOpen), "Screen=" + Screen,
                        "BoostDev=" + BoostDev, "BoostOrig=" + BoostOrig, "BoostSet=" + BoostSet,
                        "When=" + When, "LuxOn=" + LuxOn, "Margin=" + Margin, "From=" + From, "To=" + To,
                        "Latitude=" + Num(Lat), "Longitude=" + Num(Lon),
                        "Hotkey=" + Hotkey, "Pill=" + Pill, "OffTip=" + B(OffTip),
                        "OwedDev=" + OwedDev, "OwedOrig=" + OwedOrig, "OwedSet=" + OwedSet });
                }
                catch { }
            }
        }
    }

    // <kit> ---------------------------------------------------------- the design kit
    // GENERATED from design/tokens.json by "node design/kit.mjs --write". Do not edit by hand: change tokens.json.
    // Sizes are pixels at 100% scaling: multiply them by the screen's scale. Colours are 0xAARRGGBB.
    // DESIGN.md says what each one is for.
    static class Kit
    {
        public const string FontRegular = "Segoe UI", FontSemibold = "Segoe UI Semibold";
        public const float TextTitle = 15f;   // The RingLight title
        public const float TextBody = 13f;   // Row names, values, section headings (semibold), Quit (semibold)
        public const float TextNote = 12f;   // Notes under or beside a row, the subtitle, the shortcut line
        public const float Space1 = 2f, Space2 = 4f, Space3 = 8f, Space4 = 12f, Space5 = 16f, Space6 = 24f;
        public const float CardWidth = 312f;   // Width of the controls card
        public const float CardShadowSpread = 24f;   // How far the card's shadow spreads
        public const float RadiusCard = 14f;   // Corners of the controls card
        public const float RadiusSmall = 6f;   // Corners of hover and pressed fills
        public const float FocusOuter = 2f;   // The keyboard focus outline's outer line (Windows draws it 2 px)
        public const float FocusInner = 1f;   // The keyboard focus outline's inner line, in the card's colour, so the outline shows on any fill
        public const float RowNote = 20f;   // A line of note text
        public const float RowOption = 28f;   // Option rows and stepper rows
        public const float Row = 36f;   // Switch, disclosure, slider and heading rows, and the footer
        public const float RowTall = 48f;   // A switch row with a note
        public const float RowHeader = 56f;   // The RingLight row
        public const float IndentOption = 28f;   // Option text sits this far right of the row's edge, leaving room for the tick
        public const float IconColumn = 36f;   // Sliders start this far right of the row's edge, leaving room for their icon
        public const float PowerIcon = 30f;   // The round power icon in the RingLight row
        public const float SwitchW = 40f;   // Switch width
        public const float SwitchH = 22f;   // Switch height
        public const float SliderTrack = 5f;   // Thickness of a plain slider's track
        public const float SliderKnobW = 22f;   // Plain slider knob width
        public const float SliderKnobH = 15f;   // Plain slider knob height
        public const float DimSliderLength = 130f;   // Length of the Dim slider, which shares its row with a label
        public const float ColourTrack = 20f;   // Height of the colour slider, and its round knob
        public const float ColourKnobInner = 15f;   // The chosen colour shown inside the colour knob
        public const float StepperArrow = 28f;   // Each stepper arrow's click area and hover fill, 28 by 28 (Apple's size for a Mac control). The arrow is drawn in its middle
        public const float StepperValue = 34f;   // Narrowest a stepper's value can be
        public const float PillW = 48f;   // Sun pill width
        public const float PillH = 22f;   // Sun pill height
        public const float RingMargin = 4f;   // Gap between the ring and the screen edge
        public const float RecedeHole = 150f;   // Smallest radius of the clear area around the pointer
        public const float RecedeHoleExtra = 70f;   // Added to the clear area around the pointer, beyond 0.9 of the ring's width
        public const float HaloMin = 6f;   // Softness of the ring's glow at its least (it grows with the ring's width)
        public const float HaloMax = 22f;   // Softness of the ring's glow at its most
        public const float Tick = 11f;   // The tick on a chosen option
        public const float ChevronRow = 5f;   // Arrow on a disclosure row (half its height)
        public const float ChevronStepper = 4f;   // Arrow on a stepper (half its height)
        public const float StrokeIcon = 1.3f;   // Line width of the small slider icons
        public const float StrokeChevronStepper = 1.5f;   // Line width of stepper arrows
        public const float StrokeChevronRow = 1.6f;   // Line width of disclosure row arrows
        public const float StrokeTick = 1.8f;   // Line width of the tick
        public const float SunSmall = 2.7f;   // Centre radius of the small sun beside the brightness slider
        public const float TrayStroke = 5f;   // Ring thickness of the tray icon (in a 32 px icon)
        public const uint RinglightWarm = 0xFFFFBA5E;   // Warm end of the colour slider (website: RingLight's page colour)
        public const uint RinglightCool = 0xFFC8DCFE;   // Cool end of the colour slider (website)
        public const uint RinglightGlow = 0xFFFFF0D4;   // The icon's ring, and the tray icon on a dark taskbar (website)
        public const uint RinglightAmber = 0xFFB06800;   // The tray icon on a light taskbar only
        public const uint SurfaceDark = 0xFC202024, SurfaceLight = 0xFCF6F6F8;   // The controls card
        public const uint Pill = 0xA816161A;   // The sun pill. Dark in both themes, because it sits on the light
        public const uint PillHover = 0xE416161A;   // The sun pill while the pointer is over it
        public const uint PillPressed = 0xFF16161A;   // The sun pill while it is held down or dragged
        public const uint PillIcon = 0xF5FFFFFF;   // The sun on the pill
        public const uint OnFill = 0xFFFFFFFF;   // An icon on a coloured fill (the sun on the power icon)
        public const uint TextDark = 0xFFFFFFFF, TextLight = 0xFF1C1C1E;   // Names of things
        public const uint MutedDark = 0x9EEBEBF5, MutedLight = 0xBE3C3C43;   // Notes, and values you can't click
        public const uint DisabledDark = 0x4DEBEBF5, DisabledLight = 0x4D3C3C43;   // Anything you can't use right now
        public const uint LineDark = 0x26FFFFFF, LineLight = 0x21000000;   // The card's edge and dividers
        public const uint HoverDark = 0x16FFFFFF, HoverLight = 0x10000000;   // The pointer is over a row or button
        public const uint PressedDark = 0x28FFFFFF, PressedLight = 0x1C000000;   // A row or button is held down
        public const uint FocusDark = 0xFFFFFFFF, FocusLight = 0xFF1C1C1E;   // The keyboard focus outline
        public const uint ActionDark = 0xFF2997FF, ActionLight = 0xFF006AD6;   // A value you can change: slider fill, arrows, clickable values
        public const uint OnDark = 0xFF30D158, OnLight = 0xFF34C759;   // The light, or a switch, is on
        public const uint OffDark = 0xFF4A4A50, OffLight = 0xFFD0D0D6;   // The light, or a switch, is off; the empty part of a slider
        public const uint DangerDark = 0xFFFF6961, DangerLight = 0xFFD70015;   // Quit only
        public const uint Knob = 0xFFFFFFFF;   // Slider and switch knobs
        public const uint KnobPressed = 0xFFE5E5EA;   // A slider knob while it is held down or dragged
        public const uint KnobEdge = 0x28000000;   // The thin edge round a plain slider knob
        public const uint KnobShadow = 0x3C000000;   // The shadow under a plain slider knob
        public const uint ColourKnobEdge = 0x2E000000;   // The thin edge round the colour slider knob
        public const uint ColourKnobShadow = 0x46000000;   // The shadow under the colour slider knob
        public const uint CardShadow = 0x40000000;   // The darkest point of the card's shadow
        public const uint Clear = 0x00000000;   // Nothing: the see-through background of the ring, pill, card and tray icon
        public const int AlphaDisabledSwitch = 110;   // A switch that can't be used is drawn at this strength
        public const int AlphaDisabledKnob = 150;   // The knob of a switch that can't be used
        // Windows contrast themes: When a Windows contrast theme is on, the card is drawn only in that theme's own colours, never the kit's (Microsoft's rule for contrast themes).
        public static Color ContrastSurface { get { return SystemColors.Window; } }   // The card
        public static Color ContrastText { get { return SystemColors.WindowText; } }   // Names of things
        public static Color ContrastMuted { get { return SystemColors.WindowText; } }   // Notes. Microsoft keeps greyed text for things you can't use
        public static Color ContrastDisabled { get { return SystemColors.GrayText; } }   // Anything you can't use right now
        public static Color ContrastLine { get { return SystemColors.WindowText; } }   // The card's edge and dividers
        public static Color ContrastHover { get { return SystemColors.Highlight; } }   // An outline round what the pointer is over
        public static Color ContrastPressed { get { return SystemColors.WindowText; } }   // An outline round what is held down
        public static Color ContrastFocus { get { return SystemColors.WindowText; } }   // The keyboard focus outline
        public static Color ContrastAction { get { return SystemColors.Highlight; } }   // A value you can change: slider fill, arrows, clickable values
        public static Color ContrastOn { get { return SystemColors.Highlight; } }   // The light, or a switch, is on
        public static Color ContrastOnFill { get { return SystemColors.HighlightText; } }   // On a highlight fill: the sun on the power icon, the knob of an on switch
        public static Color ContrastOff { get { return SystemColors.WindowText; } }   // The light, or a switch, is off (drawn as an outline); the empty part of a slider
        public static Color ContrastKnob { get { return SystemColors.Window; } }   // A slider knob, edged in the text colour
        public static Color ContrastDanger { get { return SystemColors.WindowText; } }   // Quit. Contrast themes have no red
        // The colour of the light from warm (0) to cool (1). The ring and the colour slider both use this.
        public static readonly float[] SliderPos = { 0f, 0.2f, 0.3f, 0.37f, 0.41f, 0.47f, 0.52f, 0.6f, 0.7f, 0.8f, 0.9f, 1f };
        public static readonly int[][] SliderCol = {
            new[] { 255, 186, 94 }, new[] { 255, 214, 161 }, new[] { 255, 225, 187 }, new[] { 255, 235, 210 },
            new[] { 255, 244, 230 }, new[] { 255, 255, 255 }, new[] { 252, 253, 255 }, new[] { 243, 247, 253 },
            new[] { 234, 241, 254 }, new[] { 222, 233, 252 }, new[] { 206, 224, 254 }, new[] { 200, 220, 254 } };
        public static Color C(uint argb) { return Color.FromArgb(unchecked((int)argb)); }
        public static Color Pick(bool dark, uint darkColour, uint lightColour) { return C(dark ? darkColour : lightColour); }
    }
    // </kit>

    // ------------------------------------------------------------------ colour and drawing helpers
    static class Tint
    {
        // The colour temperature track, warm on the left and cool on the right, as measured from Apple's slider.
        // The table is the kit's slider-stops.
        static readonly float[] Pos = Kit.SliderPos;
        static readonly int[][] Col = Kit.SliderCol;

        public static Color Track(float p)
        {
            p = Math.Max(0f, Math.Min(1f, p));
            for (int i = 1; i < Pos.Length; i++)
            {
                if (p > Pos[i]) continue;
                float t = (p - Pos[i - 1]) / (Pos[i] - Pos[i - 1]);
                return Color.FromArgb((int)(Col[i - 1][0] + (Col[i][0] - Col[i - 1][0]) * t + 0.5f),
                                      (int)(Col[i - 1][1] + (Col[i][1] - Col[i - 1][1]) * t + 0.5f),
                                      (int)(Col[i - 1][2] + (Col[i][2] - Col[i - 1][2]) * t + 0.5f));
            }
            return Color.FromArgb(Col[Col.Length - 1][0], Col[Col.Length - 1][1], Col[Col.Length - 1][2]);
        }

        public static ColorBlend Blend()
        {
            var b = new ColorBlend(Pos.Length);
            for (int i = 0; i < Pos.Length; i++) { b.Positions[i] = Pos[i]; b.Colors[i] = Color.FromArgb(Col[i][0], Col[i][1], Col[i][2]); }
            return b;
        }

        static Color Whiten(Color c, float w)
        {
            return Color.FromArgb((int)(c.R + (255 - c.R) * w + 0.5f), (int)(c.G + (255 - c.G) * w + 0.5f), (int)(c.B + (255 - c.B) * w + 0.5f));
        }

        // The band is near-white along its centre line and carries the tint at its edges.
        public static Color Edge(int temp) { return Whiten(Track(temp / 100f), 0.50f); }
        public static Color Core(int temp) { return Whiten(Track(temp / 100f), 0.85f); }
    }

    static class Gfx
    {
        public static GraphicsPath RoundRect(float x, float y, float w, float h, float r)
        {
            var p = new GraphicsPath();
            if (w <= 0.02f || h <= 0.02f) { p.AddRectangle(new RectangleF(x, y, Math.Max(w, 0.02f), Math.Max(h, 0.02f))); return p; }
            r = Math.Max(0.01f, Math.Min(r, Math.Min(w, h) / 2f));
            float d = r * 2;
            p.AddArc(x, y, d, d, 180, 90);
            p.AddArc(x + w - d, y, d, d, 270, 90);
            p.AddArc(x + w - d, y + h - d, d, d, 0, 90);
            p.AddArc(x, y + h - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        public static void Sun(Graphics g, float cx, float cy, float r, Color c, float penW)
        {
            using (var b = new SolidBrush(c)) g.FillEllipse(b, cx - r, cy - r, 2 * r, 2 * r);
            using (var p = new Pen(c, penW))
            {
                p.StartCap = LineCap.Round; p.EndCap = LineCap.Round;
                for (int i = 0; i < 8; i++)
                {
                    double a = i * Math.PI / 4;
                    float r1 = r * 1.8f, r2 = r * 2.6f, ca = (float)Math.Cos(a), sa = (float)Math.Sin(a);
                    g.DrawLine(p, cx + ca * r1, cy + sa * r1, cx + ca * r2, cy + sa * r2);
                }
            }
        }

        // A sun over two short lines: the colour temperature icon.
        public static void WarmIcon(Graphics g, float cx, float cy, float s, Color c)
        {
            float r = 2.3f * s, sy = cy - 2.2f * s;
            using (var b = new SolidBrush(c)) g.FillEllipse(b, cx - r, sy - r, 2 * r, 2 * r);
            using (var p = new Pen(c, 1.3f * s))
            {
                p.StartCap = LineCap.Round; p.EndCap = LineCap.Round;
                for (int i = 0; i < 5; i++)
                {
                    double a = Math.PI + i * Math.PI / 4;
                    float ca = (float)Math.Cos(a), sa = (float)Math.Sin(a);
                    g.DrawLine(p, cx + ca * r * 1.8f, sy + sa * r * 1.8f, cx + ca * r * 2.6f, sy + sa * r * 2.6f);
                }
                g.DrawLine(p, cx - 6f * s, cy + 3.2f * s, cx + 6f * s, cy + 3.2f * s);
                g.DrawLine(p, cx - 3.6f * s, cy + 6.4f * s, cx + 3.6f * s, cy + 6.4f * s);
            }
        }

        public static void Check(Graphics g, float x, float y, float size, Color c, float pw)
        {
            using (var p = new Pen(c, pw))
            {
                p.StartCap = LineCap.Round; p.EndCap = LineCap.Round; p.LineJoin = LineJoin.Round;
                g.DrawLines(p, new[] { new PointF(x, y + size * 0.55f), new PointF(x + size * 0.36f, y + size * 0.9f), new PointF(x + size, y + size * 0.1f) });
            }
        }

        // dir: 0 points right, 1 points down, 2 points left
        public static void Chevron(Graphics g, float cx, float cy, float size, int dir, Color c, float pw)
        {
            using (var p = new Pen(c, pw))
            {
                p.StartCap = LineCap.Round; p.EndCap = LineCap.Round; p.LineJoin = LineJoin.Round;
                if (dir == 1) g.DrawLines(p, new[] { new PointF(cx - size, cy - size / 2), new PointF(cx, cy + size / 2), new PointF(cx + size, cy - size / 2) });
                else if (dir == 2) g.DrawLines(p, new[] { new PointF(cx + size / 2, cy - size), new PointF(cx - size / 2, cy), new PointF(cx + size / 2, cy + size) });
                else g.DrawLines(p, new[] { new PointF(cx - size / 2, cy - size), new PointF(cx + size / 2, cy), new PointF(cx - size / 2, cy + size) });
            }
        }
    }

    // ------------------------------------------------------------------ the ring itself
    // Geometry follows Apple's Edge Light: a band of even thickness hugging the usable screen area,
    // with large concentric rounded corners, a white core, tinted edges and a soft halo.
    class RingRenderer
    {
        public const ushort None = 0xFFFF;
        const float Halo = 0.24f;

        public int W, H;
        public float Band, Margin, Ri, Sigma, Reach;
        public RectangleF Outer;

        ushort[] idx;               // per pixel: distance from the band's centre line, in quarter pixels
        int[] row;
        byte[] lutA = new byte[0], lutR = new byte[0], lutG = new byte[0], lutB = new byte[0];
        int[] lutPixel = new int[0];
        readonly int[] holeF = new int[1024];
        int dimA, dimPixel, midY0 = 1, midY1, holeKeyR = -1;
        float holeKeyS = -1f;

        // "Brightness" is the width of the band, as on the Mac.
        public static float BandFor(int brightness, int workW, int workH)
        {
            // Sized from the short side, so a portrait screen gets the same proportions as a landscape one.
            float side = Math.Min(workW, workH);
            float t = side * (0.012f + 0.148f * brightness / 100f);
            return Math.Max(2f, Math.Min(t, side * 0.30f));
        }

        public static int HoleRadius(float scale, float band) { return (int)Math.Max(Kit.RecedeHole * scale, 0.9f * band + Kit.RecedeHoleExtra * scale); }

        public void Geometry(int w, int h, Rectangle work, float scale, int brightness)
        {
            W = w; H = h;
            if (idx == null || idx.Length != w * h) idx = new ushort[w * h];
            if (row == null || row.Length != w) row = new int[w];

            Band = BandFor(brightness, work.Width, work.Height);
            Margin = (float)Math.Round(Kit.RingMargin * scale);
            float ox0 = work.Left + Margin, oy0 = work.Top + Margin, ox1 = work.Right - Margin, oy1 = work.Bottom - Margin;
            Outer = RectangleF.FromLTRB(ox0, oy0, ox1, oy1);
            float half = Band / 2f;
            float innerW = ox1 - ox0 - 2 * Band, innerH = oy1 - oy0 - 2 * Band;
            Ri = Math.Max(0f, Math.Min(0.11f * Math.Min(work.Width, work.Height), Math.Min(innerW, innerH) / 2f));
            // The halo: a soft edge glow that has all but gone within about one band width.
            Sigma = Math.Max(Kit.HaloMin * scale, Math.Min(0.24f * Band, Kit.HaloMax * scale));
            Reach = half + 5f * Sigma;

            // Signed distance to the band's centre line, a rounded rectangle of radius rc.
            float rc = Ri + half;
            float ccx = (ox0 + ox1) / 2f, ccy = (oy0 + oy1) / 2f;
            float hx = (ox1 - ox0) / 2f - half - rc, hy = (oy1 - oy0) / 2f - half - rc;
            float midLimit = Math.Min(0f, rc - Reach);   // rows at least this far inside are all identical

            midY0 = 1; midY1 = 0;
            ushort[] midRow = null;
            for (int y = 0, n = 0; y < h; y++, n += w)
            {
                float qy = Math.Abs(y + 0.5f - ccy) - hy;
                if (qy <= midLimit)
                {
                    if (midRow == null) { midRow = new ushort[w]; FillRow(midRow, 0, w, midLimit, ccx, hx, rc); midY0 = y; }
                    midY1 = y;
                    Buffer.BlockCopy(midRow, 0, idx, n * 2, w * 2);
                }
                else FillRow(idx, n, w, qy, ccx, hx, rc);
            }
        }

        void FillRow(ushort[] dst, int off, int w, float qy, float ccx, float hx, float rc)
        {
            float qy2 = qy * qy, reach = Reach;
            bool corner = qy > 0f;
            for (int x = 0; x < w; x++)
            {
                float qx = Math.Abs(x + 0.5f - ccx) - hx;
                float sd = corner && qx > 0f ? (float)Math.Sqrt(qx * qx + qy2) - rc : (qx > qy ? qx : qy) - rc;
                if (sd < 0f) sd = -sd;
                dst[off + x] = sd < reach ? (ushort)(sd * 4f + 0.5f) : None;
            }
        }

        // Colour, halo and the dimming of everything that is not light.
        public void Look(int temp, int dimAlpha)
        {
            int len = (int)(Reach * 4f) + 2;
            if (lutA.Length != len) { lutA = new byte[len]; lutR = new byte[len]; lutG = new byte[len]; lutB = new byte[len]; lutPixel = new int[len]; }
            Color core = Tint.Core(temp), edge = Tint.Edge(temp);
            float half = Band / 2f;
            double tail = Math.Exp(-5.0);
            dimA = Math.Max(0, Math.Min(255, dimAlpha));
            dimPixel = dimA << 24;
            for (int i = 0; i < len; i++)
            {
                float a = i / 4f, alpha, r, g, b;
                if (a <= half - 0.5f)
                {
                    float d = a / half, k = d * d;
                    r = core.R + (edge.R - core.R) * k; g = core.G + (edge.G - core.G) * k; b = core.B + (edge.B - core.B) * k;
                    alpha = 1f;
                }
                else
                {
                    r = edge.R; g = edge.G; b = edge.B;
                    float e = a - half;
                    float halo = e <= 0f ? Halo : (float)(Halo * (Math.Exp(-e / Sigma) - tail) / (1.0 - tail));
                    if (halo < 0f) halo = 0f;
                    float cov = Math.Max(0f, Math.Min(1f, half + 0.5f - a));
                    alpha = cov + (1f - cov) * halo;
                }
                int la = (int)(alpha * 255f + 0.5f);
                lutA[i] = (byte)la;
                lutR[i] = (byte)(r * alpha + 0.5f); lutG[i] = (byte)(g * alpha + 0.5f); lutB[i] = (byte)(b * alpha + 0.5f);
                int A = la + (dimA * (255 - la) + 127) / 255;
                lutPixel[i] = (A << 24) | (lutR[i] << 16) | (lutG[i] << 8) | lutB[i];
            }
        }

        public void Paint(IntPtr bits)
        {
            int[] lut = lutPixel, r = row; ushort[] ix = idx;
            int dp = dimPixel, w = W;
            long basePtr = bits.ToInt64();
            bool midReady = false;
            for (int y = 0, n = 0; y < H; y++, n += w)
            {
                bool mid = y >= midY0 && y <= midY1;
                if (!mid || !midReady)
                {
                    for (int x = 0; x < w; x++) { int k = ix[n + x]; r[x] = k == None ? dp : lut[k]; }
                    midReady = mid;
                }
                Marshal.Copy(r, 0, new IntPtr(basePtr + (long)n * 4), w);
            }
        }

        // The soft gap that follows the pointer: full strength inside 42% of the radius, easing out to the rim.
        public void SetHole(int r1, float strength)
        {
            if (r1 == holeKeyR && strength == holeKeyS) return;
            holeKeyR = r1; holeKeyS = strength;
            float r0 = 0.42f * r1;
            for (int i = 0; i < 1024; i++)
            {
                float d = r1 * (float)Math.Sqrt(i / 1023.0);
                float g = d <= r0 ? 0f : (d - r0) / (r1 - r0);
                g = g * g * (3f - 2f * g);
                holeF[i] = (int)(256f * (1f - strength * (1f - g)) + 0.5f);
            }
        }

        public void PaintBox(IntPtr bits, Rectangle box, bool hole, int hx, int hy, int r1)
        {
            int x0 = Math.Max(0, box.Left), x1 = Math.Min(W, box.Right), y0 = Math.Max(0, box.Top), y1 = Math.Min(H, box.Bottom);
            if (x1 <= x0 || y1 <= y0) return;
            long r1sq = (long)r1 * r1, basePtr = bits.ToInt64();
            int da = dimA, dp = dimPixel;
            for (int y = y0; y < y1; y++)
            {
                int n = y * W;
                long dy2 = (long)(y - hy) * (y - hy);
                for (int x = x0; x < x1; x++)
                {
                    int k = idx[n + x], px;
                    if (k == None) px = dp;
                    else if (!hole) px = lutPixel[k];
                    else
                    {
                        long d2 = (long)(x - hx) * (x - hx) + dy2;
                        if (d2 >= r1sq) px = lutPixel[k];
                        else
                        {
                            int f = holeF[(int)(d2 * 1023 / r1sq)];
                            int la = lutA[k] * f >> 8;
                            int A = la + (da * (255 - la) + 127) / 255;
                            px = (A << 24) | ((lutR[k] * f >> 8) << 16) | ((lutG[k] * f >> 8) << 8) | (lutB[k] * f >> 8);
                        }
                    }
                    row[x] = px;
                }
                Marshal.Copy(row, x0, new IntPtr(basePtr + ((long)n + x0) * 4), x1 - x0);
            }
        }

        // True when a box lies wholly in the clear middle, so there is nothing to carve.
        public bool LightFree(Rectangle box)
        {
            float half = Band / 2f, ins = half + Math.Max(Reach, Ri + half) + 1f;
            return box.Left >= Outer.Left + ins && box.Top >= Outer.Top + ins && box.Right <= Outer.Right - ins && box.Bottom <= Outer.Bottom - ins;
        }
    }

    // ------------------------------------------------------------------ windows
    // A top-level window drawn with per-pixel transparency from its own bitmap.
    class LayeredWindow : Form
    {
        protected IntPtr MemDC, Bits;
        protected int SurfW, SurfH;
        public Rectangle Area { get; set; }   // where the window is on screen, in real pixels
        public byte Alpha = 255;
        IntPtr hBmp, oldBmp, scratch;
        readonly int extraEx; readonly IntPtr ownerHandle; readonly bool noActivate;

        public LayeredWindow(int extraEx, IntPtr owner, bool noActivate)
        {
            this.extraEx = extraEx; ownerHandle = owner; this.noActivate = noActivate;
            FormBorderStyle = FormBorderStyle.None;
            ShowInTaskbar = false;
            StartPosition = FormStartPosition.Manual;
            AutoScaleMode = AutoScaleMode.None;
            scratch = Marshal.AllocHGlobal(64);
        }

        protected override CreateParams CreateParams
        {
            get
            {
                var cp = base.CreateParams;
                cp.ExStyle |= Native.WS_EX_LAYERED | Native.WS_EX_TOOLWINDOW | Native.WS_EX_TOPMOST | extraEx;
                if (ownerHandle != IntPtr.Zero) cp.Parent = ownerHandle;
                return cp;
            }
        }

        // The pill and the controls are owned by the light's window. Windows always keeps an owned window above its
        // owner, so the controls can never end up under the light. WinForms gives any window that is kept off the
        // taskbar a hidden owner of its own once the window exists, replacing the one asked for above, so the real
        // owner is put back here.
        // The light's own window is given no owner at all (as a tool window it stays off the taskbar anyway). That
        // makes it the program's first window in the eyes of Windows, and so the one that a polite request to
        // close the program from outside ("taskkill" without /F, for instance) is sent to: see OnFormClosing.
        // Left with WinForms' hidden owner, such a request went to the tray icon's hidden window instead, which
        // removed the tray icon and left the program running.
        protected override void CreateHandle()
        {
            base.CreateHandle();
            if (IsHandleCreated) Native.SetOwner(Handle, ownerHandle);
        }

        protected override void WndProc(ref Message m)
        {
            // These windows are sized and placed by the app alone, in real pixels. Left to itself, WinForms would
            // resize one that moves to a screen with a different scale.
            if (m.Msg == 0x02E0) { m.Result = IntPtr.Zero; return; }   // WM_DPICHANGED
            // WinForms' own note of why a window is closing is not cleared when a close is called off, so the
            // two reasons that matter are taken from the messages themselves (see OnFormClosing).
            if (m.Msg == 0x0011) sessionEnding = true;                                    // Windows asks to shut down
            else if (m.Msg == 0x0016 && m.WParam == IntPtr.Zero) sessionEnding = false;   // the shutdown was called off
            else if (m.Msg == 0x0112 && ((int)m.WParam.ToInt64() & 0xFFF0) == 0xF060) userClose = true;   // Alt+F4
            base.WndProc(ref m);
        }
        bool sessionEnding, userClose;

        protected override bool ShowWithoutActivation { get { return noActivate; } }
        protected override void OnPaintBackground(PaintEventArgs e) { }
        protected override void OnPaint(PaintEventArgs e) { }

        // Only the app itself may destroy these windows: it goes on using them until it quits. Alt+F4 is ignored.
        // A close that comes from outside (Task Manager's "End task", an installer asking the program to close)
        // is taken as a request to quit, so the app shuts down properly instead of running on with no windows.
        public bool AllowClose;
        public Action CloseRequested;
        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            bool byUser = userClose;
            userClose = false;
            // Windows shutting down is let through; so is the app's own closing. Anything else is refused, and
            // unless it was Alt+F4 it is passed on as a request to quit.
            if (!AllowClose && !sessionEnding)
            {
                e.Cancel = true;
                if (!byUser && CloseRequested != null)
                    try { BeginInvoke(CloseRequested); } catch { }
            }
            base.OnFormClosing(e);
        }

        protected void EnsureSurface(int w, int h)
        {
            if (w == SurfW && h == SurfH && MemDC != IntPtr.Zero) return;
            FreeSurface();
            if (w <= 0 || h <= 0) return;
            IntPtr screen = Native.GetDC(IntPtr.Zero);
            MemDC = Native.CreateCompatibleDC(screen);
            Native.ReleaseDC(IntPtr.Zero, screen);
            var bi = new Native.BITMAPINFOHEADER();
            bi.biSize = 40; bi.biWidth = w; bi.biHeight = -h; bi.biPlanes = 1; bi.biBitCount = 32;
            hBmp = Native.CreateDIBSection(MemDC, ref bi, 0, out Bits, IntPtr.Zero, 0);
            if (hBmp == IntPtr.Zero) { Native.DeleteDC(MemDC); MemDC = IntPtr.Zero; Bits = IntPtr.Zero; return; }
            oldBmp = Native.SelectObject(MemDC, hBmp);
            SurfW = w; SurfH = h;
        }

        void FreeSurface()
        {
            if (MemDC == IntPtr.Zero) return;
            Native.SelectObject(MemDC, oldBmp);
            Native.DeleteObject(hBmp);
            Native.DeleteDC(MemDC);
            MemDC = IntPtr.Zero; Bits = IntPtr.Zero; hBmp = IntPtr.Zero; SurfW = SurfH = 0;
        }

        protected Bitmap WrapSurface() { return new Bitmap(SurfW, SurfH, SurfW * 4, PixelFormat.Format32bppPArgb, Bits); }

        // content=false changes only the overall opacity; a dirty rectangle limits the upload to that part.
        public bool Present(bool content, Rectangle dirty)
        {
            if (!IsHandleCreated || MemDC == IntPtr.Zero || scratch == IntPtr.Zero) return false;
            var info = new Native.ULWINFO();
            info.cbSize = Marshal.SizeOf(typeof(Native.ULWINFO));
            Marshal.WriteByte(scratch, 24, 0); Marshal.WriteByte(scratch, 25, 0); Marshal.WriteByte(scratch, 26, Alpha); Marshal.WriteByte(scratch, 27, 1);
            info.pblend = IntPtr.Add(scratch, 24);
            info.dwFlags = 2;
            if (content)
            {
                Marshal.WriteInt32(scratch, 0, Area.X); Marshal.WriteInt32(scratch, 4, Area.Y);
                Marshal.WriteInt32(scratch, 8, SurfW); Marshal.WriteInt32(scratch, 12, SurfH);
                Marshal.WriteInt32(scratch, 16, 0); Marshal.WriteInt32(scratch, 20, 0);
                info.pptDst = scratch; info.psize = IntPtr.Add(scratch, 8); info.hdcSrc = MemDC; info.pptSrc = IntPtr.Add(scratch, 16);
                if (!dirty.IsEmpty)
                {
                    Marshal.WriteInt32(scratch, 32, dirty.Left); Marshal.WriteInt32(scratch, 36, dirty.Top);
                    Marshal.WriteInt32(scratch, 40, dirty.Right); Marshal.WriteInt32(scratch, 44, dirty.Bottom);
                    info.prcDirty = IntPtr.Add(scratch, 32);
                }
            }
            return Native.UpdateLayeredWindowIndirect(Handle, ref info);
        }

        // Keeping a window out of screen captures needs Windows 10 version 2004 (build 19041) or later. On older
        // versions the same request blacks the window out in captures instead, which for the light would mean the
        // whole screen, so there it is never asked for.
        public static readonly bool CanHideFromCapture = Native.OsBuild() >= 19041;

        public void SetCaptureHidden(bool hide)
        {
            try { if (IsHandleCreated) Native.SetWindowDisplayAffinity(Handle, hide && CanHideFromCapture ? 0x11u : 0u); } catch { }
        }

        // Brings the window to the front. Raising the light takes the pill and the controls with it, as its owned
        // windows; raising one of those must not drag the light along (0x200 tells Windows to leave the owner be).
        public void Raise()
        {
            uint flags = 0x1 | 0x2 | 0x10;
            if (ownerHandle != IntPtr.Zero) flags |= 0x200;
            if (IsHandleCreated && Visible) Native.SetWindowPos(Handle, new IntPtr(-1), 0, 0, 0, 0, flags);
        }

        protected override void Dispose(bool disposing)
        {
            FreeSurface();
            if (scratch != IntPtr.Zero) { Marshal.FreeHGlobal(scratch); scratch = IntPtr.Zero; }
            base.Dispose(disposing);
        }
    }

    // The light: covers one screen, never takes focus, and lets every click through.
    class RingWindow : LayeredWindow
    {
        public readonly RingRenderer R = new RingRenderer();
        float scale = 1f, holeS;
        bool holeDrawn; Rectangle holeBox; int holeX, holeY, holeR;

        public RingWindow() : base(Native.WS_EX_TRANSPARENT | Native.WS_EX_NOACTIVATE, IntPtr.Zero, true) { }

        public bool Ready { get { return Bits != IntPtr.Zero && R.W > 0; } }

        public void Rebuild(Mon m, int brightness, int temp, int dimAlpha)
        {
            // The window covers the usable area only, so the glow and the dimming are never drawn over the taskbar.
            scale = m.Scale; Area = m.Work;
            EnsureSurface(m.Work.Width, m.Work.Height);
            if (Bits == IntPtr.Zero) return;
            R.Geometry(SurfW, SurfH, new Rectangle(0, 0, SurfW, SurfH), scale, brightness);
            R.Look(temp, dimAlpha);
            Repaint();
        }

        public void Relook(int temp, int dimAlpha)
        {
            if (!Ready) return;
            R.Look(temp, dimAlpha);
            Repaint();
        }

        void Repaint()
        {
            R.Paint(Bits);
            if (holeDrawn) { R.SetHole(holeR, holeS); R.PaintBox(Bits, holeBox, true, holeX, holeY, holeR); }
            Present(true, Rectangle.Empty);
        }

        // Moves the gap in the light to the pointer; strength 0 closes it.
        public void UpdateHole(int sx, int sy, float strength)
        {
            if (!Ready) return;
            int lx = sx - Area.X, ly = sy - Area.Y, r1 = RingRenderer.HoleRadius(scale, R.Band);
            bool want = strength > 0.004f;
            var nb = new Rectangle(lx - r1, ly - r1, 2 * r1 + 1, 2 * r1 + 1);
            if (want && R.LightFree(nb)) want = false;
            if (!want && !holeDrawn) return;
            if (want && holeDrawn && lx == holeX && ly == holeY && r1 == holeR && strength == holeS) return;
            Rectangle dirty = !holeDrawn ? nb : (want ? Rectangle.Union(holeBox, nb) : holeBox);
            dirty.Intersect(new Rectangle(0, 0, SurfW, SurfH));
            if (want) R.SetHole(r1, strength);
            holeDrawn = want; holeBox = nb; holeX = lx; holeY = ly; holeR = r1; holeS = strength;
            if (dirty.Width <= 0 || dirty.Height <= 0) return;
            R.PaintBox(Bits, dirty, want, lx, ly, r1);
            Present(true, dirty);
        }
    }

    // The small pill on the top of the ring that opens the controls. It can be dragged along the top band,
    // out of the way of whatever sits under it (many programs put a search box in the middle of their title bar).
    class HandleWindow : LayeredWindow
    {
        public bool Hot, Pressed;   // the pointer is over the pill; the pill is held down or being dragged
        public Action Tapped;
        public Action<int> Dragged;   // the pill's new left edge, in screen pixels
        bool down, moved; int downX, startLeft;

        public HandleWindow(IntPtr owner) : base(Native.WS_EX_NOACTIVATE, owner, true) { Cursor = Cursors.Hand; }

        // The straight part of the top band, between the two corners, that the pill may sit on (in ring-window pixels).
        public static void Span(RingRenderer r, float sc, out float left, out float right)
        {
            int hw = (int)Math.Round(Kit.PillW * sc);
            float ro = r.Ri + r.Band;
            left = r.Outer.Left + ro; right = r.Outer.Right - ro - hw;
            if (right < left) left = right = (r.Outer.Left + r.Outer.Right - hw) / 2f;
        }

        // origin is the ring window's top-left corner on screen; pill is 0 (far left) to 1000 (far right).
        public static Rectangle RectFor(Rectangle origin, RingRenderer r, float sc, int pill)
        {
            int hw = (int)Math.Round(Kit.PillW * sc), hh = (int)Math.Round(Kit.PillH * sc);
            float left, right;
            Span(r, sc, out left, out right);
            float x = left + (right - left) * Math.Max(0, Math.Min(1000, pill)) / 1000f;
            float y = r.Band >= hh + Kit.Space2 * sc ? r.Outer.Top + (r.Band - hh) / 2f : r.Outer.Top + Kit.Space1 * sc;
            return new Rectangle(origin.X + (int)Math.Round(x), origin.Y + (int)Math.Round(y), hw, hh);
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left) return;
            down = true; moved = false; downX = Cursor.Position.X; startLeft = Area.X;
            Pressed = true; Render();
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (!down) return;
            // If the button was let go somewhere this window never heard about (the light was switched off or the
            // PC locked in mid-drag), the drag is over.
            if ((Control.MouseButtons & MouseButtons.Left) == 0) { down = false; if (Pressed) { Pressed = false; Render(); } return; }
            int dx = Cursor.Position.X - downX;
            if (!moved && Math.Abs(dx) < SystemInformation.DragSize.Width) return;
            moved = true;
            if (Dragged != null) Dragged(startLeft + dx);
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (e.Button != MouseButtons.Left || !down) return;
            down = false;
            Pressed = false; Render();
            if (!moved && Tapped != null) Tapped();
        }

        // hot: the pointer is over it; pressed: it is held down or being dragged
        public static void DrawPill(Graphics g, float w, float h, bool hot, bool pressed)
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using (var p = Gfx.RoundRect(0.5f, 0.5f, w - 1f, h - 1f, (h - 1f) / 2f))
            using (var b = new SolidBrush(Kit.C(pressed ? Kit.PillPressed : hot ? Kit.PillHover : Kit.Pill)))
                g.FillPath(b, p);
            Gfx.Sun(g, w / 2f, h / 2f, h * 0.15f, Kit.C(Kit.PillIcon), Math.Max(1.2f, h * 0.075f));
        }

        public void Place(Rectangle r)
        {
            Area = r;
            EnsureSurface(r.Width, r.Height);
            Render();
        }

        public void Render()
        {
            if (Bits == IntPtr.Zero) return;
            using (var bmp = WrapSurface())
            using (var g = Graphics.FromImage(bmp)) { g.Clear(Color.Transparent); DrawPill(g, SurfW, SurfH, Hot, Pressed); }
            Present(true, Rectangle.Empty);
        }

        protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); Hot = true; Render(); }
        protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); Hot = false; Render(); }
    }

    class Hit { public string Id; public RectangleF R; public bool Slider, Stepper; public float X0, X1; }

    // The controls, laid out like the Edge Light section of the Mac's video menu.
    // Every colour, size and font comes from the design kit (the Kit class, from design/tokens.json; see DESIGN.md).
    class PanelWindow : LayeredWindow
    {
        public bool LightOn, Auto, Recede, HideCapture, Boost, BoostAvailable, Startup, More, MultiScreen;
        public bool CaptureAvailable = true;   // false on versions of Windows that cannot keep a window out of captures
        public int Brightness, Temp, Dim;
        public string Subtitle = "", BoostNote = "", ScreenLabel = "", HotkeyLine = "", AutoNote = "when your camera is on";
        // The schedule for automatic mode: 0 always, 1 in low light, 2 sunset to sunrise, 3 set hours.
        // SchedOpen: its section is opened out, like "More options". LowLight: this PC has a light sensor; without one,
        // "In low light" is shown greyed out with the reason, like every choice this PC can't use.
        static readonly string[] WhenNames = { "Always", "In low light", "Sunset to sunrise", "Set hours" };
        public bool SchedOpen, LowLight;
        public int When;
        public string WhenNote = "", WhenPlace = "", LuxText = "", MarginText = "", FromText = "", ToText = "";
        // A stepper value at the end of its range: its arrow that way is greyed out.
        public bool LuxAtMin, LuxAtMax, MarginAtMin, MarginAtMax;
        // The screens, for the Screen list inside More options: their names, a note on each (its size), the one in use,
        // and whether the list is opened out.
        public string[] ScreenNames = new string[0], ScreenNotes = new string[0];
        public int Screen;
        public bool ScreenOpen;
        public Action<string> Clicked;
        public Action<string, int> Slid;
        public DateTime LastHidden = DateTime.MinValue;

        float s = 1f, fontScale = -1f;
        int shadow, cardW, cardH, anchorX, anchorY;
        bool anchorBottom; Rectangle clampTo;
        float fullScale; bool darkNow;                        // the size and theme asked for when the card was opened
        readonly Stopwatch sinceShift = new Stopwatch();      // see OnMouseUp
        Point shiftAt;
        readonly List<Hit> hits = new List<Hit>();
        // The keyboard's stops, top to bottom: Tab and the up and down arrow keys move between them. The focus outline
        // shows only once a key has moved it (keyNav), never for the mouse, as in Windows.
        readonly List<Hit> stops = new List<Hit>();
        string hot, drag, pressed, focus;
        bool keyNav;
        // for the tests
        internal List<Hit> Stops { get { return stops; } }
        internal string FocusId { get { return focus; } }
        internal bool KeyNav { get { return keyNav; } }
        // A Windows contrast theme is on: the card takes the theme's own colours (Kit.Contrast...), and hover and
        // pressed are outlines instead of fills.
        bool contrast;
        Font fTitle, fBody, fSemi, fNote;
        Color cCard, cLine, cText, cSub, cDisabled, cOff, cHover, cPressed, cAction, cOn, cDanger, cFocus, cOnFill, cKnob;

        static readonly StringFormat SF = MakeFormat();
        static readonly Bitmap measBmp = new Bitmap(1, 1);
        static readonly Graphics Meas = MakeMeas();

        static StringFormat MakeFormat()
        {
            var f = new StringFormat(StringFormat.GenericTypographic);
            f.FormatFlags |= StringFormatFlags.NoWrap | StringFormatFlags.MeasureTrailingSpaces;
            return f;
        }

        static Graphics MakeMeas()
        {
            var g = Graphics.FromImage(measBmp);
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            return g;
        }

        public PanelWindow(IntPtr owner) : base(0, owner, false) { KeyPreview = true; }

        public bool Dragging { get { return drag != null; } }

        void SetScale(float scale, bool dark)
        {
            s = scale;
            shadow = (int)Math.Round(Kit.CardShadowSpread * s);
            cardW = (int)Math.Round(Kit.CardWidth * s);
            if (contrast)
            {
                cCard = Kit.ContrastSurface; cLine = Kit.ContrastLine; cText = Kit.ContrastText; cSub = Kit.ContrastMuted;
                cDisabled = Kit.ContrastDisabled; cOff = Kit.ContrastOff; cHover = Kit.ContrastHover; cPressed = Kit.ContrastPressed;
                cAction = Kit.ContrastAction; cOn = Kit.ContrastOn; cDanger = Kit.ContrastDanger; cFocus = Kit.ContrastFocus;
                cOnFill = Kit.ContrastOnFill; cKnob = Kit.ContrastKnob;
            }
            else
            {
                cCard = Kit.Pick(dark, Kit.SurfaceDark, Kit.SurfaceLight);
                cLine = Kit.Pick(dark, Kit.LineDark, Kit.LineLight);
                cText = Kit.Pick(dark, Kit.TextDark, Kit.TextLight);
                cSub = Kit.Pick(dark, Kit.MutedDark, Kit.MutedLight);
                cDisabled = Kit.Pick(dark, Kit.DisabledDark, Kit.DisabledLight);
                cOff = Kit.Pick(dark, Kit.OffDark, Kit.OffLight);
                cHover = Kit.Pick(dark, Kit.HoverDark, Kit.HoverLight);
                cPressed = Kit.Pick(dark, Kit.PressedDark, Kit.PressedLight);
                cAction = Kit.Pick(dark, Kit.ActionDark, Kit.ActionLight);
                cOn = Kit.Pick(dark, Kit.OnDark, Kit.OnLight);
                cDanger = Kit.Pick(dark, Kit.DangerDark, Kit.DangerLight);
                cFocus = Kit.Pick(dark, Kit.FocusDark, Kit.FocusLight);
                cOnFill = Kit.C(Kit.OnFill);
                cKnob = Kit.C(Kit.Knob);
            }
            if (fontScale == s) return;
            DisposeFonts();
            fTitle = new Font(Kit.FontSemibold, Kit.TextTitle * s, FontStyle.Regular, GraphicsUnit.Pixel);
            fBody = new Font(Kit.FontRegular, Kit.TextBody * s, FontStyle.Regular, GraphicsUnit.Pixel);
            fSemi = new Font(Kit.FontSemibold, Kit.TextBody * s, FontStyle.Regular, GraphicsUnit.Pixel);
            fNote = new Font(Kit.FontRegular, Kit.TextNote * s, FontStyle.Regular, GraphicsUnit.Pixel);
            fontScale = s;
        }

        void DisposeFonts()
        {
            foreach (var f in new[] { fTitle, fBody, fSemi, fNote }) if (f != null) f.Dispose();
            fTitle = fBody = fSemi = fNote = null;
        }

        // ---- drawing primitives
        float TextW(Graphics g, string t, Font f) { return g.MeasureString(t, f, 100000, SF).Width; }
        void Txt(Graphics g, string t, Font f, Color c, float x, float y) { using (var b = new SolidBrush(c)) g.DrawString(t, f, b, x, y, SF); }
        void TxtMid(Graphics g, string t, Font f, Color c, float x, float rowY, float rowH) { Txt(g, t, f, c, x, rowY + (rowH - f.GetHeight(g)) / 2f); }

        // Two lines (a name over a note), centred together in a row.
        void TxtTwo(Graphics g, string top, Font fTop, Color cTop, string bottom, Font fBottom, Color cBottom, float x, float rowY, float rowH)
        {
            float h1 = fTop.GetHeight(g), h2 = fBottom.GetHeight(g), y = rowY + (rowH - h1 - h2) / 2f;
            Txt(g, top, fTop, cTop, x, y);
            Txt(g, bottom, fBottom, cBottom, x, y + h1);
        }

        void AddHit(string id, float x, float y, float w, float h) { hits.Add(new Hit { Id = id, R = new RectangleF(x, y, w, h) }); }
        void AddStop(string id, float x, float y, float w, float h, bool slider, bool stepper)
        {
            stops.Add(new Hit { Id = id, R = new RectangleF(x, y, w, h), Slider = slider, Stepper = stepper });
        }
        // A keyboard stop on a whole row, on the same shape as the row's hover fill.
        void RowStop(string id, float y, float h, bool slider)
        {
            float inset = Kit.Space3 * s;
            AddStop(id, inset, y + Kit.Space1 * s / 2f, cardW - 2 * inset, h - Kit.Space1 * s, slider, false);
        }
        void AddSlider(string id, float x0, float x1, float y, float h, float knobW)
        {
            hits.Add(new Hit { Id = id, R = new RectangleF(x0 - Kit.Space3 * s, y, x1 - x0 + 2 * Kit.Space3 * s, h), Slider = true, X0 = x0 + knobW / 2f, X1 = x1 - knobW / 2f });
        }

        // The hover or pressed fill behind a whole clickable row. Its corners follow the card's: the card's radius
        // less the gap between them.
        void HoverBg(Graphics g, string id, float y, float h)
        {
            if (hot != id && pressed != id) return;
            float inset = Kit.Space3 * s;
            HoverShape(g, inset, y + Kit.Space1 * s / 2f, cardW - 2 * inset, h - Kit.Space1 * s, pressed == id);
        }

        // The hover or pressed shape: a fill, or in a contrast theme an outline, so the text on it keeps the theme's contrast.
        void HoverShape(Graphics g, float x, float y, float w, float h, bool down)
        {
            using (var p = Gfx.RoundRect(x, y, w, h, Kit.RadiusSmall * s))
            {
                if (contrast) using (var pen = new Pen(down ? cPressed : cHover, Kit.FocusOuter * s)) g.DrawPath(pen, p);
                else using (var b = new SolidBrush(down ? cPressed : cHover)) g.FillPath(b, p);
            }
        }

        // The keyboard focus outline: a 2 px line in the focus colour, outside a 1 px line in the card's colour, round
        // the focused stop. Drawn last, so nothing covers it.
        void FocusRing(Graphics g)
        {
            if (!keyNav || focus == null) return;
            Hit f = FindStop(focus);
            if (f == null) return;
            float i = Kit.FocusInner * s, o = Kit.FocusOuter * s, r = Kit.RadiusSmall * s;
            using (var p = Gfx.RoundRect(f.R.X - i / 2f, f.R.Y - i / 2f, f.R.Width + i, f.R.Height + i, r + i / 2f))
            using (var pen = new Pen(cCard, i)) g.DrawPath(pen, p);
            float e = i + o / 2f;
            using (var p = Gfx.RoundRect(f.R.X - e, f.R.Y - e, f.R.Width + 2 * e, f.R.Height + 2 * e, r + e))
            using (var pen = new Pen(cFocus, o)) g.DrawPath(pen, p);
        }

        void DrawToggle(Graphics g, float x, float y, bool on, bool enabled)
        {
            float tw = Kit.SwitchW * s, th = Kit.SwitchH * s, inset = Kit.Space1 * s;
            // In a contrast theme an off switch is an outline with a knob in the text colour, and one that can't be
            // used is in the theme's greyed-out colour.
            Color c = on ? cOn : cOff, knob = contrast ? (on ? cOnFill : cOff) : cKnob;
            if (!enabled)
            {
                if (contrast) { c = cDisabled; knob = on ? cCard : cDisabled; }
                else { c = Color.FromArgb(Kit.AlphaDisabledSwitch, c); knob = Color.FromArgb(Kit.AlphaDisabledKnob, knob); }
            }
            using (var p = Gfx.RoundRect(x, y, tw, th, th / 2f))
            {
                if (contrast && !on) using (var pen = new Pen(c, 1f)) g.DrawPath(pen, p);
                else using (var b = new SolidBrush(c)) g.FillPath(b, p);
            }
            float k = th - 2 * inset, kx = on ? x + tw - k - inset : x + inset;
            using (var b = new SolidBrush(knob)) g.FillEllipse(b, kx, y + inset, k, k);
        }

        void DrawKnob(Graphics g, float cx, float cy, float kw, float kh, bool held)
        {
            if (!contrast)
                using (var p = Gfx.RoundRect(cx - kw / 2f, cy - kh / 2f + s, kw, kh, kh / 2f))
                using (var b = new SolidBrush(Kit.C(Kit.KnobShadow))) g.FillPath(b, p);
            using (var p = Gfx.RoundRect(cx - kw / 2f, cy - kh / 2f, kw, kh, kh / 2f))
            {
                // in a contrast theme: the theme's background, edged in its text colour; held, the highlight
                Color fill = contrast ? (held ? cAction : cKnob) : Kit.C(held ? Kit.KnobPressed : Kit.Knob);
                using (var b = new SolidBrush(fill)) g.FillPath(b, p);
                using (var pen = new Pen(contrast ? cText : Kit.C(Kit.KnobEdge), 1f)) g.DrawPath(pen, p);
            }
        }

        // One plain slider, the same for Brightness and Dim.
        void DrawSlider(Graphics g, string id, float x0, float x1, float cy, int value)
        {
            float kw = Kit.SliderKnobW * s, kh = Kit.SliderKnobH * s, th = Kit.SliderTrack * s;
            float a = x0 + kw / 2f, b = x1 - kw / 2f, kx = a + (b - a) * value / 100f;
            using (var p = Gfx.RoundRect(x0, cy - th / 2f, x1 - x0, th, th / 2f))
            using (var br = new SolidBrush(cOff)) g.FillPath(br, p);
            if (kx - x0 > th)
                using (var p = Gfx.RoundRect(x0, cy - th / 2f, kx - x0, th, th / 2f))
                using (var br = new SolidBrush(cAction)) g.FillPath(br, p);
            DrawKnob(g, kx, cy, kw, kh, drag == id);
        }

        void DrawTemp(Graphics g, float x0, float x1, float cy, int value)
        {
            float th = Kit.ColourTrack * s, a = x0 + th / 2f, b = x1 - th / 2f, kx = a + (b - a) * value / 100f;
            using (var p = Gfx.RoundRect(x0, cy - th / 2f, x1 - x0, th, th / 2f))
            using (var br = new LinearGradientBrush(new PointF(x0 - 1, 0), new PointF(x1 + 1, 0), Color.Transparent, Color.Transparent))
            {
                br.InterpolationColors = Tint.Blend();
                g.FillPath(br, p);
                using (var pen = new Pen(cLine, 1f)) g.DrawPath(pen, p);
            }
            float d = th, inner = Kit.ColourKnobInner * s;
            using (var br = new SolidBrush(Kit.C(Kit.ColourKnobShadow))) g.FillEllipse(br, kx - d / 2f, cy - d / 2f + s, d, d);
            using (var br = new SolidBrush(Kit.C(drag == "temp" ? Kit.KnobPressed : Kit.Knob))) g.FillEllipse(br, kx - d / 2f, cy - d / 2f, d, d);
            using (var br = new SolidBrush(Tint.Track(value / 100f))) g.FillEllipse(br, kx - inner / 2f, cy - inner / 2f, inner, inner);
            using (var pen = new Pen(Kit.C(Kit.ColourKnobEdge), 1f)) g.DrawEllipse(pen, kx - d / 2f, cy - d / 2f, d, d);
        }

        float Divider(Graphics g, bool draw, float y)
        {
            float pad = Kit.Space5 * s;
            if (draw) using (var pen = new Pen(cLine, 1f)) g.DrawLine(pen, pad, y + 0.5f, cardW - pad, y + 0.5f);
            return y + 1 + Kit.Space2 * s;
        }

        // One choice of a few. A choice this PC can't use is greyed out, with the reason as its note, and can't be clicked.
        float Radio(Graphics g, bool draw, string id, string label, string note, bool selected, bool enabled, float y)
        {
            float rowH = Kit.RowOption * s, pad = Kit.Space5 * s, tx = pad + Kit.IndentOption * s, tick = Kit.Tick * s;
            if (draw)
            {
                if (enabled) HoverBg(g, id, y, rowH);
                if (selected) Gfx.Check(g, pad + Kit.Space2 * s, y + (rowH - tick) / 2f, tick, enabled ? cText : cDisabled, Kit.StrokeTick * s);
                TxtMid(g, label, fBody, enabled ? cText : cDisabled, tx, y, rowH);
                if (note != null) TxtMid(g, note, fNote, cSub, tx + TextW(g, label, fBody) + Kit.Space3 * s, y, rowH);
            }
            if (enabled) { AddHit(id, 0, y, cardW, rowH); RowStop(id, y, rowH, false); }
            return y + rowH;
        }

        // A named switch: click anywhere on the row to flip it.
        float Switch(Graphics g, bool draw, string id, string label, string note, bool on, bool enabled, float y)
        {
            float pad = Kit.Space5 * s, rowH = (note != null ? Kit.RowTall : Kit.Row) * s;
            if (draw)
            {
                if (enabled) HoverBg(g, id, y, rowH);
                Color c = enabled ? cText : cDisabled;
                if (note != null) TxtTwo(g, label, fBody, c, note, fNote, cSub, pad, y, rowH);
                else TxtMid(g, label, fBody, c, pad, y, rowH);
                DrawToggle(g, cardW - pad - Kit.SwitchW * s, y + (rowH - Kit.SwitchH * s) / 2f, on, enabled);
            }
            if (enabled) { AddHit(id, 0, y, cardW, rowH); RowStop(id, y, rowH, false); }
            return y + rowH;
        }

        // A row that opens a section, or a list of choices with the present one named in blue on the right.
        float Disclosure(Graphics g, bool draw, string id, string label, string value, bool open, float y)
        {
            float pad = Kit.Space5 * s, rowH = Kit.Row * s;
            if (draw)
            {
                HoverBg(g, id, y, rowH);
                TxtMid(g, label, fBody, cText, pad, y, rowH);
                Color arrow = value != null ? cAction : cSub;
                if (value != null) TxtMid(g, value, fBody, cAction, cardW - pad - (Kit.Space5 + Kit.Space2) * s - TextW(g, value, fBody), y, rowH);
                Gfx.Chevron(g, cardW - pad - Kit.ChevronRow * s, y + rowH / 2f, Kit.ChevronRow * s, open ? 1 : 0, arrow, Kit.StrokeChevronRow * s);
            }
            AddHit(id, 0, y, cardW, rowH);
            RowStop(id, y, rowH, false);
            return y + rowH;
        }

        // A value with a small arrow either side: click an arrow, or roll the mouse wheel over it, to change it.
        // Each arrow is drawn in the middle of its own 28 by 28 click area, which is also its hover fill.
        // An arrow that can't go any further is greyed out and can't be clicked.
        float Stepper(Graphics g, bool draw, string id, string value, float x, float y, float rowH, bool atMin, bool atMax)
        {
            float cw = Kit.StepperArrow * s, tw = TextW(g, value, fBody), vw = Math.Max(tw, Kit.StepperValue * s) + Kit.Space2 * s;
            float fy = y + Kit.Space1 * s / 2f, fh = rowH - Kit.Space1 * s;
            if (draw)
            {
                foreach (string end in new[] { "-", "+" })
                {
                    if (hot != id + end && pressed != id + end) continue;
                    if (end == "-" ? atMin : atMax) continue;
                    HoverShape(g, end == "-" ? x : x + cw + vw, fy, cw, fh, pressed == id + end);
                }
                Gfx.Chevron(g, x + cw / 2f, y + rowH / 2f, Kit.ChevronStepper * s, 2, atMin ? cDisabled : cAction, Kit.StrokeChevronStepper * s);
                TxtMid(g, value, fBody, cText, x + cw + (vw - tw) / 2f, y, rowH);
                Gfx.Chevron(g, x + cw + vw + cw / 2f, y + rowH / 2f, Kit.ChevronStepper * s, 0, atMax ? cDisabled : cAction, Kit.StrokeChevronStepper * s);
            }
            if (!atMin) AddHit(id + "-", x, y, cw, rowH);
            AddHit(id + "v", x + cw, y, vw, rowH);
            if (!atMax) AddHit(id + "+", x + cw + vw, y, cw, rowH);
            AddStop(id, x, fy, cw + vw + cw, fh, false, true);
            return x + cw + vw + cw;
        }

        float StepRow(Graphics g, bool draw, float ind, float y, string label, string id, string value, bool atMin, bool atMax)
        {
            float rowH = Kit.RowOption * s;
            float width = 2 * Kit.StepperArrow * s + Math.Max(TextW(g, value, fBody), Kit.StepperValue * s) + Kit.Space2 * s;
            if (draw) TxtMid(g, label, fNote, cSub, ind, y, rowH);
            // its right arrow's click area ends where a row's hover fill does
            Stepper(g, draw, id, value, cardW - Kit.Space3 * s - width, y, rowH, atMin, atMax);
            return y + rowH;
        }

        float NoteRow(Graphics g, bool draw, float ind, float y, string left, string right)
        {
            float rowH = Kit.RowNote * s, pad = Kit.Space5 * s;
            if (draw)
            {
                TxtMid(g, left, fNote, cSub, ind, y, rowH);
                if (!string.IsNullOrEmpty(right))
                {
                    float rw = TextW(g, right, fNote), rx = cardW - pad - rw;
                    if (rx > ind + TextW(g, left, fNote) + Kit.Space3 * s) TxtMid(g, right, fNote, cSub, rx, y, rowH);
                }
            }
            return y + rowH;
        }

        // One pass lays the controls out and records where they are; with draw=true it also paints them.
        void Compose(Graphics g, bool draw)
        {
            hits.Clear();
            stops.Clear();
            float pad = Kit.Space5 * s, w = cardW, y = Kit.Space2 * s;

            // the RingLight row: click anywhere on it to switch the light
            float rowH = Kit.RowHeader * s, ic = Kit.PowerIcon * s, tx = pad + ic + Kit.Space4 * s;
            if (draw)
            {
                HoverBg(g, "power", y, rowH);
                // in a contrast theme the light-off icon is an outline, with the sun in the text colour
                bool ring = contrast && !LightOn;
                if (ring) using (var pen = new Pen(cOff, 1f)) g.DrawEllipse(pen, pad, y + (rowH - ic) / 2f, ic, ic);
                else using (var b = new SolidBrush(LightOn ? cOn : cOff)) g.FillEllipse(b, pad, y + (rowH - ic) / 2f, ic, ic);
                Gfx.Sun(g, pad + ic / 2f, y + rowH / 2f, ic * 0.125f, ring ? cOff : cOnFill, Math.Max(1.2f, ic * 0.06f));
                TxtTwo(g, "RingLight", fTitle, cText, Subtitle, fNote, cSub, tx, y, rowH);
                DrawToggle(g, w - pad - Kit.SwitchW * s, y + (rowH - Kit.SwitchH * s) / 2f, LightOn, true);
            }
            AddHit("power", 0, y, w, rowH);
            RowStop("power", y, rowH, false);
            y += rowH;

            float sx0 = pad + Kit.IconColumn * s, sx1 = w - pad, iconX = pad + (Kit.IconColumn * s - Kit.Space4 * s) / 2f;
            rowH = Kit.Row * s;
            if (draw)
            {
                Gfx.Sun(g, iconX, y + rowH / 2f, Kit.SunSmall * s, cSub, Kit.StrokeIcon * s);
                DrawSlider(g, "brightness", sx0, sx1, y + rowH / 2f, Brightness);
            }
            AddSlider("brightness", sx0, sx1, y, rowH, Kit.SliderKnobW * s);
            RowStop("brightness", y, rowH, true);
            y += rowH;

            if (draw)
            {
                Gfx.WarmIcon(g, iconX, y + rowH / 2f, s, cSub);
                DrawTemp(g, sx0, sx1, y + rowH / 2f, Temp);
            }
            AddSlider("temp", sx0, sx1, y, rowH, Kit.ColourTrack * s);
            RowStop("temp", y, rowH, true);
            y += rowH + Kit.Space2 * s;
            y = Divider(g, draw, y);

            if (draw) TxtMid(g, "Turn RingLight On", fSemi, cText, pad, y, rowH);
            y += rowH;
            y = Radio(g, draw, "auto", "Automatically", AutoNote, Auto, true, y);
            y = Radio(g, draw, "manual", "Manually", null, !Auto, true, y);
            y += Kit.Space2 * s;
            y = Divider(g, draw, y);

            if (Auto)
            {
                // The schedule: a row that opens to show the choices, with the present choice named on the row. In
                // automatic mode the light comes on when a camera is in use AND the chosen schedule is satisfied.
                y = Disclosure(g, draw, "sched", "Schedule", WhenNames[Math.Max(0, Math.Min(3, When))], SchedOpen, y);
                if (SchedOpen)
                {
                    for (int i = 0; i < 4; i++)
                    {
                        // "in low light" needs a light sensor: without one it stays in the list, greyed out, saying why
                        bool usable = i != 1 || LowLight;
                        y = Radio(g, draw, "when:" + i, WhenNames[i], usable ? null : "needs a light sensor", When == i && usable, usable, y);
                    }
                    // the setting that goes with the chosen schedule
                    float ind = pad + Kit.IndentOption * s;
                    if (When == 1 && LowLight)
                    {
                        y = NoteRow(g, draw, ind, y, WhenNote, null);
                        y = StepRow(g, draw, ind, y, "Turn on below", "lux", LuxText, LuxAtMin, LuxAtMax);
                    }
                    else if (When == 2)
                    {
                        y = NoteRow(g, draw, ind, y, WhenNote, WhenPlace);
                        y = StepRow(g, draw, ind, y, "Start early, end late by", "margin", MarginText, MarginAtMin, MarginAtMax);
                    }
                    else if (When == 3)
                    {
                        rowH = Kit.RowOption * s;
                        float x = ind;
                        if (draw) TxtMid(g, "From", fNote, cSub, x, y, rowH);
                        x += TextW(g, "From", fNote) + Kit.Space1 * s;
                        x = Stepper(g, draw, "from", FromText, x, y, rowH, false, false) + Kit.Space2 * s;
                        if (draw) TxtMid(g, "to", fNote, cSub, x, y, rowH);
                        x += TextW(g, "to", fNote) + Kit.Space1 * s;
                        Stepper(g, draw, "to", ToText, x, y, rowH, false, false);
                        y += rowH;
                    }
                    y += Kit.Space2 * s;
                }
                y = Divider(g, draw, y);
            }

            y = Disclosure(g, draw, "more", "More options", null, More, y);

            if (More)
            {
                rowH = Kit.Row * s;
                float dx0 = w - pad - Kit.DimSliderLength * s;
                if (draw)
                {
                    TxtMid(g, "Dim rest of screen", fBody, cText, pad, y, rowH);
                    DrawSlider(g, "dim", dx0, sx1, y + rowH / 2f, Dim);
                }
                AddSlider("dim", dx0, sx1, y, rowH, Kit.SliderKnobW * s);
                RowStop("dim", y, rowH, true);
                y += rowH;
                // Boost can always be switched off, even on a screen that cannot be boosted.
                y = Switch(g, draw, "boost", "Boost screen brightness", BoostNote, Boost, BoostAvailable || Boost, y);
                y = Switch(g, draw, "recede", "Recede from pointer", null, Recede, true, y);
                y = Switch(g, draw, "capture", "Hide from screen sharing", CaptureAvailable ? "Also hidden from screenshots" : "Needs Windows 10 version 2004 or later",
                    HideCapture && CaptureAvailable, CaptureAvailable, y);
                y = Switch(g, draw, "startup", "Start with Windows", null, Startup, true, y);
                if (MultiScreen)
                {
                    // the screen the light is on: a list like Schedule's, with a tick on the one in use
                    y = Disclosure(g, draw, "screen", "Screen", ScreenLabel, ScreenOpen, y);
                    if (ScreenOpen)
                        for (int i = 0; i < ScreenNames.Length; i++)
                            y = Radio(g, draw, "scr:" + i, ScreenNames[i], i < ScreenNotes.Length ? ScreenNotes[i] : null, Screen == i, true, y);
                }
                y += Kit.Space2 * s;
            }
            y = Divider(g, draw, y);

            rowH = Kit.Row * s;
            float qw = TextW(g, "Quit", fSemi), qpad = Kit.Space3 * s;
            if (draw)
            {
                TxtMid(g, HotkeyLine, fNote, cSub, pad, y, rowH);
                if (hot == "quit" || pressed == "quit")
                    HoverShape(g, w - pad - qw - qpad, y + Kit.Space3 * s, qw + 2 * qpad, rowH - 2 * Kit.Space3 * s, pressed == "quit");
                TxtMid(g, "Quit", fSemi, cDanger, w - pad - qw, y, rowH);
            }
            AddHit("quit", w - pad - qw - qpad, y + Kit.Space2 * s, qw + 2 * qpad, rowH - 2 * Kit.Space2 * s);
            AddStop("quit", w - pad - qw - qpad, y + Kit.Space3 * s, qw + 2 * qpad, rowH - 2 * Kit.Space3 * s, false, false);
            y += rowH;
            cardH = (int)Math.Ceiling(y);
            if (draw) FocusRing(g);
        }

        // The soft shadow under the card. It depends only on the card's size, so it is drawn once and kept:
        // the panel is repainted on every step of a slider drag and the shadow is the costly part.
        Bitmap shadowBmp;

        void EnsureShadow()
        {
            int W = cardW + 2 * shadow, H = cardH + 2 * shadow;
            if (shadowBmp != null && shadowBmp.Width == W && shadowBmp.Height == H) return;
            if (shadowBmp != null) shadowBmp.Dispose();
            shadowBmp = new Bitmap(W, H, PixelFormat.Format32bppPArgb);
            using (var g = Graphics.FromImage(shadowBmp))
            {
                g.Clear(Color.Transparent);
                // nested rounded rectangles, each replacing the one outside it with a slightly darker value
                g.SmoothingMode = SmoothingMode.None;
                g.CompositingMode = CompositingMode.SourceCopy;
                float rad = Kit.RadiusCard * s;
                Color shade = Kit.C(Kit.CardShadow);
                int n = shadow - (int)Math.Ceiling(Kit.Space2 * s);
                for (int i = n; i >= 1; i--)
                {
                    float k = 1f - i / (float)n;
                    int a = (int)(shade.A * k * k);
                    if (a <= 0) continue;
                    using (var p = Gfx.RoundRect(shadow - i, shadow - i + Kit.Space1 * s, cardW + 2 * i, cardH + 2 * i, rad + i))
                    using (var b = new SolidBrush(Color.FromArgb(a, shade))) g.FillPath(b, p);
                }
            }
        }

        void PaintAll(Graphics g)
        {
            float rad = Kit.RadiusCard * s;
            EnsureShadow();
            g.CompositingMode = CompositingMode.SourceCopy;
            g.DrawImageUnscaled(shadowBmp, 0, 0);
            g.CompositingMode = CompositingMode.SourceOver;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
            using (var p = Gfx.RoundRect(shadow, shadow, cardW, cardH, rad))
            using (var b = new SolidBrush(cCard)) g.FillPath(b, p);
            using (var p = Gfx.RoundRect(shadow + 0.5f, shadow + 0.5f, cardW - 1, cardH - 1, rad - 0.5f))
            using (var pen = new Pen(cLine, 1f)) g.DrawPath(pen, p);
            g.TranslateTransform(shadow, shadow);
            Compose(g, true);
            g.ResetTransform();
        }

        // For previews: the panel as a picture, without a window.
        public Bitmap RenderBitmap(float scale, bool dark)
        {
            contrast = false;
            SetScale(scale, dark);
            Compose(Meas, false);
            var bmp = new Bitmap(cardW + 2 * shadow, cardH + 2 * shadow, PixelFormat.Format32bppPArgb);
            using (var g = Graphics.FromImage(bmp)) PaintAll(g);
            return bmp;
        }

        // For previews: the card in a contrast theme (the theme Windows has now), and with the pointer over hotId
        // and the keyboard on focusId.
        public Bitmap RenderBitmap(float scale, bool dark, bool contrastTheme, string hotId, string focusId)
        {
            Bitmap b;
            hot = hotId; focus = focusId; keyNav = focusId != null;
            if (!contrastTheme) b = RenderBitmap(scale, dark);
            else
            {
                contrast = true;
                SetScale(scale, dark);
                Compose(Meas, false);
                b = new Bitmap(cardW + 2 * shadow, cardH + 2 * shadow, PixelFormat.Format32bppPArgb);
                using (var g = Graphics.FromImage(b)) PaintAll(g);
                contrast = false;
            }
            hot = null; focus = null; keyNav = false;
            return b;
        }

        // Windows' Text size setting (Settings > Accessibility > Text size), from 1 to 2.25. The card grows with it.
        internal static float TextScale()
        {
            try
            {
                using (var k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Accessibility"))
                {
                    object v = k == null ? null : k.GetValue("TextScaleFactor");
                    if (v is int) return Math.Max(100, Math.Min(225, (int)v)) / 100f;
                }
            }
            catch (Exception ex) { Log.Write("Text size setting could not be read; using 100%."); Log.Write(ex); }
            return 1f;
        }

        public void Render()
        {
            if (fTitle == null) return;
            Compose(Meas, false);
            // A card too tall for the screen's usable area is drawn smaller, so that all of it can be reached
            // (a small or heavily scaled screen with a section opened out). The height goes with the scale, so
            // the height at full size follows from the present one.
            if (fullScale > 0f && clampTo.Height > 200)
            {
                float want = FitScale(fullScale, cardH * fullScale / s, clampTo.Height);
                if (Math.Abs(want - s) > 0.004f * fullScale) { SetScale(want, darkNow); Compose(Meas, false); }
            }
            int margin = (int)Math.Round(Kit.Space3 * s);
            int cx = anchorX - cardW / 2, cy = anchorBottom ? anchorY - cardH : anchorY;
            cx = Math.Max(clampTo.Left + margin, Math.Min(cx, clampTo.Right - margin - cardW));
            cy = Math.Max(clampTo.Top + margin, Math.Min(cy, clampTo.Bottom - margin - cardH));
            Area = new Rectangle(cx - shadow, cy - shadow, cardW + 2 * shadow, cardH + 2 * shadow);
            EnsureSurface(Area.Width, Area.Height);
            if (Bits == IntPtr.Zero) return;
            using (var bmp = WrapSurface())
            using (var g = Graphics.FromImage(bmp)) PaintAll(g);
            Present(true, Rectangle.Empty);
        }

        // The scale that fits a card of height natural (at scale full) into a screen area room pixels tall, keeping a
        // margin, but never below half size.
        internal static float FitScale(float full, float natural, int room)
        {
            float space = room - Kit.Space5 * full;
            return natural > space ? Math.Max(0.5f * full, full * space / natural) : full;
        }

        // ax is the horizontal centre of the card; ay is its top edge, or its bottom edge when bottom=true.
        public void ShowAt(int ax, int ay, bool bottom, Rectangle clamp, float scale, bool dark, bool activate)
        {
            if (!IsHandleCreated) { IntPtr h = Handle; GC.KeepAlive(h); }
            // the card grows with Windows' Text size; Render shrinks it back if it would not fit the screen
            scale *= TextScale();
            contrast = SystemInformation.HighContrast;
            fullScale = scale; darkNow = dark;
            SetScale(scale, dark);
            anchorX = ax; anchorY = ay; anchorBottom = bottom; clampTo = clamp;
            hot = null; drag = null; pressed = null; focus = null; keyNav = false;
            Render();
            if (!Visible) Show();
            if (activate) { Activate(); Native.SetForegroundWindow(Handle); }
        }

        public void HidePanel()
        {
            if (!Visible) return;
            Hide();
            LastHidden = DateTime.Now;
            drag = null; pressed = null; hot = null;
        }

        Hit HitAt(float x, float y)
        {
            for (int i = hits.Count - 1; i >= 0; i--) if (hits[i].R.Contains(x, y)) return hits[i];
            return null;
        }

        internal Hit Find(string id)
        {
            foreach (var h in hits) if (h.Id == id) return h;
            return null;
        }

        internal Hit FindStop(string id)
        {
            foreach (var h in stops) if (h.Id == id) return h;
            return null;
        }

        void SlideTo(Hit h, float x)
        {
            int v = (int)Math.Round((x - h.X0) * 100f / Math.Max(1f, h.X1 - h.X0));
            if (Slid != null) Slid(h.Id, Math.Max(0, Math.Min(100, v)));
        }

        protected override void OnMouseDown(MouseEventArgs e)
        {
            base.OnMouseDown(e);
            if (e.Button != MouseButtons.Left) return;
            // a click that follows at once on one that moved the controls under the pointer: see OnMouseUp
            if (sinceShift.IsRunning && sinceShift.ElapsedMilliseconds < SystemInformation.DoubleClickTime && Cursor.Position == shiftAt) return;
            bool wasKeys = keyNav;
            keyNav = false;   // the focus outline is for the keyboard only
            var h = HitAt(e.X - shadow, e.Y - shadow);
            if (h == null) { if (wasKeys) Redraw(); return; }
            if (h.Slider) { drag = h.Id; SlideTo(h, e.X - shadow); }
            else pressed = h.Id;
            Render();   // the pressed state
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            if (drag != null)
            {
                var d = Find(drag);
                if (d != null) SlideTo(d, e.X - shadow);
                return;
            }
            var h = HitAt(e.X - shadow, e.Y - shadow);
            string id = h != null && !h.Slider ? h.Id : null;
            if (id != hot) { hot = id; Render(); }
        }

        protected override void OnMouseUp(MouseEventArgs e)
        {
            base.OnMouseUp(e);
            if (drag != null) { drag = null; Render(); return; }
            if (pressed == null) return;
            string p = pressed; pressed = null;
            var h = HitAt(e.X - shadow, e.Y - shadow);
            if (h == null || h.Id != p || Clicked == null) { Render(); return; }
            Clicked(p);
            if (IsDisposed || !Visible) return;   // the click was Quit, or closed the controls
            // The click may have moved the controls under the pointer: opened from the tray, the card grows
            // upwards, so the row just clicked is no longer the one under the pointer. A second click that
            // follows at once on the same spot was meant for what was there before, so it is ignored (see
            // OnMouseDown), and the highlight is moved to what is there now.
            Point at = Cursor.Position, q = PointToClient(at);
            var now = HitAt(q.X - shadow, q.Y - shadow);
            string under = now != null && !now.Slider ? now.Id : null;
            if (under != p) { shiftAt = at; sinceShift.Restart(); }
            if (under != hot) { hot = under; Render(); }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (hot != null && Visible) { hot = null; Render(); }
        }

        // Rolling the wheel over a stepper changes its value, the same as clicking its arrows: one step for each
        // notch. A touchpad sends many small movements instead of notches, so they are added up until they make one.
        int wheelSum;
        protected override void OnMouseWheel(MouseEventArgs e)
        {
            base.OnMouseWheel(e);
            var h = HitAt(e.X - shadow, e.Y - shadow);
            string id = h == null || h.Slider ? null : h.Id;
            if (id == null || Clicked == null || !(id.EndsWith("-") || id.EndsWith("+") || id.EndsWith("v"))) { wheelSum = 0; return; }
            wheelSum += e.Delta;
            string stem = id.Substring(0, id.Length - 1);
            for (int n = 0; Math.Abs(wheelSum) >= 120 && n < 8; n++)
            {
                bool up = wheelSum > 0;
                wheelSum += up ? -120 : 120;
                Clicked(stem + (up ? "+" : "-"));
            }
            if (Math.Abs(wheelSum) >= 120) wheelSum = 0;
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Escape) HidePanel();
            base.OnKeyDown(e);
        }

        // The keyboard: Tab and Shift+Tab, or the down and up arrow keys, move between the controls; Space or Enter
        // clicks the one with the focus (flips a switch, picks a choice, opens a list); the left and right arrow keys
        // move a slider or a stepper. Esc closes the card (OnKeyDown).
        protected override bool ProcessCmdKey(ref Message msg, Keys keyData)
        {
            if (Visible && HandleKey(keyData)) return true;
            return base.ProcessCmdKey(ref msg, keyData);
        }

        internal bool HandleKey(Keys keys)
        {
            if ((keys & (Keys.Control | Keys.Alt)) != 0 || stops.Count == 0) return false;
            Keys key = keys & Keys.KeyCode;
            if (key == Keys.Tab || key == Keys.Down || key == Keys.Up)
            {
                int step = key == Keys.Up || (key == Keys.Tab && (keys & Keys.Shift) != 0) ? -1 : 1, at = -1;
                for (int i = 0; i < stops.Count; i++) if (stops[i].Id == focus) at = i;
                // the first key press shows where the focus is; after that, each press moves it
                if (at < 0) at = step > 0 ? 0 : stops.Count - 1;
                else if (keyNav) at = (at + step + stops.Count) % stops.Count;
                focus = stops[at].Id; keyNav = true; hot = null;
                Redraw();
                return true;
            }
            Hit f = keyNav ? FindStop(focus) : null;
            if (f == null) return false;
            if (key == Keys.Left || key == Keys.Right)
            {
                int dir = key == Keys.Right ? 1 : -1;
                if (f.Slider && Slid != null)
                {
                    int v = f.Id == "brightness" ? Brightness : f.Id == "temp" ? Temp : Dim;
                    Slid(f.Id, Math.Max(0, Math.Min(100, v + dir * KeyStep)));
                }
                else if (f.Stepper && Clicked != null)
                {
                    string end = dir > 0 ? "+" : "-";
                    if (Find(f.Id + end) != null) Clicked(f.Id + end);   // not past its limit
                }
                Redraw();
                return true;
            }
            if ((key == Keys.Space || key == Keys.Enter) && !f.Slider && !f.Stepper && Clicked != null)
            {
                Clicked(f.Id);
                Redraw();
                return true;
            }
            return false;
        }

        void Redraw() { if (!IsDisposed && Visible) Render(); }

        // How far one press of an arrow key moves a slider, out of 100.
        const int KeyStep = 5;

        protected override void OnDeactivate(EventArgs e)
        {
            base.OnDeactivate(e);
            HidePanel();
        }

        // Alt+F4 on the controls just puts them away, like Escape.
        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            base.OnFormClosing(e);
            if (e.Cancel) HidePanel();
        }

        protected override void Dispose(bool disposing)
        {
            DisposeFonts();
            if (shadowBmp != null) { shadowBmp.Dispose(); shadowBmp = null; }
            base.Dispose(disposing);
        }
    }

    // ------------------------------------------------------------------ screen brightness boost
    static class DisplayInfo
    {
        [StructLayout(LayoutKind.Sequential)] struct LUID { public uint Low; public int High; }
        [StructLayout(LayoutKind.Sequential)] struct PATH_SOURCE { public LUID adapterId; public uint id, modeInfoIdx, statusFlags; }
        [StructLayout(LayoutKind.Sequential)] struct RATIONAL { public uint Num, Den; }
        [StructLayout(LayoutKind.Sequential)]
        struct PATH_TARGET
        {
            public LUID adapterId; public uint id, modeInfoIdx, outputTechnology, rotation, scaling;
            public RATIONAL refreshRate; public uint scanLineOrdering; public int targetAvailable; public uint statusFlags;
        }
        [StructLayout(LayoutKind.Sequential)] struct PATH_INFO { public PATH_SOURCE source; public PATH_TARGET target; public uint flags; }
        [StructLayout(LayoutKind.Sequential, Size = 64)] struct MODE_INFO { public uint infoType, id; public LUID adapterId; }
        [StructLayout(LayoutKind.Sequential)] struct HEADER { public uint type, size; public LUID adapterId; public uint id; }
        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct SOURCE_NAME { public HEADER header; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string name; }

        [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
        [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint numPaths, [Out] PATH_INFO[] paths, ref uint numModes, [Out] MODE_INFO[] modes, IntPtr topo);
        [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref SOURCE_NAME req);

        // True for a laptop's built-in panel.
        public static bool IsInternal(string device)
        {
            try
            {
                uint np, nm;
                if (GetDisplayConfigBufferSizes(2, out np, out nm) != 0) return false;
                var paths = new PATH_INFO[np]; var modes = new MODE_INFO[nm];
                if (QueryDisplayConfig(2, ref np, paths, ref nm, modes, IntPtr.Zero) != 0) return false;
                for (int i = 0; i < np; i++)
                {
                    var sn = new SOURCE_NAME();
                    sn.header.type = 1; sn.header.size = (uint)Marshal.SizeOf(typeof(SOURCE_NAME));
                    sn.header.adapterId = paths[i].source.adapterId; sn.header.id = paths[i].source.id;
                    if (DisplayConfigGetDeviceInfo(ref sn) != 0 || sn.name != device) continue;
                    uint t = paths[i].target.outputTechnology;
                    return t == 0x80000000u || t == 11 || t == 13 || t == 6;
                }
            }
            catch { }
            return false;
        }
    }

    static class Ddc
    {
        public static bool Read(IntPtr hMon, out int min, out int cur, out int max)
        {
            min = cur = max = 0;
            uint n;
            if (!Native.GetNumberOfPhysicalMonitorsFromHMONITOR(hMon, out n) || n == 0) return false;
            var arr = new Native.PHYSICAL_MONITOR[n];
            if (!Native.GetPhysicalMonitorsFromHMONITOR(hMon, n, arr)) return false;
            try
            {
                uint a, b, c;
                if (!Native.GetMonitorBrightness(arr[0].hPhysicalMonitor, out a, out b, out c)) return false;
                min = (int)a; cur = (int)b; max = (int)c;
                return max > min;
            }
            finally { Native.DestroyPhysicalMonitors(n, arr); }
        }

        public static bool Write(IntPtr hMon, int value)
        {
            uint n;
            if (!Native.GetNumberOfPhysicalMonitorsFromHMONITOR(hMon, out n) || n == 0) return false;
            var arr = new Native.PHYSICAL_MONITOR[n];
            if (!Native.GetPhysicalMonitorsFromHMONITOR(hMon, n, arr)) return false;
            try { return Native.SetMonitorBrightness(arr[0].hPhysicalMonitor, (uint)value); }
            finally { Native.DestroyPhysicalMonitors(n, arr); }
        }
    }

    static class Wmi
    {
        public static bool Read(out int cur)
        {
            cur = 0;
            try
            {
                using (var search = new ManagementObjectSearcher(@"root\WMI", "SELECT CurrentBrightness, Active FROM WmiMonitorBrightness"))
                    foreach (ManagementObject mo in search.Get())
                        using (mo)
                            if (Convert.ToBoolean(mo["Active"])) { cur = Convert.ToInt32(mo["CurrentBrightness"]); return true; }
            }
            catch { }
            return false;
        }

        public static bool Write(int value)
        {
            try
            {
                using (var search = new ManagementObjectSearcher(@"root\WMI", "SELECT * FROM WmiMonitorBrightnessMethods"))
                    foreach (ManagementObject mo in search.Get())
                        using (mo)
                        {
                            mo.InvokeMethod("WmiSetBrightness", new object[] { (uint)1, (byte)Math.Max(0, Math.Min(100, value)) });
                            return true;
                        }
            }
            catch { }
            return false;
        }
    }

    // Raises one screen to full brightness while the light is on and puts it back afterwards.
    // The screen's own brightness is the only way to make the ring brighter than ordinary white.
    // All monitor calls run on one worker thread, which simply moves the screen towards the wanted state.
    class Booster
    {
        readonly object gate = new object();
        readonly AutoResetEvent wake = new AutoResetEvent(false);
        readonly ManualResetEvent idle = new ManualResetEvent(true);
        Settings st; Thread thread;
        bool want, quit; Mon wantMon, probeMon;
        string activeId = ""; int orig = -1, setTo = -1, owedTries;

        public volatile int State;      // 0 unknown, 1 can boost, 2 already at full brightness, 3 not available
        public volatile bool Active;
        public volatile float Comp;     // how much to darken the rest so it looks as it did before the boost
        public Action Changed;

        public void Init(Settings settings)
        {
            st = settings;
            thread = new Thread(Loop);
            thread.IsBackground = true; thread.Name = "RingLight brightness";
            thread.Start();
            wake.Set();
        }

        public void Set(bool on, Mon m) { lock (gate) { want = on; wantMon = m; idle.Reset(); } wake.Set(); }
        public void Probe(Mon m) { lock (gate) { probeMon = m; idle.Reset(); } wake.Set(); }
        // Puts the screen back and stops the worker. Only for when the app, or the Windows session, is really ending.
        public void Shutdown()
        {
            if (thread == null || !thread.IsAlive) return;
            lock (gate) { want = false; quit = true; idle.Reset(); }
            wake.Set();
            idle.WaitOne(4000);
        }

        static bool Read(Mon m, out bool wmi, out int min, out int cur, out int max)
        {
            wmi = false;
            if (Ddc.Read(m.Handle, out min, out cur, out max)) return true;
            if (DisplayInfo.IsInternal(m.Device) && Wmi.Read(out cur)) { wmi = true; min = 0; max = 100; return true; }
            min = cur = max = 0;
            return false;
        }

        static bool Write(Mon m, bool wmi, int value) { return wmi ? Wmi.Write(value) : Ddc.Write(m.Handle, value); }

        // The physical screen with this id, as it is connected right now (with a current handle), or null.
        static Mon Find(string id)
        {
            foreach (var m in Monitors.All()) if (m.Id == id) return m;
            return null;
        }

        void Loop()
        {
            // A boost that an earlier run never undid (it crashed or was killed) is owed back as well.
            try { if (st.BoostDev.Length > 0 && st.BoostOrig >= 0) Owe(st.BoostDev, st.BoostOrig, st.BoostSet); ClearActive(); }
            catch (Exception ex) { Log.Write(ex); }
            while (true)
            {
                // While a screen is owed its old brightness, look for it every few seconds (for the first hour).
                // "timed" marks a pass that is only that periodic look: nothing was asked for, so it must not try
                // the boost again on a screen that has already declined it.
                bool timed = !wake.WaitOne(st.OwedDev.Length > 0 && owedTries < 720 ? 5000 : Timeout.Infinite);
                while (true)
                {
                    bool w; Mon m, p;
                    lock (gate) { w = want; m = wantMon; p = probeMon; probeMon = null; }
                    bool changed = false;
                    try
                    {
                        if (st.OwedDev.Length > 0) PayBack();
                        if (Active && (!w || m == null || m.Id != activeId)) { RestoreCore(); changed = true; }
                        bool tried = false;
                        if (!timed && w && m != null && !Active) { ApplyCore(m); changed = true; tried = true; }
                        // A look at a screen that has just been tried adds nothing, and would overwrite the
                        // verdict "not available" on one that takes the request but does not act on it.
                        if (p != null && !Active && !(tried && p.Id == m.Id)) { ProbeCore(p); changed = true; }
                    }
                    catch (Exception ex) { Log.Write(ex); }
                    timed = false;
                    if (changed) { var c = Changed; if (c != null) c(); }
                    lock (gate)
                    {
                        if (want == w && ReferenceEquals(wantMon, m) && probeMon == null)
                        {
                            idle.Set();
                            if (quit) return;
                            break;
                        }
                    }
                }
            }
        }

        void ProbeCore(Mon asked)
        {
            Mon m = Find(asked.Id);   // look the screen up afresh: the handle we were given may be stale
            bool wmi; int min, cur, max;
            State = m != null && Read(m, out wmi, out min, out cur, out max) ? (cur >= max ? 2 : 1) : 3;
        }

        void ApplyCore(Mon asked)
        {
            Mon m = Find(asked.Id);
            bool wmi; int min, cur, max;
            if (m == null || !Read(m, out wmi, out min, out cur, out max)) { State = 3; return; }
            if (cur >= max) { State = 2; return; }
            // Note the old value in the settings file before touching the screen, so even a crash can be undone.
            st.BoostDev = m.Id; st.BoostOrig = cur; st.BoostSet = max; st.Save();
            if (!Write(m, wmi, max)) { ClearActive(); State = 3; return; }
            // Check what the screen actually did: some ignore the request or stop short of it, and some take a
            // moment to report the new value, so look for up to a second.
            int got = -1, prev = -1;
            for (int i = 0; i < 5; i++)
            {
                Thread.Sleep(i == 0 ? 150 : 200);
                bool wmi2; int min2, cur2, max2;
                if (!Read(m, out wmi2, out min2, out cur2, out max2)) continue;   // no answer this time: ask again
                got = cur2;
                if (got >= max || (got > cur && got == prev)) break;              // it is there, or has risen and settled
                prev = got;
            }
            if (got < 0) got = max;   // it never answered: take it that it worked
            if (got <= cur)
            {
                // The screen says nothing changed. Ask for the old value once more in case the change lands late,
                // so that a screen is never left raised with no note of what it was.
                Write(m, wmi, cur);
                ClearActive(); State = 3; return;
            }
            orig = cur; setTo = got; activeId = m.Id;
            st.BoostSet = got;
            if (st.OwedDev == m.Id) { st.OwedDev = ""; st.OwedOrig = -1; st.OwedSet = -1; }   // superseded by this boost
            st.Save();
            // Rough model of the screen: its lowest setting is about 12% of full output, with gamma 2.2 content.
            double span = Math.Max(1, max - min);
            double before = 0.12 + 0.88 * (cur - min) / span, after = 0.12 + 0.88 * (got - min) / span;
            Comp = (float)(1.0 - Math.Pow(before / after, 1.0 / 2.2));
            State = 1; Active = true;
        }

        void ClearActive()
        {
            if (st.BoostDev.Length == 0 && st.BoostOrig < 0 && st.BoostSet < 0) return;
            st.BoostDev = ""; st.BoostOrig = -1; st.BoostSet = -1; st.Save();
        }

        // Records that a screen could not be put back just now. One such note is kept; a second screen failing
        // before the first is paid back would replace it, which would take two separate mishaps.
        void Owe(string id, int was, int set)
        {
            st.OwedDev = id; st.OwedOrig = was; st.OwedSet = set; owedTries = 0;
            st.Save();
        }

        void RestoreCore()
        {
            if (!Active) return;
            bool done = false;
            Mon m = Find(activeId);
            if (m != null)
            {
                bool wmi; int min, cur, max;
                // Only put it back if it is still where we left it; a change made by hand since then wins.
                if (Read(m, out wmi, out min, out cur, out max)) done = Math.Abs(cur - setTo) > 1 || Write(m, wmi, orig);
            }
            // If the screen is away (unplugged, asleep) or did not answer, it is owed its old brightness.
            if (!done) Owe(activeId, orig, setTo);
            Active = false; Comp = 0f; activeId = ""; orig = setTo = -1;
            ClearActive();
        }

        // Gives a screen back the brightness it is owed, once it can be reached again.
        void PayBack()
        {
            owedTries++;
            if (Active && activeId == st.OwedDev) return;
            Mon m = Find(st.OwedDev);
            if (m == null) return;
            bool wmi; int min, cur, max;
            if (!Read(m, out wmi, out min, out cur, out max)) return;
            if (Math.Abs(cur - st.OwedSet) <= 1 && !Write(m, wmi, st.OwedOrig)) return;
            st.OwedDev = ""; st.OwedOrig = -1; st.OwedSet = -1;
            st.Save();
        }
    }

    // ------------------------------------------------------------------ camera in use
    [ComImport, Guid("D0CEF145-B3F4-4340-A2E5-7A5080CA05CB"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFSensorActivityMonitor { [PreserveSig] int Start(); [PreserveSig] int Stop(); }

    [ComImport, Guid("DE5072EE-DBE3-46DC-8A87-B6F631194751"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFSensorActivitiesReportCallback { [PreserveSig] int OnActivitiesReport(IMFSensorActivitiesReport report); }

    [ComImport, Guid("683F7A5E-4A19-43CD-B1A9-DBF4AB3F7777"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFSensorActivitiesReport
    {
        [PreserveSig] int GetCount(out uint count);
        [PreserveSig] int GetActivityReport(uint index, out IMFSensorActivityReport report);
        [PreserveSig] int GetActivityReportByDeviceName([MarshalAs(UnmanagedType.LPWStr)] string name, out IMFSensorActivityReport report);
    }

    [ComImport, Guid("3E8C4BE1-A8C2-4528-90DE-2851BDE5FEAD"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFSensorActivityReport
    {
        [PreserveSig] int GetFriendlyName(IntPtr name, uint cch, out uint written);
        [PreserveSig] int GetSymbolicLink(IntPtr link, uint cch, out uint written);
        [PreserveSig] int GetProcessCount(out uint count);
        [PreserveSig] int GetProcessActivity(uint index, out IMFSensorProcessActivity activity);
    }

    [ComImport, Guid("39DC7F4A-B141-4719-813C-A7F46162A2B8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    public interface IMFSensorProcessActivity
    {
        [PreserveSig] int GetProcessId(out uint pid);
        [PreserveSig] int GetStreamingState([MarshalAs(UnmanagedType.Bool)] out bool streaming);
        [PreserveSig] int GetStreamingMode(out int mode);
        [PreserveSig] int GetReportTime(out long ft);
    }

    // Listens to Windows' own report of which cameras are streaming. It never opens a camera itself.
    public class CameraWatch : IMFSensorActivitiesReportCallback
    {
        readonly object gate = new object();
        readonly Dictionary<string, bool> streaming = new Dictionary<string, bool>();
        Thread thread; ManualResetEvent stop;
        volatile bool trustOff;   // a report that nothing is streaming may switch InUse off
        int reports;              // reports received since the monitor was last started (guarded by gate)
        public volatile bool InUse, Failed;
        public volatile bool Silent;   // it worked earlier in this run, but Windows is not answering just now

        public void Start()
        {
            if (thread != null) return;
            Failed = false; InUse = false; Silent = false;
            stop = new ManualResetEvent(false);
            thread = new Thread(Loop);
            thread.IsBackground = true; thread.Name = "RingLight camera watch";
            thread.SetApartmentState(ApartmentState.MTA);
            thread.Start();
        }

        public void Stop()
        {
            if (thread == null) return;
            stop.Set();
            thread.Join(3000);
            thread = null; InUse = false;
        }

        void Loop()
        {
            IMFSensorActivityMonitor mon = null;
            bool started = false;
            try
            {
                if (Native.MFStartup(0x00020070, 1) != 0) { Failed = true; return; }
                started = true;
                int failures = 0, doubts = 0, quick = 2;
                bool worked = false;
                while (true)
                {
                    lock (gate) { streaming.Clear(); reports = 0; }
                    trustOff = false;
                    if (Native.MFCreateSensorActivityMonitor(this, out mon) != 0 || mon == null || mon.Start() != 0)
                    {
                        // A passing failure is tried again. Only a repeated one, on a PC where this has never once
                        // worked in this run, means the PC cannot do it (half a minute is allowed, since Windows may
                        // still be starting up). Once it has worked, a failure is taken to be temporary: keep trying,
                        // and after a while stop believing the last thing that was heard.
                        Release(ref mon);
                        failures++;
                        if (!worked && failures >= 6) { Failed = true; return; }
                        if (worked && failures >= 2)
                        {
                            InUse = false;
                            if (!Silent) { Silent = true; Log.Write("Windows stopped reporting camera use; asking again every 30 seconds."); }
                        }
                        if (stop.WaitOne(worked ? 30000 : 5000)) return;
                        continue;
                    }
                    failures = 0; worked = true;
                    if (Silent) { Silent = false; Log.Write("Windows is reporting camera use again."); }
                    // A fresh monitor reports the present state shortly after it starts, but that first report can be
                    // empty, or missing, even with a camera running. So "in use" is believed at once and "not in use"
                    // only with care: if a camera was in use, two fresh looks in a row have to agree that it is not.
                    if (stop.WaitOne(1500)) return;
                    bool any; int seen;
                    lock (gate) { any = AnyStreaming(); seen = reports; }
                    if (any) { InUse = true; doubts = 0; }
                    else if (!InUse) doubts = 0;
                    else if (++doubts >= (seen > 0 ? 2 : 3)) { InUse = false; doubts = 0; }
                    trustOff = doubts == 0;
                    // Reports can be partial and there is no heartbeat, so look afresh now and then: twice soon after
                    // starting (a call may already be under way), quickly while in doubt, otherwise every two minutes.
                    int wait = doubts > 0 ? 4000 : quick > 0 ? 6000 : 120000;
                    if (quick > 0) quick--;
                    if (stop.WaitOne(wait)) return;
                    Release(ref mon);
                }
            }
            catch (Exception ex) { Failed = true; Log.Write(ex); }
            finally
            {
                Release(ref mon);
                if (started) try { Native.MFShutdown(); } catch { }
            }
        }

        static void Release(ref IMFSensorActivityMonitor mon)
        {
            if (mon == null) return;
            try { mon.Stop(); } catch { }
            try { Marshal.ReleaseComObject(mon); } catch { }
            mon = null;
        }

        // Call with gate held.
        bool AnyStreaming()
        {
            foreach (var v in streaming.Values) if (v) return true;
            return false;
        }

        static string ReadLink(IMFSensorActivityReport ar)
        {
            IntPtr buf = Marshal.AllocHGlobal(4096);
            try
            {
                Marshal.WriteInt16(buf, 0);
                uint written;
                return ar.GetSymbolicLink(buf, 2047, out written) == 0 ? (Marshal.PtrToStringUni(buf) ?? "") : "";
            }
            finally { Marshal.FreeHGlobal(buf); }
        }

        public int OnActivitiesReport(IMFSensorActivitiesReport report)
        {
            try
            {
                uint n;
                if (report == null || report.GetCount(out n) != 0) return 0;
                lock (gate)
                {
                    for (uint i = 0; i < n; i++)
                    {
                        IMFSensorActivityReport ar;
                        if (report.GetActivityReport(i, out ar) != 0 || ar == null) continue;
                        try
                        {
                            bool any = false;
                            uint pc;
                            if (ar.GetProcessCount(out pc) == 0)
                                for (uint p = 0; p < pc; p++)
                                {
                                    IMFSensorProcessActivity pa;
                                    if (ar.GetProcessActivity(p, out pa) != 0 || pa == null) continue;
                                    bool on;
                                    if (pa.GetStreamingState(out on) == 0 && on) any = true;
                                    Marshal.ReleaseComObject(pa);
                                }
                            string link = ReadLink(ar);
                            // Windows Hello's infrared camera is face sign-in, not a video call: leave it out.
                            if (link.IndexOf("24e552d7-6523-47f7-a647-d3465bf1f5ca", StringComparison.OrdinalIgnoreCase) < 0) streaming[link] = any;
                        }
                        finally { Marshal.ReleaseComObject(ar); }
                    }
                    reports++;
                    // "In use" is always believed. "Not in use" is believed only in the settled state.
                    if (AnyStreaming()) InUse = true;
                    else if (trustOff) InUse = false;
                }
            }
            catch (Exception ex) { Log.Write(ex); }
            return 0;
        }
    }

    // ------------------------------------------------------------------ when the automatic mode may switch on
    static class Sun
    {
        static double Rad(double d) { return d * Math.PI / 180.0; }
        static double Deg(double r) { return r * 180.0 / Math.PI; }

        // Sunrise and sunset for one day at one place, in local clock time (NOAA's solar calculation, worked out
        // offline). Returns 0 when the sun rises and sets, 1 when it stays down all day, 2 when it stays up all day.
        public static int Times(DateTime day, double lat, double lon, double tzHours, out DateTime rise, out DateTime set)
        {
            DateTime d0 = day.Date;
            int y = d0.Year, m = d0.Month, dd = d0.Day;
            double jd0 = 367.0 * y - Math.Floor(7.0 * (y + Math.Floor((m + 9) / 12.0)) / 4.0) + Math.Floor(275.0 * m / 9.0) + dd + 1721013.5;
            double jd = jd0 + 0.5 - tzHours / 24.0;   // local noon
            double g = (jd - 2451545.0) / 36525.0;
            double meanLong = (280.46646 + g * (36000.76983 + g * 0.0003032)) % 360.0;
            if (meanLong < 0) meanLong += 360.0;
            double meanAnom = 357.52911 + g * (35999.05029 - 0.0001537 * g);
            double ecc = 0.016708634 - g * (0.000042037 + 0.0000001267 * g);
            double eqCtr = Math.Sin(Rad(meanAnom)) * (1.914602 - g * (0.004817 + 0.000014 * g))
                         + Math.Sin(Rad(2 * meanAnom)) * (0.019993 - 0.000101 * g) + Math.Sin(Rad(3 * meanAnom)) * 0.000289;
            double omega = 125.04 - 1934.136 * g;
            double appLong = meanLong + eqCtr - 0.00569 - 0.00478 * Math.Sin(Rad(omega));
            double obliq = 23.0 + (26.0 + (21.448 - g * (46.815 + g * (0.00059 - g * 0.001813))) / 60.0) / 60.0 + 0.00256 * Math.Cos(Rad(omega));
            double decl = Deg(Math.Asin(Math.Sin(Rad(obliq)) * Math.Sin(Rad(appLong))));
            double vy = Math.Tan(Rad(obliq / 2)) * Math.Tan(Rad(obliq / 2));
            double eqTime = 4.0 * Deg(vy * Math.Sin(2 * Rad(meanLong)) - 2 * ecc * Math.Sin(Rad(meanAnom))
                          + 4 * ecc * vy * Math.Sin(Rad(meanAnom)) * Math.Cos(2 * Rad(meanLong))
                          - 0.5 * vy * vy * Math.Sin(4 * Rad(meanLong)) - 1.25 * ecc * ecc * Math.Sin(2 * Rad(meanAnom)));
            double cosH = Math.Cos(Rad(90.833)) / (Math.Cos(Rad(lat)) * Math.Cos(Rad(decl))) - Math.Tan(Rad(lat)) * Math.Tan(Rad(decl));
            rise = set = d0;
            if (cosH > 1.0) return 1;
            if (cosH < -1.0) return 2;
            double ha = Deg(Math.Acos(cosH));
            double noonMin = 720.0 - 4.0 * lon - eqTime + tzHours * 60.0;
            rise = d0.AddMinutes(noonMin - ha * 4.0);
            set = d0.AddMinutes(noonMin + ha * 4.0);
            return 0;
        }
    }

    // Roughly where this PC is, for sunset times. No location service is used: it comes from the Windows time zone
    // and the country in the region settings, unless exact coordinates are given in the settings file.
    static class Place
    {
        // A principal city for each common Windows time zone, and the country it is in.
        // Near enough: sunset moves about a minute for every 20 km east or west.
        static readonly string[] Zones = {
            "GMT Standard Time|London|51.51|-0.13|GB", "W. Europe Standard Time|Berlin|52.52|13.40|DE", "Central Europe Standard Time|Prague|50.08|14.44|CZ",
            "Romance Standard Time|Paris|48.86|2.35|FR", "Central European Standard Time|Warsaw|52.23|21.01|PL", "GTB Standard Time|Athens|37.98|23.73|GR",
            "FLE Standard Time|Helsinki|60.17|24.94|FI", "E. Europe Standard Time|Chisinau|47.01|28.86|MD", "Turkey Standard Time|Istanbul|41.01|28.98|TR",
            "Russian Standard Time|Moscow|55.76|37.62|RU", "Israel Standard Time|Jerusalem|31.77|35.21|IL", "Egypt Standard Time|Cairo|30.04|31.24|EG",
            "South Africa Standard Time|Johannesburg|-26.20|28.05|ZA", "W. Central Africa Standard Time|Lagos|6.52|3.38|NG", "E. Africa Standard Time|Nairobi|-1.29|36.82|KE",
            "Arab Standard Time|Riyadh|24.71|46.68|SA", "Arabian Standard Time|Dubai|25.20|55.27|AE", "Pakistan Standard Time|Karachi|24.86|67.01|PK",
            "India Standard Time|New Delhi|28.61|77.21|IN", "Bangladesh Standard Time|Dhaka|23.81|90.41|BD", "SE Asia Standard Time|Bangkok|13.76|100.50|TH",
            "China Standard Time|Beijing|39.90|116.41|CN", "Singapore Standard Time|Singapore|1.35|103.82|SG", "Taipei Standard Time|Taipei|25.03|121.57|TW",
            "W. Australia Standard Time|Perth|-31.95|115.86|AU", "Tokyo Standard Time|Tokyo|35.68|139.69|JP", "Korea Standard Time|Seoul|37.57|126.98|KR",
            "Cen. Australia Standard Time|Adelaide|-34.93|138.60|AU", "AUS Eastern Standard Time|Sydney|-33.87|151.21|AU", "E. Australia Standard Time|Brisbane|-27.47|153.03|AU",
            "New Zealand Standard Time|Auckland|-36.85|174.76|NZ", "Hawaiian Standard Time|Honolulu|21.31|-157.86|US", "Alaskan Standard Time|Anchorage|61.22|-149.90|US",
            "Pacific Standard Time|Los Angeles|34.05|-118.24|US", "US Mountain Standard Time|Phoenix|33.45|-112.07|US", "Mountain Standard Time|Denver|39.74|-104.99|US",
            "Central Standard Time|Chicago|41.88|-87.63|US", "Canada Central Standard Time|Regina|50.45|-104.62|CA", "Central Standard Time (Mexico)|Mexico City|19.43|-99.13|MX",
            "Eastern Standard Time|New York|40.71|-74.01|US", "SA Pacific Standard Time|Bogota|4.71|-74.07|CO", "Atlantic Standard Time|Halifax|44.65|-63.58|CA",
            "Newfoundland Standard Time|St. John's|47.56|-52.71|CA", "E. South America Standard Time|Sao Paulo|-23.55|-46.63|BR", "Argentina Standard Time|Buenos Aires|-34.60|-58.38|AR",
            "Pacific SA Standard Time|Santiago|-33.45|-70.67|CL",
            // Further zones of countries that span several.
            "Kaliningrad Standard Time|Kaliningrad|54.71|20.51|RU", "Volgograd Standard Time|Volgograd|48.71|44.51|RU", "Astrakhan Standard Time|Astrakhan|46.35|48.04|RU",
            "Saratov Standard Time|Saratov|51.53|46.03|RU", "Russia Time Zone 3|Samara|53.20|50.15|RU", "Ekaterinburg Standard Time|Yekaterinburg|56.84|60.61|RU",
            "Omsk Standard Time|Omsk|54.99|73.37|RU", "N. Central Asia Standard Time|Novosibirsk|55.03|82.92|RU", "Altai Standard Time|Barnaul|53.35|83.78|RU",
            "Tomsk Standard Time|Tomsk|56.48|84.95|RU", "North Asia Standard Time|Krasnoyarsk|56.01|92.87|RU", "North Asia East Standard Time|Irkutsk|52.29|104.30|RU",
            "Transbaikal Standard Time|Chita|52.03|113.50|RU", "Yakutsk Standard Time|Yakutsk|62.03|129.73|RU", "Vladivostok Standard Time|Vladivostok|43.12|131.89|RU",
            "Sakhalin Standard Time|Yuzhno-Sakhalinsk|46.96|142.73|RU", "Magadan Standard Time|Magadan|59.56|150.80|RU", "Russia Time Zone 11|Petropavlovsk-Kamchatsky|53.02|158.65|RU",
            "Qyzylorda Standard Time|Astana|51.17|71.43|KZ", "US Eastern Standard Time|Indianapolis|39.77|-86.16|US", "Aleutian Standard Time|Adak|51.88|-176.66|US",
            "Yukon Standard Time|Whitehorse|60.72|-135.06|CA", "Pacific Standard Time (Mexico)|Tijuana|32.51|-117.04|MX", "Mountain Standard Time (Mexico)|Mazatlan|23.25|-106.41|MX",
            "Eastern Standard Time (Mexico)|Cancun|21.16|-86.85|MX", "Central Brazilian Standard Time|Cuiaba|-15.60|-56.10|BR", "Bahia Standard Time|Salvador|-12.97|-38.50|BR",
            "Tocantins Standard Time|Palmas|-10.18|-48.33|BR", "Tasmania Standard Time|Hobart|-42.88|147.33|AU", "AUS Central Standard Time|Darwin|-12.46|130.84|AU",
            "Azores Standard Time|Ponta Delgada|37.74|-25.67|PT", "Greenland Standard Time|Nuuk|64.18|-51.69|GL" };

        // Many countries share a time zone with a city in another country. For these, a city of their own.
        // (Copenhagen is in the same zone as Paris, but its winter sunset is over an hour earlier.)
        static readonly string[] Also = {
            "GMT Standard Time|Dublin|53.35|-6.26|IE", "GMT Standard Time|Lisbon|38.72|-9.14|PT",
            "W. Europe Standard Time|Amsterdam|52.37|4.90|NL", "W. Europe Standard Time|Zurich|47.38|8.54|CH", "W. Europe Standard Time|Rome|41.90|12.50|IT",
            "W. Europe Standard Time|Stockholm|59.33|18.07|SE", "W. Europe Standard Time|Oslo|59.91|10.75|NO", "W. Europe Standard Time|Vienna|48.21|16.37|AT",
            "W. Europe Standard Time|Luxembourg|49.61|6.13|LU", "W. Europe Standard Time|Valletta|35.90|14.51|MT",
            "Central Europe Standard Time|Budapest|47.50|19.04|HU", "Central Europe Standard Time|Bratislava|48.15|17.11|SK", "Central Europe Standard Time|Ljubljana|46.06|14.51|SI",
            "Central Europe Standard Time|Belgrade|44.79|20.45|RS", "Central Europe Standard Time|Tirana|41.33|19.82|AL", "Central Europe Standard Time|Podgorica|42.44|19.26|ME",
            "Romance Standard Time|Brussels|50.85|4.35|BE", "Romance Standard Time|Copenhagen|55.68|12.57|DK", "Romance Standard Time|Madrid|40.42|-3.70|ES",
            "Central European Standard Time|Zagreb|45.81|15.98|HR", "Central European Standard Time|Sarajevo|43.86|18.41|BA", "Central European Standard Time|Skopje|42.00|21.43|MK",
            "GTB Standard Time|Bucharest|44.43|26.10|RO", "GTB Standard Time|Nicosia|35.19|33.38|CY",
            "FLE Standard Time|Tallinn|59.44|24.75|EE", "FLE Standard Time|Riga|56.95|24.11|LV", "FLE Standard Time|Vilnius|54.69|25.28|LT",
            "FLE Standard Time|Kyiv|50.45|30.52|UA", "FLE Standard Time|Sofia|42.70|23.32|BG",
            "Pacific Standard Time|Vancouver|49.28|-123.12|CA", "Mountain Standard Time|Calgary|51.05|-114.07|CA", "Central Standard Time|Winnipeg|49.90|-97.14|CA",
            "Eastern Standard Time|Toronto|43.65|-79.38|CA",
            "SE Asia Standard Time|Jakarta|-6.21|106.85|ID", "Singapore Standard Time|Makassar|-5.15|119.43|ID", "Tokyo Standard Time|Jayapura|-2.53|140.72|ID",
            "Singapore Standard Time|Kuala Lumpur|3.14|101.69|MY", "Singapore Standard Time|Manila|14.60|120.98|PH",
            "SA Eastern Standard Time|Fortaleza|-3.73|-38.52|BR", "SA Western Standard Time|Manaus|-3.12|-60.02|BR", "SA Pacific Standard Time|Rio Branco|-9.97|-67.81|BR",
            "W. Central Africa Standard Time|Luanda|-8.84|13.23|AO", "W. Central Africa Standard Time|Kinshasa|-4.44|15.27|CD", "South Africa Standard Time|Lubumbashi|-11.66|27.48|CD" };

        // Countries that span several time zones: the middle of one says little about where in it a PC is.
        static readonly string[] Wide = { "US", "CA", "RU", "AU", "BR", "MX", "CN", "KZ", "ID", "GL", "MN", "CD" };

        public static void Resolve(Settings s, out double lat, out double lon, out string name)
        {
            if (!double.IsNaN(s.Lat) && !double.IsNaN(s.Lon)) { lat = s.Lat; lon = s.Lon; name = "your coordinates"; return; }
            string id = ""; double hours = 0.0;
            try { id = TimeZoneInfo.Local.Id; hours = TimeZoneInfo.Local.BaseUtcOffset.TotalHours; } catch { }
            double rLat, rLon; string rName, cc;
            if (!FromRegion(out rLat, out rLon, out rName, out cc)) cc = "";
            try { Pick(id, hours, cc, rLat, rLon, rName, out lat, out lon, out name); }
            catch (Exception ex) { Log.Write(ex); lat = 45.0; lon = Wrap(hours * 15.0); name = "your time zone"; }
        }

        // The choice itself, kept apart from where its facts come from. zone is the Windows time-zone id and
        // zoneHours its standard offset from Greenwich; cc, rLat, rLon and rName describe the country in the
        // region settings (cc is empty when that is not known).
        public static void Pick(string zone, double zoneHours, string cc, double rLat, double rLon, string rName, out double lat, out double lon, out string name)
        {
            bool region = cc.Length > 0;
            // 1. A city of this very country in this zone.
            if (region)
                foreach (var z in Also)
                {
                    var p = z.Split('|');
                    if (p[0] == zone && p[4] == cc) { Take(p, out lat, out lon, out name); return; }
                }
            // 2. The zone's principal city. But if the PC's country is a different one that fits this zone, and is
            //    not so wide that its middle means little, the middle of that country is the better guide.
            foreach (var z in Zones)
            {
                var p = z.Split('|');
                if (p[0] != zone) continue;
                Take(p, out lat, out lon, out name);
                if (region && p[4] != cc && Array.IndexOf(Wide, cc) < 0 && Math.Abs(Wrap(rLon - lon)) <= 12.0) { lat = rLat; lon = rLon; name = rName; }
                return;
            }
            // 3. A zone that is not in the table: the country, if it could be in this zone at all. A PC set to one
            //    country and used in another, or in a far-off zone of a very wide country, fails this.
            double mid = Wrap(zoneHours * 15.0);   // the middle of the zone: 15 degrees for each hour from Greenwich
            //    (A PC whose clock is set to plain UTC could be anywhere, so there the country is all there is.)
            if (region && (zone == "UTC" || Math.Abs(Wrap(rLon - mid)) <= 30.0)) { lat = rLat; lon = rLon; name = rName; return; }
            // 4. Last resort: the middle of the zone, at the country's latitude or else a temperate northern one.
            lat = region ? rLat : 45.0; lon = mid; name = "your time zone";
        }

        static void Take(string[] p, out double lat, out double lon, out string name)
        {
            lat = double.Parse(p[2], CultureInfo.InvariantCulture);
            lon = double.Parse(p[3], CultureInfo.InvariantCulture);
            name = p[1];
        }

        // A longitude, or a difference between two, brought into the range -180 to 180.
        static double Wrap(double deg)
        {
            deg %= 360.0;
            if (deg > 180.0) deg -= 360.0;
            else if (deg < -180.0) deg += 360.0;
            return deg;
        }

        static bool Geo(int geo, int what, out string text)
        {
            var sb = new StringBuilder(160);
            text = Native.GetGeoInfo(geo, what, sb, sb.Capacity, 0) > 0 ? sb.ToString() : "";
            return text.Length > 0;
        }

        // The country in the region settings: where its middle is, what it is called, and its two-letter code.
        static bool FromRegion(out double lat, out double lon, out string name, out string cc)
        {
            lat = lon = 0.0; name = ""; cc = "";
            try
            {
                int geo = Native.GetUserGeoID(16);   // the nation set in region settings
                string a, b;
                if (geo <= 0 || !Geo(geo, 2, out a) || !Geo(geo, 3, out b)) return false;
                if (!double.TryParse(a, NumberStyles.Float, CultureInfo.InvariantCulture, out lat)) return false;
                if (!double.TryParse(b, NumberStyles.Float, CultureInfo.InvariantCulture, out lon)) return false;
                if (lat < -90 || lat > 90 || lon < -180 || lon > 180 || (lat == 0.0 && lon == 0.0)) return false;
                if (!Geo(geo, 8, out name)) name = "your region";
                if (!Geo(geo, 4, out cc)) cc = "??";
                cc = cc.ToUpperInvariant();
                return true;
            }
            catch { return false; }
        }
    }

    // The room's brightness from the PC's ambient light sensor, on PCs that have one. This is the nearest thing to
    // the Mac's "in low light" that does not involve a camera. The sensor is looked up by name at run time so the
    // program still builds and runs where there is no sensor.
    class LightWatch
    {
        readonly object sensor;
        readonly MethodInfo read;
        readonly PropertyInfo lux;
        readonly AutoResetEvent wake = new AutoResetEvent(false);
        Thread thread;
        volatile bool run;

        public volatile float Lux = -1f;     // smoothed reading; -1 until there is one
        public volatile bool Dark;
        public volatile int Threshold = 80;
        // The sensor is there but has given no reading for ten seconds. The watch goes on asking, and the next
        // reading clears this.
        public volatile bool Stalled;
        bool stallLogged;

        public bool Available { get { return sensor != null; } }

        public LightWatch()
        {
            try
            {
                Type t = Type.GetType("Windows.Devices.Sensors.LightSensor, Windows.Devices.Sensors, ContentType=WindowsRuntime");
                Type rt = Type.GetType("Windows.Devices.Sensors.LightSensorReading, Windows.Devices.Sensors, ContentType=WindowsRuntime");
                if (t == null || rt == null) return;
                MethodInfo get = t.GetMethod("GetDefault", Type.EmptyTypes);
                MethodInfo r = t.GetMethod("GetCurrentReading", Type.EmptyTypes);
                PropertyInfo p = rt.GetProperty("IlluminanceInLux");
                if (get == null || r == null || p == null) return;
                object s = get.Invoke(null, null);
                if (s == null) return;
                read = r; lux = p; sensor = s;
            }
            catch { }
        }

        public void Start()
        {
            if (sensor == null || thread != null) return;
            run = true; Stalled = false;
            thread = new Thread(Loop);
            thread.IsBackground = true; thread.Name = "RingLight light sensor";
            thread.Start();
        }

        public void Stop()
        {
            if (thread == null) return;
            run = false; wake.Set();
            thread.Join(2000);
            thread = null; Dark = false; Lux = -1f;
        }

        void Loop()
        {
            int below = 0, above = 0, misses = 0;
            bool first = true, logged = false;
            while (run)
            {
                bool got = false;
                try
                {
                    object reading = read.Invoke(sensor, null);
                    if (reading != null)
                    {
                        float v = Convert.ToSingle(lux.GetValue(reading, null));
                        got = true;
                        // After a silence the room may be quite different: start afresh with this reading rather
                        // than creep towards it from the old level.
                        bool back = misses >= 10;
                        if (back) { first = true; below = 0; above = 0; }
                        float sm = (back || Lux < 0f) ? v : Lux + (v - Lux) * 0.35f;
                        Lux = sm;
                        // Switch on below the threshold; switch off only once it is clearly brighter, and only after it
                        // has stayed that way, so passing clouds and the ring's own light do not make it flicker.
                        int on = Threshold; float off = on * 1.5f + 10f;
                        if (first) { Dark = sm < on; first = false; }
                        else if (!Dark) { if (sm < on) { if (++below >= 3) { Dark = true; below = 0; } } else below = 0; }
                        else { if (sm > off) { if (++above >= 8) { Dark = false; above = 0; } } else above = 0; }
                    }
                }
                catch (Exception ex) { if (!logged) { logged = true; Log.Write(ex); } }
                // Ten seconds with no reading at all: say so, rather than leave the light waiting in the dark for
                // ever. The app then goes by sunset times until a reading arrives.
                if (got) { misses = 0; Stalled = false; }
                else if (++misses >= 10 && !Stalled)
                {
                    Stalled = true;
                    if (!stallLogged) { stallLogged = true; Log.Write("The light sensor gave no reading for ten seconds; sunset times are used until it answers."); }
                }
                wake.WaitOne(1000);
            }
        }
    }

    // ------------------------------------------------------------------ hotkey
    class HotkeyWindow : NativeWindow, IDisposable
    {
        readonly Action onHotkey, onClose;
        public readonly bool Registered;
        public readonly string Combo = "";   // as shown to the user, for example "Ctrl+Alt+L"; empty when there is none

        // combo comes from the settings file: modifiers and one key joined with +, for example "Ctrl+Alt+L" or
        // "Ctrl+Shift+F9". "None", or anything that cannot be understood, means no hotkey at all.
        // onClose is called if this window is asked from outside to close.
        public HotkeyWindow(Action onHotkey, Action onClose, string combo)
        {
            this.onHotkey = onHotkey; this.onClose = onClose;
            CreateHandle(new CreateParams());
            uint mods = 0; Keys key = Keys.None; bool bad = false;
            var shown = new List<string>();
            foreach (string raw in (combo ?? "").Split('+'))
            {
                string t = raw.Trim(), low = t.ToLowerInvariant();
                if (t.Length == 0) continue;
                if (low == "ctrl" || low == "control") { mods |= 0x2; shown.Add("Ctrl"); }
                else if (low == "alt") { mods |= 0x1; shown.Add("Alt"); }
                else if (low == "shift") { mods |= 0x4; shown.Add("Shift"); }
                else if (low == "win" || low == "windows") { mods |= 0x8; shown.Add("Win"); }
                else
                {
                    Keys k;
                    if (t.Length == 1 && char.IsDigit(t[0])) k = Keys.D0 + (t[0] - '0');
                    else if (t.Length == 1 && char.IsLetter(t[0])) { if (!Enum.TryParse<Keys>(t.ToUpperInvariant(), out k)) bad = true; }
                    else if (char.IsDigit(t[0]) || !Enum.TryParse<Keys>(t, true, out k)) { bad = true; k = Keys.None; }
                    if (key != Keys.None) bad = true;   // two keys
                    key = k & Keys.KeyCode;
                    shown.Add(t.Length == 1 ? t.ToUpperInvariant() : t);
                }
            }
            // A key on its own, or with only Shift, would swallow ordinary typing in every program, so the
            // shortcut has to include Ctrl, Alt or the Windows key.
            if (bad || key == Keys.None || (mods & (0x1 | 0x2 | 0x8)) == 0) return;
            Combo = string.Join("+", shown.ToArray());
            Registered = Native.RegisterHotKey(Handle, 1, mods | 0x4000, (uint)key);   // 0x4000: do not repeat while held
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == 0x312) onHotkey();
            // WM_CLOSE: left alone, Windows would destroy this window and the shortcut would silently stop
            // working. A request to close from outside is passed on as a request to quit instead.
            if (m.Msg == 0x10) { if (onClose != null) onClose(); return; }
            base.WndProc(ref m);
        }

        public void Dispose()
        {
            if (Registered) Native.UnregisterHotKey(Handle, 1);
            DestroyHandle();
        }
    }

    // ------------------------------------------------------------------ the app
    public class App : ApplicationContext
    {
        // The version: raised with every build, with a line in CHANGELOG.md and one in design/DECISIONS.md saying why.
        public const string Version = "0.3.2";

        public static string LaunchCommand = "";
        const string RunKey = @"Software\Microsoft\Windows\CurrentVersion\Run";
        static EventWaitHandle showEvent, quitEvent, statusEvent;

        readonly Settings s = Settings.Load();
        readonly RingWindow ring;
        readonly HandleWindow handle;
        readonly PanelWindow panel;
        readonly NotifyIcon tray = new NotifyIcon();
        readonly HotkeyWindow hotkey;
        readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
        readonly Booster booster = new Booster();
        readonly CameraWatch camera = new CameraWatch();
        readonly Stopwatch clock = Stopwatch.StartNew();
        readonly bool capturable;
        ToolStripMenuItem onItem;

        List<Mon> mons = new List<Mon>();
        Mon mon; string monKey = "";
        volatile bool displayDirty = true;
        volatile bool boostDirty;
        readonly LightWatch light = new LightWatch();
        volatile bool timeDirty;
        volatile bool themeDirty;
        volatile bool locked;          // the session is locked (set from the system events thread)
        volatile bool unlocked;        // it has just been unlocked
        bool geomDirty = true, lookDirty, reopenPanel, camRaw, camOn, quitting;
        bool panelDirty, startupOn, iconLight;
        bool autoFailed;   // camera detection would not start the last time automatic mode was tried
        bool lockPause;    // a camera is being ignored only because the PC is locked; the call may well go on
        long unlockedAt = -100000, panelShownAt = -100000;
        bool condOk = true;      // the schedule is satisfied right now
        bool autoWants;          // what automatic mode wants: camera on and schedule satisfied
        bool? autoOverride;      // a manual switch in automatic mode, kept until automatic next changes its mind
        long camSince, graceUntil = -1, lastCheck = -100000, saveAt = -1, panelAwaySince = -1, condAt = -100000;
        float alpha, holeS;
        string condWait = "", placeName = "";
        DateTime sunDay = DateTime.MinValue, sunRise, sunSet;
        double sunLat, sunLon;
        int sunKind, luxShown = -1;

        bool EffectiveOn { get { return s.Auto ? (autoOverride ?? autoWants) : s.On; } }

        public App(bool capturable)
        {
            this.capturable = capturable;
            ring = new RingWindow();
            IntPtr rh = ring.Handle;
            handle = new HandleWindow(rh);
            IntPtr hh = handle.Handle;
            GC.KeepAlive(hh);
            panel = new PanelWindow(rh);
            // Being asked from outside to close ("taskkill" without /F, for one) means: quit properly. The request
            // arrives in the middle of a window's own message handling, so the quitting is done just afterwards.
            ring.CloseRequested = handle.CloseRequested = panel.CloseRequested = Quit;
            hotkey = new HotkeyWindow(TogglePower, delegate { try { ring.BeginInvoke((MethodInvoker)delegate { Quit(); }); } catch { } }, s.Hotkey);

            handle.Tapped = delegate
            {
                // the second click of a double-click must not close what the first one opened
                if (panel.Visible && clock.ElapsedMilliseconds - panelShownAt < SystemInformation.DoubleClickTime) return;
                TogglePanel(0);
            };
            handle.Dragged = OnPillDragged;
            panel.Clicked = OnPanelClick;
            panel.Slid = OnPanelSlide;

            iconLight = LightTaskbar();
            tray.Icon = MakeIcon(iconLight);
            tray.Text = TrayText();
            tray.Visible = true;
            tray.MouseClick += delegate(object o, MouseEventArgs e) { if (e.Button == MouseButtons.Left) TogglePanel(1); };
            tray.MouseDoubleClick += delegate(object o, MouseEventArgs e) { if (e.Button == MouseButtons.Left) ShowPanel(1); };
            var menu = new ContextMenuStrip();
            menu.Items.Add(new ToolStripMenuItem("Controls...", null, delegate { ShowPanel(1); }));
            onItem = new ToolStripMenuItem("Light on", null, delegate { TogglePower(); });
            menu.Items.Add(onItem);
            menu.Items.Add(new ToolStripSeparator());
            menu.Items.Add(new ToolStripMenuItem("Quit", null, delegate { Quit(); }));
            menu.Opening += delegate { onItem.Checked = EffectiveOn; };
            tray.ContextMenuStrip = menu;

            SystemEvents.DisplaySettingsChanged += delegate { displayDirty = true; };
            SystemEvents.UserPreferenceChanged += delegate { displayDirty = true; themeDirty = true; timeDirty = true; };
            SystemEvents.TimeChanged += delegate { timeDirty = true; };
            SystemEvents.SessionSwitch += delegate(object o, SessionSwitchEventArgs e)
            {
                if (e.Reason == SessionSwitchReason.SessionLock) locked = true;
                else if (e.Reason == SessionSwitchReason.SessionUnlock) { locked = false; unlocked = true; }
            };
            // SessionEnded, not SessionEnding: a sign-out can still be cancelled at the earlier stage.
            SystemEvents.SessionEnded += delegate { try { booster.Shutdown(); } catch { } };

            booster.Changed = delegate { boostDirty = true; };
            booster.Init(s);
            RefreshStartupPath();
            if (s.Auto)
            {
                camera.Start();
                SyncLight();
                condOk = ConditionMet(DateTime.Now);
            }

            // Running the launcher again: switch the light on if it was off (manual mode) and open the controls.
            ThreadPool.RegisterWaitForSingleObject(showEvent, delegate
            {
                try
                {
                    ring.BeginInvoke((MethodInvoker)delegate
                    {
                        if (!s.Auto && !s.On) { TogglePower(); reopenPanel = true; }   // open under the pill once the light is up
                        else ShowPanel(0);
                    });
                }
                catch { }
            }, null, -1, false);
            // RingLight.ps1 -Quit: shut down cleanly.
            ThreadPool.RegisterWaitForSingleObject(quitEvent, delegate
            {
                try { ring.BeginInvoke((MethodInvoker)delegate { Quit(); }); } catch { }
            }, null, -1, false);
            // RingLight.ps1 -Status: write down what the app currently thinks, for troubleshooting.
            ThreadPool.RegisterWaitForSingleObject(statusEvent, delegate
            {
                try { ring.BeginInvoke((MethodInvoker)delegate { WriteStatus(); }); } catch { }
            }, null, -1, false);

            timer.Interval = 15;
            timer.Tick += delegate { try { Tick(); } catch (Exception ex) { Log.Write(ex); } };
            timer.Start();

            if (s.FirstRun && !s.LoadFailed)
            {
                s.Save();
                string key = hotkey.Registered ? " " + hotkey.Combo + " turns the light on or off." : "";
                tray.ShowBalloonTip(5000, "RingLight is on", "For the controls and Quit, click the small sun pill on the top of the ring, or the ring icon by the clock." + key, ToolTipIcon.Info);
            }
        }

        string TrayText() { return EffectiveOn ? "RingLight - light on" : "RingLight - light off"; }

        string HotkeyLine()
        {
            if (hotkey.Combo.Length == 0) return "";
            return hotkey.Combo + (hotkey.Registered ? " turns it on or off" : " is in use by another app");
        }

        // The pill was dragged along the top band: remember where, as a share of the room it has.
        void OnPillDragged(int newLeft)
        {
            if (mon == null || !ring.Ready) return;
            float left, right;
            HandleWindow.Span(ring.R, mon.Scale, out left, out right);
            float x = newLeft - ring.Area.X;
            int pill = right > left ? (int)Math.Round((x - left) * 1000f / (right - left)) : 500;
            pill = Math.Max(0, Math.Min(1000, pill));
            if (pill == s.Pill) return;
            s.Pill = pill;
            if (panel.Visible) panel.HidePanel();
            handle.Place(HandleWindow.RectFor(ring.Area, ring.R, mon.Scale, s.Pill));
            MarkSave();
        }

        // ---- the heartbeat: about 60 times a second while anything is showing
        void Tick()
        {
            // When Windows shuts down or signs out it closes the windows itself, a moment before it ends the
            // program; there is nothing left to drive after that.
            if (quitting || ring.IsDisposed) return;
            long now = clock.ElapsedMilliseconds;

            // The light is raised once, when it appears. It is deliberately not pushed back to the front afterwards,
            // so menus, notifications and the Start menu that open later are drawn above it. (Opening the controls
            // would bring it forward again; ShowPanel puts it back.)
            if (displayDirty || now - lastCheck > 2000)
            {
                displayDirty = false; lastCheck = now;
                CheckMonitors();
            }
            if (mon == null) return;
            if (themeDirty)
            {
                // keep the tray icon readable when the taskbar switches between dark and light
                themeDirty = false;
                bool lt = LightTaskbar();
                if (lt != iconLight) { iconLight = lt; var old = tray.Icon; tray.Icon = MakeIcon(lt); if (old != null) old.Dispose(); }
            }

            if (timeDirty)
            {
                // The clock, the time zone or the regional settings changed. .NET goes on using the time zone it
                // first saw until told to forget it, which would leave every schedule working to the old zone.
                timeDirty = false;
                try { TimeZoneInfo.ClearCachedData(); } catch { }
                try { CultureInfo.CurrentCulture.ClearCachedData(); } catch { }
                sunDay = DateTime.MinValue; condAt = -100000;
            }
            if (s.Auto) UpdateAuto(now);
            if (boostDirty) { boostDirty = false; lookDirty = true; SyncPanel(true); }
            if (panel.Visible && s.Auto && ChosenWhen() == 1)
            {
                // keep the room-light reading in the controls up to date while they are open
                int lx = light.Stalled ? -2 : (int)Math.Round(light.Lux);
                if (lx != luxShown) { luxShown = lx; SyncPanel(true); }
            }

            bool on = EffectiveOn;
            if (on && !ring.Visible)
            {
                if (geomDirty || !ring.Ready) { ring.Alpha = 0; RebuildRing(); }
                alpha = 0; ring.Alpha = 0; handle.Alpha = 0;
                ring.Present(true, Rectangle.Empty);
                handle.Render();
                ring.Show(); handle.Show();
                ApplyCapture();
                // The light, then the pill, then the controls if they are open (the light can be switched on from
                // them): whatever else happens, the controls end up in front.
                ring.Raise(); handle.Raise();
                if (panel.Visible) panel.Raise();
            }
            if (ring.Visible)
            {
                if (geomDirty) RebuildRing();
                else if (lookDirty) { lookDirty = false; ring.Relook(s.Temp, DimAlpha()); }
                float target = on ? 255f : 0f;
                if (alpha != target)
                {
                    alpha = alpha < target ? Math.Min(target, alpha + 36f) : Math.Max(target, alpha - 36f);
                    ring.Alpha = handle.Alpha = (byte)alpha;
                    if (!ring.Present(false, Rectangle.Empty)) ring.Present(true, Rectangle.Empty);
                    if (!handle.Present(false, Rectangle.Empty)) handle.Present(true, Rectangle.Empty);
                }
                if (!on && alpha <= 0f) { ring.Hide(); handle.Hide(); }
                else UpdateHole();
                if (reopenPanel && on) { reopenPanel = false; ShowPanel(0); }
            }
            // The controls are repainted here, not in the mouse handler: a slider drag sends mouse messages faster
            // than this timer runs, and painting on each one would hold the timer (and so the ring) back.
            if (panelDirty) { panelDirty = false; if (panel.Visible) panel.Render(); }

            if (panel.Visible)
            {
                // Normally the panel closes when it loses focus. If Windows never gave it focus, close it once
                // the pointer has been away from it for a few seconds.
                Native.POINT p; Native.GetCursorPos(out p);
                bool near = Rectangle.Inflate(panel.Area, 24, 24).Contains(p.X, p.Y) || (handle.Visible && handle.Area.Contains(p.X, p.Y));
                if (near || panel.Dragging || Native.GetForegroundWindow() == panel.Handle) panelAwaySince = -1;
                else if (panelAwaySince < 0) panelAwaySince = now;
                else if (now - panelAwaySince > 5000) panel.HidePanel();
            }

            if (saveAt >= 0 && now >= saveAt) { saveAt = -1; s.Save(); }
            int interval = (ring.Visible || panel.Visible) ? 15 : 250;
            if (timer.Interval != interval) timer.Interval = interval;
        }

        void CheckMonitors()
        {
            var list = Monitors.All();
            if (list.Count == 0) return;
            mons = list;
            var m = list[ClampScreen()];
            string key = m.Key();
            mon = m;
            if (key == monKey) return;
            monKey = key;
            geomDirty = true;
            if (panel.Visible && ring.Visible) panel.HidePanel();   // it was anchored to the pill, which is about to move
            booster.Probe(m);
            SyncBoost();
        }

        int ClampScreen() { return s.Screen >= 0 && s.Screen < mons.Count ? s.Screen : 0; }

        void RebuildRing()
        {
            geomDirty = false; lookDirty = false;
            ring.Rebuild(mon, s.Brightness, s.Temp, DimAlpha());
            handle.Place(HandleWindow.RectFor(ring.Area, ring.R, mon.Scale, s.Pill));
        }

        int DimAlpha()
        {
            double user = s.Dim * 0.75 / 100.0;
            double comp = booster.Active ? booster.Comp : 0.0;
            return (int)Math.Round(255.0 * (1.0 - (1.0 - user) * (1.0 - comp)));
        }

        void UpdateHole()
        {
            Native.POINT p;
            if (!Native.GetCursorPos(out p)) return;
            // The light gives way around the pointer, except while the pointer is on the controls.
            bool onPanel = panel.Visible && panel.Area.Contains(p.X, p.Y);
            float target = s.Recede && !onPanel && mon.Bounds.Contains(p.X, p.Y) ? 1f : 0f;
            if (holeS != target) holeS = holeS < target ? Math.Min(target, holeS + 0.22f) : Math.Max(target, holeS - 0.22f);
            ring.UpdateHole(p.X, p.Y, holeS);
        }

        // Automatic mode: the light is wanted when a camera is on AND the schedule is satisfied.
        void UpdateAuto(long now)
        {
            if (camera.Failed)
            {
                // Camera detection could not be started: fall back to manual, leaving the light as it is, and say so
                // (otherwise the light would just never come on by itself again, with nothing to show why).
                bool was = EffectiveOn;
                camera.Stop();
                autoFailed = true;
                s.Auto = false; s.On = was; autoOverride = null; graceUntil = -1; autoWants = false; lockPause = false;
                SyncLight();
                StateChanged();
                try { tray.ShowBalloonTip(8000, "RingLight", "Windows would not say when a camera is in use, so the light is now switched by hand. Choose Automatically in the controls to try again.", ToolTipIcon.Warning); } catch { }
                return;
            }
            bool changed = false, camEnded = false;
            if (unlocked) { unlocked = false; unlockedAt = now; }
            // A camera that runs while the PC is locked, or for the moment it takes to sign in by face, is not a call.
            bool raw = camera.InUse && !locked && now - unlockedAt > 3000;
            if (raw != camRaw) { camRaw = raw; camSince = now; }
            // Ignore blips: a camera has to be on for over a second to count, and off for a few seconds to stop counting.
            if (camOn != camRaw && now - camSince >= (camRaw ? 1200 : 2500))
            {
                camOn = camRaw; changed = true;
                if (camOn) lockPause = false;
                else if (camera.InUse) lockPause = true;   // not counted only because the PC is locked: the call itself goes on
                else camEnded = true;
            }
            else if (lockPause && !locked && now - unlockedAt > 3000 && !camera.InUse && now - camSince >= 2500)
            {
                // the call ended while the PC was locked
                lockPause = false; camEnded = true; changed = true;
            }
            if (now - condAt >= 1000)
            {
                condAt = now;
                string was = condWait;
                bool ok = ConditionMet(DateTime.Now);
                if (ok != condOk) { condOk = ok; changed = true; }
                else if (was != condWait) SyncPanel(true);
            }
            if (changed)
            {
                bool wants = camOn && condOk;
                // A manual switch lasts until automatic mode next changes its mind, or until the camera stops:
                // a light switched on by hand for a call outside the schedule goes off again when the call ends.
                if (wants != autoWants || camEnded) { autoWants = wants; autoOverride = null; graceUntil = -1; }
                StateChanged();
            }
            else if (graceUntil >= 0 && now >= graceUntil) { graceUntil = -1; autoOverride = null; StateChanged(); }
        }

        // The schedule that is chosen: 0 always, 1 in low light, 2 sunset to sunrise, 3 set hours. Until one is
        // chosen it is low light where there is a light sensor (as on the Mac), otherwise sunset to sunrise.
        int ChosenWhen()
        {
            int w = s.When;
            if (w < 0 || w > 3) w = light.Available ? 1 : 2;
            if (w == 1 && !light.Available) w = 2;
            return w;
        }

        // The schedule in force. It differs from the chosen one only while a light sensor is not answering:
        // sunset to sunrise then stands in for low light, and low light comes back when the sensor does.
        int WhenMode()
        {
            int w = ChosenWhen();
            return w == 1 && light.Stalled ? 2 : w;
        }

        // The light sensor is read whenever low light is the chosen schedule, including while the sensor is not
        // answering, so that the schedule comes back by itself when the sensor does.
        void SyncLight()
        {
            if (s.Auto && ChosenWhen() == 1) { light.Threshold = s.LuxOn; light.Start(); }
            else light.Stop();
        }

        void RefreshSun(DateTime now)
        {
            if (sunDay == now.Date) return;
            double lat, lon;
            Place.Resolve(s, out lat, out lon, out placeName);
            sunLat = lat; sunLon = lon;
            double tz = TimeZoneInfo.Local.GetUtcOffset(now.Date.AddHours(12)).TotalHours;
            sunKind = Sun.Times(now.Date, lat, lon, tz, out sunRise, out sunSet);
            sunDay = now.Date;
        }

        static string TimeText(DateTime t) { return t.ToString("t"); }
        static string TimeText(int minutes) { return DateTime.Today.AddMinutes(minutes).ToString("t"); }

        // Is the schedule satisfied at this moment? When it is not, condWait says why, for the controls' state line.
        bool ConditionMet(DateTime now)
        {
            switch (WhenMode())
            {
                case 1:
                    condWait = light.Lux < 0f ? "Waiting for the light sensor" : "The room is bright enough";
                    return light.Dark;
                case 2:
                    RefreshSun(now);
                    if (sunKind == 1) return true;                                  // the sun stays down all day
                    if (sunKind == 2) { condWait = "Off while the sun is up"; return false; }
                    DateTime start = sunSet.AddMinutes(-s.Margin), end = sunRise.AddMinutes(s.Margin);
                    condWait = "Off until " + TimeText(start);
                    return now >= start || now < end;
                case 3:
                    if (s.From == s.To) return true;                                // the same time twice means all day
                    int m = now.Hour * 60 + now.Minute;
                    condWait = "Off until " + TimeText(s.From);
                    return s.From < s.To ? (m >= s.From && m < s.To) : (m >= s.From || m < s.To);
                default:
                    return true;
            }
        }

        static int StepLux(int cur, bool up)
        {
            int[] steps = { 10, 20, 30, 50, 80, 120, 200, 300, 500 };
            if (up) { foreach (int v in steps) if (v > cur) return v; return steps[steps.Length - 1]; }
            for (int i = steps.Length - 1; i >= 0; i--) if (steps[i] < cur) return steps[i];
            return steps[0];
        }

        // ---- state changes
        void TogglePower()
        {
            bool on = !EffectiveOn;
            // In automatic mode a switch by hand overrides it for now. Switching back to what automatic mode
            // wants anyway just ends the override, so the state line goes back to saying why.
            if (s.Auto) { autoOverride = on == autoWants ? (bool?)null : on; graceUntil = -1; } else s.On = on;
            StateChanged();
        }

        void SetAuto(bool auto)
        {
            if (auto == s.Auto) return;
            bool was = EffectiveOn;
            if (auto)
            {
                autoFailed = false;
                camera.Start();
                camRaw = camOn = false; camSince = clock.ElapsedMilliseconds; lockPause = false;
                unlocked = false; unlockedAt = -100000;   // an unlock that happened in manual mode is old news
                s.Auto = true;
                if (s.When < 0) s.When = ChosenWhen();   // settle the default schedule the first time automatic is chosen
                SyncLight();
                condOk = ConditionMet(DateTime.Now); condAt = clock.ElapsedMilliseconds; autoWants = false;
                // Keep the light as it is for a moment while the first camera report comes in.
                autoOverride = was; graceUntil = clock.ElapsedMilliseconds + 3200;
            }
            else
            {
                s.Auto = false; s.On = was; autoOverride = null; graceUntil = -1; autoWants = false;
                camera.Stop();
                SyncLight();
            }
            StateChanged();
        }

        void StateChanged()
        {
            bool on = EffectiveOn;
            onItem.Checked = on;
            tray.Text = TrayText();
            if (!on && !s.OffTip)
            {
                // Once only: with the light off nothing of RingLight is left on screen, so say where it went.
                s.OffTip = true;
                string lead = hotkey.Registered ? hotkey.Combo + ", or the" : "The";
                tray.ShowBalloonTip(6000, "RingLight is still running", lead + " ring icon by the clock (it may be under the ^ arrow), turns the light back on.", ToolTipIcon.Info);
            }
            SyncBoost();
            SyncPanel(true);
            MarkSave();
            timer.Interval = 15;
        }

        void MarkSave() { saveAt = clock.ElapsedMilliseconds + 600; }

        void SyncBoost() { booster.Set(s.Boost && EffectiveOn && mon != null, mon); }

        void ApplyCapture()
        {
            bool hide = s.HideCapture && !capturable;
            ring.SetCaptureHidden(hide); handle.SetCaptureHidden(hide); panel.SetCaptureHidden(hide);
        }

        // ---- the controls
        string StateLine()
        {
            bool on = EffectiveOn;
            if (!s.Auto) return on ? "On" : "Off";
            if (autoOverride.HasValue && graceUntil < 0) return on ? "On for now" : "Off for now";
            if (!condOk) return condWait;   // outside the schedule: "Off until 15:28", "The room is bright enough"
            if (camOn) return "On while your camera is in use";
            return camera.Silent ? "Waiting for Windows to report the camera" : "Turns on when your camera is on";
        }

        string ScreenName() { int i = ClampScreen(); return i == 0 ? "Main screen" : "Screen " + (i + 1); }
        bool screenOpen;   // the Screen list inside More options is opened out (not saved: it starts closed)

        void SyncPanel(bool render)
        {
            panel.LightOn = EffectiveOn; panel.Auto = s.Auto;
            // When Windows would not report the camera, choosing Automatically again is how to retry, so it stays a
            // normal choice and its note says so.
            panel.AutoNote = autoFailed ? "didn't start; choose to retry" : "when your camera is on";
            panel.Brightness = s.Brightness; panel.Temp = s.Temp; panel.Dim = s.Dim;
            panel.Recede = s.Recede; panel.HideCapture = s.HideCapture; panel.Boost = s.Boost; panel.More = s.More;
            panel.SchedOpen = s.SchedOpen; panel.LowLight = light.Available;
            panel.CaptureAvailable = LayeredWindow.CanHideFromCapture;
            panel.Startup = startupOn; panel.HotkeyLine = HotkeyLine();
            panel.MultiScreen = mons.Count > 1; panel.ScreenLabel = ScreenName();
            panel.Screen = ClampScreen(); panel.ScreenOpen = screenOpen && mons.Count > 1;
            var names = new string[mons.Count]; var notes = new string[mons.Count];
            for (int i = 0; i < mons.Count; i++)
            {
                names[i] = i == 0 ? "Main screen" : "Screen " + (i + 1);
                notes[i] = mons[i].Bounds.Width + " \u00D7 " + mons[i].Bounds.Height;
            }
            panel.ScreenNames = names; panel.ScreenNotes = notes;
            int st = booster.State;
            panel.BoostAvailable = st != 3;
            panel.BoostNote = booster.Active ? "This screen is at full brightness for now"
                : st == 3 ? "Not available on this screen"
                : st == 2 ? "This screen is already at full brightness"
                : st == 0 ? "Checking this screen..."
                : "Full screen brightness while the light is on";
            panel.Subtitle = StateLine();
            if (s.Auto)
            {
                // The controls show the schedule that was chosen, even while sunset times are standing in for a
                // light sensor that is not answering; the note under it says when that is so.
                int wm = ChosenWhen();
                panel.When = wm;
                panel.LuxText = s.LuxOn + " lux"; panel.MarginText = s.Margin + " min";
                panel.LuxAtMin = StepLux(s.LuxOn, false) == s.LuxOn; panel.LuxAtMax = StepLux(s.LuxOn, true) == s.LuxOn;
                panel.MarginAtMin = s.Margin <= 0; panel.MarginAtMax = s.Margin >= 120;
                panel.FromText = TimeText(s.From); panel.ToText = TimeText(s.To);
                panel.WhenNote = ""; panel.WhenPlace = "";
                if (wm == 1)
                {
                    float lx = light.Lux;
                    panel.WhenNote = light.Stalled ? "Sensor not answering; using sunset times"
                        : lx < 0f ? "Reading the room light..." : "Room light now " + (int)Math.Round(lx) + " lux";
                }
                else if (wm == 2)
                {
                    RefreshSun(DateTime.Now);
                    panel.WhenNote = sunKind == 1 ? "It is dark all day here today"
                        : sunKind == 2 ? "The sun does not set here today"
                        : "Sunset " + TimeText(sunSet) + ", sunrise " + TimeText(sunRise);
                    panel.WhenPlace = placeName;
                }
            }
            if (render && panel.Visible) panel.Render();
        }

        static bool IsDark()
        {
            try
            {
                using (var k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"))
                {
                    object v = k == null ? null : k.GetValue("AppsUseLightTheme");
                    return v is int && (int)v == 0;
                }
            }
            catch { return true; }
        }

        Mon MonAt(int x, int y)
        {
            foreach (var m in mons) if (m.Bounds.Contains(x, y)) return m;
            return mons.Count > 0 ? mons[0] : mon;
        }

        // mode 0: under the pill on the ring when the light is showing; mode 1: beside the tray icon.
        void ShowPanel(int mode)
        {
            if (mon == null) return;
            startupOn = IsStartup();
            SyncPanel(false);
            booster.Probe(mon);
            bool dark = IsDark();
            // The light is brought to the front once, when it appears, so that whatever another program puts on
            // top later (a call's always-on-top toolbar, say) stays in front of it. Giving the controls the
            // keyboard brings the light's whole group of windows forward again, so the nearest window that was
            // in front of the light is noted here, and the light and the pill are put back behind it below.
            IntPtr front = ring.Visible ? Native.WindowInFront(ring.Handle, IntPtr.Zero) : IntPtr.Zero;
            if (mode == 0 && ring.Visible && handle.Visible)
            {
                var h = handle.Area;
                panel.ShowAt(h.X + h.Width / 2, h.Bottom + (int)Math.Round(10 * mon.Scale), false, mon.Work, mon.Scale, dark, true);
            }
            else
            {
                Native.POINT p; Native.GetCursorPos(out p);
                Mon m = mode == 1 ? MonAt(p.X, p.Y) : mons[0];
                int ax = mode == 1 ? p.X : m.Work.Right - (int)Math.Round(172 * m.Scale);
                // Beside the tray icon, which is at the top of the screen when the taskbar is.
                bool top = mode == 1 && p.Y < m.Work.Top + m.Work.Height / 2;
                int gap = (int)Math.Round(12 * m.Scale);
                panel.ShowAt(ax, top ? m.Work.Top + gap : m.Work.Bottom - gap, !top, m.Work, m.Scale, dark, true);
            }
            ApplyCapture();
            panel.Raise();
            if (front != IntPtr.Zero && ring.Visible) { Native.PlaceBehind(ring.Handle, front); Native.PlaceBehind(handle.Handle, front); }
            // Putting the light back behind that window can leave it in front of the controls, even though the light
            // owns them (Windows does not hold to that while a window is moved without its owned windows), so the
            // controls are brought to the front once more, last of all.
            panel.Raise();
            panelAwaySince = -1;
            panelShownAt = clock.ElapsedMilliseconds;
            timer.Interval = 15;
        }

        void TogglePanel(int mode)
        {
            if (panel.Visible) { panel.HidePanel(); return; }
            if ((DateTime.Now - panel.LastHidden).TotalMilliseconds < 300) return;
            ShowPanel(mode);
        }

        void OnPanelSlide(string id, int v)
        {
            if (id == "brightness") { if (s.Brightness == v) return; s.Brightness = v; geomDirty = true; }
            else if (id == "temp") { if (s.Temp == v) return; s.Temp = v; lookDirty = true; }
            else if (id == "dim") { if (s.Dim == v) return; s.Dim = v; lookDirty = true; }
            else return;
            MarkSave();
            SyncPanel(false);
            panelDirty = true;   // painted on the next tick, together with the ring
        }

        void OnPanelClick(string id)
        {
            if (id.StartsWith("scr:"))
            {
                // a screen picked from the Screen list: the light moves there, and the controls follow it
                int pick;
                if (int.TryParse(id.Substring(4), out pick) && pick >= 0 && pick < mons.Count && pick != ClampScreen())
                {
                    s.Screen = pick;
                    reopenPanel = ring.Visible; displayDirty = true;
                }
                MarkSave();
                SyncPanel(true);
                return;
            }
            if (id.StartsWith("when:"))
            {
                // one of the schedule choices; "in low light" is only offered where there is a light sensor
                int pick;
                if (int.TryParse(id.Substring(5), out pick) && pick >= 0 && pick <= 3 && (pick != 1 || light.Available)) { s.When = pick; Rethink(); }
                MarkSave();
                SyncPanel(true);
                return;
            }
            switch (id)
            {
                case "power": TogglePower(); return;
                case "auto": SetAuto(true); return;
                case "manual": SetAuto(false); return;
                case "quit": Quit(); return;
                // Only one of the two sections is open at a time, so the controls always fit on the screen.
                case "more": s.More = !s.More; if (s.More) s.SchedOpen = false; break;
                case "sched": s.SchedOpen = !s.SchedOpen; if (s.SchedOpen) s.More = false; break;
                case "recede": s.Recede = !s.Recede; break;
                case "capture": s.HideCapture = !s.HideCapture; ApplyCapture(); break;
                case "boost": s.Boost = !s.Boost; SyncBoost(); break;
                case "startup": SetStartup(!IsStartup()); startupOn = IsStartup(); break;
                case "lux-": case "lux+":
                    s.LuxOn = StepLux(s.LuxOn, id.EndsWith("+")); light.Threshold = s.LuxOn; Rethink(); break;
                case "margin-": case "margin+":
                    s.Margin = Math.Max(0, Math.Min(120, s.Margin + (id.EndsWith("+") ? 15 : -15))); Rethink(); break;
                case "from-": case "from+":
                    s.From = (s.From + (id.EndsWith("+") ? 15 : 1425)) % 1440; Rethink(); break;
                case "to-": case "to+":
                    s.To = (s.To + (id.EndsWith("+") ? 15 : 1425)) % 1440; Rethink(); break;
                case "screen": screenOpen = !screenOpen; break;
            }
            MarkSave();
            SyncPanel(true);
        }

        // The schedule's settings changed: re-read the sensor need and re-evaluate on the next tick.
        void Rethink()
        {
            SyncLight();
            condAt = -100000;
        }

        // ---- start with Windows
        static bool IsStartup()
        {
            try { using (var k = Registry.CurrentUser.OpenSubKey(RunKey)) return k != null && k.GetValue("RingLight") != null; }
            catch { return false; }
        }

        static void SetStartup(bool on)
        {
            try
            {
                using (var k = Registry.CurrentUser.CreateSubKey(RunKey))
                {
                    if (on && LaunchCommand.Length > 0) k.SetValue("RingLight", LaunchCommand);
                    else k.DeleteValue("RingLight", false);
                }
            }
            catch { }
        }

        // If the files were moved, keep the startup entry pointing at the new location.
        static void RefreshStartupPath() { if (IsStartup()) SetStartup(true); }

        // True when Windows itself (taskbar, Start) is in light mode, whatever apps are set to.
        static bool LightTaskbar()
        {
            try
            {
                using (var k = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"))
                {
                    object v = k == null ? null : k.GetValue("SystemUsesLightTheme");
                    return v is int && (int)v == 1;
                }
            }
            catch { return false; }
        }

        // The tray icon: a small ring, pale on a dark taskbar and dark amber on a light one.
        static Icon MakeIcon(bool lightTaskbar)
        {
            using (var bmp = new Bitmap(32, 32, PixelFormat.Format32bppArgb))
            {
                using (var g = Graphics.FromImage(bmp))
                {
                    g.SmoothingMode = SmoothingMode.AntiAlias;
                    g.Clear(Color.Transparent);
                    using (var p = Gfx.RoundRect(4.5f, 7.5f, 23f, 17f, 6f))
                    using (var pen = new Pen(Kit.C(lightTaskbar ? Kit.RinglightAmber : Kit.RinglightGlow), Kit.TrayStroke)) g.DrawPath(pen, p);
                }
                IntPtr h = bmp.GetHicon();
                try { using (var tmp = Icon.FromHandle(h)) return (Icon)tmp.Clone(); }
                finally { Native.DestroyIcon(h); }
            }
        }

        void Quit()
        {
            if (quitting) return;
            quitting = true;
            timer.Stop();
            s.Save();
            try { camera.Stop(); } catch { }
            try { light.Stop(); } catch { }
            try { booster.Shutdown(); } catch { }
            tray.Visible = false;
            tray.Dispose();
            hotkey.Dispose();
            panel.AllowClose = handle.AllowClose = ring.AllowClose = true;
            panel.Close(); handle.Close(); ring.Close();
            ExitThread();
        }

        // Asks a running copy to shut down cleanly. Returns false if none is running.
        public static bool SignalQuit()
        {
            try { using (var e = EventWaitHandle.OpenExisting("RingLight_Quit")) { e.Set(); return true; } }
            catch { return false; }
        }

        public static string StatusFile { get { return Path.Combine(Log.Dir, "status.txt"); } }

        // Asks a running copy to write its status file. Returns false if none is running.
        public static bool SignalStatus()
        {
            try
            {
                try { File.Delete(StatusFile); } catch { }
                using (var e = EventWaitHandle.OpenExisting("RingLight_Status")) { e.Set(); return true; }
            }
            catch { return false; }
        }

        // What the app currently thinks, in plain words: the answer to "why is the light on (or off)?".
        void WriteStatus()
        {
            try
            {
                var sb = new StringBuilder();
                DateTime now = DateTime.Now;
                bool on = EffectiveOn;
                int wm = WhenMode();
                string[] names = { "always", "in low light", "sunset to sunrise", "set hours" };
                sb.AppendLine("RingLight " + Version + " status at " + now.ToString("yyyy-MM-dd HH:mm:ss"));
                sb.AppendLine("light: " + (on ? "on" : "off") + " (" + StateLine() + ")");
                sb.AppendLine("ring window showing: " + ring.Visible + ", opacity " + (int)alpha + " of 255");
                sb.AppendLine("mode: " + (s.Auto ? "automatic" : "manual"));
                if (s.Auto)
                {
                    bool met = ConditionMet(now);
                    int chosen = ChosenWhen();
                    sb.AppendLine("schedule: " + names[chosen]
                        + (chosen != wm ? " (the light sensor is not answering, so " + names[wm] + " is used for now)" : "")
                        + "; satisfied right now: " + met + (met ? "" : " (" + condWait + ")"));
                    if (wm == 2)
                    {
                        RefreshSun(now);
                        sb.AppendLine(sunKind == 1 ? "sun: stays down all day here today" : sunKind == 2 ? "sun: stays up all day here today"
                            : "sun: sets " + TimeText(sunSet) + ", rises " + TimeText(sunRise) + "; margin " + s.Margin + " min; worked out for " + placeName
                              + " (" + sunLat.ToString("0.00", CultureInfo.InvariantCulture) + ", " + sunLon.ToString("0.00", CultureInfo.InvariantCulture) + ")");
                    }
                    if (wm == 3) sb.AppendLine("set hours: " + TimeText(s.From) + " to " + TimeText(s.To));
                    sb.AppendLine("camera in use: " + camOn + " (raw report " + camera.InUse + "); detection failed: " + camera.Failed + "; not answering just now: " + camera.Silent + "; PC locked: " + locked);
                    if (autoOverride.HasValue) sb.AppendLine("switched by hand for now: " + (autoOverride.Value ? "on" : "off"));
                }
                sb.AppendLine("light sensor: " + (!light.Available ? "none on this PC"
                    : light.Stalled ? "present, but it has given no reading for at least ten seconds"
                    : light.Lux >= 0 ? "present, reading " + (int)Math.Round(light.Lux) + " lux, on below " + s.LuxOn
                    : "present, not being read"));
                if (mon != null)
                    sb.AppendLine("screen: " + mon.Device + ", " + mon.Bounds.Width + "x" + mon.Bounds.Height + " at " + (int)Math.Round(mon.Scale * 100) + "%, usable area " + mon.Work.Width + "x" + mon.Work.Height + (ring.Ready ? ", band " + ring.R.Band.ToString("0") + " px" : ""));
                sb.AppendLine("brightness " + s.Brightness + ", colour " + s.Temp + ", dim " + s.Dim + ", recede from pointer " + s.Recede + ", hidden from capture " + (s.HideCapture && !capturable && LayeredWindow.CanHideFromCapture)
                    + (LayeredWindow.CanHideFromCapture ? "" : " (this version of Windows cannot do that)"));
                sb.AppendLine("boost: " + (s.Boost ? "switched on" : "switched off") + "; screen state " + booster.State + " (1 can boost, 2 already full, 3 not available); raised right now: " + booster.Active
                    + (s.OwedDev.Length > 0 ? "; a screen is still owed its old brightness (" + s.OwedOrig + ")" : ""));
                sb.AppendLine("hotkey: " + (hotkey.Combo.Length == 0 ? "none" : hotkey.Combo + (hotkey.Registered ? "" : " (could not be registered: in use elsewhere)")));
                Directory.CreateDirectory(Log.Dir);
                File.WriteAllText(StatusFile, sb.ToString());
            }
            catch (Exception ex) { Log.Write(ex); }
        }

        public static void Run(string launchCommand, bool capturable)
        {
            LaunchCommand = launchCommand ?? "";
            bool created;
            using (var mutex = new Mutex(true, "RingLight_SingleInstance", out created))
            {
                if (!created)
                {
                    // Already running: let that copy come to the front and open its controls.
                    try { Native.AllowSetForegroundWindow(-1); EventWaitHandle.OpenExisting("RingLight_ShowPanel").Set(); } catch { }
                    return;
                }
                showEvent = new EventWaitHandle(false, EventResetMode.AutoReset, "RingLight_ShowPanel");
                quitEvent = new EventWaitHandle(false, EventResetMode.AutoReset, "RingLight_Quit");
                statusEvent = new EventWaitHandle(false, EventResetMode.AutoReset, "RingLight_Status");
                Dpi.Enable();
                try { Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException); } catch { }
                Application.ThreadException += delegate(object o, ThreadExceptionEventArgs e) { Log.Write(e.Exception); };
                // An error on one of the background threads ends the program; at least leave a note of what it was.
                AppDomain.CurrentDomain.UnhandledException += delegate(object o, UnhandledExceptionEventArgs e)
                {
                    var ex = e.ExceptionObject as Exception;
                    if (ex != null) Log.Write(ex);
                };
                Application.EnableVisualStyles();
                Application.Run(new App(capturable));
                GC.KeepAlive(mutex);
            }
        }
    }

    // ------------------------------------------------------------------ diagnostics
    // Renders sample pictures to a folder. Nothing is shown on screen.
    public static class Preview
    {
        static void Window(Graphics g, float x, float y, float w, float h, float sc, Color c)
        {
            using (var p = Gfx.RoundRect(x, y, w, h, 8 * sc))
            using (var b = new SolidBrush(c)) g.FillPath(b, p);
            using (var b = new SolidBrush(Color.FromArgb(230, 232, 238))) g.FillRectangle(b, x + 24 * sc, y + 20 * sc, 180 * sc, 10 * sc);
            using (var b = new SolidBrush(Color.FromArgb(58, 60, 70)))
                for (int i = 0; i < 16; i++)
                    g.FillRectangle(b, x + 24 * sc, y + (58 + i * 34) * sc, (w - 48 * sc) * (0.5f + 0.5f * ((i * 37) % 10) / 10f), 10 * sc);
        }

        static Bitmap Desktop(int w, int h, int taskbar, float sc)
        {
            var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb);
            using (var g = Graphics.FromImage(bmp))
            {
                g.Clear(Color.FromArgb(22, 24, 29));
                g.SmoothingMode = SmoothingMode.AntiAlias;
                Window(g, w * 0.03f, h * 0.04f, w * 0.50f, h * 0.84f, sc, Color.FromArgb(32, 33, 38));
                Window(g, w * 0.48f, h * 0.10f, w * 0.49f, h * 0.78f, sc, Color.FromArgb(41, 42, 49));
                using (var b = new SolidBrush(Color.FromArgb(15, 16, 19))) g.FillRectangle(b, 0, h - taskbar, w, taskbar);
                using (var b = new SolidBrush(Color.FromArgb(96, 104, 122)))
                    for (int i = 0; i < 9; i++) g.FillRectangle(b, w / 2f + (i - 4.5f) * 44 * sc, h - taskbar + 12 * sc, 24 * sc, taskbar - 24 * sc);
            }
            return bmp;
        }

        static RingRenderer Overlay(Bitmap desk, Rectangle work, float sc, int brightness, int temp, int dimA, int holeX, int holeY)
        {
            // As in the app, the ring covers the usable area only (not the taskbar).
            var rr = new RingRenderer();
            int w = work.Width, h = work.Height;
            IntPtr mem = Marshal.AllocHGlobal(w * h * 4);
            try
            {
                rr.Geometry(w, h, new Rectangle(0, 0, w, h), sc, brightness);
                rr.Look(temp, dimA);
                rr.Paint(mem);
                if (holeX >= 0)
                {
                    int r1 = RingRenderer.HoleRadius(sc, rr.Band), hx = holeX - work.X, hy = holeY - work.Y;
                    rr.SetHole(r1, 1f);
                    rr.PaintBox(mem, new Rectangle(hx - r1, hy - r1, 2 * r1 + 1, 2 * r1 + 1), true, hx, hy, r1);
                }
                using (var ringBmp = new Bitmap(w, h, w * 4, PixelFormat.Format32bppPArgb, mem))
                using (var g = Graphics.FromImage(desk)) g.DrawImageUnscaled(ringBmp, work.X, work.Y);
            }
            finally { Marshal.FreeHGlobal(mem); }
            return rr;
        }

        static void Pill(Bitmap desk, Rectangle work, RingRenderer rr, float sc)
        {
            var r = HandleWindow.RectFor(work, rr, sc, 500);
            using (var pill = new Bitmap(r.Width, r.Height, PixelFormat.Format32bppPArgb))
            {
                using (var g = Graphics.FromImage(pill)) { g.Clear(Color.Transparent); HandleWindow.DrawPill(g, r.Width, r.Height, false, false); }
                using (var g = Graphics.FromImage(desk)) g.DrawImageUnscaled(pill, r.X, r.Y);
            }
        }

        static void Crop(Bitmap src, Rectangle r, int zoom, string path)
        {
            using (var b = new Bitmap(r.Width * zoom, r.Height * zoom, PixelFormat.Format32bppArgb))
            {
                using (var g = Graphics.FromImage(b))
                {
                    g.InterpolationMode = InterpolationMode.NearestNeighbor;
                    g.PixelOffsetMode = PixelOffsetMode.Half;
                    g.DrawImage(src, new Rectangle(0, 0, b.Width, b.Height), r, GraphicsUnit.Pixel);
                }
                b.Save(path, ImageFormat.Png);
            }
        }

        internal static void Fill(PanelWindow p, bool more)
        {
            p.LightOn = true; p.Auto = false; p.Brightness = 42; p.Temp = 47; p.Dim = 30;
            p.Recede = true; p.HideCapture = true; p.Boost = false; p.BoostAvailable = true; p.Startup = false; p.More = more;
            p.MultiScreen = true; p.ScreenLabel = "Main screen"; p.Subtitle = "On"; p.BoostNote = "Full screen brightness while the light is on";
            p.ScreenNames = new[] { "Main screen", "Screen 2" }; p.ScreenNotes = new[] { "2560 \u00D7 1440", "1920 \u00D7 1080" }; p.Screen = 0; p.ScreenOpen = false;
            p.HotkeyLine = "Ctrl+Alt+L turns it on or off";
        }

        // The controls in automatic mode, with one of the four schedules chosen.
        internal static void Sched(PanelWindow p, int when)
        {
            Fill(p, false);
            p.Auto = true; p.When = when; p.LightOn = when != 2; p.SchedOpen = true; p.LowLight = true;
            p.LuxText = "80 lux"; p.MarginText = "30 min"; p.FromText = "15:30"; p.ToText = "08:30";
            p.WhenPlace = when == 2 ? "London" : "";
            p.WhenNote = when == 1 ? "Room light now 43 lux" : when == 2 ? "Sunset 15:58, sunrise 07:36" : "";
            p.Subtitle = when == 2 ? "Off until 15:28" : "On while your camera is in use";
        }

        public static void Run(string dir)
        {
            Directory.CreateDirectory(dir);
            int w = 1920, h = 1080, tb = 48;
            var work = new Rectangle(0, 0, w, h - tb);

            using (var desk = Desktop(w, h, tb, 1f))
            {
                var rr = Overlay(desk, work, 1f, 42, 47, 0, -1, -1);
                Pill(desk, work, rr, 1f);
                desk.Save(Path.Combine(dir, "p1-default.png"), ImageFormat.Png);
                Crop(desk, new Rectangle(0, 0, 400, 280), 3, Path.Combine(dir, "p2-corner-zoom.png"));
            }
            using (var desk = Desktop(w, h, tb, 1f))
            {
                var rr = Overlay(desk, work, 1f, 100, 12, 96, -1, -1);
                Pill(desk, work, rr, 1f);
                desk.Save(Path.Combine(dir, "p3-max-warm-dim.png"), ImageFormat.Png);
            }
            using (var desk = Desktop(w, h, tb, 1f))
            {
                var rr = Overlay(desk, work, 1f, 42, 47, 0, 330, 60);
                Pill(desk, work, rr, 1f);
                Crop(desk, new Rectangle(0, 0, 960, 540), 1, Path.Combine(dir, "p4-pointer-gap.png"));
            }
            using (var desk = Desktop(w, h, tb, 1f))
            {
                var rr = Overlay(desk, work, 1f, 0, 100, 0, -1, -1);
                Pill(desk, work, rr, 1f);
                desk.Save(Path.Combine(dir, "p5-min-cool.png"), ImageFormat.Png);
            }
            foreach (bool dark in new[] { true, false })
            {
                using (var canvas = new Bitmap(760, 700, PixelFormat.Format32bppArgb))
                {
                    using (var g = Graphics.FromImage(canvas))
                    using (var p = new PanelWindow(IntPtr.Zero))
                    {
                        g.Clear(dark ? Color.FromArgb(44, 46, 54) : Color.FromArgb(212, 218, 228));
                        Fill(p, false);
                        using (var b = p.RenderBitmap(1f, dark)) g.DrawImageUnscaled(b, 6, 6);
                        Fill(p, true);
                        using (var b = p.RenderBitmap(1f, dark)) g.DrawImageUnscaled(b, 384, 6);
                    }
                    canvas.Save(Path.Combine(dir, dark ? "p6-panel-dark.png" : "p7-panel-light.png"), ImageFormat.Png);
                }
            }
            // automatic mode: the schedule row closed, then opened out with each of three choices
            using (var canvas = new Bitmap(1528, 620, PixelFormat.Format32bppArgb))
            {
                using (var g = Graphics.FromImage(canvas))
                using (var p = new PanelWindow(IntPtr.Zero))
                {
                    g.Clear(Color.FromArgb(44, 46, 54));
                    for (int i = 0; i < 4; i++)
                    {
                        Sched(p, i == 0 ? 2 : i);
                        p.SchedOpen = i != 0;
                        p.LowLight = i != 3;   // the last one as it looks on a PC with no light sensor
                        using (var b = p.RenderBitmap(1f, true)) g.DrawImageUnscaled(b, 6 + i * 380, 6);
                    }
                }
                canvas.Save(Path.Combine(dir, "p9-schedule.png"), ImageFormat.Png);
            }
            // the Screen list opened out (dark, then light), and the states for things that can't be used or can't go
            // further: no light sensor, the sunset margin at 0, and automatic mode that Windows would not start
            using (var canvas = new Bitmap(1528, 760, PixelFormat.Format32bppArgb))
            {
                using (var g = Graphics.FromImage(canvas))
                using (var p = new PanelWindow(IntPtr.Zero))
                {
                    g.Clear(Color.FromArgb(44, 46, 54));
                    foreach (bool dark in new[] { true, false })
                    {
                        Fill(p, true); p.ScreenOpen = true; p.Screen = 1; p.ScreenLabel = "Screen 2";
                        using (var b = p.RenderBitmap(1f, dark)) g.DrawImageUnscaled(b, 6 + (dark ? 0 : 380), 6);
                    }
                    Sched(p, 2); p.LowLight = false; p.MarginText = "0 min"; p.MarginAtMin = true;
                    using (var b = p.RenderBitmap(1f, true)) g.DrawImageUnscaled(b, 6 + 760, 6);
                    Fill(p, false); p.AutoNote = "didn't start; choose to retry";
                    using (var b = p.RenderBitmap(1f, true)) g.DrawImageUnscaled(b, 6 + 1140, 6);
                }
                canvas.Save(Path.Combine(dir, "p10-screens-and-limits.png"), ImageFormat.Png);
            }
            // the keyboard focus outline on each kind of stop: a choice (dark), a slider (light), a stepper (dark),
            // and the stepper arrows' 28 by 28 hover area
            using (var canvas = new Bitmap(1528, 760, PixelFormat.Format32bppArgb))
            {
                using (var g = Graphics.FromImage(canvas))
                using (var p = new PanelWindow(IntPtr.Zero))
                {
                    g.Clear(Color.FromArgb(44, 46, 54));
                    Fill(p, false); p.Auto = true; p.SchedOpen = false;
                    using (var b = p.RenderBitmap(1f, true, false, null, "manual")) g.DrawImageUnscaled(b, 6, 6);
                    using (var b = p.RenderBitmap(1f, false, false, null, "brightness")) g.DrawImageUnscaled(b, 386, 6);
                    Sched(p, 2);
                    using (var b = p.RenderBitmap(1f, true, false, null, "margin")) g.DrawImageUnscaled(b, 766, 6);
                    using (var b = p.RenderBitmap(1f, true, false, "margin+", null)) g.DrawImageUnscaled(b, 1146, 6);
                }
                canvas.Save(Path.Combine(dir, "p11-keyboard-and-click-targets.png"), ImageFormat.Png);
            }
            // a Windows contrast theme (the one Windows has now; on a PC without one, Windows' default colours):
            // More options open with a switch that can't be used, the pointer over a choice, the keyboard on a slider,
            // and the light off
            using (var canvas = new Bitmap(1148, 800, PixelFormat.Format32bppArgb))
            {
                using (var g = Graphics.FromImage(canvas))
                using (var p = new PanelWindow(IntPtr.Zero))
                {
                    g.Clear(Color.FromArgb(44, 46, 54));
                    Fill(p, true); p.BoostAvailable = false; p.BoostNote = "Not supported by this screen";
                    using (var b = p.RenderBitmap(1f, true, true, "manual", null)) g.DrawImageUnscaled(b, 6, 6);
                    using (var b = p.RenderBitmap(1f, true, true, null, "dim")) g.DrawImageUnscaled(b, 386, 6);
                    p.LightOn = false; p.Subtitle = "Off"; p.Startup = true;
                    using (var b = p.RenderBitmap(1f, true, true, null, "startup")) g.DrawImageUnscaled(b, 766, 6);
                }
                canvas.Save(Path.Combine(dir, "p12-contrast-theme.png"), ImageFormat.Png);
            }
            // Windows' Text size at 150%: the whole card grows
            using (var canvas = new Bitmap(940, 900, PixelFormat.Format32bppArgb))
            {
                using (var g = Graphics.FromImage(canvas))
                using (var p = new PanelWindow(IntPtr.Zero))
                {
                    g.Clear(Color.FromArgb(44, 46, 54));
                    Sched(p, 2);
                    using (var b = p.RenderBitmap(1f, true)) g.DrawImageUnscaled(b, 6, 6);
                    using (var b = p.RenderBitmap(1.5f, true)) g.DrawImageUnscaled(b, 386, 6);
                }
                canvas.Save(Path.Combine(dir, "p13-text-size-150.png"), ImageFormat.Png);
            }
            // the laptop panel: 125% scaling
            using (var desk = Desktop(w, h, 60, 1.25f))
            {
                var work125 = new Rectangle(0, 0, w, h - 60);
                var rr = Overlay(desk, work125, 1.25f, 42, 30, 0, -1, -1);
                Pill(desk, work125, rr, 1.25f);
                using (var p = new PanelWindow(IntPtr.Zero))
                {
                    Fill(p, true);
                    using (var b = p.RenderBitmap(1.25f, true))
                    using (var g = Graphics.FromImage(desk)) g.DrawImageUnscaled(b, (w - b.Width) / 2, 110);
                }
                desk.Save(Path.Combine(dir, "p8-scale-125.png"), ImageFormat.Png);
            }
        }
    }

    // Automatic tests for the controls card: run with "RingLight.exe -Test <folder>". They write tests.txt there and
    // end with exit code 1 if any test fails. They draw nothing on screen.
    public static class Tests
    {
        static readonly List<string> report = new List<string>();
        static int failed;

        static void Check(string name, bool ok, string detail)
        {
            report.Add((ok ? "PASS  " : "FAIL  ") + name + (ok || detail == null ? "" : "  (" + detail + ")"));
            if (!ok) failed++;
        }

        // A card with the schedule and More options both open, so every kind of stop is there.
        static PanelWindow Card(List<string> clicks, List<string> slides)
        {
            var p = new PanelWindow(IntPtr.Zero);
            Preview.Sched(p, 2);
            p.More = true; p.BoostAvailable = false; p.BoostNote = "Not supported by this screen";
            p.Clicked = id => clicks.Add(id);
            p.Slid = (id, v) => slides.Add(id + "=" + v);
            using (p.RenderBitmap(1f, true)) { }   // lays it out
            return p;
        }

        static void Relayout(PanelWindow p) { using (p.RenderBitmap(1f, true)) { } }

        static string Ids(PanelWindow p) { var ids = new List<string>(); foreach (var h in p.Stops) ids.Add(h.Id); return string.Join(" ", ids.ToArray()); }

        public static int Run(string dir)
        {
            Directory.CreateDirectory(dir);
            report.Clear(); failed = 0;
            try { All(); }
            catch (Exception ex) { Check("the tests ran to the end", false, ex.GetType().Name + ": " + ex.Message); Log.Write(ex); }
            report.Add("");
            report.Add(failed == 0 ? "All tests passed." : failed + " test(s) failed.");
            File.WriteAllLines(Path.Combine(dir, "tests.txt"), report.ToArray());
            return failed == 0 ? 0 : 1;
        }

        static void All()
        {
            var clicks = new List<string>(); var slides = new List<string>();

            // ---- keyboard: the Tab order
            using (var p = Card(clicks, slides))
            {
                // In low light can't be used on this card (no light sensor is set), and Boost can't be used: neither is a stop
                p.LowLight = false; Relayout(p);
                string want = "power brightness temp auto manual sched when:0 when:2 when:3 margin more dim recede capture startup screen quit";
                Check("Tab order is top to bottom, and skips what can't be used", Ids(p) == want, Ids(p));
                Check("no focus outline before a key is pressed", !p.KeyNav && p.FocusId == null, null);
                p.HandleKey(Keys.Tab);
                Check("first Tab shows the focus on the first control", p.KeyNav && p.FocusId == "power", p.FocusId);
                p.HandleKey(Keys.Tab);
                Check("Tab moves to the next control", p.FocusId == "brightness", p.FocusId);
                p.HandleKey(Keys.Tab | Keys.Shift); p.HandleKey(Keys.Tab | Keys.Shift);
                Check("Shift+Tab wraps from the first control to the last", p.FocusId == "quit", p.FocusId);
                p.HandleKey(Keys.Tab);
                Check("Tab wraps from the last control to the first", p.FocusId == "power", p.FocusId);
                p.HandleKey(Keys.Down); p.HandleKey(Keys.Down); p.HandleKey(Keys.Up);
                Check("the down and up arrow keys move like Tab and Shift+Tab", p.FocusId == "brightness", p.FocusId);
                int n = p.Stops.Count;
                for (int i = 0; i < n; i++) p.HandleKey(Keys.Tab);
                Check("Tab visits every control once and comes back round", p.FocusId == "brightness", p.FocusId);
                Check("Ctrl and Alt key presses are left alone", !p.HandleKey(Keys.Tab | Keys.Control) && !p.HandleKey(Keys.Tab | Keys.Alt), null);
            }

            // ---- keyboard: sliders
            clicks.Clear(); slides.Clear();
            using (var p = Card(clicks, slides))
            {
                p.HandleKey(Keys.Tab); p.HandleKey(Keys.Tab);   // brightness
                p.Brightness = 42; p.HandleKey(Keys.Right);
                p.Brightness = 42; p.HandleKey(Keys.Left);
                p.Brightness = 98; p.HandleKey(Keys.Right);
                p.Brightness = 2; p.HandleKey(Keys.Left);
                Check("arrow keys move a slider 5 at a time and stop at 0 and 100",
                    string.Join(" ", slides.ToArray()) == "brightness=47 brightness=37 brightness=100 brightness=0", string.Join(" ", slides.ToArray()));
                slides.Clear();
                p.HandleKey(Keys.Space); p.HandleKey(Keys.Enter);
                Check("Space and Enter do nothing on a slider", clicks.Count == 0 && slides.Count == 0, string.Join(" ", clicks.ToArray()));
                p.HandleKey(Keys.Tab); p.Temp = 50; p.HandleKey(Keys.Right);
                Check("the colour slider moves with the arrow keys", slides.Count == 1 && slides[0] == "temp=55", string.Join(" ", slides.ToArray()));
            }

            // ---- keyboard: steppers, at and away from their limits
            clicks.Clear(); slides.Clear();
            using (var p = Card(clicks, slides))
            {
                while (p.FocusId != "margin") p.HandleKey(Keys.Tab);
                p.HandleKey(Keys.Right); p.HandleKey(Keys.Left);
                Check("arrow keys step a stepper", string.Join(" ", clicks.ToArray()) == "margin+ margin-", string.Join(" ", clicks.ToArray()));
                clicks.Clear(); p.MarginAtMin = true; Relayout(p);
                p.HandleKey(Keys.Left); p.HandleKey(Keys.Right);
                Check("a stepper at its limit doesn't go past it", string.Join(" ", clicks.ToArray()) == "margin+", string.Join(" ", clicks.ToArray()));
                clicks.Clear(); p.MarginAtMin = false; p.MarginAtMax = true; Relayout(p);
                p.HandleKey(Keys.Right);
                Check("a stepper at its top limit doesn't go past it", clicks.Count == 0, string.Join(" ", clicks.ToArray()));
                clicks.Clear(); p.HandleKey(Keys.Space);
                Check("Space does nothing on a stepper", clicks.Count == 0, string.Join(" ", clicks.ToArray()));
            }

            // ---- keyboard: Space and Enter click each kind of row
            clicks.Clear(); slides.Clear();
            using (var p = Card(clicks, slides))
            {
                foreach (string id in new[] { "power", "manual", "sched", "when:3", "more", "recede", "screen", "quit" })
                {
                    while (p.FocusId != id) p.HandleKey(Keys.Tab);
                    p.HandleKey(Keys.Space); p.HandleKey(Keys.Enter);
                }
                string want = "power power manual manual sched sched when:3 when:3 more more recede recede screen screen quit quit";
                Check("Space and Enter click a header, choice, list, section, switch and Quit", string.Join(" ", clicks.ToArray()) == want, string.Join(" ", clicks.ToArray()));
                clicks.Clear(); p.HandleKey(Keys.A);
                Check("other keys are left alone", clicks.Count == 0, null);
            }

            // ---- keyboard: the outline is for the keyboard only
            using (var p = Card(clicks, slides))
            {
                p.HandleKey(Keys.Tab);
                var down = typeof(Control).GetMethod("OnMouseDown", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic);
                down.Invoke(p, new object[] { new MouseEventArgs(MouseButtons.Left, 1, 1, 1, 0) });
                Check("a mouse click hides the focus outline", !p.KeyNav, null);
                p.HandleKey(Keys.Tab);
                Check("the next Tab shows it again where it was", p.KeyNav && p.FocusId == "power", p.FocusId);
            }

            // ---- click targets: each stepper arrow is 28 by 28
            using (var p = Card(clicks, slides))
            {
                foreach (string id in new[] { "margin-", "margin+" })
                {
                    var h = p.Find(id);
                    // 28 by 28 is what Blake chose (Apple's size for a Mac control), so it is written here, not read from the kit
                    Check("stepper arrow " + id + " can be clicked across 28 by 28", h != null && h.R.Width >= 28f - 0.01f && h.R.Height >= 28f - 0.01f,
                        h == null ? "missing" : h.R.Width + " by " + h.R.Height);
                }
                p.When = 3; p.WhenNote = ""; Relayout(p);
                var to = p.Find("to+");
                Check("the Set hours steppers still fit inside the card", to != null && to.R.Right <= Kit.CardWidth - Kit.Space3 + 0.01f, to == null ? "missing" : "ends at " + to.R.Right);
                var from = p.Find("from+"); var toMinus = p.Find("to-");
                Check("the Set hours arrows don't overlap", from != null && toMinus != null && from.R.Right <= toMinus.R.Left, null);
            }

            // ---- contrast theme: only the theme's colours
            using (var p = Card(clicks, slides))
            using (var normal = p.RenderBitmap(1f, true, false, null, null))
            using (var hc = p.RenderBitmap(1f, true, true, "manual", "dim"))
            {
                var kitOnly = new[] { Kit.Pick(true, Kit.OnDark, Kit.OnLight), Kit.Pick(true, Kit.ActionDark, Kit.ActionLight), Kit.Pick(true, Kit.DangerDark, Kit.DangerLight) };
                Check("the normal card uses the kit's own green, blue and red", Count(normal, kitOnly) > 0, null);
                Check("a contrast theme uses none of the kit's own green, blue or red", Count(hc, kitOnly) == 0, Count(hc, kitOnly) + " pixels");
                Check("a contrast theme draws the card in the theme's background", Count(hc, new[] { SystemColors.Window }) > 1000, null);
                Check("a contrast theme draws things that are on in the theme's highlight", Count(hc, new[] { SystemColors.Highlight }) > 0, null);
            }

            // ---- text size
            float t = PanelWindow.TextScale();
            Check("the Text size setting reads between 100% and 225%", t >= 1f && t <= 2.25f, t.ToString());
            foreach (float f in new[] { 1f, 1.5f, 2.25f })
                using (var p = Card(clicks, slides))
                using (var b = p.RenderBitmap(f, true))
                {
                    int shadow = (int)Math.Round(Kit.CardShadowSpread * f), w = b.Width - 2 * shadow, h = b.Height - 2 * shadow;
                    Check("at Text size " + (int)(f * 100) + "% the whole card grows with it", Math.Abs(w - Kit.CardWidth * f) <= 1, w + " wide");
                    // a 1080p screen less its taskbar, at 100% scaling
                    float fit = PanelWindow.FitScale(f, h, 1032);
                    Check("at Text size " + (int)(f * 100) + "% it shrinks back to fit a 1080p screen", h * fit / f <= 1032 - Kit.Space5 * fit + 1 && fit >= 0.5f * f,
                        "scale " + fit.ToString("0.00") + ", " + (int)(h * fit / f) + " px tall");
                }
        }

        static int Count(Bitmap b, Color[] colours)
        {
            int n = 0;
            for (int y = 0; y < b.Height; y++)
                for (int x = 0; x < b.Width; x++)
                {
                    Color c = b.GetPixel(x, y);
                    if (c.A < 255) continue;
                    foreach (var k in colours) if (c.R == k.R && c.G == k.G && c.B == k.B) { n++; break; }
                }
            return n;
        }
    }

    // Shows the real windows on a blank backdrop for a few seconds, takes pictures of them and records timings.
    // The backdrop keeps whatever is on the screen out of the pictures.
    public static class SelfTest
    {
        static void Wait(int ms)
        {
            var sw = Stopwatch.StartNew();
            while (sw.ElapsedMilliseconds < ms) { Application.DoEvents(); Thread.Sleep(8); }
        }

        // True only once the backdrop has been seen to be in front. No picture is taken otherwise, so that whatever
        // is on the screen can never end up in one.
        static bool clean;

        static void Shot(Rectangle r, float k, string path)
        {
            if (!clean) return;
            using (var full = new Bitmap(r.Width, r.Height, PixelFormat.Format32bppArgb))
            {
                using (var g = Graphics.FromImage(full)) g.CopyFromScreen(r.X, r.Y, 0, 0, r.Size);
                if (k >= 0.999f) { full.Save(path, ImageFormat.Png); return; }
                using (var small = new Bitmap((int)(r.Width * k), (int)(r.Height * k), PixelFormat.Format32bppArgb))
                {
                    using (var g = Graphics.FromImage(small)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.DrawImage(full, 0, 0, small.Width, small.Height); }
                    small.Save(path, ImageFormat.Png);
                }
            }
        }

        static Color Pixel(int x, int y)
        {
            using (var b = new Bitmap(1, 1, PixelFormat.Format32bppArgb))
            {
                using (var g = Graphics.FromImage(b)) g.CopyFromScreen(x, y, 0, 0, new Size(1, 1));
                return b.GetPixel(0, 0);
            }
        }

        public static void Run(string dir, int screen)
        {
            Directory.CreateDirectory(dir);
            Dpi.Enable();
            var log = new StringBuilder();
            var mons = Monitors.All();
            var m = mons[Math.Max(0, Math.Min(mons.Count - 1, screen))];
            log.AppendLine(string.Format("screen {0}: bounds {1}, work {2}, scale {3}", m.Device, m.Bounds, m.Work, m.Scale));
            string tag = "s" + screen + "-";

            using (var back = new Form())
            using (var ring = new RingWindow())
            {
                back.FormBorderStyle = FormBorderStyle.None; back.StartPosition = FormStartPosition.Manual; back.ShowInTaskbar = false;
                back.BackColor = Color.FromArgb(22, 23, 27); back.TopMost = true; back.Bounds = m.Bounds;
                back.Show();
                // A program started in the background is not always allowed to put a new window in front, so ask
                // for the front explicitly and then check, at several points, that the backdrop really is what shows.
                Native.SetWindowPos(back.Handle, new IntPtr(-1), 0, 0, 0, 0, 0x1 | 0x2 | 0x10);
                Wait(250);
                clean = true;
                foreach (var f in new[] { new PointF(0.5f, 0.5f), new PointF(0.2f, 0.25f), new PointF(0.8f, 0.25f), new PointF(0.2f, 0.8f), new PointF(0.8f, 0.8f) })
                {
                    Color c = Pixel(m.Bounds.X + (int)(m.Bounds.Width * f.X), m.Bounds.Y + (int)(m.Bounds.Height * f.Y));
                    if (Math.Abs(c.R - 22) > 2 || Math.Abs(c.G - 23) > 2 || Math.Abs(c.B - 27) > 2) clean = false;
                }
                log.AppendLine(clean ? "backdrop is in front: pictures will be taken" : "backdrop could NOT be brought to the front: no pictures taken, timings only");
                IntPtr rh = ring.Handle;
                using (var handle = new HandleWindow(rh))
                using (var panel = new PanelWindow(rh))
                {
                    IntPtr hh = handle.Handle; GC.KeepAlive(hh);
                    var sw = Stopwatch.StartNew();
                    ring.Rebuild(m, 42, 47, 0);
                    log.AppendLine("first build: " + sw.ElapsedMilliseconds + " ms; band " + ring.R.Band.ToString("0.0") + " px, inner radius " + ring.R.Ri.ToString("0.0") + " px");
                    handle.Place(HandleWindow.RectFor(ring.Area, ring.R, m.Scale, 500));
                    ring.Show(); handle.Show(); ring.Raise(); handle.Raise();
                    Wait(350);
                    Shot(m.Bounds, 0.5f, Path.Combine(dir, tag + "1-default.png"));
                    Shot(new Rectangle(m.Bounds.X, m.Bounds.Y, 560, 400), 1f, Path.Combine(dir, tag + "2-corner.png"));

                    // the gap that follows the pointer (driven directly; the real pointer is not touched)
                    int by = ring.Area.Y + (int)(ring.R.Outer.Top + ring.R.Band / 2f);
                    int bx = ring.Area.X + (int)(ring.R.Outer.Left + ring.R.Band / 2f), bmid = ring.Area.Y + ring.Area.Height / 2;
                    ring.UpdateHole(ring.Area.X + 330, by, 1f);
                    Wait(200);
                    Shot(new Rectangle(m.Bounds.X, m.Bounds.Y, 760, 420), 1f, Path.Combine(dir, tag + "3-pointer-gap.png"));
                    double total = 0, worst = 0; int frames = 0;
                    for (int x = ring.Area.X + 150; x < ring.Area.Right - 150; x += 12)
                    {
                        sw.Restart();
                        ring.UpdateHole(x, by, 1f);
                        double ms = sw.Elapsed.TotalMilliseconds;
                        total += ms; if (ms > worst) worst = ms; frames++;
                        Application.DoEvents();
                    }
                    log.AppendLine(string.Format("pointer gap: {0} frames, average {1:0.00} ms, worst {2:0.00} ms", frames, total / Math.Max(1, frames), worst));
                    ring.UpdateHole(0, 0, 0f);

                    // opacity-only update (used for fading in and out)
                    ring.Alpha = 110;
                    bool alphaOnly = ring.Present(false, Rectangle.Empty);
                    Wait(150);
                    Color faded = Pixel(bx, bmid);
                    ring.Alpha = 255; ring.Present(false, Rectangle.Empty);
                    Wait(120);
                    Color solid = Pixel(bx, bmid);
                    log.AppendLine("opacity-only update accepted: " + alphaOnly + "; band pixel faded " + faded.R + "," + faded.G + "," + faded.B + " then solid " + solid.R + "," + solid.G + "," + solid.B);

                    // how long a change of width or colour takes
                    foreach (int b in new[] { 0, 25, 50, 75, 100 })
                    {
                        sw.Restart(); ring.Rebuild(m, b, 47, 0);
                        log.AppendLine(string.Format("rebuild at brightness {0}: {1:0.0} ms (band {2:0} px)", b, sw.Elapsed.TotalMilliseconds, ring.R.Band));
                    }
                    sw.Restart(); ring.Relook(20, 60);
                    log.AppendLine(string.Format("colour change: {0:0.0} ms", sw.Elapsed.TotalMilliseconds));

                    // widest band, warm, dimmed, with the controls open over it: the controls must stay on top
                    ring.Rebuild(m, 100, 15, 90);
                    handle.Place(HandleWindow.RectFor(ring.Area, ring.R, m.Scale, 500));
                    panel.HotkeyLine = "Ctrl+Alt+L turns it on or off";
                    panel.LightOn = true; panel.Brightness = 100; panel.Temp = 15; panel.Dim = 47; panel.Recede = true; panel.HideCapture = true;
                    panel.BoostAvailable = true; panel.BoostNote = "Full screen brightness while the light is on"; panel.More = true;
                    panel.MultiScreen = mons.Count > 1; panel.ScreenLabel = "Main screen"; panel.Subtitle = "On";
                    panel.ShowAt(handle.Area.X + handle.Area.Width / 2, handle.Area.Bottom + (int)Math.Round(10 * m.Scale), false, m.Work, m.Scale, true, false);
                    panel.Raise();
                    Wait(350);
                    Shot(m.Bounds, 0.5f, Path.Combine(dir, tag + "4-wide-warm-dim-panel.png"));
                    int pw = (int)(380 * m.Scale), ph = (int)(700 * m.Scale);
                    Shot(new Rectangle(m.Bounds.X + (m.Bounds.Width - pw) / 2, m.Bounds.Y, pw, Math.Min(ph, m.Bounds.Height)), 1f, Path.Combine(dir, tag + "5-panel.png"));
                    Color overBand = Pixel(panel.Area.X + panel.Area.Width / 2, panel.Area.Y + (int)(40 * m.Scale));
                    log.AppendLine("pixel inside the panel where it overlaps the band: " + overBand.R + "," + overBand.G + "," + overBand.B + " (dark means the panel is on top)");

                    // The controls must stay in front even when the light is raised after them, which is what happens
                    // when the light is switched on from the controls. That holds only if the light's window really
                    // owns the pill and the controls.
                    log.AppendLine("the light's window owns the pill: " + (Native.GetOwner(handle.Handle) == rh) + "; owns the controls: " + (Native.GetOwner(panel.Handle) == rh));
                    ring.Raise(); handle.Raise();
                    Wait(250);
                    Color raised = Pixel(panel.Area.X + panel.Area.Width / 2, panel.Area.Y + (int)(40 * m.Scale));
                    log.AppendLine("the same pixel after the light is raised again: " + raised.R + "," + raised.G + "," + raised.B + " (dark means the controls stayed on top)");
                    Shot(new Rectangle(m.Bounds.X + (m.Bounds.Width - pw) / 2, m.Bounds.Y, pw, Math.Min(ph, m.Bounds.Height)), 1f, Path.Combine(dir, tag + "5b-panel-after-raise.png"));

                    // The controls close when another window takes the keyboard. The backdrop stands in for the program
                    // the user was working in.
                    back.Activate();
                    Wait(150);
                    log.AppendLine("controls closed when another window took the keyboard: " + !panel.Visible);
                    // Opened the way the app opens them, they take the keyboard (so Esc works). Closing them must
                    // hand it back to where it was, never to the light's window, which ignores it.
                    panel.ShowAt(handle.Area.X + handle.Area.Width / 2, handle.Area.Bottom + (int)Math.Round(10 * m.Scale), false, m.Work, m.Scale, true, true);
                    panel.Raise();
                    Wait(200);
                    bool panelActive = Native.GetActiveWindow() == panel.Handle, panelFront = Native.GetForegroundWindow() == panel.Handle;
                    panel.HidePanel();
                    Wait(200);
                    IntPtr act = Native.GetActiveWindow(), fg = Native.GetForegroundWindow();
                    log.AppendLine("controls were the active window: " + panelActive + " (and the foreground window: " + panelFront + "); after closing them the active window is "
                        + (act == rh ? "THE LIGHT (wrong)" : act == back.Handle ? "the backdrop (right)" : act == IntPtr.Zero ? "none" : "something else")
                        + " and the foreground window is " + (fg == rh ? "THE LIGHT (wrong)" : fg == back.Handle ? "the backdrop (right)" : "something else"));

                    // Switching the light off must not take the controls away with it.
                    panel.ShowAt(handle.Area.X + handle.Area.Width / 2, handle.Area.Bottom + (int)Math.Round(10 * m.Scale), false, m.Work, m.Scale, true, false);
                    panel.Raise();
                    ring.Hide();
                    Wait(200);
                    log.AppendLine("controls still showing while the light is hidden: " + (panel.Visible && Native.IsWindowVisible(panel.Handle)));
                    ring.Show(); ring.Raise(); handle.Raise();
                    Wait(200);
                    Color back2 = Pixel(panel.Area.X + panel.Area.Width / 2, panel.Area.Y + (int)(40 * m.Scale));
                    log.AppendLine("the same pixel after the light is shown again: " + back2.R + "," + back2.G + "," + back2.B + " (dark means the controls stayed on top)");

                    // Another program's always-on-top window that appears after the light (a call's toolbar, say)
                    // sits in front of the light. Opening the controls must not pull the light back in front of it.
                    panel.HidePanel();
                    Wait(100);
                    using (var other = new Form())
                    {
                        other.FormBorderStyle = FormBorderStyle.None; other.StartPosition = FormStartPosition.Manual; other.ShowInTaskbar = false;
                        other.BackColor = Color.FromArgb(40, 90, 160); other.TopMost = true;
                        other.Bounds = new Rectangle(m.Work.X + (int)(80 * m.Scale), m.Work.Y + (int)(10 * m.Scale), (int)(240 * m.Scale), (int)(44 * m.Scale));
                        other.Show();
                        Wait(200);
                        bool before = Native.IsInFront(other.Handle, rh);
                        IntPtr front = Native.WindowInFront(rh, other.Handle);
                        panel.ShowAt(handle.Area.X + handle.Area.Width / 2, handle.Area.Bottom + (int)Math.Round(10 * m.Scale), false, m.Work, m.Scale, true, true);
                        panel.Raise();
                        Wait(200);
                        bool opened = Native.IsInFront(other.Handle, rh);
                        if (front != IntPtr.Zero) { Native.PlaceBehind(rh, front); Native.PlaceBehind(handle.Handle, front); }
                        Wait(200);
                        bool restored = Native.IsInFront(other.Handle, rh), panelTop = Native.IsInFront(panel.Handle, other.Handle);
                        log.AppendLine("another program's always-on-top window is in front of the light: " + before + "; just after the controls open: " + opened
                            + "; once the light is put back behind it: " + restored + " (controls still in front of it: " + panelTop + ")");
                        Color strip = Pixel(other.Bounds.X + other.Bounds.Width / 2, other.Bounds.Y + other.Bounds.Height / 2);
                        log.AppendLine("that window's own colour shows where it overlaps the band: " + strip.R + "," + strip.G + "," + strip.B + " (40,90,160 means it is in front of the light)");
                        panel.HidePanel();
                        other.Hide();
                    }
                    back.Activate();
                    Wait(100);

                    // hidden from capture
                    ring.SetCaptureHidden(true); handle.SetCaptureHidden(true); panel.SetCaptureHidden(true);
                    Wait(300);
                    Color hidden = Pixel(bx, bmid);
                    log.AppendLine("band pixel with capture hidden: " + hidden.R + "," + hidden.G + "," + hidden.B + " (backdrop is 22,23,27)");
                    Shot(m.Bounds, 0.5f, Path.Combine(dir, tag + "6-hidden-from-capture.png"));

                    panel.Hide(); handle.Hide(); ring.Hide();
                }
                back.Hide();
            }
            File.WriteAllText(Path.Combine(dir, tag + "selftest.txt"), log.ToString());
        }
    }
}
'@

# The launcher starts this script with no window, so a failure here would otherwise leave nothing on screen and
# nothing in the log. Whatever goes wrong is written to the log, and on a normal start the log is opened.
try {
    Add-Type -TypeDefinition $code -ReferencedAssemblies System.Windows.Forms, System.Drawing, System.Management -IgnoreWarnings -ErrorAction Stop
    if ($CompileOnly) { 'Compiled OK'; return }
    # A folder given as a relative path is meant relative to where PowerShell is, which .NET does not follow.
    if ($Preview) {
        $dir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Preview)
        [RingLightApp.Preview]::Run($dir); "Previews written to $dir"; return
    }
    if ($Test) {
        $dir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Test)
        $failed = [RingLightApp.Tests]::Run($dir); Get-Content -LiteralPath (Join-Path $dir 'tests.txt'); exit $failed
    }
    if ($SelfTest) {
        $dir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SelfTest)
        [RingLightApp.SelfTest]::Run($dir, $Screen); "Self-test written to $dir"; return
    }
    if ($Quit) { if ([RingLightApp.App]::SignalQuit()) { 'Asked RingLight to quit' } else { 'RingLight is not running' }; return }
    if ($Status) {
        if (-not [RingLightApp.App]::SignalStatus()) { 'RingLight is not running'; return }
        $file = [RingLightApp.App]::StatusFile
        foreach ($i in 1..30) { if (Test-Path -LiteralPath $file) { break }; Start-Sleep -Milliseconds 100 }
        if (Test-Path -LiteralPath $file) { Get-Content -LiteralPath $file } else { 'RingLight did not answer' }
        return
    }
    $launch = 'powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $PSCommandPath + '"'
    [RingLightApp.App]::Run($launch, [bool]$Capturable)
}
catch {
    # Only commands that still work where PowerShell is locked down are used here.
    $problem = "$_" -replace '\s*[\r\n]+\s*', ' | '
    $diagnostic = $CompileOnly -or $Preview -or $Test -or $SelfTest -or $Quit -or $Status
    try {
        $folder = Join-Path $env:APPDATA 'RingLight'
        New-Item -ItemType Directory -Force -Path $folder | Out-Null
        $log = Join-Path $folder 'error.log'
        Add-Content -LiteralPath $log -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '  RingLight could not start: ' + $problem)
        if (-not $diagnostic) { Start-Process notepad.exe -ArgumentList ('"' + $log + '"') }
    } catch { }
    Write-Output ('RingLight could not start: ' + $problem)
    exit 1
}
