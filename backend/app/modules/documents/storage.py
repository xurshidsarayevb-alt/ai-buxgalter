"""Private storage only; no public URLs or user-controlled object keys."""

import os
import tempfile
from contextlib import closing
from pathlib import Path
from typing import Protocol
from uuid import UUID

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

from app.core.errors import AppError

MAX_STORED = 16 * 1024 * 1024


def key(company_id, document_id):
    return f"{UUID(str(company_id))}/{UUID(str(document_id))}.png"


class Storage(Protocol):
    def put(self, name: str, data: bytes): ...
    def get(self, name: str) -> bytes: ...
    def delete(self, name: str): ...


class FileStorage:
    """Development adapter; production configuration requires private S3."""

    def __init__(self, root):
        self.root = Path(root).resolve()

    def path(self, name):
        parts = name.split("/")
        if len(parts) != 2 or key(parts[0], parts[1].removesuffix(".png")) != name:
            raise ValueError("Invalid storage key")
        path = (self.root / name).resolve()
        if not path.is_relative_to(self.root):
            raise ValueError("Invalid storage path")
        return path

    def put(self, name, data):
        path = self.path(name)
        temporary = None
        try:
            path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
            with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as file:
                temporary = file.name
                file.write(data)
                file.flush()
                os.fsync(file.fileno())
            os.replace(temporary, path)
        except OSError:
            raise AppError("STORAGE_UNAVAILABLE", "Hujjat saqlanmadi", 503) from None
        finally:
            if temporary:
                Path(temporary).unlink(missing_ok=True)

    def get(self, name):
        try:
            with self.path(name).open("rb") as file:
                data = file.read(MAX_STORED + 1)
            if len(data) > MAX_STORED:
                raise AppError("STORAGE_INTEGRITY", "Hujjatni tekshirishda xato", 502)
            return data
        except OSError:
            raise AppError("STORAGE_UNAVAILABLE", "Hujjatni o‘qish bajarilmadi", 503) from None

    def delete(self, name):
        self.path(name).unlink(missing_ok=True)


class S3Storage:
    def __init__(self, settings):
        self.settings = settings

    def client(self):
        s = self.settings
        return boto3.client(
            "s3",
            endpoint_url=s.s3_endpoint_url,
            region_name=s.s3_region,
            aws_access_key_id=s.s3_access_key.get_secret_value(),
            aws_secret_access_key=s.s3_secret_key.get_secret_value(),
            config=Config(
                connect_timeout=5,
                read_timeout=10,
                retries={"max_attempts": 1},
                s3={"addressing_style": "path"},
            ),
        )

    def put(self, name, data):
        try:
            with closing(self.client()) as client:
                client.put_object(
                    Bucket=self.settings.s3_bucket,
                    Key=name,
                    Body=data,
                    ContentType="image/png",
                    ServerSideEncryption="AES256",
                )
        except (BotoCoreError, ClientError):
            raise AppError("STORAGE_UNAVAILABLE", "Hujjat saqlanmadi", 503) from None

    def get(self, name):
        try:
            with closing(self.client()) as client:
                response = client.get_object(Bucket=self.settings.s3_bucket, Key=name)
                with response["Body"] as stream:
                    data = stream.read(MAX_STORED + 1)
                if len(data) > MAX_STORED:
                    raise AppError("STORAGE_INTEGRITY", "Hujjatni tekshirishda xato", 502)
                return data
        except (BotoCoreError, ClientError):
            raise AppError("STORAGE_UNAVAILABLE", "Hujjatni o‘qish bajarilmadi", 503) from None

    def delete(self, name):
        try:
            with closing(self.client()) as client:
                client.delete_object(Bucket=self.settings.s3_bucket, Key=name)
        except (BotoCoreError, ClientError):
            raise AppError("STORAGE_UNAVAILABLE", "Hujjatni tozalash bajarilmadi", 503) from None


def storage(settings) -> Storage:
    return (
        S3Storage(settings)
        if settings.storage_provider == "s3"
        else FileStorage(settings.file_storage_path)
    )
