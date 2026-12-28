# Runbook: відновлення з бекапу (RestoreTestFailed, втрата даних)

`k` означає `kubectl --context k3d-dsogrowth`. Перед будь-яким видаленням зафіксувати стан (`k -n openmrs get all,pvc,mariadb -o yaml > /tmp/state.yaml`).

## Restore-тест не пройшов
```
k -n openmrs logs job/<restore-test-...>
make backup-test
```
Лог показує, на якому кроці збій: немає `lastRecoverableTime` (архів binlog не працює), відновлення не дійшло до
`BinlogsReplayed`, або кількість рядків не збігається. Будь-яке з цього означає, що бекап зараз не можна вважати робочим.

## Відновлення БД на момент часу (PITR)
1. Визначити час до інциденту (UTC), не пізніше `lastRecoverableTime`:
   `k -n openmrs get pointintimerecovery openmrs-db -o jsonpath='{.status.lastRecoverableTime}'`.
2. Зупинити запис: `k -n openmrs scale deploy/backend --replicas=0`.
3. Створити новий інстанс з PITR (як у `apps/openmrs/base/db/restore-test.sh`): `bootstrapFrom.pointInTimeRecoveryRef`
   і `targetRecoveryTime`, реплікація увімкнена, 2 репліки. Дочекатись умови `BinlogsReplayed`, не лише `Ready`.
4. Звірити `SELECT COUNT(*) FROM openmrs.patient` і останні записи з очікуваними.
5. Перемкнути backend на новий інстанс (`OMRS_DB_HOSTNAME` = `<новий>-primary`) через PR, або відновити поверх
   `openmrs-db` після погодження. Старий інстанс не видаляти до перевірки.
6. `k -n openmrs scale deploy/backend --replicas=1`, `make test-app`.

## Відновлення тому /openmrs/data (Velero)
```
k -n velero get backups.velero.io
k -n openmrs scale deploy/backend --replicas=0
k -n openmrs delete pvc openmrs-data     # лише якщо том втрачено або пошкоджено
k -n velero create -f - <<'Y'
apiVersion: velero.io/v1
kind: Restore
metadata: { generateName: openmrs-data-, namespace: velero }
spec:
  backupName: <ім'я бекапу>
  includedResources: [persistentvolumeclaims, persistentvolumes, pods]
  labelSelector: { matchLabels: { app.kubernetes.io/name: openmrs-backend } }
Y
```
Velero відновлює дані тому через тимчасовий под; після `Completed` повернути Deployment (Argo sync) і перевірити `make test-app`.
Виміряні RTO/RPO: `docs/reports/stage-8.md`.
