# DSOGrowth-001: OpenMRS 3 у локальному k3d. Кожна ціль окремі рядки, помилка зупиняє make.
CTX := k3d-dsogrowth

.PHONY: help bootstrap platform dns up down purge check test argocd-password backup-test test-app

help:
	@echo "up         ca, кластер, платформа, dnsmasq"
	@echo "down       зупинити dnsmasq і видалити кластер dsogrowth (CA і довіра лишаються)"
	@echo "purge      down + прибрати корінь CA з keychain і диска"
	@echo "check      статичні перевірки: gitleaks, shellcheck, yamllint, дефолтні паролі"
	@echo "test       тести на живому кластері: NetworkPolicy, вхід з TLS, політики admission, платформа"
	@echo "backup-test  restore-тест БД з PITR у порожній інстанс (RTO/RPO) і бекап/відновлення тому через Velero"
	@echo "test-app     застосунок: REST (вхід, пацієнт, пошук, дефолтний пароль не працює) і UI у Chromium"
	@echo "argocd-password  скопіювати пароль ops для Argo CD у буфер обміну (не друкується)"

bootstrap:
	./scripts/ca-init.sh
	./scripts/cluster-up.sh

platform:
	./scripts/platform-up.sh

dns:
	./scripts/dns-up.sh

up: bootstrap platform dns

down:
	./scripts/dns-down.sh
	./scripts/cluster-down.sh

purge: down
	./scripts/ca-purge.sh
	rm -rf $(HOME)/.config/dsogrowth/bao $(HOME)/.config/dsogrowth/argocd-ops.pass

check:
	./scripts/check.sh

test:
	./scripts/test-netpol.sh
	./scripts/test-ingress.sh
	./scripts/test-policy.sh
	./scripts/test-platform.sh
	./scripts/test-supply-chain.sh

argocd-password:
	@pbcopy < $(HOME)/.config/dsogrowth/argocd-ops.pass && echo "пароль ops у буфері обміну, логін: ops"

backup-test:
	./scripts/backup-test.sh
	./scripts/test-velero.sh

test-app:
	./scripts/test-app.sh
	./scripts/test-ui.sh
