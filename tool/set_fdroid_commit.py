#!/usr/bin/env python3
"""Pin the F-Droid recipe to the release commit that is being created.

Run by ship.yml after the version-bump commit: the commit hash is only known
once the commit exists, so the recipe is updated and the commit is amended.
"""

import re
import sys
from pathlib import Path

path = Path("fdroid/metadata/com.wetcorp.agysha.yml")
text = path.read_text()
text, count = re.subn(
    r"^(\s+commit:\s*)\S+$",
    rf"\g<1>{sys.argv[1]}",
    text,
    flags=re.MULTILINE,
)
if count != 1:
    raise SystemExit("fdroid: не найдено ровно одно поле commit:")
path.write_text(text)
