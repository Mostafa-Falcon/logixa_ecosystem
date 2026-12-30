# Compatibility Policy

1. **Dual-Axis Verification:** Each library documents both minimum and latest verified Dart/Flutter versions in `compatibility/sdk_matrix.yaml`.
2. **GitHub vs. pub.dev Truthfulness:** `pubspec.yaml` in `logixa_ecosystem` and consumer apps must pin **only** versions already confirmed published on `pub.dev`. Unreleased versions on `main` are tracked separately until live `pub.dev` verification passes.
3. **Platform Honesty:** Pure-Dart packages (`logixa_math`, `logixa_logger`, `logixa_router`, `logixa_cli`) must remain free of `dart:ui` and `package:flutter` imports unless cleanly split behind a separate entrypoint/adapter package.
4. **Host Multi-Tenancy Boundary:** `logixa_db_sync` filtering is client-side convenience; tenant isolation and authorization must always be enforced via server-side Supabase RLS policies.
