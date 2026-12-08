# Paithosh (Paithon's shell)

Simply a shell I built to tinker with.

![Paithosh screenshot](assets/screenshot.jpg)

## Installation

Run the installer with a single command:

```bash
curl -fsSL https://paithosh.vercel.app/install.sh | bash
```

## Supported System

- **Distros / Package Managers:**
  - **Arch Linux** (`pacman` / `yay`): Arch, CachyOS, EndeavourOS, Manjaro.
  - **Fedora** (`dnf`): Automatically enables the `lionheartp/Hyprland` COPR repository.
  - **Unsupported:** `apt`-based distros (Debian, Ubuntu, Pop!_OS, Linux Mint) and other package managers are not supported yet.
- **Wayland Compositors:** Hyprland (native), MangoWM, and Labwc.

## Why This Shell Exists

- This is a silly project made purely to mess around with new concepts. It is entirely vibecoded, quite absurd, and primarily intended for personal use.
- I previously had a stable KDE setup that required virtually zero maintenance and served my daily workflow reliably. Now, I want to try building something new that is as stable as I can make it.
- For Linux larpers, this might look like an ego-driven showcase. In reality, it is merely poking fun at the current state of the ricing community. My personal computing priorities shifted long ago; I am a Fedora user.
- For those obsessed with shaving off 2MB of RAM: this shell is not aimed at aggressive micro-optimization, because optimization does not mean stripping everything away. Someone out there will surely figure out how to run a WM on just 1MB, but is it really worth it? Everything is just an illusion—a fleeting sky above the everyday. Honestly, I can't even pinpoint exactly how much RAM my own shell uses (likely somewhere around ~150–300MB for the full Quickshell UI and Rust backend, or ~1.2–2GB for the entire OS on a fresh boot), and I don't really care—I just want it to be stable for my own use first.

## Whereof One Cannot Speak

There is another world beneath the sky—one whose name does not appear here.

In that unnamed world, the limits of language are the limits of the world; what lies beyond them cannot be spoken, only shown. Instead of tiling everything into rigid, predefined propositions, this shell also accommodates a quieter way of stacking windows—one that leaves space for silence, floating freely like thoughts that refuse to be boxed in. If you know its language-game, you will find its configuration waiting; if not, *thereof one must be silent*.

## Contributing & Issues

- **Pull Requests:** This is a personal DIY project. If a PR brings something I genuinely like and find useful, I'll merge it. Otherwise, it will be closed without comment.
- **Issues:** Maintained strictly by personal whim and intuition, not community demand. That said, legitimate bug reports are welcome and will be fixed.

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.
