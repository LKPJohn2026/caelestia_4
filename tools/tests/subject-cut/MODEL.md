# Trying the real model

`run.py` never runs the model: it isn't in this repo, and CI has neither it nor OpenCV. After a change to `run_model`,
`save_mask`, the gate or OpenCV's version in `sdata/uv/requirements.txt`, try it by hand, best in a virtual machine:

```bash
cd dots/.config/quickshell/ii/scripts/caelestia4
./subject-cut.py --get-model                # 4.6 MB from GitHub, once
./subject-cut-venv.sh ~/Pictures/some/*.jpg # needs ILLOGICAL_IMPULSE_VIRTUAL_ENV, as in the session
python3 -m json.tool --no-indent ~/.cache/caelestia4/subject/index.json | grep -o '"stats.*'
```

The masks are the PNG files beside `index.json`: white, the subject in their alpha.

What to expect, as measured with OpenCV 4.12.0 on 45 wallpapers (photos, drawn figures, landscapes, patterns):

- the net has seven outputs; the first (`1959`) is the one made of all of them, 320 x 320, already between 0 and 1;
- 0.14 s a picture on 4 threads without decoding it, some 550 MB of memory at the peak;
- cars, planets, statues, ruins, logos and strong silhouettes come out clean. In busy drawn pictures often only a
  figure's head is found;
- the gate takes about a third of them (14 of the 45), one of those wrongly: a figure cut at the neck, with 19 % unsure
  pixels. "Leave this wallpaper out" in Nexus is for such a one. At 30 % unsure instead of 22 % figures cut in half
  came through as well.
