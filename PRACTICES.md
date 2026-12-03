# Практики разработки

Источник правды для `/project-bootstrap`. Агент применяет то, что описано здесь и реализовано в шаблоне (`copier.yml`, `templates/project/`), а не придумывает конфиги заново.

Пометки профилей:

- **база** - всегда;
- **large** - профиль для больших проектов;
- **опц** - отдельный вопрос шаблона.

Общие принципы:

- Применяется только к новым проектам. Изменения шаблона распространяются через `copier update` на проекты, созданные из него.
- Все универсально для агентов: никаких конфигов под конкретного агента в проекте, только `AGENTS.md`.
- Mac и Windows поддерживаются одинаково.

## Машина

Ставится один раз скриптом `machine/setup.sh` (Mac) или `machine/setup.ps1` (Windows).

| Практика | Профиль |
|---|---|
| git, uv, just, node, pnpm, copier | база |
| gitleaks, trivy, ast-index: бинарники из релизов GitHub с закрепленными в `machine/versions.env` контрольными суммами | база |
| openspec (npm, фиксированная версия) | база |
| opencommit из форка: `npm install -g github:sergeiboikov/opencommit` (устранены уязвимости, убран лишний функционал) | база |
| Trivy: версии 0.69.4-0.69.6 не использовать (компрометация в марте 2026) | база |
| Skills (grilling, grill-me, project-bootstrap) хранятся только в `~/.agents/skills`; агенты со своим каталогом (Claude Code) получают ссылку туда | база |
| Windows: `core.autocrlf false`, `core.longpaths true` | база |

## Проект: общее

| Практика | Профиль |
|---|---|
| Виртуальное окружение и pre-commit создаются всегда | база |
| Хуки pre-commit локальные (`repo: local`), инструменты берутся из venv через `uv run`: версии задаются в одном месте, без загрузок с GitHub | база |
| `.editorconfig` | база |
| `justfile` с командами `setup`, `lint`, `fmt`, `scan` | база |
| `.env` в `.gitignore` | база |
| README: название, описание, ссылка на `AGENTS.md` | база |
| `AGENTS.md` | база |

## Git и коммиты

| Практика | Профиль |
|---|---|
| Conventional commits через opencommit | база |
| Хук `commit-msg`, проверяющий формат (`conventional-pre-commit`) | опц |
| `no-commit-to-branch main` | база |
| `.gitattributes` с `eol=lf` | база |
| gitleaks (поиск секретов) | база |
| `check-added-large-files`, `check-merge-conflict`, `check-case-conflict`, `mixed-line-ending` | база |
| `check-toml`, `check-json` (YAML проверяет yamllint) | база |
| `trailing-whitespace`, `end-of-file-fixer`, codespell | база |

## Безопасность

| Практика | Профиль |
|---|---|
| Trivy `fs` (vuln, misconfig): `just scan` + хук на `pre-push`, порог HIGH/CRITICAL | база |
| Trivy в CI | large |
| `trivy image` для Docker-образов (`just scan-image`, шаг в GitHub Actions) | опц |
| SBOM (CycloneDX) через Trivy | опц |
| GitHub Actions подключаются по полному SHA коммита, а не по тегу | база (для GitHub) |
| Renovate | опц (large) |

## CI

Поддерживаются GitHub Actions и GitLab CI, в том числе одновременно.

| Практика | Профиль |
|---|---|
| `pre-commit run --all-files` + gitleaks по всей истории + тесты + Trivy | large |
| gitleaks и trivy в CI ставятся с проверкой закрепленных контрольных сумм | large |

## Python

| Практика | Профиль |
|---|---|
| Python 3.12+, `.python-version` | база |
| uv + `uv.lock` в репозитории | база |
| `requirements.txt` и `requirements-dev.txt` генерируются хуком из `uv.lock` | база |
| Вариант pip для контура заказчика без uv | опц |
| src-layout (`src/<package>/`) | база |
| ruff (`E, W, F, I, UP, B, SIM, RUF, D` google) + ruff format | база |
| pytest + pytest-cov | опц |
| mypy (strict) | large |

## TypeScript

| Практика | Профиль |
|---|---|
| pnpm, версия зафиксирована полем `packageManager` (pnpm сам переключается на нее; corepack в Node 25+ не поставляется), `.node-version` | база |
| `tsconfig` со `strict: true`, проверка `tsc --noEmit` в pre-commit | база |
| Biome (линтер + форматтер) | база |
| vitest | база |

## SQL

| Практика | Профиль |
|---|---|
| sqlfluff: сначала `fix`, затем `lint` | база |
| Ключевые слова, функции, типы и литералы в UPPERCASE, идентификаторы в lower | база |
| Диалект - вопрос шаблона (по умолчанию postgres) | база |

## YAML

| Практика | Профиль |
|---|---|
| yamllint (`.yamllint`) | база |

## Агентный слой

| Практика | Профиль |
|---|---|
| `AGENTS.md` | база |
| openspec | large |
| ast-index | large |

## Вопросы шаблона

| Вопрос | Значения |
|---|---|
| `languages` | python, typescript, sql (несколько) |
| `size` | small, large |
| `package_manager` | uv, pip |
| `python_version` | 3.12, 3.13, 3.14 |
| `node_version` | 26 |
| `sql_dialect` | postgres, ... |
| `ci` | none, github, gitlab, both |
| `tests` | да, нет |
| `docker` | да, нет |
| `conventional_commit_hook` | да, нет |
| `renovate` | да, нет (только для large) |
