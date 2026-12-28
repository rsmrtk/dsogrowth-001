# Runbook: бекапи застаріли (MariaDBPhysicalBackupStale, DRCanaryStale, VeleroBackupStale)

`k` означає `kubectl --context k3d-dsogrowth`.

## Повний бекап MariaDB (PhysicalBackup, кожні 6 год)
```
k -n openmrs get physicalbackup openmrs-db -o yaml | grep -A10 status
k -n openmrs get jobs --sort-by=.metadata.creationTimestamp | grep openmrs-db | tail -3
k -n openmrs get events | grep -iE 'backup|denied' | tail
```
- Відмова Kyverno: задача не відповідає політиці (див. ADR-0011); оператор вважає immediate-бекап виконаним, наступний буде за розкладом.
- Помилка S3: Garage (`k -n garage get pods`, `k -n garage logs garage-0 -c garage`), ключі в OpenBao `openmrs/s3-backup`.
- Позаплановий бекап: видалити і застосувати ресурс через Argo (sync `openmrs-prod`) — `immediate: true` запустить його.

## Канарка DR (кожні 5 хв)
```
k -n openmrs get cronjob dr-canary; k -n openmrs get jobs | grep dr-canary | tail -3
k -n openmrs logs job/<остання>
```
Без канарки binlog при малому трафіку не закривається, RPO росте до годин (ADR-0006).

## Velero (щодня 02:30)
```
k -n velero get backups.velero.io --sort-by=.metadata.creationTimestamp | tail -3
k -n velero get backupstoragelocation default
k -n velero logs deploy/velero | grep -i error | tail
```
Ручний запуск: `k -n velero create -f - <<<'{"apiVersion":"velero.io/v1","kind":"Backup","metadata":{"generateName":"openmrs-data-manual-","namespace":"velero"},"spec":{"includedNamespaces":["openmrs"],"excludedResources":["secrets"]}}'`
