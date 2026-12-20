# Contributing to WeavePivot | 参与织枢共建

Thank you for helping improve WeavePivot. Please read [AGENTS.md](AGENTS.md), the [README](README.md), and the [Engineering Workflow & Release Handbook](docs/engineering/GITHUB_WORKFLOW.md) before making changes. Do not claim that a build, test suite, or hardware check has passed without reproducible command output and evidence.

## Workflow

1. Discuss large changes, new dependencies, architecture, privacy, permissions or brand assets in an issue before implementation.
2. Fork or create a focused branch from `main`; keep changes minimal and follow the documented 14-module DAG architecture, Liquid Celadon Glass UI standards, and public macOS 26+ API constraints.
3. Record notable changes bilingually (Simplified Chinese + English) under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) following [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/), and run the local engineering checks before opening a PR (`python3 scripts/wp.py changelog`, `python3 scripts/wp.py verify --quick` during iteration; `python3 scripts/wp.py verify --full --smoke-trials 1` and `python3 scripts/wp.py size-audit --strict` before submission).
4. Submit a PR with purpose, changed files, relevant requirements, test commands and results, known limitations and rollback. Mark unexecuted tests as not run.
5. Preserve copyright notices and license identifiers; for new first-party source files use an appropriate copyright line and `SPDX-License-Identifier: GPL-3.0-only`. Do not replace third-party license headers.
6. Declare provenance and exact licenses for new code, dependencies and assets. Update [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and `design/assets/manifest.csv` where relevant. Do not include user data, credentials or unlicensed materials.

## Contribution agreement

Before external code, documentation or artwork is merged, explicitly accept [CLA v1.0](CLA.md) using the statement there, or arrange an equivalent written grant with the maintainer. The maintainer checks assent and authority before merging. There is no automated CLA check implied by this document.

Bug reports and discussions not intended for incorporation do not require signing merely to participate. A contribution is not automatically accepted and the CLA does not transfer copyright ownership.

## Review

Maintain project quality, local-first privacy, accessibility, bilingual localization and reproducible evidence. Review GPLv3 compatibility and future alternative-licensing implications before introducing dependencies or other third-party materials. Copyleft is not prohibited merely because it is copyleft; document the actual obligations. Reserved artwork must remain separately identifiable and replaceable without restricting GPL rights. See [LICENSE](LICENSE), [NOTICE](NOTICE) and [COPYRIGHT.md](COPYRIGHT.md).

中文说明：欢迎提出问题和建议；实际提交并准备合并的代码、文档、素材须完成 CLA 确认及来源审查。保留原作者、贡献者和第三方版权声明。
