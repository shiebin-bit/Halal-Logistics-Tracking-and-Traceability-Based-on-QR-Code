#!/usr/bin/env python3
"""Create the VM-only production .env without printing secret values."""

from __future__ import annotations

import argparse
import os
import secrets
from pathlib import Path


REQUIRED_EXISTING_SECRETS = (
    "APP_KEY",
    "MAIL_USERNAME",
    "MAIL_PASSWORD",
    "GEMINI_API_KEY",
)


def parse_env(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        values[key.strip()] = value.strip()
    return values


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--tls-email", required=True)
    args = parser.parse_args()

    source = parse_env(args.source)
    missing = [key for key in REQUIRED_EXISTING_SECRETS if not source.get(key)]
    if missing:
        raise SystemExit(f"Missing required source values: {', '.join(missing)}")

    values = {
        "BACKEND_IMAGE": "ghcr.io/shiebin-bit/halal-track-backend:latest",
        "APP_NAME": "HalalTrack",
        "APP_ENV": "production",
        "APP_KEY": source["APP_KEY"],
        "APP_DEBUG": "false",
        "APP_URL": "https://halaltrack.shiebindev.com",
        "FRONTEND_URL": "",
        "PASSWORD_RESET_URL": "https://halaltrack.shiebindev.com/reset-password",
        "APP_LOCALE": source.get("APP_LOCALE", "en"),
        "APP_FALLBACK_LOCALE": source.get("APP_FALLBACK_LOCALE", "en"),
        "APP_FAKER_LOCALE": source.get("APP_FAKER_LOCALE", "en_US"),
        "APP_MAINTENANCE_DRIVER": "file",
        "BCRYPT_ROUNDS": source.get("BCRYPT_ROUNDS", "12"),
        "LOG_CHANNEL": "stack",
        "LOG_STACK": "single",
        "LOG_DEPRECATIONS_CHANNEL": "null",
        "LOG_LEVEL": "info",
        "MYSQL_ROOT_PASSWORD": secrets.token_urlsafe(48),
        "DB_CONNECTION": "mysql",
        "DB_HOST": "db",
        "DB_PORT": "3306",
        "DB_DATABASE": "halaltrack_db",
        "DB_USERNAME": "halaltrack",
        "DB_PASSWORD": secrets.token_urlsafe(48),
        "SESSION_DRIVER": "file",
        "SESSION_LIFETIME": source.get("SESSION_LIFETIME", "120"),
        "SESSION_ENCRYPT": "false",
        "SESSION_PATH": "/",
        "SESSION_DOMAIN": "null",
        "BROADCAST_CONNECTION": "log",
        "FILESYSTEM_DISK": "public",
        "QUEUE_CONNECTION": "sync",
        "CACHE_STORE": "file",
        "MAIL_MAILER": source.get("MAIL_MAILER", "smtp"),
        "MAIL_SCHEME": source.get("MAIL_SCHEME", "smtp"),
        "MAIL_HOST": source.get("MAIL_HOST", "smtp-relay.brevo.com"),
        "MAIL_PORT": source.get("MAIL_PORT", "587"),
        "MAIL_USERNAME": source["MAIL_USERNAME"],
        "MAIL_PASSWORD": source["MAIL_PASSWORD"],
        "MAIL_FROM_ADDRESS": source.get("MAIL_FROM_ADDRESS", "no-reply@shiebindev.com"),
        "MAIL_FROM_NAME": source.get("MAIL_FROM_NAME", "HalalTrack"),
        "GEMINI_API_KEY": source["GEMINI_API_KEY"],
        "GEMINI_MODEL": source.get("GEMINI_MODEL", "gemini-3.1-flash-lite-preview"),
        "GEMINI_API_BASE_URL": source.get(
            "GEMINI_API_BASE_URL", "https://generativelanguage.googleapis.com/v1beta"
        ),
        "GEMINI_TIMEOUT_SECONDS": source.get("GEMINI_TIMEOUT_SECONDS", "20"),
        "CADDY_DOMAINS": '"halaltrack.shiebindev.com, gcp-halaltrack.shiebindev.com"',
        "TLS_EMAIL": args.tls_email,
        "INTERNAL_HTTP_PORT": "8080",
    }

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        "\n".join(f"{key}={value}" for key, value in values.items()) + "\n",
        encoding="utf-8",
    )
    os.chmod(args.output, 0o600)
    print(f"Production environment written to {args.output} with mode 600.")


if __name__ == "__main__":
    main()
