# FuckOS Media Bridge

Компаньон получает задания по USB в `Documents/MediaBridgeJobs/<job_id>`, проверяет
SHA-256 каждого файла, импортирует видео в альбом `FuckOS Upload`, обложки — в
`FuckOS Covers`, фото для аватарок — в `FuckOS Avatars`, затем атомарно создаёт `result.json`.
Можно передать проект только с фотографиями. Фото доступны в общей медиатеке iPhone;
ID в Instagram зависят от текущего порядка всей медиатеки.

Автоматические задания с `auto_import: true` импортируются при открытии приложения.
После завершения аккаунта ПК может отправить `cleanup.json`: приложение удаляет
только видео, ID которых записаны в результате собственного импорта, и создаёт
`cleanup_result.json`.

## Сборка через GitHub Actions

1. Загрузить репозиторий на GitHub вместе с каталогами `.github` и `ios`.
2. Открыть `Actions` → `Build Media Bridge IPA` → `Run workflow`.
3. После завершения открыть запуск и скачать артефакт
   `FuckOSMediaBridge-unsigned-ipa`.
4. Внутри находится `FuckOSMediaBridge-1.2.0-4-unsigned.ipa` и файл SHA-256.
5. Подписать IPA используемым сертификатом в DDeStore и установить на iPhone.

Workflow запускается также для pull request с изменениями Media Bridge. Тег
вида `media-bridge-v1.0.0` дополнительно создаёт GitHub Release и прикладывает
IPA к релизу.

Это unsigned IPA: секреты, сертификаты и provisioning profile в GitHub
добавлять не требуется. Bundle ID внутри IPA — `com.fuckos.MediaBridge`.

## Локальная сборка на macOS

1. Установить Xcode 15+ и XcodeGen (`brew install xcodegen`).
2. Выполнить `bash scripts/build-unsigned-ipa.sh` для unsigned IPA либо
   `xcodegen generate` для создания проекта.
3. Для обычной подписанной сборки открыть `FuckOSMediaBridge.xcodeproj`,
   выбрать Team и подключённый iPhone.
4. При первом импорте дать приложению полный доступ к Фото.

Bundle ID должен совпадать с полем в разделе FuckOS «Залив → Публикации».
