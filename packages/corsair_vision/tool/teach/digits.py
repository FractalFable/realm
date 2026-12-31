"""The network that finds the number of copies on a card. See README.md."""

import argparse
import io
import random

import jax
import jax.numpy as jnp
import numpy as np
import optax
from PIL import Image, ImageDraw, ImageFilter

from common import FONTS, conv, font, largest_of, light, new_layers, teach, write

# The network sees 32 pixels in each direction. The contrast needs 12 more around them.
SEEN, AROUND = 32, 12
SIDE = SEEN + 2 * AROUND
# No digit, or one from 0 to 9.
SHAPES = [(3, 3, 1, 12), (3, 3, 12, 24), (3, 3, 24, 32), (6, 6, 32, 32), (1, 1, 32, 11)]


def color(r):
    return tuple(r.randint(0, 255) for _ in range(3))


def ground(r, noise):
    """Something like a part of a card, without any."""
    if r.random() < 0.3:
        return Image.new("RGB", (SIDE, SIDE), color(r))
    cells = r.choice([2, 3, 5, 9, 16])
    how = r.choice([Image.NEAREST, Image.BILINEAR, Image.BICUBIC])
    image = Image.fromarray(noise.randint(0, 255, (cells, cells, 3), np.uint8)).resize((SIDE, SIDE), how)
    if r.random() < 0.5:
        image = Image.blend(image, Image.new("RGB", (SIDE, SIDE), color(r)), r.uniform(0.2, 0.9))
    draw = ImageDraw.Draw(image)
    for _ in range(r.randint(0, 7)):
        x, y = (sorted(r.randint(-10, SIDE + 10) for _ in range(2)) for _ in range(2))
        box = (x[0], y[0], x[1] + 1, y[1] + 1)
        kind = r.choices(["line", "ellipse", "arc", "box", "text"], [40, 20, 15, 10, 15])[0]
        if kind == "line":
            ends = box if r.random() < 0.5 else (box[0], box[3], box[2], box[1])
            draw.line(ends, fill=color(r), width=r.randint(1, 6))
        elif kind == "ellipse":
            draw.ellipse(box, fill=color(r) if r.random() < 0.5 else None, outline=color(r))
        elif kind == "arc":
            draw.arc(box, r.randint(0, 360), r.randint(0, 360), fill=color(r), width=r.randint(1, 4))
        elif kind == "box":
            draw.rectangle(box, fill=color(r))
        else:
            text = "".join(r.choice("abcdefghijklmnopqrstuvwxyzABCDEFGHKLMNPRSTUWXYZ") for _ in range(r.randint(1, 9)))
            draw.text(box[:2], text, font=font(r.choice(FONTS), r.choice([6, 8, 10, 14, 20, 30])), fill=color(r))
    return image


def put(r, image, text, height, x, y, may_have_x=True):
    """Draws [text] on a sign or with an outline."""
    path = r.choice(FONTS)
    _, top, _, bottom = font(path, 20).getbbox("4")
    face = font(path, max(6, round(20 * height / (bottom - top))))
    left, top, right, bottom = face.getbbox(text)
    draw = ImageDraw.Draw(image)
    kind = r.random()
    if kind < 0.35:
        front, back = (255, 255, 255), tuple(r.randint(0, 60) for _ in range(3))
    elif kind < 0.45:
        front, back = (0, 0, 0), tuple(r.randint(200, 255) for _ in range(3))
    else:
        front, back = color(r), color(r)
        while abs(light(front) - light(back)) < 85:
            front, back = color(r), color(r)
    style = {"font": face, "fill": front}
    if r.random() < 0.75:
        high = height * r.uniform(0.65, 1.5)
        wide = high * r.choice([1, 1, r.uniform(0.8, 1.8)])
        dx, dy = (r.uniform(-0.2, 0.2) * height for _ in range(2))
        box = (x - wide + dx, y - high + dy, x + wide + dx, y + high + dy)
        outline = color(r) if r.random() < 0.5 else None
        shape = r.choices([draw.ellipse, draw.rectangle, draw.rounded_rectangle], [55, 25, 20])[0]
        shape(box, **({"radius": height * 0.3} if shape == draw.rounded_rectangle else {}), fill=back, outline=outline)
    else:
        style |= {"stroke_width": max(1, round(height / r.choice([7, 10, 14]))), "stroke_fill": back}
    at = (x - (right - left) / 2 - left, y - (top + bottom) / 2)
    if may_have_x and r.random() < 0.45:
        before = r.choice("xxX×")
        draw.text((at[0] - face.getlength(before) * r.choice([1, 1, 1.3]), at[1]), before, **style)
    draw.text(at, text, **style)


def draw(path, seed, count):
    r, noise = random.Random(seed), np.random.RandomState(seed)
    pictures, digits = np.zeros((count, SIDE, SIDE), np.uint8), np.zeros(count, np.uint8)
    middle = SIDE / 2
    for index in range(count):
        image = ground(r, noise)
        height = r.uniform(11, 17)
        kind = r.random()
        if kind < 0.62:
            digit = r.choice("0123456789" if r.random() < 0.35 else "1234")
            put(r, image, digit, height, middle + r.uniform(-2.2, 2.2), middle + r.uniform(-2.2, 2.2))
            digits[index] = int(digit) + 1
        elif kind < 0.72:
            other = r.choice("xX×ABCDEFGHJKLMNPQRSTUVWYZacdehkmnprtuvwy+-?!/&")
            put(r, image, other, height, middle, middle, may_have_x=False)
        elif kind < 0.82:
            # A digit beside the middle, or one of another size, is found from elsewhere.
            x, y = (middle + r.choice([-1, 1]) * r.uniform(low, 14) for low in (6, 5))
            put(r, image, r.choice("0123456789"), height * r.choice([0.55, 1.7, 2.1, 1]), x, y)
        elif kind < 0.9:
            number = "".join(r.choice("0123456789") for _ in range(r.randint(2, 5)))
            put(r, image, number, height, middle + r.uniform(-9, 9), middle, may_have_x=False)
        quality = r.random()
        if quality < 0.5:
            image = image.filter(ImageFilter.GaussianBlur(r.uniform(0.2, 1.1)))
        elif quality > 0.75:
            small = int(SIDE * r.uniform(0.45, 0.9))
            image = image.resize((small, small), Image.BOX).resize((SIDE, SIDE), Image.BILINEAR)
        if r.random() < 0.5:
            file = io.BytesIO()
            image.save(file, "JPEG", quality=r.randint(35, 92))
            image = Image.open(file)
        pictures[index] = np.asarray(image.convert("L"))
    np.savez(path, pictures=pictures, digits=digits)


def contrast(pictures):
    """Each pixel against what is around it, as in copies_reader.dart."""
    x = pictures.astype(np.float32)
    low = np.maximum(np.arange(SIDE) - AROUND, 0)
    high = np.minimum(np.arange(SIDE) + AROUND + 1, SIDE)
    count = (high - low)[:, None] * (high - low)[None]

    def mean(values):
        sums = np.zeros((len(values), SIDE + 1, SIDE + 1))
        sums[:, 1:, 1:] = values.cumsum(1, dtype=np.float64).cumsum(2)
        rows = sums[:, high] - sums[:, low]
        return ((rows[:, :, high] - rows[:, :, low]) / count).astype(np.float32)

    around = mean(x)
    spread = np.sqrt(np.maximum(mean(x * x) - around * around, 0)) + 8
    return ((x - around) / spread)[:, AROUND:-AROUND, AROUND:-AROUND]


def read(layers, x):
    x = x[..., None]
    x = largest_of(jax.nn.relu(conv(x, *layers[0])), 2, 2)
    x = largest_of(jax.nn.relu(conv(x, *layers[1])), 2, 2)
    # Without the edge, where the app has more of the picture.
    x = jax.nn.relu(conv(x, *layers[2]))[:, 1:-1, 1:-1]
    x = jax.nn.relu(conv(x, *layers[3], "VALID"))
    return conv(x, *layers[4])[:, 0, 0]


def loss(layers, pictures, digits):
    return optax.softmax_cross_entropy_with_integer_labels(read(layers, pictures), digits).mean()


def learn(target, paths, steps):
    files = [np.load(path) for path in paths]
    pictures = np.concatenate([contrast(file["pictures"]) for file in files])
    digits = np.concatenate([file["digits"] for file in files]).astype(np.int32)
    held = 3000
    r = np.random.RandomState(0)

    def batches():
        while True:
            some = r.randint(held, len(digits), 128)
            yield pictures[some], digits[some]

    best = jax.jit(lambda layers, x: read(layers, x).argmax(-1))

    def check(layers):
        return f"{(np.asarray(best(layers, pictures[:held])) == digits[:held]).mean():.1%} are right"

    write(target, "digitLayers", teach(new_layers(SHAPES, 1), loss, batches(), steps, 4e-3, check))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("job", choices=["draw", "teach"])
    parser.add_argument("target")
    parser.add_argument("drawings", nargs="*")
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--count", type=int, default=60000)
    parser.add_argument("--steps", type=int, default=9000)
    options = parser.parse_args()
    if options.job == "draw":
        draw(options.target, options.seed, options.count)
    else:
        learn(options.target, options.drawings, options.steps)
