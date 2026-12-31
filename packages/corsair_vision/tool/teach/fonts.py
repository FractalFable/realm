"""Gets open fonts to draw text with: python fonts.py <folder>"""

import concurrent.futures
import pathlib
import re
import sys
import urllib.request

FAMILIES = """
Roboto,Open Sans,Lato,Montserrat,Poppins,Noto Sans,Source Sans 3,Oswald,Raleway,Nunito,Ubuntu,Work Sans,Rubik,
Quicksand,Barlow,Barlow Condensed,Roboto Condensed,Fira Sans,Mulish,Kanit,Titillium Web,Inter,DM Sans,Karla,Arimo,
Tinos,Cousine,Roboto Mono,Source Code Pro,Inconsolata,Merriweather,Playfair Display,PT Sans,PT Serif,Bebas Neue,Anton,
Archivo,Archivo Black,Exo 2,Cabin,Teko,Fjalla One,Bangers,Russo One,Signika,Heebo,Asap,Bitter,Lora,Manrope,Outfit,
Figtree,Lexend,Overpass,Saira,Chakra Petch,Orbitron,Rajdhani,Luckiest Guy,Permanent Marker,Alfa Slab One,Righteous,
Comfortaa,Varela Round,Fredoka,Hind,Catamaran,Public Sans,IBM Plex Sans,IBM Plex Mono,Space Grotesk,Sora,Urbanist,
Plus Jakarta Sans,Be Vietnam Pro,Red Hat Display,Libre Franklin,Libre Baskerville,EB Garamond,Crimson Text,Cinzel,
Passion One,Black Ops One
""".replace("\n", "").split(",")


def get(folder, family, weight):
    query = f"{family.replace(' ', '+')}:{weight}"
    try:
        with urllib.request.urlopen(f"https://fonts.googleapis.com/css?family={query}", timeout=20) as answer:
            address = re.search(r"url\((\S+?)\)", answer.read().decode())[1]
        with urllib.request.urlopen(address, timeout=20) as answer:
            (folder / f"{family.replace(' ', '')}-{weight}.ttf").write_bytes(answer.read())
    except (OSError, TypeError) as error:
        print(f"{family} {weight}: {error}")


if __name__ == "__main__":
    target = pathlib.Path(sys.argv[1])
    target.mkdir(exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(12) as pool:
        for name in FAMILIES:
            for bold in (400, 700):
                pool.submit(get, target, name, bold)
