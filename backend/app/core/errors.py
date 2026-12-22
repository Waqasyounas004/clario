"""Error responses: every error is {"detail": "<human message>"}.

- 422 (pydantic): the FIRST problem as one plain sentence, never the raw pydantic list
- HTTPException: our own detail text; Starlette's default phrases ("Not Found") become plain sentences
- anything else: 500 with a generic text; the real error goes to the server log only

Success responses are not touched.
"""
import logging
from http import HTTPStatus

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException as StarletteHTTPException

log = logging.getLogger("clario.errors")

GENERIC_ERROR = "Something went wrong. Please try again."
GENERIC_INVALID = "Some details are not valid. Please check them and try again."

# Texts for Starlette's default details ("Not Found", "Method Not Allowed" ...)
STATUS_TEXTS = {
    400: GENERIC_INVALID,
    401: "Your session has expired. Please log in again.",
    403: "You don't have permission to do that.",
    404: "This page doesn't exist.",
    405: "This action isn't allowed here.",
    413: "This is too long to send. Please shorten it and try again.",
    429: "Too many requests right now. Please wait a moment and try again.",
    502: "This service isn't available right now. Please try again in a few minutes.",
    503: "This service isn't available right now. Please try again in a few minutes.",
    504: "This is taking longer than usual. Please try again.",
}

# Field keys -> words the user knows
FIELD_LABELS = {
    "text": "Text", "q": "Search text", "title": "Title", "description": "Description",
    "content": "Content", "url": "Link", "level": "Level", "category": "Category",
    "country": "Country", "max": "Number of articles", "provider": "Provider", "analyze": "Analyze",
}

JSON_UTF8 = "application/json; charset=utf-8"


def _sentence(text):
    text = " ".join(str(text).split())
    if not text:
        return GENERIC_INVALID
    text = text[0].upper() + text[1:]
    return text if text.endswith((".", "?")) else text + "."


def readable_validation_message(errors):
    """One plain sentence for the first pydantic error."""
    if not errors:
        return GENERIC_INVALID
    e = errors[0]
    loc = [str(x) for x in e.get("loc", ()) if x not in ("body", "query", "path", "header")]
    key = loc[-1] if loc else ""
    field = FIELD_LABELS.get(key, "This value")
    kind = e.get("type", "")
    ctx = e.get("ctx") or {}

    if kind == "value_error":  # our own validators: their text is written for people
        msg = str(ctx.get("error") or e.get("msg", ""))
        return _sentence(msg.removeprefix("Value error, "))
    if kind == "missing":
        return f"{field} is required."
    if kind == "string_too_short":
        return f"{field} must be at least {ctx.get('min_length')} characters."
    if kind == "string_too_long":
        return f"{field} must be at most {ctx.get('max_length')} characters."
    if kind == "string_type":
        return f"{field} must be text."
    if kind == "literal_error":
        return f"{field} must be one of: {ctx.get('expected')}."
    if kind in ("int_parsing", "int_type", "int_from_float"):
        return f"{field} must be a whole number."
    if kind == "less_than_equal":
        return f"{field} must be at most {ctx.get('le')}."
    if kind == "greater_than_equal":
        return f"{field} must be at least {ctx.get('ge')}."
    if kind in ("bool_parsing", "bool_type"):
        return f"{field} must be true or false."
    if kind in ("json_invalid", "model_attributes_type", "dict_type", "model_type"):
        return GENERIC_INVALID
    return f"{field} is not valid." if key else GENERIC_INVALID


def _json(status, detail, headers=None):
    return JSONResponse({"detail": detail}, status_code=status, headers=headers, media_type=JSON_UTF8)


async def validation_handler(request: Request, exc: RequestValidationError):
    return _json(422, readable_validation_message(exc.errors()))


async def http_handler(request: Request, exc: StarletteHTTPException):
    detail = exc.detail
    try:
        default_phrase = HTTPStatus(exc.status_code).phrase
    except ValueError:
        default_phrase = None
    if not isinstance(detail, str) or not detail.strip() or detail == default_phrase:
        detail = STATUS_TEXTS.get(exc.status_code, GENERIC_ERROR)
    return _json(exc.status_code, detail, getattr(exc, "headers", None))


async def unhandled_handler(request: Request, exc: Exception):
    # Real error (with traceback) only in the server log.
    log.exception("Unhandled error on %s %s", request.method, request.url.path)
    return _json(500, GENERIC_ERROR)


def install(app: FastAPI):
    app.add_exception_handler(RequestValidationError, validation_handler)
    app.add_exception_handler(StarletteHTTPException, http_handler)
    app.add_exception_handler(Exception, unhandled_handler)
