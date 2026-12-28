# ADR-0005: образи OpenMRS за digest, дзеркало в GHCR

Статус: прийнято (2026-12-28).

## Факти (етап 0, `docker buildx imagetools inspect`)
| Образ | Digest індексу | Платформи |
|---|---|---|
| openmrs/openmrs-reference-application-3-backend:3.8.0 | sha256:a065687b9086c0249ca1eaca10c3a8c82b124acca7eebd61364b16b26a30dc76 | amd64, arm64 |
| openmrs/openmrs-reference-application-3-frontend:3.8.0 | sha256:248bf9bb307b737f04bb78ee0ef5d0a51e5e3c621a3064c7a88ff8c37b898aeb | amd64, arm64 |
| openmrs/openmrs-reference-application-3-gateway:3.8.0 | sha256:d3d74a4ac174c9c1af03126ab947dbeeb71773e68bb0140231b6e4a43952673d | amd64, arm64 |
| mariadb:10.11.7 | sha256:27292753bb759cd22be72e3c8192f1259ef47010c8634b5da0bc886845efe9fd | є arm64/v8 |

3.8.0 останній стабільний реліз (20.10.2026, core 2.8.10). main це `3.9.0-SNAPSHOT`, `qa` і `nightly` рухомі. Образ `…-3-db:nightly-with-data` лише amd64, не використовується.

## Рішення
CI дзеркалить весь індекс (разом з атестаціями `unknown/unknown`) у GHCR за digest, перевіряє upstream-підпис cosign (upstream підписує keyless через GitHub OIDC), сканує, робить SBOM і підписує нашу копію keyless. Kyverno пропускає лише образи з нашим підписом. Перебудова з Dockerfile відкладена: усі образи вже мультиархітектурні.

## Ціна
Залежимо від upstream-змісту образів (root nginx у frontend, див. ADR-0004 і ADR-0009). Перевірку upstream-підпису `cosign verify` ще не запускали.
