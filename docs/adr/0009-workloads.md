# ADR-0009: репліки і захист подів OpenMRS

Статус: прийнято (2026-12-28). Перевірка: етап 4.

## Рішення
- Backend: 1 репліка. Стан у `/openmrs/data` на RWO PVC, кластерного режиму в OpenMRS немає. `USER 1001`, порт 8080. `readOnlyRootFilesystem` з emptyDir на каталоги Tomcat (`webapps`, `work`, `temp`, `logs`, `bin/setenv.sh`). `-Xmx` задається явно. Проби: startupProbe і readiness на `/openmrs/health/started`, liveness на `/openmrs/health/alive` (`StartupFilter.java` core 2.8.10).
- Frontend: HPA, PDB, topology spread за зонами. Upstream nginx працює під root на 80 і пише в `/usr/share/nginx/html`. Без перебудови: initContainer копіює статику в emptyDir, nginx не від root на 8080 з власним конфігом. Якщо Pod Security `restricted` не пропускає, перебудова образу як виняток з ADR-0005.
- Gateway: замінено Envoy Gateway (ADR-0004).

## Ціна
Backend це єдина точка відмови додатка. У хмарі так само: OpenMRS не масштабується горизонтально без спільного сховища і сесій.
