# Zabbix 8.0 LTS na Debianu 13 (Vagrant)

![Zabbix 8 na Debianu 13](Images/hero3.png)

Autor: Pavel Podzimek (Paulie795), 3.I

Vagrant vytvoří VM s Debianem 13 a provisioning skripty do ní automaticky nainstalují MariaDB, Zabbix server 8.0 LTS, webové rozhraní (Apache) a Zabbix Agent 2. Ruční zásahy ve VM nejsou potřeba.

## Spuštění

Potřeba: VirtualBox, Vagrant, internet, cca 4 GB volné RAM.

```sh
vagrant up          # vytvoření a instalace
vagrant ssh         # přihlášení do VM
vagrant provision   # opakované spuštění skriptů (DB se znovu neimportuje)
```

Web: **http://127.0.0.1:8080/zabbix/** (port 80 z VM je přesměrovaný jen na 127.0.0.1 hostitele).

Přihlášení: uživatel `Admin`, heslo zjistíš ve VM:

```sh
sudo cat /var/lib/zabbix-install/admin-password
```

## VM

| | |
|---|---|
| Box | `bento/debian-13` |
| Hostname | `debian13-podzimek` |
| CPU / RAM | 2 / 4096 MB |
| Port | 80 → 127.0.0.1:8080 |

## Skripty

**`scripts/install-zabbix-server.sh`**
- přidá oficiální repozitář Zabbix 8.0 pro Debian 13 a ověří, že je nainstalovaná verze 8.0
- nainstaluje `mariadb-server`, `zabbix-server-mysql`, `zabbix-frontend-php`, `zabbix-apache-conf`, `zabbix-sql-scripts`, `zabbix-agent2`
- vytvoří databázi `zabbix` (utf8mb4) a uživatele `zabbix`, který má práva jen na tuto DB
- schéma importuje jen jednou (pozná to podle tabulky `dbversion`)
- zapíše DB heslo do `zabbix_server.conf` a vygeneruje `/etc/zabbix/web/zabbix.conf.php`, takže se PHP wizard neprochází
- název serveru v záhlaví webu: **Pavel Podzimek · Debian 13 · Zabbix 8**
- agent 2 hlásí na 127.0.0.1 jako `debian13-podzimek`
- povolí a spustí `mariadb`, `zabbix-server`, `zabbix-agent2`, `apache2`

**`scripts/configure-hosts.sh`** (přes Zabbix API)
- vytvoří skupinu `SPOS Lab` a host `debian13-podzimek` se šablonou `Linux by Zabbix agent` (127.0.0.1:10050)
- naimportuje host `sposdk.cz` z `Zabbix/export/sposdk.cz_hosts.yaml`
- změní výchozí heslo `Admin` na náhodné

## Hesla

V repozitáři žádné heslo není. Při prvním provisioningu se ve VM vygenerují náhodná hesla (`openssl rand`) do `/var/lib/zabbix-install/` (adresář jen pro root):
- `db-password` – heslo DB uživatele `zabbix`
- `admin-password` – heslo webového účtu `Admin`

Při dalším `vagrant provision` se použijí stejná hesla, takže se nic nerozbije.

## Úprava exportu sposdk.cz

Původní export byl pro Zabbix 7.0. Upravil jsem:
- `version: '7.0'` → `'8.0'`
- rozhraní agenta doplněno explicitně (`type: ZABBIX`, `ip: 127.0.0.1`, `port: 10050`), aby šablona `Website certificate by Zabbix agent 2` měla přes koho sbírat data

Certifikát kontroluje místní agent 2 (plugin WebCertificate) podle makra `{$CERT.WEBSITE.HOSTNAME}=sposdk.cz`.

## Ověření

```sh
vagrant ssh
systemctl is-active mariadb zabbix-server zabbix-agent2 apache2
zabbix_server -V
zabbix_agent2 -V
zabbix_agent2 -t 'web.certificate.get[sposdk.cz,443]'
```

Ve webu: **Monitoring → Latest data**, hosté `debian13-podzimek` a `sposdk.cz`.

## Snímky

Web s mým názvem serveru:

![Web](Images/web.png)

Místní host a jeho data:

![Host](Images/host-data.png)

Certifikát sposdk.cz:

![Certifikat](Images/cert.png)

Služby:

![Sluzby](Images/services.png)

## Problémy

- `zabbix_agent2 -V | head -1` shazovalo skript se `set -o pipefail` (SIGPIPE), používám `sed -n 1p`.
- Web nejel, dokud nebyl přesměrovaný port 80 ve Vagrantfile.
- Přihlášení webu k DB přes `www-data` s prázdným heslem nefunguje bez unix_socket uživatele, proto má DB uživatel náhodné heslo a `zabbix.conf.php` ho dostane od skriptu.
- Port 8080 musí být volný, jinou VM na něm je potřeba vypnout (`vagrant halt`).

## Zdroje

- https://www.zabbix.com/download
- https://www.zabbix.com/documentation/8.0/en/manual/installation/install/packages
- https://www.zabbix.com/documentation/8.0/en/manual/installation/requirements