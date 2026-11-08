# Path B: WSL — Linux built into Windows (recommended)

**~30 minutes · Beginner-friendly · Free · Needs admin rights once**

Windows → WSL → Ubuntu → the labs, on your graphics card

**WSL** (the Windows Subsystem for Linux) is Microsoft's own way to run Linux
on Windows. It's built in, starts in seconds, and shares your files with
Windows — no separate virtual machine to manage. It's the best path if you can
install programs on your PC: every lab and demo runs, and if you have an NVIDIA
graphics card, WSL uses it directly through your normal Windows driver.

Not sure this is your path? See [choose your path](README.md). No admin rights?
Use [path A](setup-windows.md) instead.

**You need:** Windows 10 (version 2004 or later) or Windows 11, admin rights
for step 1, about **10 GB** of free disk space, and 8 GB of RAM (16 GB is
comfortable).

## 1. Install WSL

Right-click the **Start** button and choose **Terminal (Admin)** (on Windows 10:
**Windows PowerShell (Admin)**). Click **Yes** when Windows asks. Then run:

```powershell
wsl --install -d Ubuntu
```

**Restart your PC** when it finishes. This is the only step that needs admin
rights.

> **"Virtualization is disabled" or error 0x80370102?** WSL uses the same CPU
> feature as virtual machines. Turn it on as in
> [step 1 of the VirtualBox guide](setup-virtualbox-ubuntu.md#1-turn-on-virtualization),
> then run the command again.

## 2. Create your Linux account

After the restart, Ubuntu opens by itself (if not, open **Ubuntu** from the
Start menu). The first start takes a minute, then asks for a **username and
password**. Pick anything you'll remember — this is your Linux account, separate
from Windows. You won't see the password as you type it; that's normal.

From now on, open **Ubuntu** from the Start menu whenever you want to work on
the labs.

## 3. Install the basics

In the Ubuntu window, run:

```bash
sudo apt update && sudo apt upgrade -y && sudo apt install -y python3 python3-pip python3-venv git curl zstd
```

It asks for the password from step 2. This takes a few minutes.

## 4. Get the labs

```bash
git clone https://github.com/hlerias/leapfrog.git
cd leapfrog
```

## 5. Run the model and the invoice demo

```bash
cd demos/invoice-workflow && ./run.sh
```

This one command installs [Ollama](https://ollama.com) (the program that runs
the model), downloads a Qwen model, checks it runs on your graphics card, and
runs the demo. You should see:

```
✓ on the graphics card of this machine (100% GPU) — fast
```

First time, it downloads about 2–3 GB, so give it a few minutes. No graphics
card? It picks a smaller model and runs on the processor — slower, but it works.

> **Already set up path A on this PC?** WSL may find the Ollama that's running
> on Windows and use that instead. That's fine — it uses the same graphics card.

## 6. Set up the labs

Go back to the main folder, install the labs' Python packages, and point them
at your model:

```bash
cd ~/leapfrog
python3 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt
cat >> ~/.bashrc <<'EOF'
export LLM_BASE_URL=http://localhost:11434/v1
export LLM_API_KEY=ollama
export LLM_MODEL=qwen2.5:3b
EOF
source ~/.bashrc
```

The `pip install` downloads PyTorch, which is big: it can take **5+ minutes**
and may look frozen near the end. Let it finish. (No graphics card? Change
`qwen2.5:3b` to `qwen2.5:1.5b` in the last `export`.)

## 7. Run your first lab

```bash
python labs/08_trace.py
```

You should see a JSON trace print out. Then try one that uses the model:

```bash
python labs/01_first_call.py
```

You have a working lab machine. 🎉

**Next time:** open **Ubuntu**, then `cd ~/leapfrog && source .venv/bin/activate`.

## Tip: edit the labs in VS Code

Install [VS Code](https://code.visualstudio.com/) on Windows and its **WSL**
extension. Then, in Ubuntu, run `code ~/leapfrog` to open the labs in a full
editor. You can also see the files from Windows Explorer under
**Linux → Ubuntu → home**.

## If something goes wrong

- **`wsl --install` says access denied** — it needs admin rights. If you don't
  have them, use [path A](setup-windows.md): it needs none.
- **"No model reachable" in a lab** — the model stops when WSL shuts down. Run
  `cd ~/leapfrog/demos/invoice-workflow && ./run.sh` once to start it again.
- **The model runs on the CPU, but you have an NVIDIA card** — update the
  Windows NVIDIA driver from <https://www.nvidia.com/drivers>, then in
  PowerShell run `wsl --shutdown` and open Ubuntu again. `nvidia-smi` in Ubuntu
  should now list your card.
- **Downloads fail on a company network** — WSL may not see your company proxy.
  Ask IT for its address and run `export HTTPS_PROXY=http://your-proxy:port`
  before the command that failed.
