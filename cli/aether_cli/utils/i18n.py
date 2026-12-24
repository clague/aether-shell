"""Language selection for short CLI notices, matching the shell's setting first."""

import os

from aether_cli.utils.paths import get_config


def current_language() -> str:
    """Return ``zh_CN`` or ``en`` from shell.json, then the locale environment."""
    general = get_config().get("general", {})
    language = general.get("language", "") if isinstance(general, dict) else ""
    if isinstance(language, str) and language:
        if language.lower().startswith("zh"):
            return "zh_CN"
        if language.lower().startswith("en"):
            return "en"

    for variable in ("LC_ALL", "LC_MESSAGES", "LANG"):
        value = os.getenv(variable, "")
        if value:
            return "zh_CN" if value.lower().startswith("zh") else "en"
    return "en"


def tr(english: str, chinese: str, language: str | None = None) -> str:
    return chinese if (language or current_language()) == "zh_CN" else english
