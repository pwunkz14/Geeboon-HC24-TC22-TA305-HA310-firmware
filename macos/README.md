# GBN Maker for macOS (Apple Silicon)

Native Swift port of `GBN_MAKER.exe`, reconstructed from the original .NET assembly's CIL.
It packs a Geeboon firmware (`.bin`/`.hex`/`.gbn`) into a `.gbn` update file, optionally replacing
the 320x240 background image and the five UI text colours (Work, Sleep, Shut, Info, Warn).

## Build

Requires Xcode Command Line Tools (`/usr/bin/swiftc`).

```bash
cd macos
./build.sh        # produces "GBN Maker.app" (arm64, ad-hoc signed)
```

## CLI

```bash
GBNM="GBN Maker.app/Contents/MacOS/gbnmaker"
"$GBNM" --info FW.bin [--dump-image bg.png]
"$GBNM" --bin FW.bin [--pic bg.png [--scale fill|fit|stretch|crop]] [--colors work,sleep,shut,info,warn] [-o OUT.gbn]
```

`--scale` controls images that are not 320x240 (GUI: drop-down next to the image field):
`fill` (default) covers the screen and centre-crops, `fit` letterboxes with black bars,
`stretch` ignores aspect ratio, `crop` is the original tool's behaviour (top-left, no scaling).
Transparent pixels are composited over black.

Colours are `RRGGBB` hex. Without `--colors` the firmware colours are left untouched.

## Validation

Inputs are checked before anything is written. A raw firmware must be at least `0x5A200` bytes
(enough for the style block and background) and at most 1 MiB. A `.gbn` input must have valid magic words,
terminator, a length that matches the file, and a CRC that matches the body, so truncated or corrupted
files are rejected with a specific message.

## Tests

```bash
./test.sh                                    # 48 self-checking tests, Command Line Tools only
GBN_TEST_FW=/path/FW.bin ./test.sh           # +1 check: round-trips a real firmware
```

## Format (recovered from the original)

- Header: 2048 bytes. Six little-endian u32: `0x20003F04`, `0x08023F04`, CRC, `10020`, firmware length, `0xFFFFFFFF`; remaining bytes random 0..254.
- CRC: poly `0x04C11DB7`, init `0xFFFFFFFF`, each byte fed as one 32-bit word, no reflection, no final xor. Computed over the firmware after edits.
- Colours: 5 x RGB565 little-endian at firmware offset `0x34900`.
- Background: 320x240 RGB565 big-endian at offset `0x34A00`.

## Status

Verified by static comparison with the original IL and against the official firmware files.
The original `.exe` was never executed, so byte-exact output parity is untested. Flash at your own risk.
Minor behavioural differences from the original are listed in the commit message.
