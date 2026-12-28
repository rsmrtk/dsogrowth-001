# DSOGrowth-001: OpenMRS 3 у локальному Kubernetes

OpenMRS 3 Reference Application (3.9.x, образи за digest) у локальному кластері k3d з продакшн-архітектурою безпеки, GitOps і CI/CD. Дані лише синтетичні (demo-набір RefApp).

## Запуск

```
make check        # статичні перевірки (те саме, що CI)
make up           # кластер, платформа, БД, OpenMRS з демо-даними, моніторинг (ENV=dev додає dev-оточення)
make test         # тести платформи: мережа, вхід, політики, ланцюг постачання
make test-app     # OpenMRS: REST і UI в браузері (вхід, реєстрація пацієнта, пошук)
make backup-test  # відновлення БД на момент часу зі звіркою лічильників
make test-alert   # штучний збій і перевірка, що спрацював page-алерт (~15 хв простою)
make test-gitops  # зміна в Git доходить до кластера через Argo CD і відкочується revert
make dr-drill     # DR-вправа з виміром RTO/RPO (~20 хв простою)
make down         # прибрати кластер
```

Потрібно: OrbStack (VM 24 ГіБ), k3d, kubectl, helm, jq, dnsmasq (brew); для `check`: gitleaks, shellcheck, yamllint, kubeconform.

Одноразово (sudo), щоб macOS питав dnsmasq про домен:
```
printf 'nameserver 127.0.0.1\nport 53535\n' | sudo tee /etc/resolver/rsmrtk-camp.online
```
Перший `make up` створює корінь CA у `~/.config/dsogrowth/ca` і додає його в keychain (macOS попросить підтвердження). `make purge` прибирає і це.

Адреси (лише з цього Mac):

| Що | Адреса | Вхід (пароль копіюється в буфер, у термінал не виводиться) |
|---|---|---|
| OpenMRS | https://openmrs.rsmrtk-camp.online | `admin`, `make openmrs-password` |
| Argo CD | https://argocd.rsmrtk-camp.online | `ops`, `make argocd-password` (`admin` вимкнено) |
| Grafana | https://grafana.rsmrtk-camp.online | `admin`, `make grafana-password` |

Сповіщення (Alertmanager і Argo CD) у Telegram: `make telegram` питає токен бота і chat id і кладе їх в OpenBao. Runbooks: [docs/runbooks](docs/runbooks).

Після перезапуску Mac чи OrbStack кластер піднімається сам (контейнери k3d `unless-stopped`), але Cilium втрачає bpffs і старі IP вузлів. `make up` це виправляє і нічого не перестворює.

Локальний стан поза репо: `~/.config/dsogrowth/` (CA, ключ static seal і recovery-ключ OpenBao, пароль ops; усе з правами 600).

## Чому доставка лише pull-моделлю

CI на GitHub не має облікових даних кластера і не підключається до нього. Argo CD у кластері сам читає цей репозиторій і застосовує зміни. Зламаний або скомпрометований CI не може змінити кластер напряму, а локальний кластер не відкривається в інтернет. Деталі: [ADR-0010](docs/adr/0010-delivery.md).

## Що тут імітація

| Локально | Чим замінюється в хмарі |
|---|---|
| Три "зони" на вузлах одного Mac | вузли в різних AZ |
| Один control-plane k3s | керований control plane або 3 server |
| Приватний CA, довіра лише на цьому Mac | ACME або керований приватний CA |
| dnsmasq на Mac | публічна або приватна DNS-зона |
| Garage на тому ж диску, без Object Lock | S3 з Object Lock в окремому акаунті |
| Ключ static seal OpenBao у Secret поруч із даними | auto-unseal через KMS |
| Локальний обліковий запис `ops` в Argo CD | SSO через OIDC |
| Одна репліка OpenBao, Kyverno, Argo CD | HA: 3 репліки з PDB |
| Prometheus, Loki, Alertmanager по одному, диск вузла | довге сховище (S3, Thanos/Mimir), Alertmanager у 3 репліках |
| Томи local-path без шифрування | шифровані томи з KMS |

Рішення: [docs/adr](docs/adr) (відкладене і відхилене: [ADR-0014](docs/adr/0014-deferred-and-rejected.md)). Звіти етапів: [docs/reports](docs/reports). Мапа контролів HIPAA і GDPR (без заяви про відповідність): [docs/compliance](docs/compliance/hipaa-gdpr-controls.md).
