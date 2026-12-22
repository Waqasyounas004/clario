"""Countries supported by GNews top-headlines, with full names and common aliases.
Lets the app send either a code ("pk") or a name ("Pakistan")."""

COUNTRIES = {
    "au": "Australia", "br": "Brazil", "ca": "Canada", "cn": "China", "eg": "Egypt",
    "fr": "France", "de": "Germany", "gr": "Greece", "hk": "Hong Kong", "in": "India",
    "ie": "Ireland", "il": "Israel", "it": "Italy", "jp": "Japan", "nl": "Netherlands",
    "no": "Norway", "pk": "Pakistan", "pe": "Peru", "ph": "Philippines", "pt": "Portugal",
    "ro": "Romania", "ru": "Russia", "sg": "Singapore", "es": "Spain", "se": "Sweden",
    "ch": "Switzerland", "tw": "Taiwan", "ua": "Ukraine", "gb": "United Kingdom",
    "us": "United States",
}

_ALIASES = {
    "uk": "gb", "england": "gb", "britain": "gb", "great britain": "gb",
    "usa": "us", "america": "us", "united states of america": "us",
    "russian federation": "ru", "holland": "nl",
}
_BY_NAME = {name.lower(): code for code, name in COUNTRIES.items()}


def normalize_country(value):
    """Return a supported 2-letter code, or raise ValueError with a helpful message."""
    if value is None or not value.strip():
        return None
    v = " ".join(value.strip().lower().split())
    code = v if v in COUNTRIES else _ALIASES.get(v) or _BY_NAME.get(v)
    if not code:
        supported = ", ".join(f"{c} ({n})" for c, n in COUNTRIES.items())
        raise ValueError(f"Unsupported country '{value}'. Use a code or name from: {supported}")
    return code
