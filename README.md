# rbtris

[![ci](
  <https://github.com/eggplants/rbtris/actions/workflows/ci.yml/badge.svg>
)](
  <https://github.com/eggplants/rbtris/actions/workflows/ci.yml>
) [![release](
  <https://github.com/eggplants/rbtris/actions/workflows/release.yml/badge.svg>
)](
  <https://github.com/eggplants/rbtris/actions/workflows/release.yml>
) [![gem](
  <https://badge.fury.io/rb/rbtris.svg>
)](
  <https://badge.fury.io/rb/rbtris>
)

A Ruby port of [shtris](https://github.com/ContentsViewer/shtris), a falling-block puzzle game for the terminal.

## Install

### via mise

```sh
mise use -g github:eggplants/rbtris
# or:
MISE_EXPERIMENTAL=1 mise use -g spinel:eggplants/rbtris
```

### via RubyGems

```sh
gem install rbtris
```

### via Ruby

```sh
git clone https://github.com/eggplants/rbtris
ruby rbtris/main.rb
```

rbtris needs Ruby 3.3 or later (not for the compiled binary), and a Unix terminal: it uses `stty`, so it does not run on Windows.

## Usage

```sh
rbtris [options]
```

| Option                | Effect                                                         |
| --------------------- | -------------------------------------------------------------- |
| `-d`, `--debug`       | Append debug logs to `./.log`                                  |
| `-l`, `--level LEVEL` | Starting level, 1 to 15 (default 1)                            |
| `--rotation MODE`     | `super` (default) or `classic`                                 |
| `--lockdown RULE`     | `extended` (default), `infinite` or `classic`                  |
| `--seed SEED`         | Seed for the order of pieces, 1 to 4294967295                  |
| `--theme THEME`       | `standard` (default, 256 colors) or `system` (16 colors)       |
| `--no-color`          | Don't display colors                                           |
| `--no-beep`           | Disable beep                                                   |
| `--hide-help`         | Don't show the key help on start                               |
| `-h`, `--help`        | Show help                                                      |
| `-V`, `--version`     | Show version                                                   |

| Key                | Action           |
| ------------------ | ---------------- |
| `←` / `→`          | Move left, right |
| `z`                | Rotate left      |
| `x`, `↑`           | Rotate right     |
| `c`                | Hold             |
| `↓`                | Soft drop        |
| `Space`            | Hard drop        |
| `Tab`, `F1`        | Pause, resume    |
| `R`                | Refresh screen   |
| `C`                | Toggle color     |
| `B`                | Toggle beep      |
| `H`                | Toggle help      |
| `Q`, `Esc` `Esc`   | Quit             |
| `Ctrl-C`           | Abort            |

The numpad works too: `4` `6` move, `1` `5` `9` and `3` `7` rotate, `0` holds, `2` soft drops and `8` hard drops.

## Development

```sh
mise run ci   # syntax check, tests on MRI and Spinel, and a build-and-install check of the gem
```

### Release

1. Bump `VERSION` in `lib/rbtris/version.rb` and commit.
2. Push a tag that matches it: `git tag vX.Y.Z && git push origin vX.Y.Z`.

The [release workflow](.github/workflows/release.yml) checks the tag against the version, then builds the binaries,
publishes the gem to RubyGems.org and creates the GitHub release.

## License

[MIT](LICENSE)

rbtris is a port of [shtris](https://github.com/ContentsViewer/shtris) by [IOE](https://github.com/ContentsViewer).
shtris is based on [bash-tetris](https://github.com/dkorolev/bash-tetris).
