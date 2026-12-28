# <img src="images/icon.png" alt="" width="48" align="center"> TelegraphRainbow

TelegraphRainbow is a WildStar addon that changes the color of enemy telegraphs while they are on the ground.

![The settings window on the Two colors tab, with its two color pickers](images/two-colors.png)

## Styles

Creature attacks, player attacks, and enemy heals and buffs each have their own style, colors and on/off switch. For
example, creature attacks can use Rainbow while heals fade between green and white. A type you switch off goes back to
its normal color.

- Rainbow goes through every hue.
- Two colors fades between two colors you pick.
- Random fades to a new random color each cycle.

| Rainbow | Random |
|---------|--------|
| ![The Rainbow tab](images/rainbow.png) | ![The Random tab](images/random.png) |

## Settings

Type `/telr` to open the settings window. Click a type in the list on the left to edit its style. The switch beside it
turns that type on or off.

- One color cycle takes 0.5 to 10 seconds. The default is 2. All three types share it.
- Vividness sets how strong the Rainbow and Random colors are. At 0% they are white.
- Fill and outline opacity apply to creature and player attacks. The game has one setting for both.
- The settings window previews all three types while you edit.
- The "Use for all types" button copies one type's style and colors to the other two.

## Your own colors

Your telegraphs and your allies' telegraphs keep their normal colors. The addon uses the game's Custom 2 color set while
it runs. It restores your settings when you turn it off or when the UI closes. If you pick another color set in the
game's options while the addon runs, the addon turns itself off and keeps your choice.

## Commands

| Command | What it does |
|---------|--------------|
| `/telr` | Opens or closes the settings |
| `/telr on` | Turns the addon on |
| `/telr off` | Turns the addon off |
| `/telr speed <seconds>` | Sets the cycle time |

`/telerainbow` does the same as `/telr`.

## Install

1. Download this repository with **Code > Download ZIP** and unpack it.
2. Rename the unpacked folder from `TelegraphRainbow-main` to `TelegraphRainbow`. `toc.xml` must be directly inside it.
3. Put the folder in `%APPDATA%\NCSOFT\WildStar\Addons`. Create the `Addons` folder if it is not there.
4. Start the game, or type `/reloadui` if it is already running.

You can also install it with git from the Command Prompt:

```bat
git clone https://github.com/TheResinger/TelegraphRainbow.git "%APPDATA%\NCSOFT\WildStar\Addons\TelegraphRainbow"
```

## License

TelegraphRainbow is under the [MIT License](LICENSE).
