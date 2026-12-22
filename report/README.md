# От коммита до деплоя

[Репозиторий KOBRIjK/pipeline-lab-students](https://github.com/KOBRIjK/pipeline-lab-students) · [GitHub Actions](https://github.com/KOBRIjK/pipeline-lab-students/actions) · [Пакет GHCR](https://github.com/users/KOBRIjK/packages/container/package/pipeline-lab)

**Результат.** Релизы 1.0.0 и 1.0.1 прошли GitHub Actions, staging и release. После отката работает 1.0.0. Время отката составило 5,15 с.

## Занятие 1. Сборка и публикация

В качестве исходного проекта использован форк с готовой историей. Скриншота пустого репозитория нет. В первом запуске Ruff и три теста Flask прошли за один этап.

![Запуск № 1. Проверка кода и тесты](screenshots/01-lint-test.jpg)

На базе `python:3.8-slim` Trivy обнаружил 9 критических находок в системных пакетах Debian 12.7. Сборка образа завершилась успешно, а сканирование вернуло код 1 и остановило пайплайн.

![Результат Trivy до обновления](screenshots/02-trivy-summary.jpg)

![Версии затронутых системных пакетов](screenshots/02-trivy-details.jpg)

После перехода на `python:3.12-slim` с Debian 13.8 сканирование уровня CRITICAL показало 0 находок. В образ копируется только app.py и файл зависимостей.

![Успешный запуск после смены базового образа](screenshots/03-trivy-success.jpg)

Публикация в GHCR выполняется после сканирования. Тег с полным SHA связывает образ с исходным коммитом. Указатель latest обновляется на main.

![Первая публикация пакета pipeline-lab](screenshots/04-ghcr.jpg)

### Проверка через виртуальный репозиторий

Для проверки релиза 0.1.0 использован [файл Compose из шага 2 занятия 2](https://github.com/KOBRIjK/pipeline-lab-students/blob/799ccda/docker-compose.deploy.yml) с APP_VERSION=0.1.0. Команды curl.exe localhost:8080/health, curl.exe localhost:8080/ и docker compose ps подтвердили, что образ пришёл через виртуальный docker.


```text
{"status":"ok"}
{"service":"demo-app","version":"0.1.0"}
NAME                         IMAGE                                              COMMAND                  SERVICE   CREATED         STATUS        PORTS
pipeline-lab-initial-app-1   localhost:8081/docker/kobrijk/pipeline-lab:0.1.0   "python -m flask --a…"   app       2 seconds ago   Up 1 second   127.0.0.1:8080->8000/tcp
```

## Занятие 2

### 1. Кэширование

| Запуск | Изменение | Время docker | Слои приложения |
|---|---|---:|---|
| [№ 5](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51126420407/job/157885551143) | Включение кэша | 54 с | Первичная сборка |
| [№ 6](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51126806490/job/157886889438) | Изменён README | 56 с | Четыре шага CACHED |

Во втором запуске BuildKit повторно использовал слои 8–11. Полная задача заняла на 2 секунды больше. В неё также входят запуск Buildx, сканирование, публикация и работа с удалённым кэшем. Двух измерений недостаточно для вывода об ускорении всей задачи. Кэш pip относится к отдельной задаче lint-test.


```yaml
          cache: pip
          cache-dependency-path: app/requirements-dev.txt
```


```yaml
      - uses: docker/setup-buildx-action@v3
      - uses: docker/build-push-action@v6
        with:
          context: app
          load: true
          tags: ${{ steps.meta.outputs.tags }}
          build-args: APP_VERSION=${{ steps.version.outputs.value }}
          cache-from: type=gha
          cache-to: type=gha,mode=max
```


Параметр load загружает образ в Docker раннера. После Trivy отдельный шаг отправляет тот же образ в GHCR без повторной сборки.

![Первичная сборка](screenshots/05-cache-cold.jpg)
![Повторный запуск](screenshots/06-cache-warm.jpg)

### 2. Релизный тег

Для релиза v0.1.0 приложение получило APP_VERSION=0.1.0. Пакет опубликован с тегами 0.1.0 и sha-799ccdaf41c13755968d7675fc0f902393d88a62. Последний тег main остался latest. Запуск скачанного из GHCR образа с тестовым клиентом Flask вернул `{"service":"demo-app","version":"0.1.0"}`.

```yaml
      - uses: docker/metadata-action@v5
        id: meta
        with:
          images: ${{ env.IMAGE }}
          flavor: latest=false
          tags: |
            type=sha,format=long
            type=semver,pattern={{version}}
            type=raw,value=latest,enable={{is_default_branch}}
```

![Теги пакета после релиза 0.1.0](screenshots/07-ghcr-version.jpg)

### 3. Уязвимости HIGH

[Полное сканирование](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51127704892/job/157889965494) дало 53 записи HIGH и 0 CRITICAL. Один CVE может встречаться в нескольких пакетах. Для записей со статусами affected и fix_deferred не указана доступная исправленная версия в текущем дистрибутиве. Например, у perl-base 5.40.1-6+deb13u1 для CVE-2026-9538 исправление отложено.

[После фильтрации](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128020007/job/157891131409) остались 0 исправимых находок. Обновлять конкретный пакет по этому результату не требовалось. Фильтр не устраняет риск, поэтому при обновлении базового образа следует повторять проверку без фильтра. Активных исключений в .trivyignore нет.

```yaml
      - name: Scan image with Trivy
        uses: aquasecurity/trivy-action@v0.36.0
        with:
          image-ref: ${{ env.IMAGE }}:sha-${{ github.sha }}
          severity: CRITICAL,HIGH
          exit-code: "1"
          ignore-unfixed: true
          trivyignores: .trivyignore
```


```text
# Нет активных исключений. Для каждого CVE нужны причина и срок пересмотра.
```


### 4. Исправление учебного workflow

| Ошибка | Исправление |
|---|---|
| [Неверный отступ](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128351938) нарушил структуру YAML. GitHub не создал задач. | Выровняли шаг Ruff по остальным элементам steps. |
| [Docker отклонил имя](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128572011/job/157893123715) `ghcr.io/KOBRIjK/DEMO-APP`. | Привели к нижнему регистру обе части пути, получив `ghcr.io/kobrijk/demo-app`. |
| [GHCR отклонил анонимную публикацию](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128917244/job/157894339670). | Перед push выполнили docker/login-action@v3 с GITHUB_TOKEN и правом packages:write. |

[Запуск после исправлений](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51129269957) успешно завершил lint-test и docker. В коммите b2b6337 учебный workflow удалён.

![Debug pipeline после исправления трёх ошибок](screenshots/13-debug-success.jpg)


### 5. Проверка опубликованного образа

Smoke получает образ с тегом `sha-<полный хеш>`, запускает контейнер и проверяет HTTP-ответы. Сначала curl проверяет код HTTP и повторяет запросы при старте сервиса, затем jq сравнивает JSON и ожидаемую версию.

[Контрольная ошибка](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51130561200/job/157900785206) сохранила прежнее тело /health, но изменила статус на 500. Тесты тела ответа прошли, а curl завершился с кодом 22. После [восстановления HTTP 200](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51131075650/job/157902537878) в журнале появились статус ok и версия 45b5e21d9d4111198e9c728e0504d069b1f78e37.

![HTTP 500 и код возврата 22](screenshots/16-health-failure.jpg)
![Успешные запросы после восстановления](screenshots/17-health-json.jpg)

```yaml
  smoke:
    needs: docker
    runs-on: ubuntu-latest
    permissions:
      packages: read
    env:
      IMAGE: ${{ needs.docker.outputs.image }}
      EXPECTED: ${{ needs.docker.outputs.version }}
    steps:
      - uses: docker/login-action@v3
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}
      - name: Start published image
        run: |
          docker pull "$IMAGE"
          docker run -d --name smoke -p 127.0.0.1:8000:8000 "$IMAGE"
      - name: Verify health and version
        shell: bash
        run: |
          curl -fsS --retry 10 --retry-all-errors --retry-delay 1 --max-time 5 \
            http://localhost:8000/health | tee health.json
          jq -e '.status == "ok"' health.json
          curl -fsS --max-time 5 http://localhost:8000/ | tee index.json
          jq -e --arg version "$EXPECTED" '.version == $version' index.json
      - if: failure()
        run: docker logs smoke
      - if: always()
        run: docker rm -f smoke
```

### 6. Публикация в release

В [deploy.ps1](https://github.com/KOBRIjK/pipeline-lab-students/blob/main/deploy.ps1) параметр -Promote включает получение образа из виртуального docker, загрузку в staging, проверку /health и версии и копирование в release. Для jf rt docker-promote три аргумента задают имя образа, исходный и целевой локальные репозитории. --source-tag ограничивает операцию одной версией, --copy сохраняет образ в staging. Такой порядок позволяет разделить права публикации и выпуска и проверить образ перед переносом.


```powershell
jf rt docker-promote pipeline-lab docker-staging-local docker-release-local --source-tag=1.0.0 --copy
```



```yaml
services:
  app:
    image: localhost:8081/docker-release-local/pipeline-lab:${APP_VERSION:?Set APP_VERSION}
    ports:
      - "127.0.0.1:8080:8000"
    restart: unless-stopped
```

![Docker Compose получает версию только из release](screenshots/19-release-compose.jpg)

Стенд JCR 7.161.26 с отдельным PostgreSQL запущен локально. Проверка jf rt ping вернула OK. Через веб-интерфейс созданы удалённый docker-ghcr, виртуальный docker и локальные docker-staging-local и docker-release-local. Виртуальный репозиторий использует docker-ghcr как источник образов из https://ghcr.io.

![Репозитории учебного JCR](screenshots/20-jcr-repositories.jpg)

Через docker-ghcr в JCR загружены опубликованные версии. Для подключения к публичному GHCR в контейнере JCR временно заданы записи hosts по результатам DNS-запросов. Все четыре версии в staging прошли проверку. При переносе использовался параметр --copy. Пример вывода для 1.0.1, включая список путей из jf rt s "docker-release-local/pipeline-lab/1.0.1/*".


```text
21:45:20 [Info] Promoted image pipeline-lab to: docker-release-local repository.
21:45:20 [Info] Found 10 artifacts.
    "path": "docker-release-local/pipeline-lab/1.0.1/sha256__7e491ac8ab84d7386bdafa69ec97ad3503f4e0f958386f3b4174afb4d3ed9158",
    "path": "docker-release-local/pipeline-lab/1.0.1/sha256__a54df201eeb88f0b82c60b81974317a2ceeec114a03c1177ebdbc4e79e9c95e4",
    "path": "docker-release-local/pipeline-lab/1.0.1/sha256__cbca1a3f022e272473535b185c5291e9f83b1f315c96c27837f35dabb71c2d83",
    "path": "docker-release-local/pipeline-lab/1.0.1/sha256__34441eea994343964667f40cea87ae7f023df58e63e4f117de666ced5da49c87",
    "path": "docker-release-local/pipeline-lab/1.0.1/sha256__00bfd61f23e6dc859d54b11457108667a7c8e9714bb6d694d7b09b95d9da4964",
    "path": "docker-release-local/pipeline-lab/1.0.1/sha256__a60f705b6f2be224b2b7e953f0ca53465e9738ff1e549a65b77864c3252bdfcd",
    "path": "docker-release-local/pipeline-lab/1.0.1/sha256__e0508b2d0215c2157c1224bfa6ef949c4e7e9dc9c8e8b86ba7e71532dcc37a51",
    "path": "docker-release-local/pipeline-lab/1.0.1/sha256__95e67d9a68c49a4851abf3fb57c4ce47e2062edebb16dd0a4bd711b40f37a13b",
    "path": "docker-release-local/pipeline-lab/1.0.1/sha256__7fbbe4d7a1bbb2a24b863874b3b9e4bcecca018e8f7ae9324d6e0e9432355b06",
    "path": "docker-release-local/pipeline-lab/1.0.1/manifest.json",
```

![Кэш GHCR в Artifactory](screenshots/21-cache.jpg)

![Теги в release после копирования](screenshots/22-release.jpg)

### 7. Проверка отката

В 0.3.0 у ответа / появился атрибут api_revision. Для отката скрипт переключил Compose на существующий образ 0.2.0 из docker-release-local. Сборка и изменение исходного кода не выполнялись.

```powershell
.\deploy.ps1 -Version 0.3.0 -Promote
.\deploy.ps1 -Version 0.2.0
```


```text
pipeline-lab-students-app-1   localhost:8081/docker-release-local/pipeline-lab:0.3.0   "python -m flask --a…"   app       4 seconds ago   Up Less than a second   127.0.0.1:8080->8000/tcp
{"status":"ok"}
{"api_revision":2,"service":"demo-app","version":"0.3.0"}
Elapsed seconds: 9,00
pipeline-lab-students-app-1   localhost:8081/docker-release-local/pipeline-lab:0.2.0   "python -m flask --a…"   app       4 seconds ago   Up Less than a second   127.0.0.1:8080->8000/tcp
{"status":"ok"}
{"service":"demo-app","version":"0.2.0"}
Elapsed seconds: 5,19
```

CI для v0.3.0 занял 1 мин 29 с. Проверка staging, promotion и деплой с прогретым кэшем заняли ещё 9,00 с. Откат из release занял 5,19 с, включая pull и проверку обоих HTTP-ответов. Повторная сборка на сервере заняла бы дополнительное время и могла бы подтянуть другие версии зависимостей. Тег latest меняется при публикации. Для отката нужны сохранённые версии с запретом перезаписи или digest.

### 8. Релизный цикл

Ветка main и релизы собраны GitHub Actions. Сборка использует один и тот же исходный код 4d219c8 для версий 0.3.0, 1.0.0 и 1.0.1. APP_VERSION берётся из имени тега. Тег sha-4d219c8… общий для этих сборок, поэтому проверка запускалась последовательно. Для переключения версий использованы семантические теги.

![Остался один рабочий workflow](screenshots/19-workflows.jpg)
![Файл исключений без подавленных CVE](screenshots/19-tree.jpg)
![Проверки main и тегов](screenshots/19-actions.jpg)
![Опубликованные версии пакета](screenshots/19-ghcr.jpg)

| Операция | Ответ / | /health | Время с проверками |
|---|---|---|---:|
| Promotion и деплой 1.0.0 | 1.0.0 | ok | 9,01 с |
| Promotion и деплой 1.0.1 | 1.0.1 | ok | 9,09 с |
| Откат на 1.0.0 | 1.0.0 | ok | 5,15 с |

```powershell
.\deploy.ps1 -Version 1.0.0 -Promote
.\deploy.ps1 -Version 1.0.1 -Promote
.\deploy.ps1 -Version 1.0.0
```

После публикации обеих версий для повторного показа достаточно запускать deploy.ps1 с нужной версией без -Promote. Ниже приведены [выдержки из журналов](rollout.txt) с результатами обеих проверок отката.

![Вывод deploy.ps1 и замеры времени](screenshots/23-rollback.jpg)

## Журнал запусков

| Шаг | GitHub Actions | Результат |
|---|---|---|
| 05 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51126420407) | success |
| 06 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51126806490) | success |
| 07 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51127257712) | success |
| v0.1.0 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51127487395) | success |
| 08 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51127704892) | failure |
| 09 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128020007) | success |
| 10 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128354958) | success |
| 11 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128571712) | success |
| 11 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128572011) | failure |
| 12 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128917842) | success |
| 12 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51128917244) | failure |
| 13 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51129269770) | success |
| 13 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51129269957) | success |
| 14 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51129730095) | success |
| 15 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51130094831) | success |
| 16 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51130561200) | failure |
| 17 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51131075650) | success |
| 18 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51131484187) | success |
| v0.2.0 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51131952855) | success |
| 19 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51132379726) | success |
| v0.3.0 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51132854963) | success |
| v1.0.0 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51133279909) | success |
| v1.0.1 | [Открыть запуск](https://github.com/KOBRIjK/pipeline-lab-students/actions/runs/51133653338) | success |
