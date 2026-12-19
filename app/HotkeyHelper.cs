using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Interop;

namespace TCRLiveMenu;

public sealed class HotkeyHelper : IDisposable
{
    private const int WM_HOTKEY = 0x0312;
    private const int HOTKEY_ID = 0x7CF8;
    private const uint MOD_NOREPEAT = 0x4000;
    private const uint VK_F8 = 0x77;

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    private HwndSource? _source;
    private IntPtr _hwnd;
    private readonly Action _onPressed;
    public bool IsRegistered { get; private set; }

    public HotkeyHelper(Window window, Action onPressed)
    {
        _onPressed = onPressed;
        var helper = new WindowInteropHelper(window);
        _hwnd = helper.EnsureHandle();
        _source = HwndSource.FromHwnd(_hwnd);
        _source?.AddHook(WndProc);
        IsRegistered = RegisterHotKey(_hwnd, HOTKEY_ID, MOD_NOREPEAT, VK_F8);
    }

    private IntPtr WndProc(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg == WM_HOTKEY && wParam.ToInt32() == HOTKEY_ID)
        {
            _onPressed();
            handled = true;
        }
        return IntPtr.Zero;
    }

    public void Dispose()
    {
        if (IsRegistered && _hwnd != IntPtr.Zero)
        {
            UnregisterHotKey(_hwnd, HOTKEY_ID);
            IsRegistered = false;
        }
        _source?.RemoveHook(WndProc);
        _source = null;
    }
}
