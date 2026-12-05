"""List literal UI font sizes below the 720p design minimum."""
from pathlib import Path
import re


PROJECT = Path(__file__).resolve().parents[1]
MINIMUM = 24
FONT_SIZE = re.compile(
    r'\b(?:default_)?font_size(?:\s*:\s*int)?\s*(?::=|=(?!=))\s*(\d+)\b'
    r'|\b(?:add_theme_font_size_override|set_font_size)\(\s*"[\w/]+"\s*,\s*(\d+)\b'
)
LABEL = re.compile(r'\b(?:UI|AppTheme)\.label\(')
TOKEN = re.compile(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|#[^\n]*|[(),\[\]{}]')
LITERAL_ARG = re.compile(r'\s*(\d+)\s*[,)]')


def label_size(source, start):
    depth = 0
    for match in TOKEN.finditer(source, start):
        token = match[0]
        if token in ("(", "[", "{"):
            depth += 1
        elif token in (")", "]", "}"):
            if depth == 0:
                return None
            depth -= 1
        elif token == "," and depth == 0:
            return LITERAL_ARG.match(source, match.end())
    return None


def configured_sizes(path):
    source = path.read_text(encoding="utf-8-sig")
    for match in FONT_SIZE.finditer(source):
        group = match.lastindex
        yield source.count("\n", 0, match.start(group)) + 1, int(match[group])
    if path.suffix == ".gd":
        for call in LABEL.finditer(source):
            size = label_size(source, call.end())
            if size:
                yield source.count("\n", 0, size.start(1)) + 1, int(size[1])


def main():
    paths = sorted([*(PROJECT / "src/app").rglob("*.gd"), *(PROJECT / "scenes").rglob("*.tscn")])
    count = 0
    for path in paths:
        for line, size in sorted(configured_sizes(path)):
            if size < MINIMUM:
                print(f"{path.relative_to(PROJECT).as_posix()}:{line}: {size}px")
                count += 1
    print(f"720p baseline: {count} literal settings below {MINIMUM}px.")


if __name__ == "__main__":
    main()
