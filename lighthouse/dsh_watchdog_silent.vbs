' SK-DSH-Watchdog silent launcher (2026-10-31)
Set sh = CreateObject("WScript.Shell")
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File ""D:\VCP\dsh_watchdog.ps1""", 0, False