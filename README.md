# ROMredo

Insert your own Nintendo dump, then pick one of two things.

**Patch it.** Listed patches that fit your game (including
[1ScreenHGSS](https://github.com/yabi4/1ScreenHGSS)), search across GitHub and
Romhack Plaza, or your own patch file or link. Formats: xdelta, BPS, IPS, UPS, PPF, APS.
The patched copy is in Files > On My iPhone > ROMredo > Patched. Your original is never changed.

**Recompile.** Browse native ports for your console. The ones marked BUILD IPA are
built on GitHub's Mac by `.github/workflows/recomp.yml` and come back to the app,
ready to share to FlareStore. Others link to the project or its released IPA.

## Install
Download `ROMredo.ipa` from the latest release and sign it with FlareStore.

## Building recomps
In the app's Settings, add a fine-grained GitHub token limited to this repository with
**Actions: read and write**. This repository is public, so anyone signed in to GitHub
can download a finished build's artifact during the day it is kept.

## Limits
- Recomps exist only for some games; most DS games have none with an iPhone build.
- xdelta patches using DJW/FGK compression are not supported.
- Use dumps of games you own. No ROMs or game assets are in this repository.

## Credits
[1ScreenHGSS](https://github.com/yabi4/1ScreenHGSS) (MIT), [ndspy](https://github.com/RoadrunnerWMC/ndspy) (GPL-3.0),
[crcmod](https://crcmod.sourceforge.net/) (MIT), [PadMint](https://github.com/chrissotraidis/padmint) (MIT),
[Recomp catalog](https://github.com/andrewnakas/recompsoftware),
[Python-Apple-support](https://github.com/beeware/Python-Apple-support).
