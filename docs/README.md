# Set up your lab: choose your path

The labs are small Python programs, and several of them talk to a language
model. You can run that model **on your own computer, for free** — no API key,
no account, nothing leaves your machine. There are three ways to set this up on
Windows. Pick the one that fits your PC; you can always switch later.

| | **A. Windows only** | **B. WSL** | **C. VirtualBox VM** |
|---|---|---|---|
| **Best for** | Locked company laptops | Your own PC — *recommended* | A separate, disposable lab machine |
| **Admin rights needed?** | **No** | Yes, once | Yes (to install VirtualBox) |
| **Time** | ~15–25 min | ~30 min | ~45–60 min |
| **What runs** | The invoice demo | Every lab and demo | Every lab and demo |
| **Uses your graphics card?** | Yes | Yes | Yes, through Windows (one extra step) |
| **Guide** | [setup-windows.md](setup-windows.md) | [setup-wsl.md](setup-wsl.md) | [setup-virtualbox-ubuntu.md](setup-virtualbox-ubuntu.md) |

On a Mac or Linux PC? You need none of this — see
[Mac and Linux](#mac-and-linux) below.

## Which one is for me?

Answer two questions:

1. **Can you install programs on this PC?** Try it: if Windows ever asked you
   for an administrator password you don't have, the answer is *no*.
   - **No** → **A. Windows only.** It installs everything for your user, so it
     works even on a locked-down company laptop.
   - **Yes** → go to question 2.
2. **Do you already have the book's VirtualBox VM?**
   - **Yes** → keep using it: **C.** Its last step lets the VM use your
     graphics card.
   - **No** → **B. WSL.** It's built into Windows, lighter than a VM, and runs
     everything.

## Why there are three paths

**Labs are written for Linux.** Linux is where most AI software is built and
deployed, so that's what the labs assume. WSL (B) and a VM (C) both give you a
real Linux next to Windows. Path A skips Linux altogether — which is why it
covers fewer labs today, but also why it needs no admin rights.

**The model is fastest on your graphics card.** A graphics card (GPU) does the
model's math many times faster than the processor (CPU): a few seconds per
invoice instead of minutes. Every path uses it when you have one:

- **A** runs the model directly on Windows, which sees the card.
- **B**, WSL, sees your NVIDIA card through the normal Windows driver.
- **C** is the exception: a VirtualBox VM *can't* use the graphics card. So the
  model runs on Windows (exactly as in A) and the VM sends it its questions
  over a private connection inside your PC. Nothing is opened to your network.

No graphics card? Everything still works on the processor, just slower. The
setup picks a smaller model for you so it stays usable.

**What runs the model:** [Ollama](https://ollama.com), a free program that
downloads open models and runs them on your machine. The labs use **Qwen 2.5**
— `qwen2.5:3b` (about 2 GB) with a graphics card, `qwen2.5:1.5b` (about 1 GB)
without one.

## Mac and Linux

Open a terminal and run:

```bash
git clone https://github.com/hlerias/leapfrog.git
cd leapfrog/demos/invoice-workflow
./setup.sh
```

It installs what's missing (Python, Ollama, the model), uses your GPU if you
have one, and runs the invoice demo. Then follow the [quick start](../README.md#quick-start)
for the labs.
