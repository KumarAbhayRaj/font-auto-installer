# Mac beta: test checklist

About 10 minutes. Tick each line, note anything odd.

## Install

1. Download `FontAutoInstaller-mac.zip` from the [Mac beta release](https://github.com/KumarAbhayRaj/font-auto-installer/releases/tag/v1.2.0-mac-beta) and unzip it.
2. Move `FontAutoInstaller.app` to **Applications**.
3. Open Terminal and run: `xattr -dr com.apple.quarantine /Applications/FontAutoInstaller.app`
4. Double-click the app.

- [ ] An **Aa** icon shows in the menu bar.
- [ ] A welcome card appears bottom-right, then fades after about 5 s.
- [ ] macOS shows a "Background item added" note (that's Start at login).

## The real test

5. Open any app you type in (Notes, Figma). Click into a text field.
6. In a browser, download a font ZIP you don't have. Try one from Google Fonts and one from Envato.

- [ ] macOS asks for access to **Downloads** the first time. Click Allow. (If the ZIP was already downloaded, download another.)
- [ ] Within about 5 s a card appears: "Installed N fonts", names drawn in their own typeface.
- [ ] **You can keep typing** in your app while the card is up. Click a name on the card: still typing in your app?
- [ ] Clicking a name copies it (paste somewhere to check).
- [ ] Hovering keeps the card open. Moving away lets it fade.
- [ ] The ZIP is in the **Trash**, not in Downloads.
- [ ] The font shows up in **Font Book** and in Figma / Illustrator / Pages (restart the app if needed).

## Menu bar

- [ ] **Recently installed fonts** lists the fonts, names in their own typeface. Click one copies it.
- [ ] **Pause watching**: icon greys out, a downloaded font is ignored. Resume works.
- [ ] **Open log** and **Open fonts folder** open.
- [ ] **Start at login** tick toggles.
- [ ] Double-click the app again: a card says it's already running.

## Edge cases (if you have time)

- [ ] A ZIP with a `.psd` or `.ai` inside: fonts install, ZIP **stays** in Downloads.
- [ ] Same ZIP twice: second time says "Fonts already installed".
- [ ] Fullscreen video or game: no card pops up, fonts still install.
- [ ] Dark mode: card looks right.

If something breaks, send a screenshot plus the log (menu bar > Open log).
