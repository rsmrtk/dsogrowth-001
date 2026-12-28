# ADR-0006: MariaDB під mariadb-operator

Статус: запропоновано. Репліка чекає тесту на етапі 3.

## Факти (етап 0)
- Upstream: MariaDB 10.11.7, `utf8mb4`, драйвер `com.mysql.jdbc.Driver`, `useSSL` не задано.
- Схема core 2.8.10: 121 таблиця зі 123 має первинний ключ; без PK `concept_name_tag_map`, `concept_proposal_tag_map`. MyISAM немає. 62 виклики `UUID()` у Liquibase. Liquibase приблизно 40 модулів не перевірено.
- mariadb-operator має реплікацію з `autoFailover`, `PhysicalBackup` у S3 і `PointInTimeRecovery` (архів binlog).

## Варіанти
- Galera: таблиці без PK і мультимайстер. Відхилено.
- Async primary-replica з `binlog_format=ROW`: ймовірно сумісна, не перевірено.
- Один інстанс + бекапи + PITR.

## Рішення
Старт: один інстанс, `binlog_format=ROW`, PhysicalBackup і PITR у S3 (Garage). Репліка з autoFailover вмикається лише після тесту: OpenMRS піднімається з нуля через Service primary, failover під навантаженням, дані збігаються. Без успішного тесту заяв про HA немає.

Окремі користувачі: додаток (лише своя БД), бекап, моніторинг. TLS до БД: спершу через `OMRS_DB_EXTRA_ARGS`, запасний варіант `OMRS_DB=mariadb`.

## Ціна
Один інстанс: втрата пода БД зупиняє додаток до перезапуску. RTO і RPO міряються на DR-вправі, не задаються наперед.
