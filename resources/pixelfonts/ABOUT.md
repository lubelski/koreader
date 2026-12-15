# Pixel fonts (ONE-BIT TRIAL)

These four files are 1-bit pixel fonts from PxOS (https://github.com/lubelski/pxos),
copied unchanged from its `fonts/` folder, header comments included:

| Here | In PxOS | Used for |
|---|---|---|
| `classic/standard.txt` | `fonts/classic/standard.txt` | the 1-bit developer menu's row labels |
| `compact/standard.txt` | `fonts/compact/standard.txt` | its values |
| `compact/bold.txt` | `fonts/compact/bold.txt` | its title |
| `thin/bold.txt` | `fonts/thin/bold.txt` | a comparison with Classic for the labels |

They are the drawings of PxOS's author, who also keeps this fork, made by hand pixel by
pixel for a 1-bit panel. PxOS licenses them under its MIT License (the `LICENSE` file at
the root of the PxOS repository), and each file says so in its header. PxOS's
`docs/fonts.md` describes the file format, the metrics and how they were drawn.

They are here only for the 1-bit developer menu trial (`frontend/ui/onebit/`), read by
`frontend/ui/onebit/pixelfont.lua`. KOReader does not read PxOS at run time. To remove
the trial, delete this folder with the rest of it.
