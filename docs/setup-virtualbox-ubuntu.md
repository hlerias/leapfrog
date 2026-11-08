# Path C: a clean Ubuntu lab VM on Windows

**~45–60 minutes · Beginner-friendly · Free · Needs admin rights to install VirtualBox**

Windows → VirtualBox → Ubuntu → the labs (+ your graphics card, through Windows)

Want an isolated Linux machine to run the labs without touching your Windows
setup? A VirtualBox VM gives you exactly that: a clean, disposable Ubuntu
machine you can break and rebuild freely. Most of the time is hands-off while
things download and install.

You don't need to be a Linux expert. Follow the steps in order, copy-paste the
commands, and you'll have a working lab machine at the end.

Not sure this is your path? See [choose your path](README.md). Installing
VirtualBox and turning on virtualization usually need admin rights; on a
locked company laptop, use [path A](setup-windows.md) instead.

**You need:** Windows 10 or 11, 8 GB of RAM (16 GB is comfortable), and about
**40 GB** of free disk space.

## 1. Turn on virtualization

Your CPU can run virtual machines, but the feature is sometimes switched off.

1. Open **Task Manager** (`Ctrl+Shift+Esc`).
2. Go to the **Performance** tab → **CPU**.
3. Look for **"Virtualization: Enabled"** near the bottom.

If it says **Disabled**, reboot into your BIOS/UEFI (usually by tapping `Del`,
`F2`, `F10`, or `F12` right after power-on) and enable **Intel VT-x**,
**AMD-V**, or **SVM** — the exact name depends on your CPU. Save and reboot.

## 2. Install VirtualBox

1. Download the **"Windows hosts"** package from
   <https://www.virtualbox.org/wiki/Downloads>.
2. Run the installer — the defaults are fine. Click through and accept the
   network prompt.

Prefer a video walkthrough? Ubuntu's official guide covers this end to end:
<https://ubuntu.com/tutorials/how-to-run-ubuntu-desktop-on-a-virtual-machine-using-virtualbox>

## 3. Download Ubuntu

Grab **Ubuntu 26.04 LTS** (long-term support — stable and supported for years):

- Desktop download page: <https://ubuntu.com/download/desktop>
- Direct ISO: <https://releases.ubuntu.com/26.04/ubuntu-26.04-desktop-amd64.iso>

The file is about **6.5 GB**, so start it early. (24.04 LTS also works fine if
you already have it.)

## 4. Create the VM

1. Open VirtualBox → click **New**.
2. Name it `Leapfrog` and select the Ubuntu ISO you downloaded.
3. Leave **"Skip Unattended Installation" unchecked**, then set a username and
   password, and tick **Guest Additions** (this enables copy-paste and a
   resizable screen).
4. Give it **8192 MB** of RAM (4096 minimum), **4** CPUs, and a **40 GB**
   dynamically allocated disk.
5. Click **Finish**, then **Start**.

The VM installs itself in about **10–20 minutes**. Grab a coffee.

## 5. Enable copy-paste

Once Ubuntu is up, in the VM window's menu bar:
**Devices → Shared Clipboard → Bidirectional**.

Now you can copy commands from this guide straight into the VM.

## 6. Update the system

Open a terminal in Ubuntu (`Ctrl+Alt+T`) and run:

```bash
sudo apt update && sudo apt upgrade -y
```

It'll ask for the password you set in step 4.

## 7. Install the toolchain

```bash
sudo apt install -y python3 python3-pip python3-venv git
```

## 8. Get the repo

```bash
git clone https://github.com/hlerias/leapfrog.git && cd leapfrog && python3 -m venv .venv && source .venv/bin/activate && pip install -r requirements.txt
```

## 9. Run a model locally — no key needed

Install [Ollama](https://ollama.com) and pull a small model:

```bash
curl -fsSL https://ollama.com/install.sh | sh
ollama pull qwen2.5:1.5b
```

Then point the labs at it (this saves it for every new terminal):

```bash
cat >> ~/.bashrc <<'EOF'
export LLM_BASE_URL=http://localhost:11434/v1
export LLM_API_KEY=ollama
export LLM_MODEL=qwen2.5:1.5b
EOF
source ~/.bashrc
```

*Why the small model?* Inside the VM, the model runs on the processor, and
`qwen2.5:1.5b` (about 1 GB) is the quickest choice there. Step 11 moves it onto
your graphics card.

## 10. Run a lab

```bash
python labs/08_trace.py
```

You should see a JSON trace print out. That's it — you have a working lab
machine. 🎉

## 11. Use your graphics card

*Optional, but much faster: a few seconds per answer instead of a minute. Only
worth it if your PC has a graphics card (Task Manager → Performance → GPU).*

A VirtualBox VM can't use your computer's graphics card, so the model in step 9
runs on the processor. The fix: run the model **on Windows**, where the
graphics card is, and let the VM send it its questions. The connection stays
inside your PC; nothing is opened to your network. No admin rights needed.

1. **In the VM**, run the invoice demo:
   ```bash
   cd ~/leapfrog/demos/invoice-workflow && ./run.sh
   ```
   It looks for a model on Windows. The first time there isn't one, so it shows
   a yellow box with one line to copy.
2. **On Windows**, open **PowerShell** (Start menu, type `PowerShell`), paste
   that line and press **Enter**:
   ```powershell
   irm https://raw.githubusercontent.com/hlerias/leapfrog/main/setup-windows.ps1 | iex
   ```
3. When it asks *where you run the labs*, type **1** (in my VirtualBox VM). It
   installs Ollama and the model on Windows and checks they run on your graphics
   card.
4. It then asks you to **shut down the VM** once, to change one VirtualBox
   setting (it lets the VM reach the model). In Ubuntu, click the top-right
   corner → **Power Off** (not "Save state"), then press **Enter** in
   PowerShell.
5. **Start the VM** again and run `./run.sh` from step 1. You should see:
   ```
   ✓ found a model server on the host computer: http://10.0.2.2:11434
   ✓ on the graphics card of the host computer (100% GPU) — fast
   ```

Now point every lab at it, instead of the model inside the VM:

```bash
sed -i 's#^export LLM_BASE_URL=.*#export LLM_BASE_URL=http://10.0.2.2:11434/v1#; s#^export LLM_MODEL=.*#export LLM_MODEL=qwen2.5:3b#' ~/.bashrc
source ~/.bashrc
```

Keep Ollama running on Windows (its llama icon sits in the system tray, next to
the clock) whenever you use the labs.

## Troubleshooting

- **Virtualization still shows Disabled** — you're likely in the wrong BIOS
  screen, or another hypervisor (Hyper-V) is holding the CPU feature. Search
  your PC model + "enable virtualization" for the exact key and menu.
- **`./run.sh` can't find the model on Windows** — check Ollama's llama icon is
  in the Windows system tray (next to the clock), and that the VM's network is
  **NAT** (VM **Settings → Network**). Then run the Windows setup once more.
- **The VM feels slow** — give it more RAM and CPUs in **Settings → System**,
  but stay inside the green range on the sliders; going into the red starves
  Windows.
- **Black screen after boot** — **Settings → Display**, raise the video memory
  and enable **3D acceleration**.
- **Copy-paste doesn't work** — make sure Guest Additions installed (step 4)
  and the shared clipboard is set to Bidirectional (step 5).
- **`pip install` or the model download fails** — those steps need internet
  access from inside the VM. Check the VM can reach the web (open Firefox in
  Ubuntu and load a page).
