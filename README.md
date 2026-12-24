<div align="center">

<img src="docs/icon.png" width="112" alt="">

# Quackline

**Your GitHub Actions queue, in a small window on your Mac.**

See what runs, what waits behind it, and about when it will all be done.<br>
A duck walks along the top. Every waiting job is a duckling in its line.

[Download](https://github.com/Lethrinus/quackline/releases/latest) ·
[How it works](docs/how-it-works.md) ·
[Contribute](CONTRIBUTING.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/quackline-dark.png">
  <img src="docs/quackline-light.png" width="348" alt="Quackline's window with four repositories. Each has a strip on which running jobs are blue and waiting ones grey, with a line for now and marks for 5 and 10 minutes from now. A duck walks along the window's upper edge with five ducklings behind it.">
</picture>

</div>

## What it does

- Puts every repository's jobs on one time line: how long they have run, and how long they usually take.
- Works out the queue of your self-hosted runners, one job after another on each, and says when it will be empty.
- Says why a job is stuck: its runner is offline, it needs an approval, or it waits for the run before it.
- Stays on top of your other windows, shrinks to one line, or lives only in the menu bar. The numbers move
  there when you close the window; while it is open the menu bar shows just the duck, to save room.
- Collects nothing: no account, no server, no analytics.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/small-dark.png">
  <img src="docs/small-light.png" width="160" alt="The small window: one line that says 5 running, 5 waiting, with the duck and two ducklings on top">
</picture>

Quackline is free, open source, and small: Swift, with no dependencies but GitHub's own `gh`.

## Install

You need macOS 14 or newer, on Apple silicon or Intel.

### With Homebrew

```bash
brew tap lethrinus/quackline https://github.com/Lethrinus/quackline && brew install lethrinus/quackline/quackline
```

Homebrew builds Quackline on your Mac, which takes about a minute, so macOS opens it without a
warning. It installs `gh` too. Then `quackline` opens it.

### By hand

1. Install [GitHub's command line tool](https://cli.github.com).
2. Download `Quackline.zip` from the [latest release](https://github.com/Lethrinus/quackline/releases/latest) and unzip it.
3. Move **Quackline** to your Applications folder and open it.
4. macOS stops it the first time, because the app is not notarized by Apple yet. Open
   **System Settings → Privacy & Security**, scroll to **Security**, and press **Open Anyway**.
   Apple describes this step [here](https://support.apple.com/en-us/102445).

If you would rather not do that, use Homebrew or [build it yourself](#build-it-yourself).

## Connect it to GitHub

Quackline asks GitHub through `gh`, so it can see what you can see, and never handles your token.
If you have not used `gh` before, sign in once:

```bash
gh auth login
```

At first Quackline watches the ten repositories that were pushed to last. To pick your own, press the
list button in the window. For a public repository that is not yours, type its `owner/name`.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/choose-dark.png">
  <img src="docs/choose-light.png" width="348" alt="The list of repositories, each with a checkbox, under a search field">
</picture>

## Read the window

| You see | It means |
| --- | --- |
| Blue | A running job. The dark part is done, the light part is what usually remains |
| Orange | It has run longer than it usually does |
| Grey | A waiting job, drawn where it will probably start |
| Dashed edge | A guess of four minutes: Quackline has not seen this job finish yet |
| Orange dashes | It will not start by itself; the reason stands next to the repository's name |

Click a repository to list its jobs. Click a job to open it on GitHub.

## Two displays

Drag the window to the other display, or right-click Quackline in the menu bar and choose **Move to the
Other Display**. It stays there, also after a restart. When you unplug that display the window waits on
the main one, and it goes back when you plug the display in again. A duck in the menu bar always walks
on the main display.

## The duck

It walks, hops and quacks while there is work, and mostly naps when there is none. Click it and see.

Double-click it, and the whole line flies up to walk along the menu bar. Double-click it there to call
it back. Only the duck itself takes your clicks; the ducklings and the space around them let every
click through to the menus. If the duck stands on something you need, click it once and it steps aside.
Over a full-screen app there is no menu bar, so a duck you send up there waits until you leave it.

The menu that opens when you right-click Quackline in the menu bar does the same, with **Duck on the
Window** and **Duck in the Menu Bar**. Choosing the ticked place again sends the duck away. With
**Reduce Motion** on in System Settings, it stands still, and the window changes at once.

## Questions

**It does not say that a runner is offline.** GitHub shows a repository's runners only to its
administrators. Everything else works without that.

**Does it use up my GitHub requests?** Hardly. GitHub does not count an answer that has not changed,
and Quackline stops at the last fifth of your hourly limit, to leave it to your other tools.

**The time is wrong.** It is an estimate, from the last three good runs of each job.

**GitHub Enterprise Server?** Not yet. [Say so](https://github.com/Lethrinus/quackline/issues) if you
need it.

## Build it yourself

```bash
git clone https://github.com/Lethrinus/quackline.git
cd quackline
scripts/build-app.sh
open build/Quackline.app
```

[CONTRIBUTING.md](CONTRIBUTING.md) says where things are and how to run the tests.

## License

[MIT](LICENSE). Quackline is not affiliated with GitHub.
