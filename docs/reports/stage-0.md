# Етап 0: огляд (2026-12-28)

Лише читання. AWS не використовувався (рішення замовника, ADR-0003).

## Перевірено
- Mac: Apple M1 Max, arm64, 10 ядер, 64 ГБ RAM, вільно 269 ГБ. VM OrbStack 2.2.5 піднято з 16 до 24 ГіБ (`docker info`: 25232723968 байт).
- Тули: k3d 5.9.0 (k3s v1.35.5), kind 0.33.0, helm 4.3.3, trivy, grype, syft, cosign, gitleaks 8.30.1, checkov, kube-linter, kubeconform, shellcheck, yamllint. Немає: dnsmasq, cilium CLI (не потрібен, Helm), kyverno CLI, velero, crane.
- Upstream `openmrs-distro-referenceapplication`: main 0633b5a, тег 3.8.0, openmrs-core 2.8.10. Образи й digest: ADR-0005. Health-шляхи: `StartupFilter.java:113-115`.
- Дефолтні облікові дані upstream: БД `openmrs/openmrs`, root БД `openmrs`, адмін OpenMRS `Admin123`, Grafana `Admin123`. `make check` шукає їх у маніфестах.
- ingress-nginx без підтримки з березня 2026 (README проєкту, Context7).

## Припущення
Див. ADR-0001…0010, статус "запропоновано" означає, що рішення чекає тесту.

## Відкриті питання
- Час старту і пам'ять backend на arm64: міряємо на етапі 4.
- TLS до MariaDB з драйвером `com.mysql.jdbc`: не перевірено.
- Garage з Velero і mariadb-operator: тест на етапі 3.

## Не перевірено
- `cosign verify` upstream-образів 3.8.0.
- Наявність тега `3.8.0-no-demo`.
- Liquibase модулів OpenMRS щодо реплікації.
- Поведінка `/openmrs/health/*` за шлюзом.
