"""Shared text sanitizer - the same rules as the Flutter app (lib/core/utils/input_sanitizer.dart)
and the Edge Functions (supabase/functions/_shared/http.ts):

1. remove invisible characters: zero-width chars, soft hyphen, word joiner, BOM, bidi controls
2. control characters (tabs, new lines, NUL ...) become spaces
3. collapse repeated whitespace and trim
"""
import re

# Code points are listed as numbers so this file stays plain ASCII.
_INVISIBLE_RANGES = [
    (0x00AD, 0x00AD),  # soft hyphen
    (0x180E, 0x180E),  # Mongolian vowel separator
    (0x200B, 0x200F),  # zero-width space/non-joiner/joiner, LRM, RLM
    (0x202A, 0x202E),  # bidi embeddings / overrides
    (0x2060, 0x2064),  # word joiner, invisible operators
    (0x2066, 0x2069),  # bidi isolates
    (0xFEFF, 0xFEFF),  # BOM / zero-width no-break space
]
_CONTROL_RANGES = [(0x0000, 0x001F), (0x007F, 0x009F)]


def _char_class(ranges):
    return "[" + "".join(
        re.escape(chr(a)) if a == b else f"{re.escape(chr(a))}-{re.escape(chr(b))}" for a, b in ranges
    ) + "]"


_INVISIBLE = re.compile(_char_class(_INVISIBLE_RANGES))
_CONTROL = re.compile(_char_class(_CONTROL_RANGES))
_SPACES = re.compile(r"\s+")
_LETTER = re.compile(r"[^\W\d_]")        # a letter in any language
_LETTER_OR_DIGIT = re.compile(r"[^\W_]")  # a letter or digit in any language


def clean_text(value):
    """Sanitize user text. None stays None."""
    if value is None:
        return None
    value = _INVISIBLE.sub("", value)
    value = _CONTROL.sub(" ", value)
    return _SPACES.sub(" ", value).strip()


def letter_count(text):
    return len(_LETTER.findall(text))


def has_letter_or_digit(text):
    return bool(_LETTER_OR_DIGIT.search(text))
