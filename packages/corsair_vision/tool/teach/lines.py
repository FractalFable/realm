"""The network that reads a line of a list. See README.md."""

import argparse
import io
import random

import jax
import jax.numpy as jnp
import numpy as np
import optax
from PIL import Image, ImageDraw, ImageFilter

from common import FONTS, conv, font, largest_of, light, new_layers, teach, write

# The same as in line_reader.dart. The network does not tell small letters from capitals.
LETTERS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-.×'&!/:#,()[]+\" "
HEIGHT, WIDTH = 24, 384
SHAPES = [
    (3, 3, 1, 16),
    (3, 3, 16, 32),
    (3, 3, 32, 48),
    (1, 1, 144, 64),
    (1, 5, 64, 96),
    (1, 5, 96, 96),
    (1, 1, 96, len(LETTERS) + 1),
]


class Words:
    """Makes up text that looks like the lines of a deck list."""

    def __init__(self, r):
        self.r = r

    def word(self):
        r = self.r
        if r.random() < 0.15:
            return "".join(r.choice(LETTERS[10:36]) for _ in range(r.randint(1, 8)))
        parts = (
            r.choice("bcdfghjklmnprstvwyz") + r.choice("aeiou") + (r.choice("nrslmt") if r.random() < 0.3 else "")
            for _ in range(r.randint(1, 4))
        )
        text = "".join(parts)
        return r.choices([text.capitalize(), text, text.upper()], [70, 15, 15])[0]

    def name(self):
        r = self.r
        if r.random() < 0.3:
            return ".".join(self.word() for _ in range(r.randint(2, 3)))
        text = " ".join(self.word() for _ in range(r.randint(1, 4)))
        if r.random() < 0.15:
            text = text.replace(" ", r.choice([" & ", "'s ", " - ", ": ", "! ", ", ", "/"]), 1)
        return text + (f" ({r.randint(1, 200):03d})" if r.random() < 0.1 else "")

    def number(self):
        r = self.r
        letters = "".join(r.choice(LETTERS[10:36]) for _ in range(r.choice([1, 2, 2, 2, 2, 3])))
        letters = r.choice(["EX", letters, letters])
        pack = letters if len(letters) == 1 and r.random() < 0.6 else f"{letters}{r.randint(0, 45):02d}"
        return f"{pack}-{r.randint(0, 140):03d}" + (r.choice(["-p1", "a", "-P"]) if r.random() < 0.06 else "")

    def copies(self):
        n = self.r.choice([1, 2, 3, 4, 4, 4, self.r.randint(0, 60)])
        kinds = ["{}", "{}x", "x{}", "{} x", "×{}", "{}×", "x {}", "{}X", "X{}", "({})", "#{}"]
        return self.r.choice(kinds).format(n)

    def line(self, short):
        r = self.r
        if r.random() < short:
            return self.copies() if r.random() < 0.5 else str(r.choice([1, 2, 3, 4, 1, 2, 3, 4, r.randint(0, 60)]))
        around = r.choice(["({})", "{}", "[{}]"])
        kinds = [
            (30, lambda: self.copies() + r.choice([" ", " ", ""]) + self.number()),
            (15, lambda: f"{self.copies()} {self.name()} {around.format(self.number())}"),
            (10, lambda: f"{self.number()} {self.name()}"),
            (10, lambda: f"{self.number()} {self.copies()}"),
            (5, self.number),
            (10, lambda: f"{self.copies()} {self.name()}"),
            (12, self.name),
            (3, self.copies),
            (5, lambda: "".join(r.choice(LETTERS) for _ in range(r.randint(3, 18))) or "1"),
        ]
        make = r.choices([kind for _, kind in kinds], [weight for weight, _ in kinds])[0]
        return " ".join(make().split())[:38].strip() or "1"


def ground(r, noise, size, color):
    """What is behind the text: one color, a gradient, or something like a photo."""
    width, height = size
    pixels = np.ones((height, width, 3)) * color
    kind = r.random()
    if kind < 0.17:
        pixels += np.linspace(-1, 1, width)[None, :, None] * r.randint(0, 30)
        pixels += np.linspace(-1, 1, height)[:, None, None] * r.randint(0, 30)
    elif kind < 0.35:
        photo = Image.fromarray(noise.randint(0, 255, (3, 6, 3), np.uint8)).resize(size, Image.BICUBIC)
        pixels += (np.asarray(photo, float) - 128) * r.uniform(0.05, 0.35)
    return Image.fromarray(np.clip(pixels, 0, 255).astype(np.uint8))


def drawn(r, noise, text):
    """[text] as the app cuts it out of a screenshot, or None if it does not fit."""
    size = r.randint(9, 44)
    face = font(r.choice(FONTS), size)
    left, top, right, bottom = face.getbbox(text)
    width, height = right - left, bottom - top
    back, front = ([r.randint(0, 255) for _ in range(3)] for _ in range(2))
    if width < 3 or height < 4 or abs(light(back) - light(front)) < 60:
        return None
    edge = 8
    image = ground(r, noise, (width + 2 * edge + 20, height + 2 * edge), np.array(back))
    draw = ImageDraw.Draw(image)
    style = {"font": face, "fill": tuple(front)}
    if r.random() < 0.08:
        style |= {"stroke_width": max(1, size // 14), "stroke_fill": tuple(int(c * 0.3) for c in back)}
    x, y = edge - left, edge - top
    if r.random() < 0.12:
        between = r.uniform(0.3, 2.5) * size / 20
        for letter in text:
            draw.text((x, y), letter, **style)
            x += face.getlength(letter) + between
        width = int(x) - edge
    else:
        draw.text((x, y), text, **style)

    # The app does not find the edges exactly.
    above, below = (r.uniform(0, 0.45) if r.random() < 0.15 else r.uniform(0.04, 0.25) for _ in range(2))
    box = (
        max(0, edge - r.uniform(0.05, 0.5) * height),
        max(0, edge - above * height),
        min(image.width, edge + width + r.uniform(0.05, 0.5) * height),
        min(image.height, edge + height + below * height),
    )
    if r.random() < 0.35:
        image = image.filter(ImageFilter.GaussianBlur(r.uniform(0.2, 0.045 * height + 0.3)))
    if r.random() < 0.5:
        file = io.BytesIO()
        image.save(file, "JPEG", quality=r.randint(30, 92))
        image = Image.open(file)
    columns = max(4, round((box[2] - box[0]) * HEIGHT / (box[3] - box[1]) * r.uniform(0.92, 1.08)))
    if columns > WIDTH:
        return None
    how = r.choice([Image.BILINEAR, Image.BOX, Image.BICUBIC]) if box[3] - box[1] > HEIGHT else Image.BILINEAR
    pixels = np.asarray(image.convert("L").resize((columns, HEIGHT), how, box=box), np.float32)
    if r.random() < 0.3:
        pixels = pixels + noise.randn(*pixels.shape) * r.uniform(0, 10)
    return np.clip(pixels, 0, 255).astype(np.uint8)


def draw(path, seed, count):
    r, noise = random.Random(seed), np.random.RandomState(seed)
    words = Words(r)
    pictures = np.zeros((count, HEIGHT, WIDTH), np.uint8)
    texts = np.zeros((count, 40), np.uint8)
    lengths, widths = np.zeros(count, np.int32), np.zeros(count, np.int32)
    done = 0
    while done < count:
        text = words.line(short=0.2)
        picture = drawn(r, noise, text)
        if picture is None:
            continue
        columns = picture.shape[1]
        pictures[done, :, :columns] = picture
        texts[done, : len(text)] = [LETTERS.index(letter.upper()) + 1 for letter in text]
        lengths[done], widths[done] = len(text), columns
        done += 1
    np.savez(path, pictures=pictures, texts=texts, lengths=lengths, widths=widths)


def even(pictures, widths):
    """The same contrast for each line, as in line_reader.dart."""
    inside = (jnp.arange(pictures.shape[2])[None, None] < widths[:, None, None]).astype(jnp.float32)
    x = pictures.astype(jnp.float32)
    count = inside.sum((1, 2)) * x.shape[1]
    mean = ((x * inside).sum((1, 2)) / count)[:, None, None]
    spread = jnp.sqrt((((x - mean) ** 2) * inside).sum((1, 2)) / count)[:, None, None] + 4
    return (x - mean) / spread * inside


def read(layers, x):
    x = x[..., None]
    for layer, columns in zip(layers[:3], (2, 1, 1), strict=True):
        x = largest_of(jax.nn.relu(conv(x, *layer)), 2, columns)
    x = x.transpose(0, 2, 1, 3).reshape(x.shape[0], 1, x.shape[2], -1)
    x = jax.nn.relu(conv(x, *layers[3]))
    x = jax.nn.relu(conv(x, *layers[4]))
    x = x + jax.nn.relu(conv(x, *layers[5]))
    return conv(x, *layers[6])[:, 0]


def loss(layers, pictures, texts, lengths, widths):
    said = read(layers, even(pictures, widths))
    outside = (jnp.arange(said.shape[1])[None] >= (widths[:, None] + 1) // 2).astype(jnp.float32)
    unused = (jnp.arange(texts.shape[1])[None] >= lengths[:, None]).astype(jnp.float32)
    return (optax.ctc_loss(said, outside, texts, unused) / jnp.maximum(lengths, 3)).mean()


def learn(target, paths, steps):
    files = [np.load(path) for path in paths]
    data = [np.concatenate([file[key] for file in files]) for key in ("pictures", "texts", "lengths", "widths")]
    held = [part[:2000] for part in data]
    data = [part[2000:] for part in data]
    r = np.random.RandomState(0)
    order = np.argsort(data[3] + r.rand(len(data[3])) * 30)

    def batches():
        while True:
            # Lines of about the same width, or most of the work would be for nothing.
            start = r.randint(0, len(order) // 48) * 48
            pictures, *rest = (part[order[start : start + 48]] for part in data)
            yield pictures[:, :, : int(np.ceil(rest[2].max() / 64) * 64)], *rest

    best = jax.jit(lambda layers, pictures, widths: read(layers, even(pictures, widths)).argmax(-1))

    def check(layers):
        right = 0
        for start in range(0, len(held[0]), 200):
            pictures, texts, lengths, widths = (part[start : start + 200] for part in held)
            for row, text, length, width in zip(best(layers, pictures, widths), texts, lengths, widths, strict=True):
                row = np.asarray(row)[: (width + 1) // 2]
                new = np.diff(row, prepend=0) != 0
                right += np.array_equal(row[new & (row > 0)], text[:length])
        return f"{right / len(held[0]):.1%} of the lines are right"

    write(target, "lineLayers", teach(new_layers(SHAPES, 0), loss, batches(), steps, 2.5e-3, check))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("job", choices=["draw", "teach"])
    parser.add_argument("target")
    parser.add_argument("drawings", nargs="*")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--count", type=int, default=40000)
    parser.add_argument("--steps", type=int, default=12000)
    options = parser.parse_args()
    if options.job == "draw":
        draw(options.target, options.seed, options.count)
    else:
        learn(options.target, options.drawings, options.steps)
