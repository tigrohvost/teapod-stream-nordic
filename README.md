# Teapod Stream Nordic

> Оригинальный проект: [Wendor/teapod-stream](https://github.com/Wendor/teapod-stream)

[![Build APK](https://github.com/tigrohvost/teapod-stream-nordic/actions/workflows/build.yml/badge.svg)](https://github.com/tigrohvost/teapod-stream-nordic/actions/workflows/build.yml)
[![Последний релиз](https://img.shields.io/github/v/release/tigrohvost/teapod-stream-nordic?style=for-the-badge&labelColor=2E3440&color=A3BE8C&label=%D1%81%D0%BA%D0%B0%D1%87%D0%B0%D1%82%D1%8C%20APK)](https://github.com/tigrohvost/teapod-stream-nordic/releases/latest)
[![Fork: teapod-stream](https://img.shields.io/badge/upstream-Wendor%2Fteapod--stream-88C0D0?style=for-the-badge&labelColor=2E3440)](https://github.com/Wendor/teapod-stream)
[![Flutter 3.41.9](https://img.shields.io/badge/Flutter-3.41.9-81A1C1?style=for-the-badge&labelColor=2E3440&logo=flutter)](https://flutter.dev/)
[![Android 10+](https://img.shields.io/badge/Android-10%2B-A3BE8C?style=for-the-badge&labelColor=2E3440&logo=android)](https://developer.android.com/)
[![Xray Core](https://img.shields.io/badge/Xray-core-B48EAD?style=for-the-badge&labelColor=2E3440)](https://github.com/XTLS/Xray-core)
[![License: MIT](https://img.shields.io/badge/License-MIT-EBCB8B?style=for-the-badge&labelColor=2E3440)](./LICENSE)

Современный Android VPN-клиент на Flutter с ядром Xray, поддержкой TUN-режима, split tunneling, подписок, QR-импорта и визуальным оформлением в палитре Nord.

<p align="center">
  <img src="screen1.png" alt="Teapod Stream Nordic — главный экран" width="280" />
  <img src="screen2.png" alt="Teapod Stream Nordic — экран состояния" width="280" />
</p>

## Ветка для телефона · 1.6.19-phone

При потере Wi-Fi клиент переходит на доступную мобильную сеть. Когда Wi-Fi вернётся, клиент дождётся проверки сети Android. Если связи нет, на экране остаётся «Восстановление». Возврат сети запускает тот же профиль автоматически. Кнопка отмены прерывает ожидание. Уже открытые приложения могут повторить свои запросы после переподключения.

Главный экран помещает версию, журнал и график в одном окне. Если после импорта или нового замера AUTO сервер изменился, строки «Сейчас» и «Выбран» показывают разницу. Нажмите «Применить», чтобы проверить выбор и переключиться. «Проверить IP» повторяет запрос адреса без переподключения.

[Изменения, ограничения и проверка APK](docs/phone-review-20261226.md)

## Зачем этот форк

`teapod-stream-nordic` сохраняет архитектуру и совместимость оригинального клиента, но делает повседневное использование приятнее:

- обновляет интерфейс в стиле Nord без тяжёлой визуальной перегрузки;
- улучшает главный экран и сценарий включения VPN;
- оставляет совместимость с Xray-конфигами и подписками upstream-проекта;
- сохраняет понятную структуру проекта для дальнейшей доработки;
- добавляет более аккуратную документацию для обычных пользователей и разработчиков.

Если вам нужен первоисточник, история архитектурных решений и базовые релизы, начинайте с upstream-репозитория: [Wendor/teapod-stream](https://github.com/Wendor/teapod-stream).

## Что умеет приложение

| Возможность | Для пользователя | Статус |
| --- | --- | --- |
| VLESS / VMess / Trojan / Shadowsocks / Hysteria2 | Подключение к разным типам серверов | `есть` |
| TCP / WS / gRPC / HTTP/2 / QUIC / xHTTP | Работа с разными транспортами | `есть` |
| Полный VPN через Android `VpnService` | Весь трафик устройства идёт через туннель | `есть` |
| Proxy-only режим | Локальный SOCKS5 без полного VPN | `есть` |
| Split tunneling | Выбор, какие приложения идут через туннель | `есть` |
| Импорт по URL, QR и deeplink | Быстрое добавление конфигов и подписок | `есть` |
| Проверка скорости, трафика и IP | Визуальный контроль состояния соединения | `есть` |
| Встроенная Nord-тема | Более чистый и цельный внешний вид | `есть` |

## Экспериментальный двухсерверный режим

Управляемый профиль может подключать Naive и VLESS/XHTTP одновременно и собирать трафик на общем сервере. Режим работает через обычный Android VPN, поддерживает TCP/UDP и восстанавливает отдельный путь без пересоздания всей VPN-сессии. Доступность каждого пути видна в журнале подключения. Нужны совместимый сервер сборки и выданный для него профиль; обычные VLESS-профили автоматически в двухсерверные не преобразуются.

Описание конфигурации, сборки и ограничений: [native/README.md](native/README.md).

## Скачать

**[→ Последний релиз](https://github.com/tigrohvost/teapod-stream-nordic/releases/latest)** — там всегда лежит свежий подписанный APK, собранный GitHub Actions.

Прямые ссылки — всегда отдают APK из последнего релиза:

| Устройство | APK |
| --- | --- |
| Почти любой современный Android-телефон (`arm64-v8a`) | [teapod-stream-arm64-v8a.apk](https://github.com/tigrohvost/teapod-stream-nordic/releases/latest/download/teapod-stream-arm64-v8a.apk) |
| Старые 32-битные устройства (`armeabi-v7a`) | [teapod-stream-armeabi-v7a.apk](https://github.com/tigrohvost/teapod-stream-nordic/releases/latest/download/teapod-stream-armeabi-v7a.apk) |
| Эмуляторы и Android-x86 (`x86_64`) | [teapod-stream-x86_64.apk](https://github.com/tigrohvost/teapod-stream-nordic/releases/latest/download/teapod-stream-x86_64.apk) |

К каждому релизу приложен и архив с символами обфускации (`teapod-stream-symbols-<версия>.zip`) — он нужен только для разбора крешей, устанавливать его не надо.

Не уверены в архитектуре — берите `arm64-v8a`. Дальше приложение обновляется само: `Настройки → Обновления` тянет новый релиз отсюда же.

Все релизы подписаны одним ключом (SHA-256 `05:A8:E6:93:0D:30:2C:FE:D4:81:7B:23:93:0E:6D:EA:C7:7B:39:9D:BA:A9:B5:32:18:D0:8A:DF:97:C1:A4:07`), поэтому новая версия ставится поверх старой без удаления данных.

## Быстрый старт для обычного пользователя

1. Установите APK на Android-устройство.
2. Импортируйте конфиг или подписку по ссылке, QR-коду или deeplink.
3. Выберите профиль в списке серверов.
4. Нажмите главную кнопку с опоссумом.
5. Подтвердите системный запрос Android на создание VPN-подключения.
6. Дождитесь статуса подключения и проверьте скорость, IP и маршрут трафика.

## Скриншоты

| Главный экран | Экран состояния |
| --- | --- |
| ![Главный экран](screen1.png) | ![Экран состояния](screen2.png) |

## Как это работает

Снаружи приложение выглядит как аккуратный VPN-клиент, но внутри оно разделено на несколько независимых слоёв. Это упрощает поддержку и делает поведение более предсказуемым.

### Пользовательский сценарий

Когда вы нажимаете кнопку подключения, приложение делает следующее:

1. берёт выбранный профиль и собирает Xray-конфиг;
2. передаёт его из Flutter UI в Android-часть через `MethodChannel`;
3. запускает `XrayVpnService`;
4. поднимает локальный SOCKS5-интерфейс для `xray-core`;
5. при полном VPN-режиме создаёт TUN через `android.net.VpnService`;
6. соединяет TUN с мостом `teapod-tun2socks`;
7. отправляет трафик в `xray-core`, который уже работает с удалённым сервером.

### Поток трафика в полном VPN-режиме

```text
[Приложения Android]
         ↓
[TUN / VpnService]
         ↓
[teapod-tun2socks]
         ↓
[SOCKS5 127.0.0.1:<port>]
         ↓
[xray-core]
         ↓
[Удалённый VPN / proxy сервер]
```

### Если включён режим proxy-only

В этом сценарии TUN не поднимается. Приложение работает как локальный прокси:

```text
[Клиентское приложение]
         ↓
[SOCKS5 127.0.0.1:<port>]
         ↓
[xray-core]
         ↓
[Удалённый сервер]
```

### Как работают split tunneling, DNS и маршрутизация

- split tunneling использует Android UID-потоки и правила включения/исключения приложений;
- DNS можно направлять через туннель или обходной маршрут в зависимости от настроек;
- для маршрутизации применяются `geoip.dat`, `geosite.dat`, пользовательские домены и пресеты правил;
- подписки загружаются по URL, затем декодируются как base64 или plain text и разбираются построчно как URI-конфиги.

## Архитектура проекта

### Основные слои

- `lib/ui/*` — экраны, виджеты, тема и пользовательские сценарии;
- `lib/providers/*` — состояние приложения на Riverpod;
- `lib/core/services/*` — storage, подписки, deeplink, обновления и служебная логика;
- `lib/protocols/xray/*` — сборка и парсинг Xray-конфигов;
- `android/app/src/main/kotlin/*` — Android-сервисы, foreground service, каналы связи и системная интеграция.

### Нативный сетевой стек

- `xray-core` — маршрутизация, транспорты и протоколы;
- `teapod-tun2socks` — мост между TUN и локальным SOCKS5;
- `teapod-core` — Android AAR, объединяющий нативные VPN-компоненты.

## Чем форк отличается от оригинала

### Интерфейс

- системный размер текста, переносы на узких экранах и прокручиваемая форма импорта при открытой клавиатуре;
- более контрастные подписи в тёмной теме; Inter Tight и JetBrains Mono включены в APK и доступны без сети;
- Nord-цветовая схема и более цельные визуальные акценты;
- кастомная круглая кнопка с изображением опоссума на главном экране;
- локальные улучшения читаемости UI и отдельных пользовательских сценариев;
- переработанная документация, ориентированная не только на разработчика, но и на конечного пользователя.

### Безопасность и приватность

- Обновление проверяет размер APK и SHA-256 из метаданных GitHub до установки; ошибочный ответ докачки не считается готовым файлом. После выдачи разрешения Android скачанный APK остаётся доступен для повторной установки.
- **Удалён экспортируемый broadcast-ресивер `VpnCommandReceiver`** (`com.teapodstream.CONNECT` / `.DISCONNECT`). В upstream любое приложение на устройстве может включать и выключать VPN без подтверждения пользователя; в форке эта поверхность атаки убрана (ценой потери интеграции с Tasker/MacroDroid).
- **Имя пользователя SOCKS5 не пишется в логи** — в журнале остаётся только факт наличия авторизации (`auth=true/false`), а не сами учётные данные.
- Встроенное автообновление скачивает релизы из этого репозитория, а не из upstream: APK форка подписаны собственным ключом, и «обновление» на upstream-сборку не встало бы поверх установленного приложения.

### Надёжность соединения

- **Проверка «жив ли интернет» опрашивает несколько резолверов** (`8.8.8.8`, `1.1.1.1`, `77.88.8.8`) с запоминанием последнего ответившего, а не только Google DNS. В сетях, где `8.8.8.8` заблокирован, upstream-логика навсегда считает, что физической сети нет, и подавляет автопереподключение.
- **Heartbeat-монитор вынесен в отдельный класс `HeartbeatMonitor`** с JVM-юнит-тестами SOCKS5-проб и логики переподключения (в upstream вся логика живёт внутри `XrayVpnService` и не тестируется). Поведенческие улучшения upstream (например, отмена ложного реконнекта, когда пробы падают, а трафик через TUN реально идёт) в него перенесены.
- **`allowIcmp` по умолчанию `true`** при восстановлении параметров соединения: после рестарта сервиса через CONNECT_QUICK ping продолжает работать у установок, сохранённых до появления этой настройки (в upstream — `false`, и ICMP молча отваливается).
- Отложенная проверка обновлений использует отменяемый `Timer` и снимается в `dispose()` — колбэк не срабатывает после ухода с экрана.

### Сборка

- `vpn_helper` собирается как C (`vpn_helper.c`), а не C++;
- отключён Jetifier: support-library зависимостей не осталось, а джетификация удваивала кэш Gradle-трансформаций (включая ~170 МБ Flutter-движка);
- release-сборка подписывается ключом из `android/key.properties` (файл не хранится в репозитории);
- `pubspec.lock` хранится в репозитории (upstream его игнорирует): сборка на CI должна получать те же версии зависимостей, что и локальная;
- тулчейн, ядро `teapod-core` и geodata закреплены по версии и SHA-256 в `dependencies.lock.json`;
- сборка и публикация релизов идут через GitHub Actions; новое ядро `teapod-core` только предлагается как кандидат и принимается вручную.

Функциональность конфигов, подписок и протоколов идентична upstream: форк регулярно вливает изменения оригинала (текущая база — v1.6.0).

## Сборка

### Требования

Точные версии закреплены в [`dependencies.lock.json`](dependencies.lock.json); `build.sh` и CI сверяют с ним окружение и с другими версиями не работают.

- Flutter SDK ровно `3.41.9` (Dart берётся из него) — в `PATH`
- JDK `17`, например [Temurin](https://adoptium.net/temurin/releases/?version=17) — через `JAVA_HOME`
- Android SDK (`ANDROID_HOME`), NDK `28.2.13676358`, CMake `3.22.1`
- Python `3.11+` — для скриптов в `tools/`
- Android `minSdk 29+`

### Быстрые команды

```bash
# Скачать ядро и geodata и проверить их по SHA-256
./build.sh binaries

# Собрать debug APK
./build.sh debug

# Собрать release APK (split per ABI; нужен android/key.properties)
./build.sh release

# Опубликовать релиз: CI соберёт ровно запушенный коммит
./build.sh push        # или pushpre — pre-release
```

Локальный `release` можно собирать и из незакоммиченного дерева, но такой APK помечается как «dirty» и не публикуется. Опубликовать можно только сборку CI из чистого запушенного коммита.

### Закреплённые зависимости

`dependencies.lock.json` — единственный источник версий: тулчейн (Flutter, JDK, NDK, CMake, Gradle, AGP, Kotlin) и бинарные входы с точным URL, размером и SHA-256 — `teapod-core.aar` из [Wendor/teapod-core](https://github.com/Wendor/teapod-core), `geoip.dat` и `geosite.dat` из [Loyalsoldier/v2ray-rules-dat](https://github.com/Loyalsoldier/v2ray-rules-dat). `tools/dependencies.py` скачивает и проверяет их. Файл, не совпадающий с lock (например, после обновления), перекачивается заново, а не используется.

Обновление:

```bash
python3 tools/dependencies.py bump-geodata             # последний релиз geodata
python3 tools/dependencies.py bump-core --tag v1.1.16   # конкретное ядро
./build.sh binaries                                     # скачать и проверить новые файлы
```

Дальше — тесты (для ядра ещё и проверка на устройстве) и коммит `dependencies.lock.json`.

### Где искать APK

После release-сборки артефакты находятся в каталоге:

```text
build/app/outputs/flutter-apk/
```

Обычно формируются APK для:

- `arm64-v8a`
- `armeabi-v7a`
- `x86_64`

> Важно: для публичного релиза стоит использовать собственный release keystore, даже если локальная сборка проходит с текущей конфигурацией проекта.

### Автосборка в GitHub Actions

Workflow: [`.github/workflows/build.yml`](.github/workflows/build.yml).

Что делает:

- `analyze` — `flutter analyze`, `flutter test` и тесты скриптов `tools/` на каждый push и pull request;
- `build` — release APK (split per ABI, с обфускацией) с именами без версии (`teapod-stream-<abi>.apk`), чтобы ссылки `/releases/latest/download/...` не протухали; берёт тулчейн, `teapod-core.aar` и geodata ровно тех версий и хешей, что в `dependencies.lock.json`.
- анализ и сборка используют один и тот же коммит и `pubspec.lock`; после сборки выполняются JVM-тесты VPN и проверка каждого APK: подпись, package ID, версия, ABI, наличие ядра, geodata и шрифтов;
- вместе с APK сохраняются `SHA256SUMS` и `release-manifest.json`: коммит исходников, версия ядра, сертификат и хеши файлов. Тег релиза должен указывать на собранный коммит. Публикация проверяет прежний сертификат подписи для обновления без удаления данных.

Когда запускается:

| Событие | Результат |
| --- | --- |
| push в `master`, pull request | APK как artifact запуска (90 дней) |
| push тега `v*` | GitHub Release с APK для всех ABI |
| ручной запуск (`Run workflow`) | APK как artifact; с опцией `publish_release` — ещё и релиз `v<версия из pubspec>` |

Тег обязан совпадать с версией в `pubspec.yaml` (`v1.6.1` ↔ `version: 1.6.1+10601`), иначе сборка падает. Тег с дефисом (`v1.6.1-beta1`) публикуется как pre-release — такие сборки видит только канал `beta` во встроенном апдейтере.

Публикация идёт через черновик ([`tools/publish_release.py`](tools/publish_release.py)):

1. APK ещё раз проверяются: релизный сертификат, версия, чистое дерево, совпадение ядра и geodata с lock;
2. создаётся draft-релиз на точный собранный коммит, в него догружаются недостающие файлы — APK, `SHA256SUMS`, `release-manifest.json` и воспроизводимый архив отладочных символов;
3. релиз становится видимым только после того, как хеши всего загруженного набора совпали с собранными.

Повторный запуск продолжает тот же черновик и ничего не перезаписывает. Если черновик собран из другого коммита или опубликованный релиз отличается по содержимому, публикация останавливается с ошибкой.

### Новое ядро teapod-core

Workflow: [`.github/workflows/watch-core.yml`](.github/workflows/watch-core.yml). Раз в 6 часов (и по кнопке `Run workflow`) сверяет последний релиз [Wendor/teapod-core](https://github.com/Wendor/teapod-core) с ядром в `dependencies.lock.json`.

Новое ядро автоматически не принимается и не выпускается: в сводке запуска появляется кандидат, а `candidate-dependencies.lock.json` прикладывается artifact'ом `core-candidate`. Чтобы принять ядро, выполни `python3 tools/dependencies.py bump-core --tag <тег>`, прогони тесты, проверь на устройстве и выпусти релиз обычным путём.

Нюансы:

- кандидат создаётся, только если GitHub публикует SHA-256 ассета;
- GitHub отключает `schedule` в репозиториях без активности 60 дней, тогда достаточно один раз нажать `Run workflow`.

### Секреты для подписи

Без секретов APK подписывается debug-ключом (такой APK не встанет поверх установленного и ломает встроенный апдейтер), поэтому публикация релиза без keystore намеренно завершается ошибкой.

Нужные секреты репозитория (`Settings → Secrets and variables → Actions`):

| Секрет | Значение |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | keystore `.jks` в base64 |
| `ANDROID_KEYSTORE_PASSWORD` | `storePassword` из `android/key.properties` |
| `ANDROID_KEY_ALIAS` | `keyAlias` (лучше положить в `Variables`, а не в `Secrets`: это не секрет, а маскировка секретов прячет это слово во всех логах) |
| `ANDROID_KEY_PASSWORD` | `keyPassword` |

```bash
gh secret set ANDROID_KEYSTORE_BASE64 < <(base64 -w0 /path/to/release.jks)
gh secret set ANDROID_KEYSTORE_PASSWORD
gh secret set ANDROID_KEY_ALIAS
gh secret set ANDROID_KEY_PASSWORD
```

## Используемое ПО и библиотеки

### Базовая платформа

- [Flutter](https://flutter.dev/) — UI и кроссплатформенная оболочка
- [Dart](https://dart.dev/) — основной язык клиентской части
- Android `VpnService` — системный API для VPN/TUN
- [Kotlin](https://kotlinlang.org/) — Android-слой
- [Gradle](https://gradle.org/) — сборка Android-части
- [CMake](https://cmake.org/) — сборка нативных компонентов
- [Java 17](https://openjdk.org/) — toolchain проекта

### Сетевые и VPN-компоненты

- [Xray-core](https://github.com/XTLS/Xray-core) — маршрутизация, транспорты, прокси-протоколы
- [teapod-core](https://github.com/Wendor/teapod-core) — Android AAR-обёртка для Xray/TUN-компонентов
- [teapod-tun2socks](https://github.com/Wendor/teapod-tun2socks) — мост TUN → SOCKS5
- [v2ray-rules-dat / Loyalsoldier](https://github.com/Loyalsoldier/v2ray-rules-dat) — `geoip.dat` и `geosite.dat`

### Flutter и Dart пакеты

- [`flutter_riverpod`](https://pub.dev/packages/flutter_riverpod) — управление состоянием
- [`shared_preferences`](https://pub.dev/packages/shared_preferences) — простые локальные настройки
- [`flutter_secure_storage`](https://pub.dev/packages/flutter_secure_storage) — защищённое хранение чувствительных данных
- [`share_plus`](https://pub.dev/packages/share_plus) — системный обмен данными
- [`mobile_scanner`](https://pub.dev/packages/mobile_scanner) — QR-сканирование
- [`http`](https://pub.dev/packages/http) — сетевые запросы
- [`uuid`](https://pub.dev/packages/uuid) — генерация идентификаторов
- [`intl`](https://pub.dev/packages/intl) — локализация и форматирование
- [`fl_chart`](https://pub.dev/packages/fl_chart) — графики скорости и трафика
- [`google_fonts`](https://pub.dev/packages/google_fonts) — шрифты интерфейса
- [`permission_handler`](https://pub.dev/packages/permission_handler) — системные разрешения
- [`package_info_plus`](https://pub.dev/packages/package_info_plus) — версия и метаданные сборки
- [`url_launcher_android`](https://pub.dev/packages/url_launcher_android) — Android-реализация открытия ссылок
- [`url_launcher`](https://pub.dev/packages/url_launcher) — запуск внешних URL
- [`path_provider`](https://pub.dev/packages/path_provider) — системные директории
- [`socks5_proxy`](https://pub.dev/packages/socks5_proxy) — работа через локальный SOCKS5

### Dev-инструменты

- [`flutter_test`](https://api.flutter.dev/flutter/flutter_test/flutter_test-library.html) — тесты
- [`flutter_lints`](https://pub.dev/packages/flutter_lints) — правила качества кода
- [`flutter_launcher_icons`](https://pub.dev/packages/flutter_launcher_icons) — генерация иконок приложения

## Благодарности

Этот форк существует благодаря работе upstream-авторов и экосистемы open source.

Отдельное спасибо:

- автору и участникам [Wendor/teapod-stream](https://github.com/Wendor/teapod-stream);
- авторам [Xray-core](https://github.com/XTLS/Xray-core);
- авторам [teapod-core](https://github.com/Wendor/teapod-core);
- авторам [teapod-tun2socks](https://github.com/Wendor/teapod-tun2socks);
- авторам [v2ray-rules-dat](https://github.com/Loyalsoldier/v2ray-rules-dat);
- команде [Flutter](https://flutter.dev/);
- авторам всех подключённых пакетов из `pub.dev`.

Если вы развиваете этот форк публично, корректно указывать ссылку и на этот репозиторий, и на исходный upstream-проект.

## Лицензия

Этот репозиторий распространяется по лицензии [MIT](./LICENSE).

Лицензии сторонних компонентов смотрите в их исходных репозиториях и на страницах соответствующих пакетов. Если нужен юридически строгий пакет уведомлений для дистрибуции, имеет смысл дополнительно подготовить `THIRD_PARTY_NOTICES.md`.
