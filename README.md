# Laptop Reminders

One PowerShell script for Windows laptops that shows two reminders:

- **Duplicate Chrome tabs** - when the same tab is open 5 or more times (repeats after 2 hours)
- **Restart** - when the laptop has been on for more than 7 days (repeats after 4 hours)

Restart now offers to save unsaved Word, Excel and PowerPoint files, then shows a 30-second countdown that can be cancelled. No popups appear during calls, presentations, full-screen apps or when the screen is locked.

## Install

Open Windows PowerShell **as administrator** and run:

```powershell
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'; & ([scriptblock]::Create((irm https://raw.githubusercontent.com/jesuahs-it/laptop-reminders/main/LaptopReminders.ps1))) -Install
```

It installs to `C:\IT_Scripts\LaptopReminders.ps1` and checks every 30 minutes for the signed-in user. Run the same command again to update.

## Other commands

| To do this | Command |
| --- | --- |
| Test the popups (never restarts, but really saves Office files) | `powershell -ExecutionPolicy Bypass -File C:\IT_Scripts\LaptopReminders.ps1 -Test` |
| See the logs | `powershell -ExecutionPolicy Bypass -File C:\IT_Scripts\LaptopReminders.ps1 -Logs` |
| Remove (as administrator) | `powershell -ExecutionPolicy Bypass -File C:\IT_Scripts\LaptopReminders.ps1 -Uninstall` |

Limits such as the number of days or tabs are in the SETTINGS section at the top of the script.

## Privacy

Logs stay on the laptop in `%LOCALAPPDATA%\LaptopReminders\reminder.log`. Tab names and file names are never written to them.

The ACT logo belongs to its owner and is not licensed for reuse.
