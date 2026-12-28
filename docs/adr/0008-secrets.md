# ADR-0008: секрети через External Secrets і OpenBao

Статус: прийнято (2026-12-28). Перевірка: етап 2.

## Варіанти
- SOPS + age: просто, але шифровані секрети лежать у Git, ротація потребує коміту, ключ age треба десь тримати.
- External Secrets Operator + OpenBao: секретів у Git немає зовсім, ротація без коміту, аудит доступу.

## Рішення
ESO + OpenBao. Kubernetes auth для ESO, політика OpenBao на кожен namespace. Ротація пароля БД: новий пароль в OpenBao, ESO оновлює Secret, оператор змінює користувача, перезапуск backend. Перевірка: старий пароль не підходить, новий підходить, OpenMRS піднявся.

Окремо: backend пише пароль БД у `/openmrs/data/openmrs-runtime.properties`, тобто на PVC. Ротація має оновлювати і цей файл, а бекап `/openmrs/data` містить секрет. Як startup поводиться з файлом, перевіряємо тестом.

## Реалізація (етап 2)
- OpenBao 2.7.4, один под, сховище pebbledb на PVC, TLS від внутрішнього CA кластера (`cluster-internal-ca`, бо кореневий CA має nameConstraints лише на rsmrtk-camp.online).
- Розпечатування: `seal "static"`, ключ 32 байти. Під час `make up` скрипт один раз генерує його в `~/.config/dsogrowth/bao/seal.key` і передає в кластер Secret-ом `openbao-seal`. Це **імітація** KMS: у хмарі тут `seal "awskms"` (або аналог), і ключ ніколи не лежить поруч із даними.
- Recovery-ключ і root-токен після init лежать у `~/.config/dsogrowth/bao/init.json` (права 600) і в чат чи логи не потрапляють. У проді root-токен відкликають одразу після налаштування, а адміністратори заходять через OIDC.
- ESO 3.0 автентифікується через kubernetes auth з audience `openbao`. Роль прив'язана до SA `external-secrets/external-secrets`, політика `eso-read` дає лише читання `secret/data/platform/*`. ClusterSecretStore `openbao` доступний тільки просторам імен cert-manager і argocd (`spec.conditions`).
- Кореневий CA споживачі в кластері читають з OpenBao (ExternalSecret `cert-manager/root-ca`). Першоджерело лишається файлом на Mac, бо OpenBao зникає разом із кластером при `make down`.
- Пароль облікового запису `ops` в Argo CD генерується один раз у `~/.config/dsogrowth/argocd-ops.pass` (імітація менеджера паролів). В OpenBao лежать пароль і bcrypt, ESO домішує bcrypt в `argocd-secret`.

## Ціна
OpenBao в тому ж кластері, що й споживачі, на одній репліці: падіння пода зупиняє оновлення секретів, хоча вже створені Secret працюють далі. У проді: HA на raft із 3 вузлів або керований менеджер секретів.
