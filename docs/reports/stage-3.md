# Звіт етапу 3: БД і сховище

Дата: 2026-12-28. Коміти: `d33464f` і наступний (Velero, звіт).

## Що піднято
| Компонент | Версія | Простір імен |
|---|---|---|
| Garage (S3 бекапів), TLS-проксі nginx | 2.6.0 | garage |
| mariadb-operator | 26.10.2 | mariadb-operator |
| MariaDB primary + 1 репліка, PITR | 10.11.7 | openmrs |
| Velero + плагін AWS, Kopia | 1.18.2 / 1.14.5 | velero |

БД, користувачі, бекапи, канарка і restore-тест лежать у `apps/openmrs/` і синхронізуються Argo CD (Application `openmrs-prod`, ручна синхронізація; перший sync робить `make up`). Argo перейняв ресурси: `tracking-id openmrs-prod:k8s.mariadb.com/MariaDB:openmrs/openmrs-db`, стан `Synced/Healthy`, ревізія `d33464f`.

Рішення: [ADR-0006](../adr/0006-database.md), [ADR-0007](../adr/0007-backup-storage.md).

## Перевірки з виводом
`make down` + `make up` з нуля (код етапу 2): `rc=0 seconds=505`, далі `make test` повністю зелений.

Restore-тест БД (`make backup-test`, CronJob `restore-test`):
```
ціль відновлення: 2026-12-28T14:05:00Z (останній повний бекап: 2026-12-28T13:39:42Z)
OK    канарка dr_canary.marker: відновлено 8 рядків, у першоджерелі до того ж id 8, останній запис 2026-12-28T14:00:00Z
SKIP  openmrs.patient: таблиці ще немає (OpenMRS не розгорнуто)
OK    binlog відтворено: останній рядок канарки (2026-12-28T14:00:00Z) новіший за повний бекап
RTO (створення інстансу до BinlogsReplayed і Ready): 56s
RPO (зараз мінус останній відновлений рядок канарки): 467s; канарка пише і закриває binlog раз на 300s
OK: restore-тест пройдено
```
Шифрування бекапу в Garage: GET об'єкта `physical/physicalbackup-20261228133942.xb.bz2` без ключа SSE-C повертає `400 InvalidRequest`; TLS до Garage `Verify return code: 0 (ok)`.

Velero (`scripts/test-velero.sh`):
```
до бекапу: sha256 8d4f273cc3665f853d129421c1943672793c162d44a1dce4cef9615f5d140681
PodVolumeBackup data: Completed, 1048576 байт
простір імен velero-test видалено разом з PVC
після відновлення: sha256 8d4f273cc3665f853d129421c1943672793c162d44a1dce4cef9615f5d140681
OK: том відновлено з Velero без змін
```

## Не перевірено
- `make up` з нуля разом з етапом 3 (компоненти ставились поверх живого кластера; кілька виправлень зроблено по ходу). Буде на приймальному прогоні.
- Failover MariaDB (етап 8) і будь-які заяви про HA.
- Ротація пароля БД через OpenBao і оператор (мітка watch стоїть, сценарій не проганявся).
- Restore-тест на даних OpenMRS (`openmrs.patient`): після етапу 4.
- Restore Velero в інший кластер і відновлення при втраті самого Garage.

## Відомі прогалини
- Garage на тому ж диску, один вузол, без Object Lock: бекапи зникають з кластером і можуть бути стерті тими ж ключами (імітація, ADR-0007).
- mariadb-backup працює від root оператора; окремого користувача бекапу немає.
- Простір імен velero: PSA privileged і виняток з Kyverno (node-agent з hostPath від root).
- Користувач `canary` має глобальний RELOAD заради `FLUSH BINARY LOGS`.
- Restore-тест має `pods/exec` у поди БД (обмежено resourceNames).
- Після `make down` образи завантажуються наново (8,5 хв на старт); кешу реєстру немає.

## Пастки цього етапу
- PITR у mariadb-operator лише з реплікацією (і для цілі відновлення, мінімум 2 репліки); `Ready` настає раніше за `BinlogsReplayed`.
- Агент архівує лише закриті binlog; без періодичного `FLUSH BINARY LOGS` RPO при малому трафіку необмежений.
- Garage відмовляється читати секрети з Secret-тому (вимагає 0600 і свого власника): секрети через env.
- `kubectl get backup` у кластері з mariadb-operator резолвиться в `backups.k8s.mariadb.com`; для Velero потрібні повні імена.
- Velero з read-only root FS потребує emptyDir для `/udmrepo` і `/.cache` (HOME=/ для uid 65532).
- Kyverno відхилив перший запуск PhysicalBackup, і оператор вважав immediate-бекап виконаним; наступний лише за розкладом.
- `wait` у trap повертає 143 від убитого port-forward і під `set -e` стає кодом виходу скрипта.
