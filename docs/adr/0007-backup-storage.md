# ADR-0007: S3-сховище для бекапів

Статус: прийнято Garage (2026-12-28, етап 3).

## Варіанти
- MinIO: відхилено замовником (community-версію урізали, образи перестали публікуватися).
- Garage 2.6.0: легкий, SigV4, SSE-C. Немає Object Lock і versioning, немає вбудованого TLS.
- SeaweedFS: запасний варіант.

## Рішення
Garage, один вузол, `replication_factor = 1`.
- S3 слухає лише `127.0.0.1` у поді; назовні тільки TLS-проксі nginx на 3443 із сертифікатом від `cluster-internal-ca`. SSE-C без TLS клієнти не приймають, і Garage його так і документує.
- Адмін-API з токеном (з OpenBao); layout, бакети і ключі створює `scripts/garage-bootstrap.sh` через API. Ключі S3 кладуться в OpenBao, споживачі отримують їх через ESO.
- Бакети: `openmrs-db` (префікси `physical/`, `binlog/`, SSE-C), `velero` (репозиторій Kopia, шифрований паролем з OpenBao).
- Velero 1.18.2 + плагін AWS 1.14.5 + Kopia для томів (`/openmrs/data` з етапу 4). Простір імен `velero` має PSA `privileged` і виняток з Kyverno: node-agent читає томи через hostPath від root. Init-контейнер відновлення налаштовано через ConfigMap `fs-restore-action-config` (digest, ресурси, securityContext).

## Перевірено
- `PhysicalBackup` пише в Garage; об'єкт без ключа SSE-C не читається (`400 InvalidRequest`); TLS-ланцюжок валідний.
- Restore з PITR через Garage успішний (ADR-0006).
- Velero: див. звіт етапу 3.

## Ціна
- Без Object Lock бекап можна стерти тими ж обліковими даними. Незмінних бекапів (WORM) локально немає: відома прогалина. У хмарі S3 з Object Lock в окремому акаунті.
- Сховище на тому ж диску, що й кластер, і зникає при `make down`: **імітація** окремого сховища.
- Garage не дає readiness до першого layout (`/health` 503), тому бутстрап чекає Running, а не Ready.
