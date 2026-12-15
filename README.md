# develop-bootstrap

Мои практики разработки в виде, который разворачивается одной командой: Copier-шаблон проекта, скрипты настройки машины и skill `/project-bootstrap` для AI-агентов.

Список практик и решений по ним: [PRACTICES.md](PRACTICES.md).

## Как устроено

| Слой | Что | Где |
|---|---|---|
| Машина | uv, just, node, pnpm, JDK (по флагу `--java`), copier, gitleaks, trivy, ast-index, opencommit, openspec | `scripts/install.sh`, `scripts/versions.env` |
| Проект | venv, pre-commit, ruff, sqlfluff, yamllint, Biome, Gradle или Maven + Spotless, Trivy, CI, `AGENTS.md` | `copier.yml`, `templates/project/` |
| Агент | собрать ответы, сгенерировать, развернуть, проверить, отчитаться | `skills/project-bootstrap/SKILL.md` |

Шаблон - источник правды. Агент только оркестрирует и не пишет конфиги сам, поэтому все проекты получаются одинаковыми.

## Установка на новой машине

```bash
git clone https://github.com/sergeiboikov/develop-bootstrap.git ~/GitHub/sergeiboikov/develop-bootstrap
```

```bash
cd ~/GitHub/sergeiboikov/develop-bootstrap && scripts/install.sh
```

Для Java-проектов добавьте флаг `--java`: скрипт поставит еще и JDK (Temurin). Gradle и Maven ставить не нужно, они приходят в проект как wrapper.

```bash
cd ~/GitHub/sergeiboikov/develop-bootstrap && scripts/install.sh --java
```

## Использование

С агентом:

```text
/project-bootstrap            новый проект в текущей папке
/project-bootstrap update     подтянуть изменения шаблона
/project-bootstrap check      показать отставание от шаблона, ничего не меняя
```

Без агента:

```bash
copier copy https://github.com/sergeiboikov/develop-bootstrap.git my-project
```

```bash
cd my-project && git init -b main && just setup
```

Обновление проекта из шаблона: `just update-template` (это `copier update`).

## Изменение практик

1. Поменять шаблон (`templates/project/`, `copier.yml`) и при необходимости `PRACTICES.md`.
2. Прогнать тест: генерирует проекты в нескольких конфигурациях и проверяет, что каждый сразу проходит свои проверки, а `copier update` доставляет изменения.

   ```bash
   scripts/test-template.sh
   ```

3. Закоммитить и поставить тег версии: `copier update` в проектах берет последний тег.

   ```bash
   git tag v0.2.0 && git push --tags
   ```

Версии инструментов из релизов GitHub (trivy, gitleaks, ast-index) и их контрольные суммы закреплены в `scripts/versions.env`. Версии для CI продублированы в `copier.yml`, совпадение проверяет тест. При обновлении версии контрольные суммы берутся из файла checksums релиза и вписываются вручную.

Gradle и Maven закреплены в шаблоне: версия и SHA256 дистрибутива в `gradle-wrapper.properties` и `maven-wrapper.properties` (контрольные суммы Gradle: https://gradle.org/release-checksums/, у Maven - файл `.sha512` рядом с архивом в Maven Central, SHA256 посчитать от скачанного архива). Версии плагинов и зависимостей Java - в `build.gradle.kts.jinja` и `pom.xml.jinja`.

opencommit ставится из архива закрепленного коммита форка (`OPENCOMMIT_COMMIT`, `OPENCOMMIT_SHA256`): npm 12 не ставит пакеты из git. Чтобы обновить, возьмите новый коммит и посчитайте его контрольную сумму:

```bash
curl -fsSL https://github.com/sergeiboikov/opencommit/archive/<commit>.tar.gz | shasum -a 256
```
