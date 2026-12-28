# DSOGrowth-001: OpenMRS 3 у локальному k3d. Кожна ціль окремі рядки, помилка зупиняє make.
CTX := k3d-dsogrowth

.PHONY: help bootstrap platform dns up down purge check test argocd-password openmrs-password backup-test test-app test-alert telegram sync-images test-gitops dr-drill grafana-password

help:
	@echo "up         ca, кластер, платформа, dnsmasq"
	@echo "down       зупинити dnsmasq і видалити кластер dsogrowth (CA і довіра лишаються)"
	@echo "purge      down + прибрати корінь CA з keychain і диска"
	@echo "check      статичні перевірки: gitleaks, shellcheck, yamllint, дефолтні паролі"
	@echo "test       тести на живому кластері: NetworkPolicy, вхід з TLS, політики admission, платформа"
	@echo "backup-test  restore-тест БД з PITR у порожній інстанс (RTO/RPO) і бекап/відновлення тому через Velero"
	@echo "test-app     застосунок: REST (вхід, пацієнт, пошук, дефолтний пароль не працює) і UI у Chromium"
	@echo "openmrs-password скопіювати пароль admin OpenMRS у буфер обміну (не друкується)"
	@echo "grafana-password скопіювати пароль admin Grafana у буфер обміну (не друкується)"
	@echo "test-alert   штучний збій backend і перевірка, що page-алерт спрацював (застосунок недоступний ~10-15 хв)"
	@echo "test-gitops  зміна в Git доходить до prod через Argo CD і відкочується git revert (два коміти в main)"
	@echo "dr-drill     DR-вправа: втрата primary БД і тому backend, вимір RTO/RPO (застосунок недоступний ~15 хв)"
	@echo "telegram     записати токен бота і chat id для сповіщень в OpenBao (вводиться без відлуння)"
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

openmrs-password:
	@kubectl --context $(CTX) -n openmrs get secret openmrs-app -o jsonpath='{.data.admin-password}' | base64 -d | pbcopy && echo "пароль admin OpenMRS у буфері обміну, логін: admin"

grafana-password:
	@kubectl --context $(CTX) -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d | pbcopy && echo "пароль Grafana у буфері обміну, логін: admin"

test-alert:
	./scripts/test-alert.sh

telegram:
	./scripts/telegram-set.sh

sync-images:
	./scripts/sync-images.sh

test-gitops:
	./scripts/test-gitops.sh

dr-drill:
	./scripts/dr-drill.sh
