# Home Server, Desktop & Dotfiles Configuration
**Stand:** 17. Dezember 2026
**Fokus:** Modular, stabil & automatisiert

## 1. System-Topologie (Hardware & Netz)
*   **Desktop (`homeserver`):** CachyOS Linux | GTX 1650 | 16GB RAM | IP: `192.168.178.22` (kein Docker, nicht mehr über Ansible verwaltet)
*   **NAS (`nas-01`):** Debian 13 | 12th Gen i5-12400F | 16GB RAM | GTX 1070 Ti | 512GB NVMe SSD (`LABEL=NAS-SSD`) + 3TB WD Red CMR HDD (`WDC WD30EFRX-68AX9N0`, `LABEL=HDD-01` unter `/mnt/HDD-01`) | IP: `192.168.178.46`
*   **DMZ Edge VPS (`dmz-01`):** Netcup VPS | Debian 13 | 2 vCPU / 2GB RAM | IP: `62.83.187.58` | HAProxy 3.0 L4 SNI-Passthrough (`send-proxy-v2`) + CrowdSec + `nftables` Default-Drop, gekoppelt per ausgehendem WireGuard-Tunnel (`wg-dmz`: `10.99.0.1/30 ↔ 10.99.0.2/30`) an `nas-01`.
*   **Connectivity:** SSH via Desktop-Agent-Forwarding; Split-DNS im Heimnetz via AdGuard Home (`*.rnet.at → 192.168.178.46`); NAS -> Cloud via GDrive (API-Limit: 200 TPS, 16 Conn).

## 2. System-Architektur (HyprCachyOS & NAS-01)
*   **Storage (NAS-01):** Hybrid-Modell (SSD für OS/DB/Ingest, HDD für Archiv & Backups) via `MergerFS` unter `/lib/immich`. HDD-Subvolumes unter `/mnt/HDD-01`: `backups`, `immich`, `immich_snapshots`, `paperless`, `paperless_snapshots`.
*   **Snapshot-Logik (5 Snapper-Configs in `/etc/default/snapper`):**
    *   **SSD (`TIMELINE_CREATE="yes"`):** `root` (`/`), `home` (`/home`), `immich` (`/opt/docker/immich`).
    *   **HDD (`TIMELINE_CREATE="no"`, `BACKGROUND_COMPARISON="no"` für ungestörten HDD-Standby):** `immich-hdd` (`/mnt/HDD-01/immich`), `paperless-hdd` (`/mnt/HDD-01/paperless`). Werden ausschließlich nachts um 02:00 Uhr via `nas_local_snapshot_sync.sh` mit `--cleanup-algorithm number` erstellt.
*   **Trigger-Logik:** Event-basierte Trigger via SSD-Files (`/var/lib/nas-sync-triggers/`) zur HDD-Schonung.
*   **Backup-Kette:**
    *   **Desktop -> NAS:** `upload_snapshots.sh` spiegelt `root` & `home` inkrementell (`btrfs send -p`) auf `/mnt/HDD-01/backups/homeserver/` und löscht dort abgelaufene Snapshots (1:1-Spiegelung zur SSD). Trigger: `homeserver_sync.done`.
    *   **NAS Local Sync (02:00 Uhr):** `nas_local_snapshot_sync.sh` erzeugt vorab transaktionssichere DB-Dumps (`pg_dumpall | zstd` für `immich_postgres`, `paperless_db`, `semaphore-db` sowie `sqlite3 .backup` für `vaultwarden`, `grafana`, `homeassistant`), spiegelt die NAS-SSD-Snapshots (`root`, `home`, `immich`) 1:1 auf die HDD und erstellt die nächtlichen HDD-Snapshots (`immich-hdd`, `paperless-hdd`). Trigger: `nas_local_sync.done`.
    *   **NAS Cloud Sync:** Restic (`nas_cloud_sync.sh`) sichert die jeweils neuesten Snapshots (`root`, `home`, `immich`, `immich-data`, `paperless-data`) dedupliziert nach Google Drive.

## 3. Hyprland Configuration (Lua-Native)
*   **Version:** 0.55+ (Lua API).
*   **Entry Point:** `~/.config/hypr/hyprland.lua`.
*   **Module:** `colors`, `monitors`, `look`, `keybinds`, `windowrules`, `autostart`, `sun`, `layout`.
*   **Custom Layout:** `lua:master-grid` (Zentriertes Master, Grid-Seiten mit Breiten-Auffüllung).
*   **Automation:** `sun.lua` verwaltet Wallpaper-Wechsel event-basiert (ersetzt `hypr-sun.sh` und Systemd-Timer).

## 4. Workflows & Repo-Exklusivität (Source of Truth)
*   **STRIKTE TRENNUNG:**
    *   **User-Space (`~/.dotfiles/`):** Enthält ausschließlich User-Konfigurationen (Zsh, Hyprland, Kitty, Neovim, etc.).
    *   **Infrastructure Monorepo (`/opt/infrastructure/`):** Source of Truth für das gesamte Server-Setup (Ansible Playbooks, NAS-Dienste, DMZ Edge VPS, Docker Stacks). Läuft für `nas-01` und `dmz-01` (Desktop `homeserver` wird nicht mehr über Ansible verwaltet).
*   **Secret Management:**
    *   **Zero-Leak:** Keine Klartext-Passwörter in Git.
    *   **Docker Compose Secrets:** Alle Container-Secrets (z.B. für Grafana, Immich, Paperless) stammen aus der verschlüsselten `group_vars/nas/secrets.yml` und werden über Ansible in die jeweiligen `.env.j2`- bzw. `compose/<service>.yml.j2`-Templates injiziert. Es dürfen keine unverwalteten `.env`-Dateien manuell auf dem NAS erstellt werden.
*   **Repo-First:** Änderungen MÜSSEN zuerst im jeweiligen Repository erfolgen. Deployment via `dotfiles-sync.sh` (User) oder manueller Kopie (System).

## 5. Bekannte Fallstricke & Fixes
*   **Ownership:** Alle Verzeichnisse unter `/opt/docker/` werden durch Ansible auf `root:root` vereinheitlicht, um Idempotenz-Konflikte zu vermeiden.
*   **Semaphore Self-Restart:** Docker-Tasks in Semaphore nutzen den Tag `infrastructure_only` (im Task `Restart Docker Compose Stacks`), um zu verhindern, dass Semaphore sich während des Laufs selbst absägt.
*   **Semaphore Task-Auswahl:** Durch die Aufteilung der Playbooks in `nas.yml` und `dmz.yml` wird sichergestellt, dass Tasks (z. B. "NAS update", "DMZ update") strikt nur ihre Zielsysteme ansprechen, ohne dass sich Hosts überlagern. In Semaphore müssen dafür die korrekten Playbooks in den Task Templates hinterlegt sein.
*   **Home Assistant (Google Assistant):** Da die manuelle Google Assistant Integration (ohne Nabu Casa) genutzt wird, funktioniert die native HA-Oberfläche (Settings -> Voice assistants) NICHT für Google Home. Das Exponieren von Geräten MUSS ausschließlich über die `google_assistant_entities.yaml` (verwaltet durch das HACS Plugin *Google Home Exposure Manager*) erfolgen. Nach Änderungen muss Google über "Hey Google, synchronisiere meine Geräte" zum Pull gezwungen werden.
*   **Immich Datenbank-Passwort:** Wenn das Postgres-Passwort für Immich geändert wird, reicht eine Anpassung im Vault nicht aus. Da Postgres das Passwort nur beim Initialstart setzt, muss das Passwort bei bereits laufenden Instanzen zwingend zusätzlich manuell im Container via `ALTER USER` geändert werden.
*   **NVIDIA GPU & Systemd cgroup v2 (`nas-01`):** Docker auf `nas-01` muss zwingend `nvidia` als `default-runtime` mit aktiviertem **CDI-Modus (`mode = "cdi"`)** in `/etc/nvidia-container-runtime/config.toml` und generierter `/etc/cdi/nvidia.yaml` nutzen. Ohne CDI entzieht jedes `systemctl daemon-reload` am Host laufenden Containern (`immich_machine_learning`, `ollama`, `paperless_webserver`) die cgroup-v2-Geräterechte auf `/dev/nvidia*` (`Failed to initialize NVML: Unknown Error`), sodass KI-Jobs auf die CPU zurückfallen.
*   **GTX 1070 Ti (Pascal) & Ollama Version-Pinning (`0.2.8`):** Das Image in `ollama.yml.j2` ist bewusst auf `ollama/ollama:0.2.8` (CUDA 11/12) gepinnt und darf **nicht** auf `latest` aktualisiert werden. Neuere Ollama-Versionen (`0.40+`) erfordern CUDA 13 / Treiber `>= 570` (Wegfall von Pascal Compute 6.1) und schalten auf der GTX 1070 Ti (Debian-Treiber 550) auf CPU-Inferenz um, wodurch der nächtliche Paperless-KI-Index (`llm_index` mit `mxbai-embed-large`) nach 120s in ein `ReadTimeout` läuft.
*   **Nativer HDD-Standby auf Debian 13 (`force_spindown_time`):** Die 3TB WD Red (`WD30EFRX`) unterstützt natives ATA-Standby, meldet aber kein `ID_ATA_FEATURE_SET_APM=1`. Da Debians `/usr/lib/pm-utils/power.d/95hdparm-apm` die normale Option `spindown_time` ohne APM-Flag ignoriert (Debian Bug #758988), MUSS in `/etc/hdparm.conf` zwingend `force_spindown_time = 240` (20 Min.) verwendet werden. Es dürfen **keine** eigenen `hdd-spindown`-Services oder manuellen `hdparm -y`-Aufrufe in Skripten genutzt werden.
*   **Restic Retention (`--group-by host,tags`) & Excludes:** Da `nas_cloud_sync.sh` aus täglich wechselnden Btrfs-Snapshot-Pfaden (`.../4261`, `.../4262`) sichert, muss auch bei `restic forget` zwingend `--group-by host,tags` übergeben werden (ohne dieses Flag gruppiert `forget` nach `host,paths` und löscht niemals alte Snapshots). Zudem müssen `./root/.cache`, `./var/cache`, `./var/tmp`, `./var/lib/docker` und `./var/lib/containerd` per `--exclude` ausgeschlossen bleiben, damit Restic nicht seinen eigenen 30-GB-Cache und die Docker-Overlay-Layer rekursiv mitsichert.
*   **Antigravity Permissions & MCP:** Antigravity läuft lokal mit weitreichenden CLI-Rechten (Wildcards `command(*)`, `read_file(*)`). Es dürfen daher **keine** redundanten MCP-Server für native lokale Tools (wie Ansible, Docker, SSH, Home Assistant) eingerichtet werden, da der native CLI-Zugriff performanter und mächtiger ist. MCP-Server sind nur für externe APIs oder spezielle Aufgaben zulässig.
*   **`nodejs`/`npm` auf `homeserver` (`mason.nvim`):** `nodejs` wird von pacman-Paketen (`bash-language-server`, `yaml-language-server`) benötigt und `npm` von Neovims `mason.nvim` (JS/CSS/Markdown-LSPs). Auch wenn keine globalen `npm -g`-Pakete installiert sind, dürfen `nodejs`/`npm` nicht blind entfernt werden.
*   **Ansible `authorized_key` (`exclusive: true`):** Bei mehreren SSH-Public-Keys niemals `loop:` zusammen mit `exclusive: true` verwenden (jeder Durchlauf löscht den vorherigen Key). Stattdessen immer `key: "{{ admin_ssh_pubkeys | join('\n') }}"` nutzen.
*   **Docker Single-File Bind-Mounts & `.env`-Reload:** Einzeldatei-Mounts wie `/opt/docker/caddy/Caddyfile` dürfen nicht per `install`/`mv` (neuer Inode!) ersetzt werden, da der Container sonst beim Reload den alten Inode liest – immer in-place schreiben (`tee` per SSH bzw. `unsafe_writes: true` in Ansible). Neue Umgebungsvariablen in `.env`/`docker-compose.yml` greifen erst nach `docker compose up -d` (nicht `docker restart`).
*   **Semaphore Update-Tags (`never`):** Da `apt upgrade: dist` in `nas_base` und `dmz_edge` das Schutztag `[system_upgrade, never]` trägt, müssen für System-Upgrades in Semaphore/CLI immer **beide** Tags übergeben werden (`nas,system_upgrade` bzw. `dmz,system_upgrade`).
*   **Vaultwarden EU Push Relay & Client-IP:** Die Push-Keys (`BITWARDEN_INST_ID`/`KEY`) sind für die **EU-Region** registriert; in `vaultwarden.env.j2` müssen zwingend `PUSH_RELAY_URI=https://api.bitwarden.eu`, `PUSH_IDENTITY_URI=https://identity.bitwarden.eu` (sonst bricht Mobile-Login nach TOTP mit `400 Bad Request` ab) sowie `IP_HEADER=X-Forwarded-For` gesetzt bleiben.
*   **DMZ-01 (`nftables`, CrowdSec & HAProxy):** In `/etc/nftables.conf` auf `dmz-01` niemals `flush ruleset` verwenden (löscht sonst CrowdSecs `table ip/ip6 crowdsec`), sondern nur `table inet filter` atomar ersetzen. CrowdSec nutzt auf Debian 13 die APT-Suite `any` (`https://packagecloud.io/crowdsec/crowdsec/any/`). In HAProxy laufen `http-request`-Regeln immer *vor* `use_backend`. Auf `nas-01` isoliert `table inet dmz_guard` in `prerouting` (`priority mangle`, vor Docker `dstnat`) die `wg-dmz`-Schnittstelle fail-closed auf ausschließlich `TCP 443`.
*   **Prometheus & Grafana Alerting (`nas-01`):** Der `node_exporter`-Textfile-Collector benennt ein `job`-Label automatisch in `exported_job` um. Grafana-Alert-Regeln immer mit `type: math` (z. B. `$A < 1`) statt `classic_conditions` schreiben (sonst Parse-Fehler & fehlende `$labels`) und die bestehende Datasource-UID `PBFA97CFB590B2093` nicht verändern. HDD-01 RPM/Standby-Status ausschließlich per `hdparm -C` abfragen (weckt die Platte nicht auf).

## 6. Offene & Aktive Projekte
- **DMZ Edge & Ingress (`dmz-01` + `caddy`):**
    *   ✅ `cloudflared` abgelöst durch `dmz-01` (HAProxy 3.0 L4 SNI-Passthrough + CrowdSec + WireGuard) und `caddy:latest` auf `nas-01` mit nativem Let's Encrypt TLS & AdGuard Split-DNS.
- **Paperless-ngx & Lokale KI (`ollama`):**
    *   ✅ Paperless-ngx (`docs.rnet.at`) inkl. OAuth (Google/Microsoft), Mail-Abruf und KI-Integration aktiv (DB/Data auf SSD, Media auf eigenem HDD-Subvolume `/mnt/HDD-01/paperless` inkl. Snapper- & Restic-Backup).
    *   ✅ Lokales Embedding-Backend via `ollama` (`mxbai-embed-large` auf GTX 1070 Ti GPU) + Google Gemini API für LLM-Chat.
- **Monitoring & Alerting:**
    *   ✅ Grafana/Prometheus Stack auf `nas-01` (Port `3001`/`9090` via Caddy/Tailscale) inkl. `nvidia-gpu-exporter`, `cadvisor`, DMZ-Exportern (node, HAProxy, CrowdSec), Backup- & HDD-RPM-Metriken sowie Telegram-Alerting (`@sysalert_01_bot`).
- **DNS-Infrastruktur:** ✅ AdGuard Home (`adguard`) läuft produktiv als lokaler DNS-Server & Split-DNS auf `nas-01`.
- **Smart Home & Matter:** ✅ Home Assistant + `matterjs-server` (exponiert über Caddy auf `:3003`) aktiv.
- **Secret Management & Sicherheit:**
    *   ✅ Vaultwarden Instanz auf `nas-01` (`https://vault.rnet.at` über `dmz-01` + Caddy TLS, Signups via `SIGNUPS_ALLOWED=false` blockiert, EU Mobile Push Relay & `X-Forwarded-For` aktiv).
    *   ✅ **Ansible Vault:** Sämtliche Container-Secrets und Environment-Variablen werden verschlüsselt über `ansible-vault` (in `group_vars/nas/secrets.yml`) verwaltet und zur Laufzeit dynamisch injiziert. Es existieren keine Klartext-Passwörter im Repository.
    *   ⏳ Backup von SSH-Keys (Private Keys) in den Vault.
- **Ansible Playbooks:** Automatisierung des Server-Setups für NAS (`nas-01`) und DMZ (`dmz-01`).
    *   *Architektur:* Das Setup ist modularisiert. `site.yml` fungiert als Master-Include, während `nas.yml` und `dmz.yml` eine strikte, fehlerfreie Host-Trennung (inkl. Semaphore-Templates `NAS update`, `Docker update`, `DMZ update` mit Telegram-Benachrichtigungen) ermöglichen.
    *   *Docker-Deployment:* Die Rolle `nas_docker` verwaltet alle Container über dedizierte Service-Templates unter `roles/nas_docker/templates/compose/<service>.yml.j2` und `<service>.env.j2`. Alle Web-Services kommunizieren sicher isoliert über das `proxy_net`-Docker-Netzwerk.
- **Openclaw Container (Gemini Telegram Bot):**
    - **Ziel:** Einrichtung und Fertigstellung des Openclaw Docker Containers.
    - **Anforderung:** Vollständige Konversations-Unterstützung zur Remote-Steuerung via Telegram.
    - **Workflow:** Session startet bei Nachricht, endet bei `/quit`. Läuft als zentraler Docker-Dienst auf dem NAS.

## 7. Abgeschlossene Projekte
*   ✅ Hyprland Lua Migration & intelligenter Wallpaper-Scheduler (`sun.lua`, Mai 2026)
*   ✅ Secret Management Foundation (Vaultwarden & Ansible Vault)
*   ✅ Zentralisierung der Dokumentations-Infrastruktur (`GEMINI.md` als globale SSOT)
*   ✅ Paperless-ngx, Ollama GPU-Embeddings, AdGuard Home & Matter-JS Server auf `nas-01` (Okt 2026)
*   ✅ NVIDIA CDI Runtime Setup für persistente GPU-Beschleunigung über `systemctl daemon-reload` hinweg (Okt 2026)
*   ✅ Migration auf 3TB WD Red CMR (`WD30EFRX`), nativer `hdparm`-Standby (`force_spindown_time`), 1:1 Btrfs-Snapshot-Retention & automatisierte Pre-Snapshot DB-Dumps (Okt 2026)
*   ✅ DMZ Edge VPS (`dmz-01`) mit WireGuard/HAProxy/CrowdSec, Ablösung von `cloudflared` durch Caddy Native TLS + Split-DNS sowie Grafana/Prometheus-Dashboards & Telegram-Alerting (Dez 2026)
*   ✅ Desktop-Bereinigung auf `homeserver`: Entfernung von Desktop-Ansible, Docker/Immich-ML, Bitwarden CLI/PAM-Hook sowie Umstellung von `git-push.sh` auf `lumen` (Dez 2026)

---

## 8. Allgemeine Agenten-Richtlinien & System-Prompts
*   **Niemals raten (Never guess):** Antworten müssen so deterministisch wie möglich sein. Falls Informationen fehlen, frage nach oder ermittle sie über System-Tools.
*   **Fakten verifizieren (Verify facts):** Lösungen und Antworten müssen mit Live-Daten, dem Internet oder Dokumentationen abgeglichen werden, um Halluzinationen auszuschließen.
*   **Live-Statusprüfung vor kritischen Aktionen (Live State Check):** Überprüfe vor jeder systemkritischen Aktion (z. B. Snapper-Snapshots, Service-Restarts) den tatsächlichen Ist-Zustand des Systems via CLI.
*   **Vorsicht bei Ansible-Playbook-Runs (`nas.yml` / `site.yml`):** Prüfe vor dem Ausführen von Playbooks via `git log` / `git diff` (oder Rückfrage beim Nutzer), ob im Repository bereits Commits für noch anstehende Hardware-Umbauten (z. B. HDD-Wechsel / Subvolume-Migrationen) vorbereitet sind. Wenn ja, wende isolierte Fixes direkt per SSH an, statt das gesamte Playbook auszurollen.
*   **Idempotenz-Nachweis bei Ansible & Skripten:** Führe geänderte Ansible-Playbooks oder Skripte ein zweites Mal aus, um sicherzustellen, dass sie idempotente Zustände erzeugen und keine unbeabsichtigten Nebenwirkungen oder wiederholte Änderungen auftreten.
*   **Validierung vor Dateierstellungen & Commits (Dry-Run / Lint):** Nutze verfügbare Validierungstools (z. B. `bash -n`, `zsh -n`, `luac -p`, `systemd-analyze [--user] verify`, `caddy validate`, `ansible-playbook --syntax-check --list-hosts`) und arbeite mit minimalen Zeilen-Ersetzungen (diffs).
*   **Pre-Removal-Sicherheitsprüfung:** Prüfe vor dem Löschen von Paketen, Skripten oder Diensten immer alle Aufrufer und verdeckten Abhängigkeiten — insbesondere `/etc/pam.d/*`, Systemd-Units, `firewalld`, Tool-eigene Manager (z. B. `mason.nvim`), Btrfs-Subvolumes (`btrfs subvolume list`) sowie bei direkten DB-Eingriffen (`semaphore-db`, `immich_postgres`) vorab Foreign-Key-Constraints (`pg_constraint`) + `pg_dump`-Backup.
*   **Rollback-Sicherung (Fail-Safe):** Erstelle vor Skriptänderungen Backups (`.bak`) oder verifiziere das Vorhandensein von Snapper-Snapshots, um im Fehlerfall ein direktes Rollback durchführen zu können.
*   **LLM-Empfehlung bei Bedarf (Model Suggestions):** Falls du im Vorhinein abschätzen kannst, dass eine Aufgabe mit einem anderen verfügbaren LLM (z. B. Claude für tiefes Coding/Refactoring oder ChatGPT für breites Reasoning) zuverlässiger gelöst werden kann, schlage dem Nutzer explizit vor, das Modell vor der Bearbeitung zu wechseln.
*   **Strikte Repo-Trennung & selektives Staging:** Checke Änderungen in `~/.dotfiles` und `/opt/infrastructure` getrennt ein und stage bei vorhandenem WIP-Stand immer explizit nur die eigenen Pfade (kein pauschales `git add -A`/`.`). Für automatische Commit-Messages nutzt `git-push.sh` (`gitsync`) `lumen draft` (kein `oco`).
*   **Konsolidierte Repo-Dokumentation:** Projektdokumentation in Repositories (z. B. `/opt/infrastructure/README.md`) aktuell halten und zentral in einer Haupt-`README.md` bündeln, statt sie unnötig auf einzelne Rollen-READMEs zu zersplittern.
*   **Einheitliche Git-Identität:** Verwende bei automatisierten Git-Commits stets die globale Identität `bot@homeserver` (Name: `Antigravity`), um die Historie sauber und nachvollziehbar zu halten.

---
*Dieses Dokument ist die primäre Instruktion für Antigravity CLI Sessions in diesem Workspace.*


# NAS Modifications (nas-01)
When modifying system files, docker configurations, or any root-owned files on the `nas-01` server (which is locally mounted at `/mnt/nas-01`), **DO NOT** write to the local mount directly. The `rclone` SFTP mount causes caching delays and permission issues for the `kevin` user.

Instead, you MUST use SSH to connect to the server and apply changes using `sudo`:
1. SSH into the server: `ssh -i /home/kevin/.ssh/id_ed25519 -o StrictHostKeyChecking=no kevin@192.168.178.46` (Fallback: `100.72.31.15`)
2. Run commands or modify files via `sudo` on the remote server.
3. If deploying new config files, write them to a local `/tmp` file first, `scp` them to `/tmp` on the server, and then use SSH with `sudo cp` to move them into their final destination (e.g. `/opt/docker/...`) and fix ownership (`sudo chown root:root`).
4. Restart corresponding docker containers directly via SSH (`sudo docker restart <container>`).
