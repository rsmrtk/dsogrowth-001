# ADR-0006: MariaDB під mariadb-operator

Статус: прийнято (2026-12-28, етап 3). HA не заявляється до тесту failover на етапі 8.

## Факти
- Upstream: MariaDB 10.11.7, `utf8mb4` / `utf8mb4_general_ci`, драйвер `com.mysql.jdbc.Driver`, `useSSL` не задано.
- Схема core 2.8.10: 121 таблиця зі 123 має первинний ключ; без PK `concept_name_tag_map`, `concept_proposal_tag_map`. MyISAM немає. 62 виклики `UUID()` у Liquibase.
- mariadb-operator 26.10.2: PITR (архів binlog агентом і відтворення) працює **лише в топології асинхронної реплікації**, як для джерела, так і для цільового інстансу при відновленні. Standalone не підтримується. Реплікація вимагає щонайменше 2 реплік. PITR потребує MariaDB 10.8+ (у нас 10.11.7).

## Варіанти
- Galera: таблиці без PK і мультимайстер. Відхилено.
- Один інстанс + бекапи + PITR: з цим оператором неможливо (див. факти). Відхилено.
- Async primary + 1 репліка, `binlog_format=ROW`, PITR: прийнято.

## Рішення
- `MariaDB openmrs-db`: 2 репліки, реплікація з `autoFailover`, anti-affinity, PDB `maxUnavailable: 1`, `binlog_format=ROW`.
- TLS обов'язковий (`tls.required`), сертифікати від `cluster-internal-ca` через cert-manager.
- Користувачі: `openmrs` (ALL лише на `openmrs.*`), `monitoring` (PROCESS, REPLICATION CLIENT, SELECT), `canary` (CREATE/INSERT/SELECT на `dr_canary.*` і RELOAD для `FLUSH BINARY LOGS`). Паролі з OpenBao через ESO, Secret з міткою `k8s.mariadb.com/watch` для ротації.
- Бекап: `PhysicalBackup` (mariadb-backup) кожні 6 год, зберігання 7 днів; `PointInTimeRecovery` архівує binlog. Обидва в Garage через TLS із SSE-C.
- Канарка `dr-canary` раз на 5 хв пише рядок і закриває binlog. Агент архівує лише закриті файли (цикл близько 10 хв), а при малому трафіку файл до `max_binlog_size` (1 ГБ) не закривається годинами.
- Restore-тест (`restore-test`, щотижня і `make backup-test`): відновлює з PITR у порожній інстанс, звіряє канарку і `openmrs.patient` рядок у рядок з першоджерелом, міряє RTO і RPO, прибирає за собою.
- Pod-и, init-контейнер і агент оператора, задачі бекапу проходять політику Kyverno: образи за digest, ресурси, non-root, read-only root FS, drop ALL.

## Виміряно (етап 3, порожня БД без OpenMRS)
- Повний бекап: 7 с, 576 КБ.
- Restore з PITR до `BinlogsReplayed`: RTO 56 с; відновлено 8 з 8 рядків канарки; RPO 467 с.
- Ціль RPO з канаркою: не більше 15 хв (5 хв ротації плюс цикл архівації). Перевіряється на етапі 8 з даними OpenMRS.

## Ціна
- Подвійні ресурси БД; репліка обслуговує лише failover, OpenMRS ходить у primary.
- mariadb-backup виконується від root оператора: окремого користувача для бекапу немає. Відома прогалина.
- Restore-тест має `pods/exec` у поди БД (обмежено resourceNames) і створює тимчасовий інстанс з 2 реплік.
- Умова `Ready` відновленого інстансу стає True раніше, ніж відтворено binlog. Завершенням вважається `BinlogsReplayed`.
