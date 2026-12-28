# DSOGrowth-001: OpenMRS 3 у локальному k3d. Кожна ціль окремі рядки, помилка зупиняє make.
CTX := k3d-dsogrowth

.PHONY: help bootstrap platform dns up down purge check test

help:
	@echo "up         ca, кластер, платформа, dnsmasq"
	@echo "down       зупинити dnsmasq і видалити кластер dsogrowth (CA і довіра лишаються)"
	@echo "purge      down + прибрати корінь CA з keychain і диска"
	@echo "check      статичні перевірки: gitleaks, shellcheck, yamllint, дефолтні паролі"
	@echo "test       тести на живому кластері: NetworkPolicy, вхід з TLS"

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

check:
	./scripts/check.sh

test:
	./scripts/test-netpol.sh
	./scripts/test-ingress.sh
