
# Dynamic Notch

A Dynamic Island-style music notch for Roblox. It shows the current song and **synced lyrics** at the top of your screen, and can put the lyrics on a **floating 3D sign** in the game that only you can see.

> Made by puro!

## How to install

You need **two things running**: the lyrics helper on your PC, and the script in Roblox.

### 1. Start the lyrics helper (Windows)

The helper reads what you are playing and finds the lyrics. **Do not just double-click `lyrics_helper.py`.** Run it from a terminal and leave that terminal open.

1. Install [Python 3](https://www.python.org/downloads/) (tick **Add Python to PATH** in the installer).
2. Open a **terminal** (Command Prompt or PowerShell) and install what it needs, once:

   ```
   pip install pillow winsdk
   ```

3. Download `lyrics_helper.py` from this repository, then in the terminal go to the folder it is in:

   ```
   cd path\to\the\folder
   ```

4. Start it:

   ```
   python lyrics_helper.py
   ```

   If `python` is not found, use `py lyrics_helper.py`.

5. **Keep that terminal window open** while you use the notch. Closing it stops the helper.

Play a song in Spotify, YouTube, or any player that shows up in the Windows media popup. To check it works, open <http://127.0.0.1:8765/> in your browser. You should see text with your song's title.

### 2. Run the script in Roblox

Join a game, open your executor and run:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/puromiau/notch-lirics-script/refs/heads/main/notch.lua"))()
```

You will see the **made by puro!** intro, and the notch appears when a song is playing.

Tip: put that line in your executor's `autoexec` folder to start it automatically.

## How to use

| Do this | To do this |
| --- | --- |
| Hover the notch | Expand it |
| Click the notch | Open the big lyrics view |
| Drag the notch | Move it (position is saved) |
| `[` and `]` | Make the lyrics earlier / later |
| `\` | Hide / show the notch |
| `L` | Turn the 3D lyrics on / off |
| `P` | Move the 3D sign in front of you |

You can also click the **3D** button on the expanded notch to turn the 3D lyrics on and off.

## Problems?

- **It says "Not connected"**: the helper is not running. Start it again with `python lyrics_helper.py` and keep the terminal open.
- **No lyrics**: that song has no synced lyrics available. The notch shows the song name instead.
- **Lyrics are early or late**: nudge them with `[` and `]`.
- **No album cover**: your executor needs to support `writefile` and `getcustomasset`.
- **Nothing happens at all**: press `F9` in Roblox and look for a red error.

Using executors goes against Roblox's Terms of Use. Use at your own risk.

<img width="575" height="162" alt="image" src="https://github.com/user-attachments/assets/b02e5536-270f-4345-9091-ce6eb88808bb" />
<img width="537" height="122" alt="image" src="https://github.com/user-attachments/assets/ceb42592-c549-44df-81cd-fa9801ed18af" />
<img width="662" height="217" alt="image" src="https://github.com/user-attachments/assets/e5207cf6-ba8f-43e0-af4a-dda03022091f" />
<img width="607" height="577" alt="image" src="https://github.com/user-attachments/assets/f60d92c3-2da1-406a-a066-bf79c18d8a62" />
