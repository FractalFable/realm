# How the two small networks learned to read

`line_layers.dart` reads a line of printed text, and `digit_layers.dart` finds the number of copies on a card. Both learned only from text that these scripts draw with open fonts. No picture of a card is in them, so they may be public.

```
pip install jax optax pillow numpy
python fonts.py fonts                      # get the fonts, once
python digits.py draw digits-1.npz --seed 1
python digits.py draw digits-2.npz --seed 2
python digits.py teach ../../lib/src/digit_layers.dart digits-*.npz
python lines.py draw lines-1.npz --seed 1  # the same with 2 to 6, for 240,000 lines
python lines.py teach ../../lib/src/line_layers.dart lines-*.npz
```

On 4 cores, the digits take about 20 minutes and the lines about an hour. Each `teach` prints how often the network is right about lines that it has never seen. If the shape of a network changes, change it in `lib/src` too.
