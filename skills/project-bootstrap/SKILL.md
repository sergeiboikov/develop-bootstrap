---
name: project-bootstrap
description: Разворачивает новый проект по практикам develop-bootstrap (Copier-шаблон, venv, pre-commit с линтерами, gitleaks, Trivy, AGENTS.md, для больших проектов openspec и ast-index), подтягивает в проект изменения шаблона или проверяет отклонения от него. Используй, когда пользователь вызывает /project-bootstrap или просит создать, развернуть, обновить или проверить проект по своим практикам.
---

# project-bootstrap

Источник правды - Copier-шаблон develop-bootstrap и описание практик в его `PRACTICES.md`. Конфиги не пишутся вручную: все генерирует шаблон. Твоя задача - собрать ответы, запустить шаблон, развернуть окружение, проверить результат и отчитаться.

Шаблон: `https://github.com/sergeiboikov/develop-bootstrap.git`. Если задана переменная окружения `DEVELOP_BOOTSTRAP_SRC`, используй ее значение. Дальше это `$SRC`.

Этот skill лежит в клоне develop-bootstrap (`skills/project-bootstrap/`). Скрипты настройки машины находятся на два уровня выше: `machine/setup.sh` (macOS, Linux) и `machine/setup.ps1` (Windows). Путь к клону определи по реальному пути этого файла (через ссылку).

## Режимы

| Вызов | Что делает |
|---|---|
| `/project-bootstrap [папка]` | новый проект (по умолчанию текущая папка) |
| `/project-bootstrap update` | подтянуть в проект изменения шаблона |
| `/project-bootstrap check` | показать отставание от шаблона и результат проверок, ничего не меняя |

## Шаг 0. Определи ситуацию

- В папке есть `.copier-answers.yml`: проект уже создан из шаблона. Если режим не указан, предложи `update` или `check`.
- Папка пустая или в ней только `.git`, `README*`, `LICENSE*`: новый проект.
- Иначе (существующий код без `.copier-answers.yml`): **не трогай проект.** Шаблон применяется только к новым проектам. Сообщи об этом пользователю и остановись.

## Шаг 1. Проверь машину

Нужны всегда: `git`, `uv`, `copier`, `just`, `gitleaks`, `trivy`, `oco`.
Для TypeScript: `node`, `pnpm`. Для профиля large: `openspec`, `ast-index`.

Если чего-то не хватает, назови недостающее и предложи запустить скрипт настройки машины. Запускай его только с согласия пользователя. Без `git`, `uv`, `copier`, `just` дальше не продолжай. Без `gitleaks` и `trivy` можно продолжить, но сообщи, что соответствующие проверки не работают.

## Шаг 2. Собери ответы

Вопросы шаблона (полный список с допустимыми значениями - в `copier.yml` клона):

| Вопрос | По умолчанию |
|---|---|
| `project_name` (kebab-case) | имя папки |
| `project_description` | из запроса пользователя |
| `author_name`, `author_email` | `git config user.name`, `git config user.email` |
| `languages`: python, typescript, sql | по запросу пользователя |
| `size`: small, large | small |
| `package_manager`: uv, pip (pip - для контура заказчика без uv) | uv |
| `python_version` (3.12+) | 3.12 |
| `node_version` (если TypeScript) | 26 |
| `sql_dialect` (если SQL) | postgres |
| `tests` (если Python) | да |
| `docker` | нет |
| `ci`: none, github, gitlab, both (только large) | github |
| `renovate` (только large) | нет |
| `conventional_commit_hook` | нет |

Не переспрашивай то, что пользователь уже сказал. Остальное задай одним сообщением, показав предлагаемые значения, и дождись подтверждения.

## Шаг 3. Сгенерируй проект

Передай все ответы через `--data` и `--defaults`, чтобы Copier не задавал вопросов:

```bash
copier copy --defaults \
  --data project_name=my-service \
  --data project_description="..." \
  --data author_name="..." --data author_email="..." \
  --data "languages=[python,sql]" \
  --data size=small \
  "$SRC" <папка>
```

## Шаг 4. Разверни окружение

1. Если папка не git-репозиторий: `git init -b main`.
2. `just setup`: зависимости, git-хуки, `requirements*.txt`.
3. Только для large:
   - `openspec init --tools agents --scope global --no-animation .`: skills OpenSpec ставятся в `~/.agents/skills`, а не в проект. Если флаги не подходят, сверься с `openspec init --help`.
   - `ast-index rebuild`.

## Шаг 5. Проверь

1. `git add -A`
2. `just lint`: на свежем проекте должен пройти полностью.
3. `just test` и `just typecheck`, если такие команды есть (`just --list`).
4. `just scan`: нужен доступ к базе уязвимостей. Без сети упадет, это не ошибка шаблона, просто сообщи.

Если проверка падает на только что сгенерированном проекте, это ошибка шаблона. Не правь сгенерированные конфиги и не обходи хуки. Сообщи пользователю, что именно упало, и предложи исправить в develop-bootstrap.

## Шаг 6. Первый коммит

Хук `no-commit-to-branch` запрещает коммиты в `main`, но первый коммит нового проекта - исключение. Предложи пользователю и выполни только после согласия:

```bash
SKIP=no-commit-to-branch git commit -m "chore: bootstrap project from develop-bootstrap"
```

PowerShell: `$env:SKIP="no-commit-to-branch"; git commit -m "..."; Remove-Item Env:SKIP`.

После этого предложи создать рабочую ветку: `git switch -c <имя>`.

## Шаг 7. Отчет

Коротко:

- что создано (языки, профиль, CI);
- какие проверки прошли;
- что пропущено и почему;
- что осталось пользователю: remote-репозиторий, настройка opencommit (`oco config set ...`), секреты для CI.

## Режим update

1. Рабочее дерево должно быть чистым (`git status`). Если есть изменения, остановись и попроси закоммитить или отложить их.
2. `copier update --defaults`. Чтобы поменять ответ, добавь `--data`, например `--data size=large`.
3. Конфликты Copier помечает маркерами в файлах. Разбери каждый вместе с пользователем, показывая diff.
4. `just setup`, если изменились зависимости или хуки. Затем `just lint`.
5. Покажи итоговый `git diff --stat`. Коммит - только с согласия пользователя.

## Режим check

Ничего не меняет.

1. `copier check-update`: есть ли новая версия шаблона.
2. `copier update --pretend --defaults`: что изменилось бы при обновлении.
3. `just lint` и `just scan`.
4. Отчет: версия шаблона в проекте (`_commit` в `.copier-answers.yml`), что отстает, какие проверки падают.

## Правила

- Не правь сгенерированные конфиги проверок, чтобы проверки прошли. Не используй `--no-verify`.
- Не коммить и не пушь без подтверждения пользователя.
- Не применяй шаблон к существующим проектам без `.copier-answers.yml`.
- Все агентное в проекте универсально: только `AGENTS.md`, без конфигов под конкретного агента.
