import unittest
from backup_neon import connection, verify_catalog, REQUIRED


class BackupTests(unittest.TestCase):
    def test_protect_transport_and_ignore_unsafe_url_options(self):
        conf = connection("postgres://tester:fake%40pass@ep-lab.region.aws.neon.tech/app?sslmode=disable")
        self.assertEqual(conf["PGSSLMODE"], "verify-full")
        self.assertEqual(conf["PGPASSWORD"], "fake@pass")
        self.assertIn("default_transaction_read_only=on", conf["PGOPTIONS"])

    def test_reject_non_neon_pool_and_connection_override(self):
        for url in ("postgres://t:p@localhost/app", "postgres://t:p@ep-lab-pooler.aws.neon.tech/app",
                    "postgres://t:p@ep-lab.aws.neon.tech/host=localhost"):
            with self.assertRaises(ValueError):
                connection(url)

    def test_required_table_data_in_archive(self):
        rows = [f"3241; 0 123 TABLE DATA public {name} owner" for name in REQUIRED]
        verify_catalog("\n".join(rows))
        with self.assertRaises(RuntimeError):
            verify_catalog("\n".join(rows[1:]))

    def test_encryption_roundtrip_with_synthetic_data(self):
        import os
        from pathlib import Path
        import secrets
        import tempfile
        from unittest.mock import patch
        from backup_neon import create, digest
        import shutil

        if not shutil.which("gpg"):
            self.skipTest("Requires gpg")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            catalog = "\n".join(f"3100; 0 5 TABLE DATA public {name} owner" for name in REQUIRED)
            for name, content in {
                "pg_dump": 'for path; do :; done\nprintf "synthetic content" > "$path"',
                "pg_restore": 'if [ "$1" = "--list" ]; then\ncat <<EOF\n'+catalog+'\nEOF\nfi'
            }.items():
                exe = root/name
                exe.write_text("#!/bin/sh\n"+content+"\n")
                exe.chmod(0o700)
            with patch.dict(os.environ, PATH=tmp+":"+os.environ["PATH"],
                            NEON_DATABASE_URL="postgres://t:p@ep-test.aws.neon.tech/test",
                            AMAN_BACKUP_PASSWORD=secrets.token_hex(24)):
                old = os.umask(0o077)
                try:
                    create(root/"out")
                finally:
                    os.umask(old)
            files = list((root/"out").glob("*"))
            self.assertEqual(len(files), 2)
            archive = next(p for p in files if p.suffix == ".gpg")
            self.assertNotIn(b"synthetic content", archive.read_bytes())
            self.assertEqual(archive.stat().st_mode & 0o077, 0)
            self.assertTrue(archive.with_suffix(".gpg.sha256").read_text().startswith(digest(archive)))
