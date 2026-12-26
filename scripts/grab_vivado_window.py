import argparse
import ctypes
from ctypes import wintypes
import time
from PIL import ImageGrab

try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    try:
        ctypes.windll.user32.SetProcessDPIAware()
    except Exception:
        pass

user32 = ctypes.windll.user32
dwmapi = getattr(ctypes.windll, "dwmapi", None)

SW_RESTORE = 9
SW_MAXIMIZE = 3
DWMWA_EXTENDED_FRAME_BOUNDS = 9
MOUSEEVENTF_LEFTDOWN = 0x0002
MOUSEEVENTF_LEFTUP = 0x0004
KEYEVENTF_KEYUP = 0x0002
VK_CONTROL = 0x11
VK_END = 0x23
VK_PGDN = 0x22


def find_vivado_hwnd(title_sub: str):
    matches = []

    @ctypes.WINFUNCTYPE(ctypes.c_bool, wintypes.HWND, wintypes.LPARAM)
    def enum_cb(hwnd, _lparam):
        if not user32.IsWindowVisible(hwnd):
            return True
        length = user32.GetWindowTextLengthW(hwnd)
        if length <= 0:
            return True
        buf = ctypes.create_unicode_buffer(length + 1)
        user32.GetWindowTextW(hwnd, buf, length + 1)
        txt = buf.value
        if "Vivado" in txt and title_sub in txt:
            matches.append((hwnd, txt))
        return True

    user32.EnumWindows(enum_cb, 0)
    return matches[0] if matches else (None, None)


def get_window_rect(hwnd):
    rect = wintypes.RECT()
    if dwmapi is not None:
        hr = dwmapi.DwmGetWindowAttribute(
            hwnd,
            DWMWA_EXTENDED_FRAME_BOUNDS,
            ctypes.byref(rect),
            ctypes.sizeof(rect),
        )
        if hr == 0:
            sw = user32.GetSystemMetrics(0)
            sh = user32.GetSystemMetrics(1)
            return (
                max(0, rect.left),
                max(0, rect.top),
                min(sw, rect.right),
                min(sh, rect.bottom),
            )
    user32.GetWindowRect(hwnd, ctypes.byref(rect))
    sw = user32.GetSystemMetrics(0)
    sh = user32.GetSystemMetrics(1)
    return (
        max(0, rect.left),
        max(0, rect.top),
        min(sw, rect.right),
        min(sh, rect.bottom),
    )


def click_at(x: int, y: int, double: bool = False):
    user32.SetCursorPos(x, y)
    time.sleep(0.05)
    count = 2 if double else 1
    for _ in range(count):
        user32.mouse_event(MOUSEEVENTF_LEFTDOWN, 0, 0, 0, 0)
        time.sleep(0.03)
        user32.mouse_event(MOUSEEVENTF_LEFTUP, 0, 0, 0, 0)
        if double:
            time.sleep(0.06)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--title", default="TTCS_RTL")
    parser.add_argument("--out", default="")
    parser.add_argument("--delay", type=float, default=0.8)
    parser.add_argument("--click-rel", nargs=2, type=float, default=None)
    parser.add_argument("--dblclick-rel", nargs=2, type=float, default=None)
    parser.add_argument("--ctrl-end", action="store_true")
    args = parser.parse_args()

    hwnd = None
    title = ""
    for _ in range(40):
        hwnd, title = find_vivado_hwnd(args.title)
        if hwnd is not None:
            break
        time.sleep(0.25)

    if hwnd is None:
        raise SystemExit(f"Vivado window matching '{args.title}' not found")

    if user32.IsIconic(hwnd):
        user32.ShowWindow(hwnd, SW_RESTORE)
        time.sleep(0.2)
    user32.ShowWindow(hwnd, SW_MAXIMIZE)
    user32.SetForegroundWindow(hwnd)
    time.sleep(args.delay)

    left, top, right, bottom = get_window_rect(hwnd)
    width = max(1, right - left)
    height = max(1, bottom - top)

    if args.click_rel is not None:
        cx = int(left + args.click_rel[0] * width)
        cy = int(top + args.click_rel[1] * height)
        click_at(cx, cy, double=False)

    if args.dblclick_rel is not None:
        cx = int(left + args.dblclick_rel[0] * width)
        cy = int(top + args.dblclick_rel[1] * height)
        click_at(cx, cy, double=True)

    if args.ctrl_end:
        user32.keybd_event(VK_CONTROL, 0, 0, 0)
        user32.keybd_event(VK_END, 0, 0, 0)
        time.sleep(0.03)
        user32.keybd_event(VK_END, 0, KEYEVENTF_KEYUP, 0)
        user32.keybd_event(VK_CONTROL, 0, KEYEVENTF_KEYUP, 0)

    if args.out:
        time.sleep(0.35)
        bbox = get_window_rect(hwnd)
        img = ImageGrab.grab(bbox=bbox, all_screens=True)
        img.save(args.out)
        print(f"Saved screenshot: {args.out} ({img.size[0]}x{img.size[1]}) [{title}]")


if __name__ == "__main__":
    main()
