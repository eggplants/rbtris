# rbtris

[![ci](
  <https://github.com/eggplants/rbtris/actions/workflows/ci.yml/badge.svg>
)](
  <https://github.com/eggplants/rbtris/actions/workflows/ci.yml>
) [![release](
  <https://github.com/eggplants/rbtris/actions/workflows/release.yml/badge.svg>
)](
  <https://github.com/eggplants/rbtris/actions/workflows/release.yml>
)

A Ruby port of [shtris](https://github.com/ContentsViewer/shtris), a falling-block puzzle game for the terminal.

## Install

### via mise

```sh
mise use -g github:eggplants/rbtris
# or:
MISE_EXPERIMENTAL=1 mise use -g 'spinel:eggplants/rbtris[tag_prefix=v]@0.1.0'
```

### via Ruby

```sh
git clone https://github.com/eggplants/rbtris
ruby rbtris/main.rb
```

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

## License

[MIT](LICENSE)

rbtris is a port of [shtris](https://github.com/ContentsViewer/shtris) by [IOE](https://github.com/ContentsViewer).
shtris is based on [bash-tetris](https://github.com/dkorolev/bash-tetris).
