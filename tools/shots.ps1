Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;
public static class Shots {
    delegate bool EnumProc(IntPtr w, IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr p);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr w, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr w);
    [DllImport("user32.dll")] static extern int GetWindowText(IntPtr w, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr w, out RECT r);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr w, IntPtr dc, uint flags);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
    // The process's visible game window (not the netplay session window)
    public static IntPtr GameWindow(uint pid) { return Window(pid, false); }
    // The game window, or (session) the netplay session window
    public static IntPtr Window(uint pid, bool session) {
        IntPtr found = IntPtr.Zero;
        EnumWindows((w, p) => {
            uint owner; GetWindowThreadProcessId(w, out owner);
            if (owner != pid || !IsWindowVisible(w)) return true;
            var s = new StringBuilder(256); GetWindowText(w, s, 256);
            string t = s.ToString();
            if (t.Length == 0 || t.Contains("Netplay") != session) return true;
            found = w; return false;
        }, IntPtr.Zero);
        return found;
    }
    public static bool Save(uint pid, string file) { return SaveWindow(pid, file, false); }
    public static IntPtr Titled(uint pid, string part) {
        IntPtr found = IntPtr.Zero;
        EnumWindows((w, p) => {
            uint owner; GetWindowThreadProcessId(w, out owner);
            if (owner != pid || !IsWindowVisible(w)) return true;
            var s = new StringBuilder(256); GetWindowText(w, s, 256);
            if (!s.ToString().Contains(part)) return true;
            found = w; return false;
        }, IntPtr.Zero);
        return found;
    }
    public static bool SaveTitled(uint pid, string part, string file) {
        IntPtr w = Titled(pid, part);
        if (w == IntPtr.Zero) return false;
        RECT r; GetWindowRect(w, out r);
        int width = r.R - r.L, height = r.B - r.T;
        if (width <= 0 || height <= 0) return false;
        using (var bmp = new Bitmap(width, height)) {
            using (var g = Graphics.FromImage(bmp)) {
                IntPtr dc = g.GetHdc();
                PrintWindow(w, dc, 2);
                g.ReleaseHdc(dc);
            }
            bmp.Save(file, System.Drawing.Imaging.ImageFormat.Png);
        }
        return true;
    }
    public static bool SaveWindow(uint pid, string file, bool session) {
        IntPtr w = Window(pid, session);
        if (w == IntPtr.Zero) return false;
        RECT r; GetWindowRect(w, out r);
        int width = r.R - r.L, height = r.B - r.T;
        if (width <= 0 || height <= 0) return false;
        using (var bmp = new Bitmap(width, height)) {
            using (var g = Graphics.FromImage(bmp)) {
                IntPtr dc = g.GetHdc();
                PrintWindow(w, dc, 2);
                g.ReleaseHdc(dc);
            }
            bmp.Save(file, System.Drawing.Imaging.ImageFormat.Png);
        }
        return true;
    }
}
'@

