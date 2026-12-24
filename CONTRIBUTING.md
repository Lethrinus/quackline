# Contributing

Thank you for helping. For anything bigger than a fix, open an issue first, so we can agree on it
before you write it.

## Start

You need Xcode 16 or newer for the tests. The app itself also builds with only the Command Line
Tools (`xcode-select --install`), which is why the code does without `@State`.

```bash
swift test               # the tests; no GitHub account needed
scripts/build-app.sh     # build/Quackline.app
open build/Quackline.app
```

`build/Quackline.app/Contents/MacOS/Quackline --list` prints what the window would show.

## Where things are

| File | Holds |
| --- | --- |
| `Sources/Quackline/GitHub.swift` | Running `gh` and reading its answer |
| `Sources/Quackline/Watcher.swift` | What to ask, when, and what to keep |
| `Sources/Quackline/Snapshot.swift` | The queue: what runs, what waits and why, when it ends |
| `Sources/Quackline/Model.swift` | What the window shows, and the settings |
| `Sources/Quackline/Board.swift` | The window |
| `Sources/Quackline/Glide.swift` | How the window grows and shrinks |
| `Sources/Quackline/Spot.swift` | Which display the window is on, and where it was left |
| `Sources/Quackline/Drawing.swift` | The duck and the ducklings, dot by dot, and the icon |
| `Sources/Quackline/Flock.swift` | How they move |
| `Sources/Quackline/App.swift` | The menu bar item, the panel, the menu |
| `Sources/Quackline/Shot.swift` | Drawing the window to a file |
| `Tests/QuacklineTests/fake-gh.sh` | A pretend `gh` |
| `Formula/quackline.rb` | What `brew install` does |

## Change what it looks like

- `.build/debug/Quackline --poses poses.png` draws every pose of the birds.
- `scripts/sample.py` writes the made-up repositories of the README's pictures.
- `scripts/screenshots.sh` redraws those pictures.

## Before a pull request

- `swift test` passes.
- A change to what people see comes with a picture, in light and dark.
- Never put a private repository's name or a token into an issue, a test or a commit.

## Release

1. Raise `version` in `scripts/build-app.sh`, add the version to `CHANGELOG.md`, and push.
2. Run `scripts/build-app.sh`, then `gh release create vX.Y.Z build/Quackline.zip`.
3. Put the new address and the checksum of its source archive in `Formula/quackline.rb`, and push:

   ```bash
   curl -sL https://github.com/Lethrinus/quackline/archive/refs/tags/vX.Y.Z.tar.gz | shasum -a 256
   ```
