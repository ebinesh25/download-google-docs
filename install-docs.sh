#!/usr/bin/env bash
set -e

PROJECT_NAME="downdocs"
PKG_DIR="downdocs"

echo "📁 Creating project structure..."
mkdir -p ${PKG_DIR}

echo "📄 Creating __init__.py..."
touch ${PKG_DIR}/__init__.py

echo "📄 Creating cli.py..."
cat > ${PKG_DIR}/cli.py << 'EOF'
#!/usr/bin/env python3
import io
import os
import re
import sys
import argparse
from pathlib import Path

from google.auth.transport.requests import Request
from google.oauth2.credentials import Credentials
from google_auth_oauthlib.flow import InstalledAppFlow
from googleapiclient.discovery import build
from googleapiclient.http import MediaIoBaseDownload

SCOPES = ['https://www.googleapis.com/auth/drive.readonly']

DEFAULT_CONFIG_DIR = Path.home() / ".config" / "downloadDocs"
DEFAULT_TOKEN_PATH = DEFAULT_CONFIG_DIR / "token.json"
DEFAULT_CREDS_PATH = DEFAULT_CONFIG_DIR / "credentials.json"


def get_drive_service(token_path: Path, creds_path: Path):
    creds = None

    if token_path.exists():
        creds = Credentials.from_authorized_user_file(token_path, SCOPES)

    if not creds or not creds.valid:
        if creds and creds.expired and creds.refresh_token:
            creds.refresh(Request())
        else:
            if not creds_path.exists():
                sys.exit(f"❌ credentials.json not found at {creds_path}")
            flow = InstalledAppFlow.from_client_secrets_file(
                creds_path, SCOPES
            )
            creds = flow.run_local_server(port=0)

        token_path.parent.mkdir(parents=True, exist_ok=True)
        token_path.write_text(creds.to_json())

    return build("drive", "v3", credentials=creds)


def sanitize_filename(name: str) -> str:
    name = re.sub(r'[<>:"/\\\\|?*]', '_', name)
    return name.strip(". ")


def get_file_name(service, file_id: str) -> str:
    meta = service.files().get(
        fileId=file_id,
        fields="name"
    ).execute()
    return meta.get("name", "Untitled")


def export_file(service, file_id, mime_type, out_path: Path):
    request = service.files().export_media(
        fileId=file_id,
        mimeType=mime_type
    )
    with io.FileIO(out_path, "wb") as fh:
        downloader = MediaIoBaseDownload(fh, request)
        done = False
        while not done:
            _, done = downloader.next_chunk()
    print(f"✔ Saved: {out_path}")


def read_ids_from_stdin():
    return [line.strip() for line in sys.stdin if line.strip()]


def main():
    parser = argparse.ArgumentParser(
        prog="downdocs",
        description="Download Google Docs from stdin"
    )

    parser.add_argument(
        "--out",
        default="./docs",
        help="Output directory (default: ./docs)"
    )

    parser.add_argument(
        "--format",
        choices=["docx", "txt"],
        default="docx",
        help="Download format (default: docx)"
    )

    parser.add_argument(
        "--token",
        default=str(DEFAULT_TOKEN_PATH),
        help="Path to token.json"
    )

    parser.add_argument(
        "--credentials",
        default=str(DEFAULT_CREDS_PATH),
        help="Path to credentials.json"
    )

    args = parser.parse_args()

    file_ids = read_ids_from_stdin()
    if not file_ids:
        sys.exit("❌ No document IDs provided via stdin")

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)

    token_path = Path(args.token).expanduser()
    creds_path = Path(args.credentials).expanduser()

    service = get_drive_service(token_path, creds_path)

    mime_map = {
        "docx": (
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            ".docx",
        ),
        "txt": ("text/plain", ".txt"),
    }

    mime_type, ext = mime_map[args.format]

    for file_id in file_ids:
        try:
            name = get_file_name(service, file_id)
            safe = sanitize_filename(name)
            out_file = out_dir / f"{safe}{ext}"

            print(f"⬇ Downloading: {name}")
            export_file(service, file_id, mime_type, out_file)

        except Exception as e:
            print(f"❌ Failed {file_id}: {e}", file=sys.stderr)


if __name__ == "__main__":
    main()
EOF

echo "📄 Creating pyproject.toml..."
cat > pyproject.toml << 'EOF'
[project]
name = "downdocs"
version = "0.1.0"
description = "CLI tool to download Google Docs from stdin"
dependencies = [
  "google-api-python-client",
  "google-auth",
  "google-auth-oauthlib"
]

[project.scripts]
downdocs = "downdocs.cli:main"
EOF

echo "✅ Project setup complete!"
echo "Next steps:"
echo "  pip install ."
echo "  downdocs --help"
