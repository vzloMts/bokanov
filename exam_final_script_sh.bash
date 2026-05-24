#!/bin/bash

# --- ЭТАП 1: SAMBA DC (на BR-SRV) ---
# Установка
sudo apt update && sudo apt install -y samba winbind libnss-winbind libpam-winbind krb5-user
# Настройка (замени пароль на свой!)
sudo samba-tool domain provision --use-rfc2307 --realm=au-team.irpo --domain=AU-TEAM --adminpass=P@ssw0rd123 --server-role=dc --dns-backend=SAMBA_INTERNAL
# Юзеры
for i in {1..5}; do sudo samba-tool user create hquser$i P@ssw0rd123; done
sudo samba-tool group add hq
sudo samba-tool group addmembers hq hquser1,hquser2,hquser3,hquser4,hquser5
# Sudoers
echo "%hq ALL=(ALL) /usr/bin/cat, /usr/bin/grep, /usr/bin/id" | sudo tee /etc/sudoers.d/hq_group

# --- ЭТАП 2: ХРАНИЛИЩЕ (на HQ-SRV) ---
# Установка (обычно есть, но проверим)
sudo apt install -y e2fsprogs
# Разметка (осторожно, диск выбери командой lsblk)
sudo mkfs.ext4 /dev/sdb1
sudo mkdir -p /storage
# Получение UUID
UUID=$(sudo blkid -s UUID -o value /dev/sdb1)
echo "UUID=$UUID /storage ext4 defaults,noatime 0 0" | sudo tee -a /etc/fstab
sudo mount -a

# --- ЭТАП 3: NFS (HQ-SRV -> HQ-CLI) ---
# На сервере:
sudo apt install -y nfs-kernel-server
sudo mkdir -p /raid/nfs
echo "/raid/nfs <IP_HQ_CLI>(rw,sync,no_subtree_check)" | sudo tee -a /etc/exports
sudo exportfs -rav
# На клиенте (HQ-CLI):
sudo apt install -y nfs-common autofs
echo "/mnt /etc/auto.nfs" | sudo tee -a /etc/auto.master
echo "nfs -fstype=nfs <IP_HQ_SRV>:/raid/nfs" | sudo tee /etc/auto.nfs
sudo systemctl restart autofs

# --- ЭТАП 4: CHRONY (ISP -> все) ---
# Установка
sudo apt install -y chrony
# Настройка ISP (в /etc/chrony/chrony.conf):
# server <IP_ВНЕШНЕГО_NTP> iburst
# local stratum 5
# allow <IP_СЕТИ_HQ>
sudo systemctl restart chrony

# --- ЭТАП 5: ANSIBLE (на BR-SRV) ---
sudo apt install -y ansible
sudo mkdir -p /etc/ansible
# Файл hosts (замени <IP> на реальные)
cat <<EOF | sudo tee /etc/ansible/hosts
[hq_servers]
HQ-SRV ansible_host=<IP>
HQ-CLI ansible_host=<IP>
[routers]
HQ-RTR ansible_host=<IP>
BR-RTR ansible_host=<IP>
EOF

# --- ЭТАП 6: NAT (Роутеры) ---
# HQ-RTR
sudo iptables -t nat -A PREROUTING -p tcp --dport 8080 -j DNAT --to-destination <IP_HQ_SRV>:80
sudo iptables -t nat -A PREROUTING -p tcp --dport 2222 -j DNAT --to-destination <IP_HQ_SRV>:22
# BR-RTR
sudo iptables -t nat -A PREROUTING -p tcp --dport 8888 -j DNAT --to-destination <IP_BR_SRV>:8080
sudo iptables -t nat -A PREROUTING -p tcp --dport 2223 -j DNAT --to-destination <IP_BR_SRV>:22