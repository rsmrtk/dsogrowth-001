# ADR-0011: політики admission через Kyverno ValidatingPolicy

Статус: прийнято (2026-12-28). Перевірка: етап 2 (`scripts/test-policy.sh`), повна з cosign на етапі 6.

## Варіанти
- Gatekeeper (Rego): потужний, але окрема мова політик і ще один рушій.
- Kyverno ClusterPolicy (старий YAML-формат): у Kyverno 1.20 його витісняє CEL-формат.
- Kyverno ValidatingPolicy (CEL, `policies.kyverno.io/v1`): та сама мова, що у вбудованих ValidatingAdmissionPolicy Kubernetes, плюс autogen для Deployment/StatefulSet/Job і перевірка підписів образів (ImageValidatingPolicy) в одному рушії.

## Рішення
Kyverno 1.20, одна політика `workload-hardening` у режимі Deny:
- образ лише за digest `@sha256:` (це ж закриває `latest`);
- `requests.cpu`, `requests.memory`, `limits.memory` обов'язкові. Ліміт CPU свідомо не вимагається: він дає throttling без захисту від сусідів, який і так дають requests;
- `runAsNonRoot`, `readOnlyRootFilesystem`, `capabilities.drop: [ALL]`. PSA restricted уже перевіряє non-root і drop ALL, тут це другий рубіж.

Політика діє на всі простори імен, крім системних і платформних (kube-*, cert-manager, envoy-gateway-system, kyverno, argocd, openbao, external-secrets). Новий простір імен підпадає під політику автоматично. Політика лежить у Git і її синхронізує Argo CD (Application `policies`).

Перевірка підпису cosign (ImageValidatingPolicy) додається на етапі 6, коли в GHCR з'являться наші підписані копії образів.

## Ціна
- Платформні чарти (Argo CD, OpenBao, ESO, Kyverno, cert-manager, Envoy Gateway) ставлять образи за тегом, тому їхні простори імен виключені. Ці образи закріплюються за digest на етапі 6 через дзеркало в GHCR, після чого винятки звужуються.
- Одна репліка admission-контролера: якщо вона впаде, вебхук із failurePolicy Fail блокує створення подів у підконтрольних просторах імен. У проді потрібно 3 репліки з PDB.
