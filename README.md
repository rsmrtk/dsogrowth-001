# DSOGrowth-001: OpenMRS 3 у локальному Kubernetes

OpenMRS 3 Reference Application 3.8.0 у локальному кластері k3d з продакшн-архітектурою безпеки, GitOps і CI/CD. Дані лише синтетичні (demo-набір RefApp).

## Запуск

```
make check   # статичні перевірки
make up      # кластер і все інше
make test    # тести на живому кластері
make down    # прибрати кластер
```

Потрібно: OrbStack (VM 24 ГіБ), k3d, kubectl, helm, jq, dnsmasq (brew); для `check`: gitleaks, shellcheck, yamllint, kubeconform.

Одноразово (sudo), щоб macOS питав dnsmasq про домен:
```
printf 'nameserver 127.0.0.1\nport 53535\n' | sudo tee /etc/resolver/rsmrtk-camp.online
```
Перший `make up` створює корінь CA у `~/.config/dsogrowth/ca` і додає його в keychain (macOS попросить підтвердження). `make purge` прибирає і це.

Адреси (лише з цього Mac): https://argocd.rsmrtk-camp.online. Обліковий запис `admin` в Argo CD вимкнено. Вхід: логін `ops`, пароль `make argocd-password` копіює в буфер обміну, у термінал він не виводиться.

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

Рішення: [docs/adr](docs/adr). Звіти етапів: [docs/reports](docs/reports).
