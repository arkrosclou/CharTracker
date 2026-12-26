"""Stops the installed app: ends other processes of the bundled pythonw.exe."""
import ctypes
import os
import sys
from ctypes import wintypes
from pathlib import Path

QUERY_AND_TERMINATE = 0x1000 | 0x0001


def main():
    own = os.path.normcase(sys.executable)
    # never touch other programs of a system-wide Python (run from source)
    if Path(sys.executable).parent != Path(__file__).resolve().parent.parent / 'python':
        return 1
    kernel32 = ctypes.WinDLL('kernel32')
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.OpenProcess.argtypes = (wintypes.DWORD, wintypes.BOOL, wintypes.DWORD)
    kernel32.QueryFullProcessImageNameW.argtypes = (wintypes.HANDLE, wintypes.DWORD, wintypes.LPWSTR,
                                                    ctypes.POINTER(wintypes.DWORD))
    kernel32.TerminateProcess.argtypes = (wintypes.HANDLE, wintypes.UINT)
    kernel32.CloseHandle.argtypes = (wintypes.HANDLE,)

    ids = (wintypes.DWORD * 4096)()
    used = wintypes.DWORD()
    ctypes.WinDLL('psapi').EnumProcesses(ids, ctypes.sizeof(ids), ctypes.byref(used))
    for pid in ids[:used.value // ctypes.sizeof(wintypes.DWORD)]:
        if pid == os.getpid():
            continue
        handle = kernel32.OpenProcess(QUERY_AND_TERMINATE, False, pid)
        if not handle:
            continue
        name = ctypes.create_unicode_buffer(32768)
        size = wintypes.DWORD(len(name))
        if kernel32.QueryFullProcessImageNameW(handle, 0, name, ctypes.byref(size)) and os.path.normcase(name.value) == own:
            kernel32.TerminateProcess(handle, 0)
        kernel32.CloseHandle(handle)
    return 0


if __name__ == '__main__':
    sys.exit(main())
