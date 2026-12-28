# <img src="images/icon.png" alt="" width="48" align="center"> TelegraphRainbow

A WildStar addon that makes enemy telegraphs keep changing color.

Creature attacks, player attacks, and enemy heals and buffs each have their own style, colors and on/off switch. So
creature attacks can run through the rainbow while heals fade between two colors you pick. Your own telegraphs and your
allies' keep their normal colors.

![The settings window on the Two colors tab, with its two color pickers](images/two-colors.png)

## Install

1. Download this repository (**Code > Download ZIP**) and unpack it.
2. Rename the unpacked folder from `TelegraphRainbow-main` to `TelegraphRainbow`. `toc.xml` must be directly inside it, not in another folder.
3. Move it to `%APPDATA%\NCSOFT\WildStar\Addons`. Create the `Addons` folder if it isn't there.
4. Start the game, or type `/reloadui` if it is already running.

Or with git (Command Prompt):

```bat
git clone https://github.com/TheResinger/TelegraphRainbow.git "%APPDATA%\NCSOFT\WildStar\Addons\TelegraphRainbow"
```

## Use

Type `/telr` or `/telerainbow` to open the settings.

- **List on the left:** click a type of telegraph to edit its style. Its switch turns that type on or off.
- **Tabs:** the style of that type.
  - *Rainbow* goes through all the colors.
  - *Two colors* fades between two colors of your choice.
  - *Random* moves from one random color to the next.
- **Cycle time:** how long one round of colors takes, for all types.
- **Opacity:** the fill and outline of creature and player attacks. The game has one setting for both.
- **Color:** the vividness, or the two colors. *Use for all types* copies the style and colors to the other types.

| Rainbow | Random |
|---------|--------|
| ![The Rainbow tab](images/rainbow.png) | ![The Random tab](images/random.png) |

### Commands

| Command | What it does |
|---------|--------------|
| `/telr` | Opens or closes the settings |
| `/telr on` or `/telr off` | Turns the addon on or off |
| `/telr speed <seconds>` | Sets the cycle time, from 0.5 to 10 |

`/telerainbow` is the same command with its full name, so `/telerainbow on` and the rest work too.

## Your own telegraph colors

The addon works by selecting the game's *Custom 2* color set and changing its enemy colors. It puts your colors and your
selected set back when you turn it off and when the UI closes. If you pick another color set in the game's options while
it runs, the addon turns itself off and keeps your choice.

## License

[MIT](LICENSE)
