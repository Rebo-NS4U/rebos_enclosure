"""Update the static Orbit wallpaper from the live palette and star field."""

import json
import math
import os
from pathlib import Path
import sys
from tempfile import NamedTemporaryFile

from PIL import Image, ImageColor, ImageDraw, PngImagePlugin


def update(path, paper, well, ink, stars):
    with Image.open(path) as source:
        source.load()
        if source.mode != "P":
            raise ValueError("Expected an indexed Orbit PNG")
        if source.info.get("Orbit layers") == "paper,well,stars":
            well_index = 1
        else:
            colors = source.getcolors(maxcolors=2)
            if colors is None or len(colors) != 2:
                raise ValueError("Expected a two-color Orbit PNG for migration")
            paper_index = source.getpixel((0, 0))
            well_index = next(index for _, index in colors if index != paper_index)

        scale = source.width / 640
        layers = Image.new("P", source.size)
        draw = ImageDraw.Draw(layers)
        for x, y, size in stars:
            draw.rectangle((int(x * scale), int(y * scale),
                            int((x + size) * scale) - 1, int((y + size) * scale) - 1), fill=2)

        # The live well clears the star field inside its outer rim.
        rim = 55
        scaled_radius = rim / 13
        offset = 30 * math.exp(-scaled_radius ** 2 / (0.38 + scaled_radius))
        rim_y = 169 + offset
        draw.ellipse(tuple(round(v * scale) for v in
                           (320 - rim, rim_y - rim * .32, 320 + rim, rim_y + rim * .32)), fill=0)
        well_mask = source.point([255 if i == well_index else 0 for i in range(256)], mode="L")
        layers.paste(1, mask=well_mask)
        palette = [*paper, *well, *ink]
        if (source.info.get("Orbit layers") == "paper,well,stars"
                and source.getpalette()[:9] == palette and source.tobytes() == layers.tobytes()):
            return
        layers.putpalette(palette)

    metadata = PngImagePlugin.PngInfo()
    metadata.add_text("Orbit layers", "paper,well,stars")
    with NamedTemporaryFile(dir=path.parent, suffix=".png", delete=False) as temporary:
        pending = Path(temporary.name)
        try:
            layers.save(temporary, optimize=True, pnginfo=metadata)
            temporary.flush()
            pending.chmod(path.stat().st_mode & 0o777)
            os.replace(pending, path)
        finally:
            pending.unlink(missing_ok=True)


if __name__ == "__main__":
    try:
        colors = [ImageColor.getrgb(color) for color in sys.argv[2:5]]
        update(Path(sys.argv[1]), *colors, json.loads(sys.argv[5]))
    except (OSError, ValueError) as error:
        sys.exit(str(error))
