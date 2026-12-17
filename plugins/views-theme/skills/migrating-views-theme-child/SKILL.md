---
name: migrating-views-theme-child
version: 1.1.0
description: Use this skill when migrating a ViewsTheme child theme or dependent shop from ViewsTheme 2.x to 3.0 — phrases like "upgrade ViewsTheme", "audit child theme overrides", "migrate CMS bridges", or "check compatibility with ViewsTheme 3.0".
---

# Migrate a ViewsTheme child theme to 3.0

## 1. Locate the parent and upgrade guide

Find the shop root, child package and installed parent. Read project instructions and identify the integrations in scope and who builds assets. Follow [doc resolution](../../references/doc-resolution.md).

```bash
bash "${CURSOR_PLUGIN_ROOT}/scripts/resolve-docs.sh" --kind
```

Use stdout as `DOCS`. The resolver checks `vendor/fyrst/views-theme/docs` for vendor installs. For `webflare/views-theme`, check `vendor/webflare/views-theme/docs` directly and prefer the active parent's live docs over the snapshot. Open `$DOCS/conventions/hard-rules.md`, `$DOCS/conventions/agent-workflow.md` and relevant topic pages.

Read the installed parent's `UPGRADE-3.0.md` beside its `docs/` directory (`vendor/webflare/views-theme/UPGRADE-3.0.md` or `custom/static-plugins/ViewsTheme/UPGRADE-3.0.md`). If absent, use the [3.0 upgrade guide](https://github.com/webflare-sh/views-theme/blob/master/UPGRADE-3.0.md). Verify target contracts against 3.0 source.

## 2. Establish the baseline

Record PHP, Shopware, child and parent versions from installed packages and the lock. The guide covers 2.2.2 to 3.0.0. Read intervening changelog entries for older versions. Capture inheritance, decorators, overrides and screenshots at 375px and 1280px or wider. Preserve code, lock, channel settings, CMS layouts, feature flags and matching assets for rollback.

## 3. Audit before editing

Run [audit patterns A–R](references/audit-patterns.md) from each child root and separately for authorized integrations. Compare every override with both parents, including copies with no matches. Trace dynamic paths, decorators, arrays and omitted defaults.

Classify each finding once in the [migration checklist](references/migration-checklist.md). Group fixes by owner. For an audit only, report findings without editing. Never replace identifiers globally.

## 4. Migrate by guide step

Keep edits in the child and shop. Use the child UX namespace and compose parent components. Leave the parent and snapshot untouched.

1. **Steps 1–3** — Resolve `shopware/core` and `shopware/storefront` at `^6.7.16` and `webflare/views-theme` at `^3.0`. Update applicable constraints and the lock through the project workflow. Check PHP wiring, factories, container and affected tests. Skip the 1.x SQL migration.
2. **Steps 4–5** — Port Twig and Storefront overrides. Map each bridge to the rendering component and compare blocks and `parent()` behavior. Preserve plugin fallback, slot context, form IDs and validation.
3. **Steps 6 and 8** — Review native events separately from bus consumers, AJAX replacements, CSS/CVA, focus, analytics and consent. Check translated output in every locale.
4. **Step 7** — Record defaults to keep or restore per channel for plugin, CMS and core settings. Check saved and new slots. Flag decisions for the shop owner and continue independent work.

## 5. Verify and report

Follow steps 9–10 within project permissions. Never run theme or asset builds, compilation or watch tasks. Record deployment evidence separately from source checks. Run the checklist at both widths and compare screenshots, requests, errors and event counts with the baseline.

Report docs and guide sources, changed files, classification totals, the findings table, outstanding decisions and rollback readiness. Mark missing sources, untested channels or integrations and blocked deployment checks unresolved. Give a concrete next check for each.
