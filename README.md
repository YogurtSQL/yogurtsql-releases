# YogurtSQL

The database manager for you and your AI agent, free to use. It works with MySQL, MariaDB, PostgreSQL, SQL Server, SQLite, libSQL / Turso, MongoDB, Amazon DynamoDB, Redis, Valkey, DuckDB and ClickHouse, and has light and dark themes, encrypted credentials, and modern SSH and TLS.

This repository holds the release builds, a backup copy of every release, and the issue tracker. The application's source code isn't public.

## Download

Get the latest version from **[yogurtsql.com/download](https://yogurtsql.com/download)**. Every release is also here under **[Releases](https://github.com/YogurtSQL/yogurtsql-releases/releases/latest)**:

| System | File |
| --- | --- |
| Windows 10 and 11 | `YogurtSQL_<version>_x64-setup.exe` (or the `.msi`) |
| macOS 11 and later (Apple silicon and Intel) | `YogurtSQL_<version>_universal.dmg` |
| Linux | `.AppImage`, `.deb` or `.rpm` |

The other files (`.sig`, `.app.tar.gz` and `latest.json`) are for the app's built-in updater. You don't need to download them.

### Before you install

- The Windows installers aren't code-signed yet, so Windows SmartScreen may warn you. Choose **More info**, then **Run anyway**.
- The macOS app is signed, and notarized by Apple, since version 0.4.5. Older versions aren't: after the first launch is blocked, open **System Settings > Privacy & Security** and choose **Open Anyway**.

## Updates

YogurtSQL checks for a new version every hour, downloads it in the background, and asks you to restart. Updates come from downloads.yogurtsql.com, with this repository as the backup. You can turn this off in **Settings > Updates**. Every update is signed, and the app installs one only if its signature matches the key built into it.

If you installed version 0.2.1 or earlier, it can't find updates anymore. Install the latest version from [yogurtsql.com/download](https://yogurtsql.com/download) once; your connections and settings are kept.

## Feedback and security

- Report a bug or ask for a feature in [Issues](https://github.com/YogurtSQL/yogurtsql-releases/issues). Please include your version (**Settings > About**) and your system.
- Report a security problem privately, not in an issue. See [SECURITY.md](SECURITY.md).

## License

YogurtSQL is proprietary software, free to use under its [license agreement](LICENSE). Copyright (c) 2026 YogurtSQL. All rights reserved.

The open-source software YogurtSQL is built with is listed, with its licenses, in the app under **Settings > About**.
