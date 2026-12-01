# 📋 PatchPost auf den Ubuntu-Server umziehen

**Was du brauchst:**
- einen Ubuntu-Server (22.04 oder neuer),
- einen Benutzer mit `sudo`-Rechten auf dem Server,
- den Benutzernamen und die IP-Adresse des Servers.

In den Befehlen ersetzt du **`BENUTZER`** und **`SERVER-IP`** durch deine Daten.

---

## Teil A: Auf dem Windows-PC

**☐ 1. Bot beenden**
Drück im Fenster, in dem der Bot läuft, **Strg+C**. Das kommt zuerst, damit seit dem Backup nichts Neues gepostet wird.

**☐ 2. PowerShell im Projektordner öffnen**
```powershell
cd $HOME\Documents\PatchPost
```

**☐ 3. Backup-Ordner anlegen**
```powershell
New-Item -ItemType Directory -Force $HOME\Documents\PatchPost-Backup
```

**☐ 4. Backup erstellen** (Token, Einstellungen und alle Abos)
```powershell
powershell -ExecutionPolicy Bypass -File deploy\export.ps1 -Out "$HOME\Documents\PatchPost-Backup\patchpost-export.tar.gz"
```
✅ Am Ende sollte die Anzahl deiner Abos (z. B. **„Abos: 7“**) und **„Fertig“** stehen.
🔒 Diese Datei ist dein Backup und enthält deinen Token. Behalte sie, aber teile sie mit niemandem.

**☐ 5. Backup auf den Server hochladen**
```powershell
scp "$HOME\Documents\PatchPost-Backup\patchpost-export.tar.gz" BENUTZER@SERVER-IP:~/
```

---

## Teil B: Auf dem Server

**☐ 6. Mit dem Server verbinden**
```powershell
ssh BENUTZER@SERVER-IP
```

**☐ 7. Paket entpacken**
```bash
mkdir -p ~/patchpost-export && tar -xzf ~/patchpost-export.tar.gz -C ~/patchpost-export
```

**☐ 8. Installieren**
```bash
sudo bash ~/patchpost-export/deploy/install.sh
```
Bei der Frage *„Ist der Bot auf dem PC beendet?“* tippst du **`j`** und drückst Enter.
✅ Am Ende sollte **„PatchPost läuft!“** stehen.

**☐ 9. In Discord prüfen**
- Der Bot ist **online**.
- `/patch liste` zeigt alle deine Abos.

**☐ 10. Kopie auf dem Server löschen** (dein Backup auf dem PC bleibt)
```bash
rm -r ~/patchpost-export ~/patchpost-export.tar.gz
```

🎉 **Fertig!** Der Bot läuft jetzt dauerhaft und startet nach einem Neustart des Servers von selbst.

---

## Wichtig danach

⚠️ **Starte den Bot nicht mehr auf dem PC**, sonst wird alles doppelt gepostet.

**Nützliche Befehle auf dem Server:**

| Was | Befehl |
|---|---|
| Logs ansehen | `sudo journalctl -u patchpost -f` (Beenden mit Strg+C) |
| Bot neu starten | `sudo systemctl restart patchpost` |
| Bot stoppen | `sudo systemctl stop patchpost` |
| Status | `sudo systemctl status patchpost` |

**Neues Backup auf dem Server machen** (z. B. nachdem du neue Abos angelegt hast):
```bash
sudo systemctl stop patchpost && sudo tar -czf ~/patchpost-backup.tar.gz -C /opt/patchpost .env data/patchpost.db && sudo systemctl start patchpost
```
Auf deinen PC holst du es so (in PowerShell auf dem PC ausführen):
```powershell
scp BENUTZER@SERVER-IP:~/patchpost-backup.tar.gz $HOME\Documents\PatchPost-Backup\
```

---

**Klappt etwas nicht?** Kopier die Fehlermeldung aus dem Terminal und schick sie Claude.
