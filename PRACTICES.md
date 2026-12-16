# Практики разработки

Источник правды для `/project-bootstrap`. Агент применяет то, что описано здесь и реализовано в шаблоне (`copier.yml`, `templates/project/`).

Пометки профилей:

- **base** - всегда;
- **medium** - профиль для средних проектов (и больших: large включает все из medium);
- **large** - профиль для больших проектов;
- **optional** - отдельный вопрос шаблона.

Общие принципы:

- Применяется только к новым проектам. Изменения шаблона распространяются через `copier update` на проекты, созданные из него.
- Все универсально для агентов: никаких конфигов под конкретного агента в проекте, только `AGENTS.md`.
- Mac и Windows поддерживаются одинаково.

## Машина

Ставится один раз скриптом `scripts/install.sh`.

| Практика | Профиль |
|---|---|
| git, uv, just, node, pnpm, copier | base |
| JDK (Temurin, версия `JAVA_VERSION` из `scripts/versions.env`): только с флагом `--java`, Homebrew cask на macOS, winget на Windows. Gradle и Maven глобально не ставятся | optional |
| gitleaks, trivy, ast-index: бинарники из релизов GitHub с закрепленными в `scripts/versions.env` контрольными суммами | base |
| openspec (npm, фиксированная версия) | base |
| opencommit из форка `sergeiboikov/opencommit` (устранены уязвимости, убран лишний функционал): архив закрепленного коммита с проверкой контрольной суммы, установка через `npm install -g <файл>` (npm 12 не ставит пакеты из git) | base |
| Trivy: версии 0.69.4-0.69.6 не использовать (компрометация в марте 2026) | base |
| Skills (grilling, grill-me, project-bootstrap) хранятся только в `~/.agents/skills`; агенты со своим каталогом (Claude Code) получают ссылку туда | base |
| Windows: `core.autocrlf false`, `core.longpaths true`, `~/.local/bin` в пользовательском PATH | base |

## Проект: общее

| Практика | Профиль |
|---|---|
| Виртуальное окружение и pre-commit создаются всегда | base |
| Хуки pre-commit локальные (`repo: local`), инструменты берутся из venv через `uv run`: версии задаются в одном месте, без загрузок с GitHub | base |
| `.editorconfig` | base |
| `justfile` с командами `setup`, `lint`, `fmt`, `scan` | base |
| `.env` в `.gitignore` | base |
| README: название, описание, ссылка на `AGENTS.md` | base |
| `AGENTS.md` | base |

## Git и коммиты

| Практика | Профиль |
|---|---|
| Conventional commits через opencommit | base |
| Хук `commit-msg`, проверяющий формат (`conventional-pre-commit`) | optional |
| `no-commit-to-branch main` | base |
| `.gitattributes` с `eol=lf` | base |
| gitleaks (поиск секретов) | base |
| `check-added-large-files`, `check-merge-conflict`, `check-case-conflict`, `mixed-line-ending` | base |
| `check-toml`, `check-json` (YAML проверяет yamllint) | base |
| `trailing-whitespace`, `end-of-file-fixer`, codespell | base |

## Безопасность

| Практика | Профиль |
|---|---|
| Trivy `fs` (vuln, misconfig): `just scan` + хук на `pre-push`, порог HIGH/CRITICAL | base |
| Trivy в CI | large |
| `trivy image` для Docker-образов (`just scan-image`, шаг в GitHub Actions) | optional |
| SBOM (CycloneDX) через Trivy | optional |
| SAST только открытыми анализаторами, работающими офлайн (без Semgrep: правила его реестра не open source, у `opengrep-rules` Commons Clause): Python - ruff `S` (bandit), TypeScript - группа `security` в recommended-правилах Biome, Java - SpotBugs + Find Security Bugs | base (Java - large) |
| GitHub Actions подключаются по полному SHA коммита, а не по тегу | base (для GitHub) |
| Renovate | optional (large) |

## CI

Поддерживаются GitHub Actions и GitLab CI, в том числе одновременно.

| Практика | Профиль |
|---|---|
| `pre-commit run --all-files` + gitleaks по всей истории + тесты + Trivy | large |
| gitleaks и trivy в CI ставятся с проверкой закрепленных контрольных сумм | large |

## Python

| Практика | Профиль |
|---|---|
| Python 3.12+, `.python-version` | base |
| uv + `uv.lock` в репозитории | base |
| `requirements.txt` и `requirements-dev.txt` генерируются хуком из `uv.lock` | base |
| Вариант pip для контура заказчика без uv | optional |
| src-layout (`src/<package>/`) | base |
| ruff (`E, W, F, I, UP, B, SIM, RUF, D` google, `S` bandit) + ruff format | base |
| pytest + pytest-cov | optional |
| mypy (strict) | large |

## TypeScript

| Практика | Профиль |
|---|---|
| pnpm, версия зафиксирована полем `packageManager` (pnpm сам переключается на нее; corepack в Node 25+ не поставляется), `.node-version` | base |
| `tsconfig` со `strict: true`, проверка `tsc --noEmit` в pre-commit | base |
| Biome (линтер + форматтер) | base |
| vitest | base |

## Java

| Практика | Профиль |
|---|---|
| JDK 21 или 25 (LTS), `.java-version` | base |
| Сборщик - вопрос шаблона: Gradle (Kotlin DSL) или Maven | base |
| Только wrapper (`gradlew`, `mvnw`), версия и SHA256 дистрибутива закреплены в его properties; в CI `setup-gradle` проверяет `gradle-wrapper.jar` | base |
| Gradle: `gradle.lockfile` (dependency locking) в репозитории, без него Trivy не видит зависимости | base |
| Maven: точные версии зависимостей, версии всех плагинов закреплены | base |
| Spotless + palantir-java-format (отступ 4 и строка 120, как в `.editorconfig` и ruff) | base |
| `javac -Xlint:all -Werror` | base |
| JUnit + JaCoCo | base |
| Хуки pre-commit вызывают сборку через `just` (`rust-just` в venv): одна команда на macOS, Linux и Windows | base |
| Error Prone | large |
| NullAway (плагин Error Prone) в режиме `OnlyNullMarked`: проверяется код под `@NullMarked` (JSpecify), `package-info.java` с аннотацией создается для базового пакета, каждому новому пакету нужен свой | large |
| SpotBugs + Find Security Bugs, только категория SECURITY (`spotbugs-include.xml`): хук на `pre-push`, `just scan`, в CI через `check`/`verify` | large |
| ArchUnit: тест `ArchitectureTest` с правилом «нет циклов между подпакетами», сюда же добавляются правила архитектуры проекта | large |

## SQL

| Практика | Профиль |
|---|---|
| sqlfluff: сначала `fix`, затем `lint` | base |
| Ключевые слова, функции, типы и литералы в UPPERCASE, идентификаторы в lower | base |
| Диалект - вопрос шаблона (по умолчанию postgres) | base |

## YAML

| Практика | Профиль |
|---|---|
| yamllint (`.yamllint`) | base |

## Агентный слой

| Практика | Профиль |
|---|---|
| `AGENTS.md` | base |
| openspec | medium |
| ast-index | large |

## Вопросы шаблона

| Вопрос | Значения |
|---|---|
| `languages` | python, typescript, sql, java (несколько) |
| `size` | small, medium, large |
| `package_manager` | uv, pip |
| `python_version` | 3.12, 3.13, 3.14 |
| `node_version` | 26 |
| `java_version` | 21, 25 |
| `java_build_tool` | gradle, maven |
| `java_group` | com.example, ... |
| `sql_dialect` | postgres, ... |
| `ci` | none, github, gitlab, both |
| `tests` | да, нет |
| `docker` | да, нет |
| `conventional_commit_hook` | да, нет |
| `renovate` | да, нет (только для large) |
