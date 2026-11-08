# Path A: Windows only — no admin rights needed

**~15–25 minutes · Beginner-friendly · Free · Works on locked company laptops**

Windows → one setup script → a local model on your graphics card → the invoice demo

This is the path for a PC where you can't install programs the usual way — a
company laptop, say. Everything installs **for your user only**, in your own
profile folder, so Windows never asks for an administrator password. One script
does all the work and tells you, in plain language, what it's doing and why.

Not sure this is your path? See [choose your path](README.md).

**What you get today:** the full [invoice demo](../demos/invoice-workflow/),
running on a real model on your machine. For *every* lab, use
[WSL](setup-wsl.md) or the [VirtualBox VM](setup-virtualbox-ubuntu.md) — the
labs are written for Linux.

**You need:** Windows 10 or 11, internet access, about **6 GB** of free disk
space, and 8 GB of RAM (16 GB is comfortable). A graphics card helps a lot but
isn't required.

## 1. Start the setup

Open **PowerShell**: click the Start menu, type `PowerShell`, and press
**Enter**. A blue or black window opens. Paste this line into it and press
**Enter**:

```powershell
irm https://raw.githubusercontent.com/hlerias/leapfrog/main/setup-windows.ps1 | iex
```

*Why paste a line?* It downloads the setup script from this GitHub repo and runs
it, just for this window. Nothing is changed in your system settings.

> **Paste blocked, or you'd rather see the files first?** Go to
> <https://github.com/hlerias/leapfrog>, click **Code → Download ZIP**, unzip
> it (right-click → **Extract All**), open the `leapfrog` folder and
> double-click **`setup-windows.cmd`**. If Windows shows *"Windows protected
> your PC"*, click **More info → Run anyway** — it's the same script.

## 2. Let it work

The script runs through these steps on its own. Each one is skipped if it's
already done, so you can stop and re-run it any time.

1. **Looks at your computer.** It reports your memory, free disk space and
   graphics card, and finds your company proxy if you have one.
2. **Installs Ollama**, the program that runs the model (about 1.7 GB). It goes
   into your profile, so no admin prompt. If your company blocks the installer,
   it unpacks a portable version instead.
3. **Downloads the model**, about 2 GB with a graphics card (`qwen2.5:3b`) or 1 GB
   without (`qwen2.5:1.5b`). This is the slow part — progress shows on screen.
4. **Checks the model really runs on your graphics card.** You should see:
   ```
   [OK] The model runs on your graphics card (100% on the GPU). Fast!
   ```
   No card, or an old driver? It says so and carries on with the processor.
5. **Gets the labs and Python**, again for your user only.
6. **Runs the invoice demo.**

> **VirtualBox installed?** The script first asks *where you run the labs*.
> Type **2** (here on Windows). Option 1 is for [path C](setup-virtualbox-ubuntu.md#11-use-your-graphics-card).

## 3. Watch the demo

The demo reads four sample invoices with the model, checks the numbers with
plain code, applies a spending policy, and routes each one: approve it, send it
for approval, or hold it for a human. The model can be wrong — the code around
it catches it. For each invoice you'll see the decision, and at the end:

```
  ④ DECIDE   ✓ AUTO-APPROVE — reconciled, and total 221.40 is under the 1000 limit
  ④ DECIDE   → NEEDS-APPROVAL — reconciled, but total 12750.00 is over the 1000 approval limit
  ④ DECIDE   ⚠ HOLD-REVIEW — reconciliation failed — a human must look
  ...
  routes:  auto-approve=1    hold-review=2    needs-approval=1
  OK — 4 invoice(s) processed, every route within policy.
```

That's it — a working AI pipeline on your own machine. 🎉 Read the
[demo's guide](../demos/invoice-workflow/README.md) to see what just happened
and try the exercises.

## 4. Run it again later

Double-click **`setup-windows.cmd`** in your `leapfrog` folder (the script puts
the labs in `C:\Users\<you>\leapfrog`). Everything is already installed, so it
goes straight to the demo.

The model keeps running in the background — Ollama's llama icon sits in the
system tray, next to the clock. Any program that speaks the OpenAI API can use
it at `http://localhost:11434/v1`; the script saves this in your user settings
(`LLM_BASE_URL`, `LLM_API_KEY`, `LLM_MODEL`) so the labs find it by themselves.

## What it installed, and how to remove it

| What | Where | To remove |
|---|---|---|
| Ollama | `%LOCALAPPDATA%\Programs\Ollama` (or `%LOCALAPPDATA%\leapfrog\ollama`) | **Settings → Apps → Ollama → Uninstall** (or delete the folder) |
| The model | `%USERPROFILE%\.ollama` | delete the folder |
| Python 3.12 | `%LOCALAPPDATA%\Programs\Python` | **Settings → Apps → Python 3.12 → Uninstall** |
| The labs | `%USERPROFILE%\leapfrog` | delete the folder |
| Settings | user environment variables `LLM_*` | **Start → "Edit environment variables for your account"** |

Nothing is installed for other users, and no system setting is changed.

## If something goes wrong

- **"Windows protected your PC"** — click **More info → Run anyway**. Windows
  shows this for any downloaded script.
- **"Ollama is blocked" / the download fails** — your network may block
  ollama.com. The script then tries Plan B: it runs the model inside Python
  (from Hugging Face) instead. It's a bigger download but often allowed.
- **"Python could not be installed"** — your company blocks it even per-user.
  Ask IT for **Python 3.12** (most company software portals have it), then run
  the setup again.
- **The model runs on the processor, but you have an NVIDIA card** — update the
  driver from <https://www.nvidia.com/drivers> (or ask IT), then run the setup
  again.
- **pip can't download packages** — usually a proxy the script couldn't detect.
  In PowerShell, run `$env:HTTPS_PROXY = "http://your-proxy:port"` (ask IT for
  the address), then the setup again in the same window.
- **Still stuck?** Copy the text from the setup window into an
  [issue on GitHub](https://github.com/hlerias/leapfrog/issues).
