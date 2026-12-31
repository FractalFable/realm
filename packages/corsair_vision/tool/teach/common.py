"""What both networks need: fonts, colors, the training, and the file for the app."""

import base64
import functools
import glob
import pathlib
import time

import jax
import jax.numpy as jnp
import numpy as np
import optax
from PIL import ImageFont

FONTS = sorted(glob.glob("fonts/*.ttf"))


@functools.lru_cache(4000)
def font(path, size):
    return ImageFont.truetype(path, size)


def light(color):
    return 0.299 * color[0] + 0.587 * color[1] + 0.114 * color[2]


def conv(x, weights, bias, padding="SAME"):
    kinds = ("NHWC", "HWIO", "NHWC")
    return jax.lax.conv_general_dilated(x, weights, (1, 1), padding, dimension_numbers=kinds) + bias


def largest_of(x, rows, columns):
    size = (1, rows, columns, 1)
    return jax.lax.reduce_window(x, -jnp.inf, jax.lax.max, size, size, "VALID")


def new_layers(shapes, seed):
    """Weights and bias for each (rows, columns, in, out). The last one starts smaller."""
    layers = []
    for index, key in enumerate(jax.random.split(jax.random.PRNGKey(seed), len(shapes))):
        rows, columns, before, after = shapes[index]
        scale = (0.3 if index == len(shapes) - 1 else 1) * np.sqrt(2 / (rows * columns * before))
        layers.append((jax.random.normal(key, shapes[index]) * scale, jnp.zeros(after)))
    return layers


def teach(layers, loss, batches, steps, rate, check):
    """Improves [layers] with the next of [batches] in each step, and prints what [check] says about them."""
    schedule = optax.cosine_onecycle_schedule(steps, rate, 0.1)
    optimizer = optax.chain(optax.clip_by_global_norm(1.0), optax.adamw(schedule, weight_decay=1e-3))
    state = optimizer.init(layers)

    @jax.jit
    def step(layers, state, batch):
        value, slope = jax.value_and_grad(loss)(layers, *batch)
        change, state = optimizer.update(slope, state, layers)
        return optax.apply_updates(layers, change), state, value

    start = time.time()
    for index in range(1, steps + 1):
        layers, state, value = step(layers, state, next(batches))
        if index % 1000 == 0 or index == steps:
            print(f"{index}/{steps} {time.time() - start:.0f} s, loss {value:.3f}, {check(layers)}", flush=True)
    return layers


def write(path, name, layers):
    """Writes [layers] as Dart, with one byte for each weight."""
    data = b""
    for weights, bias in layers:
        weights = np.asarray(weights, np.float32).reshape(-1, weights.shape[-1])
        scale = np.abs(weights).max(0) / 127 + 1e-9
        data += np.asarray(bias, "<f4").tobytes() + scale.astype("<f4").tobytes()
        data += np.round(weights / scale).astype(np.int8).tobytes()
    text = base64.b64encode(data).decode()
    pathlib.Path(path).write_text(
        f"/// Written by `tool/teach`. Don't edit.\nconst String {name} =\n    '{text}';\n", encoding="utf-8"
    )
